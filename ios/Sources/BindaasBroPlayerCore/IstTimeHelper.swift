import Foundation

public struct IstDayOption: Identifiable, Equatable, Hashable, Sendable {
    public var id: String { dayKey }
    public var dayKey: String
    public var label: String

    public init(dayKey: String, label: String) {
        self.dayKey = dayKey
        self.label = label
    }
}

public enum IstTimeHelper {
    public static let istZone = TimeZone(identifier: "Asia/Kolkata") ?? TimeZone(secondsFromGMT: 19_800)!

    private static func makeFormatter(_ pattern: String) -> DateFormatter {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = istZone
        fmt.dateFormat = pattern
        return fmt
    }

    public static func nowEpochSec() -> Int64 {
        Int64(Date().timeIntervalSince1970)
    }

    public static func formatCurrentIstClock(use24Hour: Bool, now: Date = Date()) -> String {
        let pattern = use24Hour ? "HH:mm 'IST'" : "h:mm a 'IST'"
        return makeFormatter(pattern).string(from: now)
    }

    public static func formatIstTime(epochSec: Int64, rawFallback: String, use24Hour: Bool) -> String {
        if epochSec > 0 {
            let pattern = use24Hour ? "HH:mm" : "h:mm a"
            return makeFormatter(pattern).string(from: Date(timeIntervalSince1970: TimeInterval(epochSec)))
        }
        if let space = rawFallback.firstIndex(of: " ") {
            let after = rawFallback.index(after: space)
            return String(rawFallback[after...].prefix(5))
        }
        return String(rawFallback.prefix(5))
    }

    public static func formatIstDateAndTime(epochSec: Int64, rawFallback: String, use24Hour: Bool) -> String {
        if epochSec > 0 {
            let pattern = use24Hour ? "dd MMM • HH:mm" : "dd MMM • h:mm a"
            return makeFormatter(pattern).string(from: Date(timeIntervalSince1970: TimeInterval(epochSec)))
        }
        return String(rawFallback.prefix(16))
    }

    public static func istDayKey(epochSec: Int64) -> String {
        guard epochSec > 0 else { return "" }
        return makeFormatter("yyyy-MM-dd").string(from: Date(timeIntervalSince1970: TimeInterval(epochSec)))
    }

    public static func last7IstDays(from now: Date = Date()) -> [IstDayOption] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = istZone
        let keyFmt = makeFormatter("yyyy-MM-dd")
        let dateFmt = makeFormatter("dd MMM")
        let dayNameFmt = makeFormatter("EEE")
        var out: [IstDayOption] = []
        var current = now
        for i in 0..<7 {
            let key = keyFmt.string(from: current)
            let dateLabel = dateFmt.string(from: current)
            let title: String
            switch i {
            case 0: title = "Today • \(dateLabel)"
            case 1: title = "Yesterday • \(dateLabel)"
            default: title = "\(dayNameFmt.string(from: current)) • \(dateLabel)"
            }
            out.append(IstDayOption(dayKey: key, label: title))
            current = cal.date(byAdding: .day, value: -1, to: current) ?? current.addingTimeInterval(-86_400)
        }
        return out
    }

    public static func formatDateAdded(epochSec: Int64) -> String {
        guard epochSec > 0 else { return "" }
        return makeFormatter("dd/MM/yyyy").string(from: Date(timeIntervalSince1970: TimeInterval(epochSec)))
    }

    public static func formatDurationMins(startEpoch: Int64, stopEpoch: Int64) -> String {
        guard startEpoch > 0, stopEpoch > startEpoch else { return "" }
        let mins = max(1, (stopEpoch - startEpoch) / 60)
        return "\(mins)m"
    }

    public static func programProgress(_ program: EpgProgram, nowSec: Int64) -> Double {
        guard program.startEpoch > 0, program.stopEpoch > program.startEpoch else { return 0 }
        let frac = Double(nowSec - program.startEpoch) / Double(program.stopEpoch - program.startEpoch)
        return min(1.0, max(0.0, frac))
    }

    public static func isNowPlaying(_ program: EpgProgram, nowSec: Int64) -> Bool {
        program.startEpoch >= 1 && program.startEpoch <= nowSec && program.stopEpoch > nowSec
    }

    public static func isUpcomingOrLive(_ program: EpgProgram, nowSec: Int64) -> Bool {
        if program.stopEpoch <= 0 { return true }
        return program.stopEpoch > nowSec
    }

    public static func isPastCatchup(_ program: EpgProgram, nowSec: Int64) -> Bool {
        program.startEpoch > 0 && program.stopEpoch >= 1 && program.stopEpoch <= nowSec
    }
}
