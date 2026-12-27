package com.bindaas.broplayer.ui

import androidx.compose.foundation.background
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.History
import androidx.compose.material.icons.rounded.Notifications
import androidx.compose.material.icons.rounded.SupportAgent
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bindaas.broplayer.BuildConfig
import com.bindaas.broplayer.data.MediaSection

@Composable
fun HomeScreen(
    state: BindaasUiState,
    onOpenSection: (MediaSection) -> Unit,
    onOpenCatchup: () -> Unit,
    onOpenNotifications: () -> Unit,
    onOpenContact: () -> Unit,
    onOpenAccount: () -> Unit,
    onOpenPlaylists: () -> Unit,
    onOpenDownloads: () -> Unit,
    onOpenSettings: () -> Unit,
    onReload: () -> Unit,
    onExit: () -> Unit
) {
    val liveFocusRequester = remember { FocusRequester() }

    LaunchedEffect(Unit) {
        try {
            liveFocusRequester.requestFocus()
        } catch (_: Exception) {
        }
    }

    val active = state.activePlaylist
    val lic = state.deviceLicense
    val expiryText = if (active != null) {
        "${lic.statusLabel}  •  Playlist expires: ${active.formattedExpiry()}"
    } else {
        "${lic.statusLabel}  •  No active playlist"
    }
    val activeDlCount = state.downloads.values.count { it.isActive }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(GoldPalette.ObsidianAmbientBrush)
            .padding(horizontal = 32.dp, vertical = 20.dp)
    ) {
        Column(modifier = Modifier.fillMaxSize()) {
            // Clean Top Header: Catchup + Notifications + Contact on Left + Playlist Expiry on Right
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    GoldFocusableSurface(
                        onClick = onOpenCatchup,
                        shape = RoundedCornerShape(18.dp),
                        backgroundBrush = GoldPalette.GoldTileBrush
                    ) { focused ->
                        Row(
                            modifier = Modifier.padding(horizontal = 12.dp, vertical = 5.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(5.dp)
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.History,
                                contentDescription = "Catchup",
                                tint = if (focused) GoldPalette.GoldBright else GoldPalette.GoldPrimary,
                                modifier = Modifier.size(15.dp)
                            )
                            Text(
                                text = "Catchup",
                                color = if (focused) GoldPalette.GoldBright else GoldPalette.TextGoldLight,
                                fontSize = 12.sp,
                                fontWeight = FontWeight.SemiBold
                            )
                        }
                    }

                    // Notification Bell beside Catchup
                    GoldFocusableSurface(
                        onClick = onOpenNotifications,
                        shape = CircleShape,
                        backgroundBrush = GoldPalette.GoldTileBrush
                    ) { focused ->
                        Box(modifier = Modifier.padding(horizontal = 9.dp, vertical = 6.dp)) {
                            Icon(
                                imageVector = Icons.Rounded.Notifications,
                                contentDescription = "Notifications",
                                tint = if (focused || state.unreadNotificationsCount > 0) GoldPalette.GoldBright else GoldPalette.GoldPrimary,
                                modifier = Modifier.size(17.dp)
                            )
                            if (state.unreadNotificationsCount > 0) {
                                Box(
                                    modifier = Modifier
                                        .align(Alignment.TopEnd)
                                        .size(8.dp)
                                        .background(GoldPalette.ErrorRose, CircleShape)
                                )
                            }
                        }
                    }

                    // Contact / Support Icon beside Notification Bell
                    GoldFocusableSurface(
                        onClick = onOpenContact,
                        shape = CircleShape,
                        backgroundBrush = GoldPalette.GoldTileBrush
                    ) { focused ->
                        Box(modifier = Modifier.padding(horizontal = 9.dp, vertical = 6.dp)) {
                            Icon(
                                imageVector = Icons.Rounded.SupportAgent,
                                contentDescription = "Contact Support",
                                tint = if (focused) GoldPalette.GoldBright else GoldPalette.GoldPrimary,
                                modifier = Modifier.size(17.dp)
                            )
                        }
                    }
                }

                Spacer(Modifier.width(12.dp))
                Text(
                    text = expiryText,
                    color = GoldPalette.GoldBright,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Medium,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    textAlign = TextAlign.End,
                    modifier = Modifier.weight(1f)
                )
            }

            Spacer(modifier = Modifier.height(10.dp))

            // Centered Luxury Brand Logo
            Box(
                modifier = Modifier.fillMaxWidth(),
                contentAlignment = Alignment.Center
            ) {
                BindaasBrandLogo(compact = false)
            }

            Spacer(modifier = Modifier.height(18.dp))

            // Main Clean 3-Column Dashboard (Hero Live + 2x2 Grid + Right Utility Column)
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .weight(1f),
                horizontalArrangement = Arrangement.spacedBy(18.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                // 1. Large Hero Live Tile
                GoldFocusableSurface(
                    onClick = { onOpenSection(MediaSection.LIVE) },
                    modifier = Modifier
                        .weight(1.30f)
                        .fillMaxHeight()
                        .padding(vertical = 6.dp),
                    shape = RoundedCornerShape(14.dp),
                    backgroundBrush = GoldPalette.GoldHeroTileBrush,
                    focusedBackgroundBrush = Brush.linearGradient(
                        listOf(Color(0xFF4D360C), Color(0xFF281B06), Color(0xFF150E04))
                    ),
                    focusRequester = liveFocusRequester
                ) { isFocused ->
                    Column(
                        modifier = Modifier.fillMaxSize(),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.Center
                    ) {
                        GoldLiveTvIcon(
                            size = 96.dp,
                            tint = if (isFocused) GoldPalette.GoldBright else null
                        )
                        Spacer(modifier = Modifier.height(14.dp))
                        Text(
                            text = "Live",
                            color = if (isFocused) GoldPalette.GoldBright else GoldPalette.TextGoldLight,
                            fontSize = 21.sp,
                            fontWeight = FontWeight.SemiBold
                        )
                    }
                }

                // 2. Clean 2x2 Grid (Movies, Series, Account, Change Playlist)
                Column(
                    modifier = Modifier
                        .weight(1.75f)
                        .fillMaxHeight()
                        .padding(vertical = 6.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp)
                ) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .weight(1f),
                        horizontalArrangement = Arrangement.spacedBy(14.dp)
                    ) {
                        DashboardSmallTile(
                            title = "Movies",
                            modifier = Modifier
                                .weight(1f)
                                .fillMaxHeight(),
                            onClick = { onOpenSection(MediaSection.MOVIES) }
                        ) { focused ->
                            GoldMoviesIcon(size = 48.dp, tint = if (focused) GoldPalette.GoldBright else null)
                        }

                        DashboardSmallTile(
                            title = "Series",
                            modifier = Modifier
                                .weight(1f)
                                .fillMaxHeight(),
                            onClick = { onOpenSection(MediaSection.SERIES) }
                        ) { focused ->
                            GoldSeriesIcon(size = 48.dp, tint = if (focused) GoldPalette.GoldBright else null)
                        }
                    }

                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .weight(1f),
                        horizontalArrangement = Arrangement.spacedBy(14.dp)
                    ) {
                        DashboardSmallTile(
                            title = "Account",
                            modifier = Modifier
                                .weight(1f)
                                .fillMaxHeight(),
                            onClick = onOpenAccount
                        ) { focused ->
                            GoldAccountIcon(size = 48.dp, tint = if (focused) GoldPalette.GoldBright else null)
                        }

                        DashboardSmallTile(
                            title = "Change Playlist",
                            modifier = Modifier
                                .weight(1f)
                                .fillMaxHeight(),
                            onClick = onOpenPlaylists
                        ) { focused ->
                            GoldChangePlaylistIcon(size = 48.dp, tint = if (focused) GoldPalette.GoldBright else null)
                        }
                    }
                }

                // 3. Right Utility Column (Downloads, Settings, Reload, EXIT)
                Column(
                    modifier = Modifier
                        .weight(0.9f)
                        .fillMaxHeight()
                        .padding(start = 6.dp, top = 6.dp, bottom = 6.dp),
                    verticalArrangement = Arrangement.SpaceEvenly
                ) {
                    RightActionRow(
                        label = if (activeDlCount > 0) "Downloads ($activeDlCount)" else "Downloads",
                        onClick = onOpenDownloads
                    ) { focused ->
                        Icon(
                            imageVector = Icons.Rounded.Download,
                            contentDescription = "Downloads",
                            tint = if (focused || activeDlCount > 0) GoldPalette.GoldBright else GoldPalette.GoldPrimary,
                            modifier = Modifier.size(26.dp)
                        )
                    }

                    RightActionRow(
                        label = "Settings",
                        onClick = onOpenSettings
                    ) { focused ->
                        GoldSettingsIcon(size = 26.dp, tint = if (focused) GoldPalette.GoldBright else null)
                    }

                    RightActionRow(
                        label = "Reload",
                        onClick = onReload
                    ) { focused ->
                        GoldReloadIcon(size = 26.dp, tint = if (focused) GoldPalette.GoldBright else null)
                    }

                    RightActionRow(
                        label = "EXIT",
                        onClick = onExit
                    ) { focused ->
                        GoldExitIcon(size = 26.dp, tint = if (focused) GoldPalette.GoldBright else null)
                    }
                }
            }

            Spacer(modifier = Modifier.height(8.dp))

            // Minimal Footer (Syncing indicator only when active + clean Version number)
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    if (state.isLoadingContent) {
                        CircularProgressIndicator(
                            modifier = Modifier.size(15.dp),
                            color = GoldPalette.GoldBright,
                            strokeWidth = 2.dp
                        )
                        Text(
                            text = state.loadingStatus.ifBlank { "Syncing..." },
                            color = GoldPalette.GoldBright,
                            fontSize = 12.sp
                        )
                    }
                }

                Text(
                    text = "v${BuildConfig.VERSION_NAME}",
                    color = GoldPalette.GoldPrimary,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Medium
                )
            }
        }
    }
}

