import Foundation
import Darwin
#if canImport(UIKit)
import UIKit
#endif

/// Pure-Swift live MPEG-TS -> HLS sliding-window segmenter (zero third-party deps).
/// Used when native AVPlayer consumes raw MPEG-TS streams (e.g. without MobileVLCKit or when
/// an `.m3u8` URL unexpectedly serves raw `0x47` TS bytes). Emits Segment 0 rapidly (~1.0s)
/// after capturing PAT/PMT + keyframe so playback begins immediately.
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
        if currentSeg.count >= 188 * 12 {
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

    func waitForInitialPlaylist(timeoutSec: TimeInterval = 7.0) -> (playlist: String?, error: String?) {
        let deadline = Date().addingTimeInterval(timeoutSec)
        while true {
            lock.lock()
            let ready = !segments.isEmpty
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
            _ = sem.wait(timeout: .now() + min(remaining, 0.35))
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
        let window = Array(segments.suffix(5))
        let firstSeq = window.first?.sequence ?? 0
        let maxDur = window.map(\.duration).max() ?? 1.5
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
        if isVideoPkt && (afc == 1 || afc == 3) {
            if pusi {
                pts = parsePesPtsLocked(pkt, payloadOffset: payloadOffset)
            }
            if !isKeyframe {
                isKeyframe = looksLikeVideoKeyframeLocked(pkt, payloadOffset: payloadOffset)
            }
        }

        // Wait until PAT/PMT and an IDR/SPS keyframe arrive so Segment 0 decodes immediately without green/black frames
        if patPacket == nil || pmtPacket == nil {
            preSyncDropped += 1
            if preSyncDropped < 1200 {
                return
            }
        }
        if !startedOnKeyframe && videoPid > 0 {
            if isKeyframe {
                startedOnKeyframe = true
            } else {
                preSyncDropped += 1
                if preSyncDropped < 8_000 {
                    return
                }
                startedOnKeyframe = true
            }
        }

        let durSoFar = currentDurationLocked(nextPts: pts)
        let minFirstDur = segments.isEmpty ? 0.75 : 1.0
        let canCutOnKeyframe = isKeyframe && durSoFar >= minFirstDur && currentSeg.count >= 188 * 80
        let forceCut = durSoFar >= (segments.isEmpty ? 1.4 : 1.8) || currentSeg.count >= 3_500_000

        if (canCutOnKeyframe || forceCut) && currentSeg.count >= 188 * 20 {
            emitCurrentSegmentLocked()
        }

        if currentSeg.isEmpty {
            if let pat = patPacket { currentSeg.append(pat) }
            if let pmt = pmtPacket { currentSeg.append(pmt) }
            currentSegStartWall = Date()
            currentSegStartPts = pts
            currentSegLastPts = pts
        } else if let p = pts {
            if currentSegStartPts == nil { currentSegStartPts = p }
            currentSegLastPts = p
        }

        currentSeg.append(contentsOf: pkt)
    }

    private func looksLikeVideoKeyframeLocked(_ pkt: Data.SubSequence, payloadOffset: Int) -> Bool {
        let base = pkt.startIndex
        var i = payloadOffset
        while i + 4 <= 188 {
            let b0 = pkt[pkt.index(base, offsetBy: i)]
            let b1 = pkt[pkt.index(base, offsetBy: i + 1)]
            let b2 = pkt[pkt.index(base, offsetBy: i + 2)]
            if b0 == 0x00 && b1 == 0x00 && b2 == 0x01 {
                let nal = pkt[pkt.index(base, offsetBy: i + 3)]
                let h264Type = nal & 0x1F
                let hevcType = (nal >> 1) & 0x3F
                if h264Type == 5 || h264Type == 7 || hevcType == 19 || hevcType == 20 || hevcType == 21 || hevcType == 32 || hevcType == 33 {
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
        if segments.count > 12 {
            segments.removeFirst(segments.count - 12)
        }
        currentSeg = Data()
        currentSegStartPts = nil
        currentSegLastPts = nil
        currentSegStartWall = Date()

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

/// Loopback-only (`127.0.0.1`) POSIX BSD TCP pass-through proxy backed by URLSession.
/// - Runs delegate callbacks on a concurrent OperationQueue so slow/paused sockets never deadlock other requests.
/// - Automatically detects & repairs revoked sockets after app background/lock (`ECONNABORTED`, `ENOTSOCK`, etc.).
/// - Sends exact Android headers, preserves them + session cookies across 301/302/307/308 redirects,
///   honors `allowInsecureTls`, answers live `HEAD` locally, detects 0-segment HLS stubs immediately,
///   and streams raw MPEG-TS directly to MobileVLCKit or via fast TsToHlsStream to AVPlayer.
final class LocalStreamProxy: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    static let shared = LocalStreamProxy()

    private let acceptQueue = DispatchQueue(label: "com.bindaas.localproxy.accept")
    private let clientQueue = DispatchQueue(label: "com.bindaas.localproxy.client", attributes: .concurrent)
    private let delegateQueue: OperationQueue = {
        let q = OperationQueue()
        q.name = "com.bindaas.localproxy.urlsession"
        // Must be serial (1) so URLSession delivers response -> data -> completion in strict FIFO order;
        // actual socket writes run off this queue on each task's private serial workQueue so nothing ever blocks.
        q.maxConcurrentOperationCount = 1
        q.qualityOfService = .userInitiated
        return q
    }()
    private let lock = NSLock()
    private var serverFd: Int32 = -1
    private var port: UInt16 = 0
    private var acceptLoopRunning = false

    private var strictStreamSession: URLSession!
    private var insecureStreamSession: URLSession!

    private var activeStates: [Int: ProxyTaskState] = [:]
    private var activeTaskIdsBySession: [String: Set<Int>] = [:]
    private var tsStreamsBySession: [String: TsToHlsStream] = [:]
    private var hlsSegUrlsBySession: [String: [String: URL]] = [:]
    private var hlsSegOrderBySession: [String: [String]] = [:]
    private var sessionCookies: [String: [String: String]] = [:]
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
        let workQueue: DispatchQueue
        private let stateLock = NSLock()
        private var clientFd: Int32
        private var fdClosed = false
        let requestHeaders: [String: String]
        let isHead: Bool
        let rangeHeader: String?
        let isLiveHint: Bool
        let segmentTsForAvPlayer: Bool
        let forceCleanVlcUa: Bool
        var upstreamResponse: HTTPURLResponse?
        var finalUrl: URL
        var decidedMode = false
        var isHlsPlaylist = false
        var tsStream: TsToHlsStream?
        var sentHeaders = false
        var probeBuffer = Data()
        var hlsBuffer = Data()
        var queuedBytes = 0
        var taskSuspended = false
        var cancelled = false
        weak var task: URLSessionDataTask?

        init(
            taskId: Int,
            sessionId: String,
            clientFd: Int32,
            requestHeaders: [String: String],
            isHead: Bool,
            rangeHeader: String?,
            isLiveHint: Bool,
            segmentTsForAvPlayer: Bool,
            forceCleanVlcUa: Bool,
            initialUrl: URL
        ) {
            self.workQueue = DispatchQueue(label: "com.bindaas.localproxy.task.\(taskId)")
            self.sessionId = sessionId
            self.clientFd = clientFd
            self.requestHeaders = requestHeaders
            self.isHead = isHead
            self.rangeHeader = rangeHeader
            self.isLiveHint = isLiveHint
            self.segmentTsForAvPlayer = segmentTsForAvPlayer
            self.forceCleanVlcUa = forceCleanVlcUa
            self.finalUrl = initialUrl
        }

        func withLock<T>(_ body: () -> T) -> T {
            stateLock.lock()
            defer { stateLock.unlock() }
            return body()
        }

        @discardableResult
        func write(_ data: Data) -> Bool {
            stateLock.lock()
            let fd = clientFd
            let closed = fdClosed
            stateLock.unlock()
            guard !closed && fd >= 0 else { return false }
            return LocalStreamProxy.writeAll(fd: fd, data: data)
        }

        func closeSocket() {
            stateLock.lock()
            if !fdClosed && clientFd >= 0 {
                fdClosed = true
                let fd = clientFd
                clientFd = -1
                stateLock.unlock()
                Darwin.shutdown(fd, SHUT_RDWR)
                Darwin.close(fd)
            } else {
                stateLock.unlock()
            }
        }
    }

    private override init() {
        super.init()

        let strictCfg = URLSessionConfiguration.ephemeral
        strictCfg.timeoutIntervalForRequest = 18
        strictCfg.timeoutIntervalForResource = 86_400
        strictCfg.httpMaximumConnectionsPerHost = 12
        strictCfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        strictCfg.httpShouldSetCookies = false
        strictCfg.httpCookieAcceptPolicy = .never
        strictCfg.httpAdditionalHeaders = ["Accept-Encoding": "gzip, deflate"]
        strictCfg.urlCache = nil
        strictStreamSession = URLSession(configuration: strictCfg, delegate: self, delegateQueue: delegateQueue)

        let insecureCfg = URLSessionConfiguration.ephemeral
        insecureCfg.timeoutIntervalForRequest = 18
        insecureCfg.timeoutIntervalForResource = 86_400
        insecureCfg.httpMaximumConnectionsPerHost = 12
        insecureCfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        insecureCfg.httpShouldSetCookies = false
        insecureCfg.httpCookieAcceptPolicy = .never
        insecureCfg.httpAdditionalHeaders = ["Accept-Encoding": "gzip, deflate"]
        insecureCfg.urlCache = nil
        insecureStreamSession = URLSession(configuration: insecureCfg, delegate: self, delegateQueue: delegateQueue)

        #if canImport(UIKit)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAppDidBecomeActive),
            name: UIApplication.didBecomeActiveNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAppDidBecomeActive),
            name: UIApplication.willEnterForegroundNotification,
            object: nil
        )
        #endif
    }

    @objc private func handleAppDidBecomeActive() {
        clientQueue.async { [weak self] in
            self?.ensureListenerHealthy()
        }
    }

    /// Probes the loopback listening socket and rebinds immediately if iOS suspended/revoked it.
    func ensureListenerHealthy() {
        lock.lock()
        let curFd = serverFd
        let curPort = port
        let running = acceptLoopRunning
        lock.unlock()

        guard curFd >= 0 && curPort > 0 && running else {
            _ = startIfNeeded()
            return
        }

        var soErr: Int32 = 0
        var soLen = socklen_t(MemoryLayout<Int32>.size)
        let gsRes = getsockopt(curFd, SOL_SOCKET, SO_ERROR, &soErr, &soLen)
        if gsRes != 0 || soErr != 0 || !probeLoopbackConnect(port: curPort) {
            resetDeadListener(expectedFd: curFd)
            _ = startIfNeeded()
        }
    }

    private func probeLoopbackConnect(port targetPort: UInt16) -> Bool {
        let pfd = Darwin.socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard pfd >= 0 else { return false }
        defer { Darwin.close(pfd) }
        var yes: Int32 = 1
        setsockopt(pfd, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
        var tv = timeval(tv_sec: 1, tv_usec: 0)
        setsockopt(pfd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = targetPort.bigEndian
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let res = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.connect(pfd, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return res == 0
    }

    private func resetDeadListener(expectedFd: Int32) {
        lock.lock()
        let shouldClose = (serverFd == expectedFd && expectedFd >= 0)
        if shouldClose {
            serverFd = -1
            port = 0
            acceptLoopRunning = false
        }
        lock.unlock()
        if shouldClose {
            Darwin.shutdown(expectedFd, SHUT_RDWR)
            Darwin.close(expectedFd)
        }
    }

    @discardableResult
    func startIfNeeded() -> UInt16 {
        lock.lock()
        if serverFd >= 0 && port > 0 && acceptLoopRunning {
            var soErr: Int32 = 0
            var soLen = socklen_t(MemoryLayout<Int32>.size)
            if getsockopt(serverFd, SOL_SOCKET, SO_ERROR, &soErr, &soLen) == 0 && soErr == 0 {
                let p = port
                lock.unlock()
                return p
            }
            let deadFd = serverFd
            serverFd = -1
            port = 0
            acceptLoopRunning = false
            lock.unlock()
            Darwin.close(deadFd)
            lock.lock()
        }

        let fd = Darwin.socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard fd >= 0 else {
            lock.unlock()
            return 0
        }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let bindRes = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.bind(fd, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindRes == 0, Darwin.listen(fd, 128) == 0 else {
            Darwin.close(fd)
            lock.unlock()
            return 0
        }

        var boundAddr = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameRes = withUnsafeMutablePointer(to: &boundAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.getsockname(fd, sa, &len)
            }
        }
        guard nameRes == 0 else {
            Darwin.close(fd)
            lock.unlock()
            return 0
        }
        let assignedPort = UInt16(bigEndian: boundAddr.sin_port)
        self.serverFd = fd
        self.port = assignedPort
        self.acceptLoopRunning = true
        lock.unlock()

        acceptQueue.async { [weak self] in
            self?.runAcceptLoop(listenFd: fd)
        }
        return assignedPort
    }

    private func runAcceptLoop(listenFd: Int32) {
        while true {
            var clientAddr = sockaddr_in()
            var clientLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let clientFd = withUnsafeMutablePointer(to: &clientAddr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    Darwin.accept(listenFd, sa, &clientLen)
                }
            }
            if clientFd < 0 {
                let err = errno
                if err == EINTR { continue }
                if err == EAGAIN || err == EWOULDBLOCK {
                    usleep(10_000)
                    continue
                }
                // Fatal / iOS-revoked socket (EBADF, EINVAL, ECONNABORTED, ENOTSOCK, ENOTCONN, etc.)
                resetDeadListener(expectedFd: listenFd)
                return
            }
            var yes: Int32 = 1
            setsockopt(clientFd, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
            setsockopt(clientFd, IPPROTO_TCP, TCP_NODELAY, &yes, socklen_t(MemoryLayout<Int32>.size))
            var rcvTv = timeval(tv_sec: 15, tv_usec: 0)
            var sndTv = timeval(tv_sec: 6, tv_usec: 0)
            setsockopt(clientFd, SOL_SOCKET, SO_RCVTIMEO, &rcvTv, socklen_t(MemoryLayout<timeval>.size))
            setsockopt(clientFd, SOL_SOCKET, SO_SNDTIMEO, &sndTv, socklen_t(MemoryLayout<timeval>.size))

            clientQueue.async { [weak self] in
                self?.handleClientSocket(clientFd)
            }
        }
    }

    private static func writeAll(fd: Int32, data: Data) -> Bool {
        if data.isEmpty { return true }
        return data.withUnsafeBytes { rawBuf -> Bool in
            guard let base = rawBuf.baseAddress else { return true }
            var sent = 0
            let total = data.count
            while sent < total {
                let n = Darwin.send(fd, base.advanced(by: sent), total - sent, 0)
                if n > 0 {
                    sent += n
                } else if n < 0 && errno == EINTR {
                    continue
                } else {
                    return false
                }
            }
            return true
        }
    }

    private static func closeRaw(_ fd: Int32) {
        if fd >= 0 {
            Darwin.shutdown(fd, SHUT_RDWR)
            Darwin.close(fd)
        }
    }

    private func streamPathWithExtension(for url: URL, isLive: Bool, segmentTsForAvPlayer: Bool) -> String {
        let ext = url.pathExtension.lowercased()
        if segmentTsForAvPlayer && (ext == "ts" || ext == "m2ts" || (isLive && ext.isEmpty)) {
            return "/stream.m3u8"
        }
        let allowed = ["m3u8", "ts", "m2ts", "mp4", "m4v", "mov", "mkv", "avi", "flv", "wmv", "webm", "mp3", "aac"]
        if allowed.contains(ext) {
            return "/stream.\(ext)"
        }
        return "/stream"
    }

    func proxiedUrl(
        for originalUrl: URL,
        settings: AppSettings,
        sessionId: String,
        isLive: Bool = false,
        segmentTsForAvPlayer: Bool = true,
        forceCleanVlcUa: Bool = false
    ) -> URL {
        let scheme = originalUrl.scheme?.lowercased() ?? ""
        guard scheme == "http" || scheme == "https" else {
            return originalUrl
        }
        let p = startIfNeeded()
        if (originalUrl.host == "127.0.0.1" || originalUrl.host == "localhost"),
           let urlPort = originalUrl.port,
           urlPort == Int(p) {
            return originalUrl
        }
        let path = streamPathWithExtension(for: originalUrl, isLive: isLive, segmentTsForAvPlayer: segmentTsForAvPlayer)
        let liveFlag = isLive ? "1" : "0"
        let segFlag = segmentTsForAvPlayer ? "1" : "0"
        let uaFlag = forceCleanVlcUa ? "vlc" : "def"
        guard p > 0,
              let encoded = originalUrl.absoluteString.addingPercentEncoding(withAllowedCharacters: strictQueryAllowed),
              let encodedSid = sessionId.addingPercentEncoding(withAllowedCharacters: strictQueryAllowed),
              let local = URL(string: "http://127.0.0.1:\(p)\(path)?sid=\(encodedSid)&live=\(liveFlag)&seg=\(segFlag)&ua=\(uaFlag)&url=\(encoded)") else {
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
                st.withLock { st.cancelled = true }
                statesToClose.append(st)
            }
        }
        let tsStream = tsStreamsBySession.removeValue(forKey: sessionId)
        hlsSegUrlsBySession.removeValue(forKey: sessionId)
        hlsSegOrderBySession.removeValue(forKey: sessionId)
        sessionCookies.removeValue(forKey: sessionId)
        lastErrors.removeValue(forKey: sessionId)
        lastDiags.removeValue(forKey: sessionId)
        sessionSettings.removeValue(forKey: sessionId)
        lock.unlock()

        tsStream?.cancel()
        for st in statesToClose {
            st.task?.cancel()
            st.closeSocket()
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

    private func storeCookies(from response: HTTPURLResponse, url: URL, sessionId: String) {
        var headerMap: [String: String] = [:]
        for (k, v) in response.allHeaderFields {
            if let ks = k as? String, let vs = v as? String {
                headerMap[ks] = vs
            }
        }
        let parsed = HTTPCookie.cookies(withResponseHeaderFields: headerMap, for: url)
        guard !parsed.isEmpty else { return }
        lock.lock()
        var map = sessionCookies[sessionId] ?? [:]
        for cookie in parsed {
            map[cookie.name] = cookie.value
        }
        sessionCookies[sessionId] = map
        lock.unlock()
    }

    private func cookieHeader(for sessionId: String) -> String? {
        lock.lock()
        let map = sessionCookies[sessionId]
        lock.unlock()
        guard let map = map, !map.isEmpty else { return nil }
        return map.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
    }

    private func handleClientSocket(_ fd: Int32) {
        var acc = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        let separator = Data([13, 10, 13, 10])
        var headerData: Data?

        while acc.count <= 65_536 {
            let n = Darwin.recv(fd, &chunk, chunk.count, 0)
            if n > 0 {
                acc.append(contentsOf: chunk[0..<n])
                if let range = acc.range(of: separator) {
                    headerData = acc.subdata(in: 0..<range.lowerBound)
                    break
                }
            } else if n < 0 && errno == EINTR {
                continue
            } else {
                break
            }
        }

        guard let hdr = headerData else {
            Self.closeRaw(fd)
            return
        }
        dispatchProxyRequest(fd: fd, headerData: hdr)
    }

    private func dispatchProxyRequest(fd: Int32, headerData: Data) {
        guard let raw = String(data: headerData, encoding: .utf8) else {
            sendSimpleError(fd: fd, status: 400, message: "Bad request")
            return
        }
        let lines = raw.components(separatedBy: "\r\n")
        guard let reqLine = lines.first else {
            sendSimpleError(fd: fd, status: 400, message: "Empty request")
            return
        }
        let parts = reqLine.split(separator: " ")
        guard parts.count >= 2 else {
            sendSimpleError(fd: fd, status: 400, message: "Malformed request")
            return
        }
        let method = String(parts[0]).uppercased()
        let pathAndQuery = String(parts[1])
        guard let comps = URLComponents(string: "http://127.0.0.1\(pathAndQuery)") else {
            sendSimpleError(fd: fd, status: 400, message: "Invalid request URL")
            return
        }
        let sid = comps.queryItems?.first(where: { $0.name == "sid" })?.value ?? "default"

        // Local TS->HLS segment request
        if comps.path == "/seg.ts" {
            let seqStr = comps.queryItems?.first(where: { $0.name == "seq" })?.value ?? ""
            guard let seq = Int(seqStr) else {
                sendSimpleError(fd: fd, status: 400, message: "Missing seq")
                return
            }
            lock.lock()
            let stream = tsStreamsBySession[sid]
            lock.unlock()
            guard let data = stream?.segmentData(sequence: seq) else {
                sendSimpleError(fd: fd, status: 404, message: "Segment expired")
                return
            }
            var payload = buildHeaderBytes(status: 200, contentType: "video/mp2t", contentLength: Int64(data.count), contentRange: nil, acceptRanges: nil, noCache: true)
            payload.append(data)
            _ = Self.writeAll(fd: fd, data: payload)
            Self.closeRaw(fd)
            return
        }

        let isLiveHint = comps.queryItems?.first(where: { $0.name == "live" })?.value == "1"
        let segFlagVal = comps.queryItems?.first(where: { $0.name == "seg" })?.value
        let segmentTsForAvPlayer = segFlagVal != "0"
        let forceCleanVlcUa = comps.queryItems?.first(where: { $0.name == "ua" })?.value == "vlc"

        // Answer live playlist HEAD probes locally (avoids HTTP 405 & 1-connection drops)
        if isLiveHint && method == "HEAD" {
            let hdr = buildHeaderBytes(status: 200, contentType: "application/vnd.apple.mpegurl", contentLength: nil, contentRange: nil, acceptRanges: "none", noCache: true)
            _ = Self.writeAll(fd: fd, data: hdr)
            Self.closeRaw(fd)
            return
        }

        // Serve updated TS->HLS playlist from memory without opening a second upstream connection
        if segmentTsForAvPlayer && comps.path == "/stream.m3u8" {
            lock.lock()
            let existing = tsStreamsBySession[sid]
            lock.unlock()
            if let existing = existing {
                let text = existing.currentPlaylist() ?? existing.waitForInitialPlaylist(timeoutSec: 4.0).playlist
                if let bodyStr = text {
                    let body = Data(bodyStr.utf8)
                    var payload = buildHeaderBytes(status: 200, contentType: "application/vnd.apple.mpegurl", contentLength: Int64(body.count), contentRange: nil, acceptRanges: nil, noCache: true)
                    payload.append(body)
                    _ = Self.writeAll(fd: fd, data: payload)
                    Self.closeRaw(fd)
                } else {
                    sendSimpleError(fd: fd, status: 502, message: existing.lastError() ?? "Live stream ended")
                }
                return
            }
        }

        let targetUrl: URL
        if comps.path == "/hlsseg.ts" || comps.path == "/hlsseg.m4s" {
            let keyStr = comps.queryItems?.first(where: { $0.name == "k" })?.value ?? ""
            let seqStr = comps.queryItems?.first(where: { $0.name == "seq" })?.value ?? ""
            let lookupKey = !keyStr.isEmpty ? keyStr : seqStr
            lock.lock()
            let mapped = hlsSegUrlsBySession[sid]?[lookupKey]
            lock.unlock()
            guard !lookupKey.isEmpty, let resolved = mapped else {
                sendSimpleError(fd: fd, status: 404, message: "HLS segment expired")
                return
            }
            targetUrl = resolved
        } else {
            guard let targetStr = comps.queryItems?.first(where: { $0.name == "url" })?.value,
                  let resolved = URL(string: targetStr) else {
                sendSimpleError(fd: fd, status: 400, message: "Missing upstream URL")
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

        let headers = NetworkClient.buildStreamHeaders(settings: settings, forceCleanVlcUa: forceCleanVlcUa)
        var req = URLRequest(url: targetUrl, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 18)
        // Always send GET upstream (matching Android ExoPlayer): IPTV panels reject HEAD with HTTP 405
        req.httpMethod = "GET"
        let isM3u8Target = targetUrl.pathExtension.lowercased() == "m3u8" || targetUrl.absoluteString.lowercased().contains(".m3u8")
        for (k, v) in headers {
            req.setValue(v, forHTTPHeaderField: k)
        }
        if let cookie = cookieHeader(for: sid) {
            req.setValue(cookie, forHTTPHeaderField: "Cookie")
        }
        if !isM3u8Target && !isLiveHint, let r = rangeHeader, !r.isEmpty {
            req.setValue(r, forHTTPHeaderField: "Range")
        }

        let session = settings.allowInsecureTls ? insecureStreamSession! : strictStreamSession!
        let task = session.dataTask(with: req)
        let state = ProxyTaskState(
            taskId: task.taskIdentifier,
            sessionId: sid,
            clientFd: fd,
            requestHeaders: headers,
            isHead: method == "HEAD",
            rangeHeader: (isM3u8Target || isLiveHint) ? nil : rangeHeader,
            isLiveHint: isLiveHint,
            segmentTsForAvPlayer: segmentTsForAvPlayer,
            forceCleanVlcUa: forceCleanVlcUa,
            initialUrl: targetUrl
        )
        state.task = task

        lock.lock()
        activeStates[task.taskIdentifier] = state
        activeTaskIdsBySession[sid, default: []].insert(task.taskIdentifier)
        lock.unlock()

        task.resume()
    }

    private func getState(taskId: Int) -> ProxyTaskState? {
        lock.lock()
        defer { lock.unlock() }
        return activeStates[taskId]
    }

    private func detachState(taskId: Int) -> ProxyTaskState? {
        lock.lock()
        let st = activeStates.removeValue(forKey: taskId)
        if let st = st, var ids = activeTaskIdsBySession[st.sessionId] {
            ids.remove(taskId)
            if ids.isEmpty {
                activeTaskIdsBySession.removeValue(forKey: st.sessionId)
            } else {
                activeTaskIdsBySession[st.sessionId] = ids
            }
        }
        lock.unlock()
        return st
    }

    private func sendSimpleError(fd: Int32, status: Int, message: String) {
        let body = Data(message.utf8)
        let head = "HTTP/1.1 \(status) Error\r\nContent-Type: text/plain\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        var payload = Data(head.utf8)
        payload.append(body)
        _ = Self.writeAll(fd: fd, data: payload)
        Self.closeRaw(fd)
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

    static func fnv1aHex64(_ string: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in string.utf8 {
            hash ^= UInt64(byte)
            hash &*= 0x100000001b3
        }
        return String(format: "%016llx", hash)
    }

    /// Rewrites an upstream HLS playlist for local proxy playback.
    /// Exposed internally for unit verification.
    func rewriteHlsPlaylist(
        _ text: String,
        baseUrl: URL,
        sessionId: String,
        isLiveSession: Bool = true,
        segmentTsForAvPlayer: Bool = true,
        forceCleanVlcUa: Bool = false
    ) -> (rewritten: String, segmentCount: Int, isMaster: Bool, isVodEnd: Bool) {
        let port = currentPortIfReady() ?? 8080
        let encodedSid = sessionId.addingPercentEncoding(withAllowedCharacters: strictQueryAllowed) ?? sessionId
        let liveFlag = isLiveSession ? "1" : "0"
        let uaFlag = forceCleanVlcUa ? "vlc" : "def"

        let proxify: (String, Bool) -> String = { rawRef, disableTsSegmenter in
            let trimmed = rawRef.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  let resolved = URL(string: trimmed, relativeTo: baseUrl)?.absoluteURL,
                  let scheme = resolved.scheme?.lowercased(),
                  scheme == "http" || scheme == "https",
                  let enc = resolved.absoluteString.addingPercentEncoding(withAllowedCharacters: self.strictQueryAllowed) else {
                return rawRef
            }
            let effectiveSeg = segmentTsForAvPlayer && !disableTsSegmenter
            let segFlagLocal = effectiveSeg ? "1" : "0"
            let segPath = self.streamPathWithExtension(for: resolved, isLive: isLiveSession, segmentTsForAvPlayer: effectiveSeg)
            return "http://127.0.0.1:\(port)\(segPath)?sid=\(encodedSid)&live=\(liveFlag)&seg=\(segFlagLocal)&ua=\(uaFlag)&url=\(enc)"
        }

        // Normalize CRLF -> LF cleanly before splitting so Windows/Flussonic CRLF playlists never double-space
        let cleanedText = text
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = cleanedText.components(separatedBy: "\n")
        let isMaster = lines.contains { $0.trimmingCharacters(in: .whitespaces).hasPrefix("#EXT-X-STREAM-INF") }
        let isVodEnd = lines.contains { $0.trimmingCharacters(in: .whitespaces).hasPrefix("#EXT-X-ENDLIST") }
        let isLiveMediaPlaylist = !isMaster && !isVodEnd && lines.contains { $0.trimmingCharacters(in: .whitespaces).hasPrefix("#EXTINF:") }

        var segmentCount = 0
        let rewritten = lines.map { line -> String in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { return "" }
            if trimmed.hasPrefix("#") {
                guard let match = Self.hlsUriRegex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                      let r = Range(match.range(at: 1), in: line) else {
                    return line
                }
                let originalUri = String(line[r])
                let newUri = proxify(originalUri, !isMaster)
                return line.replacingCharacters(in: r, with: newUri)
            }
            segmentCount += 1
            if isLiveMediaPlaylist,
               let resolved = URL(string: trimmed, relativeTo: baseUrl)?.absoluteURL,
               let scheme = resolved.scheme?.lowercased(),
               scheme == "http" || scheme == "https" {
                // Content-addressed FNV-1a key: identical segment URLs across refreshes keep the
                // exact same proxy URL (prevents CoreMedia -12312), while new segments with stuck
                // MEDIA-SEQUENCE:0 never collide with stale URLs.
                let segKey = Self.fnv1aHex64(resolved.absoluteString)
                lock.lock()
                var map = hlsSegUrlsBySession[sessionId] ?? [:]
                var order = hlsSegOrderBySession[sessionId] ?? []
                if map[segKey] == nil {
                    map[segKey] = resolved
                    order.append(segKey)
                    if order.count > 120 {
                        let evict = order.prefix(order.count - 90)
                        for oldKey in evict { map.removeValue(forKey: oldKey) }
                        order.removeFirst(order.count - 90)
                    }
                    hlsSegUrlsBySession[sessionId] = map
                    hlsSegOrderBySession[sessionId] = order
                }
                lock.unlock()
                let ext = resolved.pathExtension.lowercased() == "m4s" ? "m4s" : "ts"
                return "http://127.0.0.1:\(port)/hlsseg.\(ext)?sid=\(encodedSid)&k=\(segKey)"
            }
            return proxify(trimmed, !isMaster)
        }
        return (rewritten.filter { !$0.isEmpty }.joined(separator: "\n") + "\n", segmentCount, isMaster, isVodEnd)
    }

    private func currentPortIfReady() -> UInt16? {
        lock.lock()
        defer { lock.unlock() }
        return (serverFd >= 0 && port > 0) ? port : nil
    }

    func detectMpegTsSync(_ data: Data) -> Bool {
        guard data.count >= 376 else { return false }
        let scanLimit = min(data.count - 188, 512)
        for i in 0..<scanLimit {
            let idx0 = data.index(data.startIndex, offsetBy: i)
            let idx1 = data.index(idx0, offsetBy: 188)
            if data[idx0] == 0x47 && data[idx1] == 0x47 {
                let idx2 = data.index(idx0, offsetBy: 376)
                if idx2 < data.endIndex {
                    if data[idx2] == 0x47 { return true }
                } else if data.count <= 376 && i == 0 {
                    return true
                }
            }
        }
        return false
    }

    private func trimmedPrefixString(_ data: Data) -> String {
        var slice = data.prefix(64)
        if slice.starts(with: [0xEF, 0xBB, 0xBF]) {
            slice = slice.dropFirst(3)
        }
        return String(decoding: slice, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func processDecideOrWrite(st: ProxyTaskState, dataTask: URLSessionDataTask, incoming: Data) {
        let cancelledNow = st.withLock { () -> Bool in
            if st.cancelled { return true }
            if !st.decidedMode {
                st.probeBuffer.append(incoming)
            }
            return false
        }
        if cancelledNow { return }

        let alreadyDecided = st.withLock { st.decidedMode }
        if alreadyDecided {
            if let segStream = st.withLock({ st.tsStream }) {
                segStream.append(incoming)
                return
            }
            if st.withLock({ st.isHlsPlaylist }) {
                let overflowed: Data? = st.withLock {
                    st.hlsBuffer.append(incoming)
                    if st.hlsBuffer.count > 2 * 1024 * 1024 {
                        st.isHlsPlaylist = false
                        let copy = st.hlsBuffer
                        st.hlsBuffer.removeAll(keepingCapacity: false)
                        return copy
                    }
                    return nil
                }
                if let big = overflowed {
                    var firstPacket = buildHeaderBytes(status: st.upstreamResponse?.statusCode ?? 200, contentType: "video/mp2t", contentLength: nil, contentRange: nil, acceptRanges: nil)
                    firstPacket.append(big)
                    st.withLock { st.sentHeaders = true }
                    if !st.write(firstPacket) { dataTask.cancel() }
                }
                return
            }
            if !st.write(incoming) {
                dataTask.cancel()
            }
            return
        }

        // Still deciding content type
        let buf = st.withLock { st.probeBuffer }
        let http = st.withLock { st.upstreamResponse }
        let status = http?.statusCode ?? 200
        let ct = (http?.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        let prefixText = trimmedPrefixString(buf)
        let lowerPrefix = prefixText.lowercased()
        let looksLikeHls = prefixText.hasPrefix("#EXTM3U")
        let clearlyNotTs = looksLikeHls || ct.contains("text/html") || ct.contains("json") || ct.contains("mpegurl")
            || lowerPrefix.hasPrefix("<html") || lowerPrefix.hasPrefix("<!doc") || lowerPrefix.hasPrefix("{")

        // If first byte could be TS sync (or contains 0x47) wait until we have 376 bytes to verify 188-byte stride
        if status < 400 && !clearlyNotTs && buf.count < 376 && buf.contains(0x47) {
            return
        }

        commitModeDecision(st: st, dataTask: dataTask, data: buf)
    }

    private func commitModeDecision(st: ProxyTaskState, dataTask: URLSessionDataTask, data: Data) {
        let http = st.withLock { st.upstreamResponse }
        let finalUrl = st.withLock { st.finalUrl }
        let status = http?.statusCode ?? 200
        let ct = (http?.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        let prefixText = trimmedPrefixString(data)
        let looksLikeHls = prefixText.hasPrefix("#EXTM3U")
        let looksLikeMpegTs = status < 400 && !looksLikeHls && !ct.contains("text/html") && (
            detectMpegTsSync(data) || ct.contains("mp2t") || ct.contains("mpeg-ts")
        )
        let hintHls = (ct.contains("mpegurl") || finalUrl.path.lowercased().hasSuffix(".m3u8")) && !looksLikeMpegTs

        let alreadyDecided = st.withLock { () -> Bool in
            if st.decidedMode { return true }
            st.decidedMode = true
            st.probeBuffer.removeAll(keepingCapacity: false)
            return false
        }
        if alreadyDecided { return }

        if st.segmentTsForAvPlayer && looksLikeMpegTs {
            let segStream = TsToHlsStream(sessionId: st.sessionId)
            segStream.upstreamTask = dataTask
            st.withLock { st.tsStream = segStream }
            lock.lock()
            tsStreamsBySession[st.sessionId] = segStream
            lock.unlock()
            segStream.append(data)

            recordDiag("HTTP \(status) TS->HLS buffering", for: st.sessionId)
            clientQueue.async { [weak self] in
                guard let self = self else { return }
                let res = segStream.waitForInitialPlaylist(timeoutSec: 7.0)
                st.withLock { st.sentHeaders = true }
                if let playlist = res.playlist {
                    self.recordDiag("HTTP 200 TS->HLS (\(segStream.currentSegmentCount()) segs)", for: st.sessionId)
                    let body = Data(playlist.utf8)
                    var payload = self.buildHeaderBytes(
                        status: 200,
                        contentType: "application/vnd.apple.mpegurl",
                        contentLength: Int64(body.count),
                        contentRange: nil,
                        acceptRanges: nil,
                        noCache: true
                    )
                    payload.append(body)
                    _ = st.write(payload)
                    st.closeSocket()
                } else {
                    let errMsg = res.error ?? "Failed to segment MPEG-TS stream"
                    self.recordError(errMsg, for: st.sessionId)
                    let body = Data(errMsg.utf8)
                    var payload = self.buildHeaderBytes(status: 502, contentType: "text/plain", contentLength: Int64(body.count), contentRange: nil, acceptRanges: nil)
                    payload.append(body)
                    _ = st.write(payload)
                    st.closeSocket()
                    segStream.cancel()
                }
            }
            return
        }

        let isHls = status < 400 && (looksLikeHls || (hintHls && !ct.contains("text/html")))
        st.withLock {
            st.isHlsPlaylist = isHls
            if isHls { st.hlsBuffer.append(data) }
        }

        if isHls {
            if data.count > 2 * 1024 * 1024 {
                st.withLock {
                    st.isHlsPlaylist = false
                    st.hlsBuffer.removeAll(keepingCapacity: false)
                    st.sentHeaders = true
                }
                var firstPacket = buildHeaderBytes(status: status, contentType: "video/mp2t", contentLength: nil, contentRange: nil, acceptRanges: nil)
                firstPacket.append(data)
                if !st.write(firstPacket) { dataTask.cancel() }
            }
            return
        }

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
        var firstPacket = buildHeaderBytes(
            status: status,
            contentType: rawCt,
            contentLength: lenVal,
            contentRange: http?.value(forHTTPHeaderField: "Content-Range"),
            acceptRanges: http?.value(forHTTPHeaderField: "Accept-Ranges")
        )
        firstPacket.append(data)
        st.withLock { st.sentHeaders = true }
        if !st.write(firstPacket) {
            dataTask.cancel()
        }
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
        guard let st = getState(taskId: task.taskIdentifier), !st.withLock({ st.cancelled }) else {
            completionHandler(nil)
            return
        }
        if let respUrl = response.url ?? request.url {
            storeCookies(from: response, url: respUrl, sessionId: st.sessionId)
        }
        var nextReq = request
        for (k, v) in st.requestHeaders {
            nextReq.setValue(v, forHTTPHeaderField: k)
        }
        if let cookie = cookieHeader(for: st.sessionId) {
            nextReq.setValue(cookie, forHTTPHeaderField: "Cookie")
        }
        if let r = st.rangeHeader, !r.isEmpty {
            nextReq.setValue(r, forHTTPHeaderField: "Range")
        }
        if let nextUrl = nextReq.url {
            st.withLock { st.finalUrl = nextUrl }
        }
        completionHandler(nextReq)
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let st = getState(taskId: dataTask.taskIdentifier), !st.withLock({ st.cancelled }) else {
            completionHandler(.cancel)
            return
        }
        if let http = response as? HTTPURLResponse {
            if let u = http.url {
                storeCookies(from: http, url: u, sessionId: st.sessionId)
            }
            st.withLock {
                st.upstreamResponse = http
                if let u = http.url { st.finalUrl = u }
            }
            let ct = http.value(forHTTPHeaderField: "Content-Type") ?? "unknown"
            recordDiag("HTTP \(http.statusCode) \(ct)", for: st.sessionId)
            if http.statusCode >= 400 {
                let reason = HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
                recordError("HTTP \(http.statusCode) \(reason)", for: st.sessionId)
            }
            if st.isHead {
                let len = http.value(forHTTPHeaderField: "Content-Length").flatMap { Int64($0) }
                let hdr = buildHeaderBytes(
                    status: http.statusCode,
                    contentType: ct,
                    contentLength: len,
                    contentRange: http.value(forHTTPHeaderField: "Content-Range"),
                    acceptRanges: http.value(forHTTPHeaderField: "Accept-Ranges") ?? "bytes"
                )
                st.withLock {
                    st.sentHeaders = true
                    st.decidedMode = true
                    st.cancelled = true
                }
                st.workQueue.async {
                    _ = st.write(hdr)
                    st.closeSocket()
                }
                completionHandler(.cancel)
                return
            }
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let st = getState(taskId: dataTask.taskIdentifier) else { return }
        let (isCancelled, shouldSuspend) = st.withLock { () -> (Bool, Bool) in
            if st.cancelled { return (true, false) }
            st.queuedBytes += data.count
            if st.queuedBytes >= 2_097_152 && !st.taskSuspended {
                st.taskSuspended = true
                return (false, true)
            }
            return (false, false)
        }
        guard !isCancelled else { return }
        if shouldSuspend { dataTask.suspend() }
        st.workQueue.async { [weak self] in
            self?.processDecideOrWrite(st: st, dataTask: dataTask, incoming: data)
            let shouldResume = st.withLock { () -> Bool in
                st.queuedBytes = max(0, st.queuedBytes - data.count)
                if st.taskSuspended && st.queuedBytes < 524_288 && !st.cancelled {
                    st.taskSuspended = false
                    return true
                }
                return false
            }
            if shouldResume { dataTask.resume() }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let taskId = task.taskIdentifier
        guard let st = detachState(taskId: taskId) else { return }
        st.workQueue.async { [weak self] in
            self?.processCompletion(st: st, task: task, error: error)
        }
    }

    private func processCompletion(st: ProxyTaskState, task: URLSessionTask, error: Error?) {
        if let dataTask = task as? URLSessionDataTask {
            let pendingProbe: Data? = st.withLock {
                (!st.decidedMode && !st.probeBuffer.isEmpty) ? st.probeBuffer : nil
            }
            if let pending = pendingProbe {
                commitModeDecision(st: st, dataTask: dataTask, data: pending)
            }
        }

        if let segStream = st.withLock({ st.tsStream }) {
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

        if st.withLock({ st.cancelled }) {
            st.closeSocket()
            return
        }

        if let err = error {
            let ns = err as NSError
            if ns.code != NSURLErrorCancelled {
                recordError(ns.localizedDescription, for: st.sessionId)
            }
            if !st.withLock({ st.sentHeaders }) {
                let body = Data(ns.localizedDescription.utf8)
                var payload = buildHeaderBytes(status: 502, contentType: "text/plain", contentLength: Int64(body.count), contentRange: nil, acceptRanges: nil)
                payload.append(body)
                _ = st.write(payload)
            }
            st.closeSocket()
            return
        }

        let isHlsPending = st.withLock { st.isHlsPlaylist && !st.sentHeaders }
        if isHlsPending {
            let (status, finalUrl, hlsData) = st.withLock {
                (st.upstreamResponse?.statusCode ?? 200, st.finalUrl, st.hlsBuffer)
            }
            let rawText = String(data: hlsData, encoding: .utf8) ?? String(data: hlsData, encoding: .isoLatin1) ?? ""
            let result = rewriteHlsPlaylist(
                rawText,
                baseUrl: finalUrl,
                sessionId: st.sessionId,
                isLiveSession: st.isLiveHint,
                segmentTsForAvPlayer: st.segmentTsForAvPlayer,
                forceCleanVlcUa: st.forceCleanVlcUa
            )
            // Fail fast on empty 0-segment HLS warmup stubs so the player never hangs 20s waiting on stalls
            if !result.isMaster && !result.isVodEnd && result.segmentCount == 0 {
                let msg = "HTTP \(status) HLS playlist has 0 playable segments (\(hlsData.count)B)"
                recordError(msg, for: st.sessionId)
                let body = Data(msg.utf8)
                var payload = buildHeaderBytes(status: 503, contentType: "text/plain", contentLength: Int64(body.count), contentRange: nil, acceptRanges: nil, noCache: true)
                payload.append(body)
                st.withLock { st.sentHeaders = true }
                _ = st.write(payload)
                st.closeSocket()
                return
            }

            let body = Data(result.rewritten.utf8)
            recordDiag("HTTP \(status) HLS \(body.count)B (\(result.segmentCount) items)", for: st.sessionId)
            var payload = buildHeaderBytes(
                status: status,
                contentType: "application/vnd.apple.mpegurl",
                contentLength: Int64(body.count),
                contentRange: nil,
                acceptRanges: nil,
                noCache: true
            )
            payload.append(body)
            st.withLock { st.sentHeaders = true }
            _ = st.write(payload)
            st.closeSocket()
            return
        }

        if !st.withLock({ st.sentHeaders }), let http = st.withLock({ st.upstreamResponse }) {
            let ct = http.value(forHTTPHeaderField: "Content-Type") ?? "application/octet-stream"
            if ct.lowercased().contains("text/html") || http.statusCode == 200 {
                recordError("HTTP \(http.statusCode) empty body (\(ct))", for: st.sessionId)
            }
            let hdr = buildHeaderBytes(status: http.statusCode, contentType: ct, contentLength: 0, contentRange: nil, acceptRanges: nil)
            _ = st.write(hdr)
            st.closeSocket()
            return
        }

        st.closeSocket()
    }
}
