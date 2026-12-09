import Foundation

/// What the panel reports to Home Assistant.
public struct PanelReadings: Equatable, Sendable {
    /// 0–100, nil when the iPad doesn't know (the simulator).
    public var batteryLevel: Int?
    /// Plugged in (charging or full); nil when unknown.
    public var charging: Bool?
    public var personSeen: Bool
    public var display: DisplayState

    public init(batteryLevel: Int?, charging: Bool?, personSeen: Bool, display: DisplayState) {
        self.batteryLevel = batteryLevel.map { min(100, max(0, $0)) }
        self.charging = charging
        self.personSeen = personSeen
        self.display = display
    }
}

/// The four sensors and their webhook payloads. HA names the entities after
/// the device: `sensor.hestia_battery_level`, `binary_sensor.hestia_charging`,
/// `binary_sensor.hestia_presence`, `sensor.hestia_display_state`.
/// https://developers.home-assistant.io/docs/api/native-app-integration/sensors
public enum HAPanelSensors {
    public enum ID: String, CaseIterable, Sendable {
        case batteryLevel = "battery_level"
        case charging = "battery_charging"
        case presence
        case displayState = "display_state"
    }

    /// One `register_sensor` message per sensor (HA takes one at a time); it
    /// also sets the state, and for a known sensor only updates it.
    public static func registrations(_ readings: PanelReadings) -> [JSONValue] {
        ID.allCases.map { HAMobileApp.message("register_sensor", .object(definition($0).merging(state($0, readings)) { $1 })) }
    }

    /// One `update_sensor_states` message with all four.
    public static func update(_ readings: PanelReadings) -> JSONValue {
        HAMobileApp.message("update_sensor_states", .array(ID.allCases.map { .object(state($0, readings)) }))
    }

    public enum UpdateOutcome: Equatable, Sendable {
        case updated
        /// HA lost some sensors (`not_registered`): register them again.
        case needsRegistration
    }

    /// Reads `update_sensor_states`' answer: `{unique_id: {"success": …}}`.
    /// Fails closed when a sensor is missing or the shape is off; a sensor the
    /// owner disabled in HA (`is_disabled`) counts as updated.
    public static func outcome(of data: Data) throws -> UpdateOutcome {
        guard let answer = JSONValue(data: data)?.object else { throw HAMobileAppError.malformedResponse }
        var outcome = UpdateOutcome.updated
        for id in ID.allCases {
            guard let result = answer[id.rawValue], let success = result["success"]?.bool else {
                throw HAMobileAppError.malformedResponse
            }
            if !success {
                guard result["error"]?["code"]?.string == "not_registered" else {
                    throw HAMobileAppError.malformedResponse
                }
                outcome = .needsRegistration
            }
        }
        return outcome
    }

    private static func definition(_ id: ID) -> [String: JSONValue] {
        switch id {
        case .batteryLevel:
            [
                "name": "Battery Level", "device_class": "battery", "unit_of_measurement": "%",
                "state_class": "measurement", "entity_category": "diagnostic",
            ]
        case .charging:
            ["name": "Charging", "device_class": "battery_charging", "entity_category": "diagnostic"]
        case .presence:
            ["name": "Presence", "device_class": "occupancy"]
        case .displayState:
            ["name": "Display State"]
        }
    }

    private static func state(_ id: ID, _ readings: PanelReadings) -> [String: JSONValue] {
        let type: JSONValue
        let state: JSONValue
        let icon: String
        switch id {
        case .batteryLevel:
            type = "sensor"
            state = readings.batteryLevel.map { .number(Double($0)) } ?? .null
            icon = batteryIcon(readings.batteryLevel)
        case .charging:
            type = "binary_sensor"
            state = readings.charging.map(JSONValue.bool) ?? .null
            icon = readings.charging == true ? "mdi:power-plug" : "mdi:power-plug-off"
        case .presence:
            type = "binary_sensor"
            state = .bool(readings.personSeen)
            icon = readings.personSeen ? "mdi:account" : "mdi:account-outline"
        case .displayState:
            type = "sensor"
            state = .string(readings.display.rawValue)
            icon = readings.display == .night ? "mdi:weather-night" : "mdi:tablet-dashboard"
        }
        return ["unique_id": .string(id.rawValue), "type": type, "state": state, "icon": .string(icon)]
    }

    private static func batteryIcon(_ level: Int?) -> String {
        guard let level else { return "mdi:battery-unknown" }
        if level >= 95 { return "mdi:battery" }
        if level < 10 { return "mdi:battery-outline" }
        return "mdi:battery-\(level / 10 * 10)"
    }
}
