package com.bindaas.broplayer.ui

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.CloudDone
import androidx.compose.material.icons.rounded.CloudSync
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material.icons.rounded.DeleteOutline
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.FileOpen
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.OpenInBrowser
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.QrCode2
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Verified
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CheckboxDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bindaas.broplayer.data.PlaylistType
import com.bindaas.broplayer.data.SavedPlaylist

@Composable
fun PlaylistManagerScreen(
    state: BindaasUiState,
    controller: PlayerController
) {
    val context = LocalContext.current
    // 0: Library, 1: Add M3U, 2: Add Xtream, 3: Batch/File
    var workspaceTab by remember { mutableIntStateOf(if (state.playlists.isEmpty()) 1 else 0) }
    var playlistName by remember { mutableStateOf("") }
    var m3uUrlInput by remember { mutableStateOf("") }
    var xtServerInput by remember { mutableStateOf("") }
    var xtUserInput by remember { mutableStateOf("") }
    var xtPassInput by remember { mutableStateOf("") }
    var batchTextInput by remember { mutableStateOf("") }
    var protectWithPin by remember { mutableStateOf(false) }
    var protectionPin by remember { mutableStateOf("") }
    var localStatusNote by remember { mutableStateOf("") }
    var editingPlaylistId by remember { mutableStateOf("") }
    var editingCloudId by remember { mutableStateOf(0L) }
    var editingOriginalName by remember { mutableStateOf("") }
    var selectedPlaylistForMenu by remember { mutableStateOf<SavedPlaylist?>(null) }

    fun clearEditState() {
        editingPlaylistId = ""
        editingCloudId = 0L
        editingOriginalName = ""
        playlistName = ""
        m3uUrlInput = ""
        xtServerInput = ""
        xtUserInput = ""
        xtPassInput = ""
        protectWithPin = false
        protectionPin = ""
    }

    fun startEditingPlaylist(pl: SavedPlaylist) {
        localStatusNote = "Loading '${pl.name}' details..."
        controller.preparePlaylistForEdit(pl) { resolved ->
            editingPlaylistId = resolved.id
            editingCloudId = resolved.cloudId
            editingOriginalName = resolved.name
            playlistName = resolved.name
            protectWithPin = resolved.isProtected
            protectionPin = ""
            if (resolved.type == PlaylistType.XTREAM && resolved.serverUrl.isNotBlank() && resolved.username.isNotBlank()) {
                xtServerInput = resolved.serverUrl
                xtUserInput = resolved.username
                xtPassInput = resolved.password
                m3uUrlInput = resolved.effectiveExportUrl()
                workspaceTab = 2
            } else {
                m3uUrlInput = resolved.effectiveExportUrl().ifBlank { resolved.m3uUrl }
                xtServerInput = ""
                xtUserInput = ""
                xtPassInput = ""
                workspaceTab = 1
            }
            localStatusNote = if (resolved.isProtected && resolved.password.isBlank() && resolved.m3uUrl.isBlank()) {
                "PIN-protected playlist: enter updated URL/password to replace."
            } else {
                "Editing '${resolved.name}'. Update any fields below and save."
            }
        }
    }

    val license = state.deviceLicense
    val autoLoginUrl = remember(license.macAddress, license.deviceKey, license.qrLoginUrl) {
        license.effectiveQrUrl()
    }

    fun openAutoLoginPortal() {
        try {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(autoLoginUrl))
            context.startActivity(intent)
        } catch (e: Exception) {
            localStatusNote = "Unable to open browser: ${e.message}"
        }
    }

    fun copyValue(label: String, value: String) {
        if (value.isBlank()) return
        val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
        cm?.setPrimaryClip(ClipData.newPlainText(label, value))
        localStatusNote = "Copied $label: $value"
    }

    val filePickerLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.OpenDocument()
    ) { uri ->
        if (uri != null) {
            try {
                val text = context.contentResolver.openInputStream(uri)?.bufferedReader()?.use { it.readText() } ?: ""
                if (text.isNotBlank()) {
                    workspaceTab = 3
                    batchTextInput = text
                    localStatusNote = "File loaded (${text.lines().size} lines). Tap Import & Sync Working."
                }
            } catch (e: Exception) {
                localStatusNote = "Failed to read file: ${e.message}"
            }
        }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(GoldPalette.ObsidianAmbientBrush)
            .padding(horizontal = 18.dp, vertical = 14.dp)
    ) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .focusProperties { canFocus = selectedPlaylistForMenu == null }
        ) {
            // GLASSICO TOP HEADER BAR
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(16.dp))
                    .background(GoldPalette.GlassicoPanelBrush)
                    .border(BorderStroke(1.dp, GoldPalette.GlassicoBorderBrush), RoundedCornerShape(16.dp))
                    .padding(horizontal = 14.dp, vertical = 10.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                    modifier = Modifier.weight(1f)
                ) {
                    GoldFocusableSurface(
                        onClick = { controller.navigateTo(AppScreen.Home) },
                        shape = RoundedCornerShape(10.dp),
                        backgroundBrush = GoldPalette.GlassicoCardBrush
                    ) {
                        Row(
                            modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Icon(Icons.AutoMirrored.Rounded.ArrowBack, null, tint = GoldPalette.GoldBright, modifier = Modifier.size(17.dp))
                            Spacer(Modifier.width(5.dp))
                            Text("Home", color = GoldPalette.GoldBright, fontWeight = FontWeight.SemiBold, fontSize = 13.sp)
                        }
                    }

                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            text = "Glassico Playlist Studio",
                            color = GoldPalette.GoldBright,
                            fontSize = 18.sp,
                            fontWeight = FontWeight.ExtraBold,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        Text(
                            text = "Unlimited Playlists • Instant Cloud Sync • Scan or Tap QR to Auto-Login",
                            color = GoldPalette.TextMuted,
                            fontSize = 11.sp,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }

                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(9.dp)
                ) {
                    val statusTint = when {
                        !license.isAllowed -> GoldPalette.ErrorRose
                        license.isTrial -> GoldPalette.AmberWarn
                        else -> GoldPalette.LiveGreen
                    }
                    Row(
                        modifier = Modifier
                            .background(statusTint.copy(alpha = 0.14f), RoundedCornerShape(20.dp))
                            .border(1.dp, statusTint.copy(alpha = 0.45f), RoundedCornerShape(20.dp))
                            .padding(horizontal = 10.dp, vertical = 5.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(5.dp)
                    ) {
                        Box(modifier = Modifier.size(7.dp).background(statusTint, CircleShape))
                        Text(
                            text = license.statusLabel,
                            color = statusTint,
                            fontSize = 11.5.sp,
                            fontWeight = FontWeight.Bold
                        )
                    }

                    GoldFocusableSurface(
                        onClick = { controller.syncCloudNow() },
                        shape = RoundedCornerShape(10.dp),
                        backgroundBrush = GoldPalette.GlassicoFocusCardBrush
                    ) {
                        Row(
                            modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            if (state.isCloudSyncing) {
                                CircularProgressIndicator(modifier = Modifier.size(14.dp), color = GoldPalette.GoldBright, strokeWidth = 2.dp)
                            } else {
                                Icon(Icons.Rounded.CloudSync, null, tint = GoldPalette.GoldBright, modifier = Modifier.size(16.dp))
                            }
                            Text("Sync Cloud", color = GoldPalette.GoldBright, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                        }
                    }

                    BindaasBrandLogo(compact = true)
                }
            }

            Spacer(modifier = Modifier.height(12.dp))

            // MAIN 2-COLUMN GLASSICO WORKSPACE
            Row(
                modifier = Modifier.fillMaxSize(),
                horizontalArrangement = Arrangement.spacedBy(14.dp)
            ) {
                // LEFT / CENTER GLASSICO PANEL (69%)
                Column(
                    modifier = Modifier
                        .weight(1.58f)
                        .fillMaxHeight()
                        .clip(RoundedCornerShape(18.dp))
                        .background(GoldPalette.GlassicoPanelBrush)
                        .border(BorderStroke(1.dp, GoldPalette.GlassicoBorderBrush), RoundedCornerShape(18.dp))
                        .padding(14.dp)
                ) {
                    // Smooth Segmented Navigation Bar
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .background(Color(0x80090704), RoundedCornerShape(12.dp))
                            .border(1.dp, GoldPalette.GoldHairline, RoundedCornerShape(12.dp))
                            .padding(4.dp)
                            .horizontalScroll(rememberScrollState()),
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        GlassicoTabPill("Library (${state.playlists.size})", workspaceTab == 0) { workspaceTab = 0 }
                        GlassicoTabPill(if (editingPlaylistId.isNotBlank() && workspaceTab == 1) "Edit M3U" else "+ M3U URL", workspaceTab == 1) {
                            if (workspaceTab != 1) clearEditState()
                            workspaceTab = 1
                        }
                        GlassicoTabPill(if (editingPlaylistId.isNotBlank() && workspaceTab == 2) "Edit Xtream" else "+ Xtream Login", workspaceTab == 2) {
                            if (workspaceTab != 2) clearEditState()
                            workspaceTab = 2
                        }
                        GlassicoTabPill("Batch / File", workspaceTab == 3) { workspaceTab = 3 }

                        if (workspaceTab == 0 && state.playlists.isNotEmpty()) {
                            Spacer(Modifier.width(4.dp))
                            GoldFocusableSurface(
                                onClick = {
                                    val txt = controller.exportSavedPlaylistsText()
                                    copyValue("All Playlist URLs", txt)
                                },
                                shape = RoundedCornerShape(8.dp),
                                backgroundBrush = GoldPalette.GlassicoCardBrush
                            ) {
                                Row(
                                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 7.dp),
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Icon(Icons.Rounded.ContentCopy, null, tint = GoldPalette.GoldBright, modifier = Modifier.size(13.dp))
                                    Spacer(Modifier.width(4.dp))
                                    Text("Copy All", color = GoldPalette.TextGoldLight, fontSize = 11.5.sp)
                                }
                            }
                        }
                    }

                    Spacer(modifier = Modifier.height(10.dp))

                    AnimatedVisibility(
                        visible = state.isBatchImporting,
                        enter = fadeIn(tween(150)),
                        exit = fadeOut(tween(150))
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(10.dp),
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(bottom = 8.dp)
                                .background(Color(0xB821180B), RoundedCornerShape(10.dp))
                                .border(1.dp, GoldPalette.GoldPrimary.copy(alpha = 0.45f), RoundedCornerShape(10.dp))
                                .padding(horizontal = 12.dp, vertical = 8.dp)
                        ) {
                            CircularProgressIndicator(modifier = Modifier.size(16.dp), color = GoldPalette.GoldBright, strokeWidth = 2.dp)
                            Text(state.batchImportProgress.ifBlank { "Syncing..." }, color = GoldPalette.GoldBright, fontSize = 12.5.sp)
                        }
                    }

                    val note = localStatusNote.ifBlank { state.statusBanner }
                    AnimatedVisibility(
                        visible = note.isNotBlank(),
                        enter = fadeIn(tween(150)),
                        exit = fadeOut(tween(150))
                    ) {
                        Text(
                            text = note,
                            color = GoldPalette.GoldBright,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Medium,
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(bottom = 8.dp)
                                .background(Color(0xB81E170A), RoundedCornerShape(10.dp))
                                .border(1.dp, GoldPalette.GoldPrimary.copy(alpha = 0.45f), RoundedCornerShape(10.dp))
                                .padding(horizontal = 12.dp, vertical = 7.dp)
                        )
                    }

                    Crossfade(
                        targetState = workspaceTab,
                        animationSpec = tween(170),
                        label = "glassicoWorkspaceTab",
                        modifier = Modifier.fillMaxSize()
                    ) { tab ->
                        when (tab) {
                            0 -> {
                                if (state.playlists.isEmpty()) {
                                    Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                                        Column(
                                            horizontalAlignment = Alignment.CenterHorizontally,
                                            verticalArrangement = Arrangement.spacedBy(12.dp),
                                            modifier = Modifier.padding(20.dp)
                                        ) {
                                            Icon(Icons.Rounded.QrCode2, null, tint = GoldPalette.GoldPrimary, modifier = Modifier.size(54.dp))
                                            Text("No Playlists Added Yet", color = GoldPalette.GoldBright, fontSize = 17.sp, fontWeight = FontWeight.Bold)
                                            Text(
                                                text = "Add your M3U or Xtream playlist here, OR scan/tap the QR code on the right to add unlimited playlists from your phone or PC.",
                                                color = GoldPalette.TextMuted,
                                                fontSize = 12.5.sp,
                                                textAlign = TextAlign.Center
                                            )
                                            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                                GlassicoActionButton("+ Add M3U", primary = true) { workspaceTab = 1 }
                                                GlassicoActionButton("+ Add Xtream", primary = false) { workspaceTab = 2 }
                                            }
                                        }
                                    }
                                } else {
                                    LazyVerticalGrid(
                                        columns = GridCells.Adaptive(minSize = 148.dp),
                                        modifier = Modifier.fillMaxSize(),
                                        contentPadding = PaddingValues(6.dp),
                                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                                        verticalArrangement = Arrangement.spacedBy(14.dp)
                                    ) {
                                        items(
                                            items = state.playlists,
                                            key = { it.id },
                                            contentType = { "playlist_avatar" }
                                        ) { pl ->
                                            val isActive = state.activePlaylist?.id == pl.id
                                            GlassicoRoundPlaylistAvatar(
                                                playlist = pl,
                                                isActive = isActive,
                                                onClick = { selectedPlaylistForMenu = pl }
                                            )
                                        }
                                    }
                                }
                            }
                            1 -> {
                                Column(
                                    modifier = Modifier.fillMaxSize().verticalScroll(rememberScrollState()),
                                    verticalArrangement = Arrangement.spacedBy(10.dp)
                                ) {
                                    Text(
                                        text = if (editingPlaylistId.isNotBlank()) "Edit Playlist: $editingOriginalName" else "Add M3U / M3U_Plus URL (Auto-Saves to Cloud Portal)",
                                        color = GoldPalette.GoldBright,
                                        fontSize = 14.sp,
                                        fontWeight = FontWeight.Bold
                                    )
                                    GlassicoTextField(
                                        value = playlistName,
                                        onValueChange = { playlistName = it },
                                        label = "Playlist Name (optional)",
                                        placeholder = "My Gold IPTV"
                                    )
                                    GlassicoTextField(
                                        value = m3uUrlInput,
                                        onValueChange = { m3uUrlInput = it },
                                        label = "M3U / M3U_Plus / M3U8 URL *",
                                        placeholder = "http://server:port/get.php?username=...&password=...&type=m3u_plus"
                                    )
                                    PinProtectionRow(
                                        checked = protectWithPin,
                                        onCheckedChange = { protectWithPin = it },
                                        pin = protectionPin,
                                        onPinChange = { if (it.length <= 6 && it.all(Char::isDigit)) protectionPin = it }
                                    )
                                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                        GlassicoActionButton(
                                            label = if (editingPlaylistId.isNotBlank()) "Update Playlist & Sync" else "Save, Sync to Site & Stream",
                                            primary = true,
                                            enabled = m3uUrlInput.isNotBlank() && !state.isBatchImporting && (!protectWithPin || protectionPin.length >= 4)
                                        ) {
                                            controller.addSingleM3uOrXtream(
                                                customName = playlistName,
                                                m3uUrl = m3uUrlInput,
                                                serverUrl = "",
                                                username = "",
                                                password = "",
                                                isXtreamMode = false,
                                                isProtected = protectWithPin,
                                                pin = protectionPin,
                                                editingPlaylistId = editingPlaylistId,
                                                editingCloudId = editingCloudId
                                            )
                                            clearEditState()
                                        }
                                        if (editingPlaylistId.isNotBlank()) {
                                            GlassicoCancelButton("Cancel Edit") {
                                                clearEditState()
                                                workspaceTab = 0
                                            }
                                        }
                                    }
                                }
                            }
                            2 -> {
                                Column(
                                    modifier = Modifier.fillMaxSize().verticalScroll(rememberScrollState()),
                                    verticalArrangement = Arrangement.spacedBy(10.dp)
                                ) {
                                    Text(
                                        text = if (editingPlaylistId.isNotBlank()) "Edit Xtream Account: $editingOriginalName" else "Add Xtream Codes Account (Auto-Saves to Cloud Portal)",
                                        color = GoldPalette.GoldBright,
                                        fontSize = 14.sp,
                                        fontWeight = FontWeight.Bold
                                    )
                                    GlassicoTextField(
                                        value = playlistName,
                                        onValueChange = { playlistName = it },
                                        label = "Playlist Name (optional)",
                                        placeholder = "Xtream Gold Server"
                                    )
                                    GlassicoTextField(
                                        value = xtServerInput,
                                        onValueChange = { xtServerInput = it },
                                        label = "Server / Host URL *",
                                        placeholder = "http://panel.domain.com:8080"
                                    )
                                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                        Box(modifier = Modifier.weight(1f)) {
                                            GlassicoTextField(
                                                value = xtUserInput,
                                                onValueChange = { xtUserInput = it },
                                                label = "Username *",
                                                placeholder = "user123"
                                            )
                                        }
                                        Box(modifier = Modifier.weight(1f)) {
                                            GlassicoTextField(
                                                value = xtPassInput,
                                                onValueChange = { xtPassInput = it },
                                                label = "Password *",
                                                placeholder = "pass123"
                                            )
                                        }
                                    }
                                    PinProtectionRow(
                                        checked = protectWithPin,
                                        onCheckedChange = { protectWithPin = it },
                                        pin = protectionPin,
                                        onPinChange = { if (it.length <= 6 && it.all(Char::isDigit)) protectionPin = it }
                                    )
                                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                        GlassicoActionButton(
                                            label = if (editingPlaylistId.isNotBlank()) "Update Xtream & Sync" else "Connect, Sync to Site & Stream",
                                            primary = true,
                                            enabled = xtServerInput.isNotBlank() && xtUserInput.isNotBlank() && !state.isBatchImporting && (!protectWithPin || protectionPin.length >= 4)
                                        ) {
                                            controller.addSingleM3uOrXtream(
                                                customName = playlistName,
                                                m3uUrl = "",
                                                serverUrl = xtServerInput,
                                                username = xtUserInput,
                                                password = xtPassInput,
                                                isXtreamMode = true,
                                                isProtected = protectWithPin,
                                                pin = protectionPin,
                                                editingPlaylistId = editingPlaylistId,
                                                editingCloudId = editingCloudId
                                            )
                                            clearEditState()
                                        }
                                        if (editingPlaylistId.isNotBlank()) {
                                            GlassicoCancelButton("Cancel Edit") {
                                                clearEditState()
                                                workspaceTab = 0
                                            }
                                        }
                                    }
                                }
                            }
                            else -> {
                                Column(
                                    modifier = Modifier.fillMaxSize().verticalScroll(rememberScrollState()),
                                    verticalArrangement = Arrangement.spacedBy(10.dp)
                                ) {
                                    Text(
                                        text = "Paste multiple M3U URLs or pick a .txt / .m3u file. Working playlists save locally & sync to the website.",
                                        color = GoldPalette.TextMuted,
                                        fontSize = 12.sp
                                    )
                                    GlassicoTextField(
                                        value = batchTextInput,
                                        onValueChange = { batchTextInput = it },
                                        label = "M3U URLs or #EXTM3U File Content",
                                        placeholder = "http://host1:8080/get.php?username=...\nhttp://host2:8080/get.php?username=...",
                                        minLines = 4,
                                        maxLines = 6
                                    )
                                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                        GoldFocusableSurface(
                                            onClick = { filePickerLauncher.launch(arrayOf("text/*", "*/*")) },
                                            shape = RoundedCornerShape(8.dp),
                                            backgroundBrush = GoldPalette.GlassicoCardBrush
                                        ) {
                                            Row(
                                                modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
                                                verticalAlignment = Alignment.CenterVertically
                                            ) {
                                                Icon(Icons.Rounded.FileOpen, null, tint = GoldPalette.GoldBright, modifier = Modifier.size(16.dp))
                                                Spacer(Modifier.width(6.dp))
                                                Text("Pick .txt/.m3u", color = GoldPalette.TextGoldLight, fontSize = 12.5.sp, fontWeight = FontWeight.Medium)
                                            }
                                        }
                                        GlassicoActionButton(
                                            label = "Import & Sync All Working",
                                            primary = true,
                                            enabled = batchTextInput.isNotBlank() && !state.isBatchImporting
                                        ) {
                                            controller.importLocalM3uText("Imported Playlist", batchTextInput)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // RIGHT GLASSICO DOCK: COMPACT QR AUTO-LOGIN POD (31%)
                Column(
                    modifier = Modifier
                        .weight(0.70f)
                        .fillMaxHeight()
                        .clip(RoundedCornerShape(18.dp))
                        .background(
                            Brush.verticalGradient(
                                listOf(Color(0xD92B1E0D), Color(0xE0140E07), Color(0xEC090705))
                            )
                        )
                        .border(BorderStroke(1.2.dp, GoldPalette.GlassicoBorderBrush), RoundedCornerShape(18.dp))
                        .padding(12.dp)
                        .verticalScroll(rememberScrollState()),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Text(
                        text = "Scan or Tap QR to Login",
                        color = GoldPalette.GoldBright,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.ExtraBold,
                        textAlign = TextAlign.Center
                    )

                    BindaasQrCodeBox(
                        content = autoLoginUrl,
                        size = 94.dp,
                        onClick = { openAutoLoginPortal() }
                    )

                    GoldFocusableSurface(
                        onClick = { openAutoLoginPortal() },
                        shape = RoundedCornerShape(10.dp),
                        backgroundBrush = GoldPalette.GlassicoCardBrush
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth().padding(horizontal = 10.dp, vertical = 7.dp),
                            horizontalArrangement = Arrangement.Center,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Icon(Icons.Rounded.OpenInBrowser, null, tint = GoldPalette.GoldBright, modifier = Modifier.size(15.dp))
                            Spacer(Modifier.width(6.dp))
                            Text(
                                text = license.portalUrl,
                                color = GoldPalette.GoldHighlight,
                                fontSize = 12.sp,
                                fontWeight = FontWeight.Bold,
                                textDecoration = TextDecoration.Underline,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                    }

                    val activeMsg = when {
                        !license.isAllowed -> "Trial Expired — Activate Device on Portal"
                        license.isLifetime -> "Your MAC is Activated (Lifetime)"
                        license.isTrial -> "7-Day Trial Active • ${license.daysRemaining}d left"
                        else -> "Your MAC is Activated (${license.daysRemaining}d left)"
                    }
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Icon(
                            imageVector = if (license.isAllowed) Icons.Rounded.Verified else Icons.Rounded.Lock,
                            contentDescription = null,
                            tint = if (license.isAllowed) GoldPalette.LiveGreen else GoldPalette.ErrorRose,
                            modifier = Modifier.size(15.dp)
                        )
                        Text(
                            text = activeMsg,
                            color = if (license.isAllowed) GoldPalette.TextGoldLight else GoldPalette.ErrorRose,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Bold,
                            textAlign = TextAlign.Center
                        )
                    }

                    DeviceCredentialTile(
                        label = "MAC Address",
                        value = license.macAddress.ifBlank { "Detecting..." },
                        onCopy = { copyValue("MAC Address", license.macAddress) }
                    )

                    DeviceCredentialTile(
                        label = "Device Key",
                        value = license.deviceKey.ifBlank { "------" },
                        onCopy = { copyValue("Device Key", license.deviceKey) }
                    )

                    Text(
                        text = "Bindaas Bro Player is a general media player and does not sell or include playlists.",
                        color = GoldPalette.TextMuted,
                        fontSize = 10.5.sp,
                        textAlign = TextAlign.Center,
                        lineHeight = 14.sp,
                        modifier = Modifier.padding(top = 2.dp)
                    )
                }
            }
        }

        BackHandler(enabled = selectedPlaylistForMenu != null) {
            selectedPlaylistForMenu = null
        }

        // POPUP ACTION MENU WHEN CLICKING A ROUND PLAYLIST PROFILE
        val modalPl = selectedPlaylistForMenu
        if (modalPl != null) {
            val modalIsActive = state.activePlaylist?.id == modalPl.id
            val connectFocus = remember(modalPl.id) { FocusRequester() }
            LaunchedEffect(modalPl.id) {
                kotlinx.coroutines.delay(40L)
                runCatching { connectFocus.requestFocus() }
            }
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(Color(0xCC050407))
                    .focusProperties { canFocus = false }
                    .clickable(
                        interactionSource = remember { MutableInteractionSource() },
                        indication = null
                    ) { selectedPlaylistForMenu = null },
                contentAlignment = Alignment.Center
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth(0.56f)
                        .clip(RoundedCornerShape(20.dp))
                        .background(GoldPalette.GlassicoPanelBrush)
                        .border(BorderStroke(1.5.dp, GoldPalette.GoldBright), RoundedCornerShape(20.dp))
                        .focusGroup()
                        .padding(22.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    PlaylistMonogramCircle(
                        playlist = modalPl,
                        isActive = modalIsActive,
                        diameter = 74.dp
                    )
                    Text(
                        text = modalPl.name,
                        color = GoldPalette.GoldBright,
                        fontSize = 17.sp,
                        fontWeight = FontWeight.ExtraBold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    Text(
                        text = "Expires: ${modalPl.formattedExpiry()}",
                        color = GoldPalette.TextMuted,
                        fontSize = 12.5.sp,
                        fontWeight = FontWeight.Medium
                    )

                    Spacer(Modifier.height(4.dp))
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        GoldFocusableSurface(
                            onClick = {
                                selectedPlaylistForMenu = null
                                controller.selectAndLoadPlaylist(modalPl)
                            },
                            focusRequester = connectFocus,
                            modifier = Modifier.weight(1f),
                            shape = RoundedCornerShape(10.dp),
                            backgroundBrush = GoldPalette.GoldSelectedPillBrush
                        ) {
                            Row(
                                modifier = Modifier.padding(vertical = 11.dp),
                                horizontalArrangement = Arrangement.Center,
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Icon(Icons.Rounded.PlayArrow, null, tint = GoldPalette.TextOnGold, modifier = Modifier.size(16.dp))
                                Spacer(Modifier.width(5.dp))
                                Text("Connect", color = GoldPalette.TextOnGold, fontSize = 13.sp, fontWeight = FontWeight.Bold)
                            }
                        }

                        if (!modalPl.isDemo) {
                            GoldFocusableSurface(
                                onClick = {
                                    selectedPlaylistForMenu = null
                                    startEditingPlaylist(modalPl)
                                },
                                modifier = Modifier.weight(1f),
                                shape = RoundedCornerShape(10.dp),
                                backgroundBrush = GoldPalette.GlassicoFocusCardBrush
                            ) {
                                Row(
                                    modifier = Modifier.padding(vertical = 11.dp),
                                    horizontalArrangement = Arrangement.Center,
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Icon(Icons.Rounded.Edit, null, tint = GoldPalette.GoldBright, modifier = Modifier.size(16.dp))
                                    Spacer(Modifier.width(5.dp))
                                    Text("Edit", color = GoldPalette.GoldBright, fontSize = 13.sp, fontWeight = FontWeight.Bold)
                                }
                            }
                        }

                        GoldFocusableSurface(
                            onClick = {
                                selectedPlaylistForMenu = null
                                controller.deletePlaylist(modalPl)
                            },
                            modifier = Modifier.weight(1f),
                            shape = RoundedCornerShape(10.dp),
                            backgroundBrush = Brush.linearGradient(listOf(Color(0xFF3A1219), Color(0xFF21090E)))
                        ) {
                            Row(
                                modifier = Modifier.padding(vertical = 11.dp),
                                horizontalArrangement = Arrangement.Center,
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Icon(Icons.Rounded.DeleteOutline, null, tint = GoldPalette.ErrorRose, modifier = Modifier.size(16.dp))
                                Spacer(Modifier.width(5.dp))
                                Text("Delete", color = GoldPalette.ErrorRose, fontSize = 13.sp, fontWeight = FontWeight.Bold)
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun DeviceCredentialTile(
    label: String,
    value: String,
    onCopy: () -> Unit
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .background(Color(0xA60A0805), RoundedCornerShape(10.dp))
            .border(1.dp, GoldPalette.GoldHairline, RoundedCornerShape(10.dp))
            .padding(horizontal = 12.dp, vertical = 8.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column(modifier = Modifier.weight(1f)) {
            Text(label, color = GoldPalette.TextMuted, fontSize = 10.5.sp)
            Text(
                text = value,
                color = GoldPalette.GoldHighlight,
                fontSize = 13.5.sp,
                fontWeight = FontWeight.Bold,
                fontFamily = FontFamily.Monospace,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
        GoldFocusableSurface(onClick = onCopy, shape = RoundedCornerShape(6.dp), backgroundBrush = GoldPalette.GlassicoCardBrush) {
            Icon(
                Icons.Rounded.ContentCopy,
                contentDescription = "Copy $label",
                tint = GoldPalette.GoldBright,
                modifier = Modifier.padding(6.dp).size(15.dp)
            )
        }
    }
}

@Composable
private fun PlaylistMonogramCircle(
    playlist: SavedPlaylist,
    isActive: Boolean,
    diameter: androidx.compose.ui.unit.Dp
) {
    val statusColor = when {
        playlist.isDemo -> GoldPalette.GoldHighlight
        playlist.status.contains("Expired", true) -> GoldPalette.AmberWarn
        !playlist.isWorking -> GoldPalette.ErrorRose
        else -> GoldPalette.LiveGreen
    }
    val words = playlist.name.trim().split(Regex("\\s+")).filter { it.isNotBlank() }
    val initials = when {
        words.size >= 2 -> "${words[0].first().uppercaseChar()}${words[1].first().uppercaseChar()}"
        words.size == 1 && words[0].length >= 2 -> words[0].take(2).uppercase()
        words.size == 1 -> words[0].take(1).uppercase()
        else -> "PL"
    }
    Box(
        modifier = Modifier.size(diameter + 8.dp),
        contentAlignment = Alignment.Center
    ) {
        Box(
            modifier = Modifier
                .size(diameter)
                .clip(CircleShape)
                .background(
                    if (isActive) {
                        Brush.radialGradient(listOf(Color(0xFF53390E), Color(0xFF231807), Color(0xFF0E0A05)))
                    } else {
                        Brush.radialGradient(listOf(Color(0xFF2E2210), Color(0xFF151008), Color(0xFF0A0805)))
                    }
                )
                .border(
                    BorderStroke(
                        width = if (isActive) 2.5.dp else 1.4.dp,
                        brush = if (isActive) GoldPalette.GoldMetallicBrush else GoldPalette.GlassicoBorderBrush
                    ),
                    shape = CircleShape
                ),
            contentAlignment = Alignment.Center
        ) {
            if (playlist.isDemo) {
                Icon(Icons.Rounded.AutoAwesome, null, tint = GoldPalette.GoldBright, modifier = Modifier.size(30.dp))
            } else {
                Text(
                    text = initials,
                    color = GoldPalette.GoldBright,
                    fontSize = 23.sp,
                    fontWeight = FontWeight.ExtraBold,
                    letterSpacing = 1.sp
                )
            }
        }
        Box(
            modifier = Modifier
                .align(Alignment.TopEnd)
                .padding(4.dp)
                .size(13.dp)
                .background(statusColor, CircleShape)
                .border(1.5.dp, Color(0xFF080604), CircleShape)
        )
        if (playlist.isProtected) {
            Box(
                modifier = Modifier
                    .align(Alignment.BottomEnd)
                    .padding(3.dp)
                    .size(20.dp)
                    .background(Color(0xEE181208), CircleShape)
                    .border(1.dp, GoldPalette.AmberWarn, CircleShape),
                contentAlignment = Alignment.Center
            ) {
                Icon(Icons.Rounded.Lock, "PIN Protected", tint = GoldPalette.AmberWarn, modifier = Modifier.size(11.dp))
            }
        }
    }
}

@Composable
private fun GlassicoRoundPlaylistAvatar(
    playlist: SavedPlaylist,
    isActive: Boolean,
    onClick: () -> Unit
) {
    GoldFocusableSurface(
        onClick = onClick,
        shape = RoundedCornerShape(16.dp),
        backgroundBrush = if (isActive) GoldPalette.GlassicoFocusCardBrush else GoldPalette.GlassicoCardBrush,
        focusedBackgroundBrush = GoldPalette.GlassicoFocusCardBrush
    ) { focused ->
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 10.dp, vertical = 14.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(7.dp)
        ) {
            PlaylistMonogramCircle(
                playlist = playlist,
                isActive = isActive || focused,
                diameter = 82.dp
            )
            Text(
                text = playlist.name,
                color = if (isActive || focused) GoldPalette.GoldBright else GoldPalette.TextGoldLight,
                fontSize = 13.5.sp,
                fontWeight = FontWeight.Bold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                textAlign = TextAlign.Center
            )
            Text(
                text = if (playlist.isDemo) "Demo • 7d Trial" else "Exp: ${playlist.formattedExpiry()}",
                color = if (playlist.status.contains("Expired", true)) GoldPalette.ErrorRose else GoldPalette.TextMuted,
                fontSize = 11.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                textAlign = TextAlign.Center
            )
        }
    }
}

@Composable
private fun GlassicoPlaylistCard(
    playlist: SavedPlaylist,
    isActive: Boolean,
    onSelect: () -> Unit,
    onEdit: () -> Unit,
    onRetest: () -> Unit,
    onDelete: () -> Unit
) {
    val statusColor = when {
        playlist.isDemo -> GoldPalette.GoldHighlight
        playlist.status.contains("Expired", true) -> GoldPalette.AmberWarn
        !playlist.isWorking -> GoldPalette.ErrorRose
        else -> GoldPalette.LiveGreen
    }
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .background(if (isActive) GoldPalette.GlassicoFocusCardBrush else GoldPalette.GlassicoCardBrush)
            .border(
                BorderStroke(
                    width = if (isActive) 1.6.dp else 1.dp,
                    brush = if (isActive) GoldPalette.GoldMetallicBrush else GoldPalette.GlassicoBorderBrush
                ),
                shape = RoundedCornerShape(14.dp)
            )
            .padding(13.dp),
        verticalArrangement = Arrangement.spacedBy(7.dp)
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
                if (playlist.isDemo) {
                    Icon(Icons.Rounded.AutoAwesome, null, tint = GoldPalette.GoldBright, modifier = Modifier.size(16.dp))
                } else if (isActive) {
                    Icon(Icons.Rounded.CheckCircle, null, tint = GoldPalette.GoldBright, modifier = Modifier.size(16.dp))
                }
                Text(
                    text = playlist.name,
                    color = if (isActive) GoldPalette.GoldBright else GoldPalette.TextGoldLight,
                    fontSize = 14.5.sp,
                    fontWeight = FontWeight.Bold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }

            Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                if (playlist.cloudId > 0L) {
                    Icon(Icons.Rounded.CloudDone, "Cloud Synced", tint = GoldPalette.GoldPrimary, modifier = Modifier.size(14.dp))
                }
                if (playlist.isProtected) {
                    Icon(Icons.Rounded.Lock, "PIN Protected", tint = GoldPalette.AmberWarn, modifier = Modifier.size(14.dp))
                }
                Text(
                    text = if (playlist.isDemo) "Demo • Auto-clears on 1st add" else playlist.status,
                    color = statusColor,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Bold
                )
            }
        }

        val urlPreview = when {
            playlist.isDemo -> "21 Live Channels (7 Categories) • 5 Movies • 4 Series Episodes"
            playlist.isProtected -> "PIN Protected ••••••••"
            else -> playlist.effectiveExportUrl().ifBlank { "Local M3U File" }
        }
        Text(
            text = urlPreview,
            color = GoldPalette.TextMuted,
            fontSize = 11.sp,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )

        val consStr = if (playlist.maxCons != null) " • Conns: ${playlist.activeCons ?: 0}/${playlist.maxCons}" else ""
        val countsStr = if (playlist.channelsCount > 0 || playlist.moviesCount > 0 || playlist.seriesCount > 0) {
            " • ${playlist.channelsCount}L / ${playlist.moviesCount}M / ${playlist.seriesCount}S"
        } else ""
        Text(
            text = "${if (playlist.isDemo) "DEMO" else playlist.type.name} • Exp: ${playlist.formattedExpiry()}$consStr$countsStr",
            color = GoldPalette.TextMuted,
            fontSize = 11.sp,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )

        Row(
            modifier = Modifier
                .fillMaxWidth()
                .horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            GoldFocusableSurface(
                onClick = onSelect,
                shape = RoundedCornerShape(8.dp),
                backgroundBrush = if (isActive) GoldPalette.GoldSelectedPillBrush else GoldPalette.GlassicoFocusCardBrush
            ) {
                Row(
                    modifier = Modifier.padding(horizontal = 11.dp, vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Icon(
                        Icons.Rounded.PlayArrow,
                        null,
                        tint = if (isActive) GoldPalette.TextOnGold else GoldPalette.GoldBright,
                        modifier = Modifier.size(15.dp)
                    )
                    Spacer(Modifier.width(4.dp))
                    Text(
                        text = if (isActive) "Connected (Reload)" else "Stream Now",
                        color = if (isActive) GoldPalette.TextOnGold else GoldPalette.GoldBright,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Bold
                    )
                }
            }
            if (!playlist.isDemo) {
                GoldFocusableSurface(onClick = onEdit, shape = RoundedCornerShape(8.dp), backgroundBrush = GoldPalette.GlassicoCardBrush) {
                    Row(modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Rounded.Edit, null, tint = GoldPalette.GoldBright, modifier = Modifier.size(14.dp))
                        Spacer(Modifier.width(4.dp))
                        Text("Edit", color = GoldPalette.GoldBright, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                    }
                }
                GoldFocusableSurface(onClick = onRetest, shape = RoundedCornerShape(8.dp), backgroundBrush = GoldPalette.GlassicoCardBrush) {
                    Row(modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Rounded.Refresh, null, tint = GoldPalette.GoldPrimary, modifier = Modifier.size(14.dp))
                        Spacer(Modifier.width(4.dp))
                        Text("Test", color = GoldPalette.TextGoldLight, fontSize = 12.sp)
                    }
                }
            }
            GoldFocusableSurface(onClick = onDelete, shape = RoundedCornerShape(8.dp), backgroundBrush = GoldPalette.GlassicoCardBrush) {
                Row(modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Rounded.DeleteOutline, null, tint = GoldPalette.ErrorRose, modifier = Modifier.size(14.dp))
                }
            }
        }
    }
}

@Composable
private fun PinProtectionRow(
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
    pin: String,
    onPinChange: (String) -> Unit
) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier.clickable { onCheckedChange(!checked) }
        ) {
            Checkbox(
                checked = checked,
                onCheckedChange = onCheckedChange,
                colors = CheckboxDefaults.colors(
                    checkedColor = GoldPalette.GoldBright,
                    uncheckedColor = GoldPalette.GoldPrimary,
                    checkmarkColor = GoldPalette.TextOnGold
                )
            )
            Text(
                text = "Protect this playlist with a 4-6 digit PIN on website",
                color = GoldPalette.TextGoldLight,
                fontSize = 12.5.sp
            )
        }
        if (checked) {
            GlassicoTextField(
                value = pin,
                onValueChange = onPinChange,
                label = "Protection PIN (4-6 digits) *",
                placeholder = "1234"
            )
        }
    }
}

