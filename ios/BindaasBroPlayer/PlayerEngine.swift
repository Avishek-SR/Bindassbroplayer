import SwiftUI
import UIKit
import AVFoundation
import AVKit
import MediaPlayer
import Combine
#if canImport(MobileVLCKit)
import MobileVLCKit
#endif

struct TrackOption: Identifiable, Equatable {
    let id: String
    let displayTitle: String
    let subtitle: String
    let option: AVMediaSelectionOption?
    let vlcTrackIndex: Int32?
    let isSelected: Bool
}

struct QualityOption: Identifiable, Equatable {
    let id: String
    let label: String
    let subtitle: String
    let maxBitRate: Double // 0 = Auto
}

enum VideoAspectMode: Int, CaseIterable {
    case fit = 0
    case fill = 1
    case zoom = 2

    var label: String {
        switch self {
        case .fit: return "Fit"
        case .fill: return "Fill"
        case .zoom: return "Zoom"
        }
    }

    var gravity: AVLayerVideoGravity {
        switch self {
        case .fit: return .resizeAspect
        case .fill: return .resize
        case .zoom: return .resizeAspectFill
        }
    }
}

/// Primary playback engine backed by MobileVLCKit (libVLC 3.0.21) for Android-parity
/// MPEG-TS (.ts), HLS (.m3u8), MKV, AVI, RTMP, RTSP, redirect & self-signed HTTPS playback.
/// Falls back cleanly to AVPlayer when compiled without MobileVLCKit (e.g. CLT syntax checks).
@MainActor
final class AvPlayerEngine: NSObject, ObservableObject {
    #if canImport(MobileVLCKit)
    nonisolated(unsafe) let vlcPlayer = VLCMediaPlayer()
    nonisolated(unsafe) private var aspectRatioCString: UnsafeMutablePointer<CChar>?
    nonisolated(unsafe) private var cropGeometryCString: UnsafeMutablePointer<CChar>?
    private var activeVlcMedia: VLCMedia?
    weak var attachedDrawableView: UIView?
    private var currentAspectMode: VideoAspectMode = .fit
    private var currentContainerSize: CGSize = .zero
    private var lastVlcTimeMs: Int32 = -1
    private var currentSettingsSnapshot: AppSettings = AppSettings()
    private var vlcProgressTick = 0
    nonisolated(unsafe) private var proxySessionId: String = ""
    private var pendingPlayWhenDrawableReady = false
    private var deferredPlayTask: Task<Void, Never>?
    #else
    nonisolated(unsafe) let player = AVPlayer()
    nonisolated(unsafe) private var timeObserver: Any?
    private var statusObserver: NSKeyValueObservation?
    private var timeControlObserver: NSKeyValueObservation?
    nonisolated(unsafe) private var endObserver: NSObjectProtocol?
    nonisolated(unsafe) private var failedObserver: NSObjectProtocol?
    private var pipController: AVPictureInPictureController?
    private var tickCount = 0
    #endif

    @Published var isBuffering: Bool = false
    @Published var isPlaying: Bool = false
    @Published var errorText: String = ""
    @Published var positionMs: Int64 = 0
    @Published var durationMs: Int64 = 0
    @Published var currentUrl: String = ""
    @Published var fallbackUrl: String = ""
    @Published var isLive: Bool = true
    @Published var audioTracks: [TrackOption] = []
    @Published var subtitleTracks: [TrackOption] = []
    @Published var selectedQualityBitRate: Double = 0
    #if canImport(MobileVLCKit)
    @Published var canStartPip: Bool = false
    #else
    @Published var canStartPip: Bool = AVPictureInPictureController.isPictureInPictureSupported()
    #endif
    @Published var isInPip: Bool = false

    let qualityPresets: [QualityOption] = [
        QualityOption(id: "auto", label: "Auto (Adaptive Best)", subtitle: "Adapts automatically to your network", maxBitRate: 0),
        QualityOption(id: "1080", label: "1080p Full HD Cap", subtitle: "Up to 8 Mbps", maxBitRate: 8_000_000),
        QualityOption(id: "720", label: "720p HD Cap", subtitle: "Up to 4 Mbps", maxBitRate: 4_000_000),
        QualityOption(id: "480", label: "480p Data Saver", subtitle: "Up to 1.8 Mbps", maxBitRate: 1_800_000),
        QualityOption(id: "360", label: "360p Low Bandwidth", subtitle: "Up to 900 kbps", maxBitRate: 900_000)
    ]

    var hasActiveItem: Bool {
        #if canImport(MobileVLCKit)
        return activeVlcMedia != nil
        #else
        return player.currentItem != nil
        #endif
    }

    private var triedAutoFallback = false
    private var onProgressTick: ((Int64, Int64) -> Void)?
    private var startupWatchdogTask: Task<Void, Never>?
    private var userPaused = false
    private var defaultTracksApplied = false

