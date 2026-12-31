import HestiaKit
import SwiftUI

/// Who each of the scale's lanes is (#113): a name over its left end that stays
/// while the hours slide under it, with a mark where the day read isn't known
/// whole. The one lane of a picked person, or of a household without members,
/// needs none: the agenda's heading says whose it is. The words stand on the
/// lane itself: its track runs on under them, and the bars fade out before.
struct ScaleLaneLabels: View {
    @Environment(\.pageLook) private var look
    let lanes: [HomeTimeline.Lane]
    /// The day read, among the timeline's.
    let day: Int
    let family: Family
    let layout: ScaleStrip.Layout

    var body: some View {
        if ScaleLaneText.areNamed(lanes) {
            ZStack(alignment: .topLeading) {
                ForEach(Array(lanes.enumerated()), id: \.offset) { number, lane in
                    label(lane)
                        .frame(height: layout.rowHeight)
                        .offset(y: layout.rowTop(number))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // A tap goes through to the bars.
            .allowsHitTesting(false)
        }
    }

    private func label(_ lane: HomeTimeline.Lane) -> some View {
        let coverage = lane.coverage[day]
        let size = min(12.5, layout.rowHeight - 3)
        return HStack(spacing: 4) {
            if let member = member(lane) {
                Circle().fill(CalendarPalette.colors[member.color].color).frame(width: 7, height: 7)
            } else {
                Image(systemName: "star.fill").font(.system(size: size - 3))
            }
            Text(verbatim: ScaleLaneText.name(lane.owner, family: family))
                .font(look.text(size, weight: .semibold))
                .lineLimit(1)
                .frame(maxWidth: 90, alignment: .leading)
                .fixedSize(horizontal: true, vertical: false)
            if !coverage.isConfirmed {
                Image(systemName: CoverageLine.symbol(coverage)).font(.system(size: size - 2, weight: .semibold))
                    .foregroundColor(look.alert)
            }
        }
        .padding(.leading, GlanceContent.margin)
        .padding(.trailing, 30)
        .frame(maxHeight: .infinity)
        .background(alignment: .top) {
            VStack(spacing: 0) {
                ground(coverage).frame(height: layout.rowHeight)
                look.page
            }
            .frame(height: layout.rowHeight + ScaleStrip.Layout.laneGap)
            .mask(LinearGradient(
                stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.7), .init(color: .clear, location: 1)],
                startPoint: .leading, endPoint: .trailing
            ))
        }
    }

    /// What the lane is drawn on: its track, or the page where it has none.
    private func ground(_ coverage: ScheduleCoverage) -> Color {
        coverage.isConfirmed ? look.fill : look.page
    }

    private func member(_ lane: HomeTimeline.Lane) -> FamilyMember? {
        if case .member(let id) = lane.owner { return family.member(id) }
        return nil
    }
}

enum ScaleLaneText {
    static func name(_ owner: HomeTimeline.LaneOwner, family: Family, locale: Locale = .app) -> String {
        if case .member(let id) = owner, let member = family.member(id) { return member.name }
        return String(localized: "Household", bundle: .app, locale: locale)
    }

    /// Whether the lanes are somebody's: all but the single one for all.
    static func areNamed(_ lanes: [HomeTimeline.Lane]) -> Bool {
        lanes.contains { $0.owner != .all }
    }

    /// Each lane at the cursor, for VoiceOver: what is on, that nothing is
    /// recorded, or why that can't be told. Nil with the unnamed lane, whose
    /// event the scale's value already says.
    static func spoken(
        _ lanes: [HomeTimeline.Lane], day: Int, at instant: Date, family: Family, now: Date, calendar: Calendar,
        locale: Locale = .app
    ) -> String? {
        guard areNamed(lanes) else { return nil }
        return lanes.map { lane in
            var said = lane.bars.filter { !$0.isSchoolDay && $0.event.isOn(at: instant) }.map(\.event.title)
            // Between two lessons.
            if said.isEmpty, lane.bars.contains(where: { $0.isSchoolDay && $0.event.isOn(at: instant) }) {
                said = [String(localized: "School", bundle: .app, locale: locale)]
            }
            let allDay = String(localized: "all day", bundle: .app, locale: locale)
            said += lane.allDay[day].map { "\($0.title) (\(allDay))" }
            if let line = CoverageText.line(lane.coverage[day], now: now, calendar: calendar, locale: locale) {
                said.append(line)
            } else if said.isEmpty {
                said = [String(localized: "Nothing recorded", bundle: .app, locale: locale)]
            }
            return "\(name(lane.owner, family: family, locale: locale)): \(said.joined(separator: ", "))"
        }.joined(separator: "; ")
    }
}
