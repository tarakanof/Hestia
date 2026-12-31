import Testing
@testable import HestiaKit

struct SchoolSubjectTests {
    @Test(arguments: [
        ("Математика", SchoolSubject.maths), ("  алгебра ", .maths), ("Геометрия", .geometry), ("Math", .maths),
        ("Русский язык", .writing), ("Srpski jezik", .writing), ("Српски језик", .writing),
        ("Русская литература", .literature), ("Чтение", .literature),
        ("Английский", .language), ("Engleski jezik", .language), ("Немачки језик", .language), ("Китайский", .language),
        ("Russian", .language), ("Serbian", .language),
        ("Физика", .physics), ("Fizika", .physics), ("Physics", .physics),
        ("Физкультура", .sport), ("Физическая культура", .sport), ("Физичко васпитање", .sport),
        ("Fizičko i zdravstveno vaspitanje", .sport), ("PE", .sport), ("Physical education", .sport),
        ("Физическая география", .geography), ("Музыкальная литература", .music), ("Музыка и хор", .music),
        ("Muzička kultura", .music), ("Музичка култура", .music), ("Хореография", .dance), ("Хор", .music),
        ("Информатика", .computing), ("Računarstvo", .computing), ("IT", .computing), ("Computer science", .computing),
        ("Science", .science), ("Physical Science", .science), ("Physical sciences", .science),
        ("Language Arts", .language), ("English Language Arts", .language), ("Arts and crafts", .art), ("Хемија", .chemistry), ("Hemija", .chemistry), ("Химия", .chemistry),
        ("Окружающий мир", .nature), ("Svet oko nas", .nature), ("Биологија", .nature), ("Историја", .history),
        ("Građansko vaspitanje", .society), ("Обществознание", .society), ("ИЗО", .art), ("Ликовна култура", .art),
        ("Труд", .technology), ("Tehnika i tehnologija", .technology), ("Šah", .chess), ("Классный час", .homeroom),
    ])
    func findsWhatASubjectIsAbout(name: String, subject: SchoolSubject) {
        #expect(SchoolSubject(named: name) == subject)
    }

    /// A stem is the start of a word, and a whole word where it is short.
    @Test(arguments: ["", "  ", "–", "Обед", "Item", "Article", "Правила движения", "Veronauka", "Party"])
    func leavesTheRestAlone(name: String) {
        #expect(SchoolSubject(named: name) == nil)
    }
}
