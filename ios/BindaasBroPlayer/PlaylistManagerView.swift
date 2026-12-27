import SwiftUI
import UniformTypeIdentifiers

struct PlaylistManagerView: View {
    @EnvironmentObject private var controller: PlayerController

    @State private var workspaceTab = 0 // 0 Library, 1 M3U URL, 2 Xtream, 3 Batch/File
    @State private var playlistName = ""
    @State private var m3uUrlInput = ""
    @State private var xtServerInput = ""
    @State private var xtUserInput = ""
    @State private var xtPassInput = ""
    @State private var batchTextInput = ""
    @State private var protectWithPin = false
    @State private var protectionPin = ""
    @State private var localStatusNote = ""
    @State private var editingPlaylistId = ""
    @State private var editingCloudId: Int64 = 0
    @State private var editingOriginalName = ""
    @State private var selectedPlaylistForMenu: SavedPlaylist?
    @State private var showFileImporter = false

    var body: some View {
        let license = controller.deviceLicense
        let autoLoginUrl = license.effectiveQrUrl()

        GeometryReader { geo in
            let totalW = max(1, geo.size.width - 14)
            let rightW = totalW * (0.70 / 2.28)

            ZStack {
                GoldPalette.obsidianAmbient.ignoresSafeArea()

                VStack(spacing: 10) {
                    headerBar(license: license)

                    HStack(spacing: 14) {
                        workspacePanel
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        qrPod(license: license, autoLoginUrl: autoLoginUrl)
                            .frame(width: rightW)
                            .frame(maxHeight: .infinity)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                if let modalPl = selectedPlaylistForMenu {
                    playlistActionModal(modalPl)
                }
            }
        }
        .onAppear {
            if controller.playlists.isEmpty { workspaceTab = 1 }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.plainText, UTType(filenameExtension: "m3u") ?? .data, UTType(filenameExtension: "m3u8") ?? .data],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                if let text = try? String(contentsOf: url, encoding: .utf8), !text.isEmpty {
                    workspaceTab = 3
                    batchTextInput = text
                    localStatusNote = "File loaded (\(text.components(separatedBy: .newlines).count) lines). Tap Import & Sync."
                }
            }
        }
    }

    private func headerBar(license: DeviceLicenseInfo) -> some View {
        let statusTint: Color = !license.isAllowed ? GoldPalette.errorRose : (license.isTrial ? GoldPalette.amberWarn : GoldPalette.liveGreen)
        return HStack(spacing: 10) {
            Button {
                controller.navigate(to: .home)
            } label: {
                Label("Home", systemImage: "chevron.left")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(GoldPalette.goldBright)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .goldCard(cornerRadius: 10, background: GoldPalette.glassicoCard)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text("Glassico Playlist Studio")
                    .font(.system(size: 17, weight: .heavy))
                    .foregroundColor(GoldPalette.goldBright)
                    .lineLimit(1)
                Text("Unlimited Playlists • Instant Cloud Sync • Scan or Tap QR to Auto-Login")
                    .font(.system(size: 10.5))
                    .foregroundColor(GoldPalette.textMuted)
                    .lineLimit(1)
            }

            Spacer()

            HStack(spacing: 5) {
                Circle().fill(statusTint).frame(width: 7, height: 7)
                Text(license.statusLabel)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(statusTint)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(statusTint.opacity(0.14))
            .clipShape(Capsule())
            .overlay(Capsule().stroke(statusTint.opacity(0.45), lineWidth: 1))

            Button {
                controller.syncCloudNow()
            } label: {
                HStack(spacing: 5) {
                    if controller.isCloudSyncing {
                        ProgressView().tint(GoldPalette.goldBright).scaleEffect(0.75)
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath.icloud")
                            .font(.system(size: 14))
                    }
                    Text("Sync Cloud")
                        .font(.system(size: 11.5, weight: .bold))
                }
                .foregroundColor(GoldPalette.goldBright)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .goldCard(cornerRadius: 10, background: GoldPalette.glassicoFocusCard)
            }

            BindaasBrandLogo(compact: true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .goldCard(cornerRadius: 16, background: GoldPalette.glassicoPanel, borderColor: GoldPalette.goldBright.opacity(0.28))
    }

    private var workspacePanel: some View {
        VStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    tabPill("Library (\(controller.playlists.count))", index: 0)
                    tabPill(editingPlaylistId.isEmpty ? "+ M3U URL" : "Edit M3U", index: 1)
                    tabPill(editingPlaylistId.isEmpty ? "+ Xtream" : "Edit Xtream", index: 2)
                    tabPill("Batch / File", index: 3)
                    if workspaceTab == 0 && !controller.playlists.isEmpty {
                        Button {
                            controller.copyToClipboard(label: "All Playlist URLs", value: controller.exportSavedPlaylistsText())
                        } label: {
                            Label("Copy All", systemImage: "doc.on.doc")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(GoldPalette.textGoldLight)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .goldCard(cornerRadius: 8, background: GoldPalette.glassicoCard)
                        }
                    }
                }
                .padding(4)
            }
            .background(Color(hex: 0x090704, alpha: 0.6))
            .clipShape(RoundedRectangle(cornerRadius: 12))

            if controller.isBatchImporting {
                HStack(spacing: 8) {
                    ProgressView().tint(GoldPalette.goldBright).scaleEffect(0.8)
                    Text(controller.batchImportProgress.nonEmptyOr("Syncing..."))
                        .font(.system(size: 12.5))
                        .foregroundColor(GoldPalette.goldBright)
                    Spacer()
                }
                .padding(10)
                .goldCard(cornerRadius: 10, background: GoldPalette.goldHeroTile)
            }

            let note = localStatusNote.nonEmptyOr(controller.statusBanner)
            if !note.isEmpty {
                Text(note)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(GoldPalette.goldBright)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(9)
                    .goldCard(cornerRadius: 10, background: GoldPalette.goldTile)
            }

            Group {
                switch workspaceTab {
                case 0: libraryTab
                case 1: m3uFormTab
                case 2: xtreamFormTab
                default: batchFormTab
                }
            }
        }
        .padding(13)
        .goldCard(cornerRadius: 18, background: GoldPalette.glassicoPanel, borderColor: GoldPalette.goldBright.opacity(0.26))
    }

