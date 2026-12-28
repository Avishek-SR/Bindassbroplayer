import Foundation

/// Handles optional self-signed TLS trust for user-configured IPTV panels ONLY.
/// Panel API calls to https://broplayer.online strictly validate TLS certificates.
public final class InsecureTlsSessionDelegate: NSObject, URLSessionDelegate, @unchecked Sendable {
    public static let shared = InsecureTlsSessionDelegate()

    public func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
            return
        }
        completionHandler(.performDefaultHandling, nil)
    }
}

public enum NetworkClient {
    /// Strict TLS session for broplayer.online licensing, cloud playlists & updates.
    public static let strictSession: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 60
        cfg.httpMaximumConnectionsPerHost = 12
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: cfg)
    }()

    /// IPTV session allowing optional self-signed HTTPS panels when configured by user.
    public static let insecureIptvSession: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 180
        cfg.httpMaximumConnectionsPerHost = 16
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: cfg, delegate: InsecureTlsSessionDelegate.shared, delegateQueue: nil)
    }()

    /// Fast image session backed by shared 200 MB URLCache.
    public static let imageSession: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 6
        cfg.timeoutIntervalForResource = 12
        cfg.httpMaximumConnectionsPerHost = 24
        cfg.urlCache = URLCache.shared
        cfg.requestCachePolicy = .returnCacheDataElseLoad
        return URLSession(configuration: cfg, delegate: InsecureTlsSessionDelegate.shared, delegateQueue: nil)
    }()

    public static func session(allowInsecureTls: Bool) -> URLSession {
        allowInsecureTls ? insecureIptvSession : strictSession
    }

    public static func buildIptvHeaders(settings: AppSettings) -> [String: String] {
        var headers: [String: String] = ["Accept": "*/*"]
        if settings.useOttHeaders || settings.userAgent.hasPrefix("OTTPlayer") {
            let deviceId = (0..<10).map { _ in String(Int.random(in: 0...9)) }.joined()
            headers["User-Agent"] = "OTTPlayer/4.0.2 (Android 13; arm64-v8a; SM-G990B)"
            headers["X-Requested-With"] = "com.ottplayermobile"
            headers["Referer"] = "https://ottplayer.tv/"
            headers["X-OTT-Device-ID"] = deviceId
            headers["X-OTT-Version"] = "4.0.2"
            headers["X-OTT-Platform"] = "ios"
            headers["Pragma"] = "no-cache"
            headers["Cache-Control"] = "no-cache"
        } else {
            headers["User-Agent"] = settings.userAgent.nonEmptyOr("VLC/3.0.20 LibVLC/3.0.20")
        }
        return headers
    }

    /// Streaming headers matching Android ExoPlayer (PlayerController.kt) with exact Android OTTPlayer UA
    /// so IPTV panels accept the session without cache-busting or random Device-ID headers.
    public static func buildStreamHeaders(settings: AppSettings, forceCleanVlcUa: Bool = false) -> [String: String] {
        if forceCleanVlcUa {
            return [
                "Accept": "*/*",
                "User-Agent": "VLC/3.0.20 LibVLC/3.0.20"
            ]
        }
        var headers: [String: String] = ["Accept": "*/*"]
        if settings.useOttHeaders || settings.userAgent.hasPrefix("OTTPlayer") {
            headers["User-Agent"] = "OTTPlayer/4.0.2 (Android 13; arm64-v8a; SM-G990B)"
            headers["X-Requested-With"] = "com.ottplayermobile"
            headers["Referer"] = "https://ottplayer.tv/"
        } else {
            headers["User-Agent"] = settings.userAgent.nonEmptyOr("VLC/3.0.20 LibVLC/3.0.20")
        }
        return headers
    }

    public static func buildRequest(url: URL, settings: AppSettings) -> URLRequest {
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        req.httpMethod = "GET"
        for (k, v) in buildIptvHeaders(settings: settings) {
            req.setValue(v, forHTTPHeaderField: k)
        }
        return req
    }

    public static func fetchData(urlString: String, settings: AppSettings, maxBytes: Int = 48 * 1024 * 1024) async throws -> (Int, Data) {
        guard let url = URL(string: urlString) else {
            throw URLError(.badURL)
        }
        let req = buildRequest(url: url, settings: settings)
        let (data, response) = try await session(allowInsecureTls: settings.allowInsecureTls).data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if data.count > maxBytes {
            return (code, data.prefix(maxBytes))
        }
        return (code, data)
    }

    public static func fetchString(urlString: String, settings: AppSettings, maxBytes: Int = 32 * 1024 * 1024) async throws -> (Int, String) {
        let (code, data) = try await fetchData(urlString: urlString, settings: settings, maxBytes: maxBytes)
        let str = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
        return (code, str)
    }

    public static func probeHead(urlString: String, settings: AppSettings, maxBytes: Int = 4096) async throws -> (Int, String) {
        guard let url = URL(string: urlString) else {
            throw URLError(.badURL)
        }
        let req = buildRequest(url: url, settings: settings)
        let (bytes, response) = try await session(allowInsecureTls: settings.allowInsecureTls).bytes(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        var buf: [UInt8] = []
        buf.reserveCapacity(maxBytes)
        for try await b in bytes {
            buf.append(b)
            if buf.count >= maxBytes { break }
        }
        let head = String(decoding: buf, as: UTF8.self)
        return (code, head)
    }
}