@Composable
private fun GlassicoTabPill(label: String, selected: Boolean, onClick: () -> Unit) {
    GoldFocusableSurface(
        onClick = onClick,
        shape = RoundedCornerShape(8.dp),
        backgroundBrush = if (selected) GoldPalette.GoldSelectedPillBrush else GoldPalette.GlassicoCardBrush
    ) {
        Text(
            text = label,
            color = if (selected) GoldPalette.TextOnGold else GoldPalette.TextGoldLight,
            fontSize = 12.sp,
            fontWeight = FontWeight.Bold,
            modifier = Modifier.padding(horizontal = 12.dp, vertical = 7.dp)
        )
    }
}

@Composable
private fun GlassicoActionButton(
    label: String,
    primary: Boolean,
    enabled: Boolean = true,
    onClick: () -> Unit
) {
    GoldFocusableSurface(
        onClick = onClick,
        enabled = enabled,
        shape = RoundedCornerShape(9.dp),
        backgroundBrush = if (primary) GoldPalette.GoldSelectedPillBrush else GoldPalette.GlassicoFocusCardBrush
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 14.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Icon(
                Icons.Rounded.Add,
                null,
                tint = if (primary) GoldPalette.TextOnGold else GoldPalette.GoldBright,
                modifier = Modifier.size(17.dp)
            )
            Spacer(Modifier.width(6.dp))
            Text(
                text = label,
                color = if (primary) GoldPalette.TextOnGold else GoldPalette.GoldBright,
                fontSize = 13.sp,
                fontWeight = FontWeight.Bold
            )
        }
    }
}

