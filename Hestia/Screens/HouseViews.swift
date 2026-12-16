import HestiaKit
import SwiftUI

/// The pieces of the House screen (Frame theme), drawn from values so the
/// snapshot tests can show them without Home Assistant.

/// HOUSE, and what goes to its right.
struct HouseHeader<Trailing: View>: View {
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 20) {
            Text("House")
                .textCase(.uppercase)
                .font(Frame.caps(30))
                .tracking(2)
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
    var tap: (String) -> Void = { _ in }

    private let columnSpacing: CGFloat = 20
    private let cardSpacing: CGFloat = 12

    var body: some View {
        GeometryReader { space in
            let columns = HouseLayout.columns(width: space.size.width, spacing: columnSpacing)
            let areas = HouseColumns(columns: columns, spacing: columnSpacing, rowSpacing: 22) {
                ForEach(sections) { area in
                    let span = HouseLayout.span(cards: area.entityIDs.count, columns: columns)
                    section(area, across: span).layoutValue(key: ColumnSpan.self, value: span)
                }
            }
            ViewThatFits(in: .vertical) {
                areas
                ScrollView(showsIndicators: false) { areas }
            }
            .frame(width: space.size.width, height: space.size.height, alignment: .topLeading)
        }
    }

    private func section(_ area: HouseSection, across: Int) -> some View {
        let ids = area.entityIDs
        return VStack(alignment: .leading, spacing: cardSpacing) {
            HouseHeading(heading: area.heading)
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
            live: live, pending: pending.contains(id)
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

/// An area's name in caps over a thick rule.
private struct HouseHeading: View {
    let heading: HouseSection.Heading

    var body: some View {
        if let title {
            VStack(alignment: .leading, spacing: 8) {
                title
                    .textCase(.uppercase)
                    .font(Frame.caps(17))
                    .tracking(1.2)
                    .lineLimit(2)
                FrameRule(height: 3)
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
/// sensor with a number shows it big instead. The fill turns warm when on.
struct HouseCard: View {
    let button: HAButtonsModel.Button
    let live: Bool
    let pending: Bool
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
        .background(on ? Frame.lit : Frame.card, in: shape)
        .contentShape(shape)
    }

    private var control: some View {
        HStack(spacing: 14) {
            Image(systemName: entity?.symbol ?? "questionmark.square.dashed")
                .font(.system(size: 22, weight: .semibold))
                .frame(width: 52, height: 52)
                .background(on ? Frame.card : Frame.fill, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: name)
                    .font(Frame.text(19))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                Text(verbatim: stateText)
                    .font(Frame.text(16, weight: .regular))
                    .foregroundColor(on ? Frame.ink.opacity(0.65) : Frame.mute)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if pending {
                ProgressView().tint(Frame.ink)
            }
        }
    }

    private func measure(_ entity: HAEntityState, _ reading: HAReading) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: name)
                .textCase(.uppercase)
                .font(Frame.caps(13))
                .tracking(0.6)
                .lineLimit(2)
                .foregroundColor(on ? Frame.ink.opacity(0.65) : Frame.mute)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(reading.value, format: .number.precision(.fractionLength(reading.decimals)).locale(.app))
                    .font(Frame.number(46))
                if let unit = reading.unit {
                    Text(verbatim: unit).font(Frame.text(18))
                }
                Spacer(minLength: 8)
                if let detail = entity.climateDetail {
                    Text(verbatim: detail)
                        .font(Frame.text(15, weight: .regular))
                        .foregroundColor(on ? Frame.ink.opacity(0.65) : Frame.mute)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 18, style: .continuous) }
}

/// A card that says what is missing, with a way to Settings.
struct HouseMessage: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    var action: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FrameRule()
            HStack(alignment: .top, spacing: 22) {
                Image(systemName: "house")
                    .font(.system(size: 28, weight: .semibold))
                    .frame(width: 68, height: 68)
                    .background(Frame.fill, in: Circle())
                VStack(alignment: .leading, spacing: 12) {
                    Text(title).font(Frame.serif(38))
                    Text(detail).font(Frame.serif(24)).foregroundColor(Frame.mute)
                    Button(action: action) {
                        Label("Open Settings", systemImage: "gearshape")
                            .font(Frame.text(22))
                            .padding(.horizontal, 26)
                            .frame(minHeight: 60)
                            .foregroundColor(Frame.paper)
                            .background(Frame.ink, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 8)
                }
            }
            .padding(26)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Frame.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(.top, 16)
            Spacer(minLength: 0)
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
