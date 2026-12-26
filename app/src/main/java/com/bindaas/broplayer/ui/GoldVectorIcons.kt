package com.bindaas.broplayer.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlin.math.cos
import kotlin.math.sin

private fun goldBrushOrSolid(tint: Color?): Brush {
    return if (tint != null) Brush.linearGradient(listOf(tint, tint)) else GoldPalette.GoldMetallicBrush
}

@Composable
fun BindaasBrandLogo(
    modifier: Modifier = Modifier,
    compact: Boolean = false
) {
    val iconSize = if (compact) 32.dp else 56.dp
    Row(
        modifier = modifier,
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.Center
    ) {
        Canvas(modifier = Modifier.size(iconSize)) {
            val w = size.width
            val h = size.height

            // Outer ambient golden rim glow
            drawRoundRect(
                brush = Brush.linearGradient(
                    colors = listOf(Color(0xFFFFF4BD), Color(0xFFD9B23B), Color(0xFF8C640F)),
                    start = Offset(0f, 0f),
                    end = Offset(w, h)
                ),
                topLeft = Offset(w * 0.06f, h * 0.06f),
                size = Size(w * 0.88f, h * 0.88f),
                cornerRadius = CornerRadius(w * 0.24f, w * 0.24f)
            )

            // Glossy obsidian glass body
            drawRoundRect(
                brush = Brush.verticalGradient(
                    colors = listOf(Color(0xFF1A161F), Color(0xFF0A080C), Color(0xFF040306)),
                    startY = h * 0.08f,
                    endY = h * 0.92f
                ),
                topLeft = Offset(w * 0.095f, h * 0.095f),
                size = Size(w * 0.81f, h * 0.81f),
                cornerRadius = CornerRadius(w * 0.21f, w * 0.21f)
            )

            // Modern glossy glass reflection sweep across top diagonal
            val glassSweep = Path().apply {
                moveTo(w * 0.12f, h * 0.28f)
                quadraticTo(w * 0.12f, h * 0.11f, w * 0.30f, h * 0.11f)
                lineTo(w * 0.80f, h * 0.11f)
                lineTo(w * 0.42f, h * 0.50f)
                lineTo(w * 0.12f, h * 0.56f)
                close()
            }
            drawPath(
                path = glassSweep,
                brush = Brush.linearGradient(
                    colors = listOf(Color(0x38FFFFFF), Color(0x10FFD878), Color.Transparent),
                    start = Offset(w * 0.12f, h * 0.10f),
                    end = Offset(w * 0.62f, h * 0.54f)
                )
            )

            // Thin glass specular bevel rim inside dark body
            drawRoundRect(
                brush = Brush.linearGradient(
                    colors = listOf(Color(0x66FFF4CC), Color(0x22D4AF37), Color(0x11000000)),
                    start = Offset(w * 0.10f, h * 0.10f),
                    end = Offset(w * 0.90f, h * 0.90f)
                ),
                topLeft = Offset(w * 0.115f, h * 0.115f),
                size = Size(w * 0.77f, h * 0.77f),
                cornerRadius = CornerRadius(w * 0.19f, w * 0.19f),
                style = Stroke(width = w * 0.025f)
            )

            // Sculpted Modern Metallic Gold Monogram 'B' with Play-Cut Geometry
            val goldFill = Brush.linearGradient(
                colors = listOf(
                    Color(0xFFFFF7CB),
                    Color(0xFFFFD866),
                    Color(0xFFD9AE32),
                    Color(0xFF9E7312)
                ),
                start = Offset(w * 0.28f, h * 0.22f),
                end = Offset(w * 0.75f, h * 0.78f)
            )
            // Spine + clean sculpted bowls
            val bMonogram = Path().apply {
                moveTo(w * 0.31f, h * 0.25f)
                lineTo(w * 0.57f, h * 0.25f)
                cubicTo(w * 0.70f, h * 0.25f, w * 0.74f, h * 0.36f, w * 0.69f, h * 0.44f)
                cubicTo(w * 0.67f, h * 0.47f, w * 0.64f, h * 0.49f, w * 0.61f, h * 0.495f)
                cubicTo(w * 0.68f, h * 0.51f, w * 0.74f, h * 0.58f, w * 0.73f, h * 0.67f)
                cubicTo(w * 0.72f, h * 0.74f, w * 0.65f, h * 0.76f, w * 0.55f, h * 0.76f)
                lineTo(w * 0.31f, h * 0.76f)
                close()
            }
            drawPath(path = bMonogram, brush = goldFill)

            // Inner upper glass cutout (dark glass counter)
            val topCut = Path().apply {
                moveTo(w * 0.42f, h * 0.335f)
                lineTo(w * 0.54f, h * 0.335f)
                cubicTo(w * 0.60f, h * 0.335f, w * 0.60f, h * 0.445f, w * 0.54f, h * 0.445f)
                lineTo(w * 0.42f, h * 0.445f)
                close()
            }
            drawPath(path = topCut, color = Color(0xFF0A080C))

            // Inner lower play-cut notch in dark glass
            val botCut = Path().apply {
                moveTo(w * 0.42f, h * 0.54f)
                lineTo(w * 0.56f, h * 0.54f)
                cubicTo(w * 0.63f, h * 0.54f, w * 0.63f, h * 0.675f, w * 0.56f, h * 0.675f)
                lineTo(w * 0.42f, h * 0.675f)
                close()
            }
            drawPath(path = botCut, color = Color(0xFF0A080C))
        }

        Spacer(modifier = Modifier.width(if (compact) 8.dp else 12.dp))

        Column {
            Text(
                text = "BINDAAS",
                style = TextStyle(
                    brush = GoldPalette.GoldMetallicBrush,
                    fontSize = if (compact) 15.sp else 28.sp,
                    fontWeight = FontWeight.ExtraBold,
                    letterSpacing = if (compact) 1.5.sp else 2.2.sp
                )
            )
            if (!compact) {
                Text(
                    text = "BRO PLAYER • GOLD",
                    style = TextStyle(
                        brush = GoldPalette.GoldMetallicBrush,
                        fontSize = 11.sp,
                        fontWeight = FontWeight.SemiBold,
                        letterSpacing = 2.6.sp
                    )
                )
            }
        }
    }
}

