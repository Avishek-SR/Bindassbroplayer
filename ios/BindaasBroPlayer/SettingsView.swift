import SwiftUI

private enum SettingsSheetKind: Identifiable {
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

struct SettingsView: View {
    @EnvironmentObject private var controller: PlayerController
    @State private var activeSheet: SettingsSheetKind?

    var body: some View {
        let tiles = buildTiles()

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
                    }
                    Text("Settings")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(GoldPalette.goldBright)
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)

                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 156), spacing: 10)], spacing: 10) {
                        ForEach(tiles) { tile in
                            Button(action: tile.action) {
                                HStack(spacing: 10) {
                                    Image(systemName: tile.icon)
                                        .font(.system(size: 18, weight: .semibold))
                                        .foregroundColor(GoldPalette.goldPrimary)
                                        .frame(width: 24)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(tile.title)
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .foregroundColor(GoldPalette.textGoldLight)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                        if !tile.subtitle.isEmpty {
                                            Text(tile.subtitle)
                                                .font(.system(size: 10.5))
                                                .foregroundColor(GoldPalette.goldPrimary)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 12)
                                .frame(minHeight: 62)
                                .goldCard(cornerRadius: 10, background: GoldPalette.goldHeroTile)
                            }
                            .buttonStyle(GoldPressButtonStyle())
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }

            if controller.showParentalHub {
                parentalHubOverlay
            }
        }
        .sheet(item: $activeSheet) { kind in
            NavigationStack {
                ZStack {
                    GoldPalette.obsidianPanel.ignoresSafeArea()
                    sheetBody(kind)
                }
                .preferredColorScheme(.dark)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { activeSheet = nil }
                            .foregroundColor(GoldPalette.goldBright)
                    }
                }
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
        let extLabel = ["Internal", "Ask/Internal", "VLC", "Infuse", "Outplayer"][min(4, max(0, s.externalPlayerMode))]
        let autoLabel = ["Smart 24h", "Every Open", "Manual"][min(2, max(0, s.autoUpdateMode))]
        let subScaleLabel = ["Small", "Normal", "Large"][min(2, max(0, s.subtitleTextScale))]
        let devLabel = ["Auto", "iPad / Wide", "iPhone Mobile"][min(2, max(0, s.deviceType))]

        return [
            SettingsTile(title: "Add Playlist", subtitle: "", icon: "plus.rectangle.on.folder") { controller.navigate(to: .playlists) },
            SettingsTile(title: "Parental Control", subtitle: s.parentalEnabled ? "18+ Lock ON" : "Off", icon: "lock.shield") { controller.openParentalControlHub() },
            SettingsTile(title: "Change Playlist", subtitle: "\(controller.playlists.count) saved", icon: "list.bullet.rectangle") { controller.navigate(to: .playlists) },
            SettingsTile(title: "Change Language", subtitle: langLabel, icon: "globe") { activeSheet = .language },

            SettingsTile(title: "Change Layout", subtitle: layoutLabel, icon: "square.grid.2x2") { activeSheet = .layout },
            SettingsTile(title: "Hide Live Categories", subtitle: "\(s.hiddenLiveCategoryIds.count) hidden", icon: "eye.slash") { activeSheet = .hideLive },
            SettingsTile(title: "Hide VOD Categories", subtitle: "\(s.hiddenVodCategoryIds.count) hidden", icon: "eye.slash") { activeSheet = .hideVod },
            SettingsTile(title: "Hide Series Categories", subtitle: "\(s.hiddenSeriesCategoryIds.count) hidden", icon: "eye.slash") { activeSheet = .hideSeries },

            SettingsTile(title: "Clear History Channels", subtitle: "", icon: "trash") { controller.clearWatchHistory(section: .live) },
            SettingsTile(title: "Clear History Movies", subtitle: "", icon: "trash") { controller.clearWatchHistory(section: .movies) },
            SettingsTile(title: "Clear History Series", subtitle: "", icon: "trash") { controller.clearWatchHistory(section: .series) },
            SettingsTile(title: "Live Channel Sort", subtitle: sortLabel, icon: "arrow.up.arrow.down") { activeSheet = .liveSort },

            SettingsTile(title: "Live Stream Format", subtitle: ".\(s.xtreamLiveFormat.uppercased())", icon: "tv") {
                controller.updateSettings { $0.xtreamLiveFormat = $0.xtreamLiveFormat == "m3u8" ? "ts" : "m3u8" }
            },
            SettingsTile(title: "External Players", subtitle: extLabel, icon: "play.square.stack") { activeSheet = .externalPlayer },
            SettingsTile(title: "Automatic", subtitle: autoLabel, icon: "arrow.triangle.2.circlepath") { activeSheet = .automatic },
            SettingsTile(title: "Time Format", subtitle: s.use24HourTime ? "24 Hours" : "12 Hours", icon: "clock") {
                controller.updateSettings { $0.use24HourTime.toggle() }
            },

            SettingsTile(title: "Subtitle Settings", subtitle: s.subtitlesEnabled ? "ON (\(subScaleLabel))" : "Off", icon: "captions.bubble") { activeSheet = .subtitles },
            SettingsTile(title: "Device Layout", subtitle: devLabel, icon: "iphone.and.arrow.forward") { activeSheet = .deviceType },
            SettingsTile(title: "Reload Playlist", subtitle: "Refresh channels", icon: "arrow.clockwise") { controller.reloadActivePlaylist() },
            SettingsTile(title: "Check App Update", subtitle: "v\(AppConstants.versionName)", icon: "arrow.down.app") {
                Task { await controller.checkForAppUpdate(manualCheck: true) }
            }
        ]
    }

    @ViewBuilder
    private func sheetBody(_ kind: SettingsSheetKind) -> some View {
        let s = controller.settings
        switch kind {
        case .language:
            optionList(title: "Preferred Audio Language", options: languageOptions.map(\.1), selectedIndex: languageOptions.firstIndex(where: { $0.0 == s.preferredLanguage }) ?? 0) { idx in
                controller.updateSettings { $0.preferredLanguage = languageOptions[idx].0 }
                activeSheet = nil
            }
        case .layout:
            optionList(title: "Change Grid Layout", options: ["Standard Poster Grid", "Compact Dense Grid", "Large Showcase Posters"], selectedIndex: s.layoutMode) { idx in
                controller.updateSettings { $0.layoutMode = idx }
                activeSheet = nil
            }
        case .liveSort:
            optionList(title: "Live Channel Sort", options: ["Default Order", "Order by Number", "Order A - Z", "Order Z - A"], selectedIndex: s.liveChannelSort) { idx in
                controller.updateSettings { $0.liveChannelSort = idx }
                activeSheet = nil
            }
        case .externalPlayer:
            optionList(title: "External Players", options: ["Internal AVPlayer (Recommended)", "System / Internal Fallback", "VLC for Mobile", "Infuse", "Outplayer"], selectedIndex: s.externalPlayerMode) { idx in
                controller.updateSettings { $0.externalPlayerMode = idx }
                activeSheet = nil
            }
        case .deviceType:
            optionList(title: "Device Layout", options: ["Auto Detect", "iPad / Landscape Wide", "iPhone Mobile"], selectedIndex: s.deviceType) { idx in
                controller.updateSettings { $0.deviceType = idx }
                activeSheet = nil
            }
        case .hideLive:
            hideCategoryList(title: "Hide Live Categories", categories: controller.content.liveCategories, hidden: s.hiddenLiveCategoryIds, section: .live)
        case .hideVod:
            hideCategoryList(title: "Hide VOD Categories", categories: controller.content.vodCategories, hidden: s.hiddenVodCategoryIds, section: .movies)
        case .hideSeries:
            hideCategoryList(title: "Hide Series Categories", categories: controller.content.seriesCategories, hidden: s.hiddenSeriesCategoryIds, section: .series)
        case .automatic:
            automaticSheet
        case .subtitles:
            subtitlesSheet
        }
    }

    private func optionList(title: String, options: [String], selectedIndex: Int, onSelect: @escaping (Int) -> Void) -> some View {
        List(Array(options.enumerated()), id: \.offset) { idx, label in
            Button { onSelect(idx) } label: {
                HStack {
                    Text(label)
                        .foregroundColor(idx == selectedIndex ? GoldPalette.goldBright : GoldPalette.textGoldLight)
                        .fontWeight(idx == selectedIndex ? .bold : .regular)
                    Spacer()
                    if idx == selectedIndex {
                        Image(systemName: "checkmark.circle.fill").foregroundColor(GoldPalette.goldBright)
                    }
                }
            }
            .listRowBackground(idx == selectedIndex ? Color(hex: 0x241B0B) : Color.clear)
        }
        .scrollContentBackground(.hidden)
        .navigationTitle(title)
    }

    private func hideCategoryList(title: String, categories: [MediaCategory], hidden: Set<String>, section: MediaSection) -> some View {
        List(categories) { cat in
            let isHidden = hidden.contains(cat.id)
            Button { controller.toggleHiddenCategory(section: section, categoryId: cat.id) } label: {
                HStack {
                    Image(systemName: isHidden ? "eye.slash" : "eye")
                        .foregroundColor(isHidden ? GoldPalette.errorRose : GoldPalette.goldBright)
                    Text("\(cat.name) (\(cat.count))")
                        .foregroundColor(isHidden ? GoldPalette.textMuted : GoldPalette.textGoldLight)
                    Spacer()
                    Text(isHidden ? "Hidden" : "Visible")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(isHidden ? GoldPalette.errorRose : GoldPalette.goldBright)
                }
            }
            .listRowBackground(Color.clear)
        }
        .scrollContentBackground(.hidden)
        .navigationTitle(title)
    }

    private var automaticSheet: some View {
        let s = controller.settings
        let autoModes = ["Smart 24h (Fastest)", "Every App Launch", "Manual Only"]
        let uaOptions = [
            (AppConstants.defaultUserAgent, "OTTPlayer"),
            ("VLC/3.0.20 LibVLC/3.0.20", "VLC/3.0.20"),
            ("TiviMate/4.7.0 (Android)", "TiviMate"),
            ("IPTVSmartersPro", "IPTVSmarters")
        ]
        return Form {
            Button {
                controller.updateSettings { $0.autoUpdateMode = ($0.autoUpdateMode + 1) % 3 }
            } label: {
                HStack {
                    Text("Auto-Update Playlist").foregroundColor(GoldPalette.textGoldLight)
                    Spacer()
                    Text(autoModes[min(2, max(0, s.autoUpdateMode))]).foregroundColor(GoldPalette.goldBright)
                }
            }
            Toggle("Auto-Enter Picture-in-Picture (PiP)", isOn: Binding(
                get: { s.pipAutoEnter },
                set: { v in controller.updateSettings { $0.pipAutoEnter = v } }
            )).tint(GoldPalette.goldPrimary)
            Button {
                let idx = uaOptions.firstIndex(where: { $0.0 == s.userAgent }) ?? 0
                let next = uaOptions[(idx + 1) % uaOptions.count]
                controller.updateSettings { $0.userAgent = next.0; $0.useOttHeaders = next.0.hasPrefix("OTTPlayer") }
            } label: {
                HStack {
                    Text("Player User-Agent").foregroundColor(GoldPalette.textGoldLight)
                    Spacer()
                    Text(uaOptions.first(where: { $0.0 == s.userAgent })?.1 ?? "OTTPlayer").foregroundColor(GoldPalette.goldBright)
                }
            }
            Toggle("Verify M3U Before Saving", isOn: Binding(
                get: { s.verifyBeforeSave },
                set: { v in controller.updateSettings { $0.verifyBeforeSave = v } }
            )).tint(GoldPalette.goldPrimary)
            Toggle("Allow Self-Signed HTTPS Panels", isOn: Binding(
                get: { s.allowInsecureTls },
                set: { v in controller.updateSettings { $0.allowInsecureTls = v } }
            )).tint(GoldPalette.goldPrimary)
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("Automatic & Playback")
    }

    private var subtitlesSheet: some View {
        let s = controller.settings
        let scales = ["Small", "Normal", "Large"]
        let langs = [("", "Auto"), ("en", "English"), ("hi", "Hindi"), ("ta", "Tamil"), ("te", "Telugu"), ("ar", "Arabic"), ("es", "Spanish")]
        return Form {
            Toggle("Enable Subtitles by Default", isOn: Binding(
                get: { s.subtitlesEnabled },
                set: { v in controller.updateSettings { $0.subtitlesEnabled = v } }
            )).tint(GoldPalette.goldPrimary)
            Button {
                controller.updateSettings { $0.subtitleTextScale = ($0.subtitleTextScale + 1) % 3 }
            } label: {
                HStack {
                    Text("Subtitle Text Size").foregroundColor(GoldPalette.textGoldLight)
                    Spacer()
                    Text(scales[min(2, max(0, s.subtitleTextScale))]).foregroundColor(GoldPalette.goldBright)
                }
            }
            Button {
                let idx = langs.firstIndex(where: { $0.0 == s.subtitleLanguage }) ?? 0
                let next = langs[(idx + 1) % langs.count]
                controller.updateSettings { $0.subtitleLanguage = next.0 }
            } label: {
                HStack {
                    Text("Preferred Subtitle Language").foregroundColor(GoldPalette.textGoldLight)
                    Spacer()
                    Text(langs.first(where: { $0.0 == s.subtitleLanguage })?.1 ?? "Auto").foregroundColor(GoldPalette.goldBright)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("Subtitle Settings")
    }

    private var parentalHubOverlay: some View {
        let s = controller.settings
        return ZStack {
            Color.black.opacity(0.84).ignoresSafeArea().onTapGesture { controller.showParentalHub = false }
            VStack(spacing: 12) {
                HStack {
                    Text("Parental Control (18+ Lock)")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(GoldPalette.goldBright)
                    Spacer()
                    Button("Done") { controller.showParentalHub = false }
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(GoldPalette.textOnGold)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(GoldPalette.goldSelectedPill)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                Toggle("18+ Parental Lock (Default Enabled)", isOn: Binding(
                    get: { s.parentalEnabled },
                    set: { want in if want { controller.requestEnableParental() } else { controller.requestDisableParental() } }
                )).tint(GoldPalette.goldPrimary).foregroundColor(GoldPalette.textGoldLight)

                if s.parentalEnabled {
                    hubActionRow("Session Visibility", controller.parentalUnlocked ? "Lock 18+ Now" : "Unlock 18+") {
                        if controller.parentalUnlocked { controller.lockParentalNow() } else { controller.requestUnlockParental() }
                    }
                }
                Toggle("Auto-Lock Adult (18+ / XXX) Categories", isOn: Binding(
                    get: { s.parentalLockAdultAuto },
                    set: { v in controller.updateSettings { $0.parentalLockAdultAuto = v; $0.parentalUserConfigured = true } }
                )).tint(GoldPalette.goldPrimary).foregroundColor(GoldPalette.textGoldLight)
                Toggle("Hide 18+ Categories Completely", isOn: Binding(
                    get: { s.parentalHideAdultCategories },
                    set: { v in controller.updateSettings { $0.parentalHideAdultCategories = v; $0.parentalUserConfigured = true } }
                )).tint(GoldPalette.goldPrimary).foregroundColor(GoldPalette.textGoldLight)
                hubActionRow("Locked Categories (\(s.parentalLockedCategoryIds.count))", "Select") { controller.setShowCategoryLockManager(true) }
                hubActionRow("Change 4-Digit Parental PIN (default 0000)", "Change PIN") { controller.requestChangeParentalPin() }
            }
            .padding(20)
            .frame(maxWidth: 480)
            .goldCard(cornerRadius: 16, background: GoldPalette.obsidianGlass, borderColor: GoldPalette.goldPrimary, borderWidth: 1.4)
            .padding(18)
        }
    }

    private func hubActionRow(_ title: String, _ button: String, action: @escaping () -> Void) -> some View {
        HStack {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundColor(GoldPalette.textGoldLight)
            Spacer()
            Button(button, action: action)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(GoldPalette.textOnGold)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(GoldPalette.goldSelectedPill)
                .clipShape(RoundedRectangle(cornerRadius: 7))
        }
    }
}
