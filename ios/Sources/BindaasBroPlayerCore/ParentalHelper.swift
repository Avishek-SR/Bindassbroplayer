import Foundation

public enum ParentalHelper {
    private static let adultRegex = try! NSRegularExpression(
        pattern: "(^|[\\s|\\-_/\\[\\(.:•])(18\\+|\\+18|18\\s*only|xxx|x{3,}|adult|adults|for\\s*adults|adults\\s*only|porn|porno|pornography|erotic|erotica|nsfw|x-rated|xrated|hentai|brazzers|playboy|hustler|penthouse|redlight|red\\s*light|blue\\s*movie|sex|sexy|naughty|onlyfans|bangbros|naughty\\s*america|vivthomas|dorcel)($|[\\s|\\-_/\\]\\).:•])",
        options: [.caseInsensitive]
    )

    public static func isAdultText(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let lower = trimmed.lowercased()
        if lower.contains("adult swim") { return false }
        let range = NSRange(lower.startIndex..<lower.endIndex, in: lower)
        return adultRegex.firstMatch(in: lower, options: [], range: range) != nil
    }

    public static func isCategoryLocked(
        categoryId: String,
        categoryName: String,
        settings: AppSettings,
        parentalUnlocked: Bool
    ) -> Bool {
        if !settings.parentalEnabled || parentalUnlocked { return false }
        if !categoryId.isEmpty && settings.parentalLockedCategoryIds.contains(categoryId) {
            return true
        }
        return settings.parentalLockAdultAuto && isAdultText(categoryName)
    }

    public static func computeLockedCategoryIds(
        categories: [MediaCategory],
        settings: AppSettings,
        parentalUnlocked: Bool
    ) -> Set<String> {
        if !settings.parentalEnabled || parentalUnlocked { return [] }
        var result = settings.parentalLockedCategoryIds
        if settings.parentalLockAdultAuto {
            for cat in categories where isAdultText(cat.name) {
                result.insert(cat.id)
            }
        }
        return result
    }

    public static func isItemLocked(
        categoryId: String,
        categoryName: String,
        itemName: String,
        settings: AppSettings,
        parentalUnlocked: Bool
    ) -> Bool {
        if !settings.parentalEnabled || parentalUnlocked { return false }
        if !categoryId.isEmpty && settings.parentalLockedCategoryIds.contains(categoryId) {
            return true
        }
        return settings.parentalLockAdultAuto && (isAdultText(categoryName) || isAdultText(itemName))
    }
}
