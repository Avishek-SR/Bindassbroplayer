import SwiftUI

/// Exact 1:1 landscape replica of Android AccountScreen
struct AccountView: View {
    @EnvironmentObject private var controller: PlayerController

    var body: some View {
        let lic = controller.deviceLicense
        let pl = controller.activePlaylist

        ZStack {
            GoldPalette.obsidianAmbient.ignoresSafeArea()
            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    Button { controller.navigate(to: .home) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "chevron.left").font(.system(size: 13, weight: .bold))
                            Text("Home").font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundColor(GoldPalette.goldBright)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .goldCard(cornerRadius: 8)
                    }
                    Text("Account & Playlist Status")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundColor(GoldPalette.goldBright)
                        .lineLimit(1)
                    Spacer()
                    BindaasBrandLogo(compact: true)
                }

                ScrollView {
                    VStack(spacing: 10) {
                        infoRow("MAC Address", lic.macAddress.nonEmptyOr("Detecting..."), highlight: true)
                        infoRow("Device Key", lic.deviceKey.nonEmptyOr("------"), highlight: true)
                        infoRow("Device License", lic.statusLabel, highlight: !lic.isAllowed)
                        if !lic.expiresDisplay.isEmpty {
                            infoRow("Device Expires", lic.expiresDisplay)
                        }

                        if let pl = pl {
                            infoRow("Active Playlist", pl.name, highlight: true)
                            infoRow("App Edition", "Bindaas Bro Player • Free Gold", highlight: true)
                            infoRow("Source Type", pl.type.rawValue)
                            infoRow("Status", pl.status)
                            infoRow("Expires", pl.formattedExpiry())
                            if let maxC = pl.maxCons {
                                infoRow("Connections", "\(pl.activeCons ?? 0) active / \(maxC) max" + (pl.isTrial ? " (Trial)" : ""))
                            }
                            if !pl.serverUrl.isEmpty { infoRow("Server Host", pl.serverUrl) }
                            if !pl.username.isEmpty { infoRow("Username", pl.username) }
                            infoRow("Saved Playlists", "\(controller.playlists.count) stored locally")
                        } else {
                            Text("No Active Playlist")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(GoldPalette.goldBright)
                                .padding(.top, 6)
                            Text("Add or pick any saved M3U / Xtream playlist, or scan the QR code in Change Playlist.")
                                .font(.system(size: 13))
                                .foregroundColor(GoldPalette.textMuted)
                                .multilineTextAlignment(.center)
                        }

                        HStack(spacing: 12) {
                            if let exportUrl = pl?.effectiveExportUrl(), !exportUrl.isEmpty {
                                Button {
                                    controller.copyToClipboard(label: "M3U URL", value: exportUrl)
                                } label: {
                                    Label("Copy M3U URL", systemImage: "doc.on.doc")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundColor(GoldPalette.textOnGold)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 10)
                                        .background(GoldPalette.goldSelectedPill)
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                }
                            }
                            Button {
                                controller.openExternalUrl(lic.effectiveQrUrl())
                            } label: {
                                Text("Open Cloud Portal")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(GoldPalette.goldBright)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                    .goldCard(cornerRadius: 8)
                            }
                            Button {
                                controller.navigate(to: .playlists)
                            } label: {
                                Text("Manage / QR Studio")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(GoldPalette.goldBright)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 10)
                                    .goldCard(cornerRadius: 8)
                            }
                        }
                        .padding(.top, 6)
                    }
                    .padding(20)
                    .frame(maxWidth: 720)
                    .goldCard(cornerRadius: 14, background: GoldPalette.obsidianPanel, borderColor: GoldPalette.goldPrimary.opacity(0.65), borderWidth: 1.5)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 20)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
    }

    private func infoRow(_ label: String, _ value: String, highlight: Bool = false) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(GoldPalette.textMuted)
            Spacer()
            Text(value)
                .font(.system(size: 13, weight: highlight ? .bold : .semibold))
                .foregroundColor(highlight ? GoldPalette.goldBright : GoldPalette.textGoldLight)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color(hex: 0x0E0B07))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(GoldPalette.goldHairline, lineWidth: 1))
    }
}
