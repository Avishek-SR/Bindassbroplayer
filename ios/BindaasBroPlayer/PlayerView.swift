import SwiftUI
import UIKit
import AVFoundation

struct GoldNoSignalOverlay: View {
    let channelTitle: String
    let detailText: String
    var hasFallback: Bool = false
    var compactMode: Bool = false
    let onRetry: () -> Void
    var onSwitchFormat: (() -> Void)? = nil
    var onOpenVlc: (() -> Void)? = nil
    var onBack: (() -> Void)? = nil

    var body: some View {
        ZStack {
            RadialGradient(
                colors: [Color(hex: 0x281D0A), Color(hex: 0x0E0B07), Color(hex: 0x050407)],
                center: .center,
                startRadius: 10,
                endRadius: 340
            )
            VStack(spacing: compactMode ? 6 : 10) {
                ZStack {
                    Circle()
                        .fill(LinearGradient(colors: [Color(hex: 0x34250A), Color(hex: 0x140F06)], startPoint: .top, endPoint: .bottom))
                        .frame(width: compactMode ? 36 : 56, height: compactMode ? 36 : 56)
                        .overlay(Circle().stroke(GoldPalette.goldBright.opacity(0.85), lineWidth: 1.2))
                    Image(systemName: "wifi.slash")
                        .font(.system(size: compactMode ? 17 : 26, weight: .bold))
                        .foregroundColor(GoldPalette.goldBright)
                }

                Text("NO SIGNAL")
                    .font(.system(size: compactMode ? 13 : 20, weight: .heavy))
                    .tracking(2.2)
                    .foregroundColor(GoldPalette.goldBright)

                if !channelTitle.isEmpty && !compactMode {
                    Text(channelTitle)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(GoldPalette.textGoldLight)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 380)
                }

                Text(detailText.nonEmptyOr("Stream offline or unreachable right now"))
                    .font(.system(size: compactMode ? 9.5 : 12))
                    .foregroundColor(GoldPalette.textMuted)
                    .multilineTextAlignment(.center)
                    .lineLimit(compactMode ? 5 : 6)
                    .frame(maxWidth: 380)

                HStack(spacing: compactMode ? 6 : 10) {
                    Button(action: onRetry) {
                        Label("Retry", systemImage: "arrow.clockwise")
                            .font(.system(size: compactMode ? 11 : 13, weight: .bold))
                            .foregroundColor(GoldPalette.textOnGold)
                            .padding(.horizontal, compactMode ? 12 : 16)
                            .padding(.vertical, compactMode ? 6 : 9)
                            .background(GoldPalette.goldSelectedPill)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(GoldPressButtonStyle())

                    if hasFallback, let onSwitchFormat = onSwitchFormat {
                        Button(action: onSwitchFormat) {
                            Label(".ts/.m3u8", systemImage: "arrow.left.arrow.right")
                                .font(.system(size: compactMode ? 10 : 12, weight: .semibold))
                                .foregroundColor(GoldPalette.goldBright)
                                .padding(.horizontal, compactMode ? 10 : 14)
                                .padding(.vertical, compactMode ? 6 : 9)
                                .goldCard(cornerRadius: 18, background: GoldPalette.goldHeroTile)
                        }
                        .buttonStyle(GoldPressButtonStyle())
                    }

                    if let onOpenVlc = onOpenVlc, !compactMode {
                        Button(action: onOpenVlc) {
                            Label("VLC", systemImage: "play.rectangle")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(GoldPalette.goldBright)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .goldCard(cornerRadius: 18, background: GoldPalette.goldHeroTile)
                        }
                        .buttonStyle(GoldPressButtonStyle())
                    }

                    if let onBack = onBack, !compactMode {
                        Button(action: onBack) {
                            Text("Back")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(GoldPalette.textGoldLight)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .goldCard(cornerRadius: 18)
                        }
                        .buttonStyle(GoldPressButtonStyle())
                    }
                }
            }
            .padding(compactMode ? 12 : 24)
            .background(Color(hex: 0x110D07, alpha: 0.88))
            .clipShape(RoundedRectangle(cornerRadius: compactMode ? 12 : 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: compactMode ? 12 : 18, style: .continuous)
                    .stroke(GoldPalette.goldMetallic, lineWidth: compactMode ? 1 : 1.5)
            )
            .padding(10)
        }
    }
}

