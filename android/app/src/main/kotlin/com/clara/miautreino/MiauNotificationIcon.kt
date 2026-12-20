package com.clara.miautreino

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.drawable.Icon

internal object MiauNotificationIcon {
    fun create(context: Context): Icon {
        val source = BitmapFactory.decodeResource(context.resources, R.drawable.miau_launcher_art)
            ?: return Icon.createWithResource(context, R.drawable.miau_launcher_art)
        val size = 192
        val output = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val shader = BitmapShader(source, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
        shader.setLocalMatrix(Matrix().apply {
            setScale(size.toFloat() / source.width, size.toFloat() / source.height)
        })
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply {
            this.shader = shader
        }
        Canvas(output).drawRoundRect(
            RectF(0f, 0f, size.toFloat(), size.toFloat()),
            size * 0.23f, size * 0.23f, paint,
        )
        return Icon.createWithBitmap(output)
    }
}
