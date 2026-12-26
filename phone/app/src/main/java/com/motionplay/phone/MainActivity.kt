package com.motionplay.phone

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Matrix
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.provider.Settings
import android.text.InputType
import android.util.Log
import android.util.Size
import android.view.View
import android.view.WindowManager
import android.widget.Button
import android.widget.EditText
import android.widget.TextView
import android.widget.Toast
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
    private lateinit var allowCameraButton: Button
    private lateinit var switchCameraButton: Button
    private lateinit var sensorManager: SensorManager
    @Volatile private var framing = PlacementCheck.Framing.NO_PLAYER
    @Volatile private var pitch: Double? = null

    private lateinit var analysisExecutor: ExecutorService
    private lateinit var tracker: PoseTracker
    private lateinit var handTracker: HandTracker
    private lateinit var sampler: FixedRateSampler<PoseFrame>
    private lateinit var tvDiscovery: TvDiscovery
    private lateinit var wifiNetwork: WifiNetwork
    @Volatile private var udpSender: UdpSender? = null
    // Main thread only.
    private val tvSelector = TvSelector<Tv>()
    // The target came from the "Connect to TV" dialog, now or in an earlier session.
    private var typedAddress = false

    private val cameraRate = RateMeter()
    private val poseRate = RateMeter()
    private val sendRate = RateMeter()
    private val uiHandler = Handler(Looper.getMainLooper())

    @Volatile private var lensFacing = CameraSelector.LENS_FACING_FRONT
    @Volatile private var latencyMs = 0L
    @Volatile private var configLabel = ""
    private val errors = ErrorState()
    // Main thread only.
    private var permissionMissing = false
    private var cameraStarted = false
    @Volatile private var handsEnabled = true
    private val handThrottle = HandThrottle()
    private var handFrame = 0L
    // Lazy so the API 29 listener class is only loaded on devices that have it.
    private val thermalListener by lazy {
        PowerManager.OnThermalStatusChangedListener { status -> handThrottle.heat = HandThrottle.heatFor(status) }
    }
    @Volatile private var lastPose: List<NormalizedLandmark>? = null

    private val requestCameraPermission =
        registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
            permissionMissing = !granted
            if (granted) startCamera()
        }

    private val statsUpdater = object : Runnable {
        override fun run() {
            val link = currentLink()
            statsText.text = errors.message ?: getString(
                R.string.stats,
                cameraRate.perSecond(),
                poseRate.perSecond(),
                latencyMs,
                sendRate.perSecond(),
                configLabel,
                handsLabel(),
                connectionStatus(link),
            )
            handThrottle.update(cameraRate.perSecond(), poseRate.perSecond(), SystemClock.uptimeMillis())
            guideText.text = getString(guideMessage(link))
            allowCameraButton.visibility = if (permissionMissing) View.VISIBLE else View.GONE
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
        allowCameraButton = findViewById(R.id.allow_camera)
        allowCameraButton.setOnClickListener { askForCamera() }
        switchCameraButton = findViewById(R.id.switch_camera)
        sensorManager = getSystemService(SENSOR_SERVICE) as SensorManager
        findViewById<Button>(R.id.placement_help).setOnClickListener { showPlacementHelp() }
        if (!prefs.getBoolean(PREF_HELP_SHOWN, false)) {
            prefs.edit().putBoolean(PREF_HELP_SHOWN, true).apply()
            showPlacementHelp()
        }
        switchCameraButton.setOnClickListener {
            val previous = lensFacing
            lensFacing = otherLens(previous)
            startCamera(fallbackLens = previous)
        }
        findViewById<Button>(R.id.manual_connect).setOnClickListener { showManualConnectDialog() }
        // Hands can be compared off with: adb shell am start -n <package>/.MainActivity --es hands off
        handsEnabled = intent.getStringExtra("hands") != "off"
        val handsButton = findViewById<Button>(R.id.toggle_hands)
        handsButton.setText(if (handsEnabled) R.string.hands_on else R.string.hands_off)
        handsButton.setOnClickListener {
            handsEnabled = !handsEnabled
            handsButton.setText(if (handsEnabled) R.string.hands_on else R.string.hands_off)
            overlay.setCrops(emptyList(), BooleanArray(0))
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
            // Only count what really left the phone.
            if (udpSender?.send(frame.result, frame.imageWidth, frame.imageHeight, frame.hands) == true) sendRate.tick()
        }

        tvDiscovery = TvDiscovery(this) { address, port -> runOnUiThread { onBeacon(Tv(address, port)) } }
        wifiNetwork = WifiNetwork(this) { runOnUiThread { updateSender() } }
        savedTvAddress()?.let { address ->
            typedAddress = prefs.getBoolean(PREF_TV_IP_TYPED, false)
            tvSelector.choose(Tv(address, TV_PORT), manual = false, now = SystemClock.uptimeMillis())
            updateSender()
        }

        if (hasCameraPermission()) {
            startCamera()
        } else {
            permissionMissing = true
            // After a rotation the dialog is either still showing or was already answered.
            if (savedInstanceState == null) requestCameraPermission.launch(Manifest.permission.CAMERA)
        }
    }

    // Discovery, the Wi-Fi watch and the send clock only run while the app is visible, so a
    // backgrounded app does not hold the multicast lock or wake the phone 30 times a second.
    override fun onStart() {
        super.onStart()
        wifiNetwork.start()
        tvDiscovery.start()
        sampler.start()
    }

    override fun onStop() {
        sampler.stop()
        tvDiscovery.stop()
        wifiNetwork.stop()
        super.onStop()
    }

    override fun onResume() {
        super.onResume()
        // The permission may have been granted in the system settings meanwhile.
        if (hasCameraPermission()) {
            permissionMissing = false
            if (!cameraStarted) startCamera()
        }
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
        sensorManager.unregisterListener(this)
        super.onPause()
    }

    override fun onDestroy() {
        udpSender?.close()
        udpSender = null
        analysisExecutor.execute {
            tracker.close()
            handTracker.close()
        }
        analysisExecutor.shutdown()
        super.onDestroy()
    }

    private fun hasCameraPermission() =
        ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED

    /** The dialog while Android still shows it, else the app's settings page. */
    private fun askForCamera() {
        if (shouldShowRequestPermissionRationale(Manifest.permission.CAMERA)) {
            requestCameraPermission.launch(Manifest.permission.CAMERA)
        } else {
            startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null)))
        }
    }

    private fun otherLens(lens: Int) =
        if (lens == CameraSelector.LENS_FACING_BACK) CameraSelector.LENS_FACING_FRONT else CameraSelector.LENS_FACING_BACK

    private fun selectorFor(lens: Int) = CameraSelector.Builder().requireLensFacing(lens).build()

    /** [fallbackLens]: the lens to go back to if this one cannot be opened (a lens switch). */
    private fun startCamera(fallbackLens: Int? = null) {
        if (!hasCameraPermission()) return
        cameraStarted = true
        val providerFuture = ProcessCameraProvider.getInstance(this)
        providerFuture.addListener({
            if (isDestroyed) return@addListener
            // Same aspect ratio for preview and analysis so the overlay lines up with the preview.
            val aspectRatio = AspectRatioStrategy.RATIO_4_3_FALLBACK_AUTO_STRATEGY
            val preview = Preview.Builder()
                .setResolutionSelector(ResolutionSelector.Builder().setAspectRatioStrategy(aspectRatio).build())
                .build()
                .also { it.setSurfaceProvider(previewView.surfaceProvider) }

            val analysisResolution = ResolutionSelector.Builder()
                .setAspectRatioStrategy(aspectRatio)
                .setResolutionStrategy(
                    ResolutionStrategy(
                        if (handsEnabled) Size(1280, 960) else Size(640, 480),
                        ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER,
                    ),
                )
                .build()
            val analysis = ImageAnalysis.Builder()
                .setResolutionSelector(analysisResolution)
                .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_RGBA_8888)
                .build()
                .also { it.setAnalyzer(analysisExecutor, ::analyze) }

            try {
                // get() throws if CameraX cannot start at all (no camera, blocked by policy).
                val provider = providerFuture.get()
                val hasOther = runCatching { provider.hasCamera(selectorFor(otherLens(lensFacing))) }.getOrDefault(false)
                if (!runCatching { provider.hasCamera(selectorFor(lensFacing)) }.getOrDefault(false) && hasOther) {
                    lensFacing = otherLens(lensFacing)
                }
                val bothLenses = hasOther && runCatching { provider.hasCamera(selectorFor(lensFacing)) }.getOrDefault(false)
                switchCameraButton.visibility = if (bothLenses) View.VISIBLE else View.GONE
                provider.unbindAll()
                provider.bindToLifecycle(this, selectorFor(lensFacing), preview, analysis)
                errors.camera = null
            } catch (e: Exception) {
                Log.w(TAG, "Camera start failed", e)
                if (fallbackLens != null && fallbackLens != lensFacing) {
                    // Keep the lens that worked rather than leaving the preview black.
                    Toast.makeText(this, R.string.camera_unavailable, Toast.LENGTH_SHORT).show()
                    lensFacing = fallbackLens
                    startCamera()
                } else {
                    errors.camera = getString(R.string.camera_unavailable)
                }
            }
        }, ContextCompat.getMainExecutor(this))
    }

    private fun analyze(image: ImageProxy) {
        cameraRate.tick()
        overlay.mirrored = lensFacing == CameraSelector.LENS_FACING_FRONT
        val rotation = image.imageInfo.rotationDegrees
        val source = image.use { it.toBitmap() }
        tracker.detect(toUprightBitmap(source, rotation))
        // The throttle skips frames when the pose falls behind and pauses hands on a hot phone.
        if (handsEnabled && handThrottle.shouldRun(handFrame++)) {
            handTracker.detect(source, rotation, lastPose)
            overlay.setCrops(handTracker.crops, handTracker.found, handTracker.imagePoints)
        }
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
        if (!handTracker.available) return getString(R.string.hands_stats_failed)
        val interval = handThrottle.interval
        if (interval == 0) return getString(R.string.hands_stats_hot)
        val found = handTracker.found
        val label = getString(R.string.hands_stats, handTracker.rate.perSecond(), found.count { it })
        return if (interval > 1) getString(R.string.hands_stats_every, label, interval) else label
    }

    override fun onPose(result: PoseLandmarkerResult, imageWidth: Int, imageHeight: Int, latencyMs: Long) {
        poseRate.tick()
        errors.pose = null
        this.latencyMs = latencyMs
        overlay.setPose(result, imageWidth, imageHeight)
        framing = PlacementCheck.framing(
            result.landmarks().firstOrNull().orEmpty().map {
                PlacementCheck.Point(it.x(), it.y(), it.visibility().orElse(1f))
            },
        )
        lastPose = result.landmarks().firstOrNull()
        val hands = handTracker.latest?.takeIf {
            handsEnabled && SystemClock.uptimeMillis() - it.timestampMs < HAND_MAX_AGE_MS
        }
        if (result.worldLandmarks().isNotEmpty()) sampler.offer(PoseFrame(result, imageWidth, imageHeight, hands))
    }

    override fun onConfigChanged(model: PoseTracker.Model, delegate: Delegate) {
        configLabel = "${model.name.lowercase()} · ${delegate.name}"
        errors.pose = null
    }

    override fun onError(message: String) {
        errors.pose = message
    }

    override fun onSensorChanged(event: SensorEvent) {
        val (x, y, z) = event.values
        pitch = PlacementCheck.cameraPitch(x, y, z, lensFacing == CameraSelector.LENS_FACING_FRONT)
    }

    override fun onAccuracyChanged(sensor: Sensor, accuracy: Int) = Unit

    /**
     * The camera permission first, then the phone tilt, since the framing can't be fixed while
     * the camera points wrong.
     */
    private fun guideMessage(link: TvLink): Int {
        if (permissionMissing) return R.string.camera_permission_denied
        when (pitch?.let { PlacementCheck.tilt(it) }) {
            PlacementCheck.Tilt.CAMERA_POINTS_UP -> return R.string.guide_points_up
            PlacementCheck.Tilt.CAMERA_POINTS_DOWN -> return R.string.guide_points_down
            PlacementCheck.Tilt.FLAT -> return R.string.guide_flat
            else -> Unit
        }
        return when (framing) {
            // Only "ready" once there is a TV to play on.
            PlacementCheck.Framing.OK -> when (link) {
                TvLink.CONNECTED -> R.string.guide_ready
                TvLink.WAITING -> R.string.guide_start_tv
                TvLink.SEARCHING -> R.string.tv_searching
            }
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

    /** Lists the TVs heard when there are several, else asks for an address. */
    private fun showManualConnectDialog() {
        val tvs = tvSelector.recent(SystemClock.uptimeMillis())
        if (tvs.size < 2) {
            showAddressDialog()
            return
        }
        val labels = tvs.map { it.address.hostAddress.orEmpty() } + getString(R.string.tv_enter_address)
        AlertDialog.Builder(this)
            .setTitle(R.string.tv_pick)
            .setItems(labels.toTypedArray()) { _, which ->
                if (which < tvs.size) pickTv(tvs[which]) else showAddressDialog()
            }
            .setNegativeButton(android.R.string.cancel, null)
            .show()
    }

    private fun showAddressDialog() {
        val input = EditText(this).apply {
            hint = getString(R.string.tv_address_hint)
            setSingleLine(true)
            // Digits and a dot.
            inputType = InputType.TYPE_CLASS_PHONE
            setText(prefs.getString(PREF_TV_IP, ""))
        }
        val builder = AlertDialog.Builder(this)
            .setTitle(R.string.connect_manually)
            .setView(input)
            .setPositiveButton(R.string.connect, null)
            .setNegativeButton(android.R.string.cancel, null)
        if (tvSelector.manual) {
            builder.setNeutralButton(R.string.tv_find_automatically) { _, _ -> tvSelector.clearManual() }
        }
        val dialog = builder.create()
        dialog.setOnShowListener {
            // Set here so an invalid address keeps the dialog open.
            dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener {
                val ip = input.text.toString().trim()
                val bytes = parseIpv4(ip)
                if (bytes == null) {
                    input.error = getString(R.string.tv_invalid_address, ip)
                } else {
                    pickTv(Tv(InetAddress.getByAddress(bytes), TV_PORT))
                    dialog.dismiss()
                }
            }
        }
        dialog.show()
    }

    private val prefs by lazy { getSharedPreferences("motion_play", MODE_PRIVATE) }

    private fun savedTvAddress(): InetAddress? =
        prefs.getString(PREF_TV_IP, null)?.let { parseIpv4(it) }?.let { InetAddress.getByAddress(it) }

    /** The user's choice wins over beacons until they clear it or the app restarts. */
    private fun pickTv(tv: Tv) {
        tvSelector.choose(tv, manual = true, now = SystemClock.uptimeMillis())
        typedAddress = true
        saveTarget(tv)
        updateSender()
    }

    private fun onBeacon(tv: Tv) {
        if (isDestroyed) return
        val switched = tvSelector.heard(tv, SystemClock.uptimeMillis()) ?: return
        typedAddress = false
        saveTarget(switched)
        updateSender()
    }

    private fun saveTarget(tv: Tv) {
        prefs.edit()
            .putString(PREF_TV_IP, tv.address.hostAddress)
            .putBoolean(PREF_TV_IP_TYPED, typedAddress)
            .apply()
    }

    /** Makes the sender match the chosen TV and the current Wi-Fi network. */
    private fun updateSender() {
        if (isDestroyed) return
        val tv = tvSelector.current ?: return
        val network = wifiNetwork.network
        val current = udpSender
        // A socket bound to a lost network does not recover, so a new network needs a new one.
        if (current != null && current.address == tv.address && current.port == tv.port && current.network == network) return
        udpSender = UdpSender(tv.address, tv.port, network)
        current?.close()
    }

    private fun currentLink(): TvLink {
        val tv = tvSelector.current
        val heard = tv?.let { tvSelector.lastHeard(it) }
        return tvLink(
            hasSender = udpSender != null,
            manual = typedAddress,
            msSinceBeacon = heard?.let { SystemClock.uptimeMillis() - it },
        )
    }

    private fun connectionStatus(link: TvLink): String {
        val sender = udpSender ?: return getString(R.string.tv_searching)
        val target = "${sender.address.hostAddress}:${sender.port}"
        if (sender.failing) return getString(R.string.tv_unreachable, target)
        val confirmed = tvSelector.current?.let { tvSelector.lastHeard(it) }
            ?.let { SystemClock.uptimeMillis() - it < TV_BEACON_TIMEOUT_MS } == true
        return when {
            link == TvLink.WAITING -> getString(R.string.tv_waiting, target)
            confirmed -> getString(R.string.tv_connected, target)
            else -> getString(R.string.tv_not_confirmed, target)
        }
    }

    /** Where the TV app listens for poses. */
    private data class Tv(val address: InetAddress, val port: Int)

    private companion object {
        const val TAG = "MainActivity"
        const val SEND_RATE_HZ = 30
        const val POSE_INPUT_SIZE = 640
        const val HAND_MAX_AGE_MS = 200L
        const val STATS_INTERVAL_MS = 500L
        const val TV_PORT = 5005
        const val PREF_TV_IP = "tv_ip"
        const val PREF_TV_IP_TYPED = "tv_ip_typed"
        const val PREF_HELP_SHOWN = "placement_help_shown"
    }
}
