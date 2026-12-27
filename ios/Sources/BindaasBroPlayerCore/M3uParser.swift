import Foundation

public struct ExtractedXtream: Equatable, Sendable {
    public var serverUrl: String
    public var username: String
    public var password: String

    public init(serverUrl: String, username: String, password: String) {
        self.serverUrl = serverUrl
        self.username = username
        self.password = password
    }
}

public enum M3uParser {
    private static let basePathStripRegex = try! NSRegularExpression(
        pattern: "/+(?:get|playlist|m3u|player_api|panel_api|xmltv)\\.php$",
        options: [.caseInsensitive]
    )
    private static let playListStripRegex = try! NSRegularExpression(
        pattern: "/+play/list$",
        options: [.caseInsensitive]
    )
    private static let xtreamPathRegex = try! NSRegularExpression(
        pattern: "^/(?:live|movie|series)/([^/]+)/([^/]+)/([^/]+?)(?:\\.(?:m3u8|m3u|ts|mp4|mkv))?$",
        options: [.caseInsensitive]
    )
    private static let directSchemeRegex = try! NSRegularExpression(
        pattern: "https?://[^\\s\"'<>|]+",
        options: [.caseInsensitive]
    )
    private static let bareHostRegex = try! NSRegularExpression(
        pattern: "(?:https?://)?(?:[a-zA-Z0-9-]+\\.)+[a-zA-Z0-9-]{2,}(?::\\d{1,5})?/[^\\s\"'<>|\\]\\)\\\\]+",
        options: [.caseInsensitive]
    )
    private static let invisibleCharsRegex = try! NSRegularExpression(
        pattern: "[\\u200B-\\u200F\\u202A-\\u202E\\uFEFF]",
        options: []
    )
    private static let seriesNameRegex = try! NSRegularExpression(
        pattern: "S\\d{1,2}\\s*E\\d{1,3}",
        options: [.caseInsensitive]
    )

    public static func extractXtreamFromUrl(_ rawUrl: String) -> ExtractedXtream? {
        let cleaned = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let low = cleaned.lowercased()
        guard low.hasPrefix("http://") || low.hasPrefix("https://"),
              let components = URLComponents(string: cleaned),
              let scheme = components.scheme?.lowercased(),
              let host = components.percentEncodedHost, !host.isEmpty else {
            return nil
        }

        let authority: String
        if let port = components.port {
            authority = "\(host):\(port)"
        } else {
            authority = host
        }

        // Parse query parameters case-insensitively while preserving raw values safely
        let queryItems = parseQueryPairs(components.percentEncodedQuery)
        let userParam = queryItems["username"] ?? queryItems["user"]
        let passParam = queryItems["password"] ?? queryItems["pass"]

        if let user = userParam, !user.isEmpty, let pass = passParam {
            var basePath = components.path
            let r1 = NSRange(basePath.startIndex..<basePath.endIndex, in: basePath)
            basePath = basePathStripRegex.stringByReplacingMatches(in: basePath, options: [], range: r1, withTemplate: "")
            let r2 = NSRange(basePath.startIndex..<basePath.endIndex, in: basePath)
            basePath = playListStripRegex.stringByReplacingMatches(in: basePath, options: [], range: r2, withTemplate: "")
            while basePath.hasSuffix("/") { basePath.removeLast() }

            return ExtractedXtream(
                serverUrl: "\(scheme)://\(authority)\(basePath)",
                username: decodeQueryValue(user),
                password: decodeQueryValue(pass)
            )
        }

        let path = components.path
        let pathRange = NSRange(path.startIndex..<path.endIndex, in: path)
        if let match = xtreamPathRegex.firstMatch(in: path, options: [], range: pathRange),
           let uRange = Range(match.range(at: 1), in: path),
           let pRange = Range(match.range(at: 2), in: path) {
            return ExtractedXtream(
                serverUrl: "\(scheme)://\(authority)",
                username: decodeQueryValue(String(path[uRange])),
                password: decodeQueryValue(String(path[pRange]))
            )
        }

        return nil
    }

    private static func parseQueryPairs(_ rawQuery: String?) -> [String: String] {
        guard let rawQuery = rawQuery, !rawQuery.isEmpty else { return [:] }
        var map: [String: String] = [:]
        for pair in rawQuery.split(separator: "&") {
            guard let eq = pair.firstIndex(of: "=") else { continue }
            let key = pair[..<eq].lowercased()
            let val = String(pair[pair.index(after: eq)...])
            if map[key] == nil {
                map[key] = val
            }
        }
        return map
    }

