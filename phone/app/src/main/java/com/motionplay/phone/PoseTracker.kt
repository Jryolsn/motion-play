package com.motionplay.phone

import android.content.Context
import android.graphics.Bitmap
import android.os.SystemClock
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.core.Delegate
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarker
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarkerResult

/**
 * Wraps MediaPipe Pose Landmarker and adapts to the device: starts with the given model on GPU,
 * falls back to CPU if the GPU delegate fails and to the lite model if inference is too slow.
 *
 * [start], [detect] and [close] must be called from the same single thread.
 */
class PoseTracker(
    private val context: Context,
    private val listener: Listener,
    startModel: Model = Model.LITE,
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
    private var model = startModel
    private var slowSince = 0L
    private var delegate = Delegate.GPU
    private var configStartedAt = 0L
    private var lastTimestampMs = 0L
    private val inputRate = RateMeter()
    private val inferenceRate = RateMeter()

    // Set from MediaPipe's callback thread, applied on the caller's thread in detect().
    @Volatile private var pendingModel: Model? = null
    @Volatile private var pendingDelegate: Delegate? = null

    fun start() = rebuild()

    fun detect(bitmap: Bitmap) {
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
        current.detectAsync(BitmapImageBuilder(bitmap).build(), timestampMs)
    }

    fun close() {
        landmarker?.close()
        landmarker = null
    }

    private fun rebuild() {
        close()
        landmarker = try {
            create(model, delegate)
        } catch (e: Exception) {
            if (delegate == Delegate.GPU) {
                delegate = Delegate.CPU
                runCatching { create(model, delegate) }.getOrNull()
            } else {
                null
            }
        }
        if (landmarker == null) {
            listener.onError("Could not start pose detection")
            return
        }
        configStartedAt = SystemClock.uptimeMillis()
        slowSince = 0L
        inputRate.reset()
        inferenceRate.reset()
        listener.onConfigChanged(model, delegate)
    }

    private fun create(model: Model, delegate: Delegate): PoseLandmarker {
        val baseOptions = BaseOptions.builder()
            .setModelAssetPath(model.assetName)
            .setDelegate(delegate)
            .build()
        val options = PoseLandmarker.PoseLandmarkerOptions.builder()
            .setBaseOptions(baseOptions)
            .setRunningMode(RunningMode.LIVE_STREAM)
            .setNumPoses(1)
            .setMinPoseDetectionConfidence(0.5f)
            .setMinPosePresenceConfidence(0.5f)
            .setMinTrackingConfidence(0.5f)
            .setResultListener { result, input -> handleResult(result, input.width, input.height) }
            .setErrorListener { handleError() }
            .build()
        return PoseLandmarker.createFromOptions(context, options)
    }

    private fun handleResult(result: PoseLandmarkerResult, width: Int, height: Int) {
        val now = SystemClock.uptimeMillis()
        inferenceRate.tick(now)
        listener.onPose(result, width, height, now - result.timestampMs())

        // Only downgrade when inference drops frames, not when the camera itself is slow.
        val warmedUp = now - configStartedAt > WARMUP_MS
        val inferenceFps = inferenceRate.perSecond(now)
        val droppingFrames = inferenceFps < inputRate.perSecond(now) * 0.8f
        // Require it to last, so a hiccup (GPU warm-up, app resume) doesn't switch to lite for good.
        val slow = model == Model.FULL && warmedUp && droppingFrames && inferenceFps < MIN_FULL_MODEL_FPS
        if (!slow) {
            slowSince = 0L
        } else if (slowSince == 0L) {
            slowSince = now
        } else if (now - slowSince > SLOW_FOR_MS) {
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
        const val SLOW_FOR_MS = 3_000L
    }
}
