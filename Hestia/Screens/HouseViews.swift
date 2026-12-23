import HestiaKit
import SwiftUI

/// The pieces of the House screen, drawn from values so the snapshot tests can
/// show them without Home Assistant. `HouseLook` gives them each theme's look.

/// HOUSE, and what goes to its right.
struct HouseHeader<Trailing: View>: View {
    var look: HouseLook = .frame
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 20) {
            Text("House")
                .textCase(look.titleIsCaps ? .uppercase : nil)
                .font(look.titleFont)
                .tracking(look.titleIsCaps ? 2 : 0)
            Spacer()
            trailing
        }
        .frame(minHeight: 56)
    }
}

/// The chosen entities as cards, in a section per area, laid out for the width
/// it is given. Scrolls only when the sections don't fit.
struct HouseSections: View {
    let sections: [HouseSection]
    let buttons: [String: HAButtonsModel.Button]
    let live: Bool
    let pending: Set<String>
    var look: HouseLook = .frame
    var tap: (String) -> Void = { _ in }

    private let columnSpacing: CGFloat = 20
    private let cardSpacing: CGFloat = 12
    @Environment(\.menuButtonShown) private var menuButtonShown

    var body: some View {
        GeometryReader { space in
            let columns = HouseLayout.columns(width: space.size.width, spacing: columnSpacing)
            let areas = HouseColumns(columns: columns, spacing: columnSpacing, rowSpacing: 22) {
                ForEach(sections) { area in
                    let span = HouseLayout.span(cards: area.entityIDs.count, columns: columns)
                    section(area, across: span).layoutValue(key: ColumnSpan.self, value: span)
                }
            }
            // The last cards can be scrolled clear of the menu button.
            let clear = areas.padding(.bottom, menuButtonShown ? FrameMenuButton.clearance : 0)
            ViewThatFits(in: .vertical) {
                clear
                ScrollView(showsIndicators: false) { clear }
            }
            .frame(width: space.size.width, height: space.size.height, alignment: .topLeading)
        }
    }

    private func section(_ area: HouseSection, across: Int) -> some View {
        let ids = area.entityIDs
        return VStack(alignment: .leading, spacing: cardSpacing) {
            HouseHeading(heading: area.heading, look: look)
            ForEach(Array(stride(from: 0, to: ids.count, by: across)), id: \.self) { start in
                HStack(spacing: cardSpacing) {
                    ForEach(start..<start + across, id: \.self) { index in
                        if index < ids.count {
                            card(ids[index])
                        } else {
                            Color.clear.frame(height: 0).frame(maxWidth: .infinity)
                        }
                    }
                }
            }
        }
    }

    private func card(_ id: String) -> some View {
        HouseCard(
            button: buttons[id] ?? HAButtonsModel.Button(entityID: id, state: nil),
            live: live, pending: pending.contains(id), look: look
        ) { tap(id) }
    }
}

private struct ColumnSpan: LayoutValueKey {
    static let defaultValue = 1
}

/// Columns of equal width, filled as `HouseLayout.place` says.
private struct HouseColumns: Layout {
    let columns: Int
    let spacing: CGFloat
    let rowSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        return CGSize(width: width, height: place(subviews, in: width).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let column = columnWidth(bounds.width)
        for (subview, spot) in zip(subviews, place(subviews, in: bounds.width).spots) {
            subview.place(
                at: CGPoint(x: bounds.minX + CGFloat(spot.column) * (column + spacing), y: bounds.minY + spot.y),
                proposal: ProposedViewSize(width: width(of: subview, column: column), height: nil)
            )
        }
    }

    private func place(_ subviews: Subviews, in width: CGFloat) -> (spots: [HouseLayout.Spot], height: Double) {
        let column = columnWidth(width)
        let sizes = subviews.map { subview in
            let proposal = ProposedViewSize(width: self.width(of: subview, column: column), height: nil)
            return (span: subview[ColumnSpan.self], height: Double(subview.sizeThatFits(proposal).height))
        }
        return HouseLayout.place(sizes, columns: columns, spacing: rowSpacing)
    }