    private static func decodeQueryValue(_ raw: String) -> String {
        guard raw.contains("%") || raw.contains("+") else { return raw }
        let plusFixed = raw.replacingOccurrences(of: "+", with: " ")
        return plusFixed.removingPercentEncoding ?? raw
    }

    public static func extractUrlsFromMessyText(_ rawText: String) -> [String] {
        var seen = Set<String>()
        var ordered: [String] = []

        func addIfPlausible(_ raw: String) {
            let cleaned = cleanCandidateUrl(raw)
            guard isPlausibleStreamOrPlaylistUrl(cleaned), seen.insert(cleaned).inserted else { return }
            ordered.append(cleaned)
        }

        for rawLine in rawText.components(separatedBy: .newlines) {
            let lineRange = NSRange(rawLine.startIndex..<rawLine.endIndex, in: rawLine)
            var line = invisibleCharsRegex.stringByReplacingMatches(in: rawLine, options: [], range: lineRange, withTemplate: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") { continue }
            line = line.replacingOccurrences(of: "&amp;", with: "&", options: [.caseInsensitive])

            let searchRange = NSRange(line.startIndex..<line.endIndex, in: line)
            let schemeMatches = directSchemeRegex.matches(in: line, options: [], range: searchRange)
            if !schemeMatches.isEmpty {
                for m in schemeMatches {
                    if let r = Range(m.range, in: line) {
                        addIfPlausible(String(line[r]))
                    }
                }
            } else {
                let hostMatches = bareHostRegex.matches(in: line, options: [], range: searchRange)
                for m in hostMatches {
                    if let r = Range(m.range, in: line) {
                        var u = cleanCandidateUrl(String(line[r]))
                        let low = u.lowercased()
                        if !low.hasPrefix("http://") && !low.hasPrefix("https://") {
                            u = "http://\(u)"
                        }
                        addIfPlausible(u)
                    }
                }
            }
        }
        return ordered
    }

    private static func cleanCandidateUrl(_ raw: String) -> String {
        let trimChars = CharacterSet(charactersIn: " \t\r\n,;\"')]")
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: trimChars)
    }

    private static func isPlausibleStreamOrPlaylistUrl(_ url: String) -> Bool {
        let low = url.lowercased()
        return low.contains("get.php")
            || low.contains("player_api.php")
            || low.contains("panel_api.php")
            || low.contains("playlist")
            || low.contains(".m3u")
            || low.contains("type=m3u")
            || low.contains("/live/")
    }

