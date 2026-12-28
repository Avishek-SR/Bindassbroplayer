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

/// Hybrid streaming engine combining native AVPlayer (hardware HLS/MP4, native PiP, AirPlay)
/// and MobileVLCKit (instant `.ts` live streams, `.mkv`, `.avi`, `.flv`, `rtmp://`, `rtsp://`,
/// and automatic in-app fallback) backed by LocalStreamProxy (`127.0.0.1`) for Android-parity
/// HTTP headers, per-session redirect cookies, and self-signed TLS.
@MainActor
final class AvPlayerEngine: NSObject, ObservableObject {
    nonisolated(unsafe) let player = AVPlayer()
    #if canImport(MobileVLCKit)
    nonisolated(unsafe) let vlcPlayer = VLCMediaPlayer()
    nonisolated(unsafe) private var aspectRatioCString: UnsafeMutablePointer<CChar>?
    nonisolated(unsafe) private var cropGeometryCString: UnsafeMutablePointer<CChar>?
    private var activeVlcMedia: VLCMedia?
    private var currentContainerSize: CGSize = .zero
    private var lastVlcTimeMs: Int32 = -1
    private var lastVlcTimeAdvance = Date.distantPast
    private var vlcProgressTick = 0
    private var vlcDefaultTracksApplied = false
    private var vlcStallCheckTask: Task<Void, Never>?
    #endif