    override init() {
        super.init()
        #if canImport(MobileVLCKit)
        vlcPlayer.delegate = self
        canStartPip = false
        #else
        player.automaticallyWaitsToMinimizeStalling = true
        player.allowsExternalPlayback = true
        installTimeObserver()
        observeTimeControlStatus()
        #endif
    }

    deinit {
        #if canImport(MobileVLCKit)
        if !proxySessionId.isEmpty {
            LocalStreamProxy.shared.cancelSession(proxySessionId)
        }
        vlcPlayer.delegate = nil
        vlcPlayer.drawable = nil
        vlcPlayer.stop()
        if let p = aspectRatioCString { free(p) }
        if let p = cropGeometryCString { free(p) }
        #else
        if let obs = timeObserver {
            player.removeTimeObserver(obs)
        }
        if let endObs = endObserver {
            NotificationCenter.default.removeObserver(endObs)
        }
        if let failObs = failedObserver {
            NotificationCenter.default.removeObserver(failObs)
        }
        #endif
    }

    func setProgressCallback(_ cb: @escaping (Int64, Int64) -> Void) {
        onProgressTick = cb
    }

    func load(
        urlString: String,
        fallback: String = "",
        isLive: Bool,
        startPositionMs: Int64 = 0,
        settings: AppSettings,
        forceReload: Bool = false,
        isAutoFallbackAttempt: Bool = false
    ) {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed) else {
            errorText = "Invalid stream URL"
            isBuffering = false
            return
        }

        #if canImport(MobileVLCKit)
        if !forceReload && currentUrl == trimmed && activeVlcMedia != nil && errorText.isEmpty {
            userPaused = false
            if !vlcPlayer.isPlaying {
                vlcPlayer.play()
            }
            return
        }

        startupWatchdogTask?.cancel()
        deferredPlayTask?.cancel()
        pendingPlayWhenDrawableReady = false
        userPaused = false
        defaultTracksApplied = false
        currentSettingsSnapshot = settings
        self.isLive = isLive
        self.currentUrl = trimmed
        self.fallbackUrl = fallback
        self.triedAutoFallback = isAutoFallbackAttempt
        self.errorText = ""
        self.isBuffering = true
        self.isPlaying = false
        self.audioTracks = []
        self.subtitleTracks = []
        self.positionMs = startPositionMs
        self.durationMs = 0
        self.lastVlcTimeMs = -1
        self.vlcProgressTick = 0

        // Cancel prior proxy upstream sockets immediately (protects single-connection IPTV accounts)
        if !proxySessionId.isEmpty {
            LocalStreamProxy.shared.cancelSession(proxySessionId)
        }
        proxySessionId = UUID().uuidString

        // Clear active media reference before stop() so stale callbacks from the prior channel are ignored
        activeVlcMedia = nil
        vlcPlayer.stop()

        let effectiveUrl: URL
        if url.isFileURL {
            effectiveUrl = url
        } else {
            effectiveUrl = LocalStreamProxy.shared.proxiedUrl(for: url, settings: settings, sessionId: proxySessionId)
        }

        let media = VLCMedia(url: effectiveUrl)
        if !url.isFileURL {
            let headers = NetworkClient.buildStreamHeaders(settings: settings)
            let ua = headers["User-Agent"] ?? "OTTPlayer/4.0.2 (Android 13; arm64-v8a; SM-G990B)"
            media.addOption(":http-user-agent=\(ua)")
            if let ref = headers["Referer"], !ref.isEmpty {
                media.addOption(":http-referrer=\(ref)")
            }
            // Do NOT pass :http-reconnect or :clock-jitter=0/:clock-synchro=0 on internet IPTV HTTP streams:
            // :http-reconnect traps rejected live channels in an infinite silent buffering loop.
            media.addOption(isLive ? ":network-caching=1500" : ":network-caching=2000")
            media.addOption(isLive ? ":live-caching=1500" : ":file-caching=2000")
        } else {
            media.addOption(":file-caching=1500")
        }
        if !isLive && startPositionMs > 5_000 {
            let sec = Double(startPositionMs) / 1000.0
            media.addOption(String(format: ":start-time=%.1f", sec))
        }

