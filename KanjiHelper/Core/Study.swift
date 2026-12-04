import Foundation
import Observation

enum Skill: String, Codable, Identifiable {
    case meaning
    case recognition
    case similarKanji
    case reading
    case recall
    case typedReading
    case sentence
    case legacyWriting = "writing"

    static let kanji: [Self] = [.meaning, .recognition, .similarKanji]
    static let wordSkills: [Self] = [.reading, .recall, .typedReading, .sentence]

    var id: String { rawValue }
    var isKanjiQuiz: Bool { Self.kanji.contains(self) }

    var title: String {
        switch self {
        case .meaning: "Значение по кандзи"
        case .recognition: "Кандзи по значению"
        case .similarKanji: "Похожие кандзи"
        case .reading: "Чтение и перевод слова"
        case .recall: "Слово по переводу"
        case .typedReading: "Ввод чтения"
        case .sentence: "Слова в предложениях"
        case .legacyWriting: "Письмо"
        }
    }
}

struct ReviewKey: Codable, Hashable, Identifiable {
    let skill: Skill
    let cardID: String

    var id: Self { self }
    var card: LearningCard { skill.isKanjiQuiz || skill == .legacyWriting ? .kanji(cardID) : .word(cardID) }
}

enum LearningCard: Hashable {
    case kanji(String)
    case word(String)
}

struct KnownCards: Codable {
    var kanji: Set<String> = []
    var words: Set<String> = []

    func contains(_ card: LearningCard) -> Bool {
        switch card {
        case let .kanji(id): kanji.contains(id)
        case let .word(id): words.contains(id)
        }
    }

    mutating func set(_ card: LearningCard, known: Bool) {
        switch card {
        case let .kanji(id):
            if known { kanji.insert(id) } else { kanji.remove(id) }
        case let .word(id):
            if known { words.insert(id) } else { words.remove(id) }
        }
    }
}

enum Grade: String, Codable {
    case remembered
    case assisted
    case again

    var title: String {
        switch self {
        case .remembered: "Верно"
        case .assisted: "С подсказкой"
        case .again: "Нужно повторить"
        }
    }
}

struct ReviewRecord: Codable {
    let firstReviewed: Date
    var due: Date
    var interval: TimeInterval = 0
    var lastGrade: Grade?
    var remembered = 0
    var assisted = 0
    var mistakes = 0
    var streak = 0

    var isDifficult: Bool { lastGrade == .again || lastGrade == .assisted }
    var lastReviewed: Date { due.addingTimeInterval(-interval) }

    mutating func apply(_ grade: Grade, at now: Date) {
        let day: TimeInterval = 86_400
        switch grade {
        case .remembered:
            remembered += 1
            streak += 1
            interval = max(day, min(180 * day, interval * 2.2))
        case .assisted:
            assisted += 1
            streak = 0
            interval = interval == 0 ? 14_400 : max(300, min(14_400, interval * 0.5))
        case .again:
            mistakes += 1
            streak = 0
            interval = interval == 0 ? 600 : max(120, min(600, interval * 0.35))
        }
        due = now.addingTimeInterval(interval)
        lastGrade = grade
    }
}

struct StudyTask: Codable, Equatable {
    let key: ReviewKey
    var contextWord: String?
    var page: PageID?
    var lesson: MinnaLessonID?

    var label: String? { lesson?.label ?? page?.label }
}

enum SessionSource: Codable, Equatable {
    case daily(JLPT)
    case extra(JLPT)
    case page(PageID)
    case minna(MinnaLessonID)
    case practice
    case difficult

    var title: String {
        switch self {
        case let .daily(level): "Занятие \(level.rawValue)"
        case let .extra(level): "Дополнительный раунд \(level.rawValue)"
        case let .page(page): page.label
        case let .minna(lesson): lesson.label
        case .practice: "Тренировка"
        case .difficult: "Трудные карточки"
        }
    }
}

struct Session: Codable {
    let source: SessionSource
    var tasks: [StudyTask]
    var index = 0
    var question: QuizQuestion?
    var selectedChoice: Int?
    var readingInput: String?
    var result: Grade?
    var remembered = 0
    var assisted = 0
    var repeatCount = 0

    var current: StudyTask? { tasks.indices.contains(index) ? tasks[index] : nil }
    var complete: Bool { current == nil }

    mutating func advance() {
        index += 1
        resetDraft()
    }

