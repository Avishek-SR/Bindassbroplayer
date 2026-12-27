package com.bindaas.broplayer.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.Backspace
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.LockOpen
import androidx.compose.material.icons.rounded.Shield
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bindaas.broplayer.data.MediaCategory
import com.bindaas.broplayer.data.MediaSection
import com.bindaas.broplayer.data.ParentalHelper

@Composable
fun ParentalPinOverlay(
    mode: ParentalModalMode,
    controller: PlayerController
) {
    var enteredPin by remember(mode) { mutableStateOf("") }
    var firstStepPin by remember(mode) { mutableStateOf<String?>(null) }
    var errorMsg by remember(mode) { mutableStateOf("") }

    val titleText = when (mode) {
        is ParentalModalMode.UnlockSession -> "Parental Lock Required"
        is ParentalModalMode.DisableLock -> "Enter PIN to Disable Lock"
        is ParentalModalMode.EnableWithNewPin ->
            if (firstStepPin == null) "Create 4-Digit Parental PIN" else "Confirm Your 4-Digit PIN"
        is ParentalModalMode.ChangePin ->
            if (firstStepPin == null) "Enter New 4-Digit PIN" else "Confirm New 4-Digit PIN"
    }

    val subtitleText = when (mode) {
        is ParentalModalMode.UnlockSession ->
            if (mode.targetLabel.isNotBlank()) "Locked: ${mode.targetLabel} • Enter 4-digit PIN (default 0000)"
            else "Enter 4-digit PIN to unlock adult & locked categories"
        is ParentalModalMode.DisableLock -> "Confirm PIN to turn off Parental Lock"
        is ParentalModalMode.EnableWithNewPin ->
            if (firstStepPin == null) "Adult (18+/XXX) & selected categories will require this PIN"
            else "Re-enter the same 4 digits to activate lock"
        is ParentalModalMode.ChangePin ->
            if (firstStepPin == null) "Choose a new 4-digit PIN code"
            else "Re-enter the same 4 digits to update"
    }

    fun handleDigit(digit: String) {
        if (enteredPin.length >= 4) return
        errorMsg = ""
        val next = enteredPin + digit
        enteredPin = next
        if (next.length == 4) {
            when (mode) {
                is ParentalModalMode.UnlockSession, is ParentalModalMode.DisableLock -> {
                    val ok = controller.verifyParentalPin(next)
                    if (!ok) {
                        errorMsg = "Incorrect PIN. Try again."
                        enteredPin = ""
                    }
                }
                is ParentalModalMode.EnableWithNewPin, is ParentalModalMode.ChangePin -> {
                    val prev = firstStepPin
                    if (prev == null) {
                        firstStepPin = next
                        enteredPin = ""
                    } else if (prev == next) {
                        controller.saveNewParentalPin(
                            newPin = next,
                            enableParental = mode is ParentalModalMode.EnableWithNewPin
                        )
                    } else {
                        errorMsg = "PINs did not match. Try again."
                        firstStepPin = null
                        enteredPin = ""
                    }
                }
            }
        }
    }

    val firstKeyFocus = remember(mode) { FocusRequester() }
    LaunchedEffect(mode) {
        kotlinx.coroutines.delay(40L)
        runCatching { firstKeyFocus.requestFocus() }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xE8040306))
            .focusProperties { canFocus = false }
            .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) {}
            .padding(24.dp),
        contentAlignment = Alignment.Center
    ) {
        Column(
            modifier = Modifier
                .width(420.dp)
                .background(GoldPalette.ObsidianGlassBrush, RoundedCornerShape(18.dp))
                .border(1.5.dp, GoldPalette.GoldPrimary.copy(alpha = 0.78f), RoundedCornerShape(18.dp))
                .focusGroup()
                .onPreviewKeyEvent { ev ->
                    if (ev.type != KeyEventType.KeyUp) return@onPreviewKeyEvent false
                    val digit = when (ev.key) {
                        Key.Zero, Key.NumPad0 -> "0"
                        Key.One, Key.NumPad1 -> "1"
                        Key.Two, Key.NumPad2 -> "2"
                        Key.Three, Key.NumPad3 -> "3"
                        Key.Four, Key.NumPad4 -> "4"
                        Key.Five, Key.NumPad5 -> "5"
                        Key.Six, Key.NumPad6 -> "6"
                        Key.Seven, Key.NumPad7 -> "7"
                        Key.Eight, Key.NumPad8 -> "8"
                        Key.Nine, Key.NumPad9 -> "9"
                        else -> null
                    }
                    if (digit != null) {
                        handleDigit(digit)
                        true
                    } else if (ev.key == Key.Backspace) {
                        if (enteredPin.isNotEmpty()) enteredPin = enteredPin.dropLast(1)
                        errorMsg = ""
                        true
                    } else {
                        false
                    }
                }
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 22.dp, vertical = 14.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(9.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    modifier = Modifier.weight(1f)
                ) {
                    Box(
                        modifier = Modifier
                            .size(32.dp)
                            .clip(CircleShape)
                            .background(GoldPalette.GoldSelectedPillBrush),
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Lock,
                            contentDescription = null,
                            tint = GoldPalette.TextOnGold,
                            modifier = Modifier.size(17.dp)
                        )
                    }
                    Text(
                        text = titleText,
                        color = GoldPalette.GoldBright,
                        fontSize = 16.sp,
                        fontWeight = FontWeight.Bold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }

                GoldFocusableSurface(
                    onClick = { controller.dismissParentalModal() },
                    shape = CircleShape
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Close,
                        contentDescription = "Cancel",
                        tint = GoldPalette.TextGoldLight,
                        modifier = Modifier.padding(6.dp).size(18.dp)
                    )
                }
            }

            Text(
                text = subtitleText,
                color = GoldPalette.TextMuted,
                fontSize = 12.sp,
                maxLines = 2
            )

            // 4-dot PIN indicator bar
            Row(
                horizontalArrangement = Arrangement.spacedBy(14.dp),
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.padding(vertical = 4.dp)
            ) {
                repeat(4) { idx ->
                    val filled = idx < enteredPin.length
                    Box(
                        modifier = Modifier
                            .size(width = 48.dp, height = 46.dp)
                            .clip(RoundedCornerShape(10.dp))
                            .background(if (filled) Color(0xFF2E220A) else Color(0xFF0E0B07))
                            .border(
                                width = 1.4.dp,
                                color = when {
                                    errorMsg.isNotEmpty() -> GoldPalette.ErrorRose
                                    filled -> GoldPalette.GoldBright
                                    else -> GoldPalette.GoldHairline
                                },
                                shape = RoundedCornerShape(10.dp)
                            ),
                        contentAlignment = Alignment.Center
                    ) {
                        if (filled) {
                            Box(
                                modifier = Modifier
                                    .size(12.dp)
                                    .clip(CircleShape)
                                    .background(GoldPalette.GoldBright)
                            )
                        }
                    }
                }
            }

            if (errorMsg.isNotEmpty()) {
                Text(
                    text = errorMsg,
                    color = GoldPalette.ErrorRose,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.SemiBold
                )
            }

            // Touch + TV D-Pad numeric keypad
            val rows = listOf(
                listOf("1", "2", "3"),
                listOf("4", "5", "6"),
                listOf("7", "8", "9"),
                listOf("CLR", "0", "DEL")
            )
            Column(
                modifier = Modifier.fillMaxWidth(),
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                rows.forEach { rowKeys ->
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        rowKeys.forEach { key ->
                            GoldFocusableSurface(
                                onClick = {
                                    when (key) {
                                        "CLR" -> {
                                            enteredPin = ""
                                            errorMsg = ""
                                        }
                                        "DEL" -> {
                                            if (enteredPin.isNotEmpty()) enteredPin = enteredPin.dropLast(1)
                                            errorMsg = ""
                                        }
                                        else -> handleDigit(key)
                                    }
                                },
                                focusRequester = if (key == "1") firstKeyFocus else null,
                                modifier = Modifier
                                    .weight(1f)
                                    .height(40.dp),
                                shape = RoundedCornerShape(10.dp),
                                backgroundBrush = GoldPalette.GoldTileBrush
                            ) { focused ->
                                Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                                    if (key == "DEL") {
                                        Icon(
                                            imageVector = Icons.AutoMirrored.Rounded.Backspace,
                                            contentDescription = "Backspace",
                                            tint = if (focused) GoldPalette.GoldBright else GoldPalette.TextGoldLight,
                                            modifier = Modifier.size(18.dp)
                                        )
                                    } else {
                                        Text(
                                            text = key,
                                            color = if (focused) GoldPalette.GoldBright else GoldPalette.TextGoldLight,
                                            fontSize = if (key == "CLR") 12.sp else 18.sp,
                                            fontWeight = FontWeight.Bold
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
fun CategoryLockManagerOverlay(
    state: BindaasUiState,
    controller: PlayerController
) {
    var activeTab by remember { mutableStateOf(MediaSection.LIVE) }
    val categories: List<MediaCategory> = when (activeTab) {
        MediaSection.LIVE -> state.content.liveCategories
        MediaSection.MOVIES -> state.content.vodCategories
        MediaSection.SERIES -> state.content.seriesCategories
    }

    val doneFocus = remember { FocusRequester() }
    LaunchedEffect(Unit) {
        kotlinx.coroutines.delay(40L)
        runCatching { doneFocus.requestFocus() }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xE8040306))
            .focusProperties { canFocus = false }
            .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) {
                controller.setShowCategoryLockManager(false)
            }
            .padding(24.dp),
        contentAlignment = Alignment.Center
    ) {
        Column(
            modifier = Modifier
                .fillMaxSize(0.88f)
                .background(GoldPalette.ObsidianGlassBrush, RoundedCornerShape(16.dp))
                .border(1.5.dp, GoldPalette.GoldPrimary.copy(alpha = 0.78f), RoundedCornerShape(16.dp))
                .focusGroup()
                .padding(20.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                    modifier = Modifier.weight(1f).padding(end = 10.dp)
                ) {
                    Icon(Icons.Rounded.Shield, null, tint = GoldPalette.GoldBright, modifier = Modifier.size(24.dp))
                    Column {
                        Text(
                            text = "Lock Categories (Live, Movies, Series)",
                            color = GoldPalette.GoldBright,
                            fontSize = 17.sp,
                            fontWeight = FontWeight.Bold,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        Text(
                            text = "18+/Adult categories are auto-locked; tap any category to manually lock/unlock",
                            color = GoldPalette.TextMuted,
                            fontSize = 11.sp,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }
                GoldFocusableSurface(
                    onClick = { controller.setShowCategoryLockManager(false) },
                    focusRequester = doneFocus,
                    shape = RoundedCornerShape(8.dp),
                    backgroundBrush = GoldPalette.GoldSelectedPillBrush
                ) {
                    Text(
                        text = "Done",
                        color = GoldPalette.TextOnGold,
                        fontWeight = FontWeight.Bold,
                        fontSize = 13.sp,
                        modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp)
                    )
                }
            }

            Spacer(Modifier.height(12.dp))

            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                listOf(
                    MediaSection.LIVE to "Live (${state.content.liveCategories.size})",
                    MediaSection.MOVIES to "Movies (${state.content.vodCategories.size})",
                    MediaSection.SERIES to "Series (${state.content.seriesCategories.size})"
                ).forEach { (sec, label) ->
                    val selected = sec == activeTab
                    GoldFocusableSurface(
                        onClick = { activeTab = sec },
                        shape = RoundedCornerShape(8.dp),
                        backgroundBrush = if (selected) GoldPalette.GoldSelectedPillBrush else GoldPalette.GoldTileBrush
                    ) {
                        Text(
                            text = label,
                            color = if (selected) GoldPalette.TextOnGold else GoldPalette.TextGoldLight,
                            fontSize = 13.sp,
                            fontWeight = FontWeight.SemiBold,
                            modifier = Modifier.padding(horizontal = 14.dp, vertical = 8.dp)
                        )
                    }
                }
            }

            Spacer(Modifier.height(12.dp))

            if (categories.isEmpty()) {
                Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    Text("No categories loaded in this section", color = GoldPalette.TextMuted)
                }
            } else {
                LazyColumn(
                    modifier = Modifier.fillMaxSize(),
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    items(categories, key = { "${activeTab.name}_${it.id}" }) { cat ->
                        val manuallyLocked = state.settings.parentalLockedCategoryIds.contains(cat.id)
                        val autoAdult = state.settings.parentalLockAdultAuto && ParentalHelper.isAdultText(cat.name)
                        val isLocked = manuallyLocked || autoAdult

                        GoldFocusableSurface(
                            onClick = { controller.toggleCategoryLock(cat.id) },
                            modifier = Modifier.fillMaxWidth(),
                            shape = RoundedCornerShape(10.dp),
                            backgroundBrush = if (isLocked) GoldPalette.GoldHeroTileBrush else GoldPalette.GoldTileBrush
                        ) {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(horizontal = 14.dp, vertical = 10.dp),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Row(
                                    modifier = Modifier.weight(1f),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                                ) {
                                    Icon(
                                        imageVector = if (isLocked) Icons.Rounded.Lock else Icons.Rounded.LockOpen,
                                        contentDescription = null,
                                        tint = if (isLocked) GoldPalette.GoldBright else GoldPalette.TextMuted,
                                        modifier = Modifier.size(18.dp)
                                    )
                                    Text(
                                        text = "${cat.name} (${cat.count})",
                                        color = GoldPalette.TextGoldLight,
                                        fontSize = 14.sp,
                                        fontWeight = if (isLocked) FontWeight.SemiBold else FontWeight.Normal,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                }

                                Text(
                                    text = when {
                                        manuallyLocked && autoAdult -> "Locked (PIN + Auto)"
                                        manuallyLocked -> "Locked (Manual)"
                                        autoAdult -> "Auto-Locked (18+)"
                                        else -> "Open"
                                    },
                                    color = if (isLocked) GoldPalette.GoldBright else GoldPalette.TextMuted,
                                    fontSize = 11.sp,
                                    fontWeight = FontWeight.SemiBold
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}
