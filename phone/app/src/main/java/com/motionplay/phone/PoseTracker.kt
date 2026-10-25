package com.motionplay.phone

import android.content.Context
import android.graphics.Bitmap
import android.os.SystemClock
import android.util.Log
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.core.Delegate
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarker
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarkerResult

/**
 * Wraps MediaPipe Pose Landmarker and adapts to the device: starts with the full model on GPU,
 * falls back to CPU if the GPU delegate fails and to the lite model if inference is too slow.
 *
 * [start], [detect] and [close] must be called from the same single thread.
 */
class PoseTracker(
    private val context: Context,
    private val listener: Listener,
) {
    enum class Model(val assetName: String) {
        LITE("pose_landmarker_lite.task"),
        FULL("pose_landmarker_full.task"),
    }

    interface Listener {
        fun onPose(result: PoseLandmarkerResult, imageWidth: Int, imageHeight: Int, latencyMs: Long)
        fun onConfigChanged(model: Model, delegate: Delegate)
        fun onError(message: String)
    }

    private var landmarker: PoseLandmarker? = null
    private var model = Model.FULL
    private var delegate = Delegate.GPU
    private var configStartedAt = 0L
    private var lastTimestampMs = 0L
    private val inputRate = RateMeter()
    private val inferenceRate = RateMeter()

    // Set from MediaPipe's callback thread, applied on the caller's thread in detect().
    @Volatile private var pendingModel: Model? = null
    @Volatile private var pendingDelegate: Delegate? = null

    fun start() {
        Log.d("PoseTracker", "start() called, forcing CPU delegate")
        delegate = Delegate.CPU
        rebuild()
    }

    fun detect(bitmap: Bitmap, displayWidth: Int, displayHeight: Int) {
        if (pendingModel != null || pendingDelegate != null) {
            pendingModel?.let { model = it }
            pendingDelegate?.let { delegate = it }
            pendingModel = null
            pendingDelegate = null
            rebuild()
        }
        val current = landmarker ?: return
        // LIVE_STREAM mode requires strictly increasing timestamps.
        val timestampMs = maxOf(SystemClock.uptimeMillis(), lastTimestampMs + 1)
        lastTimestampMs = timestampMs
        inputRate.tick(timestampMs)
        _lastDisplayWidth = displayWidth
        _lastDisplayHeight = displayHeight
        current.detectAsync(BitmapImageBuilder(bitmap).build(), timestampMs)
    }

    @Volatile private var _lastDisplayWidth = 0
    @Volatile private var _lastDisplayHeight = 0

    fun close() {
        landmarker?.close()
        landmarker = null
    }

    private fun rebuild() {
        Log.d("PoseTracker", "rebuild() called: model=$model delegate=$delegate")
        close()
        landmarker = try {
            create(model, delegate)
        } catch (e: Exception) {
            Log.e("PoseTracker", "create() failed with $delegate, trying CPU", e)
            if (delegate == Delegate.GPU) {
                delegate = Delegate.CPU
                runCatching { create(model, delegate) }.getOrNull()
            } else {
                null
            }
        }
        if (landmarker == null) {
            Log.e("PoseTracker", "landmarker is null after rebuild, calling onError")
            listener.onError("Could not start pose detection")
            return
        }
        Log.d("PoseTracker", "rebuild() success")
        configStartedAt = SystemClock.uptimeMillis()
        inputRate.reset()
        inferenceRate.reset()
        listener.onConfigChanged(model, delegate)
    }

    private fun create(model: Model, delegate: Delegate): PoseLandmarker {
        val modelPath = model.assetName
        Log.d("PoseTracker", "Creating PoseLandmarker: model=$modelPath delegate=$delegate")
        val baseOptions = BaseOptions.builder()
            .setModelAssetPath(modelPath)
            .setDelegate(delegate)
            .build()
        Log.d("PoseTracker", "BaseOptions built")
        val options = PoseLandmarker.PoseLandmarkerOptions.builder()
            .setBaseOptions(baseOptions)
            .setRunningMode(RunningMode.LIVE_STREAM)
            .setNumPoses(1)
            .setMinPoseDetectionConfidence(0.1f)
            .setMinPosePresenceConfidence(0.1f)
            .setMinTrackingConfidence(0.1f)
            .setResultListener { result, input -> handleResult(result, input.width, input.height) }
            .setErrorListener { handleError() }
            .build()
        Log.d("PoseTracker", "Options built, calling createFromOptions")
        val landmarker = PoseLandmarker.createFromOptions(context, options)
        Log.d("PoseTracker", "PoseLandmarker created successfully")
        return landmarker
    }

    private fun handleResult(result: PoseLandmarkerResult, width: Int, height: Int) {
        val now = SystemClock.uptimeMillis()
        inferenceRate.tick(now)
        val dispW = _lastDisplayWidth
        val dispH = _lastDisplayHeight
        listener.onPose(result, dispW, dispH, now - result.timestampMs())

        // Only downgrade when inference drops frames, not when the camera itself is slow.
        val warmedUp = now - configStartedAt > WARMUP_MS
        val inferenceFps = inferenceRate.perSecond(now)
        val droppingFrames = inferenceFps < inputRate.perSecond(now) * 0.8f
        if (model == Model.FULL && warmedUp && droppingFrames && inferenceFps < MIN_FULL_MODEL_FPS) {
            pendingModel = Model.LITE
        }
    }

    private fun handleError() {
        if (delegate == Delegate.GPU) {
            pendingDelegate = Delegate.CPU
        } else {
            listener.onError("Pose detection failed")
        }
    }

    private companion object {
        const val WARMUP_MS = 3_000L
        const val MIN_FULL_MODEL_FPS = 18f
    }
}
