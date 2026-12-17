import HestiaKit
import SwiftUI

/// Home's family strip (#78), along the foot of Home where a child reaches:
/// one button per member in a slim row (#84), linked to a Home Assistant person
/// or not.
/// One tap opens their page. Every theme's Home has it, drawn as its
/// `FamilyLook` says.
struct FamilyStrip: View {
    let tiles: [MemberTile]
    let look: FamilyLook
    let open: (UUID) -> Void

    /// Up to this many buttons have room for the chores' words; more keep
    /// only the number on the picture.
    static let roomy = 4
    /// Over the 60 pt a child's finger needs.
    static let height: CGFloat = 64

    var body: some View {
        let compact = tiles.count > Self.roomy
        HStack(spacing: compact ? 8 : 14) {
            ForEach(tiles) { tile in
                MemberButton(tile: tile, compact: compact, look: look) { open(tile.id) }
                    .frame(maxWidth: compact ? .infinity : 280)
            }
            if !compact { Spacer(minLength: 0) }
        }
        .frame(height: Self.height)
    }
}

/// One member on Home, in one line: their picture in their colour, their name
/// and a big & simple member's chores left ("2 left", or a tick when all are
/// done), with where they are, small, under them when linked to a person. The
/// whole button is the target.
struct MemberButton: View {
    let tile: MemberTile
    var compact = false
    let look: FamilyLook
    let action: () -> Void

    private var member: FamilyMember { tile.member }

    var body: some View {
        Button(action: action) { face }
        .buttonStyle(MemberPress())
        // On Glance the first touch wakes the panel, and Active's screen
        // replaces Glance's before the touch ends, so this button never sees
        // it: `RootView` opens the member under the finger from these frames.
        .background(GeometryReader { box in
            Color.clear.preference(key: MemberFrames.self, value: [tile.id: box.frame(in: .global)])
        })
        .foregroundColor(look.ink)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: accessibilityText))
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(Text("Opens their page."))
        .accessibilityAction(.default, action)
    }

    private var face: some View {
        HStack(spacing: compact ? 5 : 12) {
            picture(size: compact ? 30 : 44)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: member.name)
                        .font(nameFont(compact ? 15 : 20))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    // A crowded strip keeps the number on the picture only.
                    if !compact, let chores = tile.chores {
                        Text(chores.isComplete ? String(localized: "All done!", bundle: .app, locale: .app) : ChoresBadge.left(chores))
                            .font(look.text(15, .heavy))
                            .foregroundColor(member.swatch)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .layoutPriority(1)
                    }
                }
                if let place = tile.place {
                    Text(verbatim: place.shortLabel)
                        .font(look.text(compact ? 11 : 13, .medium))
                        .foregroundColor(look.mute)
                        .lineLimit(1)
                }
            }
        }
        // No spacer: beside one, a crowded button's name gets less room.
        .padding(.horizontal, compact ? 6 : 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .modifier(MemberPlate(shape: look.button, tint: member.swatch, fill: look.fill, line: look.line))
    }

    /// The name: serif in Paper, the theme's text otherwise.
    private func nameFont(_ size: CGFloat) -> Font {
        look.button == .ruled ? look.title(size + 2) : look.text(size, .bold)
    }

    /// Their picture, with the chores left (or a tick) on its corner.
    private func picture(size: CGFloat) -> some View {
        MemberPicture(member: member, size: size)
            .background {
                if look.button == .pill { ring(around: size) }
            }
            .overlay(alignment: .topTrailing) {
                if let chores = tile.chores {
                    ChoresBadge(chores: chores, tint: member.swatch, look: look, size: size * 0.56)
                        .offset(x: size * 0.2, y: -size * 0.12)
                }
            }
    }

    /// Dial's ring: whole in their colour, or filled as far as their chores.
    private func ring(around size: CGFloat) -> some View {
        let done = tile.chores.map { $0.total > 0 ? Double($0.done) / Double($0.total) : 1 } ?? 1
        return ZStack {
            Circle().stroke(member.swatch.opacity(0.25), lineWidth: 3)
            Circle().trim(from: 0, to: done)
                .stroke(member.swatch, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size + 9, height: size + 9)
    }

    private var accessibilityText: String {
        var parts = [member.name]
        if let place = tile.place { parts.append(place.label) }
        if let chores = tile.chores { parts.append(ChoresBadge.spoken(chores)) }
        return parts.joined(separator: ", ")
    }
}

/// Frame's people on Home's top right (#91), listed as the source lists them
/// (#94): a row per member with their picture, name and where they are. One
/// tap shows only their events (again: everyone), a long press opens their
/// page. The rows share the header's height, and each reports where it is so
/// the touch that wakes Glance picks it too.
struct HomePeople: View {
    let tiles: [MemberTile]
    let selected: UUID?
    let tap: (UUID) -> Void
    var open: (UUID) -> Void = { _ in }
    /// The header's height, which the rows share.
    var height: CGFloat = 150

