import Foundation

enum JLPT: String, Codable, CaseIterable, Identifiable {
    case n5 = "N5"
    case n4 = "N4"

    var id: String { rawValue }
    var minnaTitle: String { self == .n5 ? "Minna no Nihongo I" : "Minna no Nihongo II" }
}

struct MinnaLessonID: Codable, Hashable, Identifiable {
    let level: JLPT
    let number: Int

    var id: Self { self }
    var label: String { "\(level.rawValue) · урок \(number)" }
}

struct MinnaReference: Decodable {
    let lesson: MinnaLessonID
    let position: Int
    let sourceRow: Int
    let pdfPages: [Int]
}

struct PageID: Codable, Hashable, Identifiable {
    let level: JLPT
    let number: Int

    var id: Self { self }
    var label: String { "\(level.rawValue) · стр. \(number)" }
}

struct KanjiEntry: Decodable {
    let level: JLPT
    let meaning: String
    let source: Source
    let kun: String
    let on: String
    let pages: [PageID]
    let examples: [String]

    enum Source: String, Decodable {
        case card = "Карточка"
        case words = "В словах"
    }
}

struct KanjiCard: Identifiable, Decodable {
    let glyph: String
    let entries: [KanjiEntry]
    let pages: [PageID]

    var id: String { glyph }
    var meanings: [String] { entries.map(\.meaning).nonemptyUnique }
    var readings: [String] { entries.flatMap { [$0.kun, $0.on] }.nonemptyUnique }

    func hasCard(in level: JLPT) -> Bool {
        entries.contains { $0.level == level && $0.source == .card }
    }

    func isCard(on page: PageID) -> Bool {
        entries.contains { $0.source == .card && $0.pages.contains(page) }
    }
}

struct WordEntry: Decodable {
    let level: JLPT
    let translation: String
    let example: String
    let components: [String]
    let linkedKanji: [String]
    let pages: [PageID]
    let minna: MinnaReference?
    let exampleTranslation: String?
    let exampleSource: String?

    var studyExample: WordExample? {
        guard !example.isEmpty else { return nil }
        return WordExample(japanese: example, translation: exampleTranslation ?? "", source: exampleSource ?? "")
    }
}

struct WordExample: Hashable {
    let japanese: String
    let translation: String
    let source: String
}

struct WordCard: Identifiable, Decodable {
    let spelling: String
    let reading: String
    let entries: [WordEntry]

    var id: String { spelling + "\u{1F}" + reading }
    var translations: [String] { entries.map(\.translation).nonemptyUnique }
    var examples: [String] { entries.map(\.example).nonemptyUnique }
    var components: [String] { entries.flatMap(\.components).nonemptyUnique }
    var linkedKanji: [String] { entries.flatMap(\.linkedKanji).nonemptyUnique }
    var minnaLessons: [MinnaLessonID] {
        entries.compactMap { $0.minna?.lesson }.unique.sorted { $0.number < $1.number }
    }
    var pages: [PageID] {
        entries.flatMap(\.pages).unique.sorted {
            if $0.level == $1.level { return $0.number < $1.number }
            return $0.level == .n5
        }
    }

    func masked(with glyph: String) -> String? {
        guard spelling.count > 1, let range = spelling.range(of: glyph) else { return nil }
        return spelling.replacingCharacters(in: range, with: "□")
    }

    func entries(on page: PageID?, lesson: MinnaLessonID? = nil) -> [WordEntry] {
        let level = lesson?.level ?? page?.level
        func rank(_ entry: WordEntry) -> Int {
            if let lesson, entry.minna?.lesson == lesson { return 0 }
            if let page, entry.pages.contains(page) { return 0 }
            if entry.level == level && entry.minna == nil { return 1 }
            return 2
        }
        return entries.enumerated().sorted { lhs, rhs in
            let left = rank(lhs.element)
            let right = rank(rhs.element)
            return left == right ? lhs.offset < rhs.offset : left < right
        }.map(\.element)
    }
}

struct TextbookPage: Identifiable {
    let id: PageID
    let kanji: [KanjiCard]
    let words: [WordCard]

    var primaryKanji: [KanjiCard] { kanji.filter { $0.isCard(on: id) } }
}

struct MinnaLesson: Identifiable {
    let id: MinnaLessonID
    let words: [WordCard]
}

struct LessonData: Decodable {
    let kanji: [KanjiCard]
    let words: [WordCard]
}

struct Catalog {
    let kanji: [KanjiCard]
    let words: [WordCard]
    let kanjiByID: [String: KanjiCard]
    let wordsByID: [String: WordCard]
    let wordsBySpelling: [String: [WordCard]]
    let typableWords: Set<String>
    let sentenceWords: Set<String>
    private let pagesByID: [PageID: TextbookPage]
    private let wordsByKanji: [String: [WordCard]]
    private let minnaByID: [MinnaLessonID: MinnaLesson]

