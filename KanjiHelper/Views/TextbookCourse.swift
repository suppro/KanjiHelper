import SwiftUI

enum TextbookMaterial {
    case minna
    case pages

    var groupSize: Int { self == .minna ? 5 : 10 }
    var itemTitle: String { self == .minna ? "Урок" : "Страница" }

    func title(in level: JLPT) -> String {
        self == .minna ? level.minnaTitle : "Кандзи и слова"
    }

    func groupTitle(first: Int, last: Int) -> String {
        let group = self == .minna ? "Уроки" : "Страницы"
        return first == last ? "\(itemTitle) \(first)" : "\(group) \(first)–\(last)"
    }
}

struct TextbookCourse: View {
    @Environment(StudyStore.self) private var store
    @State private var filter: CoverageStage?
    let level: JLPT
    let material: TextbookMaterial

    var body: some View {
        let progress = StudyProgress(catalog: store.catalog, state: store.state)
        let items = units(progress)
        let overall = material == .minna
            ? progress.coverage(words: store.catalog.minnaLessons(in: level).flatMap(\.words))
            : progress.coverage(kanji: store.catalog.kanji(in: level),
                                words: store.catalog.words(in: level, includeMinna: false))
        let continuation = nextUnit(items)

        List {
            Section {
                UnitProgressPanel(title: "Прогресс по материалу", coverage: overall)
            }
            if let continuation {
                Section {
                    NavigationLink(value: continuation.route) {
                        CollectionRow(title: "Продолжить", detail: continuation.title,
                                      coverage: continuation.coverage, symbol: "arrow.right", prominent: true)
                    }
                    .accessibilityIdentifier("continueTextbook")
                }
            }

            Section {
                Picker("Статус", selection: $filter) {
                    Text("Все").tag(CoverageStage?.none)
                    ForEach(CoverageStage.allCases) { stage in
                        Text(stage.title).tag(Optional(stage))
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("textbookStageFilter")
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }

            let starts = Array(stride(from: 0, to: items.count, by: material.groupSize))
            ForEach(starts, id: \.self) { start in
                let end = min(start + material.groupSize, items.count)
                let group = items[start..<end]
                let visible = group.filter { filter == nil || $0.coverage.stage == filter }
                if !visible.isEmpty {
                    Section(material.groupTitle(first: items[start].number, last: items[end - 1].number)) {
                        ForEach(visible) { unit in
                            NavigationLink(value: unit.route) {
                                CollectionRow(title: unit.title, coverage: unit.coverage)
                            }
                            .accessibilityIdentifier(unit.identifier)
                        }
                    }
                }
            }
            if !items.contains(where: { filter == nil || $0.coverage.stage == filter }) {
                ContentUnavailableView(material == .minna ? "Нет уроков с таким статусом" : "Нет страниц с таким статусом",
                                       systemImage: "line.3.horizontal.decrease.circle")
            }

            if material == .pages {
                unplacedCards(progress)
            }
        }
        .scrollContentBackground(.hidden)
        .studyBackground()
        .navigationTitle(material.title(in: level))
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func unplacedCards(_ progress: StudyProgress) -> some View {
        let kanji = store.catalog.kanji(in: level).filter { !$0.pages.contains { $0.level == level } }
            .filter { filter == nil || stage(for: progress.kanjiStatus($0)) == filter }
        let words = store.catalog.words(in: level, includeMinna: false).filter { !$0.pages.contains { $0.level == level } }
            .filter { filter == nil || stage(for: progress.wordStatus($0)) == filter }
        if !kanji.isEmpty || !words.isEmpty {
            Section("Без номера страницы") {
                ForEach(kanji) { KanjiLink(card: $0) }
                ForEach(words) { WordLink(word: $0) }
            }
        }
    }

    private func stage(for status: CardStatus) -> CoverageStage {
        if status == .new { return .new }
        return status.isMastered ? .mastered : .learning
    }

    private func units(_ progress: StudyProgress) -> [CourseUnit] {
        switch material {
        case .minna:
            return store.catalog.minnaLessons(in: level).map { lesson in
                CourseUnit(route: .minnaLesson(lesson.id), title: "Урок \(lesson.id.number)",
                           number: lesson.id.number, coverage: progress.coverage(words: lesson.words),
                           identifier: "minnaLesson-\(lesson.id.number)")
            }
        case .pages:
            return store.catalog.pages(in: level).map { page in
                CourseUnit(route: .page(page.id), title: "Страница \(page.id.number)",
                           number: page.id.number, coverage: progress.coverage(kanji: page.kanji, words: page.words),
                           identifier: "page-\(level.rawValue)-\(page.id.number)")
            }
        }
    }

    private func nextUnit(_ items: [CourseUnit]) -> CourseUnit? {
        if let session = store.session, !session.complete {
            let route: CatalogRoute?
            switch session.source {
            case let .minna(lesson): route = .minnaLesson(lesson)
            case let .page(page): route = .page(page)
            default: route = nil
            }
            if let active = items.first(where: { $0.route == route }) { return active }
        }
        return items.first { $0.coverage.stage == .learning }
            ?? items.first { $0.coverage.stage == .new }
    }
}

private struct CourseUnit: Identifiable {
    let route: CatalogRoute
    let title: String
    let number: Int
    let coverage: CardCoverage
    let identifier: String

    var id: CatalogRoute { route }
}
