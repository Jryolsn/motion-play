package com.motionplay.phone

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RectF
import android.os.SystemClock
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.tasks.components.containers.NormalizedLandmark
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.core.Delegate
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.handlandmarker.HandLandmarker
import com.google.mediapipe.tasks.vision.handlandmarker.HandLandmarkerResult
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min

/**
 * Tracks the fingers with MediaPipe Hand Landmarker. At playing distance a hand is only a few
 * dozen pixels, so instead of the whole frame it looks at a square around each wrist from the
 * last pose, cut from the full-resolution camera frame. Both squares go side by side into one
 * image (person's left hand in the left tile), so one inference covers both hands.
 *
 * [detect] and [close] must be called from the same single thread.
 */
class HandTracker(private val context: Context) {

    /** Hand world landmarks (meters, MediaPipe axes) per side, null if not found. */
    class Hands(val left: FloatArray?, val right: FloatArray?, val timestampMs: Long)

    /**
     * Where a tile was cut from, in upright normalized frame coordinates: the center, and the
     * side in frame heights. [aspect] is the frame's width / height. [wristU], [wristV] is where
     * the pose put the wrist inside the tile (0..1 both ways).
     */
    class Crop(
        val centerX: Float,
        val centerY: Float,
        val size: Float,
        val aspect: Float,
        val wristU: Float = 0.5f,
        val wristV: Float = 0.5f,
    ) {
        /** A point in the tile (0..1 both ways) in normalized frame coordinates. */
        fun toFrame(u: Float, v: Float) = Pair(centerX + (u - 0.5f) * size / aspect, centerY + (v - 0.5f) * size)

        /** A point in normalized frame coordinates, in the tile (0..1 both ways). */
        fun toTile(x: Float, y: Float) = Pair(0.5f + (x - centerX) * aspect / size, 0.5f + (y - centerY) / size)
    }

    @Volatile var latest: Hands? = null
        private set
    @Volatile var crops: List<Crop?> = listOf(null, null)
        private set
    @Volatile var found = booleanArrayOf(false, false)
        private set
    /** Per side, the hand's 21 image points as x, y pairs in normalized frame coordinates. */
    @Volatile var imagePoints: List<FloatArray?> = listOf(null, null)
        private set

    val rate = RateMeter()

    private var landmarker: HandLandmarker? = null
    private var delegate = Delegate.GPU
    private var lastTimestampMs = 0L
    // Crops per inference timestamp, so results map back to the crops they were cut with.
    private val submitted = ConcurrentHashMap<Long, List<Crop?>>()
    private val paint = Paint(Paint.FILTER_BITMAP_FLAG)
    @Volatile private var failed = false

    fun start() {
        landmarker = runCatching { create(Delegate.GPU) }.getOrNull()
            ?: runCatching { create(Delegate.CPU).also { delegate = Delegate.CPU } }.getOrNull()
    }

