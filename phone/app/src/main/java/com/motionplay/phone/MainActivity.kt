package com.motionplay.phone

import android.Manifest
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Matrix
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.util.Size
import android.view.View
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
    private lateinit var sampler: FixedRateSampler<PoseLandmarkerResult>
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
    @Volatile private var connectionStatus = "Söker TV..."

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
        tracker = PoseTracker(applicationContext, this)
        analysisExecutor.execute { tracker.start() }

        sampler = FixedRateSampler(SEND_RATE_HZ) { result ->
            sendRate.tick()
            udpSender?.send(result)
        }
        sampler.start()

        tvDiscovery = TvDiscovery(this)
        tvDiscovery.start(object : TvDiscovery.Callback {
            override fun onFound(address: InetAddress, port: Int) {
                runOnUiThread { connectTo(address, port, "mDNS") }
            }

            override fun onError(message: String) {
                runOnUiThread {
                    connectionStatus = "Fel: $message"
                }
            }
        })

        prefs.getString(PREF_TV_IP, null)?.let { ip ->
            runCatching { InetAddress.getByName(ip) }.getOrNull()?.let { connectTo(it, TV_PORT, "sparad") }
        }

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
        image.use {
            val upright = toUprightBitmap(it)
            tracker.detect(upright, upright.width, upright.height)
        }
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
        val worldLm = result.worldLandmarks()
        if (worldLm.isNotEmpty() && worldLm[0].size == UdpSender.LANDMARK_COUNT) sampler.offer(result)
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
            hint = "TV IP-adress (t.ex. 192.168.1.96)"
            setSingleLine(true)
            setText(prefs.getString(PREF_TV_IP, ""))
        }
        AlertDialog.Builder(this)
            .setTitle("Anslut manuellt till TV")
            .setView(input)
            .setPositiveButton("Anslut") { _, _ ->
                val ip = input.text.toString().trim()
                if (ip.isNotEmpty()) {
                    try {
                        connectTo(InetAddress.getByName(ip), TV_PORT, "manuell")
                    } catch (e: Exception) {
                        connectionStatus = "Fel vid anslutning: ${e.message}"
                    }
                }
            }
            .setNegativeButton("Avbryt", null)
            .show()
    }

    private val prefs by lazy { getSharedPreferences("motion_play", MODE_PRIVATE) }

    private fun connectTo(address: InetAddress, port: Int, how: String) {
        udpSender?.close()
        udpSender = UdpSender(address, port)
        connectionStatus = "Ansluten till ${address.hostAddress}:$port ($how)"
        prefs.edit().putString(PREF_TV_IP, address.hostAddress).apply()
    }

    private companion object {
        const val SEND_RATE_HZ = 30
        const val STATS_INTERVAL_MS = 500L
        const val TV_PORT = 5005
        const val PREF_TV_IP = "tv_ip"
    }
}
