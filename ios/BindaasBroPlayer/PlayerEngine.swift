import SwiftUI
import UIKit
import AVFoundation
import AVKit
import MediaPlayer
import Combine

struct TrackOption: Identifiable, Equatable {
    let id: String
    let displayTitle: String
    let subtitle: String
    let option: AVMediaSelectionOption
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

/// Pure native AVPlayer engine backed by LocalStreamProxy (`127.0.0.1`) so iOS sends the exact
/// Android OkHttp/ExoPlayer headers (`User-Agent`, `X-Requested-With`, `Referer`, `Accept`),
/// preserves them across 301/302/307/308 redirects, supports `allowInsecureTls`, handles native
/// PiP & AirPlay, and surfaces exact upstream HTTP/error diagnostics instead of silent hangs.
@MainActor
final class AvPlayerEngine: NSObject, ObservableObject {
    nonisolated(unsafe) let player = AVPlayer()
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
        player.currentItem != nil
    }

    private var triedAutoFallback = false
    private var liveAutoRetries = 0
    private var triedDirectBypass = false
    private var didRebindVideoForItem = false
    private var retryResetTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var videoRebindTask: Task<Void, Never>?
    private var primaryAttemptError: String = ""
    nonisolated(unsafe) private var proxySessionId: String = ""
    nonisolated(unsafe) private var timeObserver: Any?
    private var statusObserver: NSKeyValueObservation?
    private var timeControlObserver: NSKeyValueObservation?
    nonisolated(unsafe) private var endObserver: NSObjectProtocol?
    nonisolated(unsafe) private var failedObserver: NSObjectProtocol?
    private var pipController: AVPictureInPictureController?
    private weak var attachedLayer: AVPlayerLayer?
    private var onProgressTick: ((Int64, Int64) -> Void)?
    private var tickCount = 0
    private var startupWatchdogTask: Task<Void, Never>?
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
    }

    deinit {
        let lockId = ObjectIdentifier(self)
        Task { @MainActor in
            AvPlayerEngine.releaseScreenLock(lockId)
        }
        if !proxySessionId.isEmpty {
            LocalStreamProxy.shared.cancelSession(proxySessionId)
        }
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
        forceReload: Bool = false,
        isAutoFallbackAttempt: Bool = false,
        isReconnectAttempt: Bool = false,
        bypassProxy: Bool = false
    ) {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed) else {
            errorText = "Invalid stream URL"
            isBuffering = false
            return
        }

        if !forceReload && currentUrl == trimmed && player.currentItem != nil && player.error == nil && errorText.isEmpty {
            userPaused = false
            player.play()
            return
        }

        startupWatchdogTask?.cancel()
        reconnectTask?.cancel()
        retryResetTask?.cancel()
        videoRebindTask?.cancel()
        didRebindVideoForItem = false
        userPaused = false
        self.isLive = isLive
        self.currentUrl = trimmed
        self.fallbackUrl = fallback
        self.triedAutoFallback = isAutoFallbackAttempt
        if !isAutoFallbackAttempt && !isReconnectAttempt && !bypassProxy {
            self.primaryAttemptError = ""
            self.triedDirectBypass = false
            self.liveAutoRetries = 0
        }
        self.errorText = ""
        self.isBuffering = true
        self.audioTracks = []
        self.subtitleTracks = []
        self.positionMs = startPositionMs
        self.durationMs = 0

        // Cancel prior upstream proxy sockets immediately (protects single-connection IPTV accounts)
        if !proxySessionId.isEmpty {
            LocalStreamProxy.shared.cancelSession(proxySessionId)
        }
        proxySessionId = UUID().uuidString

        let asset: AVURLAsset
        if url.isFileURL {
            asset = AVURLAsset(url: url)
        } else if bypassProxy {
            let headers = NetworkClient.buildStreamHeaders(settings: settings)
            asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        } else {
            // Route HTTP/HTTPS through LocalStreamProxy so AVPlayer sends Android's exact headers,
            // keeps them across 302 redirects, honors allowInsecureTls, and segments raw MPEG-TS to HLS
            let effectiveUrl = LocalStreamProxy.shared.proxiedUrl(for: url, settings: settings, sessionId: proxySessionId, isLive: isLive)
            if effectiveUrl == url {
                let headers = NetworkClient.buildStreamHeaders(settings: settings)
                asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
            } else {
                asset = AVURLAsset(url: effectiveUrl)
            }
        }

        let item = AVPlayerItem(asset: asset)
        item.preferredPeakBitRate = selectedQualityBitRate
        if isLive {
            item.preferredForwardBufferDuration = 2.5
        }

        player.automaticallyWaitsToMinimizeStalling = true
        observeItemStatus(item, startPositionMs: startPositionMs, settings: settings)
        // Reset the prior AVPlayerItem cleanly before attaching the next stream so video decoding never wedges
        player.pause()
        player.replaceCurrentItem(with: nil)
        player.replaceCurrentItem(with: item)
        if let layer = attachedLayer, layer.player !== player {
            layer.player = player
        }
        player.play()
        startStartupWatchdog(for: item, settings: settings)
    }

    func prepareForChannelSwitch() {
        startupWatchdogTask?.cancel()
        reconnectTask?.cancel()
        retryResetTask?.cancel()
        videoRebindTask?.cancel()
        didRebindVideoForItem = false
        player.pause()
        player.replaceCurrentItem(with: nil)
        if !proxySessionId.isEmpty {
            LocalStreamProxy.shared.cancelSession(proxySessionId)
            proxySessionId = ""
        }
        errorText = ""
        isBuffering = true
        isPlaying = false
        syncScreenLock()
    }

    func togglePlayPause() {
        if player.timeControlStatus == .playing || player.rate > 0 {
            userPaused = true
            startupWatchdogTask?.cancel()
            reconnectTask?.cancel()
            player.pause()
        } else {
            userPaused = false
            player.play()
        }
    }

    func play() {
        userPaused = false
        player.play()
    }

    func pause() {
        userPaused = true
        startupWatchdogTask?.cancel()
        reconnectTask?.cancel()
        player.pause()
    }

    func seek(toMs targetMs: Int64) {
        let clamped = max(0, targetMs)
        let cm = CMTime(seconds: Double(clamped) / 1000.0, preferredTimescale: 600)
        player.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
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
        load(urlString: next, fallback: old, isLive: isLive, startPositionMs: isLive ? 0 : positionMs, settings: settings, forceReload: true, isAutoFallbackAttempt: true)
    }

    func stopAndClear() {
        startupWatchdogTask?.cancel()
        reconnectTask?.cancel()
        retryResetTask?.cancel()
        videoRebindTask?.cancel()
        didRebindVideoForItem = false
        userPaused = false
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
        if !proxySessionId.isEmpty {
            LocalStreamProxy.shared.cancelSession(proxySessionId)
            proxySessionId = ""
        }
        currentUrl = ""
        errorText = ""
        isBuffering = false
        isPlaying = false
        syncScreenLock()
    }

    func selectAudioTrack(_ track: TrackOption?) {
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
        player.currentItem?.preferredPeakBitRate = bitRate
    }

    func attachSurfaceLayer(_ layer: AVPlayerLayer, aspectMode: VideoAspectMode) {
        if let prev = attachedLayer, prev !== layer {
            prev.player = nil
        }
        attachedLayer = layer
        if layer.player !== player {
            layer.player = player
        }
        if layer.videoGravity != aspectMode.gravity {
            layer.videoGravity = aspectMode.gravity
        }
        attachPipLayer(layer)
    }

    func detachSurfaceLayer(_ layer: AVPlayerLayer) {
        if attachedLayer === layer {
            layer.player = nil
            attachedLayer = nil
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
            canStartPip = true
        }
    }

    func startOrStopPip() {
        guard let pip = pipController else { return }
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
        guard let itm = player.currentItem else {
            audioTracks = []
            subtitleTracks = []
            return
        }
        Task { @MainActor in
            await self.refreshTrackListsAsync(for: itm)
        }
    }

    private func diagnosticMessage(for item: AVPlayerItem, base: String) -> String {
        if let proxyErr = LocalStreamProxy.shared.lastError(for: proxySessionId), !proxyErr.isEmpty {
            return "\(base): \(proxyErr)"
        }
        if let evt = item.errorLog()?.events.last {
            let comment = evt.errorComment ?? "HTTP \(evt.errorStatusCode)"
            return "\(base) (\(evt.errorStatusCode)): \(comment)"
        }
        if let diag = LocalStreamProxy.shared.lastDiag(for: proxySessionId), !diag.isEmpty {
            return "\(base) [\(diag)]"
        }
        return base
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
                    // Guard against iOS audio-only black screen after rapid channel switches
                    if !self.didRebindVideoForItem {
                        self.videoRebindTask?.cancel()
                        self.videoRebindTask = Task { @MainActor [weak self] in
                            try? await Task.sleep(nanoseconds: 350_000_000)
                            guard !Task.isCancelled, let self = self, self.isPlaying, !self.didRebindVideoForItem,
                                  let layer = self.attachedLayer else { return }
                            if !layer.isReadyForDisplay {
                                self.didRebindVideoForItem = true
                                layer.player = nil
                                layer.player = self.player
                            }
                        }
                    }
                    if self.isLive && self.liveAutoRetries > 0 {
                        self.retryResetTask?.cancel()
                        self.retryResetTask = Task { @MainActor [weak self] in
                            try? await Task.sleep(nanoseconds: 6_000_000_000)
                            guard !Task.isCancelled, let self = self, self.isPlaying else { return }
                            self.liveAutoRetries = 0
                        }
                    }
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
                    let baseMsg = itm.error?.localizedDescription ?? "Stream unreachable"
                    let detailed = self.diagnosticMessage(for: itm, base: baseMsg)
                    let ext = URL(string: self.currentUrl)?.pathExtension.uppercased() ?? "STREAM"
                    // Auto-retry transient connect failures once (fixes "first NO SIGNAL, Retry works")
                    if self.isLive && !self.userPaused && self.liveAutoRetries < 1 {
                        self.liveAutoRetries += 1
                        self.isBuffering = true
                        self.reconnectTask?.cancel()
                        self.reconnectTask = Task { @MainActor [weak self] in
                            try? await Task.sleep(nanoseconds: 350_000_000)
                            guard !Task.isCancelled, let self = self, !self.userPaused, !self.currentUrl.isEmpty else { return }
                            self.load(urlString: self.currentUrl, fallback: self.fallbackUrl, isLive: true, settings: settings, forceReload: true, isAutoFallbackAttempt: self.triedAutoFallback, isReconnectAttempt: true)
                        }
                        return
                    }
                    // Try direct connection bypass on the current native URL BEFORE switching away from .m3u8 to .ts
                    if !self.triedDirectBypass && !self.currentUrl.isEmpty && !self.currentUrl.hasPrefix("file://") && OrderHelpers.isLikelyNativeAvPlayerFormat(self.currentUrl) {
                        self.triedDirectBypass = true
                        if self.primaryAttemptError.isEmpty {
                            self.primaryAttemptError = "\(ext) (proxy): \(detailed)"
                        }
                        self.load(urlString: self.currentUrl, fallback: self.fallbackUrl, isLive: self.isLive, startPositionMs: self.isLive ? 0 : self.positionMs, settings: settings, forceReload: true, isAutoFallbackAttempt: self.triedAutoFallback, bypassProxy: true)
                        return
                    }
                    if !self.triedAutoFallback && !self.fallbackUrl.isEmpty && self.fallbackUrl != self.currentUrl {
                        self.primaryAttemptError = "\(ext): \(detailed)"
                        self.triedDirectBypass = false
                        let nextUrl = self.fallbackUrl
                        self.load(urlString: nextUrl, fallback: self.currentUrl, isLive: self.isLive, startPositionMs: self.isLive ? 0 : self.positionMs, settings: settings, forceReload: true, isAutoFallbackAttempt: true)
                        return
                    }
                    self.isBuffering = false
                    let thisLabel = "\(ext): \(detailed)"
                    self.errorText = self.primaryAttemptError.isEmpty ? thisLabel : "\(self.primaryAttemptError) | \(thisLabel)"
                    self.syncScreenLock()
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
                // Silently recover from transient mid-stream live HLS errors (e.g. CoreMedia -12312 playlist rotation)
                if self.isLive && !self.userPaused && self.liveAutoRetries < 3 {
                    self.liveAutoRetries += 1
                    self.isBuffering = true
                    self.reconnectTask?.cancel()
                    self.reconnectTask = Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: 400_000_000)
                        guard !Task.isCancelled, let self = self, !self.userPaused, !self.currentUrl.isEmpty else { return }
                        self.load(urlString: self.currentUrl, fallback: self.fallbackUrl, isLive: true, settings: settings, forceReload: true, isAutoFallbackAttempt: self.triedAutoFallback, isReconnectAttempt: true)
                    }
                    return
                }
                self.isPlaying = false
                self.isBuffering = false
                self.errorText = self.diagnosticMessage(for: item, base: msg)
                self.syncScreenLock()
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
                    let proxyErr = LocalStreamProxy.shared.lastError(for: self.proxySessionId)
                    // If server returned an HTML/empty response instead of a stream, try alternate format immediately
                    if proxyErr != nil, !self.triedAutoFallback && !self.fallbackUrl.isEmpty && self.fallbackUrl != self.currentUrl {
                        let ext = URL(string: self.currentUrl)?.pathExtension.uppercased() ?? "STREAM"
                        self.primaryAttemptError = "\(ext): \(self.diagnosticMessage(for: item, base: "Ended"))"
                        let nextUrl = self.fallbackUrl
                        self.load(urlString: nextUrl, fallback: self.currentUrl, isLive: true, settings: settings, forceReload: true, isAutoFallbackAttempt: true)
                        return
                    }
                    // Auto-reconnect cleanly up to 3 times if the IPTV edge rotates the live HLS session
                    if !self.userPaused && self.liveAutoRetries < 3 && proxyErr == nil {
                        self.liveAutoRetries += 1
                        self.isBuffering = true
                        self.reconnectTask?.cancel()
                        self.reconnectTask = Task { @MainActor [weak self] in
                            try? await Task.sleep(nanoseconds: 400_000_000)
                            guard !Task.isCancelled, let self = self, !self.userPaused, !self.currentUrl.isEmpty else { return }
                            self.load(urlString: self.currentUrl, fallback: self.fallbackUrl, isLive: true, settings: settings, forceReload: true, isAutoFallbackAttempt: self.triedAutoFallback, isReconnectAttempt: true)
                        }
                        return
                    }
                    self.isPlaying = false
                    self.isBuffering = false
                    let ext = URL(string: self.currentUrl)?.pathExtension.uppercased() ?? "STREAM"
                    let thisLabel = "\(ext): \(self.diagnosticMessage(for: item, base: "Stream ended by server"))"
                    self.errorText = self.primaryAttemptError.isEmpty ? thisLabel : "\(self.primaryAttemptError) | \(thisLabel)"
                    self.syncScreenLock()
                } else {
                    self.isPlaying = false
                    self.syncScreenLock()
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

            let reason = self.player.reasonForWaitingToPlay?.rawValue ?? "no data"
            let detailed = self.diagnosticMessage(for: item, base: "Timed out (\(reason))")
            let ext = URL(string: self.currentUrl)?.pathExtension.uppercased() ?? "STREAM"
            if !self.triedAutoFallback && !self.fallbackUrl.isEmpty && self.fallbackUrl != self.currentUrl {
                self.primaryAttemptError = "\(ext): \(detailed)"
                let nextUrl = self.fallbackUrl
                self.load(urlString: nextUrl, fallback: self.currentUrl, isLive: self.isLive, startPositionMs: self.isLive ? 0 : self.positionMs, settings: settings, forceReload: true, isAutoFallbackAttempt: true)
                return
            }
            if !self.triedDirectBypass && !self.currentUrl.isEmpty && !self.currentUrl.hasPrefix("file://") && OrderHelpers.isLikelyNativeAvPlayerFormat(self.currentUrl) {
                self.triedDirectBypass = true
                if self.primaryAttemptError.isEmpty {
                    self.primaryAttemptError = "\(ext) (proxy): \(detailed)"
                }
                self.load(urlString: self.currentUrl, fallback: self.fallbackUrl, isLive: self.isLive, startPositionMs: self.isLive ? 0 : self.positionMs, settings: settings, forceReload: true, isAutoFallbackAttempt: self.triedAutoFallback, bypassProxy: true)
                return
            }

            self.isBuffering = false
            let thisLabel = "\(ext): \(detailed)"
            self.errorText = self.primaryAttemptError.isEmpty ? thisLabel : "\(self.primaryAttemptError) | \(thisLabel)"
            self.syncScreenLock()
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
}

