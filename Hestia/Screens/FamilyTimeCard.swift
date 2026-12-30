import HestiaKit
import SwiftUI

struct FamilyTimeCard: View {
    @Environment(\.pageLook) private var look
    @Environment(\.menuButtonShown) private var menuButtonShown
    let day: AgendaDay
    let family: Family
    let coverage: ScheduleCoverage
    let now: Date
    let calendar: Calendar
    let close: () -> Void
    @State private var excluded = Set<UUID>()
    @State private var minimum = 60

    var body: some View {
        let selected = Set(family.members.map(\.id)).subtracting(excluded)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Time together").font(look.heading(22))
                Spacer()
                Button("Done", action: close).frame(minHeight: 44)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())]) {
                        ForEach(family.members) { member in
                            let chosen = selected.contains(member.id)
                            Button {
                                if chosen { excluded.insert(member.id) } else { excluded.remove(member.id) }
                            } label: {
                                HStack {
                                    Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                                    Text(verbatim: member.name).lineLimit(1).minimumScaleFactor(0.7)
                                }
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .foregroundColor(chosen ? look.onChosen : look.ink)
                                .background(chosen ? look.chosen : look.rule.opacity(0.2), in: look.pill)
                            }
                            .accessibilityAddTraits(chosen ? .isSelected : [])
                        }
                    }
                    Picker("Minimum duration", selection: $minimum) {
                        ForEach([30, 60, 90], id: \.self) { minutes in
                            Text("\(minutes) min").tag(minutes)
                        }
                    }
                    .pickerStyle(.segmented)
                    if selected.count < 2 {
                        Text("Choose at least two people")
                    } else if let gaps = day.gaps(in: family, selected: selected, minimumMinutes: minimum,
                                                  coverage: coverage, now: now, calendar: calendar) {
                        if gaps.isEmpty {
                            Text("No gap this long")
                        } else {
                            Text("No plans recorded")
                            ForEach(gaps, id: \.start) { gap in
                                Text(verbatim: "\(time(gap.start)) – \(time(gap.end))")
                                    .font(look.heading(25))
                                    .foregroundColor(look.accent)
                                    .monospacedDigit()
                            }
                        }
                    } else {
                        Text("Some schedules are unavailable")
                    }
                    Text("Includes shared plans and school")
                        .font(look.text(14, weight: .medium))
                        .foregroundColor(look.mute)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, menuButtonShown ? FrameMenuButton.clearance : 12)
            }
        }
        .buttonStyle(.plain)
        .font(look.text(16))
        .padding(.horizontal, look.inset)
        .homeCard(look)
    }

    private func time(_ date: Date) -> String {
        ClockText.time(date, locale: .app, timeZone: calendar.timeZone)
    }
}
