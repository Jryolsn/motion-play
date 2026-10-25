package com.motionplay.phone

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.util.AttributeSet
import android.view.View
import com.google.mediapipe.tasks.components.containers.NormalizedLandmark
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarker
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarkerResult
import kotlin.math.max

/** Draws the detected skeleton on top of a PreviewView that uses the FILL_CENTER scale type. */
class OverlayView(context: Context, attrs: AttributeSet?) : View(context, attrs) {

    private class Frame(val landmarks: List<NormalizedLandmark>, val imageWidth: Int, val imageHeight: Int)

    @Volatile private var frame: Frame? = null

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
    }

    private companion object {
        const val MIN_VISIBILITY = 0.5f
    }
}