extension AvPlayerEngine: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in self.isInPip = true }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in self.isInPip = false }
    }
}

/// UIKit-backed AVPlayerLayer surface enabling native PiP & smooth aspect mode switching.
struct AvPlayerSurfaceView: UIViewRepresentable {
    let engine: AvPlayerEngine
    let aspectMode: VideoAspectMode

    func makeUIView(context: Context) -> PlayerContainerUIView {
        let view = PlayerContainerUIView()
        view.backgroundColor = .black
        view.onDetach = { [weak engine] layer in
            engine?.detachSurfaceLayer(layer)
        }
        engine.attachSurfaceLayer(view.playerLayer, aspectMode: aspectMode)
        return view
    }

    func updateUIView(_ uiView: PlayerContainerUIView, context: Context) {
        uiView.onDetach = { [weak engine] layer in
            engine?.detachSurfaceLayer(layer)
        }
        engine.attachSurfaceLayer(uiView.playerLayer, aspectMode: aspectMode)
    }

    static func dismantleUIView(_ uiView: PlayerContainerUIView, coordinator: ()) {
        let detach = uiView.onDetach
        uiView.onDetach = nil
        detach?(uiView.playerLayer)
    }
}

final class PlayerContainerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    var onDetach: ((AVPlayerLayer) -> Void)?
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