    private func columnWidth(_ width: CGFloat) -> CGFloat {
        (width - spacing * CGFloat(columns - 1)) / CGFloat(columns)
    }

    private func width(of subview: LayoutSubview, column: CGFloat) -> CGFloat {
        let span = CGFloat(subview[ColumnSpan.self])
        return column * span + spacing * (span - 1)
    }
}

/// An area's name: Frame's in caps over a thick rule, Paper's a serif title
/// over a hairline, Dial's in dim caps.
private struct HouseHeading: View {
    let heading: HouseSection.Heading
    let look: HouseLook

    var body: some View {
        if let title {
            VStack(alignment: .leading, spacing: look.theme == .paper ? 6 : 8) {
                title
                    .textCase(look.headingIsCaps ? .uppercase : nil)
                    .font(look.headingFont)
                    .tracking(look.headingIsCaps ? 1.2 : 0)
                    .foregroundColor(look.theme == .dial ? look.mute : look.ink)
                    .lineLimit(2)
                switch look.theme {
                case .frame: FrameRule(height: 3)
                case .paper: Rectangle().fill(Paper.rule).frame(height: 1)
                case .dial: EmptyView()
                }
            }
        }
    }

    private var title: Text? {
        switch heading {
        case .area(let name): Text(verbatim: name)
        case .other: Text("Other")
        case .none: nil
        }
    }
}

/// One entity: an icon in a circle, the name and the state; a climate or
/// sensor with a number shows it big instead. When on, Frame's fill turns
/// warm, Paper's card gets an accent bar and tint, Dial's icon a warm ring.
struct HouseCard: View {
    let button: HAButtonsModel.Button
    let live: Bool
    let pending: Bool
    var look: HouseLook = .frame
    var action: () -> Void = {}

    static let height: CGFloat = 104

    private var entity: HAEntityState? { button.state }
    private var on: Bool { live && entity?.showsOn == true }
    private var name: String { entity?.name ?? button.entityID }
    private var stateText: String { entity?.stateText ?? String(localized: "Not in Home Assistant", bundle: .app, locale: .app) }

    var body: some View {
        Group {
            if live, entity?.tapAction != nil {
                Button(action: action) { face }
                    .buttonStyle(.plain)
                    .disabled(pending)
            } else {
                face.accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: name))
            }
        }
        .accessibilityValue(Text(verbatim: stateText))
        .opacity(live ? 1 : 0.4)
    }

    private var face: some View {
        Group {
            if let entity, let reading = entity.reading {
                measure(entity, reading)
            } else {
                control
            }
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: Self.height)
        .modifier(HouseCardSurface(look: look, on: on))
    }

    private var control: some View {
        HStack(spacing: 14) {
            Image(systemName: entity?.symbol ?? "questionmark.square.dashed")
                .font(.system(size: 22, weight: look.symbolWeight))
                .frame(width: 52, height: 52)
                .modifier(HouseIcon(look: look, on: on))
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: name)
                    .font(look.nameFont)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                Text(verbatim: stateText)
                    .font(look.small(16))
                    .foregroundColor(on ? look.onMute : look.mute)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if pending {
                ProgressView().tint(look.ink)
            }
        }
    }

    private func measure(_ entity: HAEntityState, _ reading: HAReading) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: name)
                .textCase(.uppercase)
                .font(look.capsFont)
                .tracking(look.theme == .paper ? 1 : 0.6)
                .lineLimit(2)
                .foregroundColor(on ? look.onMute : look.mute)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(reading.value, format: .number.precision(.fractionLength(reading.decimals)).locale(.app))
                    .font(look.numberFont)
                    .foregroundColor(on && look.theme == .dial ? HouseLook.warm : look.ink)
                if let unit = reading.unit {
                    Text(verbatim: unit).font(look.unitFont)
                }
                Spacer(minLength: 8)
                if let detail = entity.climateDetail {
                    Text(verbatim: detail)
                        .font(look.small(15))
                        .foregroundColor(on ? look.onMute : look.mute)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        }
    }

}

