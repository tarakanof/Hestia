import Foundation
import Testing
@testable import HestiaKit

struct HAServerTests {
    @Test(arguments: [
        ("http://192.168.0.36:8123", "http://192.168.0.36:8123"),
        ("192.168.0.36:8123", "http://192.168.0.36:8123"),
        ("homeassistant.local:8123/", "http://homeassistant.local:8123"),
        ("  http://homeassistant:8123/lovelace/0?edit=1  ", "http://homeassistant:8123"),
        ("https://home.example.com", "https://home.example.com"),
        ("HTTPS://Home.Example.com:8443/", "https://home.example.com:8443"),
        ("http://10.0.0.5:8123", "http://10.0.0.5:8123"),
        ("http://172.20.1.1:8123", "http://172.20.1.1:8123"),
        ("http://169.254.10.1:8123", "http://169.254.10.1:8123"),
    ])
    func acceptsAndTidiesAddresses(input: String, expected: String) {
        #expect(HAServer(input)?.url.absoluteString == expected)
    }

    @Test(arguments: [
        "",
        "   ",
        "ftp://192.168.0.36",
        // Plain HTTP would carry the token over the internet.
        "http://home.example.com:8123",
        "http://8.8.8.8:8123",
        "http://172.32.0.1:8123",
        // Forms some resolvers read as a public IPv4: integer, hex, octal, short.
        "http://134744072:8123",
        "http://0x8080808:8123",
        "http://010.0.0.1:8123",
        "http://192.168.36:8123",
        // IPv6 has no dots, but isn't a local name.
        "http://[2001:db8::1]:8123",
        "http://[fe80::1]:8123",
        "http://-bad-:8123",
        // No credentials in the address.
        "http://user:pass@192.168.0.36:8123",
        "https://",
        "not a url at all",
    ])
    func rejectsUnsafeOrBrokenAddresses(input: String) {
        #expect(HAServer(input) == nil)
    }

    @Test func buildsPathsUnderTheServer() {
        let server = HAServer("http://192.168.0.36:8123")!
        #expect(server.url(path: "/auth/token").absoluteString == "http://192.168.0.36:8123/auth/token")
    }
}
