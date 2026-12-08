import Foundation
import HestiaKit

/// Feeds inputs, stamped with the current time, to the display state machine and
/// publishes the state it computes.
@MainActor
final class DisplayModel: ObservableObject {
    @Published private(set) var state: DisplayState

    private var machine: DisplayStateMachine
    private let now: () -> Date

    init(
        settings: DisplaySettings = .init(),
        calendar: Calendar = .autoupdatingCurrent,
        now: @escaping () -> Date = { Date() }
    ) {
        self.now = now
        machine = DisplayStateMachine(settings: settings, calendar: calendar, now: now())
        state = machine.state
    }

    func send(_ input: DisplayInput) {
        machine.handle(input, at: now())
        // Publish changes only, so the once-a-second tick doesn't redraw.
        if state != machine.state {
            state = machine.state
        }
    }
}
