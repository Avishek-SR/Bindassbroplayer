package com.bindaas.broplayer.ui

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.BorderStroke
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
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.Send
import androidx.compose.material.icons.rounded.Chat
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.DoneAll
import androidx.compose.material.icons.rounded.Email
import androidx.compose.material.icons.rounded.Notifications
import androidx.compose.material.icons.rounded.SupportAgent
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
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

@Composable
fun NotificationsOverlay(
    state: BindaasUiState,
    controller: PlayerController
) {
    val closeFocus = remember { FocusRequester() }
    LaunchedEffect(Unit) {
        kotlinx.coroutines.delay(40L)
        runCatching { closeFocus.requestFocus() }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xD9050407))
            .focusProperties { canFocus = false }
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null
            ) { controller.setShowNotificationsDialog(false) }
            .padding(24.dp),
        contentAlignment = Alignment.Center
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth(0.82f)
                .clip(RoundedCornerShape(18.dp))
                .background(GoldPalette.GlassicoPanelBrush)
                .border(BorderStroke(1.5.dp, GoldPalette.GoldBright), RoundedCornerShape(18.dp))
                .focusGroup()
                .padding(20.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Notifications,
                        contentDescription = null,
                        tint = GoldPalette.GoldBright,
                        modifier = Modifier.size(24.dp)
                    )
                    Column {
                        Text(
                            text = "Notifications & Announcements",
                            color = GoldPalette.GoldBright,
                            fontSize = 18.sp,
                            fontWeight = FontWeight.ExtraBold
                        )
                        Text(
                            text = if (state.unreadNotificationsCount > 0) {
                                "${state.unreadNotificationsCount} unread message(s)"
                            } else {
                                "All messages caught up"
                            },
                            color = GoldPalette.TextMuted,
                            fontSize = 12.sp
                        )
                    }
                }

                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (state.unreadNotificationsCount > 0) {
                        GoldFocusableSurface(
                            onClick = { controller.markAllNotificationsRead() },
                            shape = RoundedCornerShape(8.dp),
                            backgroundBrush = GoldPalette.GlassicoCardBrush
                        ) {
                            Row(
                                modifier = Modifier.padding(horizontal = 12.dp, vertical = 7.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(5.dp)
                            ) {
                                Icon(Icons.Rounded.DoneAll, null, tint = GoldPalette.LiveGreen, modifier = Modifier.size(16.dp))
                                Text("Mark All Read", color = GoldPalette.GoldBright, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                            }
                        }
                    }
                    GoldFocusableSurface(
                        onClick = { controller.setShowNotificationsDialog(false) },
                        focusRequester = closeFocus,
                        shape = RoundedCornerShape(8.dp),
                        backgroundBrush = GoldPalette.GlassicoCardBrush
                    ) {
                        Icon(
                            Icons.Rounded.Close,
                            contentDescription = "Close",
                            tint = GoldPalette.GoldBright,
                            modifier = Modifier.padding(7.dp).size(18.dp)
                        )
                    }
                }
            }

            if (state.notifications.isEmpty()) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(170.dp),
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        text = "No notifications yet. Messages sent by Admin / Reseller appear here.",
                        color = GoldPalette.TextMuted,
                        fontSize = 13.5.sp
                    )
                }
            } else {
                LazyColumn(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(310.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    items(state.notifications, key = { it.id }) { item ->
                        GoldFocusableSurface(
                            onClick = {
                                if (!item.isRead) controller.markNotificationRead(item.id)
                            },
                            shape = RoundedCornerShape(12.dp),
                            backgroundBrush = if (item.isRead) GoldPalette.GlassicoCardBrush else GoldPalette.GlassicoFocusCardBrush
                        ) {
                            Column(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(14.dp),
                                verticalArrangement = Arrangement.spacedBy(5.dp)
                            ) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Row(
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(7.dp),
                                        modifier = Modifier.weight(1f)
                                    ) {
                                        if (!item.isRead) {
                                            Box(
                                                modifier = Modifier
                                                    .size(8.dp)
                                                    .background(GoldPalette.GoldBright, CircleShape)
                                            )
                                        }
                                        Text(
                                            text = item.title,
                                            color = GoldPalette.GoldBright,
                                            fontSize = 14.5.sp,
                                            fontWeight = FontWeight.Bold,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis
                                        )
                                    }
                                    Text(
                                        text = "${item.senderName} • ${item.createdAt}",
                                        color = GoldPalette.TextMuted,
                                        fontSize = 11.sp
                                    )
                                }
                                Text(
                                    text = item.message,
                                    color = GoldPalette.TextGoldLight,
                                    fontSize = 13.sp,
                                    lineHeight = 18.sp
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
fun ContactSupportOverlay(
    state: BindaasUiState,
    controller: PlayerController
) {
    val context = LocalContext.current
    val contact = state.supportContact
    val lic = state.deviceLicense
    val prefill = "Hello, I need support for Bindaas Bro Player. MAC: ${lic.macAddress} | Device Key: ${lic.deviceKey}"

    fun openExternalUri(uriStr: String) {
        try {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(uriStr)).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
        } catch (_: Exception) {
        }
    }

    val closeFocus = remember { FocusRequester() }
    LaunchedEffect(Unit) {
        kotlinx.coroutines.delay(40L)
        runCatching { closeFocus.requestFocus() }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xD9050407))
            .focusProperties { canFocus = false }
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null
            ) { controller.setShowContactDialog(false) }
            .padding(24.dp),
        contentAlignment = Alignment.Center
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth(0.72f)
                .clip(RoundedCornerShape(18.dp))
                .background(GoldPalette.GlassicoPanelBrush)
                .border(BorderStroke(1.5.dp, GoldPalette.GoldBright), RoundedCornerShape(18.dp))
                .focusGroup()
                .padding(22.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    Icon(
                        imageVector = Icons.Rounded.SupportAgent,
                        contentDescription = null,
                        tint = GoldPalette.GoldBright,
                        modifier = Modifier.size(26.dp)
                    )
                    Column {
                        Text(
                            text = "Contact Owner & Support",
                            color = GoldPalette.GoldBright,
                            fontSize = 18.sp,
                            fontWeight = FontWeight.ExtraBold
                        )
                        Text(
                            text = "MAC: ${lic.macAddress.ifBlank { "—" }} • Key: ${lic.deviceKey.ifBlank { "------" }}",
                            color = GoldPalette.TextMuted,
                            fontSize = 12.sp
                        )
                    }
                }
                GoldFocusableSurface(
                    onClick = { controller.setShowContactDialog(false) },
                    focusRequester = closeFocus,
                    shape = RoundedCornerShape(8.dp),
                    backgroundBrush = GoldPalette.GlassicoCardBrush
                ) {
                    Icon(
                        Icons.Rounded.Close,
                        contentDescription = "Close",
                        tint = GoldPalette.GoldBright,
                        modifier = Modifier.padding(7.dp).size(18.dp)
                    )
                }
            }

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                val tgClean = contact.telegramHandle.trim().removePrefix("@")
                if (tgClean.isNotBlank()) {
                    ContactActionTile(
                        title = "Telegram",
                        subtitle = "@$tgClean",
                        icon = Icons.AutoMirrored.Rounded.Send,
                        accentColor = Color(0xFF38BDF8),
                        modifier = Modifier.weight(1f)
                    ) {
                        openExternalUri("https://t.me/${Uri.encode(tgClean)}")
                    }
                }

                val waDigits = contact.whatsappNumber.filter(Char::isDigit)
                if (waDigits.isNotBlank()) {
                    ContactActionTile(
                        title = "WhatsApp",
                        subtitle = "+$waDigits",
                        icon = Icons.Rounded.Chat,
                        accentColor = GoldPalette.LiveGreen,
                        modifier = Modifier.weight(1f)
                    ) {
                        openExternalUri("https://wa.me/$waDigits?text=${Uri.encode(prefill)}")
                    }
                }

                val mail = contact.supportEmail.trim()
                if (mail.isNotBlank()) {
                    ContactActionTile(
                        title = "Email",
                        subtitle = mail,
                        icon = Icons.Rounded.Email,
                        accentColor = GoldPalette.GoldBright,
                        modifier = Modifier.weight(1f)
                    ) {
                        openExternalUri(
                            "mailto:${Uri.encode(mail)}?subject=${Uri.encode("Bindaas Bro Player Support")}&body=${Uri.encode(prefill)}"
                        )
                    }
                }
            }

            Text(
                text = "Tap Telegram, WhatsApp, or Email to open directly in your browser or app.",
                color = GoldPalette.TextMuted,
                fontSize = 12.sp
            )
        }
    }
}

@Composable
private fun ContactActionTile(
    title: String,
    subtitle: String,
    icon: ImageVector,
    accentColor: Color,
    modifier: Modifier = Modifier,
    onClick: () -> Unit
) {
    GoldFocusableSurface(
        onClick = onClick,
        modifier = modifier,
        shape = RoundedCornerShape(14.dp),
        backgroundBrush = GoldPalette.GlassicoCardBrush,
        focusedBackgroundBrush = GoldPalette.GlassicoFocusCardBrush
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 12.dp, vertical = 16.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Box(
                modifier = Modifier
                    .size(50.dp)
                    .background(accentColor.copy(alpha = 0.16f), CircleShape)
                    .border(1.4.dp, accentColor.copy(alpha = 0.7f), CircleShape),
                contentAlignment = Alignment.Center
            ) {
                Icon(icon, contentDescription = title, tint = accentColor, modifier = Modifier.size(25.dp))
            }
            Text(title, color = GoldPalette.GoldBright, fontSize = 14.5.sp, fontWeight = FontWeight.Bold)
            Text(
                text = subtitle,
                color = GoldPalette.TextMuted,
                fontSize = 11.5.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
    }
}
