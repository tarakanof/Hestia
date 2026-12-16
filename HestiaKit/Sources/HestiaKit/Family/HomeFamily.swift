import Foundation

/// One member's button on Home (#78): every member has one, linked to a Home
/// Assistant person or not. One tap opens their page.
public struct MemberTile: Equatable, Identifiable, Sendable {
    public let member: FamilyMember
    /// Where HA says they are; nil when they aren't linked to a person, the
    /// panel is signed out, or HA doesn't know.
    public let place: PersonPlace?
    /// A big & simple member's chores, from their list followed live; nil
    /// otherwise, and while the list has nothing to count.
    public let chores: ChoreProgress?
    /// The titles of those chores still open, in list order, for Home's
    /// chores card; empty when `chores` is nil.
    public let openChores: [String]

    public init(member: FamilyMember, place: PersonPlace? = nil, chores: ChoreProgress? = nil, openChores: [String] = []) {
        self.member = member
        self.place = place
        self.chores = chores
        self.openChores = openChores
    }

    public var id: UUID { member.id }
}

extension ChoreProgress {
    /// Chores still open.
    public var left: Int { total - done }
}

extension FamilyMember {
    /// Their page shows the chores' bar and celebration: big & simple with a list.
    public var hasChores: Bool { toDoList != nil && layout == .bigAndSimple }

    /// A list chosen on the standard page: Settings says the bar needs Big & simple.
    public var choresNeedBigLayout: Bool { toDoList != nil && layout == .standard }
}

extension Family {
    /// Home's buttons, in family order. `people` are the People rows (linked
    /// members and where they are); `chores` gives a list's items while it is
    /// live, nil otherwise.
    public func tiles(people: [PersonRow], chores: (String) -> [HAToDoItem]?) -> [MemberTile] {
        members.map { member in
            let place = people.first { $0.member.id == member.id }?.place
            var progress: ChoreProgress?
            var open: [String] = []
            if member.hasChores, let list = member.toDoList, let items = chores(list), !items.isEmpty {
                progress = ChoreProgress(items)
                open = items.filter { !$0.isDone }.map(\.summary)
            }
            return MemberTile(member: member, place: place == .unknown ? nil : place, chores: progress, openChores: open)
        }
    }

    /// The members' to-do lists, each once, in family order: what the panel
    /// follows while it runs, so Home's counts and the pages stay live.
    public var toDoLists: [String] {
        var seen = Set<String>()
        return members.compactMap(\.toDoList).filter { seen.insert($0).inserted }
    }
}

/// When an event is, in words a child reads: "in 2 hours", "tomorrow at
/// 19:00" (#78).
public enum ChildWhen: Equatable, Sendable {
    /// It is on now.
    case now
    /// Under an hour away, rounded up.
    case inMinutes(Int)
    /// Up to `hoursAhead` hours away today, to the nearest hour.
    case inHours(Int)
    case today(at: Date)
    case tomorrow(at: Date)
    case later(at: Date)

    /// Further than this today reads as a time of day.
    public static let hoursAhead = 3

    public static func of(_ event: CalendarEvent, now: Date, calendar: Calendar) -> ChildWhen {
        switch Agenda.when(event, now: now, calendar: calendar) {
        case .now: return .now
        case .tomorrow(let at): return .tomorrow(at: at)
        case .later(let at): return .later(at: at)
        case .today(let at):
            let minutes = Int((at.timeIntervalSince(now) / 60).rounded(.up))
            if minutes < 60 { return .inMinutes(max(minutes, 1)) }
            let hours = Int((Double(minutes) / 60).rounded())
            return hours <= hoursAhead ? .inHours(hours) : .today(at: at)
        }
    }
}

extension PersonAgenda {
    /// The timed event on now, or else the next to start, among the page's days.
    public static func next(in days: [AgendaDay], now: Date) -> CalendarEvent? {
        var seen = Set<String>()
        let events = days.flatMap(\.timed).map(\.event).filter { seen.insert($0.id).inserted }
        return Agenda.next(events, now: now)
    }
}