        activeVlcMedia = media
        vlcPlayer.media = media
        if let view = attachedDrawableView {
            vlcPlayer.drawable = view
            applyVlcAspectMode(currentAspectMode, containerSize: currentContainerSize)
            vlcPlayer.play()
        } else {
            // Wait briefly for UIViewRepresentable drawable attachment so VideoToolbox initializes cleanly
            pendingPlayWhenDrawableReady = true
            let tracked = media
            deferredPlayTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard !Task.isCancelled, let self = self, self.activeVlcMedia === tracked, self.pendingPlayWhenDrawableReady, !self.userPaused else { return }
                self.pendingPlayWhenDrawableReady = false
                self.vlcPlayer.play()
            }
        }
        startStartupWatchdog(settings: settings)
        #else
        if !forceReload && currentUrl == trimmed && player.currentItem != nil && player.error == nil && errorText.isEmpty {
            userPaused = false
            player.play()
            return
        }

        startupWatchdogTask?.cancel()
        userPaused = false
        self.isLive = isLive
        self.currentUrl = trimmed
        self.fallbackUrl = fallback
        self.triedAutoFallback = isAutoFallbackAttempt
        self.errorText = ""
        self.isBuffering = true
        self.audioTracks = []
        self.subtitleTracks = []
        self.positionMs = startPositionMs
        self.durationMs = 0

        let asset: AVURLAsset
        if url.isFileURL {
            asset = AVURLAsset(url: url)
        } else {
            let headers = NetworkClient.buildStreamHeaders(settings: settings)
            asset = AVURLAsset(
                url: url,
                options: ["AVURLAssetHTTPHeaderFieldsKey": headers]
            )
        }

        let item = AVPlayerItem(asset: asset)
        item.preferredPeakBitRate = selectedQualityBitRate
        if isLive {
            item.preferredForwardBufferDuration = 3.5
        }

        player.automaticallyWaitsToMinimizeStalling = true
        observeItemStatus(item, startPositionMs: startPositionMs, settings: settings)
        player.replaceCurrentItem(with: item)
        player.play()
        startStartupWatchdog(for: item, settings: settings)
        #endif
    }

    func togglePlayPause() {
        #if canImport(MobileVLCKit)
        if vlcPlayer.isPlaying {
            userPaused = true
            startupWatchdogTask?.cancel()
            vlcPlayer.pause()
            isPlaying = false
            isBuffering = false
        } else {
            userPaused = false
            vlcPlayer.play()
        }
        #else
        if player.timeControlStatus == .playing || player.rate > 0 {
            userPaused = true
            startupWatchdogTask?.cancel()
            player.pause()
        } else {
            userPaused = false
            player.play()
        }
        #endif
    }

    func play() {
        userPaused = false
        #if canImport(MobileVLCKit)
        if activeVlcMedia != nil && !vlcPlayer.isPlaying {
            vlcPlayer.play()
        }
        #else
        player.play()
        #endif
    }

    func pause() {
        userPaused = true
        startupWatchdogTask?.cancel()
        #if canImport(MobileVLCKit)
        vlcPlayer.pause()
        isPlaying = false
        isBuffering = false
        #else
        player.pause()
        #endif
    }

    func seek(toMs targetMs: Int64) {
        let clamped = max(0, targetMs)
        #if canImport(MobileVLCKit)
        let safeMs = Int32(min(clamped, Int64(Int32.max)))
        vlcPlayer.time = VLCTime(int: safeMs)
        positionMs = clamped
        #else
        let cm = CMTime(seconds: Double(clamped) / 1000.0, preferredTimescale: 600)
        player.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
        positionMs = clamped
        #endif
    }

    func skip(byMs delta: Int64) {
        seek(toMs: positionMs + delta)
    }

    func retry(settings: AppSettings) {
        load(urlString: currentUrl, fallback: fallbackUrl, isLive: isLive, startPositionMs: isLive ? 0 : positionMs, settings: settings, forceReload: true)
    }

    func switchFormat(settings: AppSettings) {
        guard !fallbackUrl.isEmpty else { return }
        let old = currentUrl
        let next = fallbackUrl
        load(urlString: next, fallback: old, isLive: isLive, startPositionMs: isLive ? 0 : positionMs, settings: settings, forceReload: true, isAutoFallbackAttempt: true)
    }

    func stopAndClear() {
        startupWatchdogTask?.cancel()
        userPaused = false
        #if canImport(MobileVLCKit)
        deferredPlayTask?.cancel()
        pendingPlayWhenDrawableReady = false
        if !proxySessionId.isEmpty {
            LocalStreamProxy.shared.cancelSession(proxySessionId)
            proxySessionId = ""
        }
        activeVlcMedia = nil
        vlcPlayer.stop()
        vlcPlayer.media = nil
        #else
        statusObserver = nil
        if let endObs = endObserver {
            NotificationCenter.default.removeObserver(endObs)
            endObserver = nil
        }
        if let failObs = failedObserver {
            NotificationCenter.default.removeObserver(failObs)
            failedObserver = nil
        }
        player.pause()
        player.replaceCurrentItem(with: nil)
        #endif
        currentUrl = ""
        errorText = ""
        isBuffering = false
        isPlaying = false
    }

    func selectAudioTrack(_ track: TrackOption?) {
        #if canImport(MobileVLCKit)
        if let idx = track?.vlcTrackIndex {
            vlcPlayer.currentAudioTrackIndex = idx
        } else if let firstIdx = vlcPlayer.audioTrackIndexes.first(where: { (($0 as? NSNumber)?.int32Value ?? -1) >= 0 }) as? NSNumber {
            vlcPlayer.currentAudioTrackIndex = firstIdx.int32Value
        }
        refreshTrackLists()
        #else
        guard let item = player.currentItem else { return }
        let option = track?.option
        Task { @MainActor in
            if let group = try? await item.asset.loadMediaSelectionGroup(for: .audible) {
                item.select(option, in: group)
                await self.refreshTrackListsAsync(for: item)
            }
        }
        #endif
    }

    func selectSubtitleTrack(_ track: TrackOption?) {
        #if canImport(MobileVLCKit)
        vlcPlayer.currentVideoSubTitleIndex = track?.vlcTrackIndex ?? -1
        refreshTrackLists()
        #else
        guard let item = player.currentItem else { return }
        let option = track?.option
        Task { @MainActor in
            if let group = try? await item.asset.loadMediaSelectionGroup(for: .legible) {
                item.select(option, in: group)
                await self.refreshTrackListsAsync(for: item)
            }
        }
        #endif
    }

    func setQualityBitRate(_ bitRate: Double) {
        selectedQualityBitRate = bitRate
        #if !canImport(MobileVLCKit)
        player.currentItem?.preferredPeakBitRate = bitRate
        #endif
    }

    func startOrStopPip() {
        #if !canImport(MobileVLCKit)
        guard let pip = pipController else { return }
        if pip.isPictureInPictureActive {
            pip.stopPictureInPicture()
        } else if pip.isPictureInPicturePossible {
            pip.startPictureInPicture()
        }
        #endif
    }

    func setAutoPip(_ enabled: Bool) {
        #if !canImport(MobileVLCKit)
        pipController?.canStartPictureInPictureAutomaticallyFromInline = enabled
        #endif
    }

    func refreshTrackLists() {
        #if canImport(MobileVLCKit)
        let curAudio = vlcPlayer.currentAudioTrackIndex
        var aList: [TrackOption] = []
        for (offset, pair) in zip(vlcPlayer.audioTrackIndexes, vlcPlayer.audioTrackNames).enumerated() {
            let idx = (pair.0 as? NSNumber)?.int32Value ?? -1
            if idx < 0 { continue }
            let name = (pair.1 as? String) ?? "Audio \(offset + 1)"
            aList.append(TrackOption(
                id: "va_\(idx)_\(name)",
                displayTitle: name,
                subtitle: "Track \(idx)",
                option: nil,
                vlcTrackIndex: idx,
                isSelected: idx == curAudio
            ))
        }
        audioTracks = aList

        let curSub = vlcPlayer.currentVideoSubTitleIndex
        var sList: [TrackOption] = []
        for (offset, pair) in zip(vlcPlayer.videoSubTitlesIndexes, vlcPlayer.videoSubTitlesNames).enumerated() {
            let idx = (pair.0 as? NSNumber)?.int32Value ?? -1
            if idx < 0 { continue }
            let name = (pair.1 as? String) ?? "Subtitle \(offset + 1)"
            sList.append(TrackOption(
                id: "vs_\(idx)_\(name)",
                displayTitle: name,
                subtitle: "Track \(idx)",
                option: nil,
                vlcTrackIndex: idx,
                isSelected: idx == curSub
            ))
        }
        subtitleTracks = sList
        #else
        guard let itm = player.currentItem else {
            audioTracks = []
            subtitleTracks = []
            return
        }
        Task { @MainActor in
            await self.refreshTrackListsAsync(for: itm)
        }
        #endif
    }

    #if canImport(MobileVLCKit)
    func attachVlcDrawable(_ view: UIView, aspectMode: VideoAspectMode, size: CGSize) {
        attachedDrawableView = view
        currentAspectMode = aspectMode
        if size.width > 0 && size.height > 0 {
            currentContainerSize = size
        }
        if (vlcPlayer.drawable as? UIView) !== view {
            vlcPlayer.drawable = view
        }
        applyVlcAspectMode(aspectMode, containerSize: currentContainerSize)
        if pendingPlayWhenDrawableReady && activeVlcMedia != nil && !userPaused {
            pendingPlayWhenDrawableReady = false
            deferredPlayTask?.cancel()
            vlcPlayer.play()
        }
    }

    func updateVlcAspectMode(_ aspectMode: VideoAspectMode, size: CGSize) {
        let sizeChanged = size.width > 0 && size.height > 0 && size != currentContainerSize
        if aspectMode != currentAspectMode || sizeChanged {
            currentAspectMode = aspectMode
            if size.width > 0 && size.height > 0 {
                currentContainerSize = size
            }
            applyVlcAspectMode(aspectMode, containerSize: currentContainerSize)
        }
    }

    func detachVlcDrawable(_ view: UIView) {
        if attachedDrawableView === view {
            attachedDrawableView = nil
            vlcPlayer.drawable = nil
        }
    }

    private func applyVlcAspectMode(_ mode: VideoAspectMode, containerSize: CGSize) {
        vlcPlayer.videoAspectRatio = nil
        vlcPlayer.videoCropGeometry = nil
        if let p = aspectRatioCString { free(p); aspectRatioCString = nil }
        if let p = cropGeometryCString { free(p); cropGeometryCString = nil }
        let w = Int(containerSize.width.rounded())
        let h = Int(containerSize.height.rounded())
        guard w > 0 && h > 0 else { return }
        switch mode {
        case .fit:
            break
        case .fill:
            if let dup = strdup("\(w):\(h)") {
                aspectRatioCString = dup
                vlcPlayer.videoAspectRatio = dup
            }
        case .zoom:
            if let dup = strdup("\(w):\(h)") {
                cropGeometryCString = dup
                vlcPlayer.videoCropGeometry = dup
            }
        }
    }

    private func applyDefaultVlcTrackPreferences() {
        guard !defaultTracksApplied else { return }
        defaultTracksApplied = true
        if !currentSettingsSnapshot.preferredLanguage.isEmpty {
            let needle = currentSettingsSnapshot.preferredLanguage.lowercased()
            for pair in zip(vlcPlayer.audioTrackIndexes, vlcPlayer.audioTrackNames) {
                let idx = (pair.0 as? NSNumber)?.int32Value ?? -1
                let name = ((pair.1 as? String) ?? "").lowercased()
                if idx >= 0 && name.contains(needle) {
                    vlcPlayer.currentAudioTrackIndex = idx
                    break
                }
            }
        }
        if !currentSettingsSnapshot.subtitlesEnabled {
            vlcPlayer.currentVideoSubTitleIndex = -1
        } else if !currentSettingsSnapshot.subtitleLanguage.isEmpty {
            let needle = currentSettingsSnapshot.subtitleLanguage.lowercased()
            for pair in zip(vlcPlayer.videoSubTitlesIndexes, vlcPlayer.videoSubTitlesNames) {
                let idx = (pair.0 as? NSNumber)?.int32Value ?? -1
                let name = ((pair.1 as? String) ?? "").lowercased()
                if idx >= 0 && name.contains(needle) {
                    vlcPlayer.currentVideoSubTitleIndex = idx
                    break
                }
            }
        }
    }

    private func startStartupWatchdog(settings: AppSettings) {
        startupWatchdogTask?.cancel()
        let trackedMedia = activeVlcMedia
        startupWatchdogTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            guard !Task.isCancelled,
                  let self = self,
                  self.activeVlcMedia === trackedMedia,
                  !self.userPaused,
                  !self.isPlaying,
                  self.errorText.isEmpty else { return }

            if !self.triedAutoFallback && !self.fallbackUrl.isEmpty && self.fallbackUrl != self.currentUrl {
                let nextUrl = self.fallbackUrl
                self.load(urlString: nextUrl, fallback: self.currentUrl, isLive: self.isLive, startPositionMs: self.isLive ? 0 : self.positionMs, settings: settings, forceReload: true, isAutoFallbackAttempt: true)
                return
            }

            self.isBuffering = false
            let detail = LocalStreamProxy.shared.lastError(for: self.proxySessionId)
            self.errorText = detail.map { "Stream timed out: \($0)" } ?? "Stream timed out waiting for data. Try Retry or .ts/.m3u8."
        }
    }

    private func handleVlcStateChange() {
        guard let activeMedia = activeVlcMedia, vlcPlayer.media === activeMedia else { return }
        switch vlcPlayer.state {
        case .opening:
            if !isPlaying {
                isBuffering = true
            }
        case .buffering:
            // VLC emits .buffering continuously during healthy live playback — only show spinner if not playing
            if !isPlaying {
                isBuffering = true
            }
        case .playing:
            startupWatchdogTask?.cancel()
            isPlaying = true
            isBuffering = false
            errorText = ""
            applyVlcAspectMode(currentAspectMode, containerSize: currentContainerSize)
            applyDefaultVlcTrackPreferences()
            refreshTrackLists()
        case .paused:
            isPlaying = false
            isBuffering = false
        case .error:
            startupWatchdogTask?.cancel()
            let proxyErr = LocalStreamProxy.shared.lastError(for: proxySessionId)
            if !triedAutoFallback && !fallbackUrl.isEmpty && fallbackUrl != currentUrl {
                let nextUrl = fallbackUrl
                load(urlString: nextUrl, fallback: currentUrl, isLive: isLive, startPositionMs: isLive ? 0 : positionMs, settings: currentSettingsSnapshot, forceReload: true, isAutoFallbackAttempt: true)
                return
            }
            isPlaying = false
            isBuffering = false
            errorText = proxyErr.map { "Stream unreachable: \($0)" } ?? "Stream unreachable"
        case .ended:
            startupWatchdogTask?.cancel()
            let proxyErr = LocalStreamProxy.shared.lastError(for: proxySessionId)
            isPlaying = false
            isBuffering = false
            if isLive {
                if !triedAutoFallback && !fallbackUrl.isEmpty && fallbackUrl != currentUrl {
                    let nextUrl = fallbackUrl
                    load(urlString: nextUrl, fallback: currentUrl, isLive: isLive, startPositionMs: 0, settings: currentSettingsSnapshot, forceReload: true, isAutoFallbackAttempt: true)
                    return
                }
                errorText = proxyErr.map { "Stream ended: \($0)" } ?? "Stream ended by server"
            } else if let proxyErr = proxyErr {
                errorText = "Stream interrupted: \(proxyErr)"
            }
        case .stopped:
            if userPaused || currentUrl.isEmpty {
                isPlaying = false
                isBuffering = false
            }
        case .esAdded:
            applyDefaultVlcTrackPreferences()
            refreshTrackLists()
        @unknown default:
            break
        }
    }

    private func handleVlcTimeChange() {
        guard let activeMedia = activeVlcMedia, vlcPlayer.media === activeMedia else { return }
        let curMs = vlcPlayer.time.intValue
        if curMs > 0 && curMs != lastVlcTimeMs {
            lastVlcTimeMs = curMs
            if !isPlaying || isBuffering {
                startupWatchdogTask?.cancel()
                isPlaying = true
                isBuffering = false
                errorText = ""
            }
        }
        // Avoid triggering full SwiftUI re-renders every tick during Live TV
        if !isLive {
            let nextPos = Int64(max(0, curMs))
            if nextPos != positionMs { positionMs = nextPos }
            if let lenMs = vlcPlayer.media?.length.intValue, lenMs > 0 {
                let nextDur = Int64(lenMs)
                if nextDur != durationMs { durationMs = nextDur }
            }
            vlcProgressTick += 1
            if isPlaying && positionMs > 3_000 && vlcProgressTick % 20 == 0 {
                onProgressTick?(positionMs, durationMs)
            }
        }
    }
    #else
    func attachPipLayer(_ layer: AVPlayerLayer) {
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            canStartPip = false
            return
        }
        if pipController?.playerLayer !== layer {
            let pip = AVPictureInPictureController(playerLayer: layer)
            pip?.delegate = self
            pip?.canStartPictureInPictureAutomaticallyFromInline = true
            pipController = pip
            canStartPip = true
        }
    }

    private func observeTimeControlStatus() {
        timeControlObserver = player.observe(\.timeControlStatus, options: [.new, .initial]) { [weak self] pl, _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                switch pl.timeControlStatus {
                case .playing:
                    self.startupWatchdogTask?.cancel()
                    self.isPlaying = true
                    self.isBuffering = false
                    self.errorText = ""
                case .waitingToPlayAtSpecifiedRate:
                    self.isPlaying = false
                    self.isBuffering = self.errorText.isEmpty && !self.currentUrl.isEmpty
                case .paused:
                    self.isPlaying = false
                    self.isBuffering = false
                @unknown default:
                    break
                }
            }
        }
    }

    private func observeItemStatus(_ item: AVPlayerItem, startPositionMs: Int64, settings: AppSettings) {
        if let endObs = endObserver {
            NotificationCenter.default.removeObserver(endObs)
            endObserver = nil
        }
        if let failObs = failedObserver {
            NotificationCenter.default.removeObserver(failObs)
            failedObserver = nil
        }

        statusObserver = item.observe(\.status, options: [.new, .initial]) { [weak self] itm, _ in
            Task { @MainActor [weak self] in
                guard let self = self, self.player.currentItem === itm else { return }
                switch itm.status {
                case .readyToPlay:
                    self.isBuffering = false
                    self.errorText = ""
                    if !self.isLive {
                        let durSec = itm.duration.seconds
                        if durSec.isFinite && durSec > 0 {
                            self.durationMs = Int64(durSec * 1000)
                        }
                        if startPositionMs > 5_000 {
                            self.seek(toMs: startPositionMs)
                        }
                    }
                    Task { @MainActor [weak self] in
                        guard let self = self, self.player.currentItem === itm else { return }
                        await self.applyDefaultTrackPreferencesAsync(for: itm, settings: settings)
                        await self.refreshTrackListsAsync(for: itm)
                    }
                case .failed:
                    self.startupWatchdogTask?.cancel()
                    if !self.triedAutoFallback && !self.fallbackUrl.isEmpty && self.fallbackUrl != self.currentUrl {
                        let nextUrl = self.fallbackUrl
                        self.load(urlString: nextUrl, fallback: self.currentUrl, isLive: self.isLive, startPositionMs: self.isLive ? 0 : self.positionMs, settings: settings, forceReload: true, isAutoFallbackAttempt: true)
                        return
                    }
                    self.isBuffering = false
                    let isUnsupported = !OrderHelpers.isLikelyNativeAvPlayerFormat(self.currentUrl)
                    let baseMsg = itm.error?.localizedDescription ?? "Stream unreachable"
                    self.errorText = isUnsupported
                        ? "This format (.ts/.mkv/.avi) needs VLC/Infuse or .m3u8 HLS on iOS. (\(baseMsg))"
                        : "Stream unreachable: \(baseMsg)"
                case .unknown:
                    break
                @unknown default:
                    break
                }
            }
        }

        failedObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] note in
            let err = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? NSError
            let msg = err?.localizedDescription ?? "Playback failed"
            Task { @MainActor [weak self] in
                guard let self = self, self.player.currentItem === item else { return }
                self.startupWatchdogTask?.cancel()
                self.isBuffering = false
                self.errorText = "Stream interrupted: \(msg)"
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.startupWatchdogTask?.cancel()
                if self.isLive {
                    self.errorText = "Stream ended by server"
                } else {
                    self.isPlaying = false
                }
            }
        }
    }

    private func startStartupWatchdog(for item: AVPlayerItem, settings: AppSettings) {
        startupWatchdogTask?.cancel()
        startupWatchdogTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            guard !Task.isCancelled,
                  let self = self,
                  self.player.currentItem === item,
                  !self.userPaused,
                  self.player.timeControlStatus != .playing,
                  self.errorText.isEmpty else { return }

            if !self.triedAutoFallback && !self.fallbackUrl.isEmpty && self.fallbackUrl != self.currentUrl {
                let nextUrl = self.fallbackUrl
                self.load(urlString: nextUrl, fallback: self.currentUrl, isLive: self.isLive, startPositionMs: self.isLive ? 0 : self.positionMs, settings: settings, forceReload: true, isAutoFallbackAttempt: true)
                return
            }

            self.isBuffering = false
            let logEvent = item.errorLog()?.events.last
            if let evt = logEvent {
                let comment = evt.errorComment ?? "HTTP \(evt.errorStatusCode)"
                self.errorText = "Stream timed out (\(evt.errorStatusCode)): \(comment)"
            } else if !OrderHelpers.isLikelyNativeAvPlayerFormat(self.currentUrl) {
                self.errorText = "This format (.ts/.mkv/.avi) needs VLC/Infuse or .m3u8 HLS on iOS."
            } else {
                let reason = self.player.reasonForWaitingToPlay?.rawValue ?? "no data"
                self.errorText = "Stream timed out waiting to play (\(reason)). Try Retry, .ts/.m3u8, or VLC."
            }
        }
    }

    private func applyDefaultTrackPreferencesAsync(for item: AVPlayerItem, settings: AppSettings) async {
        if !settings.preferredLanguage.isEmpty,
           let group = try? await item.asset.loadMediaSelectionGroup(for: .audible) {
            let matching = AVMediaSelectionGroup.mediaSelectionOptions(from: group.options, with: Locale(identifier: settings.preferredLanguage))
            if let first = matching.first {
                item.select(first, in: group)
            }
        }
        if let subGroup = try? await item.asset.loadMediaSelectionGroup(for: .legible) {
            if settings.subtitlesEnabled {
                if !settings.subtitleLanguage.isEmpty {
                    let matching = AVMediaSelectionGroup.mediaSelectionOptions(from: subGroup.options, with: Locale(identifier: settings.subtitleLanguage))
                    if let first = matching.first { item.select(first, in: subGroup) }
                } else if let first = subGroup.options.first {
                    item.select(first, in: subGroup)
                }
            } else {
                item.select(nil, in: subGroup)
            }
        }
    }

    private func refreshTrackListsAsync(for itm: AVPlayerItem) async {
        if let audioGroup = try? await itm.asset.loadMediaSelectionGroup(for: .audible) {
            let selected = itm.currentMediaSelection.selectedMediaOption(in: audioGroup)
            audioTracks = audioGroup.options.enumerated().map { idx, opt in
                let lang = opt.extendedLanguageTag ?? opt.locale?.identifier ?? ""
                return TrackOption(
                    id: "a_\(idx)_\(opt.displayName)",
                    displayTitle: opt.displayName,
                    subtitle: lang.uppercased(),
                    option: opt,
                    vlcTrackIndex: nil,
                    isSelected: opt == selected
                )
            }
        }
        if let subGroup = try? await itm.asset.loadMediaSelectionGroup(for: .legible) {
            let selected = itm.currentMediaSelection.selectedMediaOption(in: subGroup)
            subtitleTracks = subGroup.options.enumerated().map { idx, opt in
                let lang = opt.extendedLanguageTag ?? opt.locale?.identifier ?? ""
                return TrackOption(
                    id: "s_\(idx)_\(opt.displayName)",
                    displayTitle: opt.displayName,
                    subtitle: lang.uppercased(),
                    option: opt,
                    vlcTrackIndex: nil,
                    isSelected: opt == selected
                )
            }
        }
    }

    private func installTimeObserver() {
        let interval = CMTime(seconds: 1.0, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                if !self.isLive {
                    let sec = time.seconds
                    if sec.isFinite && sec >= 0 {
                        let nextPos = Int64(sec * 1000)
                        if nextPos != self.positionMs { self.positionMs = nextPos }
                    }
                    if let durSec = self.player.currentItem?.duration.seconds, durSec.isFinite && durSec > 0 {
                        let nextDur = Int64(durSec * 1000)
                        if nextDur != self.durationMs { self.durationMs = nextDur }
                    }
                    self.tickCount += 1
                    if self.isPlaying && self.positionMs > 3_000 && self.tickCount % 15 == 0 {
                        self.onProgressTick?(self.positionMs, self.durationMs)
                    }
                }
            }
        }
    }
    #endif
}

