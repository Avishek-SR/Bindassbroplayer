package com.bindaas.broplayer.ui

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

object GoldPalette {
    val ObsidianBg = Color(0xFF050407)
    val ObsidianDeep = Color(0xFF0B090E)
    val ObsidianPanel = Color(0xFF120F0A)
    val ObsidianSidebar = Color(0xFF0F0C08)
    val ObsidianCard = Color(0xFF19140B)
    val ObsidianCardAlt = Color(0xFF241C0E)

    val GoldBright = Color(0xFFFFE89E)
    val GoldHighlight = Color(0xFFFFD257)
    val GoldPrimary = Color(0xFFD9B23B)
    val GoldRich = Color(0xFFB5891E)
    val GoldDark = Color(0xFF75550D)
    val GoldHairline = Color(0xFF3A2D15)

    val TextGoldLight = Color(0xFFFBF3D5)
    val TextPrimary = Color(0xFFF8F4E8)
    val TextMuted = Color(0xFFAEA082)
    val TextOnGold = Color(0xFF120C03)

    val LiveGreen = Color(0xFF22C55E)
    val ErrorRose = Color(0xFFF43F5E)
    val AmberWarn = Color(0xFFF59E0B)

    val ObsidianAmbientBrush = Brush.radialGradient(
        colors = listOf(
            Color(0xFF34240B),
            Color(0xFF171108),
            Color(0xFF090709),
            Color(0xFF050407)
        ),
        center = Offset(780f, 380f),
        radius = 1350f
    )

    val ObsidianGlassBrush = Brush.verticalGradient(
        colors = listOf(
            Color(0xF01C160B),
            Color(0xF5110E08),
            Color(0xFA0B0906)
        )
    )

    val GoldMetallicBrush = Brush.linearGradient(
        colors = listOf(GoldBright, GoldHighlight, GoldPrimary, GoldRich, GoldBright)
    )

    val GoldVerticalBrush = Brush.verticalGradient(
        colors = listOf(GoldBright, GoldPrimary, GoldDark)
    )

    val GoldHeroTileBrush = Brush.linearGradient(
        colors = listOf(Color(0xFF3A290B), Color(0xFF201707), Color(0xFF110D05))
    )

    val GoldTileBrush = Brush.linearGradient(
        colors = listOf(Color(0xFF231A0B), Color(0xFF140F07))
    )

    val GoldSelectedPillBrush = Brush.horizontalGradient(
        colors = listOf(GoldBright, GoldHighlight, GoldPrimary)
    )

    // Glassico Translucent Layered Surfaces
    val GlassicoPanelBrush = Brush.verticalGradient(
        colors = listOf(
            Color(0xCC241C0F),
            Color(0xD9140F09),
            Color(0xE60B0906)
        )
    )

    val GlassicoCardBrush = Brush.linearGradient(
        colors = listOf(
            Color(0xB82A2011),
            Color(0xCC16110A),
            Color(0xD90E0B07)
        )
    )

    val GlassicoFocusCardBrush = Brush.linearGradient(
        colors = listOf(
            Color(0xDE483412),
            Color(0xEB281D0B),
            Color(0xF2150F06)
        )
    )

    val GlassicoBorderBrush = Brush.verticalGradient(
        colors = listOf(
            Color(0x70FFE89E),
            Color(0x38D9B23B),
            Color(0x18D9B23B)
        )
    )

    val CardScrimBottom = Brush.verticalGradient(
        colors = listOf(
            Color.Transparent,
            Color(0x99080604),
            Color(0xF20D0A05)
        )
    )
}

@Composable
fun GoldFocusableSurface(
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    shape: Shape = RoundedCornerShape(12.dp),
    backgroundBrush: Brush = GoldPalette.GoldTileBrush,
    focusedBackgroundBrush: Brush = GoldPalette.GoldHeroTileBrush,
    normalBorderWidth: Dp = 1.dp,
    focusedBorderWidth: Dp = 2.2.dp,
    focusRequester: FocusRequester? = null,
    enabled: Boolean = true,
    onFocused: (() -> Unit)? = null,
    content: @Composable BoxScope.(isFocused: Boolean) -> Unit
) {
    var isFocused by remember { mutableStateOf(false) }
    val scale by animateFloatAsState(
        targetValue = if (isFocused) 1.028f else 1f,
        animationSpec = tween(110),
        label = "focusScale"
    )
    val borderColor by animateColorAsState(
        targetValue = if (isFocused) GoldPalette.GoldBright else GoldPalette.GoldPrimary.copy(alpha = 0.36f),
        animationSpec = tween(110),
        label = "focusBorder"
    )
    val interactionSource = remember { MutableInteractionSource() }

    val baseMod = modifier
        .graphicsLayer {
            scaleX = scale
            scaleY = scale
        }
        .clip(shape)
        .then(if (focusRequester != null) Modifier.focusRequester(focusRequester) else Modifier)
        .onFocusChanged { state ->
            isFocused = state.isFocused
            if (state.isFocused) onFocused?.invoke()
        }
        .onPreviewKeyEvent { ev ->
            if (enabled && ev.type == KeyEventType.KeyUp &&
                (ev.key == Key.DirectionCenter || ev.key == Key.Enter || ev.key == Key.NumPadEnter)
            ) {
                onClick()
                true
            } else {
                false
            }
        }
        .focusable(enabled = enabled)
        .background(if (isFocused) focusedBackgroundBrush else backgroundBrush, shape)
        .border(
            BorderStroke(if (isFocused) focusedBorderWidth else normalBorderWidth, borderColor),
            shape
        )
        .clickable(
            enabled = enabled,
            interactionSource = interactionSource,
            indication = null,
            onClick = onClick
        )

    Box(modifier = baseMod) {
        content(isFocused)
    }
}
