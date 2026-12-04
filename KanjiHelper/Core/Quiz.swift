import Foundation

struct QuizText: Codable, Equatable {
    let title: String
    var subtitle = ""
    var japanese = false
}

struct QuizQuestion: Codable, Equatable {
    let instruction: String
    let prompt: QuizText
    let choices: [QuizText]
    let correctIndex: Int?
    let explanation: QuizText
    var example: String?
    var glyphChoices = false
    var expectedReading: String?
    var comparison: KanjiContrast?
    var exampleTranslation: String?
    var exampleSource: String?

    var studyExample: WordExample? {
        example.map { WordExample(japanese: $0, translation: exampleTranslation ?? "",
                                  source: exampleSource ?? "") }
    }
}

struct QuizBuilder {
    let catalog: Catalog

    func question(for task: StudyTask) -> QuizQuestion? {
        switch task.key.skill {
        case .meaning, .recognition: return kanjiQuestion(task)
        case .similarKanji: return comparisonQuestion(task)
        case .reading, .recall, .typedReading: return wordQuestion(task)
        case .sentence: return sentenceQuestion(task)
        case .legacyWriting: return nil
        }
    }

    private func comparisonQuestion(_ task: StudyTask) -> QuizQuestion? {
        guard let card = catalog.kanjiByID[task.key.cardID],
              let pair = KanjiContrast.forGlyph(card.glyph, in: catalog) else { return nil }
        let meaning = kanjiMeaning(card, on: task.page)
        guard !meaning.isEmpty else { return nil }
        let options = pair.signs.map { QuizText(title: $0.glyph, japanese: true) }.shuffled()
        guard let index = options.firstIndex(where: { $0.title == card.glyph }) else { return nil }
        return QuizQuestion(
            instruction: "Различите похожие кандзи", prompt: QuizText(title: meaning),
            choices: options, correctIndex: index, explanation: QuizText(title: card.glyph, subtitle: meaning, japanese: true),
            glyphChoices: true, comparison: pair
        )
    }

    private func kanjiQuestion(_ task: StudyTask) -> QuizQuestion? {
        guard let card = catalog.kanjiByID[task.key.cardID] else { return nil }
        let meaning = kanjiMeaning(card, on: task.page)
        guard !meaning.isEmpty else { return nil }
        let chooseGlyph = task.key.skill == .recognition
        let local = task.page.flatMap(catalog.page)
        let level = task.page?.level ?? card.pages.first?.level ?? card.entries.first?.level
        let contextualWord = chooseGlyph ? task.contextWord.flatMap { catalog.wordsByID[$0] } : nil
        let masked = contextualWord?.masked(with: card.glyph)
        let gloss = contextualWord.map { wordTranslation($0, for: task) } ?? ""
        let context = [contextualWord?.reading ?? "", gloss].nonemptyUnique.joined(separator: " · ")
        let inWord = masked != nil && !context.isEmpty

        let prompt: QuizText
        let instruction: String
        if inWord, let masked {
            prompt = QuizText(title: masked, subtitle: context, japanese: true)
            instruction = "Выберите пропущенный кандзи"
        } else if chooseGlyph {
            prompt = QuizText(title: meaning)
            instruction = "Выберите кандзи по значению"
        } else {
            prompt = QuizText(title: card.glyph, japanese: true)
            instruction = "Что значит этот кандзи?"
        }

        let correct = chooseGlyph ? QuizText(title: card.glyph, japanese: true) : QuizText(title: meaning)
        let terms = answerTerms(card.meanings)
        let neighbors = catalog.kanji.filter { $0.entries.contains { $0.level == level } }
        let answerSet = choices(correct, from: [local?.kanji ?? [], neighbors, catalog.kanji]) { candidate in
            guard candidate.id != card.id,
                  answerTerms(candidate.meanings).isDisjoint(with: terms) else { return nil }
            if chooseGlyph {
                return QuizText(title: candidate.glyph, japanese: true)
            }
            let label = kanjiMeaning(candidate, on: task.page)
            return label.isEmpty ? nil : QuizText(title: label)
        }
        guard let (choices, correctIndex) = answerSet else { return nil }
        let readings = card.readings.joined(separator: " · ")
        let displayedWord = inWord ? contextualWord?.spelling : nil
        let detail = [displayedWord ?? "", meaning, readings].nonemptyUnique.joined(separator: "\n")
        let example = inWord ? contextualWord?.entries(on: task.page, lesson: task.lesson)
            .compactMap(\.studyExample).first : nil
        return QuizQuestion(instruction: instruction, prompt: prompt, choices: choices, correctIndex: correctIndex,
                            explanation: QuizText(title: card.glyph, subtitle: detail, japanese: true),
                            example: example?.japanese, glyphChoices: chooseGlyph,
                            exampleTranslation: example?.translation, exampleSource: example?.source)
    }

