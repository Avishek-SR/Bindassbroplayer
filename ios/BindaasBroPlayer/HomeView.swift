import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var controller: PlayerController

    var body: some View {
        let active = controller.activePlaylist
        let lic = controller.deviceLicense
        let expiryText = active != nil
            ? "\(lic.statusLabel)  •  Expires: \(active!.formattedExpiry())"
            : "\(lic.statusLabel)  •  No active playlist"
        let activeDlCount = controller.downloads.values.filter(\.isActive).count

        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height

            ZStack {
                GoldPalette.obsidianAmbient.ignoresSafeArea()

                VStack(spacing: isLandscape ? 10 : 14) {
                    // Top Bar: Catchup + Bell + Support on Left, License/Expiry on Right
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
                            .padding(.vertical, 7)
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
                                    .padding(8)
                                    .background(GoldPalette.goldTile)
                                    .clipShape(Circle())
                                    .overlay(Circle().stroke(GoldPalette.goldPrimary.opacity(0.36), lineWidth: 1))
                                if controller.unreadNotificationsCount > 0 {
                                    Circle()
                                        .fill(GoldPalette.errorRose)
                                        .frame(width: 8, height: 8)
                                        .offset(x: -1, y: 1)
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
                                .padding(8)
                                .background(GoldPalette.goldTile)
                                .clipShape(Circle())
                                .overlay(Circle().stroke(GoldPalette.goldPrimary.opacity(0.36), lineWidth: 1))
                        }
                        .buttonStyle(GoldPressButtonStyle())

                        Spacer(minLength: 6)

                        Text(expiryText)
                            .font(.system(size: isLandscape ? 12.5 : 11, weight: .medium))
                            .foregroundColor(GoldPalette.goldBright)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }

                    // Centered Luxury Brand Logo
                    BindaasBrandLogo(compact: false)
                        .padding(.vertical, isLandscape ? 0 : 4)

                    // Responsive Dashboard Body
                    if isLandscape {
                        landscapeDashboard(activeDlCount: activeDlCount)
                    } else {
                        portraitDashboard(activeDlCount: activeDlCount)
                    }

                    // Footer
                    HStack {
                        if controller.isLoadingContent {
                            HStack(spacing: 8) {
                                ProgressView()
                                    .tint(GoldPalette.goldBright)
                                    .scaleEffect(0.8)
                                Text(controller.loadingStatus.nonEmptyOr("Syncing..."))
                                    .font(.system(size: 12))
                                    .foregroundColor(GoldPalette.goldBright)
                            }
                        }
                        Spacer()
                        Text("v\(AppConstants.versionName)")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(GoldPalette.goldPrimary)
                    }
                }
                .padding(.horizontal, isLandscape ? 24 : 16)
                .padding(.vertical, isLandscape ? 12 : 14)
            }
        }
    }

    private func landscapeDashboard(activeDlCount: Int) -> some View {
        HStack(spacing: 14) {
            // Hero Live Tile
            Button {
                controller.navigate(to: .browser(.live))
            } label: {
                VStack(spacing: 10) {
                    GoldLiveTvIcon(size: 86)
                    Text("Live")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(GoldPalette.textGoldLight)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .goldCard(cornerRadius: 16, background: GoldPalette.goldHeroTile, borderColor: GoldPalette.goldBright.opacity(0.45))
            }
            .buttonStyle(GoldPressButtonStyle())
            .frame(maxWidth: .infinity)

            // 2x2 Grid
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    smallTile("Movies") { GoldMoviesIcon(size: 46) } action: {
                        controller.navigate(to: .browser(.movies))
                    }
                    smallTile("Series") { GoldSeriesIcon(size: 46) } action: {
                        controller.navigate(to: .browser(.series))
                    }
                }
                HStack(spacing: 12) {
                    smallTile("Account") { GoldAccountIcon(size: 46) } action: {
                        controller.navigate(to: .account)
                    }
                    smallTile("Change Playlist") { GoldChangePlaylistIcon(size: 46) } action: {
                        controller.navigate(to: .playlists)
                    }
                }
            }
            .frame(maxWidth: .infinity)

            // Right Utility Column (note: Apple HIG forbids programmatic app exit, so Sync Cloud replaces EXIT)
            VStack(spacing: 10) {
                utilityRow(
                    title: activeDlCount > 0 ? "Downloads (\(activeDlCount))" : "Downloads",
                    systemImage: "arrow.down.circle",
                    highlight: activeDlCount > 0
                ) { controller.showDownloadsDialog = true }

                utilityRow(title: "Settings", systemImage: "gearshape") {
                    controller.navigate(to: .settings)
                }
                utilityRow(title: "Reload", systemImage: "arrow.clockwise") {
                    controller.reloadActivePlaylist()
                }
                utilityRow(title: "Sync Cloud", systemImage: "icloud.and.arrow.down") {
                    controller.syncCloudNow()
                }
            }
            .frame(width: 170)
        }
        .frame(maxHeight: .infinity)
    }

    private func portraitDashboard(activeDlCount: Int) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 12) {
                // Hero Live Tile
                Button {
                    controller.navigate(to: .browser(.live))
                } label: {
                    HStack(spacing: 18) {
                        GoldLiveTvIcon(size: 64)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Live TV")
                                .font(.system(size: 22, weight: .bold))
                                .foregroundColor(GoldPalette.goldBright)
                            Text("\(controller.content.liveChannels.count) channels • India Time EPG")
                                .font(.system(size: 12.5))
                                .foregroundColor(GoldPalette.textMuted)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .foregroundColor(GoldPalette.goldPrimary)
                            .font(.system(size: 16, weight: .bold))
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 22)
                    .goldCard(cornerRadius: 16, background: GoldPalette.goldHeroTile, borderColor: GoldPalette.goldBright.opacity(0.45))
                }
                .buttonStyle(GoldPressButtonStyle())

                // 2x2 Grid
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    smallTile("Movies", height: 118) { GoldMoviesIcon(size: 46) } action: {
                        controller.navigate(to: .browser(.movies))
                    }
                    smallTile("Series", height: 118) { GoldSeriesIcon(size: 46) } action: {
                        controller.navigate(to: .browser(.series))
                    }
                    smallTile("Account", height: 118) { GoldAccountIcon(size: 46) } action: {
                        controller.navigate(to: .account)
                    }
                    smallTile("Change Playlist", height: 118) { GoldChangePlaylistIcon(size: 46) } action: {
                        controller.navigate(to: .playlists)
                    }
                }

                // Utility Grid
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    utilityRow(
                        title: activeDlCount > 0 ? "Downloads (\(activeDlCount))" : "Downloads",
                        systemImage: "arrow.down.circle",
                        highlight: activeDlCount > 0
                    ) { controller.showDownloadsDialog = true }

                    utilityRow(title: "Settings", systemImage: "gearshape") {
                        controller.navigate(to: .settings)
                    }
                    utilityRow(title: "Reload", systemImage: "arrow.clockwise") {
                        controller.reloadActivePlaylist()
                    }
                    utilityRow(title: "Sync Cloud", systemImage: "icloud.and.arrow.down") {
                        controller.syncCloudNow()
                    }
                }
                .padding(.top, 4)
            }
            .padding(.vertical, 4)
        }
    }

    private func smallTile<Icon: View>(
        _ title: String,
        height: CGFloat? = nil,
        @ViewBuilder icon: () -> Icon,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                icon()
                Text(title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(GoldPalette.textGoldLight)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: height ?? 90, maxHeight: height ?? .infinity)
            .padding(10)
            .goldCard(cornerRadius: 14, background: GoldPalette.goldTile)
        }
        .buttonStyle(GoldPressButtonStyle())
    }

    private func utilityRow(
        title: String,
        systemImage: String,
        highlight: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(highlight ? GoldPalette.goldBright : GoldPalette.goldPrimary)
                    .frame(width: 24)
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(GoldPalette.textGoldLight)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(height: 48)
            .goldCard(cornerRadius: 12, background: GoldPalette.glassicoCard, borderColor: GoldPalette.goldPrimary.opacity(0.28))
        }
        .buttonStyle(GoldPressButtonStyle())
    }
}