@Composable
fun GoldLiveTvIcon(modifier: Modifier = Modifier, size: Dp = 72.dp, tint: Color? = null) {
    val brush = goldBrushOrSolid(tint)
    Canvas(modifier = modifier.size(size)) {
        val w = this.size.width
        val h = this.size.height
        val sw = w * 0.065f
        val stroke = Stroke(width = sw, cap = StrokeCap.Round, join = StrokeJoin.Round)
        // TV antennas
        drawLine(brush, Offset(w * 0.34f, h * 0.16f), Offset(w * 0.50f, h * 0.29f), strokeWidth = sw, cap = StrokeCap.Round)
        drawLine(brush, Offset(w * 0.66f, h * 0.16f), Offset(w * 0.50f, h * 0.29f), strokeWidth = sw, cap = StrokeCap.Round)
        // TV screen outer rect
        drawRoundRect(
            brush = brush,
            topLeft = Offset(w * 0.14f, h * 0.30f),
            size = Size(w * 0.72f, h * 0.52f),
            cornerRadius = CornerRadius(w * 0.10f, w * 0.10f),
            style = stroke
        )
        // TV stand feet
        drawLine(brush, Offset(w * 0.32f, h * 0.87f), Offset(w * 0.68f, h * 0.87f), strokeWidth = sw, cap = StrokeCap.Round)
        // Center play triangle
        val play = Path().apply {
            moveTo(w * 0.43f, h * 0.46f)
            lineTo(w * 0.63f, h * 0.56f)
            lineTo(w * 0.43f, h * 0.66f)
            close()
        }
        drawPath(play, brush = brush)
    }
}

@Composable
fun GoldMoviesIcon(modifier: Modifier = Modifier, size: Dp = 44.dp, tint: Color? = null) {
    val brush = goldBrushOrSolid(tint)
    Canvas(modifier = modifier.size(size)) {
        val w = this.size.width
        val h = this.size.height
        val sw = w * 0.075f
        drawArc(
            brush = brush,
            startAngle = -55f,
            sweepAngle = 315f,
            useCenter = false,
            topLeft = Offset(w * 0.14f, h * 0.14f),
            size = Size(w * 0.72f, h * 0.72f),
            style = Stroke(width = sw, cap = StrokeCap.Round)
        )
        val play = Path().apply {
            moveTo(w * 0.42f, h * 0.36f)
            lineTo(w * 0.67f, h * 0.50f)
            lineTo(w * 0.42f, h * 0.64f)
            close()
        }
        drawPath(play, brush = brush, style = Stroke(width = sw * 0.85f, cap = StrokeCap.Round, join = StrokeJoin.Round))
    }
}