    private func wordQuestion(_ task: StudyTask) -> QuizQuestion? {
        guard let word = catalog.wordsByID[task.key.cardID] else { return nil }
        let translation = wordTranslation(word, for: task)
        let isHomograph = (catalog.wordsBySpelling[word.spelling]?.count ?? 0) > 1
        let detail = [word.reading == word.spelling ? "" : word.reading, translation].nonemptyUnique.joined(separator: " · ")
        let example = word.entries(on: task.page, lesson: task.lesson).compactMap(\.studyExample).first
        let explanation = QuizText(title: word.spelling, subtitle: detail, japanese: true)

        if task.key.skill == .typedReading {
            guard catalog.typableWords.contains(word.id) else { return nil }
            return QuizQuestion(
                instruction: "Введите чтение слова",
                prompt: QuizText(title: word.spelling, subtitle: isHomograph ? translation : "", japanese: true),
                choices: [], correctIndex: nil,
                explanation: QuizText(title: word.reading,
                                      subtitle: [word.spelling, translation].nonemptyUnique.joined(separator: " · "),
                                      japanese: true),
                example: example?.japanese,
                expectedReading: word.reading,
                exampleTranslation: example?.translation, exampleSource: example?.source
            )
        }

        let recall = task.key.skill == .recall
        guard recall ? !translation.isEmpty : (!translation.isEmpty || !word.reading.isEmpty) else { return nil }
        let translationOnly = !translation.isEmpty && (word.reading.isEmpty || word.spelling == word.reading)
        let local = localWords(for: task)
        let level = task.lesson?.level ?? task.page?.level ?? word.entries.first?.level
        let neighbors = catalog.words.filter { $0.entries.contains { $0.level == level } }
        let prompt = recall ? QuizText(title: translation)
            : QuizText(title: word.spelling, subtitle: isHomograph ? word.reading : "", japanese: true)

        func option(_ candidate: WordCard, _ gloss: String) -> QuizText {
            if recall {
                return QuizText(title: candidate.spelling,
                                subtitle: candidate.reading == candidate.spelling ? "" : candidate.reading,
                                japanese: true)
            }
            if translationOnly { return QuizText(title: gloss) }
            return QuizText(title: candidate.reading, subtitle: translation.isEmpty ? "" : gloss, japanese: true)
        }

        let terms = answerTerms(word.translations)
        let correct = option(word, translation)
        let answerSet = choices(correct, from: [local, neighbors, catalog.words]) { candidate in
            let gloss = wordTranslation(candidate, for: task)
            guard candidate.spelling != word.spelling else { return nil }
            if !recall && !translationOnly && candidate.reading.isEmpty { return nil }
            if !recall && !translation.isEmpty && gloss.isEmpty { return nil }
            if !terms.isEmpty && (recall || !translation.isEmpty)
                && !answerTerms(candidate.translations).isDisjoint(with: terms) { return nil }
            return option(candidate, gloss)
        }
        guard let (choices, correctIndex) = answerSet else { return nil }
        let instruction = recall ? "Выберите японское слово"
            : translationOnly ? "Выберите перевод" : translation.isEmpty ? "Выберите чтение" : "Выберите чтение и перевод"
        return QuizQuestion(instruction: instruction, prompt: prompt, choices: choices, correctIndex: correctIndex,
                            explanation: explanation, example: example?.japanese,
                            exampleTranslation: example?.translation, exampleSource: example?.source)
    }

