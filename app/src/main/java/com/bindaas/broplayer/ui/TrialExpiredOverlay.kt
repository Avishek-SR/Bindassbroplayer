package com.bindaas.broplayer.ui

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.OpenInBrowser
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

@Composable
fun TrialExpiredGateOverlay(
    state: BindaasUiState,
    controller: PlayerController
) {
    val context = LocalContext.current
    val license = state.deviceLicense
    val qrUrl = license.effectiveQrUrl()

    fun openActivationSite() {
        try {
            val actUrl = if (qrUrl.contains("?")) "$qrUrl&tab=activate" else "$qrUrl?tab=activate"
            context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(actUrl)))
        } catch (_: Exception) {
        }
    }

    fun copyField(label: String, value: String) {
        val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
        cm?.setPrimaryClip(ClipData.newPlainText(label, value))
    }

    val primaryFocus = remember { FocusRequester() }
    LaunchedEffect(Unit) {
        kotlinx.coroutines.delay(40L)
        runCatching { primaryFocus.requestFocus() }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xEB050407))
            .padding(24.dp),
        contentAlignment = Alignment.Center
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth(0.92f)
                .background(GoldPalette.ObsidianPanel, RoundedCornerShape(18.dp))
                .border(1.8.dp, GoldPalette.GoldBright, RoundedCornerShape(18.dp))
                .focusGroup()
                .verticalScroll(rememberScrollState())
                .padding(22.dp),
            horizontalArrangement = Arrangement.spacedBy(22.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Column(
                modifier = Modifier.weight(1.2f),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Icon(Icons.Rounded.Lock, null, tint = GoldPalette.ErrorRose, modifier = Modifier.size(24.dp))
                    Text(
                        text = if (license.status == "banned") "Device Access Suspended" else "7-Day Free Trial Expired",
                        color = GoldPalette.GoldBright,
                        fontSize = 20.sp,
                        fontWeight = FontWeight.ExtraBold
                    )
                }

                Text(
                    text = "Your 7-day trial on this device has ended. Scan the QR code or click it to auto-login on our activation portal and activate your MAC address for Lifetime streaming.",
                    color = GoldPalette.TextGoldLight,
                    fontSize = 13.5.sp,
                    lineHeight = 19.sp
                )

                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .background(Color(0xFF0A0805), RoundedCornerShape(10.dp))
                        .border(1.dp, GoldPalette.GoldHairline, RoundedCornerShape(10.dp))
                        .padding(12.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Column {
                        Text("MAC Address", color = GoldPalette.TextMuted, fontSize = 11.sp)
                        Text(license.macAddress, color = GoldPalette.GoldBright, fontFamily = FontFamily.Monospace, fontWeight = FontWeight.Bold, fontSize = 14.sp)
                    }
                    GoldFocusableSurface(onClick = { copyField("MAC Address", license.macAddress) }, shape = RoundedCornerShape(6.dp)) {
                        Icon(Icons.Rounded.ContentCopy, "Copy MAC", tint = GoldPalette.GoldBright, modifier = Modifier.padding(6.dp).size(15.dp))
                    }
                }

                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .background(Color(0xFF0A0805), RoundedCornerShape(10.dp))
                        .border(1.dp, GoldPalette.GoldHairline, RoundedCornerShape(10.dp))
                        .padding(12.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Column {
                        Text("Device Key", color = GoldPalette.TextMuted, fontSize = 11.sp)
                        Text(license.deviceKey, color = GoldPalette.GoldBright, fontFamily = FontFamily.Monospace, fontWeight = FontWeight.Bold, fontSize = 14.sp)
                    }
                    GoldFocusableSurface(onClick = { copyField("Device Key", license.deviceKey) }, shape = RoundedCornerShape(6.dp)) {
                        Icon(Icons.Rounded.ContentCopy, "Copy Key", tint = GoldPalette.GoldBright, modifier = Modifier.padding(6.dp).size(15.dp))
                    }
                }

                Spacer(Modifier.height(4.dp))

                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    GoldFocusableSurface(
                        onClick = { controller.syncCloudNow() },
                        focusRequester = primaryFocus,
                        shape = RoundedCornerShape(9.dp),
                        backgroundBrush = GoldPalette.GoldSelectedPillBrush
                    ) {
                        Row(modifier = Modifier.padding(horizontal = 14.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                            Icon(Icons.Rounded.Refresh, null, tint = GoldPalette.TextOnGold, modifier = Modifier.size(16.dp))
                            Spacer(Modifier.width(6.dp))
                            Text("Check Activation", color = GoldPalette.TextOnGold, fontWeight = FontWeight.Bold, fontSize = 13.sp)
                        }
                    }

                    GoldFocusableSurface(
                        onClick = { openActivationSite() },
                        shape = RoundedCornerShape(9.dp)
                    ) {
                        Row(modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                            Icon(Icons.Rounded.OpenInBrowser, null, tint = GoldPalette.GoldBright, modifier = Modifier.size(16.dp))
                            Spacer(Modifier.width(6.dp))
                            Text("Open Portal", color = GoldPalette.GoldBright, fontWeight = FontWeight.Bold, fontSize = 13.sp)
                        }
                    }

                    GoldFocusableSurface(
                        onClick = {
                            controller.dismissTrialExpiredGate()
                            controller.navigateTo(AppScreen.Playlists)
                        },
                        shape = RoundedCornerShape(9.dp)
                    ) {
                        Text(
                            text = "Playlists",
                            color = GoldPalette.TextGoldLight,
                            fontWeight = FontWeight.SemiBold,
                            fontSize = 13.sp,
                            modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp)
                        )
                    }
                }
            }

            Column(
                modifier = Modifier.weight(0.8f),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                BindaasQrCodeBox(
                    content = qrUrl,
                    size = 112.dp,
                    onClick = { openActivationSite() }
                )
                Text(
                    text = "Scan or Click QR to Auto-Login & Activate",
                    color = GoldPalette.GoldBright,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Bold,
                    textAlign = TextAlign.Center
                )
            }
        }
    }
}