    public static func parseM3uContent(_ rawText: String) -> LoadedPlaylistContent {
        var liveList: [LiveChannel] = []
        var vodList: [VodMovie] = []
        var seriesList: [SeriesItem] = []

        var liveCatOrder: [String] = []
        var liveCatCounts: [String: Int] = [:]
        var vodCatOrder: [String] = []
        var vodCatCounts: [String: Int] = [:]
        var seriesCatOrder: [String] = []
        var seriesCatCounts: [String: Int] = [:]

        var pendingName = ""
        var pendingLogo = ""
        var pendingGroup = "Uncategorized"
        var pendingEpg = ""
        var pendingHasExtinf = false
        var liveIndex = 1
        var vodIndex = 1
        var seriesIndex = 1

        func bump(_ counts: inout [String: Int], _ order: inout [String], group: String) {
            if counts[group] == nil { order.append(group) }
            counts[group, default: 0] += 1
        }

        for rawLine in rawText.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            let low = line.lowercased()

            if low.hasPrefix("#extinf:") {
                pendingHasExtinf = true
                pendingLogo = extractAttr(line, attr: "tvg-logo")
                pendingGroup = extractAttr(line, attr: "group-title").nonEmptyOr("Uncategorized")
                pendingEpg = extractAttr(line, attr: "tvg-id")
                let tvgName = extractAttr(line, attr: "tvg-name")
                var displayName = ""
                if let comma = line.lastIndex(of: ",") {
                    let after = line.index(after: comma)
                    if after < line.endIndex {
                        displayName = String(line[after...]).trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                }
                pendingName = displayName.nonEmptyOr(tvgName.nonEmptyOr("Channel \(liveIndex)"))
                continue
            }

            if low.hasPrefix("#extgrp:") {
                if let colon = line.firstIndex(of: ":") {
                    let grp = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !grp.isEmpty { pendingGroup = grp }
                }
                continue
            }

            if line.hasPrefix("#") { continue }

            if low.hasPrefix("http://") || low.hasPrefix("https://") || low.hasPrefix("rtsp://") || low.hasPrefix("rtmp://") {
                let title = (pendingHasExtinf && !pendingName.isEmpty) ? pendingName : "Stream \(liveIndex)"
                let group = pendingGroup.nonEmptyOr("Uncategorized")
                let catId = group.lowercased()
                let cleanLowUrl = low.split(separator: "?", maxSplits: 1).first.map(String.init) ?? low
                let titleRange = NSRange(title.startIndex..<title.endIndex, in: title)
                let groupLow = group.lowercased()

                let isSeries = low.contains("/series/")
                    || seriesNameRegex.firstMatch(in: title, options: [], range: titleRange) != nil
                    || groupLow.contains("series")

                let isMovie = !isSeries && (
                    low.contains("/movie/")
                        || low.contains("/vod/")
                        || cleanLowUrl.hasSuffix(".mp4")
                        || cleanLowUrl.hasSuffix(".mkv")
                        || cleanLowUrl.hasSuffix(".avi")
                        || cleanLowUrl.hasSuffix(".mov")
                        || cleanLowUrl.hasSuffix(".m4v")
                        || groupLow.contains("vod")
                        || groupLow.contains("movie")
                        || groupLow.contains("film")
                        || groupLow.contains("cinema")
                )

                if isSeries {
                    seriesList.append(SeriesItem(
                        id: "m3u_series_\(seriesIndex)",
                        num: seriesIndex,
                        name: title,
                        coverUrl: pendingLogo,
                        categoryId: catId,
                        categoryName: group,
                        plot: line
                    ))
                    bump(&seriesCatCounts, &seriesCatOrder, group: group)
                    seriesIndex += 1
                } else if isMovie {
                    let afterDot = cleanLowUrl.split(separator: ".").last.map(String.init) ?? "mp4"
                    let ext = String(afterDot.prefix(6)).nonEmptyOr("mp4")
                    vodList.append(VodMovie(
                        id: "m3u_vod_\(vodIndex)",
                        num: vodIndex,
                        name: title,
                        streamUrl: line,
                        posterUrl: pendingLogo,
                        categoryId: catId,
                        categoryName: group,
                        containerExt: ext
                    ))
                    bump(&vodCatCounts, &vodCatOrder, group: group)
                    vodIndex += 1
                } else {
                    liveList.append(LiveChannel(
                        id: "m3u_live_\(liveIndex)",
                        num: liveIndex,
                        name: title,
                        streamUrl: line,
                        logoUrl: pendingLogo,
                        categoryId: catId,
                        categoryName: group,
                        epgId: pendingEpg
                    ))
                    bump(&liveCatCounts, &liveCatOrder, group: group)
                    liveIndex += 1
                }

                pendingName = ""
                pendingLogo = ""
                pendingGroup = "Uncategorized"
                pendingEpg = ""
                pendingHasExtinf = false
            }
        }

        return LoadedPlaylistContent(
            liveCategories: liveCatOrder.map { MediaCategory(id: $0.lowercased(), name: $0, count: liveCatCounts[$0] ?? 0) },
            liveChannels: liveList,
            vodCategories: vodCatOrder.map { MediaCategory(id: $0.lowercased(), name: $0, count: vodCatCounts[$0] ?? 0) },
            vodMovies: vodList,
            seriesCategories: seriesCatOrder.map { MediaCategory(id: $0.lowercased(), name: $0, count: seriesCatCounts[$0] ?? 0) },
            seriesItems: seriesList,
            isXtreamBacked: false
        )
    }

    private static func extractAttr(_ extinfLine: String, attr: String) -> String {
        let pattern = "\(NSRegularExpression.escapedPattern(for: attr))\\s*=\\s*\"([^\"]*)\""
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return "" }
        let range = NSRange(extinfLine.startIndex..<extinfLine.endIndex, in: extinfLine)
        guard let match = regex.firstMatch(in: extinfLine, options: [], range: range),
              let valRange = Range(match.range(at: 1), in: extinfLine) else {
            return ""
        }
        return String(extinfLine[valRange]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
