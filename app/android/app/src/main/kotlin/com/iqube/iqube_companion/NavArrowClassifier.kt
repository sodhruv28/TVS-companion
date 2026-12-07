package com.iqube.iqube_companion

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.Icon
import kotlin.math.abs

/**
 * Classifies turn-direction arrows drawn inside Google Maps navigation notification large icons
 * when notification text omits explicit turn words (e.g. "550 m" / street-only updates).
 */
object NavArrowClassifier {

    const val GRID_SIZE = 16

    fun classify(context: Context, icon: Icon?): String? {
        if (icon == null) return null
        val drawable = try {
            icon.loadDrawable(context)
        } catch (_: Exception) {
            null
        } ?: return null

        val w = drawable.intrinsicWidth.coerceIn(1, 256)
        val h = drawable.intrinsicHeight.coerceIn(1, 256)
        val src = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        var scaled: Bitmap? = null
        return try {
            val canvas = Canvas(src)
            drawable.setBounds(0, 0, w, h)
            drawable.draw(canvas)
            scaled = if (w == GRID_SIZE && h == GRID_SIZE) {
                src
            } else {
                Bitmap.createScaledBitmap(src, GRID_SIZE, GRID_SIZE, true)
            }
            val pixels = IntArray(GRID_SIZE * GRID_SIZE)
            scaled.getPixels(pixels, 0, GRID_SIZE, 0, 0, GRID_SIZE, GRID_SIZE)
            classifyGrid(pixels)
        } finally {
            if (scaled != null && scaled !== src) {
                scaled.recycle()
            }
            src.recycle()
        }
    }

    /**
     * Pure pixel-grid classifier separated for unit testing.
     * Prefers bright white pixels first, then falls back cleanly to non-transparent pixels
     * so tinted/dark notification icons are also classified.
     */
    internal fun classifyGrid(argb: IntArray, size: Int = GRID_SIZE): String? {
        if (argb.size < size * size) return null

        val bright = ArrayList<Pair<Int, Int>>(size * size)
        val opaque = ArrayList<Pair<Int, Int>>(size * size)
        for (y in 0 until size) {
            for (x in 0 until size) {
                val p = argb[y * size + x]
                val a = p ushr 24
                if (a < 48) continue
                opaque.add(x to y)
                val r = (p ushr 16) and 0xFF
                val g = (p ushr 8) and 0xFF
                val b = p and 0xFF
                if (r > 170 && g > 170 && b > 170) {
                    bright.add(x to y)
                }
            }
        }

        val pts = if (bright.size >= 6) bright else opaque
        if (pts.size < 6) return null

        var minX = size
        var maxX = -1
        var minY = size
        var maxY = -1
        var sumX = 0.0
        var sumY = 0.0
        for ((x, y) in pts) {
            if (x < minX) minX = x
            if (x > maxX) maxX = x
            if (y < minY) minY = y
            if (y > maxY) maxY = y
            sumX += x
            sumY += y
        }
        val cx = sumX / pts.size
        val cy = sumY / pts.size

        // Measure vertical spread on left tip vs right tip (handles pure horizontal arrows)
        var leftMinY = size
        var leftMaxY = -1
        var rightMinY = size
        var rightMaxY = -1
        var topSumX = 0.0
        var topCount = 0
        var botSumX = 0.0
        var botCount = 0

        for ((x, y) in pts) {
            if (x <= minX + 2) {
                if (y < leftMinY) leftMinY = y
                if (y > leftMaxY) leftMaxY = y
            }
            if (x >= maxX - 2) {
                if (y < rightMinY) rightMinY = y
                if (y > rightMaxY) rightMaxY = y
            }
            if (y < cy) {
                topSumX += x
                topCount++
            } else {
                botSumX += x
                botCount++
            }
        }

        val leftTipSpan = if (leftMaxY >= leftMinY) leftMaxY - leftMinY + 1 else 0
        val rightTipSpan = if (rightMaxY >= rightMinY) rightMaxY - rightMinY + 1 else 0

        if (leftTipSpan >= rightTipSpan + 3) return "left"
        if (rightTipSpan >= leftTipSpan + 3) return "right"

        if (topCount > 0 && botCount > 0) {
            val topCx = topSumX / topCount
            val botCx = botSumX / botCount
            val dx = topCx - botCx

            // U-turn check: wide horizontal arch near top + two separated columns in lower half
            val width = maxX - minX + 1
            val height = maxY - minY + 1
            if (width >= 7 && height >= 8 && abs(dx) < 2.0) {
                var botLeftCount = 0
                var botRightCount = 0
                var botMidGapCount = 0
                val midX = ((minX + maxX) / 2.0)
                for ((x, y) in pts) {
                    if (y >= cy) {
                        when {
                            x <= midX - 2.0 -> botLeftCount++
                            x >= midX + 2.0 -> botRightCount++
                            else -> botMidGapCount++
                        }
                    }
                }
                if (botLeftCount >= 2 && botRightCount >= 2 && botMidGapCount == 0) {
                    return "uturn"
                }
            }

            if (dx <= -2.0) return "left"
            if (dx >= 2.0) return "right"
            if (dx <= -1.1) return "slight_left"
            if (dx >= 1.1) return "slight_right"
        }

        return "straight"
    }
}