@Composable
private fun GlassicoCancelButton(
    label: String,
    onClick: () -> Unit
) {
    GoldFocusableSurface(
        onClick = onClick,
        shape = RoundedCornerShape(9.dp),
        backgroundBrush = GoldPalette.GlassicoCardBrush
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 14.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Icon(Icons.Rounded.Close, null, tint = GoldPalette.TextMuted, modifier = Modifier.size(17.dp))
            Spacer(Modifier.width(6.dp))
            Text(text = label, color = GoldPalette.TextGoldLight, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
        }
    }
}

@Composable
private fun GlassicoTextField(
    value: String,
    onValueChange: (String) -> Unit,
    label: String,
    placeholder: String,
    minLines: Int = 1,
    maxLines: Int = 1
) {
    OutlinedTextField(
        value = value,
        onValueChange = onValueChange,
        label = { Text(label, color = GoldPalette.GoldPrimary, fontSize = 12.sp) },
        placeholder = { Text(placeholder, color = GoldPalette.TextMuted, fontSize = 12.sp) },
        minLines = minLines,
        maxLines = maxLines,
        singleLine = maxLines == 1,
        colors = OutlinedTextFieldDefaults.colors(
            focusedTextColor = GoldPalette.TextGoldLight,
            unfocusedTextColor = GoldPalette.TextGoldLight,
            focusedBorderColor = GoldPalette.GoldBright,
            unfocusedBorderColor = GoldPalette.GoldHairline,
            focusedContainerColor = Color(0xB80A0805),
            unfocusedContainerColor = Color(0xB80A0805),
            cursorColor = GoldPalette.GoldBright
        ),
        textStyle = androidx.compose.ui.text.TextStyle(fontSize = 13.sp),
        modifier = Modifier.fillMaxWidth()
    )
}
