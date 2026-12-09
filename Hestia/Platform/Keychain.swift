import Foundation
import HestiaKit
import Security

/// One generic-password Keychain item of Hestia's. Readable after the first
/// unlock (the panel starts unattended after a restart), never synced or moved
/// to another device. Secrets live here and nowhere else (AGENTS.md → Security).
struct KeychainItem {
    let account: String
    private let service = Bundle.main.bundleIdentifier ?? "io.github.tarakanof.hestia"

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    func read() throws -> Data? {
        var search = query
        search[kSecReturnData as String] = true
        search[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(search as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { throw KeychainError(status: status) }
        return data
    }

    func write(_ data: Data) throws {
        let update: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var add = query
            add.merge(update) { $1 }
            status = SecItemAdd(add as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    /// Adds the item; fails with `errSecDuplicateItem` when it exists.
    func add(_ data: Data) throws {
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    func delete() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }
}

struct KeychainError: Error {
    var status: OSStatus
}

/// The settings PIN in the Keychain.
struct KeychainPinStore: PinStore {
    private let item = KeychainItem(account: "settings.pin")

    func load() throws -> String? {
        try item.read().map { String(decoding: $0, as: UTF8.self) }
    }

    func create(_ pin: String) throws {
        try item.add(Data(pin.utf8))
    }

    func replace(_ pin: String) throws {
        try item.write(Data(pin.utf8))
    }

    func delete() throws {
        try item.delete()
    }
}

/// Hestia ran on this iPad (`PinRecovery`). Holds no secret.
struct KeychainInstallMark: InstallMark {
    private let item = KeychainItem(account: "install.mark")

    func exists() throws -> Bool {
        try item.read() != nil
    }

    func set() throws {
        try item.write(Data("1".utf8))
    }
}

/// The wrong-PIN count and lock, in UserDefaults: not secret, and it must
/// outlive a relaunch.
struct DefaultsPinAttempts: PinAttemptStore {
    private let key = "settings.pinAttempts"

    func load() -> PinGuard? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(PinGuard.self, from: $0) }
    }

    func save(_ guardian: PinGuard) {
        if let data = try? JSONEncoder().encode(guardian) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
