import SwiftUI

enum CatalogRoute: Hashable {
    case level(JLPT)
    case textbookPages(JLPT)
    case page(PageID)
    case minna(JLPT)
    case minnaLesson(MinnaLessonID)
    case kanji(String, PageID?)
    case word(String, PageID?, lesson: MinnaLessonID? = nil)
    case kanjiBoard
    case difficult(Skill)
    case license
}

extension View {
    func catalogDestinations(start: @escaping ([StudyTask], SessionSource) -> Void) -> some View {
        navigationDestination(for: CatalogRoute.self) { route in
            CatalogDestination(route: route, start: start)
        }
    }
}

private struct CatalogDestination: View {
    @Environment(StudyStore.self) private var store
    let route: CatalogRoute
    let start: ([StudyTask], SessionSource) -> Void

    var body: some View {
        switch route {
        case let .level(level):
            TextbookView(level: level)
        case let .textbookPages(level):
            TextbookCourse(level: level, material: .pages)
        case let .page(id):
            if let page = store.catalog.page(id) { PageScreen(page: page, start: start) }
        case let .minna(level):
            TextbookCourse(level: level, material: .minna)
        case let .minnaLesson(id):
            if let lesson = store.catalog.minnaLesson(id) { MinnaLessonScreen(lesson: lesson, start: start) }
        case let .kanji(glyph, page):
            if let card = store.catalog.kanjiByID[glyph] {
                KanjiDetail(card: card, page: page, start: start)
            }
        case let .word(id, page, lesson):
            if let word = store.catalog.wordsByID[id] {
                WordDetail(word: word, page: page, lesson: lesson, start: start)
            }
        case .kanjiBoard:
            KanjiBoard()
        case let .difficult(skill):
            DifficultScreen(skill: skill, start: start)
        case .license:
            LicenseScreen()
        }
    }
}

struct TextbookView: View {
    @Environment(StudyStore.self) private var store
    @State private var search = ""
    var level: JLPT?

