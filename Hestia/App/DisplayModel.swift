import Foundation
import HestiaKit

/// A change of display state and the input that caused it.
struct DisplayChange: Equatable {
    let from: DisplayState
    let to: DisplayState
    let cause: DisplayInput
}

/// Feeds inputs, stamped with the current time, to the display state machine and
/// publishes the state it computes.
@MainActor
final class DisplayModel: ObservableObject {
    @Published private(set) var state: DisplayState

    private var machine: DisplayStateMachine
    private let now: () -> Date
    private let onChange: (DisplayChange) -> Void

    init(
        settings: DisplaySettings = .init(),
        calendar: Calendar = .autoupdatingCurrent,
        now: @escaping () -> Date = { Date() },
        onChange: @escaping (DisplayChange) -> Void = Log.displayChange
    ) {
        self.now = now
        self.onChange = onChange
        machine = DisplayStateMachine(settings: settings, calendar: calendar, now: now())
        state = machine.state
    }

    func send(_ input: DisplayInput) {
        machine.handle(input, at: now())
        // Publish changes only, so the once-a-second tick doesn't redraw.
        if state != machine.state {
            let change = DisplayChange(from: state, to: machine.state, cause: input)
            state = machine.state
            onChange(change)
        }
    }
}