    /// The source's column, a little wider for longer names; wider again in
    /// two columns, so each name keeps room (#95 review).
    static func width(_ count: Int) -> CGFloat { columns(count) == 1 ? 196 : 250 }
    /// Up to this many rows stack in one column; more go in two.
    static let oneColumn = 4
    /// A row's height when there is room for it.
    static let roomy: CGFloat = 50

    var body: some View {
        let columns = Self.columns(tiles.count)
        let row = Self.rowHeight(count: tiles.count, in: height)
        HStack(alignment: .top, spacing: 6) {
            ForEach(0..<columns, id: \.self) { column in
                VStack(spacing: 0) {
                    ForEach(Array(tiles.enumerated()).filter { $0.offset % columns == column }, id: \.element.id) { _, tile in
                        HomePersonRow(
                            tile: tile, selected: selected == tile.id, height: row, compact: columns > 1,
                            tap: { tap(tile.id) }, open: { open(tile.id) }
                        )
                    }
                }
            }
        }
        .frame(width: Self.width(tiles.count), alignment: .topLeading)
    }

    static func columns(_ count: Int) -> Int { count > oneColumn ? 2 : 1 }

    /// Each row's height: roomy when they fit, else an even share of the header.
    static func rowHeight(count: Int, in height: CGFloat) -> CGFloat {
        let rows = (count + columns(count) - 1) / columns(count)
        guard rows > 0 else { return roomy }
        return min(roomy, height / CGFloat(rows))
    }
}

private struct HomePersonRow: View {
    let tile: MemberTile
    let selected: Bool
    let height: CGFloat
    /// Two columns: no place, and tighter, so the name keeps the room.
    let compact: Bool
    let tap: () -> Void
    let open: () -> Void
    @State private var pressed = false

    private var member: FamilyMember { tile.member }
    private let look = FamilyLook.of(.frame)

    var body: some View {
        // Tap and long press are exclusive, as on the Calendar's chips: a
        // Button would also fire its tap when a long press lifts (#92 review).
        face
            .opacity(pressed ? 0.6 : 1)
            .onTapGesture(perform: tap)
            .onLongPressGesture(minimumDuration: 0.5, perform: open) { pressed = $0 }
            .background(GeometryReader { box in
                Color.clear.preference(key: MemberFrames.self, value: [tile.id: box.frame(in: .global)])
            })
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: accessibilityText))
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            .accessibilityHint(Text("Shows only their calendars. Touch and hold for their page."))
            .accessibilityAction(.default, tap)
            .accessibilityAction(named: Text("Open Page"), open)
    }

    private var face: some View {
        let picture = compact ? min(24, height - 10) : min(30, height - 10)
        return HStack(spacing: compact ? 6 : 10) {
            MemberPicture(member: member, size: picture)
                .overlay(alignment: .topTrailing) {
                    if let chores = tile.chores {
                        ChoresBadge(chores: chores, tint: member.swatch, look: look, size: max(picture * 0.6, 15))
                            .offset(x: picture * 0.25, y: -picture * 0.15)
                    }
                }
            Text(verbatim: member.name)
                .font(Frame.text(height < 40 ? 15 : 17, weight: .heavy))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .layoutPriority(1)
            if !compact, let place = tile.place {
                Spacer(minLength: 4)
                Text(verbatim: place.shortLabel)
                    .font(Frame.text(13, weight: .regular))
                    .opacity(0.8)
                    .lineLimit(1)
            }
        }
        .padding(.leading, compact ? 4 : max((height - picture) / 2, 4))
        .padding(.trailing, compact ? 6 : 12)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .leading)
        .foregroundColor(selected ? .white : Frame.ink)
        .background(selected ? member.swatch : Color.clear, in: Capsule())
        .contentShape(Rectangle())
    }

    private var accessibilityText: String {
        var parts = [member.name]
        if let place = tile.place { parts.append(place.label) }
        if let chores = tile.chores { parts.append(ChoresBadge.spoken(chores)) }
        return parts.joined(separator: ", ")
    }
}

/// The button's outline, per theme. The whole of it takes the touch.
private struct MemberPlate: ViewModifier {
    let shape: FamilyLook.ButtonShape
    let tint: Color
    let fill: Color
    let line: Color

    func body(content: Content) -> some View {
        switch shape {
        case .card:
            let card = RoundedRectangle(cornerRadius: 18)
            content
                .background(tint.opacity(0.14), in: card)
                .overlay(card.strokeBorder(tint, lineWidth: 2.5))
                .contentShape(card)
        case .ruled:
            content
                .overlay(alignment: .top) { Rectangle().fill(tint).frame(height: 3) }
                .overlay(Rectangle().strokeBorder(line, lineWidth: 1))
                .contentShape(Rectangle())
        case .pill:
            let pill = RoundedRectangle(cornerRadius: FamilyStrip.height / 2, style: .continuous)
            content
                .background(fill, in: pill)
                .contentShape(pill)
        }
    }
}

/// Where each member's button is on screen, so a touch that wakes the panel
/// from Glance can still open that member's page.
struct MemberFrames: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]

    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }

    /// The member whose button is under `point`, if any.
    static func member(at point: CGPoint, in frames: [UUID: CGRect]) -> UUID? {
        frames.first { $0.value.contains(point) }?.key
    }
}

