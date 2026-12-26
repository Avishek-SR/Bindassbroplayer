package com.bindaas.broplayer.data

import android.annotation.SuppressLint
import android.content.Context
import android.media.MediaDrm
import android.os.Build
import android.provider.Settings
import java.net.NetworkInterface
import java.security.MessageDigest
import java.util.Collections
import java.util.Locale
import java.util.UUID

data class DeviceIdentity(
    val macAddress: String,
    val hardwareFingerprint: String,
    val deviceModel: String,
    val fallbackDeviceKey: String
)

object DeviceIdentityManager {
    private val WIDEVINE_UUID = UUID(-0x121074568629b532L, -0x5c37d8232ae2de13L)

    fun resolveIdentity(context: Context): DeviceIdentity {
        val fingerprint = computeHardwareFingerprint(context.applicationContext)
        val realMac = readRealMacAddress()
        val mac = realMac ?: deriveDeterministicMac(fingerprint)
        val fallbackKey = deriveDeterministic6DigitKey(mac, fingerprint)
        val model = "${Build.MANUFACTURER} ${Build.MODEL}".trim()
            .replace(Regex("\\s+"), " ")
            .take(120)
        return DeviceIdentity(
            macAddress = mac,
            hardwareFingerprint = fingerprint,
            deviceModel = model,
            fallbackDeviceKey = fallbackKey
        )
    }

    private fun readRealMacAddress(): String? {
        return try {
            val interfaces = Collections.list(NetworkInterface.getNetworkInterfaces())
                .sortedBy { iface ->
                    when {
                        iface.name.equals("eth0", ignoreCase = true) -> 0
                        iface.name.equals("wlan0", ignoreCase = true) -> 1
                        else -> 2
                    }
                }
            for (iface in interfaces) {
                if (iface.isLoopback) continue
                val hw = iface.hardwareAddress ?: continue
                if (hw.size != 6) continue
                val formatted = hw.joinToString(":") { b -> String.format(Locale.US, "%02x", b) }
                if (formatted == "02:00:00:00:00:00" || formatted == "00:00:00:00:00:00") continue
                return formatted
            }
            null
        } catch (_: Exception) {
            null
        }
    }

    @SuppressLint("HardwareIds")
    private fun computeHardwareFingerprint(context: Context): String {
        val sb = StringBuilder()

        // 1. Widevine DRM Device Unique ID survives app uninstall & reinstall on Android TV & phones
        var drm: MediaDrm? = null
        try {
            drm = MediaDrm(WIDEVINE_UUID)
            val idBytes = drm.getPropertyByteArray(MediaDrm.PROPERTY_DEVICE_UNIQUE_ID)
            if (idBytes.isNotEmpty()) {
                sb.append("wv:")
                sb.append(idBytes.joinToString("") { String.format(Locale.US, "%02x", it) })
                sb.append('|')
            }
        } catch (_: Exception) {
        } finally {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    drm?.close()
                } else {
                    @Suppress("DEPRECATION")
                    drm?.release()
                }
            } catch (_: Exception) {
            }
        }

        // 2. ANDROID_ID (persists across reinstalls for the same app signing key on Android 8+)
        try {
            val androidId = Settings.Secure.getString(context.contentResolver, Settings.Secure.ANDROID_ID)
            if (!androidId.isNullOrBlank() && androidId != "9774d56d682e549c") {
                sb.append("aid:").append(androidId.lowercase(Locale.US)).append('|')
            }
        } catch (_: Exception) {
        }

        sb.append("hw:")
            .append(Build.BRAND).append(':')
            .append(Build.DEVICE).append(':')
            .append(Build.BOARD).append(':')
            .append(Build.HARDWARE)

        return sha256Hex(sb.toString())
    }

    private fun deriveDeterministicMac(fingerprintHex: String): String {
        val digest = MessageDigest.getInstance("SHA-256")
            .digest(("bindaas-mac|" + fingerprintHex).toByteArray(Charsets.UTF_8))
        val bytes = digest.copyOf(6)
        // Locally administered unicast MAC bit
        bytes[0] = ((bytes[0].toInt() and 0xFC) or 0x02).toByte()
        return bytes.joinToString(":") { b -> String.format(Locale.US, "%02x", b) }
    }

    private fun deriveDeterministic6DigitKey(mac: String, fingerprintHex: String): String {
        val digest = MessageDigest.getInstance("SHA-256")
            .digest(("bindaas-key|" + mac + "|" + fingerprintHex).toByteArray(Charsets.UTF_8))
        val num = ((digest[0].toInt() and 0x7F) shl 24) or
            ((digest[1].toInt() and 0xFF) shl 16) or
            ((digest[2].toInt() and 0xFF) shl 8) or
            (digest[3].toInt() and 0xFF)
        val sixDigit = 100000 + (num % 900000)
        return sixDigit.toString()
    }

    private fun sha256Hex(input: String): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(input.toByteArray(Charsets.UTF_8))
        return digest.joinToString("") { String.format(Locale.US, "%02x", it) }
    }
}
