import Foundation
import Testing
@testable import HestiaKit

private func event(_ json: String) throws -> JSONValue {
    try #require(JSONValue(text: json))
}

struct HAEntityStatesTests {
    @Test func addsChangesAndRemovesEntitiesFromCompressedEvents() throws {
        var states = HAEntityStates()
        try states.apply(event("""
            {"a":{
              "light.kitchen":{"s":"off","a":{"friendly_name":"Kitchen","brightness":null},"c":"01H","lc":1.0},
              "sensor.outside":{"s":"4.5","a":{"friendly_name":"Outside","unit_of_measurement":"°C"},"c":"01J","lc":1.0}
            }}
            """))
        #expect(states.all["light.kitchen"]?.state == "off")
        #expect(states.all["light.kitchen"]?.name == "Kitchen")
        #expect(states.all["sensor.outside"]?.unit == "°C")

        try states.apply(event("""
            {"c":{"light.kitchen":{"+":{"s":"on","a":{"brightness":200},"c":"01K","lu":2.0}}}}
            """))
        #expect(states.all["light.kitchen"]?.state == "on")
        #expect(states.all["light.kitchen"]?.attributes["brightness"] == .number(200))
        #expect(states.all["light.kitchen"]?.name == "Kitchen")

        try states.apply(event(#"{"c":{"light.kitchen":{"-":{"a":["friendly_name"]}}}}"#))
        #expect(states.all["light.kitchen"]?.name == "light.kitchen")

        try states.apply(event(#"{"r":["sensor.outside"]}"#))
        #expect(states.all["sensor.outside"] == nil)
        #expect(states.all.count == 1)
    }

    @Test(arguments: [
        #"[]"#,
        #"{"a":[]}"#,
        #"{"a":{"light.kitchen":{"a":{}}}}"#,
        #"{"a":{"light.kitchen":{"s":4}}}"#,
        #"{"a":{"Light Kitchen":{"s":"on"}}}"#,
        #"{"a":{"light.kitchen":{"s":"on","a":[]}}}"#,
        #"{"c":{"light.kitchen":{"+":{"s":true}}}}"#,
        #"{"c":{"light.kitchen":{"-":{"a":"friendly_name"}}}}"#,
        #"{"r":"light.kitchen"}"#,
    ])
    func failsClosedOnMalformedEvents(json: String) throws {
        var states = HAEntityStates()
        let malformed = try event(json)
        #expect(throws: HALinkError.malformed) { try states.apply(malformed) }
    }

    @Test func aChangeForAnEntityItHasNotSeenIsIgnored() throws {
        var states = HAEntityStates()
        try states.apply(event(#"{"c":{"light.kitchen":{"+":{"s":"on"}}}}"#))
        #expect(states.all.isEmpty)
    }

    @Test func readsTheGetStatesList() throws {
        let list = try HAEntityState.list(from: event("""
            [{"entity_id":"light.kitchen","state":"on","attributes":{"friendly_name":"Kitchen"},"last_changed":"x"},
             {"entity_id":"scene.movie","state":"2026-12-01T10:00:00+00:00","attributes":{}}]
            """))
        #expect(list.map(\.entityID) == ["light.kitchen", "scene.movie"])
        #expect(list[1].name == "scene.movie")
    }

    @Test(arguments: [
        #"{"entity_id":"light.kitchen"}"#,
        #"[{"entity_id":"light.kitchen","state":"on"}]"#,
        #"[{"entity_id":"bad id","state":"on","attributes":{}}]"#,
        #"[{"state":"on","attributes":{}}]"#,
    ])
    func failsClosedOnAMalformedStateList(json: String) throws {
        let malformed = try event(json)
        #expect(throws: HALinkError.malformed) { try HAEntityState.list(from: malformed) }
    }

    @Test(arguments: [
        ("light.kitchen", true), ("input_boolean.guest_mode", true), ("sensor.temp_2", true),
        ("light", false), ("light.", false), (".kitchen", false), ("Light.kitchen", false),
        ("light.kitchen.extra", false), ("light.kitchen lamp", false), ("light.kitchen\"", false),
    ])
    func acceptsOnlyWellFormedEntityIDs(id: String, valid: Bool) {
        #expect(HAEntityState.isValidID(id) == valid)
    }
}

struct HAButtonActionTests {
    private func entity(_ id: String, _ state: String) -> HAEntityState {
        HAEntityState(entityID: id, state: state)
    }

    @Test(arguments: ["light", "switch", "fan", "input_boolean"])
    func togglesSwitchLikeEntities(domain: String) {
        let call = entity("\(domain).a", "off").tapAction
        #expect(call == HAServiceCall(domain: domain, service: "toggle", entityID: "\(domain).a"))
        #expect(entity("\(domain).a", "on").isOn)
        #expect(!entity("\(domain).a", "off").isOn)
    }

    @Test func runsScenesAndScripts() {
        #expect(entity("scene.movie", "2026-12-01T10:00:00+00:00").tapAction
            == HAServiceCall(domain: "scene", service: "turn_on", entityID: "scene.movie"))
        #expect(entity("script.goodnight", "off").tapAction
            == HAServiceCall(domain: "script", service: "turn_on", entityID: "script.goodnight"))
    }

    @Test func opensAClosedCoverAndClosesAnOpenOne() {
        #expect(entity("cover.blinds", "closed").tapAction?.service == "open_cover")
        #expect(entity("cover.blinds", "closing").tapAction?.service == "open_cover")
        #expect(entity("cover.blinds", "open").tapAction?.service == "close_cover")
        #expect(entity("cover.blinds", "opening").tapAction?.service == "close_cover")
        #expect(entity("cover.blinds", "open").isOn)
    }

    @Test func otherDomainsOnlyShowTheirState() {
        #expect(entity("sensor.outside", "4.5").tapAction == nil)
        #expect(entity("lock.front_door", "locked").tapAction == nil)
        #expect(entity("binary_sensor.door", "on").tapAction == nil)
    }

    @Test(arguments: ["light", "switch", "fan", "input_boolean", "scene", "script", "cover"])
    func anUnavailableEntityCannotBeTapped(domain: String) {
        #expect(entity("\(domain).a", "unavailable").tapAction == nil)
    }

    /// A scene is `unknown` until its first start, and a switch that reports
    /// no state until its first use.
    @Test(arguments: [
        ("scene", "turn_on"), ("script", "turn_on"), ("light", "toggle"), ("switch", "toggle"),
        ("fan", "toggle"), ("input_boolean", "toggle"),
    ])
    func anUnknownStateCanStillBeTapped(domain: String, service: String) {
        #expect(entity("\(domain).a", "unknown").tapAction?.service == service)
    }

    /// One tap can't tell which way to move it: it could open a garage door.
    @Test func aCoverInAnUnknownPositionCannotBeTapped() {
        #expect(entity("cover.garage", "unknown").tapAction == nil)
    }
}

struct HAButtonListTests {
    @Test func addsUpToTwelveWithoutDuplicates() {
        var list = HAButtonList()
        let added = list.add("light.a")
        let again = list.add("light.a")
        #expect(added && !again)
        for n in 1...11 { list.add("light.n\(n)") }
        #expect(list.ids.count == 12)
        #expect(list.isFull)
        let thirteenth = list.add("light.thirteen")
        #expect(!thirteenth)
        #expect(list.ids.count == 12)
    }

    @Test func refusesMalformedIDs() {
        var list = HAButtonList()
        let added = list.add("not an id")
        #expect(!added && list.ids.isEmpty)
        #expect(HAButtonList(ids: ["light.a", "bad id", "light.a", "switch.b"]).ids == ["light.a", "switch.b"])
    }

    @Test func removesAndMoves() {
        var list = HAButtonList(ids: ["light.a", "switch.b", "scene.c"])
        list.move(from: IndexSet(integer: 2), to: 0)
        #expect(list.ids == ["scene.c", "light.a", "switch.b"])
        list.remove(at: IndexSet(integer: 1))
        #expect(list.ids == ["scene.c", "switch.b"])
        list.remove("scene.c")
        #expect(list.ids == ["switch.b"])
    }

    @Test func searchesByNameOrIDAndSortsByName() {
        let entities = [
            HAEntityState(entityID: "light.kitchen", state: "on", attributes: ["friendly_name": .string("Kitchen lights")]),
            HAEntityState(entityID: "switch.kettle", state: "off", attributes: ["friendly_name": .string("Kettle")]),
            HAEntityState(entityID: "sensor.hall", state: "3"),
        ]
        #expect(HAButtonList.search(entities, for: "").map(\.entityID) == ["switch.kettle", "light.kitchen", "sensor.hall"])
        #expect(HAButtonList.search(entities, for: "KIT").map(\.entityID) == ["light.kitchen"])
        #expect(HAButtonList.search(entities, for: "hall").map(\.entityID) == ["sensor.hall"])
        #expect(HAButtonList.search(entities, for: " kettle ").map(\.entityID) == ["switch.kettle"])
    }
}
