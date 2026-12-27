package com.bindaas.broplayer.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusGroup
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
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bindaas.broplayer.data.DownloadTaskInfo

@Composable
fun DownloadsModalOverlay(
    state: BindaasUiState,
    controller: PlayerController
) {
    val sortedTasks = remember(state.downloads) {
        state.downloads.values.sortedWith(
            compareBy<DownloadTaskInfo>(
                {
                    when {
                        it.isActive -> 0
                        it.isCompleted -> 1
                        else -> 2
                    }
                },
                { -it.dmId }
            )
        )
    }

    val closeFocus = remember { FocusRequester() }
    LaunchedEffect(Unit) {
        kotlinx.coroutines.delay(40L)
        runCatching { closeFocus.requestFocus() }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black.copy(alpha = 0.84f))
            .focusProperties { canFocus = false }
            .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) {
                controller.setShowDownloads(false)
            }
            .padding(24.dp),
        contentAlignment = Alignment.Center
    ) {
        Column(
            modifier = Modifier
                .fillMaxSize(0.9f)
                .background(GoldPalette.ObsidianPanel, RoundedCornerShape(14.dp))
                .border(1.5.dp, GoldPalette.GoldPrimary, RoundedCornerShape(14.dp))
                .focusGroup()
                .padding(18.dp)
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
                    Icon(
                        imageVector = Icons.Rounded.Download,
                        contentDescription = null,
                        tint = GoldPalette.GoldBright,
                        modifier = Modifier.size(26.dp)
                    )
                    Column {
                        Text(
                            text = "Downloads (${sortedTasks.size})",
                            color = GoldPalette.GoldBright,
                            fontSize = 19.sp,
                            fontWeight = FontWeight.Bold,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        Text(
                            text = "Saved inside Downloads/BindaasBroPlayer",
                            color = GoldPalette.TextMuted,
                            fontSize = 11.sp,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }

                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    if (sortedTasks.any { it.isCompleted || it.isFailed }) {
                        GoldFocusableSurface(
                            onClick = { controller.clearFinishedDownloads() },
                            shape = RoundedCornerShape(8.dp)
                        ) {
                            Text(
                                text = "Clear Finished",
                                color = GoldPalette.TextGoldLight,
                                fontSize = 13.sp,
                                modifier = Modifier.padding(horizontal = 14.dp, vertical = 8.dp)
                            )
                        }
                    }
                    GoldFocusableSurface(
                        onClick = { controller.setShowDownloads(false) },
                        focusRequester = closeFocus,
                        shape = RoundedCornerShape(8.dp),
                        backgroundBrush = GoldPalette.GoldSelectedPillBrush
                    ) {
                        Row(
                            modifier = Modifier.padding(horizontal = 14.dp, vertical = 8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(4.dp)
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.Close,
                                contentDescription = "Close",
                                tint = GoldPalette.TextOnGold,
                                modifier = Modifier.size(16.dp)
                            )
                            Text(
                                text = "Close",
                                color = GoldPalette.TextOnGold,
                                fontWeight = FontWeight.Bold,
                                fontSize = 13.sp
                            )
                        }
                    }
                }
            }

            Spacer(modifier = Modifier.height(14.dp))

            if (sortedTasks.isEmpty()) {
                Box(
                    modifier = Modifier.fillMaxSize(),
                    contentAlignment = Alignment.Center
                ) {
                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Download,
                            contentDescription = null,
                            tint = GoldPalette.GoldPrimary.copy(alpha = 0.55f),
                            modifier = Modifier.size(48.dp)
                        )
                        Text(
                            text = "No downloads yet",
                            color = GoldPalette.GoldBright,
                            fontSize = 17.sp,
                            fontWeight = FontWeight.SemiBold
                        )
                        Text(
                            text = "Tap the Download icon on any Movie or Series episode for offline playback",
                            color = GoldPalette.TextMuted,
                            fontSize = 13.sp
                        )
                    }
                }
            } else {
                LazyColumn(
                    modifier = Modifier.fillMaxSize(),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    items(sortedTasks, key = { it.key }) { task ->
                        DownloadTaskRow(
                            task = task,
                            onPlay = { controller.playOfflineDownload(task) },
                            onDelete = { controller.removeDownload(task.key) }
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun DownloadTaskRow(
    task: DownloadTaskInfo,
    onPlay: () -> Unit,
    onDelete: () -> Unit
) {
    val sizeText = remember(task.bytesDownloaded, task.bytesTotal, task.status, task.speedBytesPerSec) {
        val dlMb = task.bytesDownloaded / (1024.0 * 1024.0)
        val totMb = task.bytesTotal / (1024.0 * 1024.0)
        val speedStr = when {
            task.speedBytesPerSec >= 1024L * 1024L -> String.format(" • %.1f MB/s", task.speedBytesPerSec / (1024.0 * 1024.0))
            task.speedBytesPerSec >= 1024L -> String.format(" • %d KB/s", task.speedBytesPerSec / 1024L)
            else -> ""
        }
        when {
            task.isCompleted && task.bytesTotal > 0 -> String.format("%.1f MB • Completed", totMb)
            task.isCompleted -> "Completed • Offline ready"
            task.isFailed -> "Failed or cancelled"
            task.bytesTotal > 0 -> String.format("%.1f / %.1f MB (%d%%)%s", dlMb, totMb, task.progressPercent, speedStr)
            task.bytesDownloaded > 0 -> String.format("%.1f MB downloaded...%s", dlMb, speedStr)
            else -> "Queued..."
        }
    }

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .background(Color(0xFF141008), RoundedCornerShape(10.dp))
            .border(1.dp, GoldPalette.GoldHairline, RoundedCornerShape(10.dp))
            .padding(horizontal = 14.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(5.dp)) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                if (task.isCompleted) {
                    Icon(
                        imageVector = Icons.Rounded.CheckCircle,
                        contentDescription = null,
                        tint = GoldPalette.GoldBright,
                        modifier = Modifier.size(16.dp)
                    )
                }
                Text(
                    text = task.title,
                    color = GoldPalette.GoldBright,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
            Text(
                text = listOfNotNull(task.subtitle.takeIf { it.isNotBlank() }, sizeText).joinToString(" • "),
                color = if (task.isFailed) Color(0xFFFF8A80) else GoldPalette.TextMuted,
                fontSize = 12.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )

            val fraction = when {
                task.isCompleted -> 1f
                task.isActive -> (task.progressPercent / 100f).coerceIn(0.03f, 1f)
                else -> 0f
            }
            if (fraction > 0f) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(5.dp)
                        .clip(RoundedCornerShape(3.dp))
                        .background(Color(0xFF282012))
                ) {
                    Box(
                        modifier = Modifier
                            .fillMaxHeight()
                            .fillMaxWidth(fraction)
                            .background(GoldPalette.GoldSelectedPillBrush)
                    )
                }
            }
        }

        if (task.isCompleted) {
            GoldFocusableSurface(
                onClick = onPlay,
                shape = RoundedCornerShape(8.dp),
                backgroundBrush = GoldPalette.GoldSelectedPillBrush
            ) {
                Row(
                    modifier = Modifier.padding(horizontal = 12.dp, vertical = 7.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    Icon(
                        imageVector = Icons.Rounded.PlayArrow,
                        contentDescription = "Play",
                        tint = GoldPalette.TextOnGold,
                        modifier = Modifier.size(16.dp)
                    )
                    Text(
                        text = "Play",
                        color = GoldPalette.TextOnGold,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Bold
                    )
                }
            }
        }

        GoldFocusableSurface(
            onClick = onDelete,
            shape = RoundedCornerShape(8.dp)
        ) {
            Row(
                modifier = Modifier.padding(horizontal = 10.dp, vertical = 7.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp)
            ) {
                Icon(
                    imageVector = Icons.Rounded.Delete,
                    contentDescription = "Remove",
                    tint = Color(0xFFFFB74D),
                    modifier = Modifier.size(16.dp)
                )
                Text(
                    text = if (task.isActive) "Cancel" else "Remove",
                    color = GoldPalette.TextGoldLight,
                    fontSize = 12.sp
                )
            }
        }
    }
}
