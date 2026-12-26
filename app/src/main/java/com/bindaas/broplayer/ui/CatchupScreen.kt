package com.bindaas.broplayer.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.horizontalScroll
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
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.History
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImage
import coil3.request.ImageRequest
import coil3.request.crossfade
import coil3.size.Precision
import coil3.request.crossfade
import com.bindaas.broplayer.data.EpgProgram
import com.bindaas.broplayer.data.IstTimeHelper
import com.bindaas.broplayer.data.LiveChannel
import com.bindaas.broplayer.data.ParentalHelper
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext

@Composable
fun CatchupScreen(
    state: BindaasUiState,
    controller: PlayerController
) {
    val pSettings = state.settings
    val pUnlocked = state.parentalUnlocked
    val rawCategories = state.content.liveCategories
    val lockedCatIds = remember(
        rawCategories,
        pSettings.parentalEnabled,
        pSettings.parentalLockAdultAuto,
        pSettings.parentalLockedCategoryIds,
        pUnlocked
    ) {
        ParentalHelper.computeLockedCategoryIds(rawCategories, pSettings, pUnlocked)
    }

    var searchQuery by remember { mutableStateOf("") }
    var selectedDayIdx by remember { mutableIntStateOf(0) }
    val days = remember { IstTimeHelper.last7IstDays() }

    val catchupChannels by produceState(
        initialValue = emptyList<LiveChannel>(),
        state.content.liveChannels,
        searchQuery,
        lockedCatIds,
        pSettings.hiddenLiveCategoryIds
    ) {
        if (searchQuery.isNotEmpty()) delay(80L)
        value = withContext(Dispatchers.Default) {
            val q = searchQuery.trim().lowercase()
            val hidden = pSettings.hiddenLiveCategoryIds
            state.content.liveChannels.filter { ch ->
                (ch.tvArchive || ch.tvArchiveDurationDays > 0) &&
                    !lockedCatIds.contains(ch.categoryId) &&
                    !hidden.contains(ch.categoryId) &&
                    (q.isEmpty() || ch.name.lowercase().contains(q) || ch.categoryName.lowercase().contains(q))
            }.distinctBy { it.id }
        }
    }

    val activeChannel: LiveChannel? = remember(catchupChannels, state.selectedLiveChannelId) {
        catchupChannels.firstOrNull { it.id == state.selectedLiveChannelId } ?: catchupChannels.firstOrNull()
    }

    LaunchedEffect(activeChannel?.id) {
        val ch = activeChannel ?: return@LaunchedEffect
        delay(150L)
        controller.loadChannelEpg(ch)
    }

    val nowSec = IstTimeHelper.nowEpochSec()
    val groupedPastByDay = remember(state.epgPrograms, nowSec) {
        val grouped = HashMap<String, MutableList<EpgProgram>>()
        for (prog in state.epgPrograms) {
            if (IstTimeHelper.isPastCatchup(prog, nowSec)) {
                val dk = IstTimeHelper.istDayKey(prog.startEpoch)
                if (dk.isNotEmpty()) {
                    grouped.getOrPut(dk) { ArrayList() }.add(prog)
                }
            }
        }
        grouped
    }

    val selectedDayKey = days.getOrNull(selectedDayIdx)?.dayKey ?: ""
    val dayPrograms = remember(groupedPastByDay, selectedDayKey, selectedDayIdx) {
        val list = groupedPastByDay[selectedDayKey].orEmpty()
        if (selectedDayIdx == 0) list.sortedByDescending { it.startEpoch } else list.sortedBy { it.startEpoch }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(GoldPalette.ObsidianAmbientBrush)
    ) {
        Column(modifier = Modifier.fillMaxSize()) {
            // Top Bar
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(54.dp)
                    .background(Color(0xFF0A0805))
                    .border(1.dp, GoldPalette.GoldHairline)
                    .padding(horizontal = 18.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    modifier = Modifier.weight(1f)
                ) {
                    GoldFocusableSurface(
                        onClick = { controller.navigateTo(AppScreen.Home) },
                        shape = RoundedCornerShape(8.dp)
                    ) {
                        Row(
                            modifier = Modifier.padding(horizontal = 10.dp, vertical = 7.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Icon(Icons.AutoMirrored.Rounded.ArrowBack, "Home", tint = GoldPalette.GoldBright, modifier = Modifier.size(16.dp))
                            Spacer(Modifier.width(5.dp))
                            Text("Home", color = GoldPalette.GoldBright, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
                        }
                    }
                    Icon(Icons.Rounded.History, null, tint = GoldPalette.GoldBright, modifier = Modifier.size(20.dp))
                    Text(
                        text = "7-Day Catchup (${catchupChannels.size})",
                        color = GoldPalette.GoldBright,
                        fontSize = 15.sp,
                        fontWeight = FontWeight.Bold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f, fill = false)
                    )
                }

                // Responsive Search Pill
                Row(
                    modifier = Modifier
                        .weight(0.75f, fill = false)
                        .padding(horizontal = 8.dp)
                        .widthIn(min = 95.dp, max = 230.dp)
                        .height(34.dp)
                        .background(Color(0xFF141008), RoundedCornerShape(17.dp))
                        .border(1.dp, GoldPalette.GoldPrimary.copy(alpha = 0.6f), RoundedCornerShape(17.dp))
                        .padding(horizontal = 11.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Icon(Icons.Rounded.Search, null, tint = GoldPalette.GoldBright, modifier = Modifier.size(16.dp))
                    Spacer(Modifier.width(6.dp))
                    Box(modifier = Modifier.weight(1f), contentAlignment = Alignment.CenterStart) {
                        if (searchQuery.isEmpty()) {
                            Text("Search catchup...", color = GoldPalette.TextMuted, fontSize = 12.sp)
                        }
                        BasicTextField(
                            value = searchQuery,
                            onValueChange = { searchQuery = it },
                            singleLine = true,
                            textStyle = TextStyle(color = GoldPalette.TextGoldLight, fontSize = 12.sp),
                            cursorBrush = SolidColor(GoldPalette.GoldBright),
                            modifier = Modifier.fillMaxWidth()
                        )
                    }
                    if (searchQuery.isNotEmpty()) {
                        Box(
                            modifier = Modifier.size(20.dp).clickable { searchQuery = "" },
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(Icons.Rounded.Close, "Clear", tint = GoldPalette.GoldBright, modifier = Modifier.size(14.dp))
                        }
                    }
                }

                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text(
                        text = IstTimeHelper.formatCurrentIstClock(pSettings.use24HourTime),
                        color = GoldPalette.GoldPrimary,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold,
                        modifier = Modifier
                            .background(Color(0xFF1A1408), RoundedCornerShape(8.dp))
                            .border(0.8.dp, GoldPalette.GoldHairline, RoundedCornerShape(8.dp))
                            .padding(horizontal = 9.dp, vertical = 4.dp)
                    )
                    BindaasBrandLogo(compact = true)
                }
            }

            if (catchupChannels.isEmpty()) {
                Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        Icon(Icons.Rounded.History, null, tint = GoldPalette.GoldPrimary.copy(alpha = 0.6f), modifier = Modifier.size(52.dp))
                        Text(
                            text = if (state.activePlaylist == null) "No Active Playlist" else "No Catchup-Enabled Channels Found",
                            color = GoldPalette.GoldBright,
                            fontSize = 18.sp,
                            fontWeight = FontWeight.Bold
                        )
                        Text(
                            text = if (state.activePlaylist == null) {
                                "Import or select an Xtream playlist first"
                            } else {
                                "Tap Refresh Playlist if your server added tv_archive catchup channels recently"
                            },
                            color = GoldPalette.TextMuted,
                            fontSize = 13.sp
                        )
                        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            if (state.activePlaylist != null) {
                                GoldFocusableSurface(
                                    onClick = { controller.reloadActivePlaylist() },
                                    shape = RoundedCornerShape(8.dp),
                                    backgroundBrush = GoldPalette.GoldSelectedPillBrush
                                ) {
                                    Row(
                                        modifier = Modifier.padding(horizontal = 16.dp, vertical = 9.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                                    ) {
                                        Icon(Icons.Rounded.Refresh, null, tint = GoldPalette.TextOnGold, modifier = Modifier.size(16.dp))
                                        Text("Refresh Playlist", color = GoldPalette.TextOnGold, fontWeight = FontWeight.Bold, fontSize = 13.sp)
                                    }
                                }
                            }
                            GoldFocusableSurface(
                                onClick = { controller.navigateTo(AppScreen.Home) },
                                shape = RoundedCornerShape(8.dp)
                            ) {
                                Text("Back to Home", color = GoldPalette.GoldBright, fontSize = 13.sp, modifier = Modifier.padding(horizontal = 16.dp, vertical = 9.dp))
                            }
                        }
                    }
                }
            } else {
                // Main 2-Pane Split: Left Catchup Channels List | Right 7-Day Selector + Schedule
                Row(modifier = Modifier.fillMaxSize()) {
                    // Left: Catchup Available Channels Only
                    LazyColumn(
                        modifier = Modifier
                            .weight(0.36f)
                            .fillMaxHeight()
                            .background(Color(0xFF0C0A07))
                            .border(0.8.dp, GoldPalette.GoldHairline)
                    ) {
                        items(catchupChannels, key = { "cu_${it.id}" }) { ch ->
                            CatchupChannelRow(
                                channel = ch,
                                selected = activeChannel?.id == ch.id,
                                onClick = { controller.loadChannelEpg(ch) }
                            )
                        }
                    }

                    // Right: 7-Day Calendar Ribbon + Shows for Selected Day (India Time IST)
                    Column(
                        modifier = Modifier
                            .weight(0.64f)
                            .fillMaxHeight()
                            .padding(14.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        activeChannel?.let { ch ->
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Column(modifier = Modifier.weight(1f)) {
                                    Text(
                                        text = "${ch.num}. ${ch.name}",
                                        color = GoldPalette.GoldBright,
                                        fontSize = 18.sp,
                                        fontWeight = FontWeight.Bold,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                    val daysLabel = if (ch.tvArchiveDurationDays > 0) "${ch.tvArchiveDurationDays} days archive" else "TV Archive"
                                    Text(
                                        text = "${ch.categoryName} • $daysLabel (India Time IST)",
                                        color = GoldPalette.TextMuted,
                                        fontSize = 12.sp
                                    )
                                }
                            }
                        }

                        // 7-Day IST Selector Ribbon
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .horizontalScroll(rememberScrollState()),
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            days.forEachIndexed { idx, dayOpt ->
                                val count = groupedPastByDay[dayOpt.dayKey]?.size ?: 0
                                val selected = idx == selectedDayIdx
                                GoldFocusableSurface(
                                    onClick = { selectedDayIdx = idx },
                                    shape = RoundedCornerShape(8.dp),
                                    backgroundBrush = if (selected) GoldPalette.GoldSelectedPillBrush else GoldPalette.GoldTileBrush
                                ) {
                                    Text(
                                        text = if (count > 0) "${dayOpt.label} ($count)" else dayOpt.label,
                                        color = if (selected) GoldPalette.TextOnGold else GoldPalette.TextGoldLight,
                                        fontSize = 12.sp,
                                        fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium,
                                        modifier = Modifier.padding(horizontal = 12.dp, vertical = 7.dp)
                                    )
                                }
                            }
                        }

                        // Programs List for Selected Day
                        when {
                            state.isLoadingEpg -> {
                                Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                                    Column(horizontalAlignment = Alignment.CenterHorizontally) {
                                        CircularProgressIndicator(color = GoldPalette.GoldBright)
                                        Spacer(Modifier.height(8.dp))
                                        Text("Loading 7-day India-time archive...", color = GoldPalette.TextGoldLight, fontSize = 13.sp)
                                    }
                                }
                            }
                            dayPrograms.isEmpty() -> {
                                Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                                    Text(
                                        text = "No past catchup programs returned for ${days.getOrNull(selectedDayIdx)?.label ?: "this day"}",
                                        color = GoldPalette.TextMuted,
                                        fontSize = 13.sp
                                    )
                                }
                            }
                            else -> {
                                val ch = activeChannel
                                LazyColumn(
                                    modifier = Modifier.fillMaxSize(),
                                    verticalArrangement = Arrangement.spacedBy(8.dp)
                                ) {
                                    itemsIndexed(
                                        items = dayPrograms,
                                        key = { idx, prog -> "epg_${idx}_${prog.startEpoch}" }
                                    ) { _, prog ->
                                        val sTime = IstTimeHelper.formatIstTime(prog.startEpoch, prog.start, pSettings.use24HourTime)
                                        val eTime = IstTimeHelper.formatIstTime(prog.stopEpoch, prog.end, pSettings.use24HourTime)
                                        val dur = IstTimeHelper.formatDurationMins(prog.startEpoch, prog.stopEpoch)

                                        Row(
                                            modifier = Modifier
                                                .fillMaxWidth()
                                                .background(Color(0xFF141008), RoundedCornerShape(10.dp))
                                                .border(0.9.dp, GoldPalette.GoldHairline, RoundedCornerShape(10.dp))
                                                .padding(horizontal = 14.dp, vertical = 10.dp),
                                            verticalAlignment = Alignment.CenterVertically,
                                            horizontalArrangement = Arrangement.SpaceBetween
                                        ) {
                                            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                                                Text(
                                                    text = if (dur.isNotBlank()) "$sTime - $eTime  •  $dur" else "$sTime - $eTime",
                                                    color = GoldPalette.GoldPrimary,
                                                    fontSize = 11.sp,
                                                    fontWeight = FontWeight.Bold
                                                )
                                                Text(
                                                    text = prog.title,
                                                    color = GoldPalette.GoldBright,
                                                    fontSize = 14.sp,
                                                    fontWeight = FontWeight.SemiBold,
                                                    maxLines = 1,
                                                    overflow = TextOverflow.Ellipsis
                                                )
                                                if (prog.description.isNotBlank()) {
                                                    Text(
                                                        text = prog.description,
                                                        color = GoldPalette.TextMuted,
                                                        fontSize = 11.sp,
                                                        maxLines = 2,
                                                        overflow = TextOverflow.Ellipsis
                                                    )
                                                }
                                            }

                                            if (ch != null) {
                                                Spacer(Modifier.width(12.dp))
                                                GoldFocusableSurface(
                                                    onClick = { controller.playCatchupProgram(ch, prog, fromCatchupScreen = true) },
                                                    shape = RoundedCornerShape(8.dp),
                                                    backgroundBrush = GoldPalette.GoldSelectedPillBrush
                                                ) {
                                                    Row(
                                                        modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp),
                                                        verticalAlignment = Alignment.CenterVertically,
                                                        horizontalArrangement = Arrangement.spacedBy(4.dp)
                                                    ) {
                                                        Icon(Icons.Rounded.PlayArrow, null, tint = GoldPalette.TextOnGold, modifier = Modifier.size(16.dp))
                                                        Text("Watch", color = GoldPalette.TextOnGold, fontSize = 12.sp, fontWeight = FontWeight.Bold)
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
            }
        }
    }
}

@Composable
private fun CatchupChannelRow(
    channel: LiveChannel,
    selected: Boolean,
    onClick: () -> Unit
) {
    val context = LocalContext.current
    var focused by remember { mutableStateOf(false) }
    val logoReq = remember(channel.logoUrl) {
        if (channel.logoUrl.isBlank()) null
        else ImageRequest.Builder(context)
            .data(channel.logoUrl)
            .size(84, 84)
            .precision(Precision.INEXACT)
            .memoryCacheKey("logo_${channel.id}_${channel.logoUrl.hashCode()}")
            .diskCacheKey("logo_${channel.id}_${channel.logoUrl.hashCode()}")
            .crossfade(100)
            .build()
    }

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .onFocusChanged { focused = it.isFocused }
            .onPreviewKeyEvent { ev ->
                if (ev.type == KeyEventType.KeyUp && (ev.key == Key.DirectionCenter || ev.key == Key.Enter || ev.key == Key.NumPadEnter)) {
                    onClick()
                    true
                } else false
            }
            .focusable()
            .background(
                when {
                    focused -> Brush.horizontalGradient(listOf(Color(0xFF42300C), Color(0xFF211706)))
                    selected -> SolidColor(Color(0xFF281F0C))
                    else -> SolidColor(Color.Transparent)
                }
            )
            .clickable(onClick = onClick)
            .padding(horizontal = 10.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Box(
            modifier = Modifier
                .size(28.dp)
                .clip(RoundedCornerShape(5.dp))
                .background(Color(0xFF0A0805))
                .border(0.7.dp, GoldPalette.GoldHairline, RoundedCornerShape(5.dp)),
            contentAlignment = Alignment.Center
        ) {
            Text("B", color = GoldPalette.GoldPrimary.copy(alpha = 0.7f), fontSize = 11.sp, fontWeight = FontWeight.ExtraBold)
            if (logoReq != null) {
                AsyncImage(
                    model = logoReq,
                    contentDescription = null,
                    contentScale = ContentScale.Fit,
                    modifier = Modifier.fillMaxSize().padding(2.dp)
                )
            }
        }

        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = channel.name,
                color = if (selected || focused) GoldPalette.GoldBright else GoldPalette.TextGoldLight,
                fontSize = 13.sp,
                fontWeight = if (selected || focused) FontWeight.Bold else FontWeight.Medium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            Text(
                text = channel.categoryName,
                color = GoldPalette.TextMuted,
                fontSize = 10.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }

        val badgeText = if (channel.tvArchiveDurationDays > 0) "${channel.tvArchiveDurationDays}D" else "REC"
        Text(
            text = badgeText,
            color = if (selected) GoldPalette.TextOnGold else GoldPalette.GoldBright,
            fontSize = 10.sp,
            fontWeight = FontWeight.Bold,
            modifier = Modifier
                .background(
                    if (selected) GoldPalette.GoldSelectedPillBrush else SolidColor(Color(0xFF1D1508)),
                    RoundedCornerShape(5.dp)
                )
                .padding(horizontal = 6.dp, vertical = 2.dp)
        )
    }
}