#if canImport(MobileVLCKit)
extension AvPlayerEngine: VLCMediaPlayerDelegate {
    nonisolated func mediaPlayerStateChanged(_ aNotification: Notification) {
        Task { @MainActor [weak self] in
            self?.handleVlcStateChange()
        }
    }

    nonisolated func mediaPlayerTimeChanged(_ aNotification: Notification) {
        Task { @MainActor [weak self] in
            self?.handleVlcTimeChange()
        }
    }
}

struct AvPlayerSurfaceView: UIViewRepresentable {
    let engine: AvPlayerEngine
    let aspectMode: VideoAspectMode

    func makeUIView(context: Context) -> VlcContainerUIView {
        let view = VlcContainerUIView()
        view.backgroundColor = .black
        view.clipsToBounds = true
        view.onLayout = { [weak engine] size in
            engine?.updateVlcAspectMode(aspectMode, size: size)
        }
        view.onDetach = { [weak engine] v in
            engine?.detachVlcDrawable(v)
        }
        engine.attachVlcDrawable(view, aspectMode: aspectMode, size: view.bounds.size)
        return view
    }

    func updateUIView(_ uiView: VlcContainerUIView, context: Context) {
        uiView.onLayout = { [weak engine] size in
            engine?.updateVlcAspectMode(aspectMode, size: size)
        }
        if engine.attachedDrawableView !== uiView {
            engine.attachVlcDrawable(uiView, aspectMode: aspectMode, size: uiView.bounds.size)
        } else {
            engine.updateVlcAspectMode(aspectMode, size: uiView.bounds.size)
        }
    }

