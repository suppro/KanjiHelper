import Foundation

struct ReadingCorrection: Equatable {
    let prefix: String
    let highlight: String
    let suffix: String
    let detail: String
}

enum ReadingAnswer {
    private static let romanCharacters = Set("abcdefghijklmnopqrstuvwxyzāēīōūâêîôû'")
    private static let punctuation = Set("~〜∼―。、，,.!?！？…「」")
    private static let cues = try! NSRegularExpression(pattern: #"\[([^\]]*)\]|\(([^)]*)\)|「([^」]*)」"#)
    private static let lengthMarks = [
        ("â", "ā"), ("ê", "ē"), ("î", "ī"), ("ô", "ō"), ("û", "ū"),
        ("aa", "ā"), ("ee", "ē"), ("ii", "ī"), ("ou", "ō"), ("oo", "ō"), ("uu", "ū")
    ]

    static func hasInput(_ text: String) -> Bool {
        !compact(text).isEmpty
    }

    static func matches(_ answer: String, expected: String) -> Bool {
        let input = compact(answer)
        guard !input.isEmpty else { return false }
        let forms = targets(expected)
        return !forms.isEmpty && (input == compact(expected) || forms.contains { equivalent(input, target: $0) })
    }

    static func supportsTyping(_ text: String) -> Bool {
        !targets(text).isEmpty
    }

    private static func equivalent(_ input: String, target: String) -> Bool {
        let expectedKana = hiragana(target)
        if hiragana(input) == expectedKana { return true }

        let romanInput = input.lowercased().replacingOccurrences(of: "’", with: "'")
        guard romanInput.allSatisfy(romanCharacters.contains),
              let romanTarget = expectedKana.applyingTransform(.toLatin, reverse: false) else { return false }
        return normalizedRomaji(romanInput) == normalizedRomaji(romanTarget)
    }

    static func correction(for answer: String, expected: String) -> ReadingCorrection? {
        guard let targetForm = targets(expected).first, !matches(answer, expected: expected),
              let entered = diagnosticKana(answer) else { return nil }
        let target = Array(hiragana(targetForm))
        let input = Array(entered)
        guard !input.isEmpty, input != target else { return nil }

        let prefixCount = zip(target, input).prefix { $0 == $1 }.count
        let suffixCount = zip(target.dropFirst(prefixCount).reversed(), input.dropFirst(prefixCount).reversed())
            .prefix { $0 == $1 }.count
        let missing = String(target[prefixCount..<(target.count - suffixCount)])
        let added = String(input[prefixCount..<(input.count - suffixCount)])
        let preceding = prefixCount > 0 ? target[prefixCount - 1] : nil
        let detail = diagnosticDetail(missing: missing, added: added, preceding: preceding)

        // Point to the neighboring kana when the error is an insertion.
        let start = missing.isEmpty ? max(0, prefixCount - 1) : prefixCount
        let end = missing.isEmpty ? start + 1 : target.count - suffixCount
        return ReadingCorrection(prefix: String(target[..<start]), highlight: String(target[start..<end]),
                                 suffix: String(target[end...]), detail: detail)
    }

    private static func diagnosticKana(_ answer: String) -> String? {
        let condensed = compact(answer)
        let roman = condensed.lowercased().replacingOccurrences(of: "’", with: "'")
        let text: String
        if !roman.isEmpty, roman.allSatisfy(romanCharacters.contains) {
            // ICU interprets a doubled n as gemination without this boundary.
            let separated = roman.replacingOccurrences(of: "nn(?=[aiueoy])", with: "n'n", options: .regularExpression)
            guard let converted = separated.applyingTransform(StringTransform("Latin-Hiragana"), reverse: false) else {
                return nil
            }
            text = hiragana(converted)
        } else {
            text = hiragana(condensed)
        }
        return text.unicodeScalars.allSatisfy { (0x3041...0x3096).contains($0.value) } ? text : nil
    }

    private static func diagnosticDetail(missing: String, added: String, preceding: Character?) -> String {
        if added.isEmpty {
            if missing == "っ" { return "Здесь пропущено маленькое っ. Оно удваивает следующий согласный." }
            if missing == "ん" { return "Здесь пропущено ん." }
            if isLongVowel(missing, after: preceding) { return "Здесь пропущен знак долгого гласного." }
        }
        if missing.isEmpty {
            if added == "っ" { return "Здесь лишнее маленькое っ." }
            if added == "ん" { return "Здесь лишнее ん." }
            if isLongVowel(added, after: preceding) { return "В этом месте гласный короткий." }
        }
        let smallKana = ["ゃ": "や", "ゅ": "ゆ", "ょ": "よ", "っ": "つ"]
        if smallKana[missing] == added { return "Здесь используется маленькое \(missing)." }
        if smallKana[added] == missing { return "Здесь используется обычное \(missing)." }
        return "Проверьте выделенный фрагмент чтения."
    }

    private static func isLongVowel(_ kana: String, after preceding: Character?) -> Bool {
        guard let preceding, let vowel = String(preceding).applyingTransform(.toLatin, reverse: false)?.last else {
            return false
        }
        switch vowel {
        case "a": return kana == "あ"
        case "i": return kana == "い"
        case "u": return kana == "う"
        case "e": return kana == "え" || kana == "い"
        case "o": return kana == "お" || kana == "う"
        default: return false
        }
    }

    private static func compact(_ text: String) -> String {
        // Workbook punctuation and affix marks are not read aloud.
        text.precomposedStringWithCompatibilityMapping
            .filter { !$0.isWhitespace && !punctuation.contains($0) }
    }

    private static func targets(_ text: String) -> [String] {
        let source = text.precomposedStringWithCompatibilityMapping
        let alternatives = source.split(separator: "/")
        var results: [String] = []
        for alternative in alternatives {
            let branch = String(alternative)
            let matches = cues.matches(in: branch, range: NSRange(branch.startIndex..., in: branch))
            if matches.isEmpty {
                results.append(compact(branch))
                continue
            }

            var variants = [""]
            var cursor = branch.startIndex
            for match in matches {
                guard let range = Range(match.range, in: branch),
                      let cueRange = (1..<match.numberOfRanges).compactMap({
                          Range(match.range(at: $0), in: branch)
                      }).first else { continue }
                let before = String(branch[cursor..<range.lowerBound])
                variants = variants.map { $0 + before }
                let cue = String(branch[cueRange])
                let affixed = cue.contains { "~〜∼―".contains($0) }
                if affixed && range.upperBound == branch.endIndex &&
                    branch.trimmingCharacters(in: .whitespaces).first.map({ "~〜∼―".contains($0) }) == true {
                    results.append(compact(cue))
                } else if !affixed {
                    variants = Array((variants + variants.map { $0 + cue }).prefix(16))
                }
                cursor = range.upperBound
            }
            results += variants.map { compact($0 + branch[cursor...]) }
        }
        return results.nonemptyUnique.filter { value in
            hiragana(value).unicodeScalars.allSatisfy { (0x3041...0x3096).contains($0.value) || $0.value == 0x30fc }
        }
    }

    private static func hiragana(_ text: String) -> String {
        text.applyingTransform(.hiraganaToKatakana, reverse: true) ?? text
    }

    private static func normalizedRomaji(_ text: String) -> String {
        // Keep the separator before a vowel or y so ん retains its boundary.
        let conventional = text
            .replacingOccurrences(of: "n'n", with: "nn")
            .replacingOccurrences(of: "dji", with: "ji")
            .replacingOccurrences(of: "dzu", with: "zu")
            .replacingOccurrences(of: "m(?=[bmp])", with: "n", options: .regularExpression)

        // A macron and a fully written long vowel express the same reading.
        return lengthMarks.reduce(conventional) { result, mark in
            result.replacingOccurrences(of: mark.0, with: mark.1)
        }
    }
}