    @Published var isBuffering: Bool = false
    @Published var isPlaying: Bool = false
    @Published var isUsingVlc: Bool = false
    @Published var errorText: String = ""
    @Published var positionMs: Int64 = 0
    @Published var durationMs: Int64 = 0
    @Published var currentUrl: String = ""
    @Published var fallbackUrl: String = ""
    @Published var isLive: Bool = true
    @Published var audioTracks: [TrackOption] = []
    @Published var subtitleTracks: [TrackOption] = []
    @Published var selectedQualityBitRate: Double = 0
    @Published var canStartPip: Bool = AVPictureInPictureController.isPictureInPictureSupported()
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
        if isUsingVlc { return activeVlcMedia != nil }
        #endif
        return player.currentItem != nil
    }

    private var loadGeneration: Int = 0
    private var currentSettingsSnapshot: AppSettings = AppSettings()
    private var currentAspectMode: VideoAspectMode = .fit
    private var hasPlayedCurrentItem = false
    private var retriedCurrentAttempt = false
    private var triedVlcForCurrentUrl = false
    private var triedDirectBypass = false
    private var triedCleanVlcUa = false
    private var triedAlternateUrl = false
    private var liveAutoRetries = 0
    private var didRebindVideoForItem = false
    private var attemptErrors: [String] = []
    private var retryResetTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var videoRebindTask: Task<Void, Never>?
    private var startupWatchdogTask: Task<Void, Never>?
    nonisolated(unsafe) private var proxySessionId: String = ""
    nonisolated(unsafe) private var timeObserver: Any?
    private var statusObserver: NSKeyValueObservation?
    private var timeControlObserver: NSKeyValueObservation?
    nonisolated(unsafe) private var endObserver: NSObjectProtocol?
    nonisolated(unsafe) private var failedObserver: NSObjectProtocol?
    private var pipController: AVPictureInPictureController?
    private weak var attachedContainer: PlayerContainerUIView?
    private var onProgressTick: ((Int64, Int64) -> Void)?
    private var tickCount = 0
    private var userPaused = false
    private static var screenLockOwners: Set<ObjectIdentifier> = []

    private static func releaseScreenLock(_ id: ObjectIdentifier) {
        screenLockOwners.remove(id)
        UIApplication.shared.isIdleTimerDisabled = !screenLockOwners.isEmpty
    }

    private func syncScreenLock() {
        let shouldKeepAwake = !userPaused && errorText.isEmpty && !currentUrl.isEmpty && (isPlaying || isBuffering)
        let id = ObjectIdentifier(self)
        if shouldKeepAwake {
            Self.screenLockOwners.insert(id)
        } else {
            Self.screenLockOwners.remove(id)
        }
        UIApplication.shared.isIdleTimerDisabled = !Self.screenLockOwners.isEmpty
    }

    override init() {
        super.init()
        player.automaticallyWaitsToMinimizeStalling = true
        player.allowsExternalPlayback = true
        installTimeObserver()
        observeTimeControlStatus()
        #if canImport(MobileVLCKit)
        vlcPlayer.delegate = self
        #endif
    }

    deinit {
        let lockId = ObjectIdentifier(self)
        Task { @MainActor in
            AvPlayerEngine.releaseScreenLock(lockId)
        }
        if !proxySessionId.isEmpty {
            LocalStreamProxy.shared.cancelSession(proxySessionId)
        }
        #if canImport(MobileVLCKit)
        vlcPlayer.delegate = nil
        vlcPlayer.drawable = nil
        vlcPlayer.stop()
        if let p = aspectRatioCString { free(p) }
        if let p = cropGeometryCString { free(p) }
        #endif
        if let obs = timeObserver {
            player.removeTimeObserver(obs)
        }
        if let endObs = endObserver {
            NotificationCenter.default.removeObserver(endObs)
        }
        if let failObs = failedObserver {
            NotificationCenter.default.removeObserver(failObs)
        }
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
        forceReload: Bool = false
    ) {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, URL(string: trimmed) != nil else {
            errorText = "Invalid stream URL"
            isBuffering = false
            syncScreenLock()
            return
        }

        if !forceReload && currentUrl == trimmed && hasActiveItem && errorText.isEmpty {
            userPaused = false
            play()
            return
        }

        // Reset escalation state for fresh user-initiated load
        retriedCurrentAttempt = false
        triedVlcForCurrentUrl = false
        triedDirectBypass = false
        triedCleanVlcUa = false
        triedAlternateUrl = false
        liveAutoRetries = 0
        attemptErrors = []
        currentSettingsSnapshot = settings

        #if canImport(MobileVLCKit)
        let preferVlc = OrderHelpers.shouldPreferVlcEngine(for: trimmed)
        #else
        let preferVlc = false
        #endif

        startAttempt(
            urlString: trimmed,
            fallback: fallback,
            isLive: isLive,
            startPositionMs: startPositionMs,
            settings: settings,
            useVlc: preferVlc,
            bypassProxy: false,
            forceCleanVlcUa: false
        )
    }

    private func startAttempt(
        urlString: String,
        fallback: String,
        isLive: Bool,
        startPositionMs: Int64,
        settings: AppSettings,
        useVlc: Bool,
        bypassProxy: Bool,
        forceCleanVlcUa: Bool
    ) {
        guard let url = URL(string: urlString) else { return }

        loadGeneration += 1
        let gen = loadGeneration

        startupWatchdogTask?.cancel()
        reconnectTask?.cancel()
        retryResetTask?.cancel()
        videoRebindTask?.cancel()
        #if canImport(MobileVLCKit)
        vlcStallCheckTask?.cancel()
        #endif

        didRebindVideoForItem = false
        hasPlayedCurrentItem = false
        userPaused = false
        currentSettingsSnapshot = settings
        self.isLive = isLive
        self.currentUrl = urlString
        self.fallbackUrl = fallback
        self.errorText = ""
        self.isBuffering = true
        self.isPlaying = false
        self.audioTracks = []
        self.subtitleTracks = []
        self.positionMs = startPositionMs
        self.durationMs = 0

        // Cancel prior proxy sockets BEFORE tearing down player so blocked libVLC/AVPlayer recv() unblocks immediately
        if !proxySessionId.isEmpty {
            LocalStreamProxy.shared.cancelSession(proxySessionId)
        }
        proxySessionId = UUID().uuidString

        // Stop previous active player cleanly
        teardownBothEnginesForSwitch()

        #if canImport(MobileVLCKit)
        if useVlc {
            triedVlcForCurrentUrl = true
            isUsingVlc = true
            canStartPip = false
            attachedContainer?.setActiveBackend(vlc: true)
            if let container = attachedContainer {
                if (vlcPlayer.drawable as? UIView) !== container.vlcView {
                    vlcPlayer.drawable = container.vlcView
                }
                applyVlcAspectMode(currentAspectMode, containerSize: currentContainerSize)
            }

            let effectiveUrl: URL
            if url.isFileURL || bypassProxy {
                effectiveUrl = url
            } else {
                // seg=0: MobileVLCKit consumes raw MPEG-TS/MKV/AVI/HLS directly without TsToHls segmentation delay
                effectiveUrl = LocalStreamProxy.shared.proxiedUrl(
                    for: url,
                    settings: settings,
                    sessionId: proxySessionId,
                    isLive: isLive,
                    segmentTsForAvPlayer: false,
                    forceCleanVlcUa: forceCleanVlcUa
                )
            }

            lastVlcTimeMs = -1
            lastVlcTimeAdvance = Date()
            vlcProgressTick = 0
            vlcDefaultTracksApplied = false

            let media = VLCMedia(url: effectiveUrl)
            if !url.isFileURL {
                let headers = NetworkClient.buildStreamHeaders(settings: settings, forceCleanVlcUa: forceCleanVlcUa)
                if let ua = headers["User-Agent"] {
                    media.addOption(":http-user-agent=\(ua)")
                }
                if let ref = headers["Referer"], !ref.isEmpty {
                    media.addOption(":http-referrer=\(ref)")
                }
                // Low-latency caching for instant zapping + hardware VideoToolbox decoding
                media.addOption(isLive ? ":network-caching=700" : ":network-caching=1200")
                if isLive {
                    media.addOption(":live-caching=700")
                    media.addOption(":clock-jitter=0")
                } else {
                    media.addOption(":file-caching=1000")
                }
            } else {
                media.addOption(":file-caching=1000")
            }
            media.addOption(":avcodec-hw=any")
            if !isLive && startPositionMs > 5_000 {
                let sec = Double(startPositionMs) / 1000.0
                media.addOption(String(format: ":start-time=%.1f", sec))
            }

            activeVlcMedia = media
            vlcPlayer.media = media
            vlcPlayer.play()
            syncScreenLock()
            startStartupWatchdog(generation: gen, settings: settings, bypassProxy: bypassProxy, forceCleanVlcUa: forceCleanVlcUa)
            return
        }
        #endif

        // Native AVPlayer path (HLS .m3u8, .mp4, .m4v, .mov, or fallback when MobileVLCKit is not present)
        isUsingVlc = false
        canStartPip = AVPictureInPictureController.isPictureInPictureSupported()
        attachedContainer?.setActiveBackend(vlc: false)
        if let layer = attachedContainer?.avLayer {
            if layer.player !== player { layer.player = player }
            attachPipLayer(layer)
        }

        let asset: AVURLAsset
        if url.isFileURL {
            asset = AVURLAsset(url: url)
        } else if bypassProxy {
            let headers = NetworkClient.buildStreamHeaders(settings: settings, forceCleanVlcUa: forceCleanVlcUa)
            asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        } else {
            let effectiveUrl = LocalStreamProxy.shared.proxiedUrl(
                for: url,
                settings: settings,
                sessionId: proxySessionId,
                isLive: isLive,
                segmentTsForAvPlayer: true,
                forceCleanVlcUa: forceCleanVlcUa
            )
            if effectiveUrl == url {
                let headers = NetworkClient.buildStreamHeaders(settings: settings, forceCleanVlcUa: forceCleanVlcUa)
                asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
            } else {
                asset = AVURLAsset(url: effectiveUrl)
            }
        }

        let item = AVPlayerItem(asset: asset)
        item.preferredPeakBitRate = selectedQualityBitRate
        if isLive {
            item.preferredForwardBufferDuration = 2.0
            item.canUseNetworkResourcesForLiveStreamingWhilePaused = false
        } else {
            item.preferredForwardBufferDuration = 8.0
        }

        player.automaticallyWaitsToMinimizeStalling = true
        observeItemStatus(item, generation: gen, startPositionMs: startPositionMs, settings: settings, bypassProxy: bypassProxy, forceCleanVlcUa: forceCleanVlcUa)
        player.replaceCurrentItem(with: item)
        player.play()
        syncScreenLock()
        startStartupWatchdog(generation: gen, settings: settings, bypassProxy: bypassProxy, forceCleanVlcUa: forceCleanVlcUa)
    }

    private func teardownBothEnginesForSwitch() {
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
        #if canImport(MobileVLCKit)
        activeVlcMedia = nil
        if vlcPlayer.media != nil || vlcPlayer.isPlaying {
            vlcPlayer.stop()
            vlcPlayer.media = nil
        }
        #endif
    }

    func prepareForChannelSwitch() {
        loadGeneration += 1
        startupWatchdogTask?.cancel()
        reconnectTask?.cancel()
        retryResetTask?.cancel()
        videoRebindTask?.cancel()
        #if canImport(MobileVLCKit)
        vlcStallCheckTask?.cancel()
        #endif
        didRebindVideoForItem = false
        if !proxySessionId.isEmpty {
            LocalStreamProxy.shared.cancelSession(proxySessionId)
            proxySessionId = ""
        }
        teardownBothEnginesForSwitch()
        errorText = ""
        isBuffering = true
        isPlaying = false
        syncScreenLock()
    }

    func togglePlayPause() {
        #if canImport(MobileVLCKit)
        if isUsingVlc {
            if vlcPlayer.isPlaying {
                userPaused = true
                startupWatchdogTask?.cancel()
                reconnectTask?.cancel()
                vlcPlayer.pause()
                isPlaying = false
                isBuffering = false
            } else {
                userPaused = false
                vlcPlayer.play()
            }
            syncScreenLock()
            return
        }
        #endif
        if player.timeControlStatus == .playing || player.rate > 0 {
            userPaused = true
            startupWatchdogTask?.cancel()
            reconnectTask?.cancel()
            player.pause()
        } else {
            userPaused = false
            player.play()
        }
        syncScreenLock()
    }

    func play() {
        userPaused = false
        #if canImport(MobileVLCKit)
        if isUsingVlc {
            if activeVlcMedia != nil && !vlcPlayer.isPlaying {
                vlcPlayer.play()
            }
            syncScreenLock()
            return
        }
        #endif
        player.play()
        syncScreenLock()
    }

    func pause() {
        userPaused = true
        startupWatchdogTask?.cancel()
        reconnectTask?.cancel()
        #if canImport(MobileVLCKit)
        if isUsingVlc {
            vlcPlayer.pause()
            isPlaying = false
            isBuffering = false
            syncScreenLock()
            return
        }
        #endif
        player.pause()
        syncScreenLock()
    }

    func seek(toMs targetMs: Int64) {
        let clamped = max(0, targetMs)
        #if canImport(MobileVLCKit)
        if isUsingVlc {
            let safeMs = Int32(min(clamped, Int64(Int32.max)))
            vlcPlayer.time = VLCTime(int: safeMs)
            positionMs = clamped
            return
        }
        #endif
        let cm = CMTime(seconds: Double(clamped) / 1000.0, preferredTimescale: 600)
        let tol = CMTime(seconds: 0.5, preferredTimescale: 600)
        player.seek(to: cm, toleranceBefore: tol, toleranceAfter: tol)
        positionMs = clamped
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
        load(urlString: next, fallback: old, isLive: isLive, startPositionMs: isLive ? 0 : positionMs, settings: settings, forceReload: true)
    }

    func stopAndClear() {
        loadGeneration += 1
        startupWatchdogTask?.cancel()
        reconnectTask?.cancel()
        retryResetTask?.cancel()
        videoRebindTask?.cancel()
        #if canImport(MobileVLCKit)
        vlcStallCheckTask?.cancel()
        #endif
        didRebindVideoForItem = false
        userPaused = false
        if !proxySessionId.isEmpty {
            LocalStreamProxy.shared.cancelSession(proxySessionId)
            proxySessionId = ""
        }
        teardownBothEnginesForSwitch()
        currentUrl = ""
        errorText = ""
        isBuffering = false
        isPlaying = false
        syncScreenLock()
    }

    func selectAudioTrack(_ track: TrackOption?) {
        #if canImport(MobileVLCKit)
        if isUsingVlc {
            if let idx = track?.vlcTrackIndex {
                vlcPlayer.currentAudioTrackIndex = idx
            } else if let firstIdx = vlcPlayer.audioTrackIndexes.first(where: { (($0 as? NSNumber)?.int32Value ?? -1) >= 0 }) as? NSNumber {
                vlcPlayer.currentAudioTrackIndex = firstIdx.int32Value
            }
            refreshTrackLists()
            return
        }
        #endif
        guard let item = player.currentItem else { return }
        let option = track?.option
        Task { @MainActor in
            if let group = try? await item.asset.loadMediaSelectionGroup(for: .audible) {
                item.select(option, in: group)
                await self.refreshTrackListsAsync(for: item)
            }
        }
    }

    func selectSubtitleTrack(_ track: TrackOption?) {
        #if canImport(MobileVLCKit)
        if isUsingVlc {
            vlcPlayer.currentVideoSubTitleIndex = track?.vlcTrackIndex ?? -1
            refreshTrackLists()
            return
        }
        #endif
        guard let item = player.currentItem else { return }
        let option = track?.option
        Task { @MainActor in
            if let group = try? await item.asset.loadMediaSelectionGroup(for: .legible) {
                item.select(option, in: group)
                await self.refreshTrackListsAsync(for: item)
            }
        }
    }

    func setQualityBitRate(_ bitRate: Double) {
        selectedQualityBitRate = bitRate
        if !isUsingVlc {
            player.currentItem?.preferredPeakBitRate = bitRate
        }
    }

    func attachSurfaceContainer(_ container: PlayerContainerUIView, aspectMode: VideoAspectMode, size: CGSize) {
        if let prev = attachedContainer, prev !== container {
            prev.avLayer.player = nil
            #if canImport(MobileVLCKit)
            if (vlcPlayer.drawable as? UIView) === prev.vlcView {
                vlcPlayer.drawable = nil
            }
            #endif
        }
        attachedContainer = container
        currentAspectMode = aspectMode
        if size.width > 0 && size.height > 0 {
            #if canImport(MobileVLCKit)
            currentContainerSize = size
            #endif
        }

        container.setActiveBackend(vlc: isUsingVlc)
        if container.avLayer.player !== player {
            container.avLayer.player = player
        }
        if container.avLayer.videoGravity != aspectMode.gravity {
            container.avLayer.videoGravity = aspectMode.gravity
        }
        attachPipLayer(container.avLayer)

        #if canImport(MobileVLCKit)
        if (vlcPlayer.drawable as? UIView) !== container.vlcView {
            vlcPlayer.drawable = container.vlcView
        }
        applyVlcAspectMode(aspectMode, containerSize: currentContainerSize)
        #endif
    }

    func updateAspectAndSize(_ aspectMode: VideoAspectMode, size: CGSize) {
        currentAspectMode = aspectMode
        attachedContainer?.avLayer.videoGravity = aspectMode.gravity
        #if canImport(MobileVLCKit)
        if size.width > 0 && size.height > 0 {
            currentContainerSize = size
        }
        if isUsingVlc {
            applyVlcAspectMode(aspectMode, containerSize: currentContainerSize)
        }
        #endif
    }

    func detachSurfaceContainer(_ container: PlayerContainerUIView) {
        if attachedContainer === container {
            container.avLayer.player = nil
            #if canImport(MobileVLCKit)
            if (vlcPlayer.drawable as? UIView) === container.vlcView {
                vlcPlayer.drawable = nil
            }
            #endif
            attachedContainer = nil
        }
    }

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
        }
        canStartPip = !isUsingVlc
    }

    func startOrStopPip() {
        guard !isUsingVlc, let pip = pipController else { return }
        if pip.isPictureInPictureActive {
            pip.stopPictureInPicture()
        } else if pip.isPictureInPicturePossible {
            pip.startPictureInPicture()
        }
    }

    func setAutoPip(_ enabled: Bool) {
        pipController?.canStartPictureInPictureAutomaticallyFromInline = enabled
    }

    func refreshTrackLists() {
        #if canImport(MobileVLCKit)
        if isUsingVlc {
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
            return
        }
        #endif

        guard let itm = player.currentItem else {
            audioTracks = []
            subtitleTracks = []
            return
        }
        Task { @MainActor in
            await self.refreshTrackListsAsync(for: itm)
        }
    }

    // MARK: - Recovery & Diagnostics

    private func diagnosticMessage(for item: AVPlayerItem?, base: String) -> String {
        if let proxyErr = LocalStreamProxy.shared.lastError(for: proxySessionId), !proxyErr.isEmpty {
            return "\(base): \(proxyErr)"
        }
        if let evt = item?.errorLog()?.events.last {
            let comment = evt.errorComment ?? "HTTP \(evt.errorStatusCode)"
            return "\(base) (\(evt.errorStatusCode)): \(comment)"
        }
        if let diag = LocalStreamProxy.shared.lastDiag(for: proxySessionId), !diag.isEmpty {
            return "\(base) [\(diag)]"
        }
        return base
    }

    private func attemptTag(url: String, bypassProxy: Bool, forceCleanVlcUa: Bool) -> String {
        let pathExt = (URLComponents(string: url)?.path as NSString?)?.pathExtension.uppercased() ?? ""
        let ext = pathExt.isEmpty ? "STREAM" : pathExt
        let engine = isUsingVlc ? "VLC" : "AV"
        if bypassProxy { return "\(ext) (Direct)" }
        if forceCleanVlcUa { return "\(ext) (\(engine)/UA)" }
        return "\(ext) (\(engine))"
    }

    private func escalateFailure(
        reason: String,
        settings: AppSettings,
        bypassProxy: Bool,
        forceCleanVlcUa: Bool,
        fromWatchdog: Bool
    ) {
        guard !userPaused else { return }
        let tag = attemptTag(url: currentUrl, bypassProxy: bypassProxy, forceCleanVlcUa: forceCleanVlcUa)
        let entry = "\(tag): \(reason)"
        if attemptErrors.last != entry {
            attemptErrors.append(entry)
        }

        let gen = loadGeneration
        let resumePos = isLive ? 0 : positionMs
        let isEmptyOrTransient = reason.contains("empty body")
            || reason.contains("0 playable segments")
            || reason.contains("Could not connect")
            || reason.contains("connection was lost")
            || reason.contains("-12312")

        // 1) Fast single retry after short 1-connection cooldown when transient / empty body / 0-segment warmup occurs
        if !fromWatchdog && !retriedCurrentAttempt && isEmptyOrTransient {
            retriedCurrentAttempt = true
            isBuffering = true
            LocalStreamProxy.shared.cancelSession(proxySessionId)
            teardownBothEnginesForSwitch()
            reconnectTask?.cancel()
            reconnectTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 650_000_000)
                guard !Task.isCancelled, let self = self, self.loadGeneration == gen, !self.userPaused else { return }
                self.startAttempt(
                    urlString: self.currentUrl,
                    fallback: self.fallbackUrl,
                    isLive: self.isLive,
                    startPositionMs: resumePos,
                    settings: settings,
                    useVlc: self.isUsingVlc,
                    bypassProxy: bypassProxy,
                    forceCleanVlcUa: forceCleanVlcUa
                )
            }
            return
        }

        // 2) If AVPlayer failed/stalled on .m3u8/.mp4, switch in-app to MobileVLCKit on the same URL
        #if canImport(MobileVLCKit)
        if !isUsingVlc && !triedVlcForCurrentUrl {
            triedVlcForCurrentUrl = true
            isBuffering = true
            LocalStreamProxy.shared.cancelSession(proxySessionId)
            teardownBothEnginesForSwitch()
            reconnectTask?.cancel()
            reconnectTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 350_000_000)
                guard !Task.isCancelled, let self = self, self.loadGeneration == gen, !self.userPaused else { return }
                self.startAttempt(
                    urlString: self.currentUrl,
                    fallback: self.fallbackUrl,
                    isLive: self.isLive,
                    startPositionMs: resumePos,
                    settings: settings,
                    useVlc: true,
                    bypassProxy: false,
                    forceCleanVlcUa: forceCleanVlcUa
                )
            }
            return
        }
        #endif

        // 3) Try direct AVPlayer bypass on AVPlayer-compatible URLs if proxy failed
        if !triedDirectBypass && !currentUrl.hasPrefix("file://") && OrderHelpers.isLikelyNativeAvPlayerFormat(currentUrl) {
            triedDirectBypass = true
            isBuffering = true
            LocalStreamProxy.shared.cancelSession(proxySessionId)
            teardownBothEnginesForSwitch()
            reconnectTask?.cancel()
            reconnectTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard !Task.isCancelled, let self = self, self.loadGeneration == gen, !self.userPaused else { return }
                self.startAttempt(
                    urlString: self.currentUrl,
                    fallback: self.fallbackUrl,
                    isLive: self.isLive,
                    startPositionMs: resumePos,
                    settings: settings,
                    useVlc: false,
                    bypassProxy: true,
                    forceCleanVlcUa: forceCleanVlcUa
                )
            }
            return
        }

        // 4) If panel returned 401/403/406/HTML with OTT headers, retry once with clean VLC UA
        let maybeHeaderRejected = reason.contains("403") || reason.contains("401") || reason.contains("406") || reason.contains("HTML") || reason.contains("empty body")
        if !triedCleanVlcUa && !forceCleanVlcUa && settings.useOttHeaders && !currentUrl.hasPrefix("file://") && maybeHeaderRejected {
            triedCleanVlcUa = true
            isBuffering = true
            LocalStreamProxy.shared.cancelSession(proxySessionId)
            teardownBothEnginesForSwitch()
            reconnectTask?.cancel()
            reconnectTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 450_000_000)
                guard !Task.isCancelled, let self = self, self.loadGeneration == gen, !self.userPaused else { return }
                #if canImport(MobileVLCKit)
                let preferVlc = OrderHelpers.shouldPreferVlcEngine(for: self.currentUrl)
                #else
                let preferVlc = false
                #endif
                self.startAttempt(
                    urlString: self.currentUrl,
                    fallback: self.fallbackUrl,
                    isLive: self.isLive,
                    startPositionMs: resumePos,
                    settings: settings,
                    useVlc: preferVlc,
                    bypassProxy: false,
                    forceCleanVlcUa: true
                )
            }
            return
        }

        // 5) Switch to alternate format (.ts <-> .m3u8 or Catchup timeshift.php) after 500ms 1-conn cooldown
        if !triedAlternateUrl && !fallbackUrl.isEmpty && fallbackUrl != currentUrl {
            triedAlternateUrl = true
            retriedCurrentAttempt = false
            triedVlcForCurrentUrl = false
            triedDirectBypass = false
            triedCleanVlcUa = false
            let nextUrl = fallbackUrl
            let oldUrl = currentUrl
            isBuffering = true
            LocalStreamProxy.shared.cancelSession(proxySessionId)
            teardownBothEnginesForSwitch()
            reconnectTask?.cancel()
            reconnectTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard !Task.isCancelled, let self = self, self.loadGeneration == gen, !self.userPaused else { return }
                #if canImport(MobileVLCKit)
                let preferVlc = OrderHelpers.shouldPreferVlcEngine(for: nextUrl)
                #else
                let preferVlc = false
                #endif
                self.startAttempt(
                    urlString: nextUrl,
                    fallback: oldUrl,
                    isLive: self.isLive,
                    startPositionMs: resumePos,
                    settings: settings,
                    useVlc: preferVlc,
                    bypassProxy: false,
                    forceCleanVlcUa: false
                )
            }
            return
        }

        // All recovery options exhausted
        isPlaying = false
        isBuffering = false
        errorText = attemptErrors.joined(separator: " | ")
        syncScreenLock()
    }

    private func scheduleLiveMidstreamReconnect(settings: AppSettings, useVlc: Bool) {
        let gen = loadGeneration
        liveAutoRetries += 1
        isBuffering = true
        LocalStreamProxy.shared.cancelSession(proxySessionId)
        teardownBothEnginesForSwitch()
        reconnectTask?.cancel()
        reconnectTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled, let self = self, self.loadGeneration == gen, !self.userPaused, !self.currentUrl.isEmpty else { return }
            self.startAttempt(
                urlString: self.currentUrl,
                fallback: self.fallbackUrl,
                isLive: true,
                startPositionMs: 0,
                settings: settings,
                useVlc: useVlc,
                bypassProxy: false,
                forceCleanVlcUa: false
            )
        }
    }

    private func scheduleRetryCounterReset() {
        guard isLive && liveAutoRetries > 0 else { return }
        let gen = loadGeneration
        retryResetTask?.cancel()
        retryResetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard !Task.isCancelled, let self = self, self.loadGeneration == gen, self.isPlaying else { return }
            self.liveAutoRetries = 0
        }
    }

    private func startStartupWatchdog(generation: Int, settings: AppSettings, bypassProxy: Bool, forceCleanVlcUa: Bool) {
        startupWatchdogTask?.cancel()
        let timeoutSec: UInt64 = isLive ? 7_000_000_000 : 8_000_000_000
        startupWatchdogTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: timeoutSec)
            guard !Task.isCancelled,
                  let self = self,
                  self.loadGeneration == generation,
                  !self.userPaused,
                  !self.hasPlayedCurrentItem,
                  !self.isPlaying,
                  self.errorText.isEmpty else { return }

            let reason: String
            if self.isUsingVlc {
                reason = self.diagnosticMessage(for: nil, base: "Timed out buffering stream")
            } else {
                let waitReason = self.player.reasonForWaitingToPlay?.rawValue ?? "no data"
                reason = self.diagnosticMessage(for: self.player.currentItem, base: "Timed out (\(waitReason))")
            }
            self.escalateFailure(
                reason: reason,
                settings: settings,
                bypassProxy: bypassProxy,
                forceCleanVlcUa: forceCleanVlcUa,
                fromWatchdog: true
            )
        }
    }

    // MARK: - AVPlayer Observers

    private func observeTimeControlStatus() {
        timeControlObserver = player.observe(\.timeControlStatus, options: [.new, .initial]) { [weak self] pl, _ in
            Task { @MainActor [weak self] in
                guard let self = self, !self.isUsingVlc else { return }
                switch pl.timeControlStatus {
                case .playing:
                    self.startupWatchdogTask?.cancel()
                    self.hasPlayedCurrentItem = true
                    self.isPlaying = true
                    self.isBuffering = false
                    self.errorText = ""
                    if !self.didRebindVideoForItem {
                        self.videoRebindTask?.cancel()
                        self.videoRebindTask = Task { @MainActor [weak self] in
                            try? await Task.sleep(nanoseconds: 350_000_000)
                            guard !Task.isCancelled, let self = self, !self.isUsingVlc, self.isPlaying, !self.didRebindVideoForItem,
                                  let layer = self.attachedContainer?.avLayer else { return }
                            if !layer.isReadyForDisplay {
                                self.didRebindVideoForItem = true
                                layer.player = nil
                                layer.player = self.player
                            }
                        }
                    }
                    self.scheduleRetryCounterReset()
                case .waitingToPlayAtSpecifiedRate:
                    self.isPlaying = false
                    self.isBuffering = self.errorText.isEmpty && !self.currentUrl.isEmpty
                case .paused:
                    self.isPlaying = false
                    self.isBuffering = false
                @unknown default:
                    break
                }
                self.syncScreenLock()
            }
        }
    }

    private func observeItemStatus(
        _ item: AVPlayerItem,
        generation: Int,
        startPositionMs: Int64,
        settings: AppSettings,
        bypassProxy: Bool,
        forceCleanVlcUa: Bool
    ) {
        statusObserver = item.observe(\.status, options: [.new, .initial]) { [weak self] itm, _ in
            Task { @MainActor [weak self] in
                guard let self = self, self.loadGeneration == generation, !self.isUsingVlc, self.player.currentItem === itm else { return }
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
                        guard let self = self, self.loadGeneration == generation, self.player.currentItem === itm else { return }
                        await self.applyDefaultTrackPreferencesAsync(for: itm, settings: settings)
                        await self.refreshTrackListsAsync(for: itm)
                    }
                case .failed:
                    self.startupWatchdogTask?.cancel()
                    let baseMsg = itm.error?.localizedDescription ?? "Stream unreachable"
                    let detailed = self.diagnosticMessage(for: itm, base: baseMsg)
                    self.escalateFailure(
                        reason: detailed,
                        settings: settings,
                        bypassProxy: bypassProxy,
                        forceCleanVlcUa: forceCleanVlcUa,
                        fromWatchdog: false
                    )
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
                guard let self = self, self.loadGeneration == generation, !self.isUsingVlc, self.player.currentItem === item else { return }
                self.startupWatchdogTask?.cancel()
                if self.isLive && self.hasPlayedCurrentItem && !self.userPaused && self.liveAutoRetries < 3 {
                    self.scheduleLiveMidstreamReconnect(settings: settings, useVlc: false)
                    return
                }
                self.escalateFailure(
                    reason: self.diagnosticMessage(for: item, base: msg),
                    settings: settings,
                    bypassProxy: bypassProxy,
                    forceCleanVlcUa: forceCleanVlcUa,
                    fromWatchdog: false
                )
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self, self.loadGeneration == generation, !self.isUsingVlc, self.player.currentItem === item else { return }
                self.startupWatchdogTask?.cancel()
                let proxyErr = LocalStreamProxy.shared.lastError(for: self.proxySessionId)
                if self.isLive {
                    if self.hasPlayedCurrentItem && !self.userPaused && self.liveAutoRetries < 3 && proxyErr == nil {
                        self.scheduleLiveMidstreamReconnect(settings: settings, useVlc: false)
                        return
                    }
                    self.escalateFailure(
                        reason: self.diagnosticMessage(for: item, base: "Stream ended by server"),
                        settings: settings,
                        bypassProxy: bypassProxy,
                        forceCleanVlcUa: forceCleanVlcUa,
                        fromWatchdog: false
                    )
                } else if !self.hasPlayedCurrentItem {
                    self.escalateFailure(
                        reason: self.diagnosticMessage(for: item, base: "Stream ended before playback started"),
                        settings: settings,
                        bypassProxy: bypassProxy,
                        forceCleanVlcUa: forceCleanVlcUa,
                        fromWatchdog: false
                    )
                } else {
                    self.isPlaying = false
                    self.isBuffering = false
                    self.syncScreenLock()
                }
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
                guard let self = self, !self.isUsingVlc else { return }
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

    // MARK: - MobileVLCKit Helpers

    #if canImport(MobileVLCKit)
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
        guard !vlcDefaultTracksApplied else { return }
        vlcDefaultTracksApplied = true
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

    private func handleVlcStateChange() {
        guard isUsingVlc, let activeMedia = activeVlcMedia, vlcPlayer.media === activeMedia else { return }
        switch vlcPlayer.state {
        case .opening:
            if !isPlaying { isBuffering = true }
        case .buffering:
            if !isPlaying {
                isBuffering = true
            } else {
                let gen = loadGeneration
                vlcStallCheckTask?.cancel()
                vlcStallCheckTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    guard !Task.isCancelled, let self = self, self.loadGeneration == gen, self.isUsingVlc else { return }
                    if Date().timeIntervalSince(self.lastVlcTimeAdvance) > 1.4 && self.vlcPlayer.state == .buffering {
                        self.isBuffering = true
                    }
                }
            }
        case .playing:
            startupWatchdogTask?.cancel()
            vlcStallCheckTask?.cancel()
            hasPlayedCurrentItem = true
            isPlaying = true
            isBuffering = false
            errorText = ""
            applyVlcAspectMode(currentAspectMode, containerSize: currentContainerSize)
            applyDefaultVlcTrackPreferences()
            refreshTrackLists()
            scheduleRetryCounterReset()
        case .paused:
            isPlaying = false
            isBuffering = false
        case .error:
            startupWatchdogTask?.cancel()
            vlcStallCheckTask?.cancel()
            if isLive && hasPlayedCurrentItem && !userPaused && liveAutoRetries < 3 {
                scheduleLiveMidstreamReconnect(settings: currentSettingsSnapshot, useVlc: true)
                return
            }
            let msg = diagnosticMessage(for: nil, base: "Stream unreachable")
            escalateFailure(
                reason: msg,
                settings: currentSettingsSnapshot,
                bypassProxy: false,
                forceCleanVlcUa: triedCleanVlcUa,
                fromWatchdog: false
            )
        case .ended:
            startupWatchdogTask?.cancel()
            vlcStallCheckTask?.cancel()
            let proxyErr = LocalStreamProxy.shared.lastError(for: proxySessionId)
            if isLive {
                if hasPlayedCurrentItem && !userPaused && liveAutoRetries < 3 && proxyErr == nil {
                    scheduleLiveMidstreamReconnect(settings: currentSettingsSnapshot, useVlc: true)
                    return
                }
                let msg = diagnosticMessage(for: nil, base: "Stream ended by server")
                escalateFailure(
                    reason: msg,
                    settings: currentSettingsSnapshot,
                    bypassProxy: false,
                    forceCleanVlcUa: triedCleanVlcUa,
                    fromWatchdog: false
                )
            } else if !hasPlayedCurrentItem {
                let msg = diagnosticMessage(for: nil, base: "Stream ended before playback started")
                escalateFailure(
                    reason: msg,
                    settings: currentSettingsSnapshot,
                    bypassProxy: false,
                    forceCleanVlcUa: triedCleanVlcUa,
                    fromWatchdog: false
                )
            } else {
                isPlaying = false
                isBuffering = false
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
        syncScreenLock()
    }

    private func handleVlcTimeChange() {
        guard isUsingVlc, let activeMedia = activeVlcMedia, vlcPlayer.media === activeMedia else { return }
        let curMs = vlcPlayer.time.intValue
        if curMs > 0 && curMs != lastVlcTimeMs {
            lastVlcTimeMs = curMs
            lastVlcTimeAdvance = Date()
            hasPlayedCurrentItem = true
            vlcStallCheckTask?.cancel()
            if !isPlaying || isBuffering {
                startupWatchdogTask?.cancel()
                isPlaying = true
                isBuffering = false
                errorText = ""
                syncScreenLock()
                scheduleRetryCounterReset()
            }
        }
        if !isLive {
            let nextPos = Int64(max(0, curMs))
            if nextPos != positionMs { positionMs = nextPos }
            if let lenMs = vlcPlayer.media?.length.intValue, lenMs > 0 {
                let nextDur = Int64(lenMs)
                if nextDur != durationMs { durationMs = nextDur }
            }
            vlcProgressTick += 1
            if isPlaying && positionMs > 3_000 && vlcProgressTick % 15 == 0 {
                onProgressTick?(positionMs, durationMs)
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
#endif

extension AvPlayerEngine: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in self.isInPip = true }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in self.isInPip = false }
    }
}

/// Hybrid UIKit surface hosting BOTH an AVPlayerLayer and a MobileVLCKit drawable view
/// so fallback switching between AVPlayer and libVLC happens in-place with zero flash.
struct AvPlayerSurfaceView: UIViewRepresentable {
    let engine: AvPlayerEngine
    let aspectMode: VideoAspectMode

    func makeUIView(context: Context) -> PlayerContainerUIView {
        let view = PlayerContainerUIView()
        view.backgroundColor = .black
        view.onLayout = { [weak engine] size in
            engine?.updateAspectAndSize(aspectMode, size: size)
        }
        view.onDetach = { [weak engine] container in
            engine?.detachSurfaceContainer(container)
        }
        engine.attachSurfaceContainer(view, aspectMode: aspectMode, size: view.bounds.size)
        return view
    }

    func updateUIView(_ uiView: PlayerContainerUIView, context: Context) {
        uiView.onLayout = { [weak engine] size in
            engine?.updateAspectAndSize(aspectMode, size: size)
        }
        uiView.onDetach = { [weak engine] container in
            engine?.detachSurfaceContainer(container)
        }
        engine.attachSurfaceContainer(uiView, aspectMode: aspectMode, size: uiView.bounds.size)
    }

    static func dismantleUIView(_ uiView: PlayerContainerUIView, coordinator: ()) {
        uiView.onLayout = nil
        let detach = uiView.onDetach
        uiView.onDetach = nil
        detach?(uiView)
    }
}

final class PlayerContainerUIView: UIView {
    let avLayer = AVPlayerLayer()
    let vlcView = UIView()
    var onLayout: ((CGSize) -> Void)?
    var onDetach: ((PlayerContainerUIView) -> Void)?
    private var lastSize: CGSize = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        clipsToBounds = true
        vlcView.backgroundColor = .black
        vlcView.clipsToBounds = true
        vlcView.isHidden = true
        addSubview(vlcView)
        layer.addSublayer(avLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setActiveBackend(vlc: Bool) {
        avLayer.isHidden = vlc
        vlcView.isHidden = !vlc
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        avLayer.frame = bounds
        CATransaction.commit()
        vlcView.frame = bounds
        if bounds.size != lastSize && bounds.size.width > 0 && bounds.size.height > 0 {
            lastSize = bounds.size
            onLayout?(bounds.size)
        }
    }
}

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
