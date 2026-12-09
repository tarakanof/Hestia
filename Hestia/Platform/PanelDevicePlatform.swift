import Foundation
import HestiaKit
import Network
import UIKit

/// The mobile_app registration (its webhook ID is a secret) as one Keychain item.
struct KeychainRegistrationStore: HARegistrationStore {
    private let item = KeychainItem(account: "ha.registration")

    func load() throws -> HARegistration? {
        try item.read().map { try JSONDecoder().decode(HARegistration.self, from: $0) }
    }

    func save(_ registration: HARegistration) throws {
        try item.write(JSONEncoder().encode(registration))
    }

    func clear() throws {
        try item.delete()
    }
}

@MainActor
enum PanelDeviceInfo {
    /// This iPad's identity towards HA. The device ID is made once and kept in
    /// the Keychain, which outlives a reinstall, so HA keeps one device for
    /// the panel.
    static func current() -> HADeviceInfo {
        let bundle = Bundle.main.infoDictionary ?? [:]
        let version = bundle["CFBundleShortVersionString"] as? String ?? "0"
        let build = bundle["CFBundleVersion"] as? String ?? "0"
        return HADeviceInfo(
            deviceID: deviceID(),
            appVersion: "\(version) (\(build))",
            osVersion: UIDevice.current.systemVersion,
            model: modelIdentifier()
        )
    }

    private static func deviceID() -> String {
        let item = KeychainItem(account: "ha.deviceID")
        if let data = try? item.read(), let id = String(data: data, encoding: .utf8), !id.isEmpty {
            return id
        }
        let id = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        do {
            try item.write(Data(id.utf8))
        } catch {
            Log.homeAssistant.error("device id not kept: keychain")
        }
        return id
    }

    /// `iPad7,5`; the simulator reports the model it plays.
    private static func modelIdentifier() -> String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] {
            return simulated
        }
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}

/// The battery level and whether the iPad is plugged in, as UIKit reports them.
@MainActor
final class BatteryMonitor: ObservableObject {
    struct Reading: Equatable {
        var level: Int?
        var charging: Bool?
    }

    @Published private(set) var reading = Reading()
    private var observers: [NSObjectProtocol] = []

    func start() {
        guard observers.isEmpty else { return }
        UIDevice.current.isBatteryMonitoringEnabled = true
        read()
        for name in [UIDevice.batteryLevelDidChangeNotification, UIDevice.batteryStateDidChangeNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.read() }
            })
        }
    }

    private func read() {
        let device = UIDevice.current
        let level = device.batteryLevel
        let charging: Bool? = switch device.batteryState {
        case .unknown: nil
        case .unplugged: false
        case .charging, .full: true
        @unknown default: nil
        }
        reading = Reading(level: level < 0 ? nil : Int((level * 100).rounded()), charging: charging)
    }
}

/// Calls `regained` when the network comes back after being lost.
final class NetworkWatch: @unchecked Sendable {
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "hestia.network")
    // Touched only on `queue`.
    private var wasSatisfied: Bool?

    func start(regained: @escaping @Sendable () -> Void) {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let satisfied = path.status == .satisfied
            if satisfied, self.wasSatisfied == false { regained() }
            self.wasSatisfied = satisfied
        }
        monitor.start(queue: queue)
    }

    func stop() {
        monitor.cancel()
    }
}
