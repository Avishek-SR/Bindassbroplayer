import Foundation

public enum OrderHelpers {
    public static func applyCustomCategoryOrder(_ categories: [MediaCategory], orderedIds: [String]) -> [MediaCategory] {
        guard !orderedIds.isEmpty, categories.count > 1 else { return categories }
        var rank: [String: Int] = [:]
        for (idx, id) in orderedIds.enumerated() {
            rank[id] = idx
        }
        return categories.enumerated().sorted { lhs, rhs in
            let rl = rank[lhs.element.id] ?? Int.max
            let rr = rank[rhs.element.id] ?? Int.max
            if rl != rr { return rl < rr }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    public static func applyCustomChannelOrder(_ channels: [LiveChannel], orderedIds: [String]) -> [LiveChannel] {
        guard !orderedIds.isEmpty, channels.count > 1 else { return channels }
        var rank: [String: Int] = [:]
        for (idx, id) in orderedIds.enumerated() {
            rank[id] = idx
        }
        return channels.enumerated().sorted { lhs, rhs in
            let rl = rank[lhs.element.id] ?? Int.max
            let rr = rank[rhs.element.id] ?? Int.max
            if rl != rr { return rl < rr }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    public static func toggleLiveExtension(_ url: String) -> String {
        let low = url.lowercased()
        if low.hasSuffix(".ts") {
            return String(url.dropLast(3)) + ".m3u8"
        } else if low.hasSuffix(".m3u8") {
            return String(url.dropLast(5)) + ".ts"
        }
        return ""
    }

    public static func guessExtFromUrl(_ url: String) -> String {
        let clean = url.split(separator: "?", maxSplits: 1).first
            .map { $0.split(separator: "#", maxSplits: 1).first.map(String.init) ?? String($0) }?
            .lowercased() ?? url.lowercased()
        if clean.hasSuffix(".mkv") { return "mkv" }
        if clean.hasSuffix(".avi") { return "avi" }
        if clean.hasSuffix(".ts") { return "ts" }
        if clean.hasSuffix(".mov") { return "mov" }
        if clean.hasSuffix(".m4v") { return "m4v" }
        if clean.hasSuffix(".m3u8") { return "m3u8" }
        return "mp4"
    }

    public static func formatClock(ms: Int64) -> String {
        let totalSec = max(0, ms / 1000)
        let h = totalSec / 3600
        let m = (totalSec % 3600) / 60
        let s = totalSec % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }

    public static func formatBytesSpeed(_ bytesPerSec: Int64) -> String {
        if bytesPerSec >= 1024 * 1024 {
            return String(format: "%.1f MB/s", Double(bytesPerSec) / (1024.0 * 1024.0))
        } else if bytesPerSec >= 1024 {
            return String(format: "%d KB/s", bytesPerSec / 1024)
        }
        return ""
    }

    private static let yearRegex = try! NSRegularExpression(pattern: "\\b(19|20)\\d{2}\\b")

    public static func extractDisplayYear(releaseDate: String, title: String) -> String {
        for source in [releaseDate, title] {
            let range = NSRange(source.startIndex..<source.endIndex, in: source)
            if let match = yearRegex.firstMatch(in: source, options: [], range: range),
               let r = Range(match.range, in: source) {
                return String(source[r])
            }
        }
        return ""
    }

    public static func matchesEpisodeQuery(_ ep: SeriesEpisode, query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return true }
        let seTag = "s\(ep.seasonNum)e\(ep.episodeNum)"
        let paddedTag = String(format: "s%02de%02d", ep.seasonNum, ep.episodeNum)
        let epTag = "e\(ep.episodeNum)"
        return ep.title.lowercased().contains(q)
            || "\(ep.episodeNum)".contains(q)
            || seTag.contains(q)
            || paddedTag.contains(q)
            || epTag.contains(q)
    }

    public static func sanitizeFileName(_ raw: String, maxLen: Int = 80, fallback: String = "video") -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._- "))
        let scalars = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let cleaned = String(scalars).trimmingCharacters(in: .whitespacesAndNewlines)
        let truncated = String(cleaned.prefix(maxLen)).trimmingCharacters(in: .whitespacesAndNewlines)
        return truncated.isEmpty ? fallback : truncated
    }

    public static func isLikelyNativeAvPlayerFormat(_ url: String) -> Bool {
        let clean = url.split(separator: "?", maxSplits: 1).first.map(String.init)?.lowercased() ?? url.lowercased()
        if clean.hasSuffix(".mkv") || clean.hasSuffix(".avi") || clean.hasSuffix(".wmv") || clean.hasSuffix(".flv") {
            return false
        }
        if clean.hasPrefix("rtmp://") || clean.hasPrefix("rtsp://") {
            return false
        }
        if clean.hasSuffix(".ts") || clean.hasSuffix(".m2ts") {
            return false
        }
        return true
    }

    public static func externalPlayerUrl(mode: Int, streamUrl: String, title: String) -> URL? {
        let encodedUrl = streamUrl.urlQueryEncoded
        let encodedTitle = title.urlQueryEncoded
        switch mode {
        case 2: // VLC for Mobile
            return URL(string: "vlc-x-callback://x-callback-url/stream?url=\(encodedUrl)")
                ?? URL(string: "vlc://\(streamUrl)")
        case 3: // Infuse
            return URL(string: "infuse://x-callback-url/play?url=\(encodedUrl)")
        case 4: // Outplayer
            return URL(string: "outplayer://\(streamUrl)")
        default:
            _ = encodedTitle
            return URL(string: streamUrl)
        }
    }
}