@Composable
private fun DashboardSmallTile(
    title: String,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
    iconContent: @Composable (isFocused: Boolean) -> Unit
) {
    GoldFocusableSurface(
        onClick = onClick,
        modifier = modifier,
        shape = RoundedCornerShape(14.dp),
        backgroundBrush = GoldPalette.GoldTileBrush,
        focusedBackgroundBrush = Brush.linearGradient(
            listOf(Color(0xFF422F0A), Color(0xFF211706))
        )
    ) { isFocused ->
        Column(
            modifier = Modifier.fillMaxSize().padding(12.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.Center
        ) {
            iconContent(isFocused)
            Spacer(modifier = Modifier.height(10.dp))
            Text(
                text = title,
                color = if (isFocused) GoldPalette.GoldBright else GoldPalette.TextGoldLight,
                fontSize = 16.sp,
                fontWeight = FontWeight.Medium,
                maxLines = 1
            )
        }
    }
}

@Composable
private fun RightActionRow(
    label: String,
    onClick: () -> Unit,
    iconContent: @Composable (isFocused: Boolean) -> Unit
) {
    GoldFocusableSurface(
        onClick = onClick,
        modifier = Modifier
            .fillMaxWidth()
            .height(50.dp),
        shape = RoundedCornerShape(12.dp),
        backgroundBrush = Brush.linearGradient(listOf(Color.Transparent, Color.Transparent)),
        focusedBackgroundBrush = GoldPalette.GoldHeroTileBrush,
        normalBorderWidth = 0.dp,
        focusedBorderWidth = 2.dp
    ) { isFocused ->
        Row(
            modifier = Modifier
                .fillMaxSize()
                .padding(horizontal = 12.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            iconContent(isFocused)
            Spacer(modifier = Modifier.width(10.dp))
            Text(
                text = label,
                color = if (isFocused) GoldPalette.GoldBright else GoldPalette.TextGoldLight,
                fontSize = 15.sp,
                fontWeight = if (isFocused) FontWeight.Bold else FontWeight.Medium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
    }
}
