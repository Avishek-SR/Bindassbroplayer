import Foundation
import Network

/// Lightweight loopback-only (`127.0.0.1`) HTTP pass-through proxy backed by URLSession.
/// Ensures native AVPlayer sends the exact same HTTP headers as Android OkHttp/ExoPlayer
/// (`User-Agent`, `X-Requested-With`, `Referer`, `Accept`), preserves them across 301/302/307/308
/// redirects, supports optional self-signed HTTPS (`allowInsecureTls`), forwards HTTP `Range`
/// for VOD seeking, cancels lingering upstream sockets immediately on zap (protecting
/// single-connection IPTV accounts), sniffs `#EXTM3U` vs raw MPEG-TS (`0x47`), and captures
/// real upstream HTTP status codes / errors for display in the `NO SIGNAL` overlay.
final class LocalStreamProxy: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    static let shared = LocalStreamProxy()

    private let queue = DispatchQueue(label: "com.bindaas.localproxy")
    private let lock = NSLock()
    private var listener: NWListener?
    private var port: UInt16 = 0
    private var ready = false

    private var strictStreamSession: URLSession!
    private var insecureStreamSession: URLSession!

    private var activeStates: [Int: ProxyTaskState] = [:]
    private var activeTaskIdsBySession: [String: Set<Int>] = [:]
    private var sessionSettings: [String: AppSettings] = [:]
    private var lastErrors: [String: String] = [:]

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
        var upstreamResponse: HTTPURLResponse?
        var finalUrl: URL
        var decidedMode = false
        var isHlsPlaylist = false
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
            initialUrl: URL
        ) {
            self.sessionId = sessionId
            self.connection = connection
            self.requestHeaders = requestHeaders
            self.isHead = isHead
            self.rangeHeader = rangeHeader
            self.finalUrl = initialUrl
        }
    }

    private override init() {
        super.init()

        let strictCfg = URLSessionConfiguration.ephemeral
        strictCfg.timeoutIntervalForRequest = 20
        strictCfg.timeoutIntervalForResource = 86_400
        strictCfg.httpMaximumConnectionsPerHost = 12
        strictCfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        strictCfg.urlCache = nil
        strictStreamSession = URLSession(configuration: strictCfg, delegate: self, delegateQueue: nil)

        let insecureCfg = URLSessionConfiguration.ephemeral
        insecureCfg.timeoutIntervalForRequest = 20
        insecureCfg.timeoutIntervalForResource = 86_400
        insecureCfg.httpMaximumConnectionsPerHost = 12
        insecureCfg.requestCachePolicy = .reloadIgnoringLocalCacheData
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
                case .failed, .cancelled:
                    self.lock.lock()
                    self.ready = false
                    self.port = 0
                    self.listener = nil
                    self.lock.unlock()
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

    private func streamPathWithExtension(for url: URL) -> String {
        let ext = url.pathExtension.lowercased()
        let allowed = ["m3u8", "ts", "m2ts", "mp4", "m4v", "mov", "mkv", "avi", "mp3", "aac"]
        if allowed.contains(ext) {
            return "/stream.\(ext)"
        }
        return "/stream"
    }

    func proxiedUrl(for originalUrl: URL, settings: AppSettings, sessionId: String) -> URL {
        let scheme = originalUrl.scheme?.lowercased() ?? ""
        guard scheme == "http" || scheme == "https" else {
            return originalUrl
        }
        let p = startIfNeeded()
        let path = streamPathWithExtension(for: originalUrl)
        guard p > 0,
              let encoded = originalUrl.absoluteString.addingPercentEncoding(withAllowedCharacters: strictQueryAllowed),
              let encodedSid = sessionId.addingPercentEncoding(withAllowedCharacters: strictQueryAllowed),
              let local = URL(string: "http://127.0.0.1:\(p)\(path)?sid=\(encodedSid)&url=\(encoded)") else {
            return originalUrl
        }
        lock.lock()
        sessionSettings[sessionId] = settings
        lastErrors.removeValue(forKey: sessionId)
        lock.unlock()
        return local
    }

    func lastError(for sessionId: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return lastErrors[sessionId]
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
        lastErrors.removeValue(forKey: sessionId)
        lock.unlock()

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
        guard let comps = URLComponents(string: "http://127.0.0.1\(pathAndQuery)"),
              let targetStr = comps.queryItems?.first(where: { $0.name == "url" })?.value,
              let targetUrl = URL(string: targetStr) else {
            sendSimpleError(conn: conn, status: 400, message: "Missing upstream URL")
            return
        }
        let sid = comps.queryItems?.first(where: { $0.name == "sid" })?.value ?? "default"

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
        var req = URLRequest(url: targetUrl, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        req.httpMethod = method == "HEAD" ? "HEAD" : "GET"
        req.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        for (k, v) in headers {
            req.setValue(v, forHTTPHeaderField: k)
        }
        // Do not forward byte Range headers for HLS playlists so AVPlayer never truncates #EXTM3U
        let isM3u8Target = targetUrl.pathExtension.lowercased() == "m3u8"
        if !isM3u8Target, let r = rangeHeader, !r.isEmpty {
            req.setValue(r, forHTTPHeaderField: "Range")
        }

        let session = settings.allowInsecureTls ? insecureStreamSession! : strictStreamSession!
        let task = session.dataTask(with: req)
        let state = ProxyTaskState(
            sessionId: sid,
            connection: conn,
            requestHeaders: headers,
            isHead: method == "HEAD",
            rangeHeader: rangeHeader,
            initialUrl: targetUrl
        )
        state.task = task

        lock.lock()
        activeStates[task.taskIdentifier] = state
        activeTaskIdsBySession[sid, default: []].insert(task.taskIdentifier)
        lock.unlock()

        conn.stateUpdateHandler = { [weak self, weak task] st in
            if case .cancelled = st {
                task?.cancel()
                if let self = self, let id = task?.taskIdentifier {
                    self.removeState(taskId: id)
                }
            } else if case .failed = st {
                task?.cancel()
                if let self = self, let id = task?.taskIdentifier {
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
        acceptRanges: String?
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
            let segPath = self.streamPathWithExtension(for: resolved)
            return "http://127.0.0.1:\(port)\(segPath)?sid=\(encodedSid)&url=\(enc)"
        }

        let lines = text.components(separatedBy: .newlines)
        let rewritten = lines.map { line -> String in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { return line }
            if trimmed.hasPrefix("#") {
                // Rewrite URI="..." inside #EXT-X-KEY, #EXT-X-MAP, #EXT-X-MEDIA, etc.
                guard let match = Self.hlsUriRegex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                      let r = Range(match.range(at: 1), in: line) else {
                    return line
                }
                let originalUri = String(line[r])
                let newUri = proxify(originalUri)
                return line.replacingCharacters(in: r, with: newUri)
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
        // Explicitly preserve Android-matching headers across 301/302/307/308 cross-host redirects
        var nextReq = request
        nextReq.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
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
            if http.statusCode >= 400 {
                let reason = HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
                recordError("HTTP \(http.statusCode) \(reason)", for: st.sessionId)
            }
            if st.isHead {
                let ct = http.value(forHTTPHeaderField: "Content-Type") ?? "application/octet-stream"
                let len = http.expectedContentLength >= 0 ? http.expectedContentLength : nil
                let hdr = buildHeaderBytes(
                    status: http.statusCode,
                    contentType: ct,
                    contentLength: len,
                    contentRange: http.value(forHTTPHeaderField: "Content-Range"),
                    acceptRanges: http.value(forHTTPHeaderField: "Accept-Ranges")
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
            let looksLikeMpegTs = status < 400 && firstByte == 0x47 && (data.count <= 188 || data[data.index(data.startIndex, offsetBy: 188)] == 0x47)
            let looksLikeHls = prefixText.hasPrefix("#EXTM3U")
            let hintHls = (ct.contains("mpegurl") || st.finalUrl.path.lowercased().hasSuffix(".m3u8")) && !looksLikeMpegTs

            st.decidedMode = true
            st.isHlsPlaylist = status < 400 && (looksLikeHls || hintHls)

            if st.isHlsPlaylist {
                st.hlsBuffer.append(data)
                if st.hlsBuffer.count > 2 * 1024 * 1024 {
                    // Too large for a playlist — flush as raw stream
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
                if looksLikeMpegTs && st.finalUrl.pathExtension.lowercased() == "m3u8" {
                    recordError("HTTP \(status) server sent raw MPEG-TS instead of HLS .m3u8", for: st.sessionId)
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
            let hdr = buildHeaderBytes(
                status: status,
                contentType: "application/vnd.apple.mpegurl",
                contentLength: Int64(body.count),
                contentRange: nil,
                acceptRanges: nil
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
