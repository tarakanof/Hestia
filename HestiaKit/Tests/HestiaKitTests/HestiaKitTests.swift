import Testing
@testable import HestiaKit

struct HestiaKitTests {
    @Test func exposesVersion() {
        #expect(HestiaKit.version == "0.1.0")
    }
}
