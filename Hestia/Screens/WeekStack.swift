import HestiaKit
import SwiftUI

/// Overlapping events too narrow to read side by side (#86): one row each,
/// title first, the start time beside or under it when there is room, and a
/// "+N" for those that don't fit. The whole box is one tap target.
struct WeekStackView: View {
    let stack: WeekStack
    let height: CGFloat
    let theme: Theme
    let open: () -> Void

    /// The least a row takes: a title at the grid's size.
    private static let rowHeight: CGFloat = 13.5
    private static let spacing: CGFloat = 1

    var body: some View {
        let rows = stack.rows(fitting: Int((height + Self.spacing) / (Self.rowHeight + Self.spacing)))
        // A single row counts the rest beside its title.
        let beside = rows.blocks.count == 1 && rows.more > 0 && height < 2 * Self.rowHeight + Self.spacing
        let count = rows.blocks.count + (rows.more > 0 && !beside ? 1 : 0)
        let each = (height - CGFloat(count - 1) * Self.spacing) / CGFloat(count)
        Button(action: open) {
            VStack(spacing: Self.spacing) {
                ForEach(rows.blocks) { block in
                    row(block, height: each, more: beside ? rows.more : 0)
                }
                if rows.more > 0 && !beside {
                    Text("+ \(rows.more) more")
                        .font(font(11, strong: true))
                        .lineLimit(1)
                        .padding(.horizontal, 5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(height: each)
                        .foregroundColor(theme == .paper ? Paper.ink : Frame.ink)
                        .background(theme == .paper ? Paper.hairline : Frame.fill, in: shape)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: stack.blocks.map(\.event.title).joined(separator: ", ")))
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: theme == .paper ? 2 : 4) }

    private func font(_ size: CGFloat, strong: Bool) -> Font {
        theme == .paper
            ? Paper.text(size, weight: strong ? .medium : .regular)
            : Frame.text(size, weight: strong ? .heavy : .bold)
    }

    @ViewBuilder
    private func row(_ block: WeekBlock, height: CGFloat, more: Int) -> some View {
        let color = block.event.color.color
        let title = Text(block.event.title).font(font(12, strong: theme == .frame))
        let time = Text(block.startsBeforeDay ? "…" : block.event.start.formatted(.appDateTime.hour().minute()))
            .font(font(10, strong: true).monospacedDigit())
        HStack(spacing: 4) {
            Group {
                if height >= 30 {
                    VStack(alignment: .leading, spacing: 1) {
                        title.lineLimit(height >= 46 ? 2 : 1)
                        time.opacity(0.8).lineLimit(1)
                    }
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            title.lineLimit(1).fixedSize()
                            time.opacity(0.8).lineLimit(1).fixedSize()
                        }
                        title.lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if more > 0 {
                Text(verbatim: "+\(more)").font(font(11, strong: true)).fixedSize()
            }
        }
        .padding(.leading, theme == .paper ? 7 : 5)
        .padding(.trailing, 4)
        .frame(height: height)
        .foregroundColor(theme == .paper ? Paper.ink : .white)
        .background(theme == .paper ? color.opacity(0.16) : color, in: shape)
        .overlay(alignment: .leading) {
            if theme == .paper { Rectangle().fill(color).frame(width: 3) }
        }
        .opacity(block.isOver ? 0.5 : block.event.shade)
    }
}

/// A tapped stack: every event in it with its hours, in full. In Frame a row
/// opens that event's card.
struct EventGroupCard: View {
    let day: Date
    let events: [CalendarEvent]
    let calendar: Calendar
    let look: FamilyLook
    var open: ((String) -> Void)?
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(day.formatted(.appDateTime.weekday(.wide).day().month(.wide)))
                .font(look.title(34))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            ViewThatFits(in: .vertical) {
                list
                ScrollView(.vertical) { list }
            }
            HStack {
                Spacer()
                Button(action: close) {
                    Text("Close")
                        .font(look.text(18, .bold))
                        .padding(.horizontal, 24)
                        .frame(minHeight: 52)
                        .foregroundColor(look.background)
                        .background(look.ink, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 24)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundColor(look.ink)
        .background(look.background)
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .shadow(color: .black.opacity(0.18), radius: 24, y: 8)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    private var list: some View {
        VStack(spacing: 8) {
            ForEach(events) { event in
                if let open {
                    Button { open(event.id) } label: { row(event) }
                        .buttonStyle(.plain)
                } else {
                    row(event)
                }
            }
        }
    }

    private func row(_ event: CalendarEvent) -> some View {
        HStack(spacing: 14) {
            RoundedRectangle(cornerRadius: 3).fill(event.color.color).frame(width: 6)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title).font(look.text(20, .bold)).lineLimit(2)
                Text(EventCardText.hours(event, on: day, calendar: calendar))
                    .font(look.text(16, .regular)).foregroundColor(look.mute)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(minHeight: 56)
        .fixedSize(horizontal: false, vertical: true)
        .background(look.fill, in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
    }
}

/// A card over the Calendar page, which is dimmed; a tap there closes it.
struct CalendarCardLayer<Card: View>: View {
    let close: () -> Void
    @ViewBuilder let card: Card

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
                .onTapGesture(perform: close)
                .accessibilityHidden(true)
            card
                .frame(maxWidth: 640)
                .padding(.horizontal, 32)
                .padding(.top, 96)
                .padding(.bottom, 24)
        }
    }
}
