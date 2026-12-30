import Foundation
import Testing
@testable import HestiaKit

private func member(_ name: String, _ number: Int, person: String?) -> FamilyMember {
    FamilyMember(
        id: UUID(uuidString: "00000000-0000-0000-0000-00000000000\(number)")!,
        name: name, color: number, picture: .default, person: person
    )
}

private let anna = member("Anna", 1, person: "person.anna")
private let boris = member("Boris", 2, person: "person.boris")
private let vera = member("Vera", 3, person: nil)

private func person(_ id: String, _ state: String) -> HAEntityState {
    HAEntityState(entityID: id, state: state, attributes: ["friendly_name": .string(id)])
}

struct PersonPlaceTests {
    @Test func homeAndNotHomeAreHomeAndAway() {
        #expect(PersonPlace(person("person.anna", "home")) == .home)
        #expect(PersonPlace(person("person.anna", "not_home")) == .away)
    }

    /// HA names the zone a person is in by the zone's friendly name.
    @Test func anyOtherStateIsTheZonesName() {
        #expect(PersonPlace(person("person.anna", "Work")) == .zone("Work"))
        #expect(PersonPlace(person("person.anna", " Школа ")) == .zone("Школа"))
    }

    @Test func unknownUnavailableOrMissingIsUnknown() {
        #expect(PersonPlace(person("person.anna", "unknown")) == .unknown)
        #expect(PersonPlace(person("person.anna", "unavailable")) == .unknown)
        #expect(PersonPlace(nil) == .unknown)
    }

    @Test func aMalformedStateIsUnknown() {
        #expect(PersonPlace(person("person.anna", "")) == .unknown)
        #expect(PersonPlace(person("person.anna", "   ")) == .unknown)
        #expect(PersonPlace(person("person.anna", "Work\nHome")) == .unknown)
        #expect(PersonPlace(person("person.anna", "Work\u{0}")) == .unknown)
        // Not a person at all.
        #expect(PersonPlace(person("zone.anna", "home")) == .unknown)
    }

    /// Joined emoji hold a zero-width joiner; only reordering marks are refused.
    @Test func aZoneWithAJoinedEmojiKeepsItsName() {
        let name = "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467} Grandma"
        #expect(PersonPlace(person("person.anna", name)) == .zone(name))
        for mark in ["\u{202A}", "\u{202E}", "\u{2066}", "\u{2069}"] {
            #expect(PersonPlace(person("person.anna", "Work\(mark)")) == .unknown)
        }
    }

    @Test func aLongZoneNameIsCut() {
        let long = String(repeating: "z", count: 100)
        #expect(PersonPlace(person("person.anna", long)) == .zone(String(repeating: "z", count: PersonPlace.maxZoneLength)))
    }
}

struct PeopleTests {
    private let family = Family(members: [anna, vera, boris])

    @Test func onlyMembersWithAPersonGetARowInFamilyOrder() {
        let rows = family.people([
            "person.anna": person("person.anna", "home"),
            "person.boris": person("person.boris", "Work"),
        ])
        #expect(rows.map(\.member.name) == ["Anna", "Boris"])
        #expect(rows.map(\.place) == [.home, .zone("Work")])
    }

    @Test func aPersonHAHasNotSentShowsUnknown() {
        let rows = family.people(["person.anna": person("person.anna", "not_home")])
        #expect(rows.map(\.place) == [.away, .unknown])
    }

    @Test func thePersonIDsToFollowAreEachListedOnce() {
        let twice = Family(members: [anna, vera, boris, member("Anna again", 4, person: "person.anna")])
        #expect(twice.personIDs == ["person.anna", "person.boris"])
    }

    @Test func validationDropsAnythingButAPersonEntity() {
        let odd = Family(members: [
            member("A", 1, person: "person.a"),
            member("B", 2, person: "light.kitchen"),
            member("C", 3, person: "person."),
            member("D", 4, person: "person.D"),
        ]).validated()
        #expect(odd.members.map(\.person) == ["person.a", nil, nil, nil])
    }

    @Test func aMemberKeepsTheirPersonThroughSaving() throws {
        let saved = try JSONEncoder().encode(Family(members: [anna]))
        let loaded = try JSONDecoder().decode(Family.self, from: saved)
        #expect(loaded.members.first?.person == "person.anna")
    }

    @Test func aMemberSavedBeforePeopleHasNone() throws {
        let old = #"{"members":[{"id":"00000000-0000-0000-0000-000000000001","name":"Anna","color":1}]}"#
        let loaded = try JSONDecoder().decode(Family.self, from: Data(old.utf8))
        #expect(loaded.members.first?.person == nil)
    }

    @Test func thePersonsToChooseFromAreHAsPersonEntitiesByName() {
        let entities = [
            HAEntityState(entityID: "person.zoe", state: "home", attributes: ["friendly_name": .string("Zoe")]),
            HAEntityState(entityID: "light.kitchen", state: "on"),
            HAEntityState(entityID: "person.adam", state: "not_home", attributes: ["friendly_name": .string("Adam")]),
        ]
        #expect(PersonPlace.persons(in: entities).map(\.entityID) == ["person.adam", "person.zoe"])
    }

    /// The feed drops a malformed answer whole: the row keeps what HA sent before.
    @Test func aMalformedUpdateIsDropped() throws {
        var states = HAEntityStates()
        try states.apply(try #require(JSONValue(text: #"{"a":{"person.anna":{"s":"home","a":{}}}}"#)))
        let malformed = try #require(JSONValue(text: #"{"c":{"person.anna":{"+":{"s":42}}}}"#))
        #expect(throws: HALinkError.malformed) { try states.apply(malformed) }
        #expect(family.people(states.all).first?.place == .home)
    }

    @Test func placesAreCountedByKindForTheLog() {
        let rows = family.people([
            "person.anna": person("person.anna", "home"),
            "person.boris": person("person.boris", "Work"),
        ])
        #expect(PersonPlace.counts(rows.map(\.place)) == PersonPlace.Counts(home: 1, away: 0, zone: 1, unknown: 0))
    }
}
