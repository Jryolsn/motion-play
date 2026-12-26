package com.motionplay.phone

import android.Manifest
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Matrix
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.hardware.display.DisplayManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.util.Size
import android.view.WindowManager
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.TextView
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AlertDialog
import androidx.appcompat.app.AppCompatActivity
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.core.resolutionselector.AspectRatioStrategy
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.core.content.ContextCompat
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import com.google.mediapipe.tasks.components.containers.NormalizedLandmark
import com.google.mediapipe.tasks.core.Delegate
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarkerResult
import java.net.InetAddress
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

class MainActivity : AppCompatActivity(), PoseTracker.Listener, SensorEventListener {

    private lateinit var previewView: PreviewView
    private lateinit var overlay: OverlayView
    private lateinit var statsText: TextView
    private lateinit var guideText: TextView
    private lateinit var topBar: LinearLayout
    private var statsCollapsed = false
    private lateinit var sensorManager: SensorManager
    @Volatile private var framing = PlacementCheck.Framing.NO_PLAYER
    @Volatile private var pitch: Double? = null

    private lateinit var analysisExecutor: ExecutorService
    private lateinit var tracker: PoseTracker
    private lateinit var handTracker: HandTracker
    private lateinit var sampler: FixedRateSampler<PoseFrame>
    private lateinit var tvDiscovery: TvDiscovery
    @Volatile private var udpSender: UdpSender? = null

    private val cameraRate = RateMeter()
    private val poseRate = RateMeter()
    private val sendRate = RateMeter()
    private val uiHandler = Handler(Looper.getMainLooper())

    @Volatile private var lensFacing = CameraSelector.LENS_FACING_FRONT
    private var preview: Preview? = null
    private var analysis: ImageAnalysis? = null
    // Reused across frames; only touched on the analyzer thread.
    private var frameBitmap: Bitmap? = null
    // Camera bound at the low resolution because the phone is hot.
    @Volatile private var hotCamera = false
    private val coolCamera = Runnable {
        if (hotCamera && handThrottle.heat == HandThrottle.Heat.NORMAL) {
            hotCamera = false
            startCamera()
        }
    }
    @Volatile private var latencyMs = 0L
    @Volatile private var configLabel = ""
    @Volatile private var errorMessage: String? = null
    @Volatile private var connectionStatus = ""
    @Volatile private var handsEnabled = true
    private val handThrottle = HandThrottle()
    private var handFrame = 0L
    // Lazy so the API 29 listener class is only loaded on devices that have it.
    private val thermalListener by lazy {
        PowerManager.OnThermalStatusChangedListener { status -> onHeat(HandThrottle.heatFor(status)) }
    }

    // Turning straight from one landscape side to the other does not recreate the activity or
    // change the configuration, so the use cases' rotation is updated from here.
    private val displayListener = object : DisplayManager.DisplayListener {
        override fun onDisplayChanged(displayId: Int) {
            val display = previewView.display ?: return
            if (display.displayId != displayId) return
            analysis?.targetRotation = display.rotation
            preview?.targetRotation = display.rotation
        }

        override fun onDisplayAdded(displayId: Int) = Unit
        override fun onDisplayRemoved(displayId: Int) = Unit
    }
    @Volatile private var lastPose: List<NormalizedLandmark>? = null

