import Foundation

/// Colours for calendars that bring none (Home Assistant has no calendar
/// colour, ADR 0008). Bright enough for white text on an event card.
public enum CalendarPalette {
    public struct Swatch: Equatable, Sendable {
        /// Shown in Settings and read by VoiceOver.
        public var name: String
        public var color: EventColor
    }

    public static let swatches: [Swatch] = [
        Swatch(name: "Blue", color: hex(0x3E6FF5)),
        Swatch(name: "Pink", color: hex(0xDE3F7B)),
        Swatch(name: "Green", color: hex(0x0E9F6E)),
        Swatch(name: "Violet", color: hex(0x7C4DFF)),
        Swatch(name: "Orange", color: hex(0xE8711C)),
        Swatch(name: "Teal", color: hex(0x0A8FA3)),
        Swatch(name: "Brown", color: hex(0x9C5B2E)),
        Swatch(name: "Slate", color: hex(0x55657A)),
    ]

    public static var colors: [EventColor] { swatches.map(\.color) }

    /// The colour a calendar gets when nothing else claims it: FNV-1a of its
    /// ID, so it is the same on every launch (Swift's `Hasher` is seeded per
    /// process).
    public static func preferredIndex(for id: String) -> Int {
        var hash: UInt32 = 2_166_136_261
        for byte in id.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 16_777_619
        }
        return Int(hash % UInt32(swatches.count))
    }

    /// A palette index per calendar. A colour chosen in Settings wins; the
    /// others take their preferred colour, or the next one nobody has yet, in
    /// ID order so the result doesn't depend on the order HA lists them in.
    /// Colours repeat only once every one is taken.
    public static func assign(_ ids: [String], chosen: [String: Int]) -> [String: Int] {
        let count = swatches.count
        var result: [String: Int] = [:]
        var taken = Set<Int>()
        for id in Set(ids) {
            if let index = chosen[id], (0..<count).contains(index) {
                result[id] = index
                taken.insert(index)
            }
        }
        for id in Set(ids).sorted() where result[id] == nil {
            let preferred = preferredIndex(for: id)
            if taken.count >= count { taken.removeAll() }
            let free = (0..<count).map { (preferred + $0) % count }.first { !taken.contains($0) }!
            result[id] = free
            taken.insert(free)
        }
        return result
    }

    private static func hex(_ value: UInt32) -> EventColor {
        EventColor(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}
