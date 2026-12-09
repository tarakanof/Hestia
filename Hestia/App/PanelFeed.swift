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
            .map { state, personSeen, battery in
                PanelReadings(batteryLevel: battery.level, charging: battery.charging, personSeen: personSeen, display: state)
            }
            .removeDuplicates()
            .values
        for await reading in readings {
            await device.report(reading)
        }
    }
}
