import Foundation

/// A whole look for every screen. Home, the Calendar and the rail are laid out
/// alike in each and differ in colours, type and shapes; Ambient and Night are
/// each theme's own. Chosen in Settings; Frame is the default.
public enum Theme: String, CaseIterable, Codable, Sendable {
    /// Warm paper, thick ink rules, narrow heavy numbers, cards.
    case frame
    /// Quiet editorial: a thin serif clock, hairlines, thin colour marks.
    case paper
    /// Time as a shape: a 24-hour ring, pills and rings on a dark page.
    case dial
}