    init(data: LessonData) {
        kanji = data.kanji
        words = data.words
        kanjiByID = Dictionary(uniqueKeysWithValues: data.kanji.map { ($0.id, $0) })
        wordsByID = Dictionary(uniqueKeysWithValues: data.words.map { ($0.id, $0) })
        wordsBySpelling = Dictionary(grouping: data.words, by: \.spelling)
        typableWords = Set(data.words.filter { word in
            word.spelling != word.reading && ReadingAnswer.supportsTyping(word.reading)
                && !ReadingAnswer.matches(word.spelling, expected: word.reading)
        }.map(\.id))
        sentenceWords = Set(data.words.filter { $0.sentenceGap(on: nil) != nil }.map(\.id))

        var pageKanji: [PageID: [KanjiCard]] = [:]
        var pageWords: [PageID: [WordCard]] = [:]
        var linked: [String: [WordCard]] = [:]
        var minna: [MinnaLessonID: [(WordCard, MinnaReference)]] = [:]
        for card in data.kanji {
            for page in card.pages { pageKanji[page, default: []].append(card) }
        }
        for word in data.words {
            for page in word.pages { pageWords[page, default: []].append(word) }
            for glyph in word.linkedKanji { linked[glyph, default: []].append(word) }
            for reference in word.entries.compactMap(\.minna) {
                minna[reference.lesson, default: []].append((word, reference))
            }
        }
        wordsByKanji = linked
        pagesByID = Dictionary(uniqueKeysWithValues: Set(pageKanji.keys).union(pageWords.keys).map { page in
            let cards = pageKanji[page, default: []]
            let ordered = cards.filter { $0.isCard(on: page) } + cards.filter { !$0.isCard(on: page) }
            return (page, TextbookPage(id: page, kanji: ordered, words: pageWords[page, default: []]))
        })
        minnaByID = Dictionary(uniqueKeysWithValues: minna.map { id, items in
            let ordered = items.sorted { lhs, rhs in
                lhs.1.position == rhs.1.position
                    ? lhs.1.sourceRow < rhs.1.sourceRow : lhs.1.position < rhs.1.position
            }
            var seen = Set<String>()
            let words = ordered.map { $0.0 }.filter { seen.insert($0.id).inserted }
            return (id, MinnaLesson(id: id, words: words))
        })
    }

    static func load(from directory: URL) throws -> Catalog {
        let decoder = JSONDecoder()
        let lessonURL = directory.appendingPathComponent("Lessons.json")
        return try Catalog(data: decoder.decode(LessonData.self, from: Data(contentsOf: lessonURL)))
    }

    func pages(in level: JLPT) -> [TextbookPage] {
        pagesByID.values.filter { $0.id.level == level }.sorted { $0.id.number < $1.id.number }
    }

    func page(_ id: PageID) -> TextbookPage? { pagesByID[id] }

    func minnaLessons(in level: JLPT) -> [MinnaLesson] {
        minnaByID.values.filter { $0.id.level == level }.sorted { $0.id.number < $1.id.number }
    }

    func minnaLesson(_ id: MinnaLessonID) -> MinnaLesson? { minnaByID[id] }

    func linkedWords(for glyph: String) -> [WordCard] { wordsByKanji[glyph, default: []] }

    func kanji(in level: JLPT) -> [KanjiCard] {
        kanji.filter { $0.entries.contains { $0.level == level } }
    }

    func words(in level: JLPT, includeMinna: Bool = true) -> [WordCard] {
        words.filter { word in
            word.entries.contains { $0.level == level && (includeMinna || $0.minna == nil) }
        }
    }

    func searchableKanji(_ query: String, level: JLPT?) -> [KanjiCard] {
        kanji.filter { card in
            let entries = card.entries.filter { level == nil || $0.level == level }
            guard !entries.isEmpty else { return false }
            return ([card.glyph] + entries.flatMap { [$0.meaning, $0.kun, $0.on] })
                .contains { $0.matchesSearch(query) }
        }
    }

    func searchableWords(_ query: String, level: JLPT?) -> [WordCard] {
        words.filter { card in
            let entries = card.entries.filter { level == nil || $0.level == level }
            guard !entries.isEmpty else { return false }
            return ([card.spelling, card.reading] + entries.map(\.translation))
                .contains { $0.matchesSearch(query) }
        }
    }
}

extension String {
    private var searchForm: String {
        applyingTransform(.hiraganaToKatakana, reverse: true) ?? self
    }

    func matchesSearch(_ query: String) -> Bool {
        searchForm.range(of: query.searchForm, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
}

extension Array where Element: Hashable {
    var unique: [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}

extension Array where Element == String {
    var nonemptyUnique: [String] { filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.unique }
}