@Composable
fun GoldSeriesIcon(modifier: Modifier = Modifier, size: Dp = 44.dp, tint: Color? = null) {
    val brush = goldBrushOrSolid(tint)
    Canvas(modifier = modifier.size(size)) {
        val w = this.size.width
        val h = this.size.height
        val sw = w * 0.068f
        val stroke = Stroke(width = sw, cap = StrokeCap.Round, join = StrokeJoin.Round)
        // Base slate box
        drawRoundRect(
            brush = brush,
            topLeft = Offset(w * 0.16f, h * 0.42f),
            size = Size(w * 0.68f, h * 0.42f),
            cornerRadius = CornerRadius(w * 0.06f, w * 0.06f),
            style = stroke
        )
        // Hinged top clapper tilted up slightly
        val clap = Path().apply {
            moveTo(w * 0.15f, h * 0.34f)
            lineTo(w * 0.80f, h * 0.18f)
            lineTo(w * 0.83f, h * 0.30f)
            lineTo(w * 0.18f, h * 0.44f)
            close()
        }
        drawPath(clap, brush = brush, style = stroke)
        // Diagonal clapper stripes
        drawLine(brush, Offset(w * 0.32f, h * 0.30f), Offset(w * 0.38f, h * 0.40f), strokeWidth = sw)
        drawLine(brush, Offset(w * 0.52f, h * 0.25f), Offset(w * 0.58f, h * 0.35f), strokeWidth = sw)
        drawLine(brush, Offset(w * 0.70f, h * 0.21f), Offset(w * 0.75f, h * 0.31f), strokeWidth = sw)
    }
}

@Composable
fun GoldAccountIcon(modifier: Modifier = Modifier, size: Dp = 44.dp, tint: Color? = null) {
    val brush = goldBrushOrSolid(tint)
    Canvas(modifier = modifier.size(size)) {
        val w = this.size.width
        val h = this.size.height
        val sw = w * 0.068f
        val stroke = Stroke(width = sw, cap = StrokeCap.Round, join = StrokeJoin.Round)
        // Primary user head
        drawCircle(brush = brush, radius = w * 0.14f, center = Offset(w * 0.43f, h * 0.34f), style = stroke)
        // Primary shoulders
        val body = Path().apply {
            moveTo(w * 0.18f, h * 0.80f)
            quadraticTo(w * 0.43f, h * 0.52f, w * 0.68f, h * 0.80f)
        }
        drawPath(body, brush = brush, style = stroke)
        // Secondary user behind
        drawCircle(brush = brush, radius = w * 0.11f, center = Offset(w * 0.68f, h * 0.38f), style = stroke)
        val body2 = Path().apply {
            moveTo(w * 0.64f, h * 0.60f)
            quadraticTo(w * 0.78f, h * 0.62f, w * 0.84f, h * 0.78f)
        }
        drawPath(body2, brush = brush, style = stroke)
    }
}

@Composable
fun GoldChangePlaylistIcon(modifier: Modifier = Modifier, size: Dp = 44.dp, tint: Color? = null) {
    val brush = goldBrushOrSolid(tint)
    Canvas(modifier = modifier.size(size)) {
        val w = this.size.width
        val h = this.size.height
        val sw = w * 0.068f
        val stroke = Stroke(width = sw, cap = StrokeCap.Round, join = StrokeJoin.Round)
        // Top-right user node
        drawCircle(brush = brush, radius = w * 0.10f, center = Offset(w * 0.68f, h * 0.27f), style = stroke)
        drawArc(brush, 190f, 160f, false, Offset(w * 0.53f, h * 0.38f), Size(w * 0.30f, h * 0.22f), style = stroke)
        // Bottom-left user node
        drawCircle(brush = brush, radius = w * 0.10f, center = Offset(w * 0.32f, h * 0.62f), style = stroke)
        drawArc(brush, 190f, 160f, false, Offset(w * 0.17f, h * 0.73f), Size(w * 0.30f, h * 0.22f), style = stroke)
        // Curved swap arrows
        drawArc(brush, 185f, 75f, false, Offset(w * 0.22f, h * 0.20f), Size(w * 0.32f, h * 0.32f), style = stroke)
        drawArc(brush, 5f, 75f, false, Offset(w * 0.48f, h * 0.52f), Size(w * 0.32f, h * 0.32f), style = stroke)
    }
}

