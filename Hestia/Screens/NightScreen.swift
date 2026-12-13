import HestiaKit
import SwiftUI

/// Night (Frame theme): near black with a dim brown narrow clock that doesn't
/// light up the room.
struct NightScreen: View {
    var body: some View {
        TimelineView(.everyMinute) { context in
            let time = ClockText.time(context.date, locale: .autoupdatingCurrent, timeZone: .autoupdatingCurrent)
            VStack(alignment: .leading, spacing: 10) {
                Text(time)
                .rollingDigits(time)
                .font(Frame.number(260))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                FrameDateLine(date: context.date, size: 18)
            }
            .foregroundColor(Color(red: 0.227, green: 0.184, blue: 0.149))  // #3A2F26
            .padding(.leading, 64)
            .padding(.bottom, 120)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .background(Color.black.ignoresSafeArea())
        }
    }
}

#Preview("Night") {
    NightScreen()
}
