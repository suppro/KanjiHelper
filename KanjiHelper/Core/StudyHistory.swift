import Foundation

struct DayActivity: Codable {
    var correct = 0
    var needsReview = 0

    var total: Int { correct + needsReview }
}

struct StudyLog: Codable {
    var completedPlans: [JLPT: Date] = [:]
    var activity: [Date: DayActivity] = [:]

    mutating func record(_ grade: Grade, at date: Date, calendar: Calendar = .current) {
        let day = calendar.startOfDay(for: date)
        if grade == .remembered {
            activity[day, default: DayActivity()].correct += 1
        } else {
            activity[day, default: DayActivity()].needsReview += 1
        }
    }
}

struct ActivityDay: Identifiable {
    let date: Date
    let activity: DayActivity

    var id: Date { date }
}

struct CardCoverage {
    let total: Int
    let practiced: Int
    let established: Int
    let known: Int

    var mastered: Int { established + known }
    var learning: Int { practiced - established }
    var stage: CoverageStage {
        if total > 0 && mastered == total { return .mastered }
        return mastered + learning > 0 ? .learning : .new
    }
}

enum CoverageStage: String, CaseIterable, Identifiable {
    case new
    case learning
    case mastered

    var id: Self { self }

    var title: String {
        switch self {
        case .new: "Новые"
        case .learning: "В работе"
        case .mastered: "Освоены"
        }
    }
}

enum CardStatus: String, CaseIterable, Identifiable {
    case new
    case learning
    case established
    case known

    var id: Self { self }
    var isMastered: Bool { self == .established || self == .known }

    var title: String {
        switch self {
        case .new: "Новые"
        case .learning: "В работе"
        case .established: "Закреплены"
        case .known: "Уже знаю"
        }
    }
}

struct StudyProgress {
    let catalog: Catalog
    let state: LearnerState

    func week(ending date: Date, calendar: Calendar = .current) -> [ActivityDay] {
        let today = calendar.startOfDay(for: date)
        return (-6...0).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { return nil }
            return ActivityDay(date: day, activity: state.log?.activity[day] ?? DayActivity())
        }
    }

    var kanji: CardCoverage {
        coverage(kanji: catalog.kanji)
    }

    var words: CardCoverage {
        coverage(words: catalog.words)
    }

    func coverage(kanji: [KanjiCard] = [], words: [WordCard] = []) -> CardCoverage {
        let kanjiStatuses = kanji.map(\.id).unique.compactMap { catalog.kanjiByID[$0] }.map(kanjiStatus)
        let wordStatuses = words.map(\.id).unique.compactMap { catalog.wordsByID[$0] }.map(wordStatus)
        return summarize(kanjiStatuses + wordStatuses)
    }

    func kanjiStatus(_ card: KanjiCard) -> CardStatus {
        status(.kanji(card.id), id: card.id, skills: Skill.kanji, core: [.meaning, .recognition])
    }

    func wordStatus(_ word: WordCard) -> CardStatus {
        let required: [Skill] = word.translations.isEmpty ? [.reading] : [.reading, .recall]
        return status(.word(word.id), id: word.id, skills: Skill.wordSkills, core: required)
    }

    private func status(_ card: LearningCard, id: String, skills: [Skill], core: [Skill]) -> CardStatus {
        if state.isKnown(card) { return .known }
        if core.allSatisfy({ (state.reviews[ReviewKey(skill: $0, cardID: id)]?.streak ?? 0) >= 2 }) {
            return .established
        }
        return skills.contains { state.reviews[ReviewKey(skill: $0, cardID: id)] != nil } ? .learning : .new
    }

    private func summarize(_ statuses: [CardStatus]) -> CardCoverage {
        let known = statuses.filter { $0 == .known }.count
        let established = statuses.filter { $0 == .established }.count
        let learning = statuses.filter { $0 == .learning }.count
        return CardCoverage(total: statuses.count, practiced: learning + established,
                            established: established, known: known)
    }
}
