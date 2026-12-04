import Foundation

struct KanjiContrast: Codable, Equatable {
    struct Sign: Codable, Equatable, Identifiable {
        let glyph: String
        let region: Region

        var id: String { glyph }
    }

    enum Region: String, Codable {
        case inner, upper, upperBar, lowerBar, upperRight, lowerRight
    }

    let signs: [Sign]
    let note: String

    private init(_ first: String, _ firstRegion: Region, _ second: String, _ secondRegion: Region, note: String) {
        signs = [Sign(glyph: first, region: firstRegion), Sign(glyph: second, region: secondRegion)]
        self.note = note
    }

    private static let pairs = [
        KanjiContrast("日", .inner, "目", .inner, note: "У 日 внутри одна горизонталь, у 目 две."),
        KanjiContrast("土", .lowerBar, "士", .upperBar, note: "У 土 длиннее нижняя горизонталь, у 士 длиннее верхняя."),
        KanjiContrast("人", .upper, "入", .upper, note: "У 人 выше начинается левая нисходящая черта, у 入 правая."),
        KanjiContrast("牛", .upper, "午", .upper, note: "У 牛 центральная вертикаль выступает над верхней горизонталью."),
        KanjiContrast("大", .upperRight, "犬", .upperRight, note: "У 犬 есть короткая черта справа вверху."),
        KanjiContrast("木", .lowerBar, "本", .lowerBar, note: "У 本 есть короткая горизонталь у основания."),
        KanjiContrast("王", .lowerRight, "玉", .lowerRight, note: "У 玉 есть короткая черта справа внизу."),
        KanjiContrast("白", .upper, "百", .upper, note: "У 百 вверху есть длинная горизонталь.")
    ]

    private static let byGlyph = Dictionary(uniqueKeysWithValues: pairs.flatMap { pair in
        pair.signs.map { ($0.glyph, pair) }
    })

    static func forGlyph(_ glyph: String, in catalog: Catalog) -> KanjiContrast? {
        guard let pair = byGlyph[glyph], pair.signs.allSatisfy({ catalog.kanjiByID[$0.glyph] != nil }) else {
            return nil
        }
        return pair
    }
}

struct SentenceGap {
    let prompt: String
    let source: WordEntry
}

extension WordCard {
    func sentenceGap(on page: PageID?, lesson: MinnaLessonID? = nil) -> SentenceGap? {
        guard !spelling.isEmpty else { return nil }
        for entry in entries(on: page, lesson: lesson) {
            guard let range = entry.example.range(of: spelling),
                  entry.example.range(of: spelling, range: range.upperBound..<entry.example.endIndex) == nil else {
                continue
            }
            return SentenceGap(prompt: entry.example.replacingCharacters(in: range, with: "［　］"), source: entry)
        }
        return nil
    }
}
