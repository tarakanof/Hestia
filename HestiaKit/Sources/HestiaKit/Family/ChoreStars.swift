import Foundation

/// The Home Assistant helpers that keep a child's stars (#65), found by name
/// from their to-do list: `todo.dasha` has `counter.dasha_stars` (stars
/// banked each night at 04:00), `input_number.dasha_star_goal` and
/// `input_text.dasha_star_reward`, and `input_button.dasha_reward_given`, which
/// a parent presses when the reward is given: HA resets the counter, and the
/// press time starts today's count again. A parent sets the goal and the
/// reward in the HA app; the chores automation banks the day before reopening.
public struct StarHelpers: Equatable, Sendable {
    public let counter: String
    public let goal: String
    public let reward: String
    public let rewardGiven: String

    public init?(list: String) {
        let parts = list.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0] == "todo", !parts[1].isEmpty,
              parts[1].allSatisfy({ $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "_") })
        else { return nil }
        let name = parts[1]
        counter = "counter.\(name)_stars"
        goal = "input_number.\(name)_star_goal"
        reward = "input_text.\(name)_star_reward"
        rewardGiven = "input_button.\(name)_reward_given"
    }

    /// What the panel follows for them.
    public var all: [String] { [counter, goal, reward, rewardGiven] }

    /// When the reward was last given: the button's state is its press time.
    /// Nil when never pressed, or the state doesn't read.
    public func rewardGiven(in states: [String: HAEntityState]) -> Date? {
        states[rewardGiven].flatMap { HAToDoItem.time($0.state) }
    }
}

/// A child's stars toward their goal: those Home Assistant banked, plus the
/// chores ticked since the last 04:00, which HA banks next.
public struct ChoreStars: Equatable, Sendable {
    /// When HA's chores automation banks the day and reopens chores.
    public static let bankHour = 4
    /// Goals past this are a typo, not a goal.
    static let goalLimit = 10_000

    public let banked: Int
    public let today: Int
    public let goal: Int
    /// What the stars are for («Кино»); nil when the parent set none.
    public let reward: String?

    public init(banked: Int, today: Int, goal: Int, reward: String?) {
        self.banked = max(banked, 0)
        self.today = max(today, 0)
        self.goal = max(goal, 1)
        self.reward = reward
    }

    /// From HA's helper states. Nil without a readable counter and goal, so a
    /// broken helper shows no stars rather than wrong ones.
    public init?(states: [String: HAEntityState], helpers: StarHelpers, today: Int) {
        guard let counter = states[helpers.counter]?.state, let banked = Int(counter), banked >= 0,
              let goalText = states[helpers.goal]?.state, let goal = Double(goalText), goal.isFinite,
              goal >= 1, goal <= Double(Self.goalLimit), goal == goal.rounded()
        else { return nil }
        let text = (states[helpers.reward]?.state ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let reward = text.isEmpty || text == "unknown" || text == "unavailable" ? nil : String(text.prefix(40))
        self.init(banked: banked, today: today, goal: Int(goal), reward: reward)
    }

    public var total: Int { banked + today }
    public var reached: Bool { total >= goal }
    /// 0 to 1; stays full past the goal.
    public var fraction: Double { min(Double(total) / Double(goal), 1) }

    /// The last 04:00 at or before `now`: today's stars count from here.
    public static func dayStart(now: Date, calendar: Calendar) -> Date {
        let today = calendar.date(bySettingHour: bankHour, minute: 0, second: 0, of: now) ?? now
        guard today > now else { return today }
        return calendar.date(byAdding: .day, value: -1, to: today) ?? today
    }

    /// Chores ticked since the last 04:00, or since the reward was given if
    /// that is later (the stars before it were rewarded). `shownTicks` are the items whose
    /// tick the panel shows over HA's items, answered or not: a done one counts
    /// at once, since its new time comes only with HA's next update; an untick
    /// shown is not done, so it doesn't.
    public static func today(
        _ items: [HAToDoItem], shownTicks: Set<String>, now: Date, calendar: Calendar, rewardGiven: Date? = nil
    ) -> Int {
        let start = max(dayStart(now: now, calendar: calendar), rewardGiven ?? .distantPast)
        return items.filter { item in
            guard item.isDone else { return false }
            if shownTicks.contains(item.uid) { return true }
            guard let completed = item.completed else { return false }
            return completed >= start
        }.count
    }
}

/// When the stars earn the goal's celebration: the tick that reaches the goal,
/// made while the list was live, once HA has accepted it. Stars that arrive
/// past the goal (the page opened later, the night's banking) are not one,
/// and neither is a parent lowering the goal: only a change that adds a star
/// ticked today arms it.
public struct StarGoalCelebration: Equatable, Sendable {
    public struct Reading: Equatable, Sendable {
        public let stars: ChoreStars?
        public let live: Bool
        public let settled: Bool

        public init(stars: ChoreStars?, live: Bool, settled: Bool) {
            self.stars = stars
            self.live = live
            self.settled = settled
        }
    }

    private var armed = false

    public init() {}

    /// Feeds one change of the page; true when to celebrate now.
    public mutating func update(from old: Reading, to new: Reading) -> Bool {
        let ticked = (new.stars?.today ?? 0) > (old.stars?.today ?? 0)
        let reaching = old.live && ticked && old.stars.map { !$0.reached } == true
        armed = new.live && new.stars?.reached == true && (armed || reaching)
        guard armed, new.settled else { return false }
        armed = false
        return true
    }
}
