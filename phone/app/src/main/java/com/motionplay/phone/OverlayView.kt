package com.motionplay.phone

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.util.AttributeSet
import android.view.View
import com.google.mediapipe.tasks.components.containers.NormalizedLandmark
import com.google.mediapipe.tasks.vision.handlandmarker.HandLandmarker
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarker
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarkerResult
import kotlin.math.max

/** Draws the detected skeleton on top of a PreviewView that uses the FILL_CENTER scale type. */
class OverlayView(context: Context, attrs: AttributeSet?) : View(context, attrs) {

    private class Frame(val landmarks: List<NormalizedLandmark>, val imageWidth: Int, val imageHeight: Int)

    @Volatile private var frame: Frame? = null
    @Volatile private var crops: List<HandTracker.Crop?> = emptyList()
    @Volatile private var handsFound = BooleanArray(0)
    @Volatile private var handPoints: List<FloatArray?> = emptyList()

    /** Flip horizontally to match a mirrored preview (front camera). */
    @Volatile var mirrored = false

    private val linePaint = Paint().apply {
        color = Color.rgb(0, 200, 255)
        strokeWidth = 8f
        style = Paint.Style.STROKE
        isAntiAlias = true
    }

    private val pointPaint = Paint().apply {
        color = Color.YELLOW
        style = Paint.Style.FILL
        isAntiAlias = true
    }

    private val handPaint = Paint().apply {
        color = Color.GREEN
        strokeWidth = 3f
        style = Paint.Style.STROKE
        isAntiAlias = true
    }

    private val cropPaint = Paint().apply {
        strokeWidth = 4f
        style = Paint.Style.STROKE
    }

    /**
     * The squares the hand tracker looked at (green where it found a hand) and the hands'
     * image points from [HandTracker.imagePoints].
     */
    fun setCrops(crops: List<HandTracker.Crop?>, found: BooleanArray, points: List<FloatArray?> = emptyList()) {
        this.crops = crops
        handsFound = found
        handPoints = points
    }

    fun setPose(result: PoseLandmarkerResult, imageWidth: Int, imageHeight: Int) {
        frame = result.landmarks().firstOrNull()?.let { Frame(it, imageWidth, imageHeight) }
        postInvalidate()
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val current = frame ?: return
        val scale = max(width.toFloat() / current.imageWidth, height.toFloat() / current.imageHeight)
        val offsetX = (width - current.imageWidth * scale) / 2f
        val offsetY = (height - current.imageHeight * scale) / 2f
        val flip = mirrored
        fun x(l: NormalizedLandmark) = (if (flip) 1f - l.x() else l.x()) * current.imageWidth * scale + offsetX
        fun y(l: NormalizedLandmark) = l.y() * current.imageHeight * scale + offsetY
        fun visible(l: NormalizedLandmark) = l.visibility().orElse(1f) >= MIN_VISIBILITY

        val points = current.landmarks
        for (connection in PoseLandmarker.POSE_LANDMARKS) {
            val start = points.getOrNull(connection.start()) ?: continue
            val end = points.getOrNull(connection.end()) ?: continue
            if (visible(start) && visible(end)) canvas.drawLine(x(start), y(start), x(end), y(end), linePaint)
        }
        for (point in points) {
            if (visible(point)) canvas.drawCircle(x(point), y(point), 10f, pointPaint)
        }
        crops.forEachIndexed { i, crop ->
            if (crop == null) return@forEachIndexed
            val cx = (if (flip) 1f - crop.centerX else crop.centerX) * current.imageWidth * scale + offsetX
            val cy = crop.centerY * current.imageHeight * scale + offsetY
            val half = crop.size * current.imageHeight * scale / 2
            cropPaint.color = if (handsFound.getOrElse(i) { false }) Color.GREEN else Color.GRAY
            canvas.drawRect(cx - half, cy - half, cx + half, cy + half, cropPaint)
        }
        for (hand in handPoints) {
            if (hand == null) continue
            fun hx(j: Int) = (if (flip) 1f - hand[j * 2] else hand[j * 2]) * current.imageWidth * scale + offsetX
            fun hy(j: Int) = hand[j * 2 + 1] * current.imageHeight * scale + offsetY
            for (connection in HandLandmarker.HAND_CONNECTIONS) {
                canvas.drawLine(hx(connection.start()), hy(connection.start()), hx(connection.end()), hy(connection.end()), handPaint)
            }
        }
    }

    private companion object {
        const val MIN_VISIBILITY = 0.5f
    }
}
