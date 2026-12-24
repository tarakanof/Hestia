import Combine
import Foundation
import HestiaKit

/// Feeds the panel's readings (display state, presence, battery) to its Home
/// Assistant device whenever one of them changes, and has it send everything
/// again when the network comes back.
@MainActor
final class PanelFeed: ObservableObject {
    private let battery: BatteryMonitor
    private let network = NetworkWatch()

    init(battery: BatteryMonitor = BatteryMonitor()) {
        self.battery = battery
    }

    /// Runs until cancelled.
    func run(display: DisplayModel, device: HAPanelDevice) async {
        battery.start()
        network.start {
            Task { await device.resend() }
        }
        defer { network.stop() }
        let readings = display.$state
            .combineLatest(display.$personSeen, battery.$reading)
            // Not on the main actor: `.values` asks for each value from a
            // cooperative thread, where a main-actor closure traps.
            .map(Self.readings)
            .removeDuplicates()
            // Two can change at once (a touch unlocks and is someone there):
            // the latest waits its turn and isn't dropped.
            .buffer(size: 1, prefetch: .keepFull, whenFull: .dropOldest)
            .values
        for await reading in readings {
            await device.report(reading)
        }
    }

    nonisolated static func readings(
        _ state: DisplayState, _ personSeen: Bool, _ battery: BatteryMonitor.Reading
    ) -> PanelReadings {
        PanelReadings(batteryLevel: battery.level, charging: battery.charging, personSeen: personSeen, display: state)
    }
}
