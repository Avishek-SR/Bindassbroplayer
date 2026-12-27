package com.bindaas.broplayer.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.SystemUpdateAlt
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bindaas.broplayer.BuildConfig

@Composable
fun AppUpdateOverlay(
    state: BindaasUiState,
    controller: PlayerController
) {
    val info = state.availableAppUpdate ?: return
    val apkSt = state.apkDownloadStatus
    val isReadyForThisVersion = apkSt.isCompleted && apkSt.versionCode == info.versionCode
    val isDownloading = state.isDownloadingAppUpdate || (apkSt.isActive && apkSt.versionCode == info.versionCode)
    val pct = if (apkSt.isActive && apkSt.versionCode == info.versionCode) apkSt.progressPercent else state.appUpdateDownloadProgress
    val actionFocus = remember(info.versionCode) { FocusRequester() }
    LaunchedEffect(info.versionCode) {
        kotlinx.coroutines.delay(40L)
        runCatching { actionFocus.requestFocus() }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xD9050407))
            .padding(24.dp),
        contentAlignment = Alignment.Center
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth(0.76f)
                .clip(RoundedCornerShape(18.dp))
                .background(GoldPalette.GlassicoPanelBrush)
                .border(BorderStroke(1.5.dp, GoldPalette.GoldBright), RoundedCornerShape(18.dp))
                .focusGroup()
                .padding(22.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Icon(
                    imageVector = Icons.Rounded.SystemUpdateAlt,
                    contentDescription = null,
                    tint = GoldPalette.GoldBright,
                    modifier = Modifier.size(26.dp)
                )
                Column {
                    Text(
                        text = "New Bindaas Bro Player Update Available!",
                        color = GoldPalette.GoldBright,
                        fontSize = 18.sp,
                        fontWeight = FontWeight.ExtraBold
                    )
                    Text(
                        text = "Current: v${BuildConfig.VERSION_NAME}  →  New: v${info.versionName} (Build ${info.versionCode})",
                        color = GoldPalette.GoldHighlight,
                        fontSize = 12.5.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                }
            }

            if (info.releaseNotes.isNotBlank()) {
                Text(
                    text = info.releaseNotes,
                    color = GoldPalette.TextGoldLight,
                    fontSize = 13.sp,
                    lineHeight = 18.sp,
                    modifier = Modifier
                        .fillMaxWidth()
                        .background(Color(0x990A0805), RoundedCornerShape(10.dp))
                        .border(1.dp, GoldPalette.GoldHairline, RoundedCornerShape(10.dp))
                        .padding(12.dp)
                )
            }

            if (isDownloading) {
                val dlMb = apkSt.bytesDownloaded / (1024.0 * 1024.0)
                val totMb = apkSt.bytesTotal / (1024.0 * 1024.0)
                val speedText = when {
                    apkSt.speedBytesPerSec >= 1024L * 1024L -> String.format(" • %.1f MB/s", apkSt.speedBytesPerSec / (1024.0 * 1024.0))
                    apkSt.speedBytesPerSec >= 1024L -> String.format(" • %d KB/s", apkSt.speedBytesPerSec / 1024L)
                    else -> ""
                }
                val sizeLabel = if (apkSt.bytesTotal > 0L) {
                    String.format("Downloading in background... %d%% (%.1f / %.1f MB)%s", pct, dlMb, totMb, speedText)
                } else {
                    "Downloading in background... $pct%$speedText"
                }
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(
                        text = sizeLabel,
                        color = GoldPalette.GoldBright,
                        fontSize = 12.5.sp,
                        fontWeight = FontWeight.Bold
                    )
                    Text(
                        text = "Saving APK to Phone Storage: ${apkSt.savedDisplayPath.ifBlank { "Downloads/BindaasBroPlayer/" }} (continues even if you close the app)",
                        color = GoldPalette.TextMuted,
                        fontSize = 11.5.sp
                    )
                    LinearProgressIndicator(
                        progress = { (pct / 100f).coerceIn(0f, 1f) },
                        color = GoldPalette.GoldBright,
                        trackColor = GoldPalette.GoldHairline,
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(8.dp)
                            .clip(RoundedCornerShape(6.dp))
                    )
                }
            } else if (isReadyForThisVersion) {
                Text(
                    text = "Update downloaded and saved to Phone Storage (${apkSt.savedDisplayPath}). Ready to install!",
                    color = GoldPalette.GoldBright,
                    fontSize = 12.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    modifier = Modifier
                        .fillMaxWidth()
                        .background(Color(0x661C3D1E), RoundedCornerShape(10.dp))
                        .border(1.dp, GoldPalette.GoldPrimary, RoundedCornerShape(10.dp))
                        .padding(10.dp)
                )
            } else {
                Text(
                    text = "Saves APK to Phone Storage (Downloads/BindaasBroPlayer) and downloads safely in background.",
                    color = GoldPalette.TextMuted,
                    fontSize = 11.5.sp
                )
            }

            Spacer(Modifier.height(4.dp))
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.End,
                verticalAlignment = Alignment.CenterVertically
            ) {
                if (!info.forceUpdate || isDownloading) {
                    GoldFocusableSurface(
                        onClick = { controller.dismissAppUpdateDialog() },
                        shape = RoundedCornerShape(9.dp),
                        backgroundBrush = GoldPalette.GlassicoCardBrush
                    ) {
                        Text(
                            text = if (isDownloading) "Run in Background" else "Later",
                            color = GoldPalette.TextGoldLight,
                            fontWeight = FontWeight.SemiBold,
                            fontSize = 13.sp,
                            modifier = Modifier.padding(horizontal = 16.dp, vertical = 10.dp)
                        )
                    }
                    Spacer(Modifier.width(10.dp))
                }

                GoldFocusableSurface(
                    onClick = { controller.downloadAndInstallAppUpdate() },
                    focusRequester = actionFocus,
                    enabled = !isDownloading || isReadyForThisVersion,
                    shape = RoundedCornerShape(9.dp),
                    backgroundBrush = GoldPalette.GoldSelectedPillBrush
                ) {
                    Text(
                        text = when {
                            !BuildConfig.ENABLE_SELF_UPDATE -> "Update on Play Store"
                            isReadyForThisVersion -> "Install Now"
                            isDownloading -> "Downloading ($pct%)..."
                            else -> "Download & Install"
                        },
                        color = GoldPalette.TextOnGold,
                        fontWeight = FontWeight.Bold,
                        fontSize = 13.sp,
                        modifier = Modifier.padding(horizontal = 18.dp, vertical = 10.dp)
                    )
                }
            }
        }
    }
}
