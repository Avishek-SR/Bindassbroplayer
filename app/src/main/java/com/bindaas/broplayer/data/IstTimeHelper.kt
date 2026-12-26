package com.bindaas.broplayer.data

import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.TimeZone

data class IstDayOption(
    val dayKey: String,
    val label: String
)

object IstTimeHelper {
    private val istZone: TimeZone = TimeZone.getTimeZone("Asia/Kolkata")

    fun nowEpochSec(): Long = System.currentTimeMillis() / 1000L

    fun formatCurrentIstClock(use24Hour: Boolean): String {
        val pattern = if (use24Hour) "HH:mm 'IST'" else "h:mm a 'IST'"
        val fmt = SimpleDateFormat(pattern, Locale.US).apply { timeZone = istZone }
        return fmt.format(Date())
    }

    fun formatIstTime(epochSec: Long, rawFallback: String, use24Hour: Boolean): String {
        if (epochSec > 0L) {
            val pattern = if (use24Hour) "HH:mm" else "h:mm a"
            val fmt = SimpleDateFormat(pattern, Locale.US).apply { timeZone = istZone }
            return fmt.format(Date(epochSec * 1000L))
        }
        return rawFallback.substringAfter(' ', rawFallback).take(5)
    }

    fun formatIstDateAndTime(epochSec: Long, rawFallback: String, use24Hour: Boolean): String {
        if (epochSec > 0L) {
            val pattern = if (use24Hour) "dd MMM • HH:mm" else "dd MMM • h:mm a"
            val fmt = SimpleDateFormat(pattern, Locale.US).apply { timeZone = istZone }
            return fmt.format(Date(epochSec * 1000L))
        }
        return rawFallback.take(16)
    }

    fun istDayKey(epochSec: Long): String {
        if (epochSec <= 0L) return ""
        val fmt = SimpleDateFormat("yyyy-MM-dd", Locale.US).apply { timeZone = istZone }
        return fmt.format(Date(epochSec * 1000L))
    }

    fun last7IstDays(): List<IstDayOption> {
        val cal = Calendar.getInstance(istZone, Locale.US)
        val keyFmt = SimpleDateFormat("yyyy-MM-dd", Locale.US).apply { timeZone = istZone }
        val dateFmt = SimpleDateFormat("dd MMM", Locale.US).apply { timeZone = istZone }
        val dayNameFmt = SimpleDateFormat("EEE", Locale.US).apply { timeZone = istZone }
        val out = ArrayList<IstDayOption>(7)
        for (i in 0 until 7) {
            val d = cal.time
            val key = keyFmt.format(d)
            val dateLabel = dateFmt.format(d)
            val title = when (i) {
                0 -> "Today • $dateLabel"
                1 -> "Yesterday • $dateLabel"
                else -> "${dayNameFmt.format(d)} • $dateLabel"
            }
            out.add(IstDayOption(dayKey = key, label = title))
            cal.add(Calendar.DAY_OF_YEAR, -1)
        }
        return out
    }

    fun formatDateAdded(epochSec: Long): String {
        if (epochSec <= 0L) return ""
        val fmt = SimpleDateFormat("dd/MM/yyyy", Locale.US).apply { timeZone = istZone }
        return fmt.format(Date(epochSec * 1000L))
    }

    fun formatDurationMins(startEpoch: Long, stopEpoch: Long): String {
        if (startEpoch <= 0L || stopEpoch <= startEpoch) return ""
        val mins = ((stopEpoch - startEpoch) / 60L).coerceAtLeast(1L)
        return "${mins}m"
    }

    fun programProgress(program: EpgProgram, nowSec: Long): Float {
        if (program.startEpoch <= 0L || program.stopEpoch <= program.startEpoch) return 0f
        return ((nowSec - program.startEpoch).toFloat() / (program.stopEpoch - program.startEpoch).toFloat()).coerceIn(0f, 1f)
    }

    fun isNowPlaying(program: EpgProgram, nowSec: Long): Boolean {
        return program.startEpoch in 1..nowSec && program.stopEpoch > nowSec
    }

    fun isUpcomingOrLive(program: EpgProgram, nowSec: Long): Boolean {
        if (program.stopEpoch <= 0L) return true
        return program.stopEpoch > nowSec
    }

    fun isPastCatchup(program: EpgProgram, nowSec: Long): Boolean {
        return program.startEpoch > 0L && program.stopEpoch in 1..nowSec
    }
}
