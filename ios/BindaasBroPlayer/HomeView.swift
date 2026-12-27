import SwiftUI

/// Exact 1:1 landscape replica of Android HomeScreen.kt
struct HomeView: View {
    @EnvironmentObject private var controller: PlayerController

    var body: some View {
        let active = controller.activePlaylist
        let lic = controller.deviceLicense
        let expiryText = active != nil
            ? "\(lic.statusLabel)  •  Playlist expires: \(active!.formattedExpiry())"
            : "\(lic.statusLabel)  •  No active playlist"
        let activeDlCount = controller.downloads.values.filter(\.isActive).count

        ZStack {
            GoldPalette.obsidianAmbient.ignoresSafeArea()

            VStack(spacing: 10) {
                // Clean Top Header: Catchup + Bell + Contact on Left | Expiry on Right
                HStack(spacing: 8) {
                    Button {
                        controller.navigate(to: .catchup)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(GoldPalette.goldPrimary)
                            Text("Catchup")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(GoldPalette.textGoldLight)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .goldCard(cornerRadius: 18)
                    }
                    .buttonStyle(GoldPressButtonStyle())

                    Button {
                        controller.showNotificationsDialog = true
                    } label: {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: "bell.fill")
                                .font(.system(size: 15))
                                .foregroundColor(controller.unreadNotificationsCount > 0 ? GoldPalette.goldBright : GoldPalette.goldPrimary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .background(GoldPalette.goldTile)
                                .clipShape(Circle())
                                .overlay(Circle().stroke(GoldPalette.goldPrimary.opacity(0.36), lineWidth: 1))
                            if controller.unreadNotificationsCount > 0 {
                                Circle()
                                    .fill(GoldPalette.errorRose)
                                    .frame(width: 8, height: 8)
                            }
                        }
                    }
                    .buttonStyle(GoldPressButtonStyle())

                    Button {
                        controller.showContactDialog = true
                    } label: {
                        Image(systemName: "headphones")
                            .font(.system(size: 15))
                            .foregroundColor(GoldPalette.goldPrimary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(GoldPalette.goldTile)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(GoldPalette.goldPrimary.opacity(0.36), lineWidth: 1))
                    }
                    .buttonStyle(GoldPressButtonStyle())

                    Spacer(minLength: 12)

                    Text(expiryText)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(GoldPalette.goldBright)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                // Centered Luxury Brand Logo
                BindaasBrandLogo(compact: false)
                    .padding(.top, 2)
                    .padding(.bottom, 4)

                // Exact 3-Column Android Dashboard (Hero Live 1.30 | 2x2 Grid 1.75 | Transparent Right Column 0.90)
                GeometryReader { geo in
                    let totalW = max(1, geo.size.width - 36) // minus 2 gaps of 18
                    let liveW = totalW * (1.30 / 3.95)
                    let gridW = totalW * (1.75 / 3.95)
                    let rightW = totalW * (0.90 / 3.95)

                    HStack(spacing: 18) {
                        // 1. Large Hero Live Tile
                        Button {
                            controller.navigate(to: .browser(.live))
                        } label: {
                            VStack(spacing: 12) {
                                GoldLiveTvIcon(size: min(96, geo.size.height * 0.44))
                                Text("Live")
                                    .font(.system(size: 21, weight: .semibold))
                                    .foregroundColor(GoldPalette.textGoldLight)
                            }
                            .frame(width: liveW)
                            .frame(maxHeight: .infinity)
                            .goldCard(cornerRadius: 14, background: GoldPalette.goldHeroTile)
                        }
                        .buttonStyle(GoldPressButtonStyle())

                        // 2. Clean 2x2 Grid (Movies, Series, Account, Change Playlist)
                        VStack(spacing: 14) {
                            HStack(spacing: 14) {
                                smallTile("Movies") { GoldMoviesIcon(size: 46) } action: {
                                    controller.navigate(to: .browser(.movies))
                                }
                                smallTile("Series") { GoldSeriesIcon(size: 46) } action: {
                                    controller.navigate(to: .browser(.series))
                                }
                            }
                            HStack(spacing: 14) {
                                smallTile("Account") { GoldAccountIcon(size: 46) } action: {
                                    controller.navigate(to: .account)
                                }
                                smallTile("Change Playlist") { GoldChangePlaylistIcon(size: 46) } action: {
                                    controller.navigate(to: .playlists)
                                }
                            }
                        }
                        .frame(width: gridW)
                        .frame(maxHeight: .infinity)

                        // 3. Right Utility Column (Transparent rows matching Android: Downloads, Settings, Reload, EXIT)
                        VStack(spacing: 0) {
                            Spacer()
                            rightActionRow(activeDlCount > 0 ? "Downloads (\(activeDlCount))" : "Downloads") {
                                Image(systemName: "arrow.down.to.line")
                                    .font(.system(size: 22, weight: .semibold))
                                    .foregroundColor(activeDlCount > 0 ? GoldPalette.goldBright : GoldPalette.goldPrimary)
                                    .frame(width: 26, height: 26)
                            } action: {
                                controller.showDownloadsDialog = true
                            }
                            Spacer()
                            rightActionRow("Settings") {
                                GoldSettingsIcon(size: 26)
                            } action: {
                                controller.navigate(to: .settings)
                            }
                            Spacer()
                            rightActionRow("Reload") {
                                GoldReloadIcon(size: 26)
                            } action: {
                                controller.reloadActivePlaylist()
                            }
                            Spacer()
                            rightActionRow("EXIT") {
                                GoldExitIcon(size: 26)
                            } action: {
                                // Matches Android finishAffinity() EXIT behavior
                                exit(0)
                            }
                            Spacer()
                        }
                        .frame(width: rightW)
                        .frame(maxHeight: .infinity)
                    }
                    .frame(maxHeight: .infinity)
                }

                // Minimal Footer (Spinner only when loading + clean Version number)
                HStack {
                    if controller.isLoadingContent {
                        HStack(spacing: 8) {
                            ProgressView()
                                .tint(GoldPalette.goldBright)
                                .scaleEffect(0.75)
                            Text(controller.loadingStatus.nonEmptyOr("Syncing..."))
                                .font(.system(size: 12))
                                .foregroundColor(GoldPalette.goldBright)
                        }
                    }
                    Spacer()
                    Text("v\(AppConstants.versionName)")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(GoldPalette.goldPrimary)
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 14)
        }
    }

    private func smallTile<Icon: View>(
        _ title: String,
        @ViewBuilder icon: () -> Icon,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                icon()
                Text(title)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(GoldPalette.textGoldLight)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(10)
            .goldCard(cornerRadius: 14, background: GoldPalette.goldTile)
        }
        .buttonStyle(GoldPressButtonStyle())
    }

    private func rightActionRow<Icon: View>(
        _ label: String,
        @ViewBuilder icon: () -> Icon,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                icon()
                Text(label)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(GoldPalette.textGoldLight)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(GoldPressButtonStyle())
    }
}
