import Foundation
import CryptoKit

public enum CryptoUtils {
    public static func sha256Bytes(_ input: String) -> [UInt8] {
        let digest = SHA256.hash(data: Data(input.utf8))
        return Array(digest)
    }

    public static func sha256Hex(_ input: String) -> String {
        sha256Bytes(input).map { String(format: "%02x", $0) }.joined()
    }

    /// Deterministic locally-administered unicast MAC address matching Android's DeviceIdentityManager.kt
    public static func deriveDeterministicMac(fingerprintHex: String) -> String {
        var bytes = Array(sha256Bytes("bindaas-mac|\(fingerprintHex)").prefix(6))
        if bytes.count < 6 {
            bytes = [0x02, 0x00, 0x00, 0x00, 0x00, 0x01]
        }
        bytes[0] = (bytes[0] & 0xFC) | 0x02
        return bytes.map { String(format: "%02x", $0) }.joined(separator: ":")
    }

    /// Deterministic 6-digit device key matching Android's DeviceIdentityManager.kt
    public static func deriveDeterministic6DigitKey(mac: String, fingerprintHex: String) -> String {
        let digest = sha256Bytes("bindaas-key|\(mac)|\(fingerprintHex)")
        guard digest.count >= 4 else { return "100000" }
        let num = (Int(digest[0] & 0x7F) << 24)
            | (Int(digest[1]) << 16)
            | (Int(digest[2]) << 8)
            | Int(digest[3])
        return String(100_000 + (num % 900_000))
    }

    public static func decodeMaybeBase64(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 4, trimmed.count % 4 == 0 else { return raw }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=\r\n")
        guard trimmed.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return raw }
        let compact = trimmed.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "")
        guard let data = Data(base64Encoded: compact),
              let decoded = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !decoded.isEmpty,
              decoded.unicodeScalars.allSatisfy({ $0.value >= 9 }) else {
            return raw
        }
        return decoded
    }
}
