import SwiftUI

private enum SettingsSubDialog: Identifiable {
    case language, layout, hideLive, hideVod, hideSeries, liveSort, externalPlayer, automatic, subtitles, deviceType
    var id: Self { self }
}

private struct SettingsTile: Identifiable {
    let id = UUID()
    let title: String
    let subtitle: String
    let icon: String
    let action: () -> Void
}

/// Exact 1:1 landscape replica of Android SettingsScreen (4-column x 5-row grid + centered gold overlays)
struct SettingsView: View {
    @EnvironmentObject private var controller: PlayerController
    @State private var activeDialog: SettingsSubDialog?

    var body: some View {
        let tiles = buildTiles()
        let cols = [
            GridItem(.flexible(), spacing: 10),
            GridItem(.flexible(), spacing: 10),
            GridItem(.flexible(), spacing: 10),
            GridItem(.flexible(), spacing: 10)
        ]

        ZStack {
            GoldPalette.obsidianAmbient.ignoresSafeArea()
            VStack(spacing: 12) {
                ZStack {
                    HStack {
                        Button { controller.navigate(to: .home) } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(GoldPalette.goldBright)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .goldCard(cornerRadius: 8)
                        }
                        Spacer()
                        BindaasBrandLogo(compact: true)
                    }
                    Text("Settings")
                        .font(.system(size: 21, weight: .bold))
                        .foregroundColor(GoldPalette.goldBright)
                }

                ScrollView {
                    LazyVGrid(columns: cols, spacing: 10) {
                        ForEach(tiles) { tile in
                            Button(action: tile.action) {
                                HStack(spacing: 10) {
                                    Image(systemName: tile.icon)
                                        .font(.system(size: 18, weight: .semibold))
                                        .foregroundColor(GoldPalette.goldPrimary)
                                        .frame(width: 22)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(tile.title)
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(GoldPalette.textGoldLight)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                        if !tile.subtitle.isEmpty {
                                            Text(tile.subtitle)
                                                .font(.system(size: 10))
                                                .foregroundColor(GoldPalette.goldPrimary)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 12)
                                .frame(height: 60)
                                .goldCard(cornerRadius: 10, background: GoldPalette.goldHeroTile)
                            }
                            .buttonStyle(GoldPressButtonStyle())
                        }
                    }
                    .padding(.bottom, 12)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 14)

            if controller.showParentalHub {
                parentalHubOverlay
            }
            if let dlg = activeDialog {
                centeredModal(for: dlg)
            }
        }
    }

    private var languageOptions: [(String, String)] {
        [("", "System Default"), ("en", "English"), ("hi", "Hindi"), ("ta", "Tamil"), ("te", "Telugu"), ("ml", "Malayalam"), ("kn", "Kannada"), ("bn", "Bengali"), ("ar", "Arabic"), ("es", "Spanish"), ("fr", "French")]
    }

    private func buildTiles() -> [SettingsTile] {
        let s = controller.settings
        let langLabel = languageOptions.first { $0.0 == s.preferredLanguage }?.1 ?? "Default"
        let layoutLabel = ["Standard", "Compact", "Large"][min(2, max(0, s.layoutMode))]
        let sortLabel = ["Default", "By Number", "A - Z", "Z - A"][min(3, max(0, s.liveChannelSort))]
        let extLabel = ["Internal", "Ask App", "VLC", "Infuse", "Outplayer"][min(4, max(0, s.externalPlayerMode))]
        let autoLabel = ["Smart 24h", "Every Open", "Manual"][min(2, max(0, s.autoUpdateMode))]
        let subScaleLabel = ["Small", "Normal", "Large"][min(2, max(0, s.subtitleTextScale))]
        let devLabel = ["Auto", "TV Box", "Mobile"][min(2, max(0, s.deviceType))]

        return [
            SettingsTile(title: "Add Playlist", subtitle: "", icon: "plus.rectangle.on.folder") { controller.navigate(to: .playlists) },
            SettingsTile(title: "Parental Control", subtitle: s.parentalEnabled ? "18+ Lock ON" : "Off", icon: "lock.fill") { controller.openParentalControlHub() },
            SettingsTile(title: "Change Playlist", subtitle: "\(controller.playlists.count) saved", icon: "list.bullet.rectangle") { controller.navigate(to: .playlists) },
            SettingsTile(title: "Change Language", subtitle: langLabel, icon: "globe") { activeDialog = .language },

            SettingsTile(title: "Change Layout", subtitle: layoutLabel, icon: "square.grid.2x2") { activeDialog = .layout },
            SettingsTile(title: "Hide Live Categories", subtitle: "\(s.hiddenLiveCategoryIds.count) hidden", icon: "eye.slash") { activeDialog = .hideLive },
            SettingsTile(title: "Hide Vod Categories", subtitle: "\(s.hiddenVodCategoryIds.count) hidden", icon: "eye.slash") { activeDialog = .hideVod },
            SettingsTile(title: "Hide Series Categories", subtitle: "\(s.hiddenSeriesCategoryIds.count) hidden", icon: "eye.slash") { activeDialog = .hideSeries },

            SettingsTile(title: "Clear History Channels", subtitle: "", icon: "trash") { controller.clearWatchHistory(section: .live) },
            SettingsTile(title: "Clear History Movies", subtitle: "", icon: "trash") { controller.clearWatchHistory(section: .movies) },
            SettingsTile(title: "Clear History Series", subtitle: "", icon: "trash") { controller.clearWatchHistory(section: .series) },
            SettingsTile(title: "Live Channel Sort", subtitle: sortLabel, icon: "arrow.up.arrow.down") { activeDialog = .liveSort },

            SettingsTile(title: "Live Stream Format", subtitle: ".\(s.xtreamLiveFormat.uppercased())", icon: "tv") {
                controller.updateSettings { $0.xtreamLiveFormat = $0.xtreamLiveFormat == "m3u8" ? "ts" : "m3u8" }
            },
            SettingsTile(title: "External players", subtitle: extLabel, icon: "play.circle") { activeDialog = .externalPlayer },
            SettingsTile(title: "Automatic", subtitle: autoLabel, icon: "arrow.triangle.2.circlepath") { activeDialog = .automatic },
            SettingsTile(title: "Time Format", subtitle: s.use24HourTime ? "24 Hours" : "12 Hours", icon: "clock") {
                controller.updateSettings { $0.use24HourTime.toggle() }
            },

            SettingsTile(title: "Subtitle Settings", subtitle: s.subtitlesEnabled ? "ON (\(subScaleLabel))" : "Off", icon: "captions.bubble") { activeDialog = .subtitles },
            SettingsTile(title: "Select Device Type", subtitle: devLabel, icon: "desktopcomputer") { activeDialog = .deviceType },
            SettingsTile(title: "Reload Playlist", subtitle: "Refresh channels", icon: "arrow.clockwise") { controller.reloadActivePlaylist() },
            SettingsTile(title: "Check App Update", subtitle: "v\(AppConstants.versionName)", icon: "arrow.down.app") {
                Task { await controller.checkForAppUpdate(manualCheck: true) }
            }
        ]
    }

    @ViewBuilder
    private func centeredModal(for kind: SettingsSubDialog) -> some View {
        let s = controller.settings
        ZStack {
            Color(hex: 0x040306, alpha: 0.90).ignoresSafeArea().onTapGesture { activeDialog = nil }

            Group {
                switch kind {
                case .language:
                    optionModal(
                        title: "Preferred Audio Language",
                        options: languageOptions.map(\.1),
                        selectedIndex: languageOptions.firstIndex(where: { $0.0 == s.preferredLanguage }) ?? 0
                    ) { idx in
                        controller.updateSettings { $0.preferredLanguage = languageOptions[idx].0 }
                        activeDialog = nil
                    }
                case .layout:
                    optionModal(
                        title: "Change Grid Layout",
                        options: ["Standard Poster Grid", "Compact Dense Grid", "Large Showcase Posters"],
                        selectedIndex: s.layoutMode
                    ) { idx in
                        controller.updateSettings { $0.layoutMode = idx }
                        activeDialog = nil
                    }
                case .liveSort:
                    optionModal(
                        title: "Live Channel Sort",
                        options: ["Default Order", "Order by Number", "Order A - Z", "Order Z - A"],
                        selectedIndex: s.liveChannelSort
                    ) { idx in
                        controller.updateSettings { $0.liveChannelSort = idx }
                        activeDialog = nil
                    }
                case .externalPlayer:
                    optionModal(
                        title: "External Players",
                        options: ["Internal Bindaas Player (Recommended)", "System / Internal Fallback", "VLC Media Player", "Infuse", "Outplayer"],
                        selectedIndex: s.externalPlayerMode
                    ) { idx in
                        controller.updateSettings { $0.externalPlayerMode = idx }
                        activeDialog = nil
                    }
                case .deviceType:
                    optionModal(
                        title: "Select Device Type",
                        options: ["Auto Detect", "TV / Wide Layout", "Mobile / Tablet"],
                        selectedIndex: s.deviceType
                    ) { idx in
                        controller.updateSettings { $0.deviceType = idx }
                        activeDialog = nil
                    }
                case .hideLive:
                    hideCatModal(title: "Hide Live Categories", categories: controller.content.liveCategories, hidden: s.hiddenLiveCategoryIds, section: .live)
                case .hideVod:
                    hideCatModal(title: "Hide VOD Movie Categories", categories: controller.content.vodCategories, hidden: s.hiddenVodCategoryIds, section: .movies)
                case .hideSeries:
                    hideCatModal(title: "Hide Series Categories", categories: controller.content.seriesCategories, hidden: s.hiddenSeriesCategoryIds, section: .series)
                case .automatic:
                    automaticModal
                case .subtitles:
                    subtitlesModal
                }
            }
            .padding(20)
        }
    }

    private func optionModal(title: String, options: [String], selectedIndex: Int, onSelect: @escaping (Int) -> Void) -> some View {
        VStack(spacing: 8) {
            HStack {
                Text(title).font(.system(size: 18, weight: .bold)).foregroundColor(GoldPalette.goldBright)
                Spacer()
                Button { activeDialog = nil } label: {
                    Image(systemName: "xmark").foregroundColor(GoldPalette.textGoldLight).padding(7).goldCard(cornerRadius: 8)
                }
            }
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(Array(options.enumerated()), id: \.offset) { idx, label in
                        let sel = idx == selectedIndex
                        Button { onSelect(idx) } label: {
                            HStack {
                                Text(label)
                                    .font(.system(size: 13.5, weight: sel ? .bold : .medium))
                                    .foregroundColor(sel ? GoldPalette.textOnGold : GoldPalette.textGoldLight)
                                Spacer()
                                if sel {
                                    Image(systemName: "checkmark.circle.fill").foregroundColor(GoldPalette.textOnGold)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(sel ? GoldPalette.goldSelectedPill : GoldPalette.goldTile)
                            .clipShape(RoundedRectangle(cornerRadius: 9))
                        }
                    }
                }
            }
            .frame(maxHeight: 260)
        }
        .padding(18)
        .frame(maxWidth: 460)
        .goldCard(cornerRadius: 16, background: GoldPalette.obsidianGlass, borderColor: GoldPalette.goldPrimary, borderWidth: 1.5)
    }

    private func hideCatModal(title: String, categories: [MediaCategory], hidden: Set<String>, section: MediaSection) -> some View {
        VStack(spacing: 10) {
            HStack {
                VStack(alignment: .leading) {
                    Text(title).font(.system(size: 17, weight: .bold)).foregroundColor(GoldPalette.goldBright)
                    Text("Tap a category to hide or show it").font(.system(size: 11.5)).foregroundColor(GoldPalette.textMuted)
                }
                Spacer()
                Button("Done") { activeDialog = nil }
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(GoldPalette.textOnGold)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(GoldPalette.goldSelectedPill)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            if categories.isEmpty {
                Text("No categories loaded yet").foregroundColor(GoldPalette.textMuted).padding(.vertical, 36)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(categories) { cat in
                            let isHidden = hidden.contains(cat.id)
                            Button { controller.toggleHiddenCategory(section: section, categoryId: cat.id) } label: {
                                HStack {
                                    Image(systemName: isHidden ? "eye.slash" : "eye")
                                        .foregroundColor(isHidden ? Color(hex: 0xFF8A80) : GoldPalette.goldBright)
                                    Text("\(cat.name) (\(cat.count))")
                                        .font(.system(size: 13.5))
                                        .foregroundColor(isHidden ? GoldPalette.textMuted : GoldPalette.textGoldLight)
                                        .lineLimit(1)
                                    Spacer()
                                    Text(isHidden ? "Hidden" : "Visible")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundColor(isHidden ? Color(hex: 0xFF8A80) : GoldPalette.goldBright)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .goldCard(cornerRadius: 9, background: isHidden ? GoldPalette.goldTile : GoldPalette.goldHeroTile)
                            }
                        }
                    }
                }
                .frame(maxHeight: 240)
            }
        }
        .padding(18)
        .frame(maxWidth: 620)
        .goldCard(cornerRadius: 16, background: GoldPalette.obsidianGlass, borderColor: GoldPalette.goldPrimary, borderWidth: 1.5)
    }

    private var automaticModal: some View {
        let s = controller.settings
        let autoModes = ["Smart 24h (Fastest)", "Every App Launch", "Manual Only"]
        let uaOptions = [
            (AppConstants.defaultUserAgent, "OTTPlayer"),
            ("VLC/3.0.20 LibVLC/3.0.20", "VLC/3.0.20"),
            ("TiviMate/4.7.0 (Android)", "TiviMate"),
            ("IPTVSmartersPro", "IPTVSmarters")
        ]
        return VStack(spacing: 9) {
            HStack {
                Text("Automatic & Playback Options").font(.system(size: 17, weight: .bold)).foregroundColor(GoldPalette.goldBright)
                Spacer()
                Button("Done") { activeDialog = nil }
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(GoldPalette.textOnGold)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(GoldPalette.goldSelectedPill)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            ScrollView {
                VStack(spacing: 8) {
                    modalActionRow("Auto-Update Playlist on Startup", "Smart 24h opens instantly from local cache", autoModes[min(2, max(0, s.autoUpdateMode))]) {
                        controller.updateSettings { $0.autoUpdateMode = ($0.autoUpdateMode + 1) % 3 }
                    }
                    modalToggleRow("Auto-Enter Picture-in-Picture (PiP)", "Floating video window when minimizing player", s.pipAutoEnter) { v in
                        controller.updateSettings { $0.pipAutoEnter = v }
                    }
                    modalActionRow("Player User-Agent", "Request header sent to IPTV servers", uaOptions.first(where: { $0.0 == s.userAgent })?.1 ?? "OTTPlayer") {
                        let idx = uaOptions.firstIndex(where: { $0.0 == s.userAgent }) ?? 0
                        let next = uaOptions[(idx + 1) % uaOptions.count]
                        controller.updateSettings { $0.userAgent = next.0; $0.useOttHeaders = next.0.hasPrefix("OTTPlayer") }
                    }
                    modalToggleRow("Verify M3U Before Saving", "Tests active playlist status on import", s.verifyBeforeSave) { v in
                        controller.updateSettings { $0.verifyBeforeSave = v }
                    }
                    modalToggleRow("Allow Self-Signed HTTPS Panels", "Supports custom-port HTTPS IPTV panels", s.allowInsecureTls) { v in
                        controller.updateSettings { $0.allowInsecureTls = v }
                    }
                }
            }
            .frame(maxHeight: 240)
        }
        .padding(18)
        .frame(maxWidth: 600)
        .goldCard(cornerRadius: 16, background: GoldPalette.obsidianGlass, borderColor: GoldPalette.goldPrimary, borderWidth: 1.5)
    }

    private var subtitlesModal: some View {
        let s = controller.settings
        let scales = ["Small", "Normal", "Large"]
        let langs = [("", "Auto"), ("en", "English"), ("hi", "Hindi"), ("ta", "Tamil"), ("te", "Telugu"), ("ar", "Arabic"), ("es", "Spanish")]
        return VStack(spacing: 9) {
            HStack {
                Text("Subtitle Settings").font(.system(size: 17, weight: .bold)).foregroundColor(GoldPalette.goldBright)
                Spacer()
                Button("Done") { activeDialog = nil }
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(GoldPalette.textOnGold)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(GoldPalette.goldSelectedPill)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            modalToggleRow("Enable Subtitles by Default", "Automatically display subtitle tracks when available", s.subtitlesEnabled) { v in
                controller.updateSettings { $0.subtitlesEnabled = v }
            }
            modalActionRow("Subtitle Text Size", "Display size in internal video player", scales[min(2, max(0, s.subtitleTextScale))]) {
                controller.updateSettings { $0.subtitleTextScale = ($0.subtitleTextScale + 1) % 3 }
            }
            modalActionRow("Preferred Subtitle Language", "Language selected when multiple tracks exist", langs.first(where: { $0.0 == s.subtitleLanguage })?.1 ?? "Auto") {
                let idx = langs.firstIndex(where: { $0.0 == s.subtitleLanguage }) ?? 0
                let next = langs[(idx + 1) % langs.count]
                controller.updateSettings { $0.subtitleLanguage = next.0 }
            }
        }
        .padding(18)
        .frame(maxWidth: 580)
        .goldCard(cornerRadius: 16, background: GoldPalette.obsidianGlass, borderColor: GoldPalette.goldPrimary, borderWidth: 1.5)
    }

    private var parentalHubOverlay: some View {
        let s = controller.settings
        return ZStack {
            Color(hex: 0x040306, alpha: 0.90).ignoresSafeArea().onTapGesture { controller.showParentalHub = false }
            VStack(spacing: 9) {
                HStack {
                    Text("Parental Control (18+ Lock)").font(.system(size: 18, weight: .bold)).foregroundColor(GoldPalette.goldBright)
                    Spacer()
                    Button("Done") { controller.showParentalHub = false }
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(GoldPalette.textOnGold)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 7)
                        .background(GoldPalette.goldSelectedPill)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                ScrollView {
                    VStack(spacing: 8) {
                        modalToggleRow("18+ Parental Lock (Default Enabled)", "Requires PIN for adult categories", s.parentalEnabled) { want in
                            if want { controller.requestEnableParental() } else { controller.requestDisableParental() }
                        }
                        if s.parentalEnabled {
                            modalActionRow("18+ Session Visibility", controller.parentalUnlocked ? "Unlocked for this session" : "Hidden & Locked", controller.parentalUnlocked ? "Lock 18+ Now" : "Unlock 18+") {
                                if controller.parentalUnlocked { controller.lockParentalNow() } else { controller.requestUnlockParental() }
                            }
                        }
                        modalToggleRow("Auto-Detect & Lock Adult (18+ / XXX)", "Auto-locks adult categories across Live, Movies & Series", s.parentalLockAdultAuto) { v in
                            controller.updateSettings { $0.parentalLockAdultAuto = v; $0.parentalUserConfigured = true }
                        }
                        modalToggleRow("Hide 18+ Categories Completely", "OFF = asks PIN (0000) • ON = hides completely", s.parentalHideAdultCategories) { v in
                            controller.updateSettings { $0.parentalHideAdultCategories = v; $0.parentalUserConfigured = true }
                        }
                        modalActionRow("Select Specific Locked Categories (\(s.parentalLockedCategoryIds.count))", "Choose custom categories in Live, Movies or Series", "Select") {
                            controller.setShowCategoryLockManager(true)
                        }
                        modalActionRow("Change 4-Digit Parental PIN", "Default PIN is 0000", "Change PIN") {
                            controller.requestChangeParentalPin()
                        }
                    }
                }
                .frame(maxHeight: 240)
            }
            .padding(18)
            .frame(maxWidth: 620)
            .goldCard(cornerRadius: 16, background: GoldPalette.obsidianGlass, borderColor: GoldPalette.goldPrimary, borderWidth: 1.5)
            .padding(20)
        }
    }

    private func modalActionRow(_ title: String, _ subtitle: String, _ actionLabel: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13.5, weight: .semibold)).foregroundColor(GoldPalette.textGoldLight)
                    Text(subtitle).font(.system(size: 11)).foregroundColor(GoldPalette.textMuted)
                }
                Spacer()
                Text(actionLabel)
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundColor(GoldPalette.textOnGold)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(GoldPalette.goldSelectedPill)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 9)
            .goldCard(cornerRadius: 8, background: Color(hex: 0x0E0B07), borderColor: GoldPalette.goldHairline)
        }
    }

    private func modalToggleRow(_ title: String, _ subtitle: String, _ checked: Bool, onToggle: @escaping (Bool) -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13.5, weight: .semibold)).foregroundColor(GoldPalette.textGoldLight)
                Text(subtitle).font(.system(size: 11)).foregroundColor(GoldPalette.textMuted)
            }
            Spacer()
            Toggle("", isOn: Binding(get: { checked }, set: onToggle))
                .labelsHidden()
                .tint(GoldPalette.goldBright)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 9)
        .goldCard(cornerRadius: 8, background: Color(hex: 0x0E0B07), borderColor: GoldPalette.goldHairline)
    }
}
