package com.rc.android.ui

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import com.rc.android.nativebridge.RcNative

data class DockIconAsset(val bitmap: ImageBitmap)

object DockIconNormalizer {
    private const val SIZE = 128

    fun normalize(src: Bitmap): DockIconAsset {
        val w = src.width
        val h = src.height
        val pixels = IntArray(w * h)
        src.getPixels(pixels, 0, w, 0, 0, w, h)
        val rect = FloatArray(8)
        if (!RcNative.dockIconLayout(pixels, w, h, SIZE, rect)) return DockIconAsset(src.asImageBitmap())
        val offset = rect[1].toInt() * w + rect[0].toInt()
        val cropped = Bitmap.createBitmap(pixels, offset, w, rect[2].toInt(), rect[3].toInt(), Bitmap.Config.ARGB_8888)
        val out = Bitmap.createBitmap(SIZE, SIZE, Bitmap.Config.ARGB_8888)
        Canvas(out).drawBitmap(cropped, null, RectF(rect[4], rect[5], rect[6], rect[7]), Paint(Paint.FILTER_BITMAP_FLAG))
        cropped.recycle()
        return DockIconAsset(out.asImageBitmap())
    }
}