    mutating func resetDraft() {
        question = nil
        selectedChoice = nil
        readingInput = nil
        result = nil
    }

    mutating func enqueueRetry(_ task: StudyTask) {
        guard tasks.filter({ $0.key == task.key }).count < 3,
              !tasks.dropFirst(index + 1).contains(where: { $0.key == task.key }) else { return }
        tasks.insert(task, at: min(tasks.count, index + 4))
    }
}

struct LearnerState: Codable {
    var level: JLPT = .n5
    var reviews: [ReviewKey: ReviewRecord] = [:]
    var dailyIntroductions: [String: Date] = [:]
    var session: Session?
    var log: StudyLog?
    var knownCards: KnownCards?

    var practicedKanji: Set<String> {
        Set(reviews.keys.filter { $0.skill.isKanjiQuiz }.map(\.cardID))
    }

    func isKnown(_ card: LearningCard) -> Bool { knownCards?.contains(card) ?? false }
}

struct DailyPlan {
    let tasks: [StudyTask]
    let dueCount: Int
    let newKanji: Int
    let newWords: Int
}

struct TodayPlan {
    let tasks: [StudyTask]
    let source: SessionSource
    let daily: DailyPlan?
    let dailyCompleted: Bool
}

struct StudyPlanner {
    let catalog: Catalog
    let state: LearnerState

    func daily(at date: Date, calendar: Calendar = .current) -> DailyPlan {
        let practiced = state.practicedKanji
        let introducedToday = state.dailyIntroductions.filter { glyph, introduced in
            practiced.contains(glyph) && calendar.isDate(introduced, inSameDayAs: date)
        }.count
        return plan(for: levelTasks(state.level), at: date, limit: 16, newLimit: max(0, 3 - introducedToday))
    }

    func today(at date: Date, calendar: Calendar = .current) -> TodayPlan {
        let level = state.level
        let finishedToday = state.log?.completedPlans[level].map { calendar.isDate($0, inSameDayAs: date) } ?? false
        if !finishedToday {
            let daily = daily(at: date, calendar: calendar)
            if !daily.tasks.isEmpty {
                return TodayPlan(tasks: daily.tasks, source: .daily(level), daily: daily, dailyCompleted: false)
            }
        }
        return TodayPlan(tasks: extraRound(for: level, at: date), source: .extra(level),
                         daily: nil, dailyCompleted: finishedToday)
    }

    func extraRound(for level: JLPT, at date: Date) -> [StudyTask] {
        let pool = levelTasks(level)
        let limit = 10
        let planned = plan(for: pool, at: date, limit: limit, newLimit: 2).tasks
        guard planned.count < limit else { return planned }
        let used = Set(planned.map(\.key))
        let remaining = pool.all.enumerated().filter { !used.contains($0.element.key) }.sorted { lhs, rhs in
            let left = state.reviews[lhs.element.key]?.lastReviewed ?? .distantPast
            let right = state.reviews[rhs.element.key]?.lastReviewed ?? .distantPast
            return left == right ? lhs.offset < rhs.offset : left < right
        }.map(\.element)
        return planned + remaining.prefix(limit - planned.count)
    }

    func focusedRound(_ skill: Skill, for level: JLPT, at date: Date) -> [StudyTask] {
        let pool = skill.isKanjiQuiz ? catalog.pages(in: level).flatMap { page in
            page.kanji.flatMap { kanjiTasks($0, page: page.id) }
        }.uniqueByKey : levelTasks(level).all
        let candidates = pool.enumerated().filter { $0.element.key.skill == skill }
        let ordered = candidates.sorted { lhs, rhs in
            let left = state.reviews[lhs.element.key]?.due ?? date
            let right = state.reviews[rhs.element.key]?.due ?? date
            return left == right ? lhs.offset < rhs.offset : left < right
        }
        return ordered.prefix(10).map(\.element)
    }

    func minnaRound(_ lesson: MinnaLesson, at date: Date, skill: Skill? = nil) -> [StudyTask] {
        let tasks = lesson.words.flatMap { wordTasks($0, lesson: lesson.id) }.filter { skill == nil || $0.key.skill == skill }
        let byDate = tasks.enumerated().sorted { lhs, rhs in
            let left = state.reviews[lhs.element.key]?.due ?? date
            let right = state.reviews[rhs.element.key]?.due ?? date
            return left == right ? lhs.offset < rhs.offset : left < right
        }
        return groupedWordTasks(byDate.prefix(16).map(\.element))
    }