@Composable
fun GoldSettingsIcon(modifier: Modifier = Modifier, size: Dp = 28.dp, tint: Color? = null) {
    val brush = goldBrushOrSolid(tint)
    Canvas(modifier = modifier.size(size)) {
        val w = this.size.width
        val h = this.size.height
        val cx = w / 2f
        val cy = h / 2f
        val sw = w * 0.09f
        val stroke = Stroke(width = sw, cap = StrokeCap.Round)
        drawCircle(brush = brush, radius = w * 0.20f, center = Offset(cx, cy), style = stroke)
        for (i in 0 until 8) {
            val angle = Math.toRadians(i * 45.0)
            val x1 = cx + (w * 0.29f * cos(angle)).toFloat()
            val y1 = cy + (h * 0.29f * sin(angle)).toFloat()
            val x2 = cx + (w * 0.42f * cos(angle)).toFloat()
            val y2 = cy + (h * 0.42f * sin(angle)).toFloat()
            drawLine(brush, Offset(x1, y1), Offset(x2, y2), strokeWidth = w * 0.12f, cap = StrokeCap.Round)
        }
    }
}

@Composable
fun GoldReloadIcon(modifier: Modifier = Modifier, size: Dp = 28.dp, tint: Color? = null) {
    val brush = goldBrushOrSolid(tint)
    Canvas(modifier = modifier.size(size)) {
        val w = this.size.width
        val h = this.size.height
        val sw = w * 0.095f
        drawArc(
            brush = brush,
            startAngle = 35f,
            sweepAngle = 290f,
            useCenter = false,
            topLeft = Offset(w * 0.16f, h * 0.16f),
            size = Size(w * 0.68f, h * 0.68f),
            style = Stroke(width = sw, cap = StrokeCap.Round)
        )
        val arrow = Path().apply {
            moveTo(w * 0.64f, h * 0.16f)
            lineTo(w * 0.84f, h * 0.24f)
            lineTo(w * 0.70f, h * 0.39f)
            close()
        }
        drawPath(arrow, brush = brush)
    }
}

@Composable
fun GoldExitIcon(modifier: Modifier = Modifier, size: Dp = 28.dp, tint: Color? = null) {
    val brush = goldBrushOrSolid(tint)
    Canvas(modifier = modifier.size(size)) {
        val w = this.size.width
        val h = this.size.height
        val sw = w * 0.09f
        val stroke = Stroke(width = sw, cap = StrokeCap.Round, join = StrokeJoin.Round)
        val door = Path().apply {
            moveTo(w * 0.54f, h * 0.18f)
            lineTo(w * 0.20f, h * 0.18f)
            lineTo(w * 0.20f, h * 0.82f)
            lineTo(w * 0.54f, h * 0.82f)
        }
        drawPath(door, brush = brush, style = stroke)
        drawLine(brush, Offset(w * 0.42f, h * 0.50f), Offset(w * 0.82f, h * 0.50f), strokeWidth = sw, cap = StrokeCap.Round)
        drawLine(brush, Offset(w * 0.68f, h * 0.36f), Offset(w * 0.82f, h * 0.50f), strokeWidth = sw, cap = StrokeCap.Round)
        drawLine(brush, Offset(w * 0.68f, h * 0.64f), Offset(w * 0.82f, h * 0.50f), strokeWidth = sw, cap = StrokeCap.Round)
    }
}

@Composable
fun GoldCardEmblem(modifier: Modifier = Modifier) {
    Box(modifier = modifier, contentAlignment = Alignment.Center) {
        BindaasBrandLogo(compact = true)
    }
}