/// A card's ground, and how it shows it is on.
private struct HouseCardSurface: ViewModifier {
    let look: HouseLook
    let on: Bool

    func body(content: Content) -> some View {
        switch look.theme {
        case .frame:
            let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
            content
                .background(on ? Frame.lit : Frame.card, in: shape)
                .contentShape(shape)
        case .paper:
            let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
            content
                .background(on ? Paper.accent.opacity(0.07) : Color.clear, in: shape)
                .overlay(alignment: .leading) {
                    if on { Rectangle().fill(Paper.accent).frame(width: 3) }
                }
                .clipShape(shape)
                .overlay(shape.stroke(Paper.hairline, lineWidth: 1))
                .contentShape(shape)
        case .dial:
            let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
            content
                .background(DialPalette.day.track, in: shape)
                .overlay(shape.stroke(on ? HouseLook.warm.opacity(0.35) : Color.clear, lineWidth: 1))
                .contentShape(shape)
        }
    }
}

/// The circle behind a card's icon.
private struct HouseIcon: ViewModifier {
    let look: HouseLook
    let on: Bool

    func body(content: Content) -> some View {
        switch look.theme {
        case .frame:
            content.background(on ? Frame.card : Frame.fill, in: Circle())
        case .paper:
            content
                .foregroundColor(on ? Paper.accent : Paper.ink)
                .overlay(Circle().stroke(on ? Paper.accent : Paper.rule, lineWidth: 1))
        case .dial:
            content
                .foregroundColor(on ? HouseLook.warm : DialPalette.day.ink)
                .background(on ? HouseLook.warm.opacity(0.16) : DialPalette.day.background, in: Circle())
                .overlay(Circle().stroke(on ? HouseLook.warm : Color.clear, lineWidth: 2))
                .shadow(color: on ? HouseLook.warm.opacity(0.55) : .clear, radius: 10)
        }
    }
}

/// A card that says what is missing, with a way to Settings.
struct HouseMessage: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    var look: HouseLook = .frame
    var action: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch look.theme {
            case .frame: FrameRule()
            case .paper: Rectangle().fill(Paper.rule).frame(height: 1)
            case .dial: EmptyView()
            }
            HStack(alignment: .top, spacing: 22) {
                Image(systemName: "house")
                    .font(.system(size: 28, weight: look.symbolWeight))
                    .frame(width: 68, height: 68)
                    .modifier(HouseIcon(look: look, on: false))
                VStack(alignment: .leading, spacing: 12) {
                    Text(title).font(look.messageTitleFont)
                    Text(detail).font(look.messageDetailFont).foregroundColor(look.mute)
                    Button(action: action) {
                        Label("Open Settings", systemImage: "gearshape")
                            .font(look.control(22))
                            .padding(.horizontal, 26)
                            .frame(minHeight: 60)
                            .modifier(HouseFilledButton(look: look))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 8)
                }
            }
            .padding(26)
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(HouseCardSurface(look: look, on: false))
            .padding(.top, 16)
            Spacer(minLength: 0)
        }
    }
}

/// A button that does the one thing on offer: ink on Frame and Dial, an
/// accent outline on Paper.
private struct HouseFilledButton: ViewModifier {
    let look: HouseLook

    func body(content: Content) -> some View {
        switch look.theme {
        case .frame:
            content
                .foregroundColor(Frame.paper)
                .background(Frame.ink, in: Capsule())
                .contentShape(Capsule())
        case .paper:
            content
                .foregroundColor(Paper.accent)
                .overlay(Capsule().stroke(Paper.accent, lineWidth: 1))
                .contentShape(Capsule())
        case .dial:
            content
                .foregroundColor(DialPalette.day.background)
                .background(DialPalette.day.ink, in: Capsule())
                .contentShape(Capsule())
        }
    }
}

extension HAEntityState {
    /// A climate's mode and target, beside its temperature.
    var climateDetail: String? {
        guard domain == "climate" else { return nil }
        guard state != "off", let target = attributes["temperature"]?.double else { return stateText }
        return "\(stateText) → \(target.formatted(.number.precision(.fractionLength(0...1)).locale(.app)))°"
    }
}
