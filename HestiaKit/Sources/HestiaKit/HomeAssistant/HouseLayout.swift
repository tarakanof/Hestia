import Foundation

/// The entities of one area on the House screen.
public struct HouseSection: Equatable, Sendable, Identifiable {
    public enum Heading: Equatable, Sendable {
        case area(String)
        /// Entities without an area.
        case other
        /// The areas aren't known (yet): no heading.
        case none
    }

    public let id: String
    public let heading: Heading
    public let entityIDs: [String]

    public init(id: String, heading: Heading, entityIDs: [String]) {
        self.id = id
        self.heading = heading
        self.entityIDs = entityIDs
    }
}

/// How the House screen arranges the chosen entities.
public enum HouseLayout {
    /// The narrowest a column of cards gets.
    static let columnWidth = 250.0
    static let maxColumns = 3
    /// How many cards a section stacks before it takes another column.
    static let cardsPerColumn = 4

    /// Where a section goes: its first column and its top.
    public struct Spot: Equatable, Sendable {
        public let column: Int
        public let y: Double

        public init(column: Int, y: Double) {
            self.column = column
            self.y = y
        }
    }

    /// One section per area, in HA's order of areas, then those without one;
    /// within a section, the order chosen in Settings.
    public static func sections(_ entityIDs: [String], areas: HAAreas?) -> [HouseSection] {
        guard !entityIDs.isEmpty else { return [] }
        guard let areas else { return [HouseSection(id: "all", heading: .none, entityIDs: entityIDs)] }
        var rest = entityIDs
        var sections: [HouseSection] = []
        for area in areas.all {
            let inside = rest.filter { areas.byEntity[$0] == area.id }
            guard !inside.isEmpty else { continue }
            rest.removeAll { areas.byEntity[$0] == area.id }
            sections.append(HouseSection(id: "area.\(area.id)", heading: .area(area.name), entityIDs: inside))
        }
        if !rest.isEmpty {
            sections.append(HouseSection(id: "other", heading: .other, entityIDs: rest))
        }
        return sections
    }

    /// How many columns fit in `width` points.
    public static func columns(width: Double, spacing: Double) -> Int {
        max(1, min(maxColumns, Int((width + spacing) / (columnWidth + spacing))))
    }

    /// How many columns wide a section of `cards` is.
    public static func span(cards: Int, columns: Int) -> Int {
        max(1, min(columns, (cards + cardsPerColumn - 1) / cardsPerColumn))
    }

    /// Puts each section, in order, where it can start highest (leftmost when
    /// equal), so short areas fill the room under others.
    public static func place(
        _ sections: [(span: Int, height: Double)], columns: Int, spacing: Double
    ) -> (spots: [Spot], height: Double) {
        var bottoms = [Double](repeating: 0, count: columns)
        let spots = sections.map { section in
            let span = max(1, min(columns, section.span))
            func top(_ column: Int) -> Double {
                let below = bottoms[column..<column + span].max() ?? 0
                return below == 0 ? 0 : below + spacing
            }
            let column = (0...columns - span).min { top($0) < top($1) } ?? 0
            let y = top(column)
            for index in column..<column + span { bottoms[index] = y + section.height }
            return Spot(column: column, y: y)
        }
        return (spots, bottoms.max() ?? 0)
    }
}
