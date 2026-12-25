package com.rc.android.ui

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import kotlin.math.abs
import kotlin.math.max

/**
 * Pure Apple macOS-style icon normalization for the Dock.
 *
 * - Strips opaque flat neutral-gray square backgrounds via border BFS flood-fill.
 * - Trims empty transparent margins and scales cleanly to fill `OUT_SIZE x OUT_SIZE`
 *   with zero baked drop shadow or border.
 */
data class DockIconAsset(
    val bitmap: ImageBitmap,
)

object DockIconNormalizer {
    private const val OUT_SIZE = 128
    private const val ALPHA_THRESHOLD = 16
    private const val MAX_STRIP_PIXELS = 512L * 512L

    fun normalize(src: Bitmap): DockIconAsset {
        val w = src.width
        val h = src.height
        if (w <= 0 || h <= 0) {
            return DockIconAsset(src.asImageBitmap())
        }

        // Bound scratch to 64 KiB, including very wide images.
        val tileWidth = minOf(w, 16 * 1024)
        val tileHeight = minOf(h, 16 * 1024 / tileWidth)
        val pixels = IntArray(tileWidth * tileHeight)

        var minX = w
        var minY = h
        var maxX = -1
        var maxY = -1
        var opaqueCount = 0

        for (top in 0 until h step tileHeight) {
            val rows = minOf(tileHeight, h - top)
            for (left in 0 until w step tileWidth) {
                val cols = minOf(tileWidth, w - left)
                src.getPixels(pixels, 0, cols, left, top, cols, rows)
                for (y in 0 until rows) {
                    val row = y * cols
                    for (x in 0 until cols) {
                        if (pixels[row + x] ushr 24 >= ALPHA_THRESHOLD) {
                            minX = minOf(minX, left + x)
                            maxX = maxOf(maxX, left + x)
                            minY = minOf(minY, top + y)
                            maxY = maxOf(maxY, top + y)
                            opaqueCount++
                        }
                    }
                }
            }
        }

        if (maxX < minX || maxY < minY || opaqueCount == 0) {
            return DockIconAsset(src.asImageBitmap())
        }

        val cw = maxX - minX + 1
        val ch = maxY - minY + 1

        var drawBmp = src
        var srcRect = Rect(minX, minY, maxX + 1, maxY + 1)
        var strippedBmp: Bitmap? = null

        // Strip opaque flat neutral-gray square backgrounds BEFORE scaling.
        if (cw >= 4 && ch >= 4 && cw.toLong() * ch.toLong() <= MAX_STRIP_PIXELS) {
            val box = IntArray(cw * ch)
            src.getPixels(box, 0, cw, minX, minY, cw, ch)
            val corners = intArrayOf(
                box[0],
                box[cw - 1],
                box[(ch - 1) * cw],
                box[(ch - 1) * cw + (cw - 1)],
            )
            var cornersValid = true
            var sumR = 0
            var sumG = 0
            var sumB = 0
            for (c in corners) {
                val a = c ushr 24
                val r = (c ushr 16) and 0xFF
                val g = (c ushr 8) and 0xFF
                val b = c and 0xFF
                val chroma = maxOf(r, g, b) - minOf(r, g, b)
                val lum = 0.299f * r + 0.587f * g + 0.114f * b
                if (a < 220 || chroma > 20 || lum < 60f || lum > 225f) {
                    cornersValid = false
                    break
                }
                sumR += r
                sumG += g
                sumB += b
            }
            if (cornersValid) {
                val bgR = sumR / 4
                val bgG = sumG / 4
                val bgB = sumB / 4
                for (c in corners) {
                    val r = (c ushr 16) and 0xFF
                    val g = (c ushr 8) and 0xFF
                    val b = c and 0xFF
                    if (abs(r - bgR) > 16 || abs(g - bgG) > 16 || abs(b - bgB) > 16) {
                        cornersValid = false
                        break
                    }
                }
                if (cornersValid) {
                    var perimTotal = 0
                    var perimMatch = 0
                    fun checkPerim(px: Int) {
                        perimTotal++
                        val r = (px ushr 16) and 0xFF
                        val g = (px ushr 8) and 0xFF
                        val b = px and 0xFF
                        if ((px ushr 24) >= 220 &&
                            abs(r - bgR) <= 22 &&
                            abs(g - bgG) <= 22 &&
                            abs(b - bgB) <= 22
                        ) {
                            perimMatch++
                        }
                    }
                    for (x in 0 until cw) {
                        checkPerim(box[x])
                        checkPerim(box[(ch - 1) * cw + x])
                    }
                    for (y in 1 until ch - 1) {
                        checkPerim(box[y * cw])
                        checkPerim(box[y * cw + (cw - 1)])
                    }
                    if (perimTotal > 0 && perimMatch.toFloat() / perimTotal.toFloat() >= 0.85f) {
                        val area = cw * ch
                        val visited = BooleanArray(area)
                        val queue = IntArray(area)
                        var head = 0
                        var tail = 0

                        fun isBg(px: Int): Boolean {
                            val a = px ushr 24
                            if (a < ALPHA_THRESHOLD) return true
                            val r = (px ushr 16) and 0xFF
                            val g = (px ushr 8) and 0xFF
                            val b = px and 0xFF
                            return abs(r - bgR) <= 24 && abs(g - bgG) <= 24 && abs(b - bgB) <= 24
                        }

                        fun tryEnqueue(idx: Int) {
                            if (!visited[idx] && isBg(box[idx])) {
                                visited[idx] = true
                                queue[tail++] = idx
                            }
                        }

                        for (x in 0 until cw) {
                            tryEnqueue(x)
                            tryEnqueue((ch - 1) * cw + x)
                        }
                        for (y in 1 until ch - 1) {
                            tryEnqueue(y * cw)
                            tryEnqueue(y * cw + (cw - 1))
                        }

                        while (head < tail) {
                            val idx = queue[head++]
                            val x = idx % cw
                            val y = idx / cw
                            if (x > 0) tryEnqueue(idx - 1)
                            if (x + 1 < cw) tryEnqueue(idx + 1)
                            if (y > 0) tryEnqueue(idx - cw)
                            if (y + 1 < ch) tryEnqueue(idx + cw)
                        }

                        var fgMinX = cw
                        var fgMinY = ch
                        var fgMaxX = -1
                        var fgMaxY = -1
                        var fgCount = 0
                        for (y in 0 until ch) {
                            val row = y * cw
                            for (x in 0 until cw) {
                                val idx = row + x
                                if (!visited[idx] && (box[idx] ushr 24) >= ALPHA_THRESHOLD) {
                                    fgMinX = minOf(fgMinX, x)
                                    fgMaxX = maxOf(fgMaxX, x)
                                    fgMinY = minOf(fgMinY, y)
                                    fgMaxY = maxOf(fgMaxY, y)
                                    fgCount++
                                }
                            }
                        }

                        if (fgCount >= 16 && fgCount.toFloat() < area * 0.85f && fgMaxX >= fgMinX && fgMaxY >= fgMinY) {
                            for (i in 0 until area) {
                                if (visited[i]) box[i] = 0
                            }
                            val cleaned = Bitmap.createBitmap(cw, ch, Bitmap.Config.ARGB_8888)
                            cleaned.setPixels(box, 0, cw, 0, 0, cw, ch)
                            strippedBmp = cleaned
                            drawBmp = cleaned
                            srcRect = Rect(fgMinX, fgMinY, fgMaxX + 1, fgMaxY + 1)
                        }
                    }
                }
            }
        }

        val drawW = srcRect.width()
        val drawH = srcRect.height()
        val targetFrac = 1.0f
        val maxDim = max(drawW, drawH).toFloat()
        val scale = (OUT_SIZE * targetFrac) / maxDim
        val dstW = drawW * scale
        val dstH = drawH * scale
        val left = (OUT_SIZE - dstW) * 0.5f
        val top = (OUT_SIZE - dstH) * 0.5f

        val dstRect = RectF(left, top, left + dstW, top + dstH)
        val out = Bitmap.createBitmap(OUT_SIZE, OUT_SIZE, Bitmap.Config.ARGB_8888)
        val outCanvas = Canvas(out)
        val iconPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG or Paint.DITHER_FLAG)
        outCanvas.drawBitmap(drawBmp, srcRect, dstRect, iconPaint)
        strippedBmp?.recycle()

        return DockIconAsset(bitmap = out.asImageBitmap())
    }
}
