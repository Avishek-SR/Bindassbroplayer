import Foundation
import Network

/// Pure-Swift live MPEG-TS -> HLS sliding-window segmenter (zero third-party deps).
/// Allows native iOS AVPlayer (hardware VideoToolbox, PiP, AirPlay) to play raw MPEG-TS
/// streams (both `.ts` URLs and panels that return raw `0x47` TS bytes behind `.m3u8` URLs)
/// by slicing 188-byte TS packets into short ~1.5s `.ts` chunks with PAT/PMT headers.
final class TsToHlsStream {
    struct Segment {
        let sequence: Int
        let duration: Double
        let data: Data
    }

    let sessionId: String
    private let lock = NSLock()
    private var rawRemainder = Data()
    private var synced = false
    private var patPacket: Data?
    private var pmtPacket: Data?
    private var pmtPid: Int = -1
    private var videoPid: Int = -1

    private var currentSeg = Data()
    private var currentSegStartPts: UInt64?
    private var currentSegLastPts: UInt64?
    private var currentSegStartWall = Date()
    private var hasSeenKeyframeInSeg = false

    private var preSyncDropped = 0
    private var startedOnKeyframe = false
    private var nextSeq = 0
    private var segments: [Segment] = []
    private var ended = false
    private var errorMessage: String?
    private var waitingContinuations: [DispatchSemaphore] = []

    weak var upstreamTask: URLSessionDataTask?
    private var cancelled = false

    init(sessionId: String) {
        self.sessionId = sessionId
    }

    func append(_ data: Data) {
        lock.lock()
        guard !cancelled else {
            lock.unlock()
            return
        }
        rawRemainder.append(data)
        processRemainderLocked()
        lock.unlock()
    }

    func finish(error: String?) {
        lock.lock()
        ended = true
        if let err = error, !err.isEmpty {
            errorMessage = err
        }
        // Flush any partial final segment so short clips can play
        if currentSeg.count >= 188 * 20 {
            emitCurrentSegmentLocked()
        }
        let sems = waitingContinuations
        waitingContinuations.removeAll()
        lock.unlock()
        for sem in sems { sem.signal() }
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let task = upstreamTask
        upstreamTask = nil
        segments.removeAll(keepingCapacity: false)
        currentSeg.removeAll(keepingCapacity: false)
        rawRemainder.removeAll(keepingCapacity: false)
        let sems = waitingContinuations
        waitingContinuations.removeAll()
        lock.unlock()
        task?.cancel()
        for sem in sems { sem.signal() }
    }

    func waitForInitialPlaylist(timeoutSec: TimeInterval = 12.0) -> (playlist: String?, error: String?) {
        let deadline = Date().addingTimeInterval(timeoutSec)
        while true {
            lock.lock()
            let ready = segments.count >= 2 || (ended && !segments.isEmpty)
            if ready {
                let text = buildPlaylistLocked()
                lock.unlock()
                return (text, nil)
            }
            if cancelled {
                lock.unlock()
                return (nil, "Cancelled")
            }
            if ended {
                let err = errorMessage ?? "Upstream closed before sending playable MPEG-TS frames"
                lock.unlock()
                return (nil, err)
            }
            let sem = DispatchSemaphore(value: 0)
            waitingContinuations.append(sem)
            lock.unlock()

            let remaining = deadline.timeIntervalSinceNow
            if remaining <= 0 {
                lock.lock()
                if !segments.isEmpty {
                    let text = buildPlaylistLocked()
                    lock.unlock()
                    return (text, nil)
                }
                let err = errorMessage ?? "Timed out buffering MPEG-TS stream"
                lock.unlock()
                return (nil, err)
            }
            _ = sem.wait(timeout: .now() + min(remaining, 0.5))
        }
    }

