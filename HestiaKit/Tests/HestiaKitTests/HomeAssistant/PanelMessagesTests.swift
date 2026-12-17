import Foundation
import Testing
@testable import HestiaKit

/// The messages Home Assistant sends, as cards on Home until Done (#90).
struct PanelMessagesTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)
    private func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    private func texts(_ messages: PanelMessages) -> [String] { messages.all.map(\.message) }

    @Test func theNewestComesFirst() {
        var messages = PanelMessages()
        let added = messages.receive(title: "Kitchen", message: "Dinner is ready", tag: nil, at: at(0))
        #expect(added)
        let second = messages.receive(title: nil, message: "Washing done", tag: nil, at: at(1))
        #expect(second)
        #expect(texts(messages) == ["Washing done", "Dinner is ready"])
        #expect(messages.all[1].title == "Kitchen")
        #expect(messages.all[1].received == at(0))
    }

    /// The same message again, as after a reconnect or a repeated automation,
    /// is one card, moved to the top.
    @Test func theSameMessageAgainIsOneCard() {
        var messages = PanelMessages()
        messages.receive(title: "Kitchen", message: "Dinner is ready", tag: nil, at: at(0))
        let id = messages.all[0].id
        messages.receive(title: nil, message: "Washing done", tag: nil, at: at(1))
        let added = messages.receive(title: "Kitchen", message: "Dinner is ready", tag: nil, at: at(2))
        #expect(!added)
        #expect(texts(messages) == ["Dinner is ready", "Washing done"])
        #expect(messages.all[0].id == id)
        #expect(messages.all[0].received == at(2))
    }

    @Test func aTaggedMessageReplacesTheOneWithItsTag() {
        var messages = PanelMessages()
        messages.receive(title: "Washer", message: "20 minutes left", tag: "washer", at: at(0))
        messages.receive(title: nil, message: "Bins out", tag: "bins", at: at(1))
        let added = messages.receive(title: "Washer", message: "Washing done", tag: "washer", at: at(20))
        #expect(!added)
        #expect(texts(messages) == ["Washing done", "Bins out"])
    }

    @Test func clearTakesTheTaggedMessageAway() {
        var messages = PanelMessages()
        messages.receive(title: nil, message: "Bins out", tag: "bins", at: at(0))
        messages.receive(title: nil, message: "Washing done", tag: nil, at: at(1))
        messages.clear(tag: "bins")
        messages.clear(tag: "nothing")
        #expect(texts(messages) == ["Washing done"])
    }

    @Test func doneTakesOneAway() {
        var messages = PanelMessages()
        messages.receive(title: nil, message: "Bins out", tag: nil, at: at(0))
        messages.receive(title: nil, message: "Washing done", tag: nil, at: at(1))
        messages.dismiss(messages.all[0].id)
        #expect(texts(messages) == ["Bins out"])
    }

    /// A busy automation can't fill the iPad's memory: the oldest go.
    @Test func keepsOnlyTheNewest() {
        var messages = PanelMessages()
        for index in 0..<(PanelMessages.limit + 3) {
            messages.receive(title: nil, message: "Message \(index)", tag: nil, at: at(Double(index)))
        }
        #expect(messages.all.count == PanelMessages.limit)
        #expect(messages.all.first?.message == "Message \(PanelMessages.limit + 2)")
        #expect(messages.all.last?.message == "Message 3")
    }
}

/// Settings › Home Assistant names the action that sends the panel a message.
struct NotifyActionTests {
    @Test(arguments: [
        ("Hestia", "notify.mobile_app_hestia"),
        ("Kitchen Panel", "notify.mobile_app_kitchen_panel"),
        (" Wall-iPad 2 ", "notify.mobile_app_wall_ipad_2"),
    ])
    func slugsTheDeviceName(name: String, action: String) {
        let info = HADeviceInfo(deviceID: "d", appVersion: "1", osVersion: "16", model: "iPad", deviceName: name)
        #expect(info.notifyAction == action)
    }
}
