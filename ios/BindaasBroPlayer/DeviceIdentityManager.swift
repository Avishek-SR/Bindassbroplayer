import Foundation
import Security
#if canImport(UIKit)
import UIKit
#endif

/// Hardware-bound deterministic MAC & 6-digit Device Key persisted in the iOS Keychain
/// so the identity survives app uninstall and reinstall on the same physical iPhone/iPad.
enum DeviceIdentityManager {
    private static let service = "com.bindaas.broplayer.identity"
    private static let seedAccount = "device_fingerprint_seed_v1"

    static func resolveIdentity() -> DeviceIdentity {
        let seed = loadOrCreateKeychainSeed()
        let model = readHardwareModel()
        let fingerprint = CryptoUtils.sha256Hex("ios|\(seed)|\(model)")
        let mac = CryptoUtils.deriveDeterministicMac(fingerprintHex: fingerprint)
        let fallbackKey = CryptoUtils.deriveDeterministic6DigitKey(mac: mac, fingerprintHex: fingerprint)
        return DeviceIdentity(
            macAddress: mac,
            hardwareFingerprint: fingerprint,
            deviceModel: model,
            fallbackDeviceKey: fallbackKey
        )
    }

    private static func loadOrCreateKeychainSeed() -> String {
        if let existing = readKeychainString(account: seedAccount), !existing.isEmpty {
            return existing
        }

        // Fall back to identifierForVendor on first install so the seed is tied to this device
        let vendorId: String
        #if canImport(UIKit)
        vendorId = UIDevice.current.identifierForVendor?.uuidString ?? UUID().uuidString
        #else
        vendorId = UUID().uuidString
        #endif
        let newSeed = "idv:\(vendorId)|rnd:\(UUID().uuidString)"
        saveKeychainString(account: seedAccount, value: newSeed)
        return newSeed
    }

    private static func readHardwareModel() -> String {
        var systemInfo = utsname()
        uname(&systemInfo)
        let machine = withUnsafePointer(to: &systemInfo.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) {
                String(validatingUTF8: $0) ?? "iPhone"
            }
        }
        #if canImport(UIKit)
        let prefix = UIDevice.current.userInterfaceIdiom == .pad ? "Apple iPad" : "Apple iPhone"
        return "\(prefix) (\(machine))".prefix(120).description
        #else
        return "Apple \(machine)"
        #endif
    }

    private static func readKeychainString(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    private static func saveKeychainString(account: String, value: String) {
        let data = Data(value.utf8)
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(baseQuery as CFDictionary)
        var addQuery = baseQuery
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        addQuery[kSecAttrSynchronizable as String] = false
        SecItemAdd(addQuery as CFDictionary, nil)
    }
}