    /**
     * @param source the camera frame as delivered (not rotated), [rotation] degrees from upright.
     * @param pose the last pose's image landmarks, normalized to the upright frame.
     */
    fun detect(source: Bitmap, rotation: Int, pose: List<NormalizedLandmark>?) {
        if (failed) {
            failed = false
            landmarker?.close()
            delegate = Delegate.CPU
            landmarker = runCatching { create(delegate) }.getOrNull()
        }
        val current = landmarker ?: return
        if (pose == null || pose.size < 33) {
            clear()
            return
        }

        val toUpright = Matrix().apply { postRotate(rotation.toFloat()) }
        val bounds = RectF(0f, 0f, source.width.toFloat(), source.height.toFloat())
        toUpright.mapRect(bounds)
        toUpright.postTranslate(-bounds.left, -bounds.top)
        val width = bounds.width()
        val height = bounds.height()

        val tiles = Bitmap.createBitmap(TILE * 2, TILE, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(tiles)
        canvas.drawColor(Color.BLACK)
        val newCrops = SIDES.mapIndexed { slot, side ->
            val crop = cropFor(pose, side, width, height) ?: return@mapIndexed null
            val sizePx = crop.size * height
            val matrix = Matrix(toUpright).apply {
                postTranslate(-(crop.centerX * width - sizePx / 2), -(crop.centerY * height - sizePx / 2))
                postScale(TILE / sizePx, TILE / sizePx)
                postTranslate((slot * TILE).toFloat(), 0f)
            }
            canvas.save()
            canvas.clipRect(slot * TILE, 0, (slot + 1) * TILE, TILE)
            canvas.drawBitmap(source, matrix, paint)
            canvas.restore()
            crop
        }
        if (newCrops.all { it == null }) {
            clear()
            return
        }
        crops = newCrops

        val timestampMs = maxOf(SystemClock.uptimeMillis(), lastTimestampMs + 1)
        lastTimestampMs = timestampMs
        if (submitted.size > MAX_PENDING) submitted.clear()
        submitted[timestampMs] = newCrops
        current.detectAsync(BitmapImageBuilder(tiles).build(), timestampMs)
    }

    private fun clear() {
        crops = listOf(null, null)
        latest = Hands(null, null, SystemClock.uptimeMillis())
        found = booleanArrayOf(false, false)
        imagePoints = listOf(null, null)
    }

    fun close() {
        landmarker?.close()
        landmarker = null
    }

    private fun create(delegate: Delegate): HandLandmarker {
        val baseOptions = BaseOptions.builder()
            .setModelAssetPath(MODEL)
            .setDelegate(delegate)
            .build()
        val options = HandLandmarker.HandLandmarkerOptions.builder()
            .setBaseOptions(baseOptions)
            .setRunningMode(RunningMode.LIVE_STREAM)
            .setNumHands(2)
            // Upscaled crops are soft, so accept less certain detections than the default.
            .setMinHandDetectionConfidence(0.3f)
            .setMinHandPresenceConfidence(0.3f)
            .setMinTrackingConfidence(0.3f)
            .setResultListener { result, _ -> handleResult(result) }
            .setErrorListener { failed = delegate == Delegate.GPU }
            .build()
        return HandLandmarker.createFromOptions(context, options)
    }

    private fun handleResult(result: HandLandmarkerResult) {
        rate.tick()
        // Without its crops a result can't be mapped back to the frame or a side.
        val usedCrops = submitted.remove(result.timestampMs()) ?: return
        val best = arrayOfNulls<FloatArray>(2)
        val bestImage = arrayOfNulls<FloatArray>(2)
        val wrists = result.landmarks().map { it[0].x() to it[0].y() }
        val chosen = pickHands(wrists, usedCrops)
        for (slot in 0..1) {
            val i = chosen[slot]
            if (i < 0) continue
            val world = result.worldLandmarks().getOrNull(i) ?: continue
            if (world.size != HAND_LANDMARKS) continue
            best[slot] = FloatArray(HAND_LANDMARKS * 3).also { out ->
                world.forEachIndexed { j, l ->
                    out[j * 3] = l.x()
                    out[j * 3 + 1] = l.y()
                    out[j * 3 + 2] = l.z()
                }
            }
            val crop = usedCrops.getOrNull(slot)
            bestImage[slot] = crop?.let {
                FloatArray(HAND_LANDMARKS * 2).also { out ->
                    result.landmarks()[i].forEachIndexed { j, l ->
                        val (x, y) = it.toFrame(l.x() * 2 - slot, l.y())
                        out[j * 2] = x
                        out[j * 2 + 1] = y
                    }
                }
            }
        }
        imagePoints = bestImage.toList()
        found = booleanArrayOf(best[0] != null, best[1] != null)
        latest = Hands(best[0], best[1], SystemClock.uptimeMillis())
    }

    /** A square around the hand, sized from the hand and forearm so it fits at any distance. */
    private fun cropFor(pose: List<NormalizedLandmark>, side: Side, width: Float, height: Float): Crop? {
        val wrist = pose[side.wrist]
        if (wrist.visibility().orElse(1f) < MIN_WRIST_VISIBILITY) return null
        // Pixel coordinates, so distances are not skewed by the aspect ratio.
        fun px(l: NormalizedLandmark) = l.x() * width
        fun py(l: NormalizedLandmark) = l.y() * height
        val knuckleX = (px(pose[side.index]) + px(pose[side.pinky])) / 2
        val knuckleY = (py(pose[side.index]) + py(pose[side.pinky])) / 2
        val hand = hypot(knuckleX - px(wrist), knuckleY - py(wrist))
        val forearm = hypot(px(wrist) - px(pose[side.elbow]), py(wrist) - py(pose[side.elbow]))
        val size = min(max(max(hand * 3.5f, forearm), MIN_CROP_PX), height * 0.5f)
        val centerX = px(wrist) + (knuckleX - px(wrist)) * 0.6f
        val centerY = py(wrist) + (knuckleY - py(wrist)) * 0.6f
        val crop = Crop(centerX / width, centerY / height, size / height, width / height)
        val (wristU, wristV) = crop.toTile(wrist.x(), wrist.y())
        return Crop(crop.centerX, crop.centerY, crop.size, crop.aspect, wristU, wristV)
    }

    private enum class Side(val elbow: Int, val wrist: Int, val pinky: Int, val index: Int) {
        LEFT(13, 15, 17, 19),
        RIGHT(14, 16, 18, 20),
    }

    companion object {
        const val MODEL = "hand_landmarker.task"
        const val HAND_LANDMARKS = 21
        private const val TILE = 224
        private const val MIN_CROP_PX = 48f
        private const val MIN_WRIST_VISIBILITY = 0.3f
        private const val MAX_PENDING = 8
        private val SIDES = listOf(Side.LEFT, Side.RIGHT)
        /** How far a found wrist may be from the pose's wrist, in tile widths. */
        const val MAX_WRIST_DISTANCE = 0.35f

        /**
         * Picks, per tile, the found hand whose wrist is closest to where the pose put that
         * tile's wrist. With hands close together both can show up in one tile, so the tile
         * a wrist lies in does not say whose hand it is.
         *
         * @param wrists each found hand's wrist in the combined two-tile image (0..1 both ways).
         * @return per slot the index into [wrists], or -1.
         */
        fun pickHands(wrists: List<Pair<Float, Float>>, crops: List<Crop?>): IntArray {
            val pairs = mutableListOf<Triple<Int, Int, Float>>()
            for (slot in 0..1) {
                val crop = crops.getOrNull(slot) ?: continue
                wrists.forEachIndexed { i, (x, y) ->
                    val d = hypot(x * 2 - slot - crop.wristU, y - crop.wristV)
                    if (d <= MAX_WRIST_DISTANCE) pairs += Triple(slot, i, d)
                }
            }
            val chosen = intArrayOf(-1, -1)
            val taken = BooleanArray(wrists.size)
            for ((slot, i, _) in pairs.sortedBy { it.third }) {
                if (chosen[slot] >= 0 || taken[i]) continue
                chosen[slot] = i
                taken[i] = true
            }
            return chosen
        }
    }
}
