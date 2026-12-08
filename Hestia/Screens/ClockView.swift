import HestiaKit
import SwiftUI

/// The current time, updated every minute.
struct ClockView: View {
    var body: some View {
        TimelineView(.everyMinute) { context in
            Text(ClockText.time(
                context.date, locale: .autoupdatingCurrent, timeZone: .autoupdatingCurrent
            ))
            .font(.system(size: 200))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
        }
    }
}