    static func dismantleUIView(_ uiView: VlcContainerUIView, coordinator: ()) {
        uiView.onLayout = nil
        let detach = uiView.onDetach
        uiView.onDetach = nil
        detach?(uiView)
    }
}

final class VlcContainerUIView: UIView {
    var onLayout: ((CGSize) -> Void)?
    var onDetach: ((UIView) -> Void)?
    private var lastSize: CGSize = .zero

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != lastSize && bounds.size.width > 0 && bounds.size.height > 0 {
            lastSize = bounds.size
            onLayout?(bounds.size)
        }
    }
}
#else
extension AvPlayerEngine: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in self.isInPip = true }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in self.isInPip = false }
    }
}

struct AvPlayerSurfaceView: UIViewRepresentable {
    let engine: AvPlayerEngine
    let aspectMode: VideoAspectMode

    func makeUIView(context: Context) -> PlayerContainerUIView {
        let view = PlayerContainerUIView()
        view.playerLayer.player = engine.player
        view.playerLayer.videoGravity = aspectMode.gravity
        view.backgroundColor = .black
        DispatchQueue.main.async {
            engine.attachPipLayer(view.playerLayer)
        }
        return view
    }

    func updateUIView(_ uiView: PlayerContainerUIView, context: Context) {
        if uiView.playerLayer.player !== engine.player {
            uiView.playerLayer.player = engine.player
            DispatchQueue.main.async {
                engine.attachPipLayer(uiView.playerLayer)
            }
        }
        if uiView.playerLayer.videoGravity != aspectMode.gravity {
            uiView.playerLayer.videoGravity = aspectMode.gravity
        }
    }
}

final class PlayerContainerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}
#endif

/// Native AirPlay route picker button styled in Obsidian & Gold.
struct AirPlayRouteButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = UIColor(red: 1.0, green: 0.91, blue: 0.62, alpha: 1.0)
        picker.activeTintColor = UIColor(red: 0.85, green: 0.70, blue: 0.23, alpha: 1.0)
        picker.prioritizesVideoDevices = true
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

/// Hidden MPVolumeView bridge for smooth right-side vertical swipe volume control on iOS.
final class SystemVolumeController {
    private let volumeView = MPVolumeView(frame: CGRect(x: -2000, y: -2000, width: 1, height: 1))

    init() {
        volumeView.isHidden = true
    }

    var currentVolume: Float {
        AVAudioSession.sharedInstance().outputVolume
    }

    func setVolume(_ value: Float) {
        let clamped = max(0, min(1, value))
        if let slider = volumeView.subviews.first(where: { $0 is UISlider }) as? UISlider {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) {
                slider.value = clamped
            }
        }
    }

    func installIfNeeded() {
        guard let window = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .flatMap({ $0.windows })
            .first(where: { $0.isKeyWindow }) else { return }
        if volumeView.superview == nil {
            window.addSubview(volumeView)
        }
    }
}
