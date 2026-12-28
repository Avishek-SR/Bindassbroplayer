import Foundation
import Darwin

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

        // Wait until both PAT & PMT have been captured AND a video IDR/SPS keyframe arrives
        // so Segment 0 never starts with audio + broken inter-frames (fixes black video + audio).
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
                // H.264 IDR (5) / SPS (7), or HEVC IDR (19, 20) / CRA (21) / VPS (32) / SPS (33)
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
        if segments.count > 10 {
            segments.removeFirst(segments.count - 10)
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

/// Rock-solid loopback-only (`127.0.0.1`) POSIX BSD TCP pass-through proxy backed by URLSession.
/// Replaces NWListener (which can stall or drop loopback sockets with -1004 after lock/unlock)
/// with synchronous `socket/bind/listen/accept` + `SO_NOSIGPIPE`.
/// Sends Android's exact headers, preserves them across redirects, honors `allowInsecureTls`,
/// answers live `HEAD` probes locally (prevents HTTP 405), pins live HLS `MEDIA-SEQUENCE` URLs
/// (prevents CoreMedia -12312), segments raw MPEG-TS into live HLS, and reports upstream errors.
final class LocalStreamProxy: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    static let shared = LocalStreamProxy()

    private let acceptQueue = DispatchQueue(label: "com.bindaas.localproxy.accept")
    private let clientQueue = DispatchQueue(label: "com.bindaas.localproxy.client", attributes: .concurrent)
    private let lock = NSLock()
    private var serverFd: Int32 = -1
    private var port: UInt16 = 0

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
        private let fdLock = NSLock()
        private var clientFd: Int32
        private var fdClosed = false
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
            clientFd: Int32,
            requestHeaders: [String: String],
            isHead: Bool,
            rangeHeader: String?,
            isLiveHint: Bool,
            initialUrl: URL
        ) {
            self.sessionId = sessionId
            self.clientFd = clientFd
            self.requestHeaders = requestHeaders
            self.isHead = isHead
            self.rangeHeader = rangeHeader
            self.isLiveHint = isLiveHint
            self.finalUrl = initialUrl
        }

        @discardableResult
        func write(_ data: Data) -> Bool {
            fdLock.lock()
            let fd = clientFd
            let closed = fdClosed
            fdLock.unlock()
            guard !closed && fd >= 0 else { return false }
            return LocalStreamProxy.writeAll(fd: fd, data: data)
        }

        func closeSocket() {
            fdLock.lock()
            if !fdClosed && clientFd >= 0 {
                fdClosed = true
                let fd = clientFd
                clientFd = -1
                fdLock.unlock()
                Darwin.shutdown(fd, SHUT_RDWR)
                Darwin.close(fd)
            } else {
                fdLock.unlock()
            }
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
        if serverFd >= 0 && port > 0 {
            let p = port
            lock.unlock()
            return p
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
                if err == EBADF || err == EINVAL {
                    lock.lock()
                    if self.serverFd == listenFd {
                        self.serverFd = -1
                        self.port = 0
                    }
                    lock.unlock()
                    return
                }
                continue
            }
            var yes: Int32 = 1
            setsockopt(clientFd, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
            var tv = timeval(tv_sec: 15, tv_usec: 0)
            setsockopt(clientFd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
            setsockopt(clientFd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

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

    private func streamPathWithExtension(for url: URL, isLive: Bool) -> String {
        let ext = url.pathExtension.lowercased()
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

        // Answer live playlist HEAD probe locally (avoids HTTP 405 & 1-conn drops)
        let isLiveHint = comps.queryItems?.first(where: { $0.name == "live" })?.value == "1"
        if isLiveHint && method == "HEAD" {
            let hdr = buildHeaderBytes(status: 200, contentType: "application/vnd.apple.mpegurl", contentLength: nil, contentRange: nil, acceptRanges: "none", noCache: true)
            _ = Self.writeAll(fd: fd, data: hdr)
            Self.closeRaw(fd)
            return
        }

        // Serve updated TS->HLS playlist from memory without opening a second upstream connection
        if isLiveHint && comps.path == "/stream.m3u8" {
            lock.lock()
            let existing = tsStreamsBySession[sid]
            lock.unlock()
            if let existing = existing {
                let text = existing.currentPlaylist() ?? existing.waitForInitialPlaylist(timeoutSec: 5.0).playlist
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
            let seqStr = comps.queryItems?.first(where: { $0.name == "seq" })?.value ?? ""
            guard let seq = Int(seqStr) else {
                sendSimpleError(fd: fd, status: 400, message: "Missing seq")
                return
            }
            lock.lock()
            let mapped = hlsSeqUrlsBySession[sid]?[seq]
            lock.unlock()
            guard let resolved = mapped else {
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

        let headers = NetworkClient.buildStreamHeaders(settings: settings)
        var req = URLRequest(url: targetUrl, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        // Always send GET upstream (matching Android ExoPlayer): IPTV panels reject HEAD with HTTP 405
        req.httpMethod = "GET"
        let isM3u8Target = targetUrl.pathExtension.lowercased() == "m3u8"
        for (k, v) in headers {
            req.setValue(v, forHTTPHeaderField: k)
        }
        if !isM3u8Target && !isLiveHint, let r = rangeHeader, !r.isEmpty {
            req.setValue(r, forHTTPHeaderField: "Range")
        }

        let session = settings.allowInsecureTls ? insecureStreamSession! : strictStreamSession!
        let task = session.dataTask(with: req)
        let state = ProxyTaskState(
            sessionId: sid,
            clientFd: fd,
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
        return (serverFd >= 0 && port > 0) ? port : nil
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
                _ = st.write(hdr)
                st.closeSocket()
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

            if st.isLiveHint && looksLikeMpegTs {
                let segStream = TsToHlsStream(sessionId: st.sessionId)
                segStream.upstreamTask = dataTask
                st.tsStream = segStream
                lock.lock()
                tsStreamsBySession[st.sessionId] = segStream
                lock.unlock()
                segStream.append(data)

                recordDiag("HTTP \(status) TS->HLS buffering", for: st.sessionId)
                clientQueue.async { [weak self] in
                    guard let self = self else { return }
                    let res = segStream.waitForInitialPlaylist(timeoutSec: 12.0)
                    st.sentHeaders = true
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

            st.isHlsPlaylist = status < 400 && (looksLikeHls || (hintHls && !ct.contains("text/html")))

            if st.isHlsPlaylist {
                st.hlsBuffer.append(data)
                if st.hlsBuffer.count > 2 * 1024 * 1024 {
                    st.isHlsPlaylist = false
                    var firstPacket = buildHeaderBytes(status: status, contentType: "video/mp2t", contentLength: nil, contentRange: nil, acceptRanges: nil)
                    firstPacket.append(st.hlsBuffer)
                    st.hlsBuffer.removeAll(keepingCapacity: false)
                    st.sentHeaders = true
                    if !st.write(firstPacket) { dataTask.cancel() }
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
                var firstPacket = buildHeaderBytes(
                    status: status,
                    contentType: rawCt,
                    contentLength: lenVal,
                    contentRange: http?.value(forHTTPHeaderField: "Content-Range"),
                    acceptRanges: http?.value(forHTTPHeaderField: "Accept-Ranges")
                )
                firstPacket.append(data)
                st.sentHeaders = true
                if !st.write(firstPacket) {
                    dataTask.cancel()
                }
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

        if !st.write(data) {
            dataTask.cancel()
        }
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
            st.closeSocket()
            return
        }

        if let err = error {
            let ns = err as NSError
            if ns.code != NSURLErrorCancelled {
                recordError(ns.localizedDescription, for: st.sessionId)
            }
            if !st.sentHeaders {
                let body = Data(ns.localizedDescription.utf8)
                var payload = buildHeaderBytes(status: 502, contentType: "text/plain", contentLength: Int64(body.count), contentRange: nil, acceptRanges: nil)
                payload.append(body)
                _ = st.write(payload)
            }
            st.closeSocket()
            return
        }

        if st.isHlsPlaylist && !st.sentHeaders {
            let status = st.upstreamResponse?.statusCode ?? 200
            let rawText = String(data: st.hlsBuffer, encoding: .utf8) ?? String(data: st.hlsBuffer, encoding: .isoLatin1) ?? ""
            let rewritten = rewriteHlsPlaylist(rawText, baseUrl: st.finalUrl, sessionId: st.sessionId)
            let body = Data(rewritten.utf8)
            recordDiag("HTTP \(status) HLS \(body.count)B", for: st.sessionId)
            var payload = buildHeaderBytes(
                status: status,
                contentType: "application/vnd.apple.mpegurl",
                contentLength: Int64(body.count),
                contentRange: nil,
                acceptRanges: nil,
                noCache: true
            )
            payload.append(body)
            st.sentHeaders = true
            _ = st.write(payload)
            st.closeSocket()
            return
        }

        if !st.sentHeaders, let http = st.upstreamResponse {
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
