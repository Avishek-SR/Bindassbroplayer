package com.bindaas.broplayer.data

object ParentalHelper {
    private val adultRegex = Regex(
        "(?i)(^|[\\s|\\-_/\\[\\(.:•])(18\\+|\\+18|18\\s*only|xxx|x{3,}|adult|adults|for\\s*adults|adults\\s*only|porn|porno|pornography|erotic|erotica|nsfw|x-rated|xrated|hentai|brazzers|playboy|hustler|penthouse|redlight|red\\s*light|blue\\s*movie|sex|sexy|naughty|onlyfans|bangbros|naughty\\s*america|vivthomas|dorcel)($|[\\s|\\-_/\\]\\).:•])"
    )

    fun isAdultText(text: String): Boolean {
        val trimmed = text.trim()
        if (trimmed.isEmpty()) return false
        val lower = trimmed.lowercase()
        if (lower.contains("adult swim")) return false
        return adultRegex.containsMatchIn(lower)
    }

    fun isCategoryLocked(
        categoryId: String,
        categoryName: String,
        settings: AppSettings,
        parentalUnlocked: Boolean
    ): Boolean {
        if (!settings.parentalEnabled || parentalUnlocked) return false
        if (categoryId.isNotBlank() && settings.parentalLockedCategoryIds.contains(categoryId)) {
            return true
        }
        return settings.parentalLockAdultAuto && isAdultText(categoryName)
    }

    fun computeLockedCategoryIds(
        categories: List<MediaCategory>,
        settings: AppSettings,
        parentalUnlocked: Boolean
    ): Set<String> {
        if (!settings.parentalEnabled || parentalUnlocked) return emptySet()
        val result = HashSet<String>(settings.parentalLockedCategoryIds)
        if (settings.parentalLockAdultAuto) {
            for (cat in categories) {
                if (isAdultText(cat.name)) {
                    result.add(cat.id)
                }
            }
        }
        return result
    }

    fun isItemLocked(
        categoryId: String,
        categoryName: String,
        itemName: String,
        settings: AppSettings,
        parentalUnlocked: Boolean
    ): Boolean {
        if (!settings.parentalEnabled || parentalUnlocked) return false
        if (categoryId.isNotBlank() && settings.parentalLockedCategoryIds.contains(categoryId)) {
            return true
        }
        return settings.parentalLockAdultAuto && (isAdultText(categoryName) || isAdultText(itemName))
    }
}