    private struct LevelTasks {
        let primary: [StudyTask]
        let all: [StudyTask]
        let words: [StudyTask]
        let minnaWords: [StudyTask]
    }

    private func levelTasks(_ level: JLPT) -> LevelTasks {
        let pages = catalog.pages(in: level)
        let primary = pages.flatMap { page in page.primaryKanji.flatMap { kanjiTasks($0, page: page.id) } }.uniqueByKey
        let allKanji = pages.flatMap { page in page.kanji.flatMap { kanjiTasks($0, page: page.id) } }
        let words = pages.flatMap { page in page.words.flatMap { wordTasks($0, page: page.id) } }.uniqueByKey
        let minnaWords = catalog.minnaLessons(in: level).flatMap { lesson in
            lesson.words.flatMap { wordTasks($0, lesson: lesson.id) }
        }.uniqueByKey
        return LevelTasks(primary: primary, all: (primary + allKanji + words + minnaWords).uniqueByKey,
                          words: words, minnaWords: minnaWords)
    }

    private func plan(for pool: LevelTasks, at date: Date, limit: Int, newLimit: Int) -> DailyPlan {
        let due = pool.all.enumerated().compactMap { index, task -> (Date, Int, StudyTask)? in
            guard let review = state.reviews[task.key], review.due <= date else { return nil }
            return (review.due, index, task)
        }.sorted { lhs, rhs in
            lhs.0 == rhs.0 ? lhs.1 < rhs.1 : lhs.0 < rhs.0
        }.map { $0.2 }

        let practiced = state.practicedKanji
        let remaining = max(0, limit - due.count)
        let newMeanings = Array(pool.primary.filter { $0.key.skill == .meaning && !practiced.contains($0.key.cardID) }
            .prefix(min(newLimit, remaining)))
        let newGlyphs = Set(newMeanings.map(\.key.cardID))
        let availableGlyphs = practiced.union(newGlyphs).union(state.knownCards?.kanji ?? [])

        let otherKanji = pool.primary.filter {
            state.reviews[$0.key] == nil && availableGlyphs.contains($0.key.cardID)
        }
        let coreKanji = otherKanji.filter { $0.key.skill != .similarKanji }
        let comparison = otherKanji.filter { $0.key.skill == .similarKanji }.prefix(1)
        let kanji = Array((newMeanings + coreKanji + comparison).uniqueByKey.prefix(remaining))

        let eligibleWords = pool.words.filter { task in
            guard state.reviews[task.key] == nil, let word = catalog.wordsByID[task.key.cardID] else { return false }
            return !availableGlyphs.isDisjoint(with: word.linkedKanji)
        }
        let prioritized = eligibleWords.filter {
            guard let word = catalog.wordsByID[$0.key.cardID] else { return false }
            return !newGlyphs.isDisjoint(with: word.linkedKanji)
        }
        let original = (prioritized + eligibleWords).uniqueByKey
        let minna = pool.minnaWords.filter { state.reviews[$0.key] == nil }
        let vocabulary = mixedVocabulary(original, minna, limit: remaining - kanji.count)
        let introducedWords = Set(vocabulary.map(\.key.cardID)).filter { id in
            !Skill.wordSkills.contains { state.reviews[ReviewKey(skill: $0, cardID: id)] != nil }
        }

        return DailyPlan(
            tasks: Array(due.prefix(limit)) + kanji + groupedWordTasks(vocabulary),
            dueCount: due.count,
            newKanji: newGlyphs.count,
            newWords: introducedWords.count
        )
    }

    func pageTasks(_ page: TextbookPage, includeKanji: Bool, includeWords: Bool) -> [StudyTask] {
        let kanji = includeKanji ? page.kanji.flatMap { kanjiTasks($0, page: page.id) } : []
        let words = includeWords ? page.words.flatMap { wordTasks($0, page: page.id) } : []
        return (kanji.filter { $0.key.skill == .meaning } + words.filter { $0.key.skill == .reading }
            + kanji.filter { $0.key.skill == .recognition } + words.filter { $0.key.skill == .recall }
            + kanji.filter { $0.key.skill == .similarKanji } + words.filter { $0.key.skill == .typedReading }
            + words.filter { $0.key.skill == .sentence })
            .uniqueByKey
    }