    private func sentenceQuestion(_ task: StudyTask) -> QuizQuestion? {
        guard let word = catalog.wordsByID[task.key.cardID],
              let gap = word.sentenceGap(on: task.page, lesson: task.lesson) else { return nil }
        let translation = gap.source.translation.isEmpty ? wordTranslation(word, for: task) : gap.source.translation
        let local = localWords(for: task)
        let neighbors = catalog.words.filter { $0.entries.contains { $0.level == gap.source.level } }
        let terms = answerTerms(word.translations)
        let correct = QuizText(title: word.spelling, japanese: true)
        let answerSet = choices(correct, from: [local, neighbors, catalog.words]) { candidate in
            guard candidate.spelling != word.spelling,
                  answerTerms(candidate.translations).isDisjoint(with: terms) else { return nil }
            return QuizText(title: candidate.spelling, japanese: true)
        }
        guard let (options, index) = answerSet else { return nil }
        return QuizQuestion(
            instruction: "Выберите слово для пропуска",
            prompt: QuizText(title: gap.prompt, subtitle: translation, japanese: true),
            choices: options, correctIndex: index,
            explanation: QuizText(title: word.spelling,
                                  subtitle: [word.reading, translation].nonemptyUnique.joined(separator: " · "),
                                  japanese: true),
            example: gap.source.example,
            exampleTranslation: gap.source.exampleTranslation, exampleSource: gap.source.exampleSource
        )
    }

    private func choices<Card>(_ correct: QuizText, from groups: [[Card]],
                               option: (Card) -> QuizText?) -> ([QuizText], Int)? {
        var available = [correct]
        var seen: Set<String> = [choiceKey(correct)]
        for group in groups {
            for candidate in group.shuffled() {
                guard let choice = option(candidate), !choice.title.isEmpty,
                      seen.insert(choiceKey(choice)).inserted else { continue }
                available.append(choice)
                if available.count == 4 { break }
            }
            if available.count == 4 { break }
        }
        guard available.count > 1 else { return nil }
        let shuffled = available.shuffled()
        guard let position = shuffled.firstIndex(of: correct) else { return nil }
        return (shuffled, position)
    }

    private func choiceKey(_ option: QuizText) -> String {
        normalized(option.title) + "\u{1F}" + normalized(option.subtitle)
    }

    private func kanjiMeaning(_ card: KanjiCard, on page: PageID?) -> String {
        let local = card.entries.filter { $0.pages.contains { $0 == page } }.map(\.meaning).nonemptyUnique
        let level = card.entries.filter { $0.level == page?.level }.map(\.meaning).nonemptyUnique
        return local.first ?? level.first ?? card.meanings.first ?? ""
    }

    private func localWords(for task: StudyTask) -> [WordCard] {
        if let lesson = task.lesson { return catalog.minnaLesson(lesson)?.words ?? [] }
        return task.page.flatMap(catalog.page)?.words ?? []
    }

    private func wordTranslation(_ word: WordCard, for task: StudyTask) -> String {
        word.entries(on: task.page, lesson: task.lesson).map(\.translation).nonemptyUnique.first ?? ""
    }

    private func answerTerms(_ values: [String]) -> Set<String> {
        let separators = CharacterSet(charactersIn: ",;、/·")
        return Set(values.flatMap { $0.components(separatedBy: separators) }.map(normalized).nonemptyUnique)
    }

    private func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "ru"))
    }
}