struct PlayerView: View {
    @EnvironmentObject private var controller: PlayerController
    let initialRequest: PlaybackRequest

    @StateObject private var dedicatedEngine = AvPlayerEngine()
    @State private var activeReq: PlaybackRequest
    @State private var aspectMode: VideoAspectMode = .fit

    private var isSharedLive: Bool {
        initialRequest.isLive && !initialRequest.fromCatchup
    }

    private var engine: AvPlayerEngine {
        isSharedLive ? controller.livePlayerEngine : dedicatedEngine
    }

    init(initialRequest: PlaybackRequest) {
        self.initialRequest = initialRequest
        _activeReq = State(initialValue: initialRequest)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            AvPlayerSurfaceView(engine: engine, aspectMode: aspectMode)
                .ignoresSafeArea()

            FullscreenPlayerHudOverlay(
                title: activeReq.title,
                subtitle: activeReq.subtitle,
                isLive: activeReq.isLive,
                favKey: activeReq.key,
                posterUrl: activeReq.posterUrl,
                section: activeReq.section,
                channelQueue: activeReq.channelQueue,
                currentQueueIndex: activeReq.currentQueueIndex,
                engine: engine,
                aspectMode: aspectMode,
                onToggleAspect: {
                    aspectMode = VideoAspectMode(rawValue: (aspectMode.rawValue + 1) % 3) ?? .fit
                },
                onZapChannel: { delta in zapChannel(delta) },
                onExitFullscreen: { exitPlayer() }
            )
        }
        .statusBarHidden(true)
        .onAppear {
            aspectMode = VideoAspectMode(rawValue: controller.settings.aspectMode) ?? .fit
            engine.setProgressCallback { pos, dur in
                controller.recordPlaybackProgress(activeReq, positionMs: pos, durationMs: dur)
            }
            engine.load(
                urlString: activeReq.streamUrl,
                fallback: activeReq.fallbackUrl,
                isLive: activeReq.isLive,
                startPositionMs: activeReq.startPositionMs,
                settings: controller.settings
            )
        }
        .onDisappear {
            controller.recordPlaybackProgress(activeReq, positionMs: engine.positionMs, durationMs: engine.durationMs)
            if !isSharedLive {
                dedicatedEngine.stopAndClear()
            }
        }
    }

    private func zapChannel(_ delta: Int) {
        let q = activeReq.channelQueue
        guard !q.isEmpty else { return }
        let nextIdx = ((activeReq.currentQueueIndex + delta) % q.count + q.count) % q.count
        let ch = q[nextIdx]
        let resolved = OrderHelpers.resolveLiveUrls(
            streamUrl: ch.streamUrl,
            preferredFormat: controller.settings.xtreamLiveFormat
        )
        activeReq = PlaybackRequest(
            key: "live_\(ch.id)",
            title: ch.name,
            subtitle: ch.categoryName,
            section: .live,
            streamUrl: resolved.primary,
            fallbackUrl: resolved.fallback,
            posterUrl: ch.logoUrl,
            isLive: true,
            channelQueue: q,
            currentQueueIndex: nextIdx
        )
        controller.loadChannelEpg(ch)
        engine.load(urlString: resolved.primary, fallback: resolved.fallback, isLive: true, settings: controller.settings, forceReload: true)
    }

    private func exitPlayer() {
        if activeReq.fromCatchup {
            controller.navigate(to: .catchup)
        } else {
            controller.navigate(to: .browser(activeReq.section))
        }
    }
}

struct FullscreenPlayerHudOverlay: View {
    @EnvironmentObject private var controller: PlayerController

    let title: String
    let subtitle: String
    let isLive: Bool
    let favKey: String
    let posterUrl: String
    let section: MediaSection
    let channelQueue: [LiveChannel]
    let currentQueueIndex: Int
    @ObservedObject var engine: AvPlayerEngine
    let aspectMode: VideoAspectMode
    let onToggleAspect: () -> Void
    let onZapChannel: (Int) -> Void
    let onExitFullscreen: () -> Void

    @State private var showControls = true
    @State private var showChannelDrawer = false
    @State private var showAudioDrawer = false
    @State private var showSubtitleDrawer = false
    @State private var showQualityDrawer = false
    @State private var lastInteraction = Date()
    @State private var seekSliderValue: Double = 0
    @State private var isSeeking = false
    @State private var isTitleHovered = false
    @State private var showExpandedTitle = false
    @State private var hoveredDrawerKey: String?