    func kanjiTasks(_ card: KanjiCard, page: PageID? = nil) -> [StudyTask] {
        guard !state.isKnown(.kanji(card.id)), !card.meanings.isEmpty else { return [] }
        let skills: [Skill] = KanjiContrast.forGlyph(card.glyph, in: catalog) == nil
            ? [.meaning, .recognition] : Skill.kanji
        return skills.map {
            StudyTask(key: ReviewKey(skill: $0, cardID: card.id), page: page)
        }
    }

    func contextTask(_ word: WordCard, glyph: String, page: PageID?, lesson: MinnaLessonID? = nil) -> StudyTask? {
        guard word.linkedKanji.contains(glyph), word.masked(with: glyph) != nil,
              !word.reading.isEmpty || !word.translations.isEmpty,
              let card = catalog.kanjiByID[glyph],
              var task = kanjiTasks(card, page: page ?? word.pages.first)
                .first(where: { $0.key.skill == .recognition }) else { return nil }
        task.contextWord = word.id
        task.lesson = lesson
        return task
    }

    func wordTasks(_ word: WordCard, page: PageID? = nil, lesson: MinnaLessonID? = nil) -> [StudyTask] {
        guard !state.isKnown(.word(word.id)) else { return [] }
        let hasReading = !word.reading.isEmpty
        let hasTranslation = !word.translations.isEmpty
        return Skill.wordSkills.filter { skill in
            switch skill {
            case .reading: hasReading || hasTranslation
            case .recall: hasTranslation
            case .typedReading: catalog.typableWords.contains(word.id)
            case .sentence: catalog.sentenceWords.contains(word.id)
            default: false
            }
        }.map { StudyTask(key: ReviewKey(skill: $0, cardID: word.id), page: page, lesson: lesson) }
    }

    func canRun(_ task: StudyTask) -> Bool {
        guard !state.isKnown(task.key.card) else { return false }
        switch task.key.skill {
        case .meaning, .recognition:
            return catalog.kanjiByID[task.key.cardID]?.meanings.isEmpty == false
        case .similarKanji:
            return catalog.kanjiByID[task.key.cardID]?.meanings.isEmpty == false &&
                KanjiContrast.forGlyph(task.key.cardID, in: catalog) != nil
        case .reading, .recall, .typedReading, .sentence:
            return catalog.wordsByID[task.key.cardID].map {
                wordTasks($0, page: task.page, lesson: task.lesson).contains { $0.key.skill == task.key.skill }
            } ?? false
        case .legacyWriting:
            return false
        }
    }

    func difficult(_ skill: Skill) -> [StudyTask] {
        state.reviews.filter { $0.key.skill == skill && $0.value.isDifficult }
            .sorted { lhs, rhs in
                if lhs.value.due == rhs.value.due { return lhs.key.cardID < rhs.key.cardID }
                return lhs.value.due < rhs.value.due
            }
            .map { StudyTask(key: $0.key) }
            .filter(canRun)
    }

    private func groupedWordTasks(_ tasks: [StudyTask]) -> [StudyTask] {
        Skill.wordSkills.flatMap { skill in tasks.filter { $0.key.skill == skill } }
    }

    private func mixedVocabulary(_ original: [StudyTask], _ minna: [StudyTask], limit: Int) -> [StudyTask] {
        var result: [StudyTask] = []
        var seen = Set<ReviewKey>()
        for index in 0..<max(original.count, minna.count) {
            for group in [original, minna] where group.indices.contains(index) {
                if result.count == limit { return result }
                let task = group[index]
                if seen.insert(task.key).inserted { result.append(task) }
            }
        }
        return result
    }
}

private extension Array where Element == StudyTask {
    var uniqueByKey: [StudyTask] {
        var keys = Set<ReviewKey>()
        return filter { keys.insert($0.key).inserted }
    }
}

@Observable
final class StudyStore {
    let catalog: Catalog
    private let url: URL
    private(set) var state: LearnerState
    var saveError: String?

    var session: Session? { state.session }
    var planner: StudyPlanner { StudyPlanner(catalog: catalog, state: state) }

