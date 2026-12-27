import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var controller: PlayerController

    var body: some View {
        ZStack {
            GoldPalette.obsidianBg.ignoresSafeArea()

            switch controller.currentRoute {
            case .home:
                HomeView()
            case .browser(let section):
                if section == .live {
                    LiveView()
                } else {
                    BrowserView(section: section)
                }
            case .catchup:
                CatchupView()
            case .playlists:
                PlaylistManagerView()
            case .account:
                AccountView()
            case .settings:
                SettingsView()
            case .player(let request):
                PlayerView(initialRequest: request)
            }

            // Global Overlays (hidden while inside dedicated fullscreen player)
            if case .player = controller.currentRoute {
                EmptyView()
            } else {
                if let movie = controller.selectedMovieForDetail {
                    VodHeroDetailView(movie: movie)
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                        .zIndex(10)
                }
                if let series = controller.selectedSeriesForDetail {
                    SeriesHeroDetailView(series: series)
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                        .zIndex(11)
                }
                if let person = controller.selectedPersonName {
                    PersonRelatedContentView(personName: person)
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                        .zIndex(12)
                }
                if controller.showDownloadsDialog {
                    DownloadsOverlayView()
                        .transition(.opacity)
                        .zIndex(20)
                }
                if controller.showCategoryLockManager {
                    CategoryLockManagerView()
                        .transition(.opacity)
                        .zIndex(21)
                }
                if let mode = controller.parentalModalMode {
                    ParentalPinOverlayView(mode: mode)
                        .transition(.opacity)
                        .zIndex(22)
                }
                if controller.showTrialExpiredGate {
                    TrialExpiredGateView()
                        .transition(.opacity)
                        .zIndex(23)
                }
                if controller.showAppUpdateDialog {
                    AppUpdateOverlayView()
                        .transition(.opacity)
                        .zIndex(24)
                }
                if controller.showNotificationsDialog {
                    NotificationsOverlayView()
                        .transition(.opacity)
                        .zIndex(25)
                }
                if controller.showContactDialog {
                    ContactSupportOverlayView()
                        .transition(.opacity)
                        .zIndex(26)
                }
            }

            // Gold Floating Status Banner
            if !controller.statusBanner.isEmpty && controller.currentRoute != .playlists {
                VStack {
                    Spacer()
                    Text(controller.statusBanner)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(GoldPalette.goldBright)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(Color(hex: 0x181208, alpha: 0.94))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(GoldPalette.goldBright, lineWidth: 1.2)
                        )
                        .padding(.bottom, 22)
                        .padding(.horizontal, 16)
                }
                .allowsHitTesting(false)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(40)
            }
        }
        .animation(.easeOut(duration: 0.2), value: controller.currentRoute)
        .animation(.easeOut(duration: 0.2), value: controller.statusBanner.isEmpty)
        .animation(.easeOut(duration: 0.2), value: controller.showDownloadsDialog)
        .animation(.easeOut(duration: 0.2), value: controller.selectedMovieForDetail?.id)
        .animation(.easeOut(duration: 0.2), value: controller.selectedSeriesForDetail?.id)
        .animation(.easeOut(duration: 0.2), value: controller.parentalModalMode?.id)
    }
}
