/// A whole look for every screen (Ambient, Glance, Night, and later the
/// Calendar and Weather screens), not only a palette: the themes differ in
/// layout. Chosen in Settings; Frame is the default.
public enum Theme: String, CaseIterable, Codable, Sendable {
    /// Warm paper, thick ink rules, narrow heavy numbers, cards.
    case frame
    /// Quiet editorial: a thin serif clock, hairlines, thin colour marks.
    case paper
    /// Time as a shape: a 24-hour ring, days as timelines.
    case dial
}
