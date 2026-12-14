import Foundation
import Testing
@testable import HestiaKit

private let areaList: JSONValue = [
    ["area_id": "kitchen", "name": "Kitchen"],
    ["area_id": "kids", "name": "Kids' room"],
]

private func entityList(_ entities: JSONValue) -> JSONValue { ["entity_categories": [:], "entities": entities] }

private let house = HAAreas(
    all: [HAArea(id: "kitchen", name: "Kitchen"), HAArea(id: "kids", name: "Kids' room")],
    byEntity: ["light.kitchen": "kitchen", "switch.kettle": "kitchen", "light.kids": "kids", "light.shed": "gone"]
)

private let wrong: [(JSONValue, JSONValue, JSONValue)] = [
    (JSONValue.object([:]), entityList([]), JSONValue.array([])),
    ([["area_id": "kitchen"]], entityList([]), []),
    ([["area_id": "kitchen", "name": 3]], entityList([]), []),
    ([], [], []),
    ([], entityList([["ai": "kitchen"]]), []),
    ([], entityList([["ei": "light.a", "ai": 1]]), []),
    ([], entityList([]), [["area_id": "kitchen"]]),
    ([], entityList([]), [["id": "d1", "area_id": true]]),
    ([["area_id": "a", "name": "A"], ["area_id": "a", "name": "B"]], entityList([]), []),
    ([], entityList([["ei": "light.a"], ["ei": "light.a", "ai": "a"]]), []),
    ([], entityList([]), [["id": "d1"], ["id": "d1", "area_id": "a"]]),
]

struct HAAreasTests {
    @Test func takesAnEntitysOwnAreaOverItsDevices() throws {
        let read = try HAAreas.read(
            areas: areaList,
            entities: entityList([
                ["ei": "light.own", "ai": "kids", "di": "d1"],
                ["ei": "light.device", "di": "d1"],
                ["ei": "light.nowhere", "di": "d2"],
                ["ei": "light.bare"],
            ]),
            devices: [["id": "d1", "area_id": "kitchen"], ["id": "d2", "area_id": nil]]
        )
        #expect(read.all.map(\.name) == ["Kitchen", "Kids' room"])
        #expect(read.byEntity == ["light.own": "kids", "light.device": "kitchen"])
    }

    @Test(arguments: wrong)
    func refusesAnAnswerWithTheWrongShape(areas: JSONValue, entities: JSONValue, devices: JSONValue) {
        #expect(throws: HALinkError.malformed) {
            try HAAreas.read(areas: areas, entities: entities, devices: devices)
        }
    }

    @Test func groupsTheChosenEntitiesByAreaInHAsOrder() {
        let sections = HouseLayout.sections(
            ["light.kids", "sensor.outside", "switch.kettle", "light.shed", "light.kitchen"], areas: house
        )
        #expect(sections.map(\.heading) == [.area("Kitchen"), .area("Kids' room"), .other])
        #expect(sections.map(\.entityIDs) == [
            ["switch.kettle", "light.kitchen"], ["light.kids"], ["sensor.outside", "light.shed"],
        ])
        #expect(Set(sections.map(\.id)).count == 3)
    }

    @Test func showsOneUnnamedSectionUntilTheAreasAreKnown() {
        let sections = HouseLayout.sections(["light.kids", "light.kitchen"], areas: nil)
        #expect(sections.map(\.heading) == [.none])
        #expect(sections.first?.entityIDs == ["light.kids", "light.kitchen"])
        #expect(HouseLayout.sections([], areas: nil).isEmpty)
    }

    @Test func fitsTheColumnsToTheWidthItIsGiven() {
        #expect(HouseLayout.columns(width: 300, spacing: 18) == 1)
        #expect(HouseLayout.columns(width: 620, spacing: 18) == 2)
        #expect(HouseLayout.columns(width: 872, spacing: 18) == 3)
        #expect(HouseLayout.columns(width: 2000, spacing: 18) == 3)
    }

    @Test func givesASectionAColumnForEveryFourCards() {
        #expect([1, 4, 5, 12].map { HouseLayout.span(cards: $0, columns: 3) } == [1, 1, 2, 3])
        #expect(HouseLayout.span(cards: 12, columns: 2) == 2)
        #expect(HouseLayout.span(cards: 0, columns: 3) == 1)
    }

    @Test func putsEachSectionWhereItCanStartHighest() {
        let placed = HouseLayout.place(
            [(1, 300), (1, 100), (1, 200), (1, 150), (2, 50), (3, 40)], columns: 3, spacing: 10
        )
        #expect(placed.spots == [
            .init(column: 0, y: 0), .init(column: 1, y: 0), .init(column: 2, y: 0),
            // Under the shortest; then two columns side by side, then all three.
            .init(column: 1, y: 110), .init(column: 1, y: 270), .init(column: 0, y: 330),
        ])
        #expect(placed.height == 370)
        #expect(HouseLayout.place([], columns: 3, spacing: 10).height == 0)
    }

    @Test(arguments: [
        ("light.a", "on", true), ("switch.a", "off", false), ("cover.a", "open", true),
        ("binary_sensor.a", "on", true), ("climate.a", "heat", true), ("climate.a", "off", false),
        ("climate.a", "unavailable", false), ("sensor.a", "on", false),
    ])
    func saysWhatShowsAsOn(id: String, state: String, on: Bool) {
        #expect(HAEntityState(entityID: id, state: state).showsOn == on)
    }

    @Test func readsASensorsNumberKeepingItsDecimals() {
        func sensor(_ state: String, _ unit: String? = "°C") -> HAReading? {
            HAEntityState(entityID: "sensor.a", state: state, attributes: unit.map { ["unit_of_measurement": .string($0)] } ?? [:]).reading
        }
        #expect(sensor("21.50") == HAReading(value: 21.5, decimals: 2, unit: "°C"))
        #expect(sensor("640", "ppm") == HAReading(value: 640, decimals: 0, unit: "ppm"))
        #expect(sensor("-3.14159") == HAReading(value: -3.14159, decimals: 2, unit: "°C"))
        #expect(sensor("7", nil) == HAReading(value: 7, decimals: 0, unit: nil))
        #expect(sensor("home") == nil)
        #expect(sensor("unavailable") == nil)
        #expect(sensor("nan") == nil)
        #expect(sensor("inf") == nil)
    }

    @Test func readsAClimatesCurrentTemperature() {
        func climate(_ state: String, _ current: JSONValue?) -> HAReading? {
            HAEntityState(entityID: "climate.a", state: state, attributes: current.map { ["current_temperature": $0] } ?? [:]).reading
        }
        #expect(climate("heat", 21) == HAReading(value: 21, decimals: 1, unit: "°"))
        #expect(climate("off", 19.5) == HAReading(value: 19.5, decimals: 1, unit: "°"))
        #expect(climate("heat", "warm") == nil)
        #expect(climate("heat", nil) == nil)
        #expect(climate("unavailable", 21) == nil)
        #expect(HAEntityState(entityID: "light.a", state: "1").reading == nil)
    }
}
