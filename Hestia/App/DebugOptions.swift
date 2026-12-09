import Foundation
import HestiaKit

/// Launch arguments for checking screens in the simulator. Debug builds only:
/// release builds (what the iPad gets) ignore them.
///
/// - `-simulate-person`: a person is seen at launch, so Glance shows (the fake
///   camera, showing a person unless its file says otherwise).
/// - `-fake-camera`: a fake front camera driven by a file (`FakeCamera`).
/// - `-presence-overlay`: shows the latest presence frame in a corner.
/// - `-sample-calendar`: fictional events instead of the iPad's calendars.
struct DebugOptions {
    var simulatePerson = false
    var fakeCamera = false
    var presenceOverlay = false
    var sampleCalendar = false

    static let current = DebugOptions(arguments: ProcessInfo.processInfo.arguments)

    init(arguments: [String]) {
        #if DEBUG
        simulatePerson = arguments.contains("-simulate-person")
        fakeCamera = simulatePerson || arguments.contains("-fake-camera")
        presenceOverlay = arguments.contains("-presence-overlay")
        sampleCalendar = arguments.contains("-sample-calendar")
        #endif
    }
}

/// Serves `GlanceSample` events; never touches the iPad's calendars.
struct SampleCalendar: CalendarSource {
    func events(in interval: DateInterval) async throws -> [CalendarEvent] {
        await GlanceSample.events.filter { $0.start < interval.end && $0.end > interval.start }
    }
}
