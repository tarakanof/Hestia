import Foundation
import Testing
@testable import HestiaKit

struct HADiscoveryTests {
    /// What Home Assistant announces over Bonjour (`_home-assistant._tcp`).
    private let announced = [
        "location_name": "Home Assistant",
        "uuid": "0123",
        "version": "2026.12.0",
        "external_url": "",
        "internal_url": "http://192.168.0.36:8123",
        "base_url": "http://192.168.0.36:8123",
    ]

    @Test func readsTheHomeNetworkAddress() {
        let found = HADiscovery.found(txt: announced, serviceName: "Home Assistant")
        #expect(found == HAFoundServer(name: "Home Assistant", server: HAServer("http://192.168.0.36:8123")!))
    }

    @Test func prefersTheHomeNetworkAddressOverTheInternetOne() {
        var txt = announced
        txt["external_url"] = "https://home.example.com"
        #expect(HADiscovery.found(txt: txt, serviceName: "x")?.server.url.absoluteString == "http://192.168.0.36:8123")
    }

    @Test func fallsBackToTheBaseAddress() {
        var txt = announced
        txt["internal_url"] = ""
        txt["base_url"] = "https://homeassistant.local:8123"
        #expect(HADiscovery.found(txt: txt, serviceName: "x")?.server.url.absoluteString == "https://homeassistant.local:8123")
    }

    @Test func dropsControlCharactersFromTheName() {
        var txt = announced
        txt["location_name"] = "Home\nAssistant\u{202E}"
        #expect(HADiscovery.found(txt: txt, serviceName: "x")?.name == "HomeAssistant")
    }

    @Test func namesItByTheServiceWhenTheLocationIsBlank() {
        var txt = announced
        txt["location_name"] = "  "
        #expect(HADiscovery.found(txt: txt, serviceName: "Home Assistant (2)")?.name == "Home Assistant (2)")
    }

    @Test func shortensALongName() {
        var txt = announced
        txt["location_name"] = String(repeating: "a", count: 200)
        #expect(HADiscovery.found(txt: txt, serviceName: "x")?.name.count == 60)
    }

    /// Anyone on the network can announce the service, so only an address on
    /// the home network is offered: a rogue announcement can't send the login
    /// to a look-alike page on the internet.
    @Test(arguments: [
        ["internal_url": "", "base_url": "", "external_url": "https://home.example.com"],
        ["internal_url": "https://home.example.com"],
        ["base_url": "https://8.8.8.8:8123"],
        [String: String](),
        ["internal_url": "", "base_url": "", "external_url": ""],
        ["internal_url": "http://8.8.8.8:8123"],
        ["internal_url": "http://home.example.com:8123"],
        ["internal_url": "ftp://192.168.0.36"],
        ["internal_url": "http://user:pass@192.168.0.36:8123"],
    ])
    func refusesAnUnusableAddress(txt: [String: String]) {
        #expect(HADiscovery.found(txt: txt, serviceName: "x") == nil)
    }
}
