import HestiaKit
import SwiftUI

/// Home's People column, at the right of the top row (#51): one row per
/// family member linked to a Home Assistant person, with their initial in a
/// disc of their colour (filled while they are home, a ring while away), the
/// name in bold and where they are on the right.
struct PeopleColumn: View {
    let rows: [PersonRow]

    /// Five rows fit beside the clock; six to eight (`Family.maxMembers`)
    /// take smaller ones in the same height.
    static let roomy = 5

    var body: some View {
        let compact = rows.count > Self.roomy
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows) { row in
                PersonPlaceRow(row: row, compact: compact)
                    .frame(height: compact ? 21 : 34)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

private struct PersonPlaceRow: View {
    let row: PersonRow
    let compact: Bool

    var body: some View {
        HStack(spacing: compact ? 8 : 10) {
            PlaceDisc(member: row.member, isHome: row.place == .home, size: compact ? 18 : 26)
            Text(verbatim: row.member.name)
                .font(Frame.text(compact ? 15 : 19))
                .lineLimit(1)
            Spacer(minLength: 6)
            // Where they are wins over a long name: a long zone is cut first.
            Text(verbatim: row.place.shortLabel)
                .font(Frame.text(compact ? 13 : 15, weight: .medium))
                .foregroundColor(Frame.mute)
                .lineLimit(1)
                .fixedSize()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(row.member.name), \(row.place.label)"))
    }
}

/// The member's initial in their colour: a filled disc while home, a ring
/// otherwise.
private struct PlaceDisc: View {
    let member: FamilyMember
    let isHome: Bool
    let size: CGFloat

    var body: some View {
        let initial = member.name.first.map { String($0).uppercased() } ?? ""
        ZStack {
            if isHome {
                Circle().fill(member.swatch)
            } else {
                Circle().strokeBorder(member.swatch, lineWidth: size / 10)
            }
            Text(verbatim: initial)
                .font(.system(size: size * 0.5, weight: .heavy))
                .foregroundColor(isHome ? .white : member.swatch)
                .lineLimit(1)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

extension PersonPlace {
    /// Home, Away, the zone's name, or a dash.
    var label: String {
        switch self {
        case .home: String(localized: "Home", comment: "Where a person is: at home")
        case .away: String(localized: "Away", comment: "Where a person is: not at home, nor in a known zone")
        case .zone(let name): name
        case .unknown: "—"
        }
    }

    /// The label cut to about half the column's width.
    var shortLabel: String {
        let label = label
        return label.count > 14 ? label.prefix(13).trimmingCharacters(in: .whitespaces) + "…" : label
    }
}

/// Fictional people for previews and screenshots.
@MainActor
enum PeopleSample {
    static let names: [(String, Int, PersonPlace)] = [
        ("Mum", 1, .home), ("Dad", 0, .zone("Work")), ("Mila", 2, .home),
        ("Grandma", 4, .away), ("Leo", 3, .unknown),
        ("Grandpa", 5, .home), ("Nina", 6, .zone("School")), ("Oscar", 7, .away),
    ]

    static func rows(_ count: Int) -> [PersonRow] {
        names.prefix(count).enumerated().map { index, entry in
            PersonRow(
                member: FamilyMember(
                    id: UUID(uuidString: "5A3B1E2C-0000-4000-8000-00000000010\(index)")!,
                    name: entry.0, color: entry.1, picture: .default, person: "person.p\(index)"
                ),
                place: entry.2
            )
        }
    }
}

#Preview("People") {
    PeopleColumn(rows: PeopleSample.rows(5)).frame(width: 230).padding().background(Frame.paper)
}