    private val requestCameraPermission =
        registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
            if (granted) startCamera() else statsText.setText(R.string.camera_permission_denied)
        }

    private val statsUpdater = object : Runnable {
        override fun run() {
            statsText.text = errorMessage ?: if (statsCollapsed) connectionStatus else getString(
                R.string.stats,
                cameraRate.perSecond(),
                poseRate.perSecond(),
                latencyMs,
                sendRate.perSecond(),
                configLabel,
                handsLabel(),
                connectionStatus,
            )
            handThrottle.update(cameraRate.perSecond(), poseRate.perSecond(), SystemClock.uptimeMillis())
            guideText.text = getString(guideMessage())
            uiHandler.postDelayed(this, STATS_INTERVAL_MS)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_main)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)

        previewView = findViewById(R.id.preview)
        overlay = findViewById(R.id.overlay)
        statsText = findViewById(R.id.stats)
        guideText = findViewById(R.id.guide)
        topBar = findViewById(R.id.top_bar)
        applyOrientation(resources.configuration)
        // Edge to edge is forced from target SDK 35, so keep the controls clear of bars and cutouts.
        ViewCompat.setOnApplyWindowInsetsListener(findViewById(R.id.controls)) { v, insets ->
            val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout())
            v.setPadding(bars.left, bars.top, bars.right, bars.bottom)
            insets
        }
        statsCollapsed = prefs.getBoolean(PREF_STATS_COLLAPSED, false)
        statsText.setOnClickListener {
            statsCollapsed = !statsCollapsed
            prefs.edit().putBoolean(PREF_STATS_COLLAPSED, statsCollapsed).apply()
        }
        lensFacing = prefs.getInt(PREF_LENS, CameraSelector.LENS_FACING_FRONT)
        sensorManager = getSystemService(SENSOR_SERVICE) as SensorManager
        findViewById<Button>(R.id.placement_help).setOnClickListener { showPlacementHelp() }
        if (!prefs.getBoolean(PREF_HELP_SHOWN, false)) {
            prefs.edit().putBoolean(PREF_HELP_SHOWN, true).apply()
            showPlacementHelp()
        }
        findViewById<Button>(R.id.switch_camera).setOnClickListener {
            lensFacing = if (lensFacing == CameraSelector.LENS_FACING_BACK) {
                CameraSelector.LENS_FACING_FRONT
            } else {
                CameraSelector.LENS_FACING_BACK
            }
            prefs.edit().putInt(PREF_LENS, lensFacing).apply()
            startCamera()
        }
        findViewById<Button>(R.id.manual_connect).setOnClickListener { showManualConnectDialog() }
        // Hands can be compared off with: adb shell am start -n <package>/.MainActivity --es hands off
        // (only for that run; otherwise the last choice is kept).
        handsEnabled = intent.getStringExtra("hands")?.let { it != "off" } ?: prefs.getBoolean(PREF_HANDS, true)
        val handsButton = findViewById<Button>(R.id.toggle_hands)
        handsButton.setText(if (handsEnabled) R.string.hands_on else R.string.hands_off)
        handsButton.setOnClickListener {
            handsEnabled = !handsEnabled
            prefs.edit().putBoolean(PREF_HANDS, handsEnabled).apply()
            handsButton.setText(if (handsEnabled) R.string.hands_on else R.string.hands_off)
            // The hands need the sharper camera frame; without them the pose gets by with less.
            startCamera()
        }

        analysisExecutor = Executors.newSingleThreadExecutor()
        // Lite is the default: on device its world landmarks drive the avatar far better than
        // full's. Compare with: adb shell am start -n <package>/.MainActivity --es model full
        val full = intent.getStringExtra("model") == "full"
        val startModel = if (full) PoseTracker.Model.FULL else PoseTracker.Model.LITE
        tracker = PoseTracker(applicationContext, this, startModel)
        handTracker = HandTracker(applicationContext)
        analysisExecutor.execute {
            tracker.start()
            handTracker.start()
        }

        sampler = FixedRateSampler(SEND_RATE_HZ) { frame ->
            sendRate.tick()
            udpSender?.send(frame.result, frame.imageWidth, frame.imageHeight, frame.hands)
        }
        sampler.start()

        connectionStatus = getString(R.string.tv_searching)
        tvDiscovery = TvDiscovery(this) { address, port -> runOnUiThread { connectTo(address, port) } }
        tvDiscovery.start()
        savedTvAddress()?.let { connectTo(it, TV_PORT) }

        if (ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) {
            startCamera()
        } else {
            requestCameraPermission.launch(Manifest.permission.CAMERA)
        }
    }

    override fun onStart() {
        super.onStart()
        getSystemService(DisplayManager::class.java).registerDisplayListener(displayListener, uiHandler)
    }

    override fun onStop() {
        getSystemService(DisplayManager::class.java).unregisterDisplayListener(displayListener)
        super.onStop()
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        applyOrientation(newConfig)
    }

    /** Stats and hint side by side in landscape, where the screen is too low to stack them. */
    private fun applyOrientation(config: Configuration) {
        val landscape = config.orientation == Configuration.ORIENTATION_LANDSCAPE
        topBar.orientation = if (landscape) LinearLayout.HORIZONTAL else LinearLayout.VERTICAL
        (guideText.layoutParams as LinearLayout.LayoutParams).apply {
            topMargin = if (landscape) 0 else dp(12)
            marginStart = if (landscape) dp(12) else 0
            guideText.layoutParams = this
        }
    }

    private fun dp(value: Int) = (value * resources.displayMetrics.density).toInt()

    /** A hot phone drops to the low camera resolution; it goes back once cool for a while. */
    private fun onHeat(heat: HandThrottle.Heat) {
        handThrottle.heat = heat
        uiHandler.removeCallbacks(coolCamera)
        if (heat == HandThrottle.Heat.HOT && !hotCamera) {
            hotCamera = true
            startCamera()
        } else if (heat == HandThrottle.Heat.NORMAL && hotCamera) {
            uiHandler.postDelayed(coolCamera, COOL_DOWN_MS)
        }
    }

    override fun onResume() {
        super.onResume()
        uiHandler.post(statsUpdater)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            getSystemService(PowerManager::class.java).addThermalStatusListener(mainExecutor, thermalListener)
        }
        // Gravity is the filtered accelerometer; fall back to the raw one where it is missing.
        val sensor = sensorManager.getDefaultSensor(Sensor.TYPE_GRAVITY)
            ?: sensorManager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
        sensor?.let { sensorManager.registerListener(this, it, SensorManager.SENSOR_DELAY_UI) }
    }

    override fun onPause() {
        uiHandler.removeCallbacks(statsUpdater)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            getSystemService(PowerManager::class.java).removeThermalStatusListener(thermalListener)
        }
        uiHandler.removeCallbacks(coolCamera)
        sensorManager.unregisterListener(this)
        super.onPause()
    }

    override fun onDestroy() {
        sampler.stop()
        udpSender?.close()
        tvDiscovery.stop()
        analysisExecutor.execute {
            tracker.close()
            handTracker.close()
        }
        analysisExecutor.shutdown()
        super.onDestroy()
    }

    private fun startCamera() {
        val providerFuture = ProcessCameraProvider.getInstance(this)
        providerFuture.addListener({
            // Same aspect ratio for preview and analysis so the overlay lines up with the preview.
            val aspectRatio = AspectRatioStrategy.RATIO_4_3_FALLBACK_AUTO_STRATEGY
            val rotation = previewView.display?.rotation
            val preview = Preview.Builder()
                .setResolutionSelector(ResolutionSelector.Builder().setAspectRatioStrategy(aspectRatio).build())
                .apply { rotation?.let { setTargetRotation(it) } }
                .build()
                .also { it.setSurfaceProvider(previewView.surfaceProvider) }

            val analysisResolution = ResolutionSelector.Builder()
                .setAspectRatioStrategy(aspectRatio)
                .setResolutionStrategy(
                    ResolutionStrategy(
                        if (handsEnabled && !hotCamera) Size(1280, 960) else Size(640, 480),
                        ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER,
                    ),
                )
                .build()
            val analysis = ImageAnalysis.Builder()
                .setResolutionSelector(analysisResolution)
                .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_RGBA_8888)
                .apply { rotation?.let { setTargetRotation(it) } }
                .build()
                .also { it.setAnalyzer(analysisExecutor, ::analyze) }

            val selector = CameraSelector.Builder().requireLensFacing(lensFacing).build()
            val provider = providerFuture.get()
            provider.unbindAll()
            this.preview = preview
            this.analysis = analysis
            try {
                provider.bindToLifecycle(this, selector, preview, analysis)
            } catch (e: Exception) {
                errorMessage = getString(R.string.camera_unavailable)
            }
        }, ContextCompat.getMainExecutor(this))
    }

    private fun analyze(image: ImageProxy) {
        cameraRate.tick()
        overlay.mirrored = lensFacing == CameraSelector.LENS_FACING_FRONT
        val rotation = image.imageInfo.rotationDegrees
        val source = image.use { copyFrame(it) }
        val upright = toUprightBitmap(source, rotation)
        // MediaPipe keeps the bitmap after detectAsync returns, so it never gets the reused one.
        tracker.detect(if (upright === frameBitmap) upright.copy(Bitmap.Config.ARGB_8888, false) else upright)
        if (!handsEnabled || handThrottle.interval == 0) {
            // Clears here, on the analyzer thread, so a running frame can't put old squares back.
            overlay.setCrops(emptyList(), BooleanArray(0))
            return
        }
        // The throttle skips frames when the pose falls behind and pauses hands on a hot phone.
        if (handThrottle.shouldRun(handFrame++)) {
            handTracker.detect(source, rotation, lastPose)
            overlay.setCrops(handTracker.crops, handTracker.found, handTracker.imagePoints)
        }
    }

    /**
     * Copies the frame into a bitmap kept across frames, instead of a new 1280x960 one each
     * time. Only read synchronously within [analyze]. Rows with padding fall back to toBitmap.
     */
    private fun copyFrame(image: ImageProxy): Bitmap {
        val plane = image.planes[0]
        if (plane.pixelStride != 4 || plane.rowStride != image.width * 4) return image.toBitmap()
        val bitmap = frameBitmap?.takeIf { it.width == image.width && it.height == image.height }
            ?: Bitmap.createBitmap(image.width, image.height, Bitmap.Config.ARGB_8888).also { frameBitmap = it }
        plane.buffer.rewind()
        bitmap.copyPixelsFromBuffer(plane.buffer)
        return bitmap
    }

    /**
     * Rotates the camera frame so the person is upright, scaled down to what the pose model
     * needs. It is not mirrored, so MediaPipe sees the real scene and its left/right landmarks
     * are the person's real left/right. The overlay and the TV do their own mirroring.
     */
    private fun toUprightBitmap(source: Bitmap, rotation: Int): Bitmap {
        val scale = minOf(1f, POSE_INPUT_SIZE.toFloat() / maxOf(source.width, source.height))
        if (rotation == 0 && scale == 1f) return source
        val matrix = Matrix().apply {
            postRotate(rotation.toFloat())
            postScale(scale, scale)
        }
        return Bitmap.createBitmap(source, 0, 0, source.width, source.height, matrix, true)
    }

    private fun handsLabel(): String {
        if (!handsEnabled) return getString(R.string.hands_stats_off)
        val interval = handThrottle.interval
        if (interval == 0) return getString(R.string.hands_stats_hot)
        val found = handTracker.found
        val label = getString(R.string.hands_stats, handTracker.rate.perSecond(), found.count { it })
        return if (interval > 1) getString(R.string.hands_stats_every, label, interval) else label
    }

    override fun onPose(result: PoseLandmarkerResult, imageWidth: Int, imageHeight: Int, latencyMs: Long) {
        poseRate.tick()
        this.latencyMs = latencyMs
        overlay.setPose(result, imageWidth, imageHeight)
        framing = PlacementCheck.framing(
            result.landmarks().firstOrNull().orEmpty().map {
                PlacementCheck.Point(it.x(), it.y(), it.visibility().orElse(1f))
            },
        )
        lastPose = result.landmarks().firstOrNull()
        val maxAge = HandThrottle.maxHandAgeMs(handThrottle.interval, cameraRate.perSecond())
        val hands = handTracker.latest?.takeIf {
            handsEnabled && SystemClock.uptimeMillis() - it.timestampMs < maxAge
        }
        if (result.worldLandmarks().isNotEmpty()) sampler.offer(PoseFrame(result, imageWidth, imageHeight, hands))
    }

    override fun onConfigChanged(model: PoseTracker.Model, delegate: Delegate) {
        configLabel = "${model.name.lowercase()} · ${delegate.name}"
        errorMessage = null
    }

    override fun onError(message: String) {
        errorMessage = message
    }

    override fun onSensorChanged(event: SensorEvent) {
        val (x, y, z) = event.values
        pitch = PlacementCheck.cameraPitch(x, y, z, lensFacing == CameraSelector.LENS_FACING_FRONT)
    }

    override fun onAccuracyChanged(sensor: Sensor, accuracy: Int) = Unit

    /** Phone tilt first, since the framing can't be fixed while the camera points wrong. */
    private fun guideMessage(): Int {
        when (pitch?.let { PlacementCheck.tilt(it) }) {
            PlacementCheck.Tilt.CAMERA_POINTS_UP -> return R.string.guide_points_up
            PlacementCheck.Tilt.CAMERA_POINTS_DOWN -> return R.string.guide_points_down
            PlacementCheck.Tilt.FLAT -> return R.string.guide_flat
            else -> Unit
        }
        return when (framing) {
            // Only "ready" once there is a TV to play on.
            PlacementCheck.Framing.OK -> if (udpSender != null) R.string.guide_ready else R.string.tv_searching
            PlacementCheck.Framing.NO_PLAYER -> R.string.guide_no_player
            PlacementCheck.Framing.MOVE_BACK -> R.string.guide_move_back
            PlacementCheck.Framing.SHOW_FEET -> R.string.guide_show_feet
            PlacementCheck.Framing.SHOW_HEAD -> R.string.guide_show_head
            PlacementCheck.Framing.MOVE_CLOSER -> R.string.guide_move_closer
            PlacementCheck.Framing.STEP_LEFT -> R.string.guide_step_left
            PlacementCheck.Framing.STEP_RIGHT -> R.string.guide_step_right
        }
    }

    private fun showPlacementHelp() {
        AlertDialog.Builder(this)
            .setTitle(R.string.placement_help_title)
            .setMessage(R.string.placement_help_text)
            .setPositiveButton(android.R.string.ok, null)
            .show()
    }

    private fun showManualConnectDialog() {
        val input = EditText(this).apply {
            hint = getString(R.string.tv_address_hint)
            setSingleLine(true)
            setText(prefs.getString(PREF_TV_IP, ""))
        }
        AlertDialog.Builder(this)
            .setTitle(R.string.connect_manually)
            .setView(input)
            .setPositiveButton(R.string.connect) { _, _ ->
                val ip = input.text.toString().trim()
                // Literal IPs only: getByName would do a blocking DNS lookup for host names.
                if (IP_PATTERN.matches(ip)) {
                    connectTo(InetAddress.getByName(ip), TV_PORT)
                } else {
                    connectionStatus = getString(R.string.tv_invalid_address, ip)
                }
            }
            .setNegativeButton(android.R.string.cancel, null)
            .show()
    }

    private val prefs by lazy { getSharedPreferences("motion_play", MODE_PRIVATE) }

    private fun savedTvAddress(): InetAddress? =
        prefs.getString(PREF_TV_IP, null)?.takeIf { IP_PATTERN.matches(it) }?.let { InetAddress.getByName(it) }

    private fun connectTo(address: InetAddress, port: Int) {
        val current = udpSender
        if (current != null && current.address == address && current.port == port) return
        udpSender = UdpSender(address, port)
        current?.close()
        connectionStatus = getString(R.string.tv_connected, "${address.hostAddress}:$port")
        prefs.edit().putString(PREF_TV_IP, address.hostAddress).apply()
    }

    private companion object {
        const val SEND_RATE_HZ = 30
        const val POSE_INPUT_SIZE = 640
        const val COOL_DOWN_MS = 30_000L
        const val STATS_INTERVAL_MS = 500L
        const val TV_PORT = 5005
        const val PREF_TV_IP = "tv_ip"
        const val PREF_HELP_SHOWN = "placement_help_shown"
        const val PREF_LENS = "lens_facing"
        const val PREF_HANDS = "hands_enabled"
        const val PREF_STATS_COLLAPSED = "stats_collapsed"
        val IP_PATTERN = Regex("""\d{1,3}(\.\d{1,3}){3}""")
    }
}