    func currentPlaylist() -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard !segments.isEmpty else { return nil }
        return buildPlaylistLocked()
    }

    func segmentData(sequence: Int) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return segments.first(where: { $0.sequence == sequence })?.data
    }

    func currentSegmentCount() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return segments.count
    }

    func lastError() -> String? {
        lock.lock()
        defer { lock.unlock() }
        return errorMessage
    }

    private func buildPlaylistLocked() -> String {
        let window = Array(segments.suffix(4))
        let firstSeq = window.first?.sequence ?? 0
        let maxDur = window.map(\.duration).max() ?? 2.0
        let targetDur = max(Int(ceil(maxDur)), 2)

        var lines: [String] = [
            "#EXTM3U",
            "#EXT-X-VERSION:3",
            "#EXT-X-TARGETDURATION:\(targetDur)",
            "#EXT-X-MEDIA-SEQUENCE:\(firstSeq)"
        ]
        for seg in window {
            lines.append(String(format: "#EXTINF:%.3f,", seg.duration))
            lines.append("/seg.ts?sid=\(sessionId)&seq=\(seg.sequence)")
        }
        if ended {
            lines.append("#EXT-X-ENDLIST")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private func processRemainderLocked() {
        let count = rawRemainder.count
        var idx = rawRemainder.startIndex

        if !synced {
            var found: Data.Index?
            var i = rawRemainder.startIndex
            let end = rawRemainder.endIndex
            while i < end {
                if rawRemainder[i] == 0x47 {
                    let next = rawRemainder.index(i, offsetBy: 188, limitedBy: end)
                    if let n = next, n < end {
                        if rawRemainder[n] == 0x47 {
                            found = i
                            break
                        }
                    } else if count < 188 * 2 {
                        break
                    }
                }
                i = rawRemainder.index(after: i)
            }
            guard let syncIdx = found else {
                if count > 188 * 64 {
                    rawRemainder.removeAll(keepingCapacity: false)
                }
                return
            }
            idx = syncIdx
            synced = true
        }

        while rawRemainder.distance(from: idx, to: rawRemainder.endIndex) >= 188 {
            if rawRemainder[idx] != 0x47 {
                synced = false
                rawRemainder = Data(rawRemainder[idx...])
                processRemainderLocked()
                return
            }
            let pktEnd = rawRemainder.index(idx, offsetBy: 188)
            let packet = rawRemainder[idx..<pktEnd]
            handlePacketLocked(packet)
            idx = pktEnd
        }

        if idx > rawRemainder.startIndex {
            rawRemainder = Data(rawRemainder[idx...])
        }
    }

    private func handlePacketLocked(_ pkt: Data.SubSequence) {
        let b0 = pkt.startIndex
        let b1 = pkt[pkt.index(b0, offsetBy: 1)]
        let b2 = pkt[pkt.index(b0, offsetBy: 2)]
        let b3 = pkt[pkt.index(b0, offsetBy: 3)]
        let pid = ((Int(b1) & 0x1F) << 8) | Int(b2)
        let pusi = (b1 & 0x40) != 0
        let afc = (b3 >> 4) & 0x03

        var payloadOffset = 4
        var isRandomAccess = false
        if afc == 2 || afc == 3 {
            if payloadOffset < 188 {
                let adaptLen = Int(pkt[pkt.index(b0, offsetBy: payloadOffset)])
                if adaptLen > 0 && payloadOffset + 1 < 188 {
                    let flags = pkt[pkt.index(b0, offsetBy: payloadOffset + 1)]
                    isRandomAccess = (flags & 0x40) != 0
                }
                payloadOffset += 1 + adaptLen
            }
        }

        // Capture PAT (PID 0) and PMT to prepend to every HLS segment
        if pid == 0 {
            patPacket = Data(pkt)
            if pusi && (afc == 1 || afc == 3) {
                parsePatLocked(pkt, payloadOffset: payloadOffset)
            }
        } else if pid == pmtPid && pmtPid > 0 {
            pmtPacket = Data(pkt)
            if pusi && (afc == 1 || afc == 3) {
                parsePmtLocked(pkt, payloadOffset: payloadOffset)
            }
        }

        let isVideoPkt = (videoPid > 0 && pid == videoPid)
        var pts: UInt64?
        var isKeyframe = isRandomAccess && isVideoPkt
        if isVideoPkt && pusi && (afc == 1 || afc == 3) {
            pts = parsePesPtsLocked(pkt, payloadOffset: payloadOffset)
            if !isKeyframe {
                isKeyframe = looksLikeVideoKeyframeLocked(pkt, payloadOffset: payloadOffset)
            }
        }

        // Wait until both PAT & PMT have been captured AND a video IDR keyframe arrives so Segment 0
        // never begins with audio + broken inter-frames (fixes "sound plays, video black" on HD streams).
        if patPacket == nil || pmtPacket == nil {
            preSyncDropped += 1
            if preSyncDropped < 2000 {
                return
            }
        }
        if !startedOnKeyframe && videoPid > 0 {
            if isKeyframe {
                startedOnKeyframe = true
            } else {
                preSyncDropped += 1
                if preSyncDropped < 25_000 {
                    return
                }
                startedOnKeyframe = true
            }
        }

        // Cut cleanly on a video IDR/keyframe once we have ~1.2s+ of data (or force cut at 2.2s / 3.5MB)
        let durSoFar = currentDurationLocked(nextPts: pts)
        let canCutOnKeyframe = isKeyframe && durSoFar >= 1.2 && currentSeg.count >= 188 * 150
        let forceCut = durSoFar >= 2.2 || currentSeg.count >= 3_500_000

        if (canCutOnKeyframe || forceCut) && currentSeg.count >= 188 * 20 {
            emitCurrentSegmentLocked()
        }

        if currentSeg.isEmpty {
            if let pat = patPacket { currentSeg.append(pat) }
            if let pmt = pmtPacket { currentSeg.append(pmt) }
            currentSegStartWall = Date()
            currentSegStartPts = pts
            currentSegLastPts = pts
            hasSeenKeyframeInSeg = isKeyframe
        } else {
            if let p = pts {
                if currentSegStartPts == nil { currentSegStartPts = p }
                currentSegLastPts = p
            }
            if isKeyframe { hasSeenKeyframeInSeg = true }
        }

        currentSeg.append(contentsOf: pkt)
    }

    private func looksLikeVideoKeyframeLocked(_ pkt: Data.SubSequence, payloadOffset: Int) -> Bool {
        let base = pkt.startIndex
        let end = min(188, payloadOffset + 48)
        var i = payloadOffset
        while i + 4 <= end {
            let b0 = pkt[pkt.index(base, offsetBy: i)]
            let b1 = pkt[pkt.index(base, offsetBy: i + 1)]
            let b2 = pkt[pkt.index(base, offsetBy: i + 2)]
            if b0 == 0x00 && b1 == 0x00 && b2 == 0x01 {
                let nal = pkt[pkt.index(base, offsetBy: i + 3)]
                let h264Type = nal & 0x1F
                let hevcType = (nal >> 1) & 0x3F
                // H.264 IDR (5) / SPS (7), or HEVC CRA (21) / IDR (19, 20) / VPS (32)
                if h264Type == 5 || h264Type == 7 || hevcType == 19 || hevcType == 20 || hevcType == 21 || hevcType == 32 {
                    return true
                }
            }
            i += 1
        }
        return false
    }

    private func emitCurrentSegmentLocked() {
        let dur = max(0.5, min(6.0, currentDurationLocked(nextPts: nil)))
        let seg = Segment(sequence: nextSeq, duration: dur, data: currentSeg)
        nextSeq += 1
        segments.append(seg)
        if segments.count > 10 {
            segments.removeFirst(segments.count - 10)
        }
        currentSeg = Data()
        currentSegStartPts = nil
        currentSegLastPts = nil
        currentSegStartWall = Date()
        hasSeenKeyframeInSeg = false

        let sems = waitingContinuations
        waitingContinuations.removeAll()
        for sem in sems { sem.signal() }
    }

    private func currentDurationLocked(nextPts: UInt64?) -> Double {
        if let s = currentSegStartPts, let e = nextPts ?? currentSegLastPts, e >= s {
            let delta = e - s
            if delta > 0 && delta < 90_000 * 15 {
                return Double(delta) / 90_000.0
            }
        }
        let wall = Date().timeIntervalSince(currentSegStartWall)
        return max(0.0, min(6.0, wall))
    }

    private func parsePatLocked(_ pkt: Data.SubSequence, payloadOffset: Int) {
        let base = pkt.startIndex
        guard payloadOffset < 188 else { return }
        let pointer = Int(pkt[pkt.index(base, offsetBy: payloadOffset)])
        let tbl = payloadOffset + 1 + pointer
        guard tbl + 8 < 188 else { return }
        guard pkt[pkt.index(base, offsetBy: tbl)] == 0x00 else { return }
        let secLen = ((Int(pkt[pkt.index(base, offsetBy: tbl + 1)]) & 0x0F) << 8) | Int(pkt[pkt.index(base, offsetBy: tbl + 2)])
        let end = min(188, tbl + 3 + secLen - 4)
        var pos = tbl + 8
        while pos + 4 <= end {
            let progNum = (Int(pkt[pkt.index(base, offsetBy: pos)]) << 8) | Int(pkt[pkt.index(base, offsetBy: pos + 1)])
            let pid = ((Int(pkt[pkt.index(base, offsetBy: pos + 2)]) & 0x1F) << 8) | Int(pkt[pkt.index(base, offsetBy: pos + 3)])
            if progNum != 0 && pid > 0 {
                pmtPid = pid
                return
            }
            pos += 4
        }
    }

    private func parsePmtLocked(_ pkt: Data.SubSequence, payloadOffset: Int) {
        let base = pkt.startIndex
        guard payloadOffset < 188 else { return }
        let pointer = Int(pkt[pkt.index(base, offsetBy: payloadOffset)])
        let tbl = payloadOffset + 1 + pointer
        guard tbl + 12 < 188 else { return }
        guard pkt[pkt.index(base, offsetBy: tbl)] == 0x02 else { return }
        let secLen = ((Int(pkt[pkt.index(base, offsetBy: tbl + 1)]) & 0x0F) << 8) | Int(pkt[pkt.index(base, offsetBy: tbl + 2)])
        let progInfoLen = ((Int(pkt[pkt.index(base, offsetBy: tbl + 10)]) & 0x0F) << 8) | Int(pkt[pkt.index(base, offsetBy: tbl + 11)])
        let end = min(188, tbl + 3 + secLen - 4)
        var pos = tbl + 12 + progInfoLen
        while pos + 5 <= end {
            let streamType = pkt[pkt.index(base, offsetBy: pos)]
            let elemPid = ((Int(pkt[pkt.index(base, offsetBy: pos + 1)]) & 0x1F) << 8) | Int(pkt[pkt.index(base, offsetBy: pos + 2)])
            let esInfoLen = ((Int(pkt[pkt.index(base, offsetBy: pos + 3)]) & 0x0F) << 8) | Int(pkt[pkt.index(base, offsetBy: pos + 4)])
            if streamType == 0x1B || streamType == 0x24 || streamType == 0x02 {
                videoPid = elemPid
                return
            }
            pos += 5 + esInfoLen
        }
    }

    private func parsePesPtsLocked(_ pkt: Data.SubSequence, payloadOffset: Int) -> UInt64? {
        let base = pkt.startIndex
        guard payloadOffset + 14 <= 188 else { return nil }
        guard pkt[pkt.index(base, offsetBy: payloadOffset)] == 0x00,
              pkt[pkt.index(base, offsetBy: payloadOffset + 1)] == 0x00,
              pkt[pkt.index(base, offsetBy: payloadOffset + 2)] == 0x01 else { return nil }
        let flags = pkt[pkt.index(base, offsetBy: payloadOffset + 7)]
        guard (flags & 0x80) != 0 else { return nil }
        let p0 = UInt64(pkt[pkt.index(base, offsetBy: payloadOffset + 9)])
        let p1 = UInt64(pkt[pkt.index(base, offsetBy: payloadOffset + 10)])
        let p2 = UInt64(pkt[pkt.index(base, offsetBy: payloadOffset + 11)])
        let p3 = UInt64(pkt[pkt.index(base, offsetBy: payloadOffset + 12)])
        let p4 = UInt64(pkt[pkt.index(base, offsetBy: payloadOffset + 13)])
        return ((p0 & 0x0E) << 29) | (p1 << 22) | ((p2 & 0xFE) << 14) | (p3 << 7) | ((p4 & 0xFE) >> 1)
    }
}

/// Lightweight loopback-only (`127.0.0.1`) HTTP pass-through proxy backed by URLSession.
/// Ensures native AVPlayer sends the exact same HTTP headers as Android OkHttp/ExoPlayer
/// (`User-Agent`, `X-Requested-With`, `Referer`, `Accept`), preserves them across 301/302/307/308
/// redirects, supports optional self-signed HTTPS (`allowInsecureTls`), forwards HTTP `Range`
/// for VOD seeking, cancels lingering upstream sockets immediately on zap (protecting
/// single-connection IPTV accounts), transparently converts raw MPEG-TS live streams (`0x47`)
/// into live HLS `.m3u8` + `.ts` chunks for pure native AVPlayer, and captures real upstream
/// HTTP status codes / errors for display in the `NO SIGNAL` overlay.
final class LocalStreamProxy: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    static let shared = LocalStreamProxy()

    private let queue = DispatchQueue(label: "com.bindaas.localproxy")
    private let responseQueue = DispatchQueue(label: "com.bindaas.localproxy.wait", attributes: .concurrent)
    private let lock = NSLock()
    private var listener: NWListener?
    private var port: UInt16 = 0
    private var ready = false

    private var strictStreamSession: URLSession!
    private var insecureStreamSession: URLSession!

    private var activeStates: [Int: ProxyTaskState] = [:]
    private var activeTaskIdsBySession: [String: Set<Int>] = [:]
    private var tsStreamsBySession: [String: TsToHlsStream] = [:]
    private var hlsSeqUrlsBySession: [String: [Int: URL]] = [:]
    private var sessionSettings: [String: AppSettings] = [:]
    private var lastErrors: [String: String] = [:]
    private var lastDiags: [String: String] = [:]

    private static let hlsUriRegex = try! NSRegularExpression(pattern: "URI=\"([^\"]+)\"")

    private let strictQueryAllowed: CharacterSet = {
        var set = CharacterSet.alphanumerics
        set.insert(charactersIn: "-._~")
        return set
    }()

    private final class ProxyTaskState {
        let sessionId: String
        let connection: NWConnection
        let requestHeaders: [String: String]
        let isHead: Bool
        let rangeHeader: String?
        let isLiveHint: Bool
        var upstreamResponse: HTTPURLResponse?
        var finalUrl: URL
        var decidedMode = false
        var isHlsPlaylist = false
        var tsStream: TsToHlsStream?
        var sentHeaders = false
        var hlsBuffer = Data()
        var cancelled = false
        weak var task: URLSessionDataTask?

        init(
            sessionId: String,
            connection: NWConnection,
            requestHeaders: [String: String],
            isHead: Bool,
            rangeHeader: String?,
            isLiveHint: Bool,
            initialUrl: URL
        ) {
            self.sessionId = sessionId
            self.connection = connection
            self.requestHeaders = requestHeaders
            self.isHead = isHead
            self.rangeHeader = rangeHeader
            self.isLiveHint = isLiveHint
            self.finalUrl = initialUrl
        }
    }

    private override init() {
        super.init()

        let strictCfg = URLSessionConfiguration.ephemeral
        strictCfg.timeoutIntervalForRequest = 30
        strictCfg.timeoutIntervalForResource = 86_400
        strictCfg.httpMaximumConnectionsPerHost = 12
        strictCfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        strictCfg.httpShouldSetCookies = false
        strictCfg.httpCookieAcceptPolicy = .never
        strictCfg.urlCache = nil
        strictStreamSession = URLSession(configuration: strictCfg, delegate: self, delegateQueue: nil)

        let insecureCfg = URLSessionConfiguration.ephemeral
        insecureCfg.timeoutIntervalForRequest = 30
        insecureCfg.timeoutIntervalForResource = 86_400
        insecureCfg.httpMaximumConnectionsPerHost = 12
        insecureCfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        insecureCfg.httpShouldSetCookies = false
        insecureCfg.httpCookieAcceptPolicy = .never
        insecureCfg.urlCache = nil
        insecureStreamSession = URLSession(configuration: insecureCfg, delegate: self, delegateQueue: nil)
    }

    @discardableResult
    func startIfNeeded() -> UInt16 {
        lock.lock()
        if ready && port > 0 {
            let p = port
            lock.unlock()
            return p
        }
        lock.unlock()

        let sem = DispatchSemaphore(value: 0)
        var signaled = false
        let finishWait = {
            self.lock.lock()
            let should = !signaled
            signaled = true
            self.lock.unlock()
            if should { sem.signal() }
        }

        do {
            let params = NWParameters.tcp
            params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: .any)
            let nwListener = try NWListener(using: params)
            nwListener.stateUpdateHandler = { [weak self] state in
                guard let self = self else { return }
                switch state {
                case .ready:
                    if let p = nwListener.port?.rawValue, p > 0 {
                        self.lock.lock()
                        self.port = p
                        self.ready = true
                        self.lock.unlock()
                    }
                    finishWait()
                case .failed, .cancelled, .waiting:
                    self.lock.lock()
                    self.ready = false
                    self.port = 0
                    self.listener = nil
                    self.lock.unlock()
                    nwListener.cancel()
                    finishWait()
                default:
                    break
                }
            }
            nwListener.newConnectionHandler = { [weak self] conn in
                self?.handleIncomingConnection(conn)
            }
            lock.lock()
            self.listener = nwListener
            lock.unlock()
            nwListener.start(queue: queue)
            _ = sem.wait(timeout: .now() + 2.0)
        } catch {
            return 0
        }

        lock.lock()
        let p = port
        lock.unlock()
        return p
    }

    private func streamPathWithExtension(for url: URL, isLive: Bool) -> String {
        let ext = url.pathExtension.lowercased()
        // Always advertise .m3u8 to AVPlayer for live streams so raw MPEG-TS feeds can be
        // transparently served as a live sliding-window HLS playlist without failing AVPlayer.
        if isLive && (ext == "ts" || ext == "m2ts" || ext.isEmpty) {
            return "/stream.m3u8"
        }
        let allowed = ["m3u8", "ts", "m2ts", "mp4", "m4v", "mov", "mkv", "avi", "mp3", "aac"]
        if allowed.contains(ext) {
            return "/stream.\(ext)"
        }
        return "/stream"
    }

    func proxiedUrl(for originalUrl: URL, settings: AppSettings, sessionId: String, isLive: Bool = false) -> URL {
        let scheme = originalUrl.scheme?.lowercased() ?? ""
        guard scheme == "http" || scheme == "https" else {
            return originalUrl
        }
        let p = startIfNeeded()
        let path = streamPathWithExtension(for: originalUrl, isLive: isLive)
        let liveFlag = isLive ? "1" : "0"
        guard p > 0,
              let encoded = originalUrl.absoluteString.addingPercentEncoding(withAllowedCharacters: strictQueryAllowed),
              let encodedSid = sessionId.addingPercentEncoding(withAllowedCharacters: strictQueryAllowed),
              let local = URL(string: "http://127.0.0.1:\(p)\(path)?sid=\(encodedSid)&live=\(liveFlag)&url=\(encoded)") else {
            return originalUrl
        }
        lock.lock()
        sessionSettings[sessionId] = settings
        lastErrors.removeValue(forKey: sessionId)
        lastDiags.removeValue(forKey: sessionId)
        lock.unlock()
        return local
    }

    func lastError(for sessionId: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return lastErrors[sessionId]
    }

    func lastDiag(for sessionId: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return lastDiags[sessionId]
    }

    func cancelSession(_ sessionId: String) {
        lock.lock()
        let taskIds = activeTaskIdsBySession.removeValue(forKey: sessionId) ?? []
        var statesToClose: [ProxyTaskState] = []
        for id in taskIds {
            if let st = activeStates.removeValue(forKey: id) {
                st.cancelled = true
                statesToClose.append(st)
            }
        }
        let tsStream = tsStreamsBySession.removeValue(forKey: sessionId)
        hlsSeqUrlsBySession.removeValue(forKey: sessionId)
        lastErrors.removeValue(forKey: sessionId)
        lastDiags.removeValue(forKey: sessionId)
        sessionSettings.removeValue(forKey: sessionId)
        lock.unlock()

        tsStream?.cancel()
        for st in statesToClose {
            st.task?.cancel()
            st.connection.cancel()
        }
    }

    private func recordError(_ message: String, for sessionId: String) {
        lock.lock()
        if !message.isEmpty {
            lastErrors[sessionId] = message
        }
        lock.unlock()
    }

    private func recordDiag(_ message: String, for sessionId: String) {
        lock.lock()
        if !message.isEmpty {
            lastDiags[sessionId] = message
        }
        lock.unlock()
    }

    private func handleIncomingConnection(_ conn: NWConnection) {
        conn.start(queue: queue)
        readHttpRequest(conn: conn, buffer: Data())
    }

    private func readHttpRequest(conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] content, _, isComplete, error in
            guard let self = self else {
                conn.cancel()
                return
            }
            if error != nil {
                conn.cancel()
                return
            }
            var acc = buffer
            if let data = content {
                acc.append(data)
            }
            let separator = Data([13, 10, 13, 10]) // \r\n\r\n
            if let range = acc.range(of: separator) {
                let headerData = acc.subdata(in: 0..<range.lowerBound)
                self.dispatchProxyRequest(conn: conn, headerData: headerData)
            } else if isComplete || acc.count > 65_536 {
                conn.cancel()
            } else {
                self.readHttpRequest(conn: conn, buffer: acc)
            }
        }
    }

    private func dispatchProxyRequest(conn: NWConnection, headerData: Data) {
        guard let raw = String(data: headerData, encoding: .utf8) else {
            sendSimpleError(conn: conn, status: 400, message: "Bad request")
            return
        }
        let lines = raw.components(separatedBy: "\r\n")
        guard let reqLine = lines.first else {
            sendSimpleError(conn: conn, status: 400, message: "Empty request")
            return
        }
        let parts = reqLine.split(separator: " ")
        guard parts.count >= 2 else {
            sendSimpleError(conn: conn, status: 400, message: "Malformed request")
            return
        }
        let method = String(parts[0]).uppercased()
        let pathAndQuery = String(parts[1])
        guard let comps = URLComponents(string: "http://127.0.0.1\(pathAndQuery)") else {
            sendSimpleError(conn: conn, status: 400, message: "Invalid request URL")
            return
        }
        let sid = comps.queryItems?.first(where: { $0.name == "sid" })?.value ?? "default"

        // Handle local TS->HLS segment request (/seg.ts?sid=...&seq=...)
        if comps.path == "/seg.ts" {
            let seqStr = comps.queryItems?.first(where: { $0.name == "seq" })?.value ?? ""
            guard let seq = Int(seqStr) else {
                sendSimpleError(conn: conn, status: 400, message: "Missing seq")
                return
            }
            lock.lock()
            let stream = tsStreamsBySession[sid]
            lock.unlock()
            guard let data = stream?.segmentData(sequence: seq) else {
                sendSimpleError(conn: conn, status: 404, message: "Segment expired")
                return
            }
            let hdr = buildHeaderBytes(status: 200, contentType: "video/mp2t", contentLength: Int64(data.count), contentRange: nil, acceptRanges: nil, noCache: true)
            var payload = hdr
            payload.append(data)
            conn.send(content: payload, completion: .contentProcessed { _ in
                conn.cancel()
            })
            return
        }

        // Handle live playlist HEAD probe without opening a throwaway upstream socket (avoids HTTP 405 & 1-conn drops)
        let isLiveHint = comps.queryItems?.first(where: { $0.name == "live" })?.value == "1"
        if isLiveHint && method == "HEAD" {
            let hdr = buildHeaderBytes(status: 200, contentType: "application/vnd.apple.mpegurl", contentLength: nil, contentRange: nil, acceptRanges: "none", noCache: true)
            conn.send(content: hdr, completion: .contentProcessed { _ in
                conn.cancel()
            })
            return
        }

        // Handle live playlist poll for an already-running TS->HLS upstream stream (keeps 1 connection!)
        if isLiveHint && comps.path == "/stream.m3u8" {
            lock.lock()
            let existing = tsStreamsBySession[sid]
            lock.unlock()
            if let existing = existing {
                responseQueue.async { [weak self] in
                    guard let self = self else { return }
                    let text = existing.currentPlaylist() ?? existing.waitForInitialPlaylist(timeoutSec: 5.0).playlist
                    if let bodyStr = text {
                        let body = Data(bodyStr.utf8)
                        let hdr = self.buildHeaderBytes(status: 200, contentType: "application/vnd.apple.mpegurl", contentLength: Int64(body.count), contentRange: nil, acceptRanges: nil, noCache: true)
                        var payload = hdr
                        payload.append(body)
                        conn.send(content: payload, completion: .contentProcessed { _ in
                            conn.cancel()
                        })
                    } else {
                        self.sendSimpleError(conn: conn, status: 502, message: existing.lastError() ?? "Live stream ended")
                    }
                }
                return
            }
        }

        let targetUrl: URL
        if comps.path == "/hlsseg.ts" || comps.path == "/hlsseg.m4s" {
            let seqStr = comps.queryItems?.first(where: { $0.name == "seq" })?.value ?? ""
            guard let seq = Int(seqStr) else {
                sendSimpleError(conn: conn, status: 400, message: "Missing seq")
                return
            }
            lock.lock()
            let mapped = hlsSeqUrlsBySession[sid]?[seq]
            lock.unlock()
            guard let resolved = mapped else {
                sendSimpleError(conn: conn, status: 404, message: "HLS segment expired")
                return
            }
            targetUrl = resolved
        } else {
            guard let targetStr = comps.queryItems?.first(where: { $0.name == "url" })?.value,
                  let resolved = URL(string: targetStr) else {
                sendSimpleError(conn: conn, status: 400, message: "Missing upstream URL")
                return
            }
            targetUrl = resolved
        }

        var rangeHeader: String?
        for line in lines.dropFirst() {
            if let colon = line.firstIndex(of: ":") {
                let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                if name == "range" {
                    rangeHeader = value
                }
            }
        }

        lock.lock()
        let settings = sessionSettings[sid] ?? AppSettings()
        lock.unlock()

        let headers = NetworkClient.buildStreamHeaders(settings: settings)
        var req = URLRequest(url: targetUrl, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        // Always send GET upstream (matching Android ExoPlayer): IPTV panels return HTTP 405 to HEAD requests
        req.httpMethod = "GET"
        let isM3u8Target = targetUrl.pathExtension.lowercased() == "m3u8"
        for (k, v) in headers {
            req.setValue(v, forHTTPHeaderField: k)
        }
        // Never forward byte Range headers for live or .m3u8 playlist fetches so AVPlayer never truncates
        if !isM3u8Target && !isLiveHint, let r = rangeHeader, !r.isEmpty {
            req.setValue(r, forHTTPHeaderField: "Range")
        }

        let session = settings.allowInsecureTls ? insecureStreamSession! : strictStreamSession!
        let task = session.dataTask(with: req)
        let state = ProxyTaskState(
            sessionId: sid,
            connection: conn,
            requestHeaders: headers,
            isHead: method == "HEAD",
            rangeHeader: (isM3u8Target || isLiveHint) ? nil : rangeHeader,
            isLiveHint: isLiveHint,
            initialUrl: targetUrl
        )
        state.task = task

        lock.lock()
        activeStates[task.taskIdentifier] = state
        activeTaskIdsBySession[sid, default: []].insert(task.taskIdentifier)
        lock.unlock()

        conn.stateUpdateHandler = { [weak self, weak task] st in
            guard let self = self else { return }
            if case .cancelled = st {
                // If this connection handed off to a background TS->HLS segmenter, keep upstream alive!
                if let id = task?.taskIdentifier, let s = self.getState(taskId: id), s.tsStream != nil {
                    return
                }
                task?.cancel()
                if let id = task?.taskIdentifier {
                    self.removeState(taskId: id)
                }
            } else if case .failed = st {
                if let id = task?.taskIdentifier, let s = self.getState(taskId: id), s.tsStream != nil {
                    return
                }
                task?.cancel()
                if let id = task?.taskIdentifier {
                    self.removeState(taskId: id)
                }
            }
        }

        task.resume()
    }

    private func getState(taskId: Int) -> ProxyTaskState? {
        lock.lock()
        defer { lock.unlock() }
        return activeStates[taskId]
    }

    private func removeState(taskId: Int) {
        lock.lock()
        if let st = activeStates.removeValue(forKey: taskId) {
            st.cancelled = true
            if var ids = activeTaskIdsBySession[st.sessionId] {
                ids.remove(taskId)
                if ids.isEmpty {
                    activeTaskIdsBySession.removeValue(forKey: st.sessionId)
                } else {
                    activeTaskIdsBySession[st.sessionId] = ids
                }
            }
        }
        lock.unlock()
    }

    private func sendSimpleError(conn: NWConnection, status: Int, message: String) {
        let body = Data(message.utf8)
        let head = "HTTP/1.1 \(status) Error\r\nContent-Type: text/plain\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        var payload = Data(head.utf8)
        payload.append(body)
        conn.send(content: payload, completion: .contentProcessed { _ in
            conn.cancel()
        })
    }

    private func buildHeaderBytes(
        status: Int,
        contentType: String,
        contentLength: Int64?,
        contentRange: String?,
        acceptRanges: String?,
        noCache: Bool = false
    ) -> Data {
        let reason = HTTPURLResponse.localizedString(forStatusCode: status).capitalized
        var s = "HTTP/1.1 \(status) \(reason)\r\n"
        s += "Content-Type: \(contentType)\r\n"
        if let len = contentLength, len >= 0 {
            s += "Content-Length: \(len)\r\n"
        }
        if let cr = contentRange, !cr.isEmpty {
            s += "Content-Range: \(cr)\r\n"
        }
        if let ar = acceptRanges, !ar.isEmpty {
            s += "Accept-Ranges: \(ar)\r\n"
        }
        if noCache {
            s += "Cache-Control: no-cache, no-store\r\n"
        }
        s += "Connection: close\r\n\r\n"
        return Data(s.utf8)
    }

    private func rewriteHlsPlaylist(_ text: String, baseUrl: URL, sessionId: String) -> String {
        guard let port = currentPortIfReady() else { return text }
        let encodedSid = sessionId.addingPercentEncoding(withAllowedCharacters: strictQueryAllowed) ?? sessionId

        let proxify: (String) -> String = { rawRef in
            let trimmed = rawRef.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  let resolved = URL(string: trimmed, relativeTo: baseUrl)?.absoluteURL,
                  let scheme = resolved.scheme?.lowercased(),
                  scheme == "http" || scheme == "https",
                  let enc = resolved.absoluteString.addingPercentEncoding(withAllowedCharacters: self.strictQueryAllowed) else {
                return rawRef
            }
            let segPath = self.streamPathWithExtension(for: resolved, isLive: false)
            return "http://127.0.0.1:\(port)\(segPath)?sid=\(encodedSid)&live=0&url=\(enc)"
        }

        let lines = text.components(separatedBy: .newlines)
        let isMaster = lines.contains { $0.trimmingCharacters(in: .whitespaces).hasPrefix("#EXT-X-STREAM-INF") }
        let isVodEnd = lines.contains { $0.trimmingCharacters(in: .whitespaces).hasPrefix("#EXT-X-ENDLIST") }
        let isLiveMediaPlaylist = !isMaster && !isVodEnd && lines.contains { $0.trimmingCharacters(in: .whitespaces).hasPrefix("#EXTINF:") }

        var mediaSeq = 0
        if isLiveMediaPlaylist {
            for line in lines {
                let t = line.trimmingCharacters(in: .whitespaces)
                if t.hasPrefix("#EXT-X-MEDIA-SEQUENCE:"),
                   let val = Int(t.dropFirst("#EXT-X-MEDIA-SEQUENCE:".count).trimmingCharacters(in: .whitespaces)) {
                    mediaSeq = val
                    break
                }
            }
        }

        var nextSegOffset = 0
        let rewritten = lines.map { line -> String in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { return line }
            if trimmed.hasPrefix("#") {
                guard let match = Self.hlsUriRegex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                      let r = Range(match.range(at: 1), in: line) else {
                    return line
                }
                let originalUri = String(line[r])
                let newUri = proxify(originalUri)
                return line.replacingCharacters(in: r, with: newUri)
            }
            if isLiveMediaPlaylist,
               let resolved = URL(string: trimmed, relativeTo: baseUrl)?.absoluteURL,
               let scheme = resolved.scheme?.lowercased(),
               scheme == "http" || scheme == "https" {
                let seq = mediaSeq + nextSegOffset
                nextSegOffset += 1
                lock.lock()
                var seqMap = hlsSeqUrlsBySession[sessionId] ?? [:]
                if seqMap[seq] == nil {
                    seqMap[seq] = resolved
                }
                if seqMap.count > 60 {
                    let keepKeys = seqMap.keys.sorted().suffix(40)
                    seqMap = Dictionary(uniqueKeysWithValues: keepKeys.compactMap { k in seqMap[k].map { (k, $0) } })
                }
                hlsSeqUrlsBySession[sessionId] = seqMap
                lock.unlock()
                // Return a byte-for-byte stable URL per MEDIA-SEQUENCE so AVPlayer never throws CoreMediaErrorDomain -12312
                // when IPTV load balancers rotate segment edge hosts or query tokens across playlist polls.
                let ext = resolved.pathExtension.lowercased() == "m4s" ? "m4s" : "ts"
                return "http://127.0.0.1:\(port)/hlsseg.\(ext)?sid=\(encodedSid)&seq=\(seq)"
            }
            return proxify(trimmed)
        }
        return rewritten.joined(separator: "\n")
    }

    private func currentPortIfReady() -> UInt16? {
        lock.lock()
        defer { lock.unlock() }
        return (ready && port > 0) ? port : nil
    }

    // MARK: - URLSessionDataDelegate

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        if session === insecureStreamSession,
           challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
            return
        }
        completionHandler(.performDefaultHandling, nil)
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let st = getState(taskId: task.taskIdentifier), !st.cancelled else {
            completionHandler(nil)
            return
        }
        var nextReq = request
        for (k, v) in st.requestHeaders {
            nextReq.setValue(v, forHTTPHeaderField: k)
        }
        if let r = st.rangeHeader, !r.isEmpty {
            nextReq.setValue(r, forHTTPHeaderField: "Range")
        }
        if let nextUrl = nextReq.url {
            st.finalUrl = nextUrl
        }
        completionHandler(nextReq)
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let st = getState(taskId: dataTask.taskIdentifier), !st.cancelled else {
            completionHandler(.cancel)
            return
        }
        if let http = response as? HTTPURLResponse {
            st.upstreamResponse = http
            if let u = http.url { st.finalUrl = u }
            let ct = http.value(forHTTPHeaderField: "Content-Type") ?? "unknown"
            recordDiag("HTTP \(http.statusCode) \(ct)", for: st.sessionId)
            if http.statusCode >= 400 {
                let reason = HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
                recordError("HTTP \(http.statusCode) \(reason)", for: st.sessionId)
            }
            if st.isHead {
                let ct = http.value(forHTTPHeaderField: "Content-Type") ?? "application/octet-stream"
                let len = http.value(forHTTPHeaderField: "Content-Length").flatMap { Int64($0) }
                let hdr = buildHeaderBytes(
                    status: http.statusCode,
                    contentType: ct,
                    contentLength: len,
                    contentRange: http.value(forHTTPHeaderField: "Content-Range"),
                    acceptRanges: http.value(forHTTPHeaderField: "Accept-Ranges") ?? "bytes"
                )
                st.sentHeaders = true
                st.decidedMode = true
                st.connection.send(content: hdr, completion: .contentProcessed { _ in
                    st.connection.cancel()
                })
                completionHandler(.cancel)
                return
            }
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let st = getState(taskId: dataTask.taskIdentifier), !st.cancelled else { return }

        if !st.decidedMode {
            let http = st.upstreamResponse
            let status = http?.statusCode ?? 200
            let ct = (http?.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            let firstByte = data.first ?? 0
            let prefixText = String(decoding: data.prefix(16), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            let looksLikeMpegTs = status < 400 && ((firstByte == 0x47 && (data.count <= 188 || data[data.index(data.startIndex, offsetBy: 188)] == 0x47)) || ct.contains("mp2t") || ct.contains("mpeg-ts"))
            let looksLikeHls = prefixText.hasPrefix("#EXTM3U")
            let hintHls = (ct.contains("mpegurl") || st.finalUrl.path.lowercased().hasSuffix(".m3u8")) && !looksLikeMpegTs

            st.decidedMode = true

            // Transparently convert raw live MPEG-TS streams into HLS playlists + .ts chunks for AVPlayer!
            if st.isLiveHint && looksLikeMpegTs {
                let segStream = TsToHlsStream(sessionId: st.sessionId)
                segStream.upstreamTask = dataTask
                st.tsStream = segStream
                lock.lock()
                tsStreamsBySession[st.sessionId] = segStream
                lock.unlock()
                segStream.append(data)

                let replyConn = st.connection
                recordDiag("HTTP \(status) TS->HLS buffering", for: st.sessionId)
                responseQueue.async { [weak self] in
                    guard let self = self else { return }
                    let res = segStream.waitForInitialPlaylist(timeoutSec: 12.0)
                    st.sentHeaders = true
                    if let playlist = res.playlist {
                        self.recordDiag("HTTP 200 TS->HLS (\(segStream.currentSegmentCount()) segs)", for: st.sessionId)
                        let body = Data(playlist.utf8)
                        let hdr = self.buildHeaderBytes(
                            status: 200,
                            contentType: "application/vnd.apple.mpegurl",
                            contentLength: Int64(body.count),
                            contentRange: nil,
                            acceptRanges: nil,
                            noCache: true
                        )
                        var payload = hdr
                        payload.append(body)
                        replyConn.send(content: payload, completion: .contentProcessed { _ in
                            replyConn.cancel()
                        })
                    } else {
                        let errMsg = res.error ?? "Failed to segment MPEG-TS stream"
                        self.recordError(errMsg, for: st.sessionId)
                        self.sendSimpleError(conn: replyConn, status: 502, message: errMsg)
                        segStream.cancel()
                    }
                }
                return
            }

            st.isHlsPlaylist = status < 400 && (looksLikeHls || (hintHls && !ct.contains("text/html")))

            if st.isHlsPlaylist {
                st.hlsBuffer.append(data)
                if st.hlsBuffer.count > 2 * 1024 * 1024 {
                    st.isHlsPlaylist = false
                    let hdr = buildHeaderBytes(status: status, contentType: "video/mp2t", contentLength: nil, contentRange: nil, acceptRanges: nil)
                    st.sentHeaders = true
                    var firstPacket = hdr
                    firstPacket.append(st.hlsBuffer)
                    st.hlsBuffer.removeAll(keepingCapacity: false)
                    st.connection.send(content: firstPacket, completion: .contentProcessed { _ in })
                }
                return
            } else {
                if ct.contains("text/html") && !looksLikeHls && !looksLikeMpegTs {
                    let snippet = String(decoding: data.prefix(120), as: UTF8.self)
                        .replacingOccurrences(of: "\r", with: " ")
                        .replacingOccurrences(of: "\n", with: " ")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    let msg = snippet.isEmpty ? "HTTP \(status) empty HTML response" : "HTTP \(status) HTML: \(String(snippet.prefix(80)))"
                    recordError(msg, for: st.sessionId)
                }
                let rawCt = looksLikeMpegTs
                    ? "video/mp2t"
                    : (http?.value(forHTTPHeaderField: "Content-Type") ?? "application/octet-stream")
                let lenVal = http?.value(forHTTPHeaderField: "Content-Length").flatMap { Int64($0) }
                let hdr = buildHeaderBytes(
                    status: status,
                    contentType: rawCt,
                    contentLength: lenVal,
                    contentRange: http?.value(forHTTPHeaderField: "Content-Range"),
                    acceptRanges: http?.value(forHTTPHeaderField: "Accept-Ranges")
                )
                st.sentHeaders = true
                var firstPacket = hdr
                firstPacket.append(data)
                st.connection.send(content: firstPacket, completion: .contentProcessed { err in
                    if err != nil {
                        dataTask.cancel()
                    }
                })
                return
            }
        }

        if let segStream = st.tsStream {
            segStream.append(data)
            return
        }

        if st.isHlsPlaylist {
            st.hlsBuffer.append(data)
            return
        }

        st.connection.send(content: data, completion: .contentProcessed { err in
            if err != nil {
                dataTask.cancel()
            }
        })
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let taskId = task.taskIdentifier
        guard let st = getState(taskId: taskId) else { return }
        defer { removeState(taskId: taskId) }

        if let segStream = st.tsStream {
            let errText: String?
            if let err = error, (err as NSError).code != NSURLErrorCancelled {
                errText = (err as NSError).localizedDescription
                recordError(errText!, for: st.sessionId)
            } else {
                errText = nil
            }
            segStream.finish(error: errText)
            return
        }

        if st.cancelled {
            st.connection.cancel()
            return
        }

        if let err = error {
            let ns = err as NSError
            if ns.code != NSURLErrorCancelled {
                recordError(ns.localizedDescription, for: st.sessionId)
            }
            if !st.sentHeaders {
                sendSimpleError(conn: st.connection, status: 502, message: ns.localizedDescription)
            } else {
                st.connection.cancel()
            }
            return
        }

        if st.isHlsPlaylist && !st.sentHeaders {
            let status = st.upstreamResponse?.statusCode ?? 200
            let rawText = String(data: st.hlsBuffer, encoding: .utf8) ?? String(data: st.hlsBuffer, encoding: .isoLatin1) ?? ""
            let rewritten = rewriteHlsPlaylist(rawText, baseUrl: st.finalUrl, sessionId: st.sessionId)
            let body = Data(rewritten.utf8)
            recordDiag("HTTP \(status) HLS \(body.count)B", for: st.sessionId)
            let hdr = buildHeaderBytes(
                status: status,
                contentType: "application/vnd.apple.mpegurl",
                contentLength: Int64(body.count),
                contentRange: nil,
                acceptRanges: nil,
                noCache: true
            )
            var payload = hdr
            payload.append(body)
            st.sentHeaders = true
            st.connection.send(content: payload, completion: .contentProcessed { _ in
                st.connection.cancel()
            })
            return
        }

        if !st.sentHeaders, let http = st.upstreamResponse {
            let ct = http.value(forHTTPHeaderField: "Content-Type") ?? "application/octet-stream"
            if ct.lowercased().contains("text/html") || http.statusCode == 200 {
                recordError("HTTP \(http.statusCode) empty body (\(ct))", for: st.sessionId)
            }
            let hdr = buildHeaderBytes(status: http.statusCode, contentType: ct, contentLength: 0, contentRange: nil, acceptRanges: nil)
            st.connection.send(content: hdr, completion: .contentProcessed { _ in
                st.connection.cancel()
            })
            return
        }

        st.connection.send(content: Data(), isComplete: true, completion: .contentProcessed { _ in
            st.connection.cancel()
        })
    }
}
