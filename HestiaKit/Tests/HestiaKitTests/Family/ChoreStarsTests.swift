import Foundation
import Testing
@testable import HestiaKit

/// Stars toward a goal (#65): Home Assistant banks each day's ticked chores at
/// 04:00; the panel adds today's ticks on top.
struct ChoreStarsTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func item(_ uid: String, done: Bool, completed: Date?) -> HAToDoItem {
        HAToDoItem(uid: uid, summary: "Chore", status: done ? .completed : .needsAction, completed: completed)
    }

    // MARK: Helpers

    @Test func findsTheHelpersByTheListsName() {
        let helpers = StarHelpers(list: "todo.dasha")
        #expect(helpers?.counter == "counter.dasha_stars")
        #expect(helpers?.goal == "input_number.dasha_star_goal")
        #expect(helpers?.reward == "input_text.dasha_star_reward")
        #expect(helpers?.rewardGiven == "input_button.dasha_reward_given")
        #expect(helpers?.all == [
            "counter.dasha_stars", "input_number.dasha_star_goal", "input_text.dasha_star_reward", "input_button.dasha_reward_given",
        ])
    }

    @Test(arguments: ["todo.", "light.dasha", "dasha", "", "todo.da sha", "todo.Dasha", "todo.dasha.x", "todo.dasha/x", "todo.däsha", "todo.١"])
    func noHelpersForAnOddList(_ list: String) {
        #expect(StarHelpers(list: list) == nil)
    }

    // MARK: Today

    @Test func theDayStartsAtFour() {
        #expect(ChoreStars.dayStart(now: at(17, 10), calendar: calendar) == at(17, 4))
        #expect(ChoreStars.dayStart(now: at(17, 4), calendar: calendar) == at(17, 4))
        #expect(ChoreStars.dayStart(now: at(17, 3, 59), calendar: calendar) == at(16, 4))
    }

    @Test func countsChoresTickedSinceFour() {
        let items = [
            item("a", done: true, completed: at(17, 8)),
            item("b", done: true, completed: at(17, 3)),   // banked at 04:00
            item("c", done: false, completed: at(17, 9)),  // unticked again
            item("d", done: true, completed: nil),
            item("e", done: false, completed: nil),
        ]
        #expect(ChoreStars.today(items, shownTicks: [], now: at(17, 12), calendar: calendar) == 1)
    }

    @Test func aTickOnItsWayCountsAtOnce() {
        // The panel shows the tick before HA's update brings its time.
        let items = [item("a", done: true, completed: at(16, 18)), item("b", done: false, completed: nil)]
        #expect(ChoreStars.today(items, shownTicks: ["a"], now: at(17, 12), calendar: calendar) == 1)
        // An untick on its way takes it back.
        let unticked = [item("a", done: false, completed: at(17, 8))]
        #expect(ChoreStars.today(unticked, shownTicks: ["a"], now: at(17, 12), calendar: calendar) == 0)
    }

    /// The reward given today starts today's count again: the stars before it
    /// were rewarded already (#96 review 1.3).
    @Test func aRewardGivenTodayStartsTodaysCountAgain() {
        let items = [
            item("a", done: true, completed: at(17, 9)),
            item("b", done: true, completed: at(17, 15)),
        ]
        #expect(ChoreStars.today(items, shownTicks: [], now: at(17, 16), calendar: calendar, rewardGiven: at(17, 12)) == 1)
        // A reward given before today's 04:00 changes nothing.
        #expect(ChoreStars.today(items, shownTicks: [], now: at(17, 16), calendar: calendar, rewardGiven: at(16, 20)) == 2)
    }

    @Test func readsWhenTheRewardWasGiven() {
        let helpers = StarHelpers(list: "todo.dasha")!
        func given(_ state: String) -> Date? {
            helpers.rewardGiven(in: ["input_button.dasha_reward_given": HAEntityState(entityID: "input_button.dasha_reward_given", state: state, attributes: [:])])
        }
        let pressed = given("2026-12-17T13:45:27.338463+00:00")
        #expect(pressed.map { abs($0.timeIntervalSince1970 - 1_797_515_127.338) < 0.01 } == true)
        #expect(given("unknown") == nil)
        #expect(given("unavailable") == nil)
        #expect(helpers.rewardGiven(in: [:]) == nil)
    }

    @Test func beforeFourYesterdayEveningStillCounts() {
        let items = [item("a", done: true, completed: at(16, 21))]
        #expect(ChoreStars.today(items, shownTicks: [], now: at(17, 2), calendar: calendar) == 1)
    }

    // MARK: Reading HA's helpers

    private func states(counter: String?, goal: String?, reward: String?) -> [String: HAEntityState] {
        var states: [String: HAEntityState] = [:]
        if let counter { states["counter.dasha_stars"] = HAEntityState(entityID: "counter.dasha_stars", state: counter, attributes: [:]) }
        if let goal { states["input_number.dasha_star_goal"] = HAEntityState(entityID: "input_number.dasha_star_goal", state: goal, attributes: [:]) }
        if let reward { states["input_text.dasha_star_reward"] = HAEntityState(entityID: "input_text.dasha_star_reward", state: reward, attributes: [:]) }
        return states
    }

    @Test func readsTheBankedStarsTheGoalAndTheReward() {
        let stars = ChoreStars(states: states(counter: "7", goal: "20.0", reward: " Кино "), helpers: StarHelpers(list: "todo.dasha")!, today: 2)
        #expect(stars == ChoreStars(banked: 7, today: 2, goal: 20, reward: "Кино"))
        #expect(stars?.total == 9)
        #expect(stars?.reached == false)
        #expect(stars?.fraction == 0.45)
    }

    @Test(arguments: ["", "   ", "unknown", "unavailable"])
    func aRewardNotSetIsNone(_ reward: String) {
        let stars = ChoreStars(states: states(counter: "0", goal: "10", reward: reward), helpers: StarHelpers(list: "todo.dasha")!, today: 0)
        #expect(stars?.reward == nil)
        #expect(stars?.goal == 10)
    }

    @Test func noRewardHelperIsNoReward() {
        let stars = ChoreStars(states: states(counter: "3", goal: "10", reward: nil), helpers: StarHelpers(list: "todo.dasha")!, today: 0)
        #expect(stars == ChoreStars(banked: 3, today: 0, goal: 10, reward: nil))
    }

    @Test(arguments: [
        ("unknown", "20"), ("-1", "20"), ("abc", "20"), ("2.5", "20"),
        ("3", "0"), ("3", "-5"), ("3", "unavailable"), ("3", "nan"), ("3", "1e9"),
    ])
    func failsClosedOnBadHelpers(_ counter: String, _ goal: String) {
        #expect(ChoreStars(states: states(counter: counter, goal: goal, reward: "Кино"), helpers: StarHelpers(list: "todo.dasha")!, today: 1) == nil)
    }

    @Test func withoutTheCounterOrGoalNothingShows() {
        let helpers = StarHelpers(list: "todo.dasha")!
        #expect(ChoreStars(states: states(counter: nil, goal: "20", reward: nil), helpers: helpers, today: 1) == nil)
        #expect(ChoreStars(states: states(counter: "1", goal: nil, reward: nil), helpers: helpers, today: 1) == nil)
    }

    @Test func reachingTheGoalKeepsCounting() {
        let stars = ChoreStars(banked: 19, today: 3, goal: 20, reward: nil)
        #expect(stars.reached)
        #expect(stars.total == 22)
        #expect(stars.fraction == 1)
    }

    // MARK: Celebrating the goal

    private func feed(_ celebration: inout StarGoalCelebration, from old: StarGoalCelebration.Reading, to new: StarGoalCelebration.Reading) -> Bool {
        celebration.update(from: old, to: new)
    }

    /// `total` stars toward 10, `today` of them ticked today.
    private func reading(_ total: Int, today: Int = 0, goal: Int = 10, live: Bool = true, settled: Bool = true) -> StarGoalCelebration.Reading {
        .init(stars: ChoreStars(banked: total - today, today: today, goal: goal, reward: nil), live: live, settled: settled)
    }

    @Test func celebratesTheTickThatReachesTheGoal() {
        var celebration = StarGoalCelebration()
        #expect(feed(&celebration, from: reading(9), to: reading(10, today: 1)))
    }

    /// A parent lowering the goal is no tick (#96 review 1.5).
    @Test func loweringTheGoalIsNoCelebration() {
        var celebration = StarGoalCelebration()
        #expect(!feed(&celebration, from: reading(10, goal: 20), to: reading(10, goal: 10)))
        // Nor is the night's banking, which moves today's stars into the count.
        #expect(!feed(&celebration, from: reading(9, today: 2), to: reading(9, today: 0)))
    }

    @Test func waitsForHAToAcceptTheTick() {
        var celebration = StarGoalCelebration()
        #expect(!feed(&celebration, from: reading(9), to: reading(10, today: 1, settled: false)))
        #expect(feed(&celebration, from: reading(10, today: 1, settled: false), to: reading(10, today: 1)))
    }

    @Test func aRefusedTickIsNoCelebration() {
        var celebration = StarGoalCelebration()
        #expect(!feed(&celebration, from: reading(9), to: reading(10, today: 1, settled: false)))
        #expect(!feed(&celebration, from: reading(10, today: 1, settled: false), to: reading(9)))
        #expect(!feed(&celebration, from: reading(9), to: reading(9)))
    }

    @Test func arrivingAtTheGoalIsNoCelebration() {
        var celebration = StarGoalCelebration()
        #expect(!feed(&celebration, from: reading(0, live: false), to: reading(12)))
        #expect(!feed(&celebration, from: reading(12), to: reading(13)))
    }

    @Test func noStarsNoCelebration() {
        var celebration = StarGoalCelebration()
        let none = StarGoalCelebration.Reading(stars: nil, live: true, settled: true)
        #expect(!feed(&celebration, from: none, to: reading(12)))
    }
}