    @State private var gestureKind: GestureKind = .none
    @State private var gestureValue: Double = 0.5
    @State private var originalBrightness: CGFloat?
    @State private var startDragBrightness: CGFloat = 0.5
    @State private var startDragVolume: Float = 0.5
    private let volumeHelper = SystemVolumeController()

    private enum GestureKind { case none, brightness, volume }

    var body: some View {
        let isFav = controller.isFavorite(favKey)

        GeometryReader { geo in
            ZStack {
                // Tap + vertical swipe brightness (left) / volume (right) surface
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if showAudioDrawer || showQualityDrawer || showChannelDrawer || showSubtitleDrawer {
                            showAudioDrawer = false
                            showQualityDrawer = false
                            showChannelDrawer = false
                            showSubtitleDrawer = false
                        } else {
                            showControls.toggle()
                            lastInteraction = Date()
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 16)
                            .onChanged { value in
                                guard abs(value.translation.height) > abs(value.translation.width) * 1.2 else { return }
                                let isLeft = value.startLocation.x < geo.size.width * 0.5
                                let delta = Double(-value.translation.height / max(180, geo.size.height * 0.55))
                                if gestureKind == .none {
                                    gestureKind = isLeft ? .brightness : .volume
                                    if isLeft {
                                        let cur = currentScreenBrightness()
                                        if originalBrightness == nil { originalBrightness = cur }
                                        startDragBrightness = cur
                                    } else {
                                        volumeHelper.installIfNeeded()
                                        startDragVolume = volumeHelper.currentVolume
                                    }
                                }
                                if isLeft {
                                    let next = max(0.02, min(1.0, Double(startDragBrightness) + delta))
                                    gestureValue = next
                                    setScreenBrightness(CGFloat(next))
                                } else {
                                    let next = max(0.0, min(1.0, Double(startDragVolume) + delta))
                                    gestureValue = next
                                    volumeHelper.setVolume(Float(next))
                                }
                            }
                            .onEnded { _ in
                                gestureKind = .none
                            }
                    )

                // Buffering Spinner
                if engine.isBuffering && engine.errorText.isEmpty {
                    ProgressView()
                        .tint(GoldPalette.goldBright)
                        .scaleEffect(1.35)
                }

                // Gesture HUD Pill
                if gestureKind != .none {
                    HStack(spacing: 12) {
                        Image(systemName: gestureKind == .brightness ? "sun.max.fill" : "speaker.wave.3.fill")
                            .font(.system(size: 24))
                            .foregroundColor(GoldPalette.goldBright)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(gestureKind == .brightness
                                 ? "Brightness \(Int(gestureValue * 100))%"
                                 : "Volume \(Int(gestureValue * 100))%")
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundColor(GoldPalette.goldBright)
                            GeometryReader { bar in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(GoldPalette.goldHairline)
                                    Capsule().fill(GoldPalette.goldSelectedPill)
                                        .frame(width: bar.size.width * CGFloat(max(0, min(1, gestureValue))))
                                }
                            }
                            .frame(width: 140, height: 6)
                        }
                    }
                    .padding(.horizontal, 22)
                    .padding(.vertical, 14)
                    .background(Color(hex: 0x110D06, alpha: 0.90))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(GoldPalette.goldBright, lineWidth: 1.4))
                }

                // Gold No Signal Overlay
                if !engine.errorText.isEmpty {
                    GoldNoSignalOverlay(
                        channelTitle: title,
                        detailText: engine.errorText,
                        hasFallback: !engine.fallbackUrl.isEmpty,
                        onRetry: { engine.retry(settings: controller.settings) },
                        onSwitchFormat: { engine.switchFormat(settings: controller.settings) },
                        onOpenVlc: { controller.openInExternalVlc(streamUrl: engine.currentUrl, title: title) },
                        onBack: onExitFullscreen
                    )
                }

                // Main OSD Controls
                if showControls && engine.errorText.isEmpty {
                    VStack {
                        // Top Bar
                        HStack(spacing: 10) {
                            Button(action: onExitFullscreen) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundColor(GoldPalette.goldBright)
                                    .padding(10)
                                    .goldCard(cornerRadius: 10)
                            }
                            .buttonStyle(GoldPressButtonStyle())

                            VStack(alignment: .leading, spacing: 2) {
                                MarqueeText(
                                    text: title,
                                    font: .system(size: 15, weight: .bold),
                                    color: GoldPalette.goldBright
                                )
                                Text("\(subtitle) • Swipe L: Bright | R: Vol")
                                    .font(.system(size: 11))
                                    .foregroundColor(GoldPalette.textMuted)
                                    .lineLimit(1)
                            }
                            .contentShape(Rectangle())
                            .onHover { hovering in
                                isTitleHovered = hovering
                            }
                            .onTapGesture {
                                withAnimation(.easeInOut(duration: 0.15)) {
                                    showExpandedTitle.toggle()
                                }
                                lastInteraction = Date()
                            }
                            .help(title)

                            Spacer(minLength: 6)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    hudIconBtn("waveform") {
                                        engine.refreshTrackLists()
                                        showAudioDrawer = true
                                        showQualityDrawer = false
                                        showSubtitleDrawer = false
                                        showChannelDrawer = false
                                    }
                                    hudIconBtn("slider.horizontal.3") {
                                        showQualityDrawer = true
                                        showAudioDrawer = false
                                        showSubtitleDrawer = false
                                        showChannelDrawer = false
                                    }
                                    if !isLive {
                                        hudIconBtn("captions.bubble") {
                                            engine.refreshTrackLists()
                                            showSubtitleDrawer = true
                                            showAudioDrawer = false
                                            showQualityDrawer = false
                                            showChannelDrawer = false
                                        }
                                    }
                                    if !channelQueue.isEmpty {
                                        hudIconBtn("list.bullet") {
                                            showChannelDrawer = true
                                            showAudioDrawer = false
                                            showQualityDrawer = false
                                            showSubtitleDrawer = false
                                        }
                                    }
                                    AirPlayRouteButton()
                                        .frame(width: 34, height: 34)
                                        .goldCard(cornerRadius: 10)
                                    if engine.canStartPip {
                                        hudIconBtn("pip.enter") {
                                            engine.startOrStopPip()
                                        }
                                    }
                                    Button {
                                        onToggleAspect()
                                        lastInteraction = Date()
                                    } label: {
                                        HStack(spacing: 3) {
                                            Image(systemName: "aspectratio")
                                                .font(.system(size: 13))
                                            Text(aspectMode.label)
                                                .font(.system(size: 11, weight: .semibold))
                                        }
                                        .foregroundColor(GoldPalette.goldBright)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 8)
                                        .goldCard(cornerRadius: 10)
                                    }
                                    .buttonStyle(GoldPressButtonStyle())

                                    Button {
                                        controller.toggleFavorite(FavoriteEntry(
                                            key: favKey,
                                            section: section,
                                            title: title,
                                            streamUrl: engine.currentUrl,
                                            posterUrl: posterUrl
                                        ))
                                    } label: {
                                        Image(systemName: isFav ? "star.fill" : "star")
                                            .font(.system(size: 15))
                                            .foregroundColor(GoldPalette.goldBright)
                                            .padding(9)
                                            .goldCard(cornerRadius: 10, background: isFav ? GoldPalette.goldHeroTile : GoldPalette.goldTile)
                                    }
                                    .buttonStyle(GoldPressButtonStyle())
                                }
                            }
                            .frame(maxWidth: geo.size.width * 0.56)
                        }
                        .padding(.horizontal, 14)
                        .padding(.top, 12)

                        if isTitleHovered || showExpandedTitle {
                            HStack(spacing: 8) {
                                Image(systemName: "tv")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(GoldPalette.goldBright)
                                Text(title)
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(GoldPalette.goldBright)
                                    .lineLimit(4)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color(hex: 0x0E0B07, alpha: 0.92))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(GoldPalette.goldBright.opacity(0.65), lineWidth: 1))
                            .padding(.horizontal, 14)
                            .transition(.opacity)
                        }

                        Spacer()

                        // Bottom Controls
                        VStack(spacing: 10) {
                            if !isLive && engine.durationMs > 0 {
                                HStack(spacing: 10) {
                                    Text(OrderHelpers.formatClock(ms: isSeeking ? Int64(seekSliderValue * Double(engine.durationMs)) : engine.positionMs))
                                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                        .foregroundColor(GoldPalette.goldBright)

                                    Slider(
                                        value: Binding(
                                            get: { isSeeking ? seekSliderValue : Double(engine.positionMs) / max(1.0, Double(engine.durationMs)) },
                                            set: { val in
                                                isSeeking = true
                                                seekSliderValue = val
                                                lastInteraction = Date()
                                            }
                                        ),
                                        in: 0...1,
                                        onEditingChanged: { editing in
                                            if !editing {
                                                engine.seek(toMs: Int64(seekSliderValue * Double(engine.durationMs)))
                                                isSeeking = false
                                            }
                                        }
                                    )
                                    .tint(GoldPalette.goldPrimary)

                                    Text(OrderHelpers.formatClock(ms: engine.durationMs))
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundColor(GoldPalette.textMuted)
                                }
                            } else {
                                HStack(spacing: 8) {
                                    Circle().fill(GoldPalette.goldBright).frame(width: 8, height: 8)
                                    Text("LIVE STREAM")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(GoldPalette.goldBright)
                                    Text("• \(IstTimeHelper.formatCurrentIstClock(use24Hour: controller.settings.use24HourTime))")
                                        .font(.system(size: 11))
                                        .foregroundColor(GoldPalette.textMuted)
                                    Spacer()
                                }
                            }

                            HStack(spacing: 22) {
                                if isLive && !channelQueue.isEmpty {
                                    roundBtn("backward.end.fill") { onZapChannel(-1); lastInteraction = Date() }
                                } else if !isLive {
                                    roundBtn("gobackward.10") { engine.skip(byMs: -10_000); lastInteraction = Date() }
                                }

                                Button {
                                    engine.togglePlayPause()
                                    lastInteraction = Date()
                                } label: {
                                    Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                                        .font(.system(size: 26, weight: .bold))
                                        .foregroundColor(GoldPalette.textOnGold)
                                        .frame(width: 56, height: 56)
                                        .background(GoldPalette.goldSelectedPill)
                                        .clipShape(Circle())
                                }
                                .buttonStyle(GoldPressButtonStyle())

                                if isLive && !channelQueue.isEmpty {
                                    roundBtn("forward.end.fill") { onZapChannel(1); lastInteraction = Date() }
                                } else if !isLive {
                                    roundBtn("goforward.10") { engine.skip(byMs: 10_000); lastInteraction = Date() }
                                }
                            }
                        }
                        .padding(.horizontal, 18)
                        .padding(.bottom, 18)
                    }
                    .background(
                        LinearGradient(
                            colors: [Color.black.opacity(0.78), .clear, .clear, Color.black.opacity(0.86)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .allowsHitTesting(false)
                    )
                    .transition(.opacity)
                }

                // Slide-Out Drawers
                if showAudioDrawer {
                    audioDrawer.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                }
                if showQualityDrawer {
                    qualityDrawer.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                }
                if showSubtitleDrawer {
                    subtitleDrawer.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                }
                if showChannelDrawer && !channelQueue.isEmpty {
                    channelDrawer.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
            }
        }
        .animation(.easeOut(duration: 0.18), value: showControls)
        .task(id: "\(showControls)_\(lastInteraction.timeIntervalSince1970)_\(showAudioDrawer)_\(showQualityDrawer)_\(showChannelDrawer)_\(showSubtitleDrawer)") {
            guard showControls, !showAudioDrawer, !showQualityDrawer, !showChannelDrawer, !showSubtitleDrawer, engine.errorText.isEmpty else { return }
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            guard !Task.isCancelled else { return }
            showControls = false
        }
        .onDisappear {
            if let orig = originalBrightness {
                setScreenBrightness(orig)
            }
        }
    }

    private func hudIconBtn(_ systemName: String, action: @escaping () -> Void) -> some View {
        Button {
            action()
            lastInteraction = Date()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(GoldPalette.goldBright)
                .frame(width: 34, height: 34)
                .goldCard(cornerRadius: 10)
        }
        .buttonStyle(GoldPressButtonStyle())
    }

    private func roundBtn(_ systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(GoldPalette.goldBright)
                .frame(width: 46, height: 46)
                .background(GoldPalette.goldTile)
                .clipShape(Circle())
                .overlay(Circle().stroke(GoldPalette.goldPrimary.opacity(0.45), lineWidth: 1))
        }
        .buttonStyle(GoldPressButtonStyle())
    }

    private var audioDrawer: some View {
        drawerContainer(title: "Audio Language", onClose: { showAudioDrawer = false }) {
            drawerRow(title: "Auto (Stream Default)", subtitle: "", selected: !engine.audioTracks.contains(where: \.isSelected)) {
                engine.selectAudioTrack(nil)
                showAudioDrawer = false
            }
            if engine.audioTracks.isEmpty {
                Text("No alternate audio tracks detected in this stream")
                    .font(.system(size: 12))
                    .foregroundColor(GoldPalette.textMuted)
                    .padding(.vertical, 20)
            } else {
                ForEach(engine.audioTracks) { trk in
                    drawerRow(title: trk.displayTitle, subtitle: trk.subtitle, selected: trk.isSelected) {
                        engine.selectAudioTrack(trk)
                        showAudioDrawer = false
                    }
                }
            }
        }
    }

    private var subtitleDrawer: some View {
        drawerContainer(title: "Subtitles", onClose: { showSubtitleDrawer = false }) {
            drawerRow(title: "Off", subtitle: "", selected: !engine.subtitleTracks.contains(where: \.isSelected)) {
                engine.selectSubtitleTrack(nil)
                showSubtitleDrawer = false
            }
            ForEach(engine.subtitleTracks) { trk in
                drawerRow(title: trk.displayTitle, subtitle: trk.subtitle, selected: trk.isSelected) {
                    engine.selectSubtitleTrack(trk)
                    showSubtitleDrawer = false
                }
            }
        }
    }

    private var qualityDrawer: some View {
        drawerContainer(title: "Stream Quality", onClose: { showQualityDrawer = false }) {
            ForEach(engine.qualityPresets) { q in
                drawerRow(title: q.label, subtitle: q.subtitle, selected: engine.selectedQualityBitRate == q.maxBitRate) {
                    engine.setQualityBitRate(q.maxBitRate)
                    showQualityDrawer = false
                }
            }
        }
    }

    private var channelDrawer: some View {
        drawerContainer(title: "Live Channels (\(channelQueue.count))", onClose: { showChannelDrawer = false }) {
            ForEach(Array(channelQueue.enumerated()), id: \.offset) { idx, ch in
                drawerRow(title: "\(ch.num). \(ch.name)", subtitle: ch.categoryName, selected: idx == currentQueueIndex) {
                    onZapChannel(idx - currentQueueIndex)
                    showChannelDrawer = false
                }
            }
        }
    }

    private func drawerContainer<Content: View>(title: String, onClose: @escaping () -> Void, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(GoldPalette.goldBright)
                Spacer()
                Button("Close", action: onClose)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(GoldPalette.textGoldLight)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .goldCard(cornerRadius: 6)
            }
            ScrollView {
                LazyVStack(spacing: 6) {
                    content()
                }
            }
        }
        .padding(14)
        .frame(width: 280)
        .frame(maxHeight: .infinity)
        .background(Color(hex: 0x110D07, alpha: 0.94))
        .overlay(Rectangle().stroke(GoldPalette.goldPrimary.opacity(0.55), lineWidth: 1))
    }

    private func drawerRow(title: String, subtitle: String, selected: Bool, action: @escaping () -> Void) -> some View {
        let isHovered = hoveredDrawerKey == title
        return Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13, weight: selected ? .bold : .medium))
                        .foregroundColor(selected ? GoldPalette.textOnGold : (isHovered ? GoldPalette.goldBright : GoldPalette.textGoldLight))
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 10.5))
                            .foregroundColor(selected ? GoldPalette.textOnGold.opacity(0.75) : GoldPalette.textMuted)
                            .lineLimit(1)
                    }
                }
                Spacer()
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(GoldPalette.textOnGold)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(selected ? GoldPalette.goldSelectedPill : (isHovered ? GoldPalette.goldHeroTile : GoldPalette.goldTile))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .onHover { hovering in
            hoveredDrawerKey = hovering ? title : (hoveredDrawerKey == title ? nil : hoveredDrawerKey)
        }
        .help(title)
        .buttonStyle(GoldPressButtonStyle())
    }

    private func currentScreenBrightness() -> CGFloat {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        return scene?.screen.brightness ?? UIScreen.main.brightness
    }

    private func setScreenBrightness(_ value: CGFloat) {
        if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
            scene.screen.brightness = value
        } else {
            UIScreen.main.brightness = value
        }
    }
}