    private var libraryTab: some View {
        Group {
            if controller.playlists.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "qrcode.viewfinder")
                        .font(.system(size: 46))
                        .foregroundColor(GoldPalette.goldPrimary)
                    Text("No Playlists Added Yet")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(GoldPalette.goldBright)
                    Text("Add an M3U / Xtream playlist or tap the QR code to add playlists from the web portal.")
                        .font(.system(size: 12.5))
                        .foregroundColor(GoldPalette.textMuted)
                        .multilineTextAlignment(.center)
                    HStack(spacing: 10) {
                        actionButton("+ Add M3U", primary: true) { workspaceTab = 1 }
                        actionButton("+ Add Xtream", primary: false) { workspaceTab = 2 }
                    }
                }
                .padding(.vertical, 28)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 12)], spacing: 12) {
                    ForEach(controller.playlists) { pl in
                        let isActive = controller.activePlaylist?.id == pl.id
                        Button {
                            selectedPlaylistForMenu = pl
                        } label: {
                            VStack(spacing: 7) {
                                monogramCircle(pl, isActive: isActive, diameter: 74)
                                Text(pl.name)
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(isActive ? GoldPalette.goldBright : GoldPalette.textGoldLight)
                                    .lineLimit(1)
                                Text(pl.isDemo ? "Demo • 7d Trial" : "Exp: \(pl.formattedExpiry())")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(pl.status.lowercased().contains("expired") ? GoldPalette.errorRose : GoldPalette.textMuted)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .padding(.horizontal, 8)
                            .goldCard(cornerRadius: 16, background: isActive ? GoldPalette.glassicoFocusCard : GoldPalette.glassicoCard)
                        }
                        .buttonStyle(GoldPressButtonStyle())
                    }
                }
            }
        }
    }

    private var m3uFormTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(editingPlaylistId.isEmpty ? "Add M3U / M3U_Plus URL" : "Edit Playlist: \(editingOriginalName)")
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(GoldPalette.goldBright)
            goldTextField(label: "Playlist Name (optional)", placeholder: "My Gold IPTV", text: $playlistName)
            goldTextField(label: "M3U / M3U8 URL *", placeholder: "http://server:port/get.php?username=...", text: $m3uUrlInput)
            pinProtectionToggle
            HStack(spacing: 10) {
                actionButton(
                    editingPlaylistId.isEmpty ? "Save, Sync & Stream" : "Update & Sync",
                    primary: true,
                    disabled: m3uUrlInput.trimmingCharacters(in: .whitespaces).isEmpty || controller.isBatchImporting || (protectWithPin && protectionPin.count < 4)
                ) {
                    controller.addSingleM3uOrXtream(
                        customName: playlistName, m3uUrl: m3uUrlInput, serverUrl: "", username: "", password: "",
                        isXtreamMode: false, isProtected: protectWithPin, pin: protectionPin,
                        editingPlaylistId: editingPlaylistId, editingCloudId: editingCloudId
                    )
                    clearEditState()
                }
                if !editingPlaylistId.isEmpty {
                    actionButton("Cancel", primary: false) { clearEditState(); workspaceTab = 0 }
                }
            }
        }
    }

    private var xtreamFormTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(editingPlaylistId.isEmpty ? "Add Xtream Codes Account" : "Edit Xtream: \(editingOriginalName)")
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(GoldPalette.goldBright)
            goldTextField(label: "Playlist Name (optional)", placeholder: "Xtream Gold Server", text: $playlistName)
            goldTextField(label: "Server / Host URL *", placeholder: "http://panel.domain.com:8080", text: $xtServerInput)
            HStack(spacing: 10) {
                goldTextField(label: "Username *", placeholder: "user123", text: $xtUserInput)
                goldTextField(label: "Password *", placeholder: "pass123", text: $xtPassInput, isSecure: true)
            }
            pinProtectionToggle
            HStack(spacing: 10) {
                actionButton(
                    editingPlaylistId.isEmpty ? "Connect, Sync & Stream" : "Update & Sync",
                    primary: true,
                    disabled: xtServerInput.isEmpty || xtUserInput.isEmpty || controller.isBatchImporting || (protectWithPin && protectionPin.count < 4)
                ) {
                    controller.addSingleM3uOrXtream(
                        customName: playlistName, m3uUrl: "", serverUrl: xtServerInput, username: xtUserInput, password: xtPassInput,
                        isXtreamMode: true, isProtected: protectWithPin, pin: protectionPin,
                        editingPlaylistId: editingPlaylistId, editingCloudId: editingCloudId
                    )
                    clearEditState()
                }
                if !editingPlaylistId.isEmpty {
                    actionButton("Cancel", primary: false) { clearEditState(); workspaceTab = 0 }
                }
            }
        }
    }

    private var batchFormTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Paste multiple M3U URLs or import a .txt / .m3u file.")
                .font(.system(size: 12))
                .foregroundColor(GoldPalette.textMuted)
            TextEditor(text: $batchTextInput)
                .scrollContentBackground(.hidden)
                .font(.system(size: 12.5, design: .monospaced))
                .foregroundColor(GoldPalette.textGoldLight)
                .frame(minHeight: 110, maxHeight: 180)
                .padding(8)
                .background(Color(hex: 0x0A0805, alpha: 0.85))
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(GoldPalette.goldHairline, lineWidth: 1))
            HStack(spacing: 10) {
                actionButton("Pick .txt/.m3u", primary: false) { showFileImporter = true }
                actionButton(
                    "Import & Sync Working",
                    primary: true,
                    disabled: batchTextInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || controller.isBatchImporting
                ) {
                    controller.importLocalM3uText(name: "Imported Playlist", rawText: batchTextInput)
                }
            }
        }
    }

    private var pinProtectionToggle: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: $protectWithPin) {
                Text("Protect playlist with 4-6 digit PIN on portal")
                    .font(.system(size: 12))
                    .foregroundColor(GoldPalette.textGoldLight)
            }
            .tint(GoldPalette.goldPrimary)
            if protectWithPin {
                goldTextField(label: "Protection PIN (4-6 digits) *", placeholder: "1234", text: Binding(
                    get: { protectionPin },
                    set: { val in protectionPin = String(val.filter(\.isNumber).prefix(6)) }
                ))
            }
        }
    }

    private func qrPod(license: DeviceLicenseInfo, autoLoginUrl: String) -> some View {
        ScrollView(showsIndicators: false) {
        VStack(spacing: 8) {
            Text("Scan or Tap QR to Login")
                .font(.system(size: 13, weight: .heavy))
                .foregroundColor(GoldPalette.goldBright)

            BindaasQrCodeBox(content: autoLoginUrl, size: 96) {
                controller.openExternalUrl(autoLoginUrl)
            }

            Button { controller.openExternalUrl(autoLoginUrl) } label: {
                Label(license.portalUrl, systemImage: "safari")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundColor(GoldPalette.goldHighlight)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .goldCard(cornerRadius: 10, background: GoldPalette.glassicoCard)
            }

            let statusMsg: String = {
                if !license.isAllowed { return "Trial Expired — Activate Device on Portal" }
                if license.isLifetime { return "Your MAC is Activated (Lifetime)" }
                if license.isTrial { return "7-Day Trial Active • \(license.daysRemaining)d left" }
                return "Your MAC is Activated (\(license.daysRemaining)d left)"
            }()
            Label(statusMsg, systemImage: license.isAllowed ? "checkmark.seal.fill" : "lock.fill")
                .font(.system(size: 11.5, weight: .bold))
                .foregroundColor(license.isAllowed ? GoldPalette.liveGreen : GoldPalette.errorRose)
                .multilineTextAlignment(.center)

            credentialRow(label: "MAC Address", value: license.macAddress.nonEmptyOr("Detecting...")) {
                controller.copyToClipboard(label: "MAC Address", value: license.macAddress)
            }
            credentialRow(label: "Device Key", value: license.deviceKey.nonEmptyOr("------")) {
                controller.copyToClipboard(label: "Device Key", value: license.deviceKey)
            }

            Text("Bindaas Bro Player is a general media player and does not sell or include playlists.")
                .font(.system(size: 10))
                .foregroundColor(GoldPalette.textMuted)
                .multilineTextAlignment(.center)
        }
        }
        .padding(12)
        .goldCard(
            cornerRadius: 18,
            background: LinearGradient(colors: [Color(hex: 0x2B1E0D, alpha: 0.88), Color(hex: 0x140E07, alpha: 0.92), Color(hex: 0x090705, alpha: 0.96)], startPoint: .top, endPoint: .bottom),
            borderColor: GoldPalette.goldBright.opacity(0.32)
        )
    }

    private func credentialRow(label: String, value: String, onCopy: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.system(size: 10)).foregroundColor(GoldPalette.textMuted)
                Text(value).font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundColor(GoldPalette.goldHighlight).lineLimit(1)
            }
            Spacer()
            Button(action: onCopy) {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 14))
                    .foregroundColor(GoldPalette.goldBright)
                    .padding(7)
                    .goldCard(cornerRadius: 6, background: GoldPalette.glassicoCard)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(Color(hex: 0x0A0805, alpha: 0.72))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(GoldPalette.goldHairline, lineWidth: 1))
    }

    private func playlistActionModal(_ pl: SavedPlaylist) -> some View {
        let isActive = controller.activePlaylist?.id == pl.id
        return ZStack {
            Color(hex: 0x050407, alpha: 0.82)
                .ignoresSafeArea()
                .onTapGesture { selectedPlaylistForMenu = nil }

            VStack(spacing: 12) {
                monogramCircle(pl, isActive: isActive, diameter: 74)
                Text(pl.name)
                    .font(.system(size: 17, weight: .heavy))
                    .foregroundColor(GoldPalette.goldBright)
                    .lineLimit(1)
                Text("Expires: \(pl.formattedExpiry())")
                    .font(.system(size: 12.5))
                    .foregroundColor(GoldPalette.textMuted)

                HStack(spacing: 10) {
                    Button {
                        selectedPlaylistForMenu = nil
                        controller.selectAndLoadPlaylist(pl)
                    } label: {
                        Label("Connect", systemImage: "play.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(GoldPalette.textOnGold)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(GoldPalette.goldSelectedPill)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    if !pl.isDemo {
                        Button {
                            selectedPlaylistForMenu = nil
                            startEditing(pl)
                        } label: {
                            Label("Edit", systemImage: "pencil")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(GoldPalette.goldBright)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .goldCard(cornerRadius: 10, background: GoldPalette.glassicoFocusCard)
                        }
                    }
                    Button {
                        selectedPlaylistForMenu = nil
                        controller.deletePlaylist(pl)
                    } label: {
                        Label("Delete", systemImage: "trash")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(GoldPalette.errorRose)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .goldCard(cornerRadius: 10, background: LinearGradient(colors: [Color(hex: 0x3A1219), Color(hex: 0x21090E)], startPoint: .top, endPoint: .bottom), borderColor: GoldPalette.errorRose.opacity(0.45))
                    }
                }
            }
            .padding(22)
            .frame(maxWidth: 400)
            .goldCard(cornerRadius: 20, background: GoldPalette.glassicoPanel, borderColor: GoldPalette.goldBright, borderWidth: 1.4)
            .padding(20)
        }
    }

    private func monogramCircle(_ pl: SavedPlaylist, isActive: Bool, diameter: CGFloat) -> some View {
        let words = pl.name.split(whereSeparator: \.isWhitespace).map(String.init)
        let initials: String = {
            if words.count >= 2 { return "\(words[0].prefix(1))\(words[1].prefix(1))".uppercased() }
            if let first = words.first { return String(first.prefix(2)).uppercased() }
            return "PL"
        }()
        let statusColor: Color = pl.isDemo ? GoldPalette.goldHighlight : (pl.status.lowercased().contains("expired") ? GoldPalette.amberWarn : (!pl.isWorking ? GoldPalette.errorRose : GoldPalette.liveGreen))

        return ZStack(alignment: .topTrailing) {
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: isActive ? [Color(hex: 0x53390E), Color(hex: 0x231807), Color(hex: 0x0E0A05)] : [Color(hex: 0x2E2210), Color(hex: 0x151008), Color(hex: 0x0A0805)], center: .center, startRadius: 2, endRadius: diameter * 0.55))
                    .overlay(Circle().stroke(isActive ? GoldPalette.goldMetallic : GoldPalette.glassicoBorder, lineWidth: isActive ? 2.5 : 1.4))
                if pl.isDemo {
                    Image(systemName: "sparkles").font(.system(size: 26)).foregroundColor(GoldPalette.goldBright)
                } else {
                    Text(initials).font(.system(size: 22, weight: .heavy)).foregroundColor(GoldPalette.goldBright)
                }
            }
            .frame(width: diameter, height: diameter)
            Circle()
                .fill(statusColor)
                .frame(width: 12, height: 12)
                .overlay(Circle().stroke(Color(hex: 0x080604), lineWidth: 1.5))
                .offset(x: -2, y: 2)
            if pl.isProtected {
                Image(systemName: "lock.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(GoldPalette.amberWarn)
                    .padding(4)
                    .background(Color(hex: 0x181208, alpha: 0.94))
                    .clipShape(Circle())
                    .overlay(Circle().stroke(GoldPalette.amberWarn, lineWidth: 1))
                    .frame(maxWidth: diameter, maxHeight: diameter, alignment: .bottomTrailing)
            }
        }
    }

    private func tabPill(_ label: String, index: Int) -> some View {
        let sel = workspaceTab == index
        return Button {
            if index != workspaceTab && (index == 1 || index == 2) { clearEditState() }
            workspaceTab = index
        } label: {
            Text(label)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(sel ? GoldPalette.textOnGold : GoldPalette.textGoldLight)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(sel ? GoldPalette.goldSelectedPill : GoldPalette.glassicoCard)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    private func actionButton(_ label: String, primary: Bool, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 12.5, weight: .bold))
                .foregroundColor(primary ? GoldPalette.textOnGold : GoldPalette.goldBright)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(primary ? GoldPalette.goldSelectedPill : GoldPalette.glassicoFocusCard)
                .clipShape(RoundedRectangle(cornerRadius: 9))
        }
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1.0)
    }

    private func goldTextField(label: String, placeholder: String, text: Binding<String>, isSecure: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(GoldPalette.goldPrimary)
            Group {
                if isSecure {
                    SecureField(placeholder, text: text)
                } else {
                    TextField(placeholder, text: text)
                }
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .font(.system(size: 13))
            .foregroundColor(GoldPalette.textGoldLight)
            .padding(.horizontal, 11)
            .padding(.vertical, 10)
            .background(Color(hex: 0x0A0805, alpha: 0.85))
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(GoldPalette.goldHairline, lineWidth: 1))
        }
    }

    private func clearEditState() {
        editingPlaylistId = ""
        editingCloudId = 0
        editingOriginalName = ""
        playlistName = ""
        m3uUrlInput = ""
        xtServerInput = ""
        xtUserInput = ""
        xtPassInput = ""
        protectWithPin = false
        protectionPin = ""
    }

    private func startEditing(_ pl: SavedPlaylist) {
        localStatusNote = "Loading '\(pl.name)' details..."
        controller.preparePlaylistForEdit(pl) { resolved in
            editingPlaylistId = resolved.id
            editingCloudId = resolved.cloudId
            editingOriginalName = resolved.name
            playlistName = resolved.name
            protectWithPin = resolved.isProtected
            protectionPin = ""
            if resolved.type == .xtream && !resolved.serverUrl.isEmpty && !resolved.username.isEmpty {
                xtServerInput = resolved.serverUrl
                xtUserInput = resolved.username
                xtPassInput = resolved.password
                m3uUrlInput = resolved.effectiveExportUrl()
                workspaceTab = 2
            } else {
                m3uUrlInput = resolved.effectiveExportUrl().nonEmptyOr(resolved.m3uUrl)
                xtServerInput = ""
                xtUserInput = ""
                xtPassInput = ""
                workspaceTab = 1
            }
            localStatusNote = "Editing '\(resolved.name)'. Update fields and tap Update."
        }
    }
}
