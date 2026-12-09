import Foundation
import Testing
@testable import HestiaKit

struct HAWebSocketMessageTests {
    @Test func readsTheAuthPhase() throws {
        #expect(try HAInbound(#"{"type":"auth_required","ha_version":"2026.12.0"}"#) == .authRequired)
        #expect(try HAInbound(#"{"type":"auth_ok","ha_version":"2026.12.0"}"#) == .authOK)
        #expect(try HAInbound(#"{"type":"auth_invalid","message":"Invalid access"}"#) == .authInvalid)
    }

    @Test func readsResultsWithTheirErrorCode() throws {
        #expect(try HAInbound(#"{"id":3,"type":"result","success":true,"result":null}"#)
            == .result(id: 3, .success(.null)))
        #expect(try HAInbound(#"{"id":4,"type":"result","success":false,"error":{"code":"not_found","message":"Light kitchen not found"}}"#)
            == .result(id: 4, .failure(code: "not_found")))
    }

    @Test func readsEventsAndPongs() throws {
        #expect(try HAInbound(#"{"id":2,"type":"event","event":{"r":["light.a"]}}"#)
            == .event(id: 2, .object(["r": .array([.string("light.a")])])))
        #expect(try HAInbound(#"{"id":7,"type":"pong"}"#) == .pong(id: 7))
    }

    @Test func ignoresMessageTypesItDoesNotKnow() throws {
        #expect(try HAInbound(#"{"type":"something_new","id":1}"#) == .other)
    }

    @Test(arguments: [
        "not json",
        "[]",
        #"{"no_type":1}"#,
        #"{"type":"result","success":true}"#,
        #"{"id":"3","type":"result","success":true}"#,
        #"{"id":3,"type":"result"}"#,
        #"{"id":3,"type":"result","success":false}"#,
        #"{"id":2,"type":"event"}"#,
        #"{"id":2.5,"type":"pong"}"#,
    ])
    func failsClosedOnMalformedMessages(text: String) {
        #expect(throws: HALinkError.malformed) { try HAInbound(text) }
    }

    @Test func writesCommands() throws {
        #expect(HAOutbound.auth(token: "t") == #"{"access_token":"t","type":"auth"}"#)
        #expect(HAOutbound.getStates(id: 1) == #"{"id":1,"type":"get_states"}"#)
        #expect(HAOutbound.subscribeEntities(id: 2, ["light.a", "switch.b"])
            == #"{"entity_ids":["light.a","switch.b"],"id":2,"type":"subscribe_entities"}"#)
        #expect(HAOutbound.unsubscribe(id: 5, subscription: 2)
            == #"{"id":5,"subscription":2,"type":"unsubscribe_events"}"#)
        #expect(HAOutbound.ping(id: 6) == #"{"id":6,"type":"ping"}"#)
        let call = HAServiceCall(domain: "light", service: "toggle", entityID: "light.a")
        #expect(HAOutbound.callService(id: 4, call)
            == #"{"domain":"light","id":4,"service":"toggle","target":{"entity_id":"light.a"},"type":"call_service"}"#)
    }

    @Test func turnsTheServerIntoItsWebSocketAddress() throws {
        let local = try #require(HAServer("http://192.168.1.10:8123"))
        #expect(HAOutbound.url(for: local).absoluteString == "ws://192.168.1.10:8123/api/websocket")
        let remote = try #require(HAServer("https://ha.example.com"))
        #expect(HAOutbound.url(for: remote).absoluteString == "wss://ha.example.com/api/websocket")
    }
}