    init(catalog: Catalog, url: URL) throws {
        self.catalog = catalog
        self.url = url
        if FileManager.default.fileExists(atPath: url.path) {
            state = try JSONDecoder().decode(LearnerState.self, from: Data(contentsOf: url))
        } else {
            state = LearnerState()
        }

        if var saved = state.session, !saved.complete {
            let oldTasks = saved.tasks
            let oldQuestion = saved.question
            let available = saved.tasks.dropFirst(saved.index).filter(planner.canRun)
            if available.first != saved.current { saved.resetDraft() }
            saved.tasks = Array(saved.tasks.prefix(saved.index)) + available
            prepareQuestion(in: &saved)
            state.session = saved.complete ? nil : saved
            if saved.tasks != oldTasks || saved.question != oldQuestion {
                save()
            }
        }
    }

    func setLevel(_ level: JLPT) {
        state.level = level
        save()
    }

    func setKnown(_ card: LearningCard, known: Bool, at now: Date = Date()) {
        guard state.isKnown(card) != known else { return }
        var marks = state.knownCards ?? KnownCards()
        marks.set(card, known: known)
        state.knownCards = marks

        if known, var active = session, !active.complete {
            let previous = active.current
            let remaining = active.tasks.dropFirst(active.index).filter { $0.key.card != card }
            active.tasks = Array(active.tasks.prefix(active.index)) + remaining
            if active.current != previous { active.resetDraft() }
            prepareQuestion(in: &active)
            finishDailyIfComplete(active, at: now)
            state.session = active
        }
        save()
    }

    func start(_ tasks: [StudyTask], source: SessionSource) {
        guard session == nil || session?.complete == true else { return }
        var newSession = Session(source: source, tasks: tasks.filter(planner.canRun))
        prepareQuestion(in: &newSession)
        guard !newSession.complete else { return }
        state.session = newSession
        save()
    }

    func answer(_ choice: Int?, at now: Date = Date()) {
        guard let question = session?.question else { return }
        if let choice {
            guard question.choices.indices.contains(choice), let correctIndex = question.correctIndex else { return }
            record(choice == correctIndex ? .remembered : .again, choice: choice, at: now)
        } else {
            record(.again, choice: nil, at: now)
        }
    }

    func enterReading(_ text: String) {
        guard let session, session.result == nil, session.question?.expectedReading != nil,
              text != (session.readingInput ?? "") else { return }
        state.session?.readingInput = text
        save()
    }

    func checkReading(at now: Date = Date()) {
        guard let session, let expected = session.question?.expectedReading,
              let input = session.readingInput, ReadingAnswer.hasInput(input) else { return }
        let correct = ReadingAnswer.matches(input, expected: expected)
        record(correct ? .remembered : .again, choice: nil, reading: input, at: now)
    }

    private func record(_ grade: Grade, choice: Int?, reading: String? = nil, at now: Date) {
        guard var current = session, current.result == nil, let task = current.current,
              current.question != nil else { return }
        if task.key.skill.isKanjiQuiz, case .daily = current.source,
           !state.practicedKanji.contains(task.key.cardID) {
            state.dailyIntroductions[task.key.cardID] = now
        }
        var review = state.reviews[task.key] ?? ReviewRecord(firstReviewed: now, due: now)
        review.apply(grade, at: now)
        state.reviews[task.key] = review
        var log = state.log ?? StudyLog()
        log.record(grade, at: now)
        state.log = log

        current.selectedChoice = choice
        current.readingInput = reading
        current.result = grade
        if grade == .remembered {
            current.remembered += 1
        } else {
            current.repeatCount += 1
            current.enqueueRetry(task)
        }
        state.session = current
        save()
    }

    func advance(at now: Date = Date()) {
        guard var current = session, current.result != nil else { return }
        current.advance()
        prepareQuestion(in: &current)
        finishDailyIfComplete(current, at: now)
        state.session = current
        save()
    }

    private func finishDailyIfComplete(_ session: Session, at now: Date) {
        guard session.complete, case let .daily(level) = session.source else { return }
        var log = state.log ?? StudyLog()
        log.completedPlans[level] = now
        state.log = log
    }

    func end() {
        state.session = nil
        save()
    }

    func save() {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(state)
            try data.write(to: url, options: .atomic)
            saveError = nil
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func prepareQuestion(in session: inout Session) {
        let builder = QuizBuilder(catalog: catalog)
        while session.question == nil, let task = session.current {
            if let question = builder.question(for: task) {
                session.question = question
            } else {
                session.tasks.remove(at: session.index)
                session.resetDraft()
            }
        }
    }
}
