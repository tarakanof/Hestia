import Foundation
import HestiaKit

/// Launch arguments for checking screens in the simulator. Debug builds only:
/// release builds (what the iPad gets) ignore them.
///
/// - `-simulate-person`: a person is seen at launch, so Glance shows.
/// - `-sample-calendar`: fictional events instead of the iPad's calendars.
/// - `-sample-home-assistant`: a pretend Home Assistant, signed in, serving
///   the same fictional family's calendars through the real HA client.
struct DebugOptions {
    var simulatePerson = false
    var sampleCalendar = false
    var sampleHomeAssistant = false

    static let current = DebugOptions(arguments: ProcessInfo.processInfo.arguments)

    init(arguments: [String]) {
        #if DEBUG
        simulatePerson = arguments.contains("-simulate-person")
        sampleCalendar = arguments.contains("-sample-calendar")
        sampleHomeAssistant = arguments.contains("-sample-home-assistant")
        #endif
    }
}
