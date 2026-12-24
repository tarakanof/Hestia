import Testing
@testable import HestiaKit

/// The one-emoji fields of a member's picture and a countdown.
struct TypedEmojiTests {
    @Test(arguments: [
        ("\u{1F382}", "\u{1F382}"),
        ("\u{1F382}\u{1F384}", "\u{1F384}"),
        // A space after it, as the keyboard likes to add, keeps it.
        ("\u{1F382} ", "\u{1F382}"),
        ("\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}", "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}"),
    ])
    func keepsTheLastCharacter(text: String, emoji: String) {
        #expect(FamilyMember.Picture.typedEmoji(text) == emoji)
    }

    @Test(arguments: ["", "  "])
    func blankTextIsNone(text: String) {
        #expect(FamilyMember.Picture.typedEmoji(text) == nil)
    }
}
