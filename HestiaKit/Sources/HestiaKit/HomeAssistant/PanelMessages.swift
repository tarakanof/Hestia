import Foundation

/// A message Home Assistant sent the panel, as a card on Home (#90).
public struct PanelMessage: Equatable, Identifiable, Sendable {
    public let id: UUID
    public var title: String?
    public var message: String
    /// The companion apps' `data.tag`: a later message with it replaces this one.
    public var tag: String?
    public var received: Date
}

/// The messages on Home, newest first, until someone taps Done. They live in
/// memory only: they hold the family's text, and a restart starts empty.
public struct PanelMessages: Equatable, Sendable {
    /// Most kept; the oldest go first.
    public static let limit = 6

    public private(set) var all: [PanelMessage] = []

    public init() {}

    /// Adds a message at the top. One with the same tag, or the same text
    /// when untagged, is replaced rather than repeated. True when it made a
    /// new card.
    @discardableResult
    public mutating func receive(title: String?, message: String, tag: String?, at date: Date) -> Bool {
        let same = all.firstIndex { old in
            if let tag { return old.tag == tag }
            return old.tag == nil && old.title == title && old.message == message
        }
        var card = PanelMessage(id: UUID(), title: title, message: message, tag: tag, received: date)
        if let same {
            card = PanelMessage(id: all[same].id, title: title, message: message, tag: tag, received: date)
            all.remove(at: same)
        }
        all.insert(card, at: 0)
        if all.count > Self.limit { all.removeLast(all.count - Self.limit) }
        return same == nil
    }

    /// `clear_notification` with the tag.
    public mutating func clear(tag: String) {
        all.removeAll { $0.tag == tag }
    }

    /// Done.
    public mutating func dismiss(_ id: UUID) {
        all.removeAll { $0.id == id }
    }
}