/// A member's chores left on their picture's corner, in their colour: the
/// number, or a tick when all are done.
private struct ChoresBadge: View {
    let chores: ChoreProgress
    let tint: Color
    let look: FamilyLook
    let size: CGFloat

    var body: some View {
        Group {
            if chores.isComplete {
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.5, weight: .heavy))
                    .frame(width: size, height: size)
            } else {
                Text(verbatim: "\(chores.left)")
                    .font(look.text(size * 0.55, .heavy))
                    .monospacedDigit()
                    .lineLimit(1)
                    .padding(.horizontal, size * 0.28)
                    .frame(minWidth: size, minHeight: size)
            }
        }
        .background(tint, in: Capsule())
        .overlay(Capsule().strokeBorder(look.background, lineWidth: 2))
        .fixedSize()
        .foregroundColor(.white)
    }

    /// "2 left".
    static func left(_ chores: ChoreProgress) -> String {
        String(localized: "\(chores.left) left", bundle: .app, locale: .app, comment: "Chores still open, on a child's button on Home")
    }

    static func spoken(_ chores: ChoreProgress) -> String {
        chores.isComplete
            ? String(localized: "All chores done", bundle: .app, locale: .app)
            : String(localized: "\(chores.left) chores left", bundle: .app, locale: .app)
    }
}

/// A press dims the button: no motion, so Reduce Motion has nothing to stop.
private struct MemberPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
    }
}

// MARK: - Next, for a child

extension ChildWhen {
    /// "in 2 hours", "tomorrow at 19:00".
    func text(until end: Date) -> String {
        let time = Date.FormatStyle.appDateTime.hour().minute()
        switch self {
        case .now: return String(localized: "until \(end.formatted(time))", bundle: .app, locale: .app, comment: "A child's event on now: until when")
        case .inMinutes(let minutes): return String(localized: "in \(minutes) minutes", bundle: .app, locale: .app, comment: "A child's next event")
        case .inHours(let hours): return String(localized: "in \(hours) hours", bundle: .app, locale: .app, comment: "A child's next event")
        case .today(let at): return String(localized: "today at \(at.formatted(time))", bundle: .app, locale: .app, comment: "A child's next event")
        case .tomorrow(let at): return String(localized: "tomorrow at \(at.formatted(time))", bundle: .app, locale: .app, comment: "A child's next event")
        case .later(let at): return at.formatted(.appDateTime.weekday(.wide).hour().minute())
        }
    }
}

/// The big & simple page's first card: what's on now, or next, and when, in
/// words a child reads.
struct ChildNextCard: View {
    let event: CalendarEvent
    let now: Date
    let calendar: Calendar
    let tint: Color
    let look: FamilyLook

    var body: some View {
        let when = ChildWhen.of(event, now: now, calendar: calendar)
        VStack(alignment: .leading, spacing: 4) {
            Text(when == .now ? "Now" : "Up next")
                .font(look.text(20, .heavy))
                .textCase(.uppercase)
                .foregroundColor(tint)
            Text(event.title)
                .font(look.text(40, .bold))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            Text(when.text(until: event.end))
                .font(look.text(32, .semibold))
                .foregroundColor(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(tint, lineWidth: 3))
        .accessibilityElement(children: .combine)
    }
}

extension PersonPlace {
    /// Home, Away, the zone's name, or a dash.
    var label: String {
        switch self {
        case .home: String(localized: "Home", bundle: .app, locale: .app, comment: "Where a person is: at home")
        case .away: String(localized: "Away", bundle: .app, locale: .app, comment: "Where a person is: not at home, nor in a known zone")
        case .zone(let name): name
        case .unknown: "—"
        }
    }

    /// The label cut to fit a button.
    var shortLabel: String {
        let label = label
        return label.count > 14 ? label.prefix(13).trimmingCharacters(in: .whitespaces) + "…" : label
    }
}

/// Fictional members for previews and screenshots: 1 to 8, Mila big & simple
/// with chores, some linked to a person.
@MainActor
enum MemberSample {
    static let names: [(String, Int, PersonPlace?)] = [
        ("Mum", 1, .home), ("Dad", 0, .zone("Work")), ("Mila", 2, nil),
        ("Grandma", 4, .away), ("Leo", 3, nil),
        ("Grandpa", 5, .home), ("Nina", 6, .zone("School")), ("Oscar", 7, nil),
    ]

    static func tiles(_ count: Int, chores: ChoreProgress? = ChoreProgress(done: 1, total: 3)) -> [MemberTile] {
        names.prefix(count).enumerated().map { index, entry in
            let member = index == 2 ? FamilySample.mila : FamilyMember(
                id: UUID(uuidString: "5A3B1E2C-0000-4000-8000-00000000010\(index)")!,
                name: entry.0, color: entry.1, picture: index == 4 ? .emoji("🦖") : .default
            )
            return MemberTile(member: member, place: entry.2, chores: index == 2 ? chores : nil)
        }
    }
}

#Preview("Family strip") {
    FamilyStrip(tiles: MemberSample.tiles(4), look: .of(.frame), open: { _ in })
        .padding().background(Frame.paper)
}
