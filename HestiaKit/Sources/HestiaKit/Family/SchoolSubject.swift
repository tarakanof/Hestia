import Foundation

/// What a subject typed by hand is about, for its icon. Found from the name's
/// words in Russian, Serbian (both scripts) and English, so there is nothing to
/// set (ADR 0009); a name it doesn't know keeps the lesson's book.
public enum SchoolSubject: CaseIterable, Sendable {
    // In the order they are looked for: "Music literature" is music, "Computer
    // science" computing, "Physical geography" geography.
    case swimming, dance, chess, music, computing, geography, astronomy, history, society
    case geometry, drawing, maths, chemistry, sport, physics, nature, theatre, art, technology
    case literature, writing, language, homeroom, science

    public init?(named name: String) {
        let words = Self.folded(name)
            .split { !$0.isLetter && !$0.isNumber }
            // The space ends a word, for the stems that are whole words.
            .map { $0 + " " }
        guard !words.isEmpty else { return nil }
        // Two words that together mean something else than the first stem found.
        let joined = " " + words.joined()
        if let phrase = Self.phrases.first(where: { joined.contains($0.words) }) {
            self = phrase.subject
            return
        }
        guard let found = Self.stems.first(where: { _, stems in
            words.contains { word in stems.contains { word.hasPrefix($0) } }
        }) else { return nil }
        self = found.subject
    }

    /// An SF Symbol of iPadOS 16.
    public var symbol: String {
        switch self {
        case .swimming: "figure.pool.swim"
        case .dance: "figure.dance"
        case .chess: "crown.fill"
        case .music: "music.note"
        case .computing: "desktopcomputer"
        case .geography: "globe.europe.africa.fill"
        case .astronomy: "moon.stars.fill"
        case .history: "scroll.fill"
        case .society: "building.columns.fill"
        case .geometry: "triangle.fill"
        case .drawing: "ruler.fill"
        case .maths: "plus.forwardslash.minus"
        case .chemistry, .science: "testtube.2"
        case .sport: "figure.run"
        case .physics: "atom"
        case .nature: "leaf.fill"
        case .theatre: "theatermasks.fill"
        case .art: "paintpalette.fill"
        case .technology: "hammer.fill"
        case .literature: "books.vertical.fill"
        case .writing: "textformat.abc"
        case .language: "bubble.left.fill"
        case .homeroom: "person.3.fill"
        }
    }

    private static func folded(_ text: String) -> String {
        // "đ" is a letter of its own, which folding leaves alone.
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacingOccurrences(of: "đ", with: "dj")
    }

    private static let phrases: [(words: String, subject: SchoolSubject)] = [
        (" language arts ", .language), (" physical scien", .science),
    ]

    private static let stems = allCases.map { subject in
        (subject: subject, stems: subject.names.components(separatedBy: "|").map(folded))
    }

    /// How the words of its names begin; with a space after it, the whole word.
    private var names: String {
        switch self {
        case .swimming: "плаван|плива|pliva|swim"
        case .dance: "танц|хореограф|ритмик|балет|плес |ples |dance|dancing|ballet"
        case .chess: "шахмат|шах |šah |chess"
        case .music: "музы|музич|хор |пение|сольфедж|фортепиан|гитар|muzič|muzik|hor |solfeđ|music|choir|piano|singing|guitar"
        case .computing: "информат|програм|компьютер|робот|рачунар|informat|program|računar|robot|comput|coding|it |ict "
        case .geography: "географ|geograf|geograph"
        case .astronomy: "астроном|astronom"
        case .history: "истори|istorij|histor"
        case .society: "обществ|право |экономик|социальн|грађанск|građansk|civic|social|econom|law "
        case .geometry: "геометр|geometr"
        case .drawing: "черчен|нацртн|nacrtn"
        case .maths: "матем|алгебр|арифмет|matem|algebr|math|arithm"
        case .chemistry: "хими|хеми|hemij|chemis"
        case .sport: "физкульт|физическ|физичк|фзк |спорт|гимнаст|футбол|fizičk|sport|gym|physical|pe |football"
        case .physics: "физик|fizik|physics"
        case .nature: "биолог|ботан|зоолог|природ|окружающ|свет |biolog|botan|zoolog|prirod|svet |nature"
        case .theatre: "театр|актёр|драм|глум|drama|glum|theat"
        case .art: "изо |изобраз|рисован|живопис|искусств|лепк|керамик|ликовн|likovn|art |arts |drawing|paint|pottery"
        case .technology: "труд|технолог|технич|техник|рукодел|tehnič|tehnik|tehnolog|technolog|craft|design"
        case .literature: "литерат|чтени|књижев|književ|literat|reading"
        case .writing: "русск|родной |письм|азбук|грамот|правопис|српск|srpsk|writing|spelling|grammar"
        case .language: "язык|иностран|англ|енгл|немец|немач|франц|испан|шпанск|итал|китайск|сербск|руск|језик"
            + "|engl|nemač|francus|špansk|italij|rusk|jezik|language|german|french|spanish|italian|chinese|russian|serbian"
        case .homeroom: "классн|разговор|одељењск|odeljensk|homeroom"
        case .science: "естествозн|science"
        }
    }
}
