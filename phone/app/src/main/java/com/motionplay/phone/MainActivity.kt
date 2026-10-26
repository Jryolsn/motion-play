package com.motionplay.phone

import android.Manifest
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Matrix
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.Size
import android.view.WindowManager
import android.widget.Button
import android.widget.EditText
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
import com.google.mediapipe.tasks.core.Delegate
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarkerResult
import java.net.InetAddress
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

class MainActivity : AppCompatActivity(), PoseTracker.Listener {

    private lateinit var previewView: PreviewView
    private lateinit var overlay: OverlayView
    private lateinit var statsText: TextView

    private lateinit var analysisExecutor: ExecutorService
    private lateinit var tracker: PoseTracker
    private lateinit var sampler: FixedRateSampler<PoseFrame>
    private lateinit var tvDiscovery: TvDiscovery
    @Volatile private var udpSender: UdpSender? = null

    private val cameraRate = RateMeter()
    private val poseRate = RateMeter()
    private val sendRate = RateMeter()
    private val uiHandler = Handler(Looper.getMainLooper())

    @Volatile private var lensFacing = CameraSelector.LENS_FACING_FRONT
    @Volatile private var latencyMs = 0L
    @Volatile private var configLabel = ""
    @Volatile private var errorMessage: String? = null
    @Volatile private var connectionStatus = ""

    private val requestCameraPermission =
        registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
            if (granted) startCamera() else statsText.setText(R.string.camera_permission_denied)
        }

    private val statsUpdater = object : Runnable {
        override fun run() {
            statsText.text = errorMessage ?: getString(
                R.string.stats,
                cameraRate.perSecond(),
                poseRate.perSecond(),
                latencyMs,
                sendRate.perSecond(),
                configLabel,
                connectionStatus,
            )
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
        findViewById<Button>(R.id.switch_camera).setOnClickListener {
            lensFacing = if (lensFacing == CameraSelector.LENS_FACING_BACK) {
                CameraSelector.LENS_FACING_FRONT
            } else {
                CameraSelector.LENS_FACING_BACK
            }
            startCamera()
        }
        findViewById<Button>(R.id.manual_connect).setOnClickListener { showManualConnectDialog() }

        analysisExecutor = Executors.newSingleThreadExecutor()
        // Lite is the default: on device its world landmarks drive the avatar far better than
        // full's. Compare with: adb shell am start -n <package>/.MainActivity --es model full
        val full = intent.getStringExtra("model") == "full"
        val startModel = if (full) PoseTracker.Model.FULL else PoseTracker.Model.LITE
        tracker = PoseTracker(applicationContext, this, startModel)
        analysisExecutor.execute { tracker.start() }

        sampler = FixedRateSampler(SEND_RATE_HZ) { frame ->
            sendRate.tick()
            udpSender?.send(frame.result, frame.imageWidth, frame.imageHeight)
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

    override fun onResume() {
        super.onResume()
        uiHandler.post(statsUpdater)
    }

    override fun onPause() {
        uiHandler.removeCallbacks(statsUpdater)
        super.onPause()
    }

    override fun onDestroy() {
        sampler.stop()
        udpSender?.close()
        tvDiscovery.stop()
        analysisExecutor.execute { tracker.close() }
        analysisExecutor.shutdown()
        super.onDestroy()
    }

    private fun startCamera() {
        val providerFuture = ProcessCameraProvider.getInstance(this)
        providerFuture.addListener({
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
                        Size(640, 480),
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

            val selector = CameraSelector.Builder().requireLensFacing(lensFacing).build()
            val provider = providerFuture.get()
            provider.unbindAll()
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
        tracker.detect(image.use { toUprightBitmap(it) })
    }

    /**
     * Rotates the camera frame so the person is upright. It is not mirrored, so MediaPipe sees
     * the real scene and its left/right landmarks are the person's real left/right. The overlay
     * and the TV do their own mirroring.
     */
    private fun toUprightBitmap(image: ImageProxy): Bitmap {
        val source = image.toBitmap()
        val rotation = image.imageInfo.rotationDegrees
        if (rotation == 0) return source
        val matrix = Matrix().apply { postRotate(rotation.toFloat()) }
        return Bitmap.createBitmap(source, 0, 0, source.width, source.height, matrix, true)
    }

    override fun onPose(result: PoseLandmarkerResult, imageWidth: Int, imageHeight: Int, latencyMs: Long) {
        poseRate.tick()
        this.latencyMs = latencyMs
        overlay.setPose(result, imageWidth, imageHeight)
        if (result.worldLandmarks().isNotEmpty()) sampler.offer(PoseFrame(result, imageWidth, imageHeight))
    }

    override fun onConfigChanged(model: PoseTracker.Model, delegate: Delegate) {
        configLabel = "${model.name.lowercase()} · ${delegate.name}"
        errorMessage = null
    }

    override fun onError(message: String) {
        errorMessage = message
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
        const val STATS_INTERVAL_MS = 500L
        const val TV_PORT = 5005
        const val PREF_TV_IP = "tv_ip"
        val IP_PATTERN = Regex("""\d{1,3}(\.\d{1,3}){3}""")
    }
}
