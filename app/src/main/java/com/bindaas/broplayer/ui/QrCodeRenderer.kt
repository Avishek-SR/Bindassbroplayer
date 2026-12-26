package com.bindaas.broplayer.ui

import android.graphics.Bitmap
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.google.zxing.BarcodeFormat
import com.google.zxing.EncodeHintType
import com.google.zxing.qrcode.QRCodeWriter
import com.google.zxing.qrcode.decoder.ErrorCorrectionLevel

@Composable
fun BindaasQrCodeBox(
    content: String,
    size: Dp = 148.dp,
    onClick: () -> Unit
) {
    val qrBitmap: ImageBitmap? = remember(content) {
        generateQrImageBitmap(content, 480)
    }

    GoldFocusableSurface(
        onClick = onClick,
        shape = RoundedCornerShape(14.dp),
        backgroundBrush = GoldPalette.GoldHeroTileBrush
    ) { isFocused ->
        Box(
            modifier = Modifier
                .padding(8.dp)
                .background(Color(0xFFFFFBF0), RoundedCornerShape(10.dp))
                .border(
                    width = if (isFocused) 2.dp else 1.dp,
                    color = if (isFocused) GoldPalette.GoldBright else GoldPalette.GoldPrimary,
                    shape = RoundedCornerShape(10.dp)
                )
                .padding(8.dp),
            contentAlignment = Alignment.Center
        ) {
            if (qrBitmap != null) {
                Image(
                    bitmap = qrBitmap,
                    contentDescription = "Scan or click QR code to auto-login",
                    contentScale = ContentScale.Fit,
                    modifier = Modifier.size(size)
                )
            } else {
                Box(modifier = Modifier.size(size), contentAlignment = Alignment.Center) {
                    Text("QR", color = GoldPalette.TextOnGold, fontSize = 14.sp)
                }
            }
        }
    }
}

private fun generateQrImageBitmap(content: String, pxSize: Int): ImageBitmap? {
    if (content.isBlank()) return null
    return try {
        val hints = mapOf(
            EncodeHintType.MARGIN to 1,
            EncodeHintType.ERROR_CORRECTION to ErrorCorrectionLevel.M
        )
        val matrix = QRCodeWriter().encode(content, BarcodeFormat.QR_CODE, pxSize, pxSize, hints)
        val w = matrix.width
        val h = matrix.height
        val dark = Color(0xFF140D03).toArgb()
        val light = Color(0xFFFFFBF0).toArgb()
        val pixels = IntArray(w * h)
        for (y in 0 until h) {
            val offset = y * w
            for (x in 0 until w) {
                pixels[offset + x] = if (matrix.get(x, y)) dark else light
            }
        }
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        bmp.setPixels(pixels, 0, w, 0, 0, w, h)
        bmp.asImageBitmap()
    } catch (_: Exception) {
        null
    }
}
