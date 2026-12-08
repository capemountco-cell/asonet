import Foundation
import Security

/// Random per-install identity used to authenticate cloud backups.
/// Stored in the Keychain; shown to the user as a recovery code so they can
/// restore on a new install or device.
struct DeviceIdentity: Equatable {
    var deviceId: String
    var secret: String

    /// "ASO1-<deviceId>.<secret>"
    var recoveryCode: String { "ASO1-\(deviceId).\(secret)" }

    static func parse(recoveryCode: String) -> DeviceIdentity? {
        let trimmed = recoveryCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("ASO1-") else { return nil }
        let body = trimmed.dropFirst(5)
        guard let dot = body.firstIndex(of: ".") else { return nil }
        let id = String(body[..<dot]), secret = String(body[body.index(after: dot)...])
        guard id.count >= 16, id.count <= 64, secret.count >= 24, secret.count <= 128,
              id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }) else { return nil }
        return DeviceIdentity(deviceId: id, secret: secret)
    }

    static func generate() -> DeviceIdentity {
        var bytes = [UInt8](repeating: 0, count: 24)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let secret = bytes.map { String(format: "%02x", $0) }.joined()
        return DeviceIdentity(deviceId: UUID().uuidString.lowercased(), secret: secret)
    }

    // MARK: Keychain

    private static let service = "com.aso.app.identity"
    private static let account = "device"

    static func loadOrCreate() -> DeviceIdentity {
        if let existing = load() { return existing }
        let fresh = generate()
        save(fresh)
        return fresh
    }

    static func load() -> DeviceIdentity? {
        #if os(macOS)
        // The Mac build is ad-hoc signed, so its Keychain access group changes with
        // every build; keep the identity in preferences to avoid access prompts.
        return UserDefaults.standard.string(forKey: "aso.identity").flatMap(parse(recoveryCode:))
        #else
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data, let code = String(data: data, encoding: .utf8) else {
            // Fall back to UserDefaults if the Keychain is unavailable (e.g. some re-signed builds).
            return UserDefaults.standard.string(forKey: "aso.identity").flatMap(parse(recoveryCode:))
        }
        return parse(recoveryCode: code)
        #endif
    }

    static func save(_ identity: DeviceIdentity) {
        #if os(macOS)
        UserDefaults.standard.set(identity.recoveryCode, forKey: "aso.identity")
        #else
        let data = Data(identity.recoveryCode.utf8)
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
        UserDefaults.standard.set(identity.recoveryCode, forKey: "aso.identity")
        #endif
    }
}