    var body: some View {
        let progress = StudyProgress(catalog: store.catalog, state: store.state)
        List {
            let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
            if query.isEmpty {
                if let level {
                    Section("Материалы") {
                        let lessons = store.catalog.minnaLessons(in: level)
                        if let first = lessons.first, let last = lessons.last {
                            NavigationLink(value: CatalogRoute.minna(level)) {
                                CollectionRow(title: level.minnaTitle, detail: "Уроки \(first.id.number)–\(last.id.number)",
                                              coverage: progress.coverage(words: lessons.flatMap(\.words)),
                                              symbol: "book.closed", prominent: true)
                            }
                            .accessibilityIdentifier("minna-\(level.rawValue)")
                        }
                        let pages = store.catalog.pages(in: level)
                        if let first = pages.first, let last = pages.last {
                            NavigationLink(value: CatalogRoute.textbookPages(level)) {
                                CollectionRow(title: "Кандзи и слова", detail: "Страницы PDF \(first.id.number)–\(last.id.number)",
                                              coverage: progress.coverage(kanji: store.catalog.kanji(in: level),
                                                                          words: store.catalog.words(in: level, includeMinna: false)),
                                              symbol: "character.textbox", prominent: true)
                            }
                            .accessibilityIdentifier("textbookPages-\(level.rawValue)")
                        }
                    }
                } else {
                    Section("Уровни JLPT") {
                        ForEach(JLPT.allCases) { level in
                            NavigationLink(value: CatalogRoute.level(level)) {
                                CollectionRow(title: level.rawValue,
                                              coverage: progress.coverage(kanji: store.catalog.kanji(in: level),
                                                                          words: store.catalog.words(in: level)),
                                              prominent: true)
                            }
                            .accessibilityIdentifier("textbook-\(level.rawValue)")
                        }
                    }
                    Section {
                        NavigationLink("Источники и лицензии", value: CatalogRoute.license)
                    }
                }
            } else {
                let kanji = store.catalog.searchableKanji(query, level: level)
                let words = store.catalog.searchableWords(query, level: level)
                if kanji.isEmpty && words.isEmpty {
                    ContentUnavailableView("Ничего не найдено", systemImage: "magnifyingglass",
                                           description: Text("По запросу «\(query)» карточек нет."))
                }
                if !kanji.isEmpty {
                    Section("Кандзи") { ForEach(kanji) { KanjiLink(card: $0) } }
                }
                if !words.isEmpty {
                    Section("Слова") { ForEach(words) { WordLink(word: $0) } }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .studyBackground()
        .navigationTitle(level?.rawValue ?? "Учебник")
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Кандзи, слово, чтение или перевод")
    }
}

struct PageScreen: View {
    @Environment(StudyStore.self) private var store
    @State private var hideMastered = false
    let page: TextbookPage
    let start: ([StudyTask], SessionSource) -> Void

    var body: some View {
        let plan = store.planner
        let progress = StudyProgress(catalog: store.catalog, state: store.state)
        let coverage = progress.coverage(kanji: page.kanji, words: page.words)
        let visibleKanji = page.kanji.filter { !hideMastered || !progress.kanjiStatus($0).isMastered }
        let visibleWords = page.words.filter { !hideMastered || !progress.wordStatus($0).isMastered }
        let combined = plan.pageTasks(page, includeKanji: true, includeWords: true)
        let kanjiTasks = plan.pageTasks(page, includeKanji: true, includeWords: false)
        let wordTasks = plan.pageTasks(page, includeKanji: false, includeWords: true)
        let readingTasks = wordTasks.filter { $0.key.skill == .typedReading }
        let contextTasks = page.kanji.compactMap { card in
            page.words.lazy.compactMap { plan.contextTask($0, glyph: card.glyph, page: page.id) }.first
        }
        List {
            Section {
                UnitProgressPanel(title: "Прогресс страницы", coverage: coverage)
            }
            Section {
                Button { start(combined, .page(page.id)) } label: {
                    Label("Пройти страницу", systemImage: "play.fill")
                }
                .disabled(combined.isEmpty)
                .accessibilityIdentifier("studyPage")
                Button { start(kanjiTasks, .page(page.id)) } label: {
                    Label("Квиз по кандзи", systemImage: "character")
                }
                .disabled(kanjiTasks.isEmpty)
                .accessibilityIdentifier("quizKanji")
                if !contextTasks.isEmpty {
                    Button { start(contextTasks, .page(page.id)) } label: {
                        Label("Кандзи в словах", systemImage: "character.cursor.ibeam")
                    }
                    .accessibilityIdentifier("quizContextKanji")
                }
                Button { start(wordTasks, .page(page.id)) } label: {
                    Label("Повторить слова", systemImage: "arrow.clockwise")
                }
                .disabled(wordTasks.isEmpty)
                .accessibilityIdentifier("reviewWords")
                if !readingTasks.isEmpty {
                    Button { start(readingTasks, .page(page.id)) } label: {
                        Label("Ввод чтения", systemImage: "keyboard")
                    }
                    .accessibilityIdentifier("quizTypedReading")
                }
            }
            if coverage.mastered > 0 {
                MasteredCardsFilter(hidesMastered: $hideMastered)
            }
            Section("Кандзи") {
                if visibleKanji.isEmpty {
                    Text(page.kanji.isEmpty ? "На странице нет кандзи." : "Все кандзи освоены.")
                        .foregroundStyle(Theme.muted)
                }
                ForEach(visibleKanji) { KanjiLink(card: $0, page: page.id) }
            }
            Section("Слова") {
                if visibleWords.isEmpty {
                    Text(page.words.isEmpty ? "На странице нет слов." : "Все слова освоены.")
                        .foregroundStyle(Theme.muted)
                }
                ForEach(visibleWords) { WordLink(word: $0, page: page.id) }
            }
        }
        .scrollContentBackground(.hidden)
        .studyBackground()
        .navigationTitle("Страница \(page.id.number)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Text(page.id.level.rawValue).font(.subheadline.monospaced()).foregroundStyle(Theme.accent)
            }
        }
    }
}

struct KanjiLink: View {
    @Environment(StudyStore.self) private var store
    let card: KanjiCard
    var page: PageID?

    var body: some View {
        let status = StudyProgress(catalog: store.catalog, state: store.state).kanjiStatus(card)
        let local = page.map { page in card.entries.filter { $0.level == page.level } } ?? card.entries
        let sources = (page.map { card.isCard(on: $0) } ?? local.contains { $0.source == .card })
            ? "Карточка" : "В словах"
        NavigationLink(value: CatalogRoute.kanji(card.id, page)) {
            HStack(spacing: 13) {
                Text(card.glyph)
                    .font(.system(.largeTitle, design: .serif))
                    .frame(minWidth: 46)
                    .environment(\.locale, Locale(identifier: "ja"))
                LessonRow(title: local.map(\.meaning).nonemptyUnique.joined(separator: " · "),
                          note: sources)
                if status != .new {
                    Spacer(minLength: 0)
                    CardStatusBadge(status: status)
                }
            }
        }
        .accessibilityIdentifier("kanji-\(card.id)")
    }
}

struct WordLink: View {
    @Environment(StudyStore.self) private var store
    let word: WordCard
    var page: PageID?
    var lesson: MinnaLessonID?

    var body: some View {
        let status = StudyProgress(catalog: store.catalog, state: store.state).wordStatus(word)
        let local = word.entries.filter { entry in
            if let lesson { return entry.minna?.lesson == lesson }
            if let page { return entry.level == page.level && entry.minna == nil }
            return true
        }
        let translation = local.map(\.translation).nonemptyUnique.joined(separator: " · ")
        NavigationLink(value: CatalogRoute.word(word.id, page, lesson: lesson)) {
            HStack {
                LessonRow(title: word.spelling, detail: [word.reading == word.spelling ? "" : word.reading, translation]
                    .nonemptyUnique.joined(separator: " · "), japanese: true)
                if status != .new {
                    Spacer(minLength: 0)
                    CardStatusBadge(status: status)
                }
            }
        }
        .accessibilityIdentifier("word-\(word.spelling)")
    }
}

private struct LicenseScreen: View {
    private var license: String {
        guard let url = Bundle.main.url(forResource: "KanjiVG-LICENSE", withExtension: "txt") else { return "" }
        return (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }

    var body: some View {
        List {
            Section("Примеры Minna no Nihongo") {
                Text("Часть примеров взята из Tatoeba через OPUS. Лицензия CC BY 2.0 FR. Авторы и номера предложений указаны в карточках, где они были в таблице.")
                if let url = URL(string: "https://tatoeba.org") { Link("Tatoeba", destination: url) }
                if let url = URL(string: "https://creativecommons.org/licenses/by/2.0/fr/") {
                    Link("CC BY 2.0 FR", destination: url)
                }
            }
            Section("KanjiVG") {
                Text("Иконка использует стилизованные черты 書 из проекта KanjiVG © Ulrich Apel и участники проекта. Лицензия CC BY-SA 3.0.")
                if let url = URL(string: "https://kanjivg.tagaini.net/") { Link("Сайт KanjiVG", destination: url) }
                if let url = URL(string: "https://creativecommons.org/licenses/by-sa/3.0/") {
                    Link("CC BY-SA 3.0", destination: url)
                }
            }
            if !license.isEmpty { Section("Текст лицензии") { Text(license).font(.footnote) } }
        }
        .scrollContentBackground(.hidden)
        .studyBackground()
        .navigationTitle("Источники и лицензии")
        .navigationBarTitleDisplayMode(.inline)
    }
}
