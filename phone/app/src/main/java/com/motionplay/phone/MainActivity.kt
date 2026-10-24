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
import android.widget.TextView
import androidx.activity.result.contract.ActivityResultContracts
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
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

class MainActivity : AppCompatActivity(), PoseTracker.Listener {

    private lateinit var previewView: PreviewView
    private lateinit var overlay: OverlayView
    private lateinit var statsText: TextView

    private lateinit var analysisExecutor: ExecutorService
    private lateinit var tracker: PoseTracker
    private lateinit var sampler: FixedRateSampler<PoseLandmarkerResult>

    private val cameraRate = RateMeter()
    private val poseRate = RateMeter()
    private val sendRate = RateMeter()
    private val uiHandler = Handler(Looper.getMainLooper())

    @Volatile private var lensFacing = CameraSelector.LENS_FACING_BACK
    @Volatile private var latencyMs = 0L
    @Volatile private var configLabel = ""
    @Volatile private var errorMessage: String? = null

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

        analysisExecutor = Executors.newSingleThreadExecutor()
        tracker = PoseTracker(applicationContext, this)
        analysisExecutor.execute { tracker.start() }

        // No transport yet: the sink only measures the send rate the TV link will get.
        sampler = FixedRateSampler(SEND_RATE_HZ) { sendRate.tick() }
        sampler.start()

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
        val mirror = lensFacing == CameraSelector.LENS_FACING_FRONT
        val bitmap = image.use { toUprightBitmap(it, mirror) }
        tracker.detect(bitmap)
    }

    private fun toUprightBitmap(image: ImageProxy, mirror: Boolean): Bitmap {
        val source = image.toBitmap()
        val matrix = Matrix().apply {
            postRotate(image.imageInfo.rotationDegrees.toFloat())
            // Mirror the front camera so the skeleton matches the mirrored preview.
            if (mirror) postScale(-1f, 1f)
        }
        return Bitmap.createBitmap(source, 0, 0, source.width, source.height, matrix, true)
    }

    override fun onPose(result: PoseLandmarkerResult, imageWidth: Int, imageHeight: Int, latencyMs: Long) {
        poseRate.tick()
        this.latencyMs = latencyMs
        overlay.setPose(result, imageWidth, imageHeight)
        if (result.landmarks().isNotEmpty()) sampler.offer(result)
    }

    override fun onConfigChanged(model: PoseTracker.Model, delegate: Delegate) {
        configLabel = "${model.name.lowercase()} · ${delegate.name}"
        errorMessage = null
    }

    override fun onError(message: String) {
        errorMessage = message
    }

    private companion object {
        const val SEND_RATE_HZ = 30
        const val STATS_INTERVAL_MS = 500L
    }
}
