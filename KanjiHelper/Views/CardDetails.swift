import SwiftUI

struct KanjiDetail: View {
    @Environment(StudyStore.self) private var store
    let card: KanjiCard
    let page: PageID?
    let start: ([StudyTask], SessionSource) -> Void

    var body: some View {
        let entries = prioritized(card.entries, matching: { $0.level == page?.level })
        let linked = store.catalog.linkedWords(for: card.glyph)
        let additional = entries.flatMap(\.examples).nonemptyUnique.filter { example in
            !linked.contains { $0.spelling == example }
        }
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(card.glyph)
                        .font(.system(size: 68, design: .serif))
                        .environment(\.locale, Locale(identifier: "ja"))
                    values("Значение", entries.map(\.meaning))
                    values("Кунъёми", entries.map(\.kun))
                    values("Онъёми", entries.map(\.on))
                    Text(entries.map { $0.source.rawValue }.nonemptyUnique.joined(separator: " · "))
                        .font(.footnote).foregroundStyle(Theme.muted)
                }
                .padding(.vertical, 6)
                KnownCardControl(card: .kanji(card.id))
            }
            let tasks = store.planner.kanjiTasks(card, page: page)
            if !tasks.isEmpty {
                Section("Квиз") {
                    ForEach(tasks, id: \.key) { task in
                        Button(task.key.skill.title) { start([task], .practice) }
                            .accessibilityIdentifier("practice-\(task.key.skill.rawValue)")
                    }
                }
            }
            if !linked.isEmpty || !additional.isEmpty {
                Section("Связанные слова") {
                    ForEach(linked) { WordLink(word: $0) }
                    ForEach(additional, id: \.self) { spelling in
                        let matches = store.catalog.wordsBySpelling[spelling, default: []]
                        if matches.isEmpty {
                            Text(spelling).environment(\.locale, Locale(identifier: "ja"))
                        } else {
                            ForEach(matches) { WordLink(word: $0) }
                        }
                    }
                }
            }
            PageLinks(pages: card.pages, levels: entries.map(\.level))
        }
        .scrollContentBackground(.hidden)
        .studyBackground()
        .navigationTitle(card.glyph)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func values(_ label: String, _ items: [String]) -> some View {
        let values = items.nonemptyUnique
        return Group {
            if !values.isEmpty {
                Text(label).font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
                Text(values.joined(separator: " · "))
            }
        }
    }
}

struct WordDetail: View {
    @Environment(StudyStore.self) private var store
    let word: WordCard
    let page: PageID?
    let lesson: MinnaLessonID?
    let start: ([StudyTask], SessionSource) -> Void

    var body: some View {
        let entries = word.entries(on: page, lesson: lesson)
        let examples = entries.compactMap(\.studyExample).unique
        let tasks = store.planner.wordTasks(word, page: page, lesson: lesson)
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(word.spelling)
                        .font(.system(.largeTitle, design: .serif, weight: .medium))
                        .environment(\.locale, Locale(identifier: "ja"))
                    if !word.reading.isEmpty && word.reading != word.spelling {
                        Text(word.reading).font(.title3).foregroundStyle(Theme.muted)
                            .environment(\.locale, Locale(identifier: "ja"))
                    }
                    ForEach(entries.map(\.translation).nonemptyUnique, id: \.self) { Text($0) }
                }
                .padding(.vertical, 6)
                KnownCardControl(card: .word(word.id))
            }
            if !examples.isEmpty {
                Section(examples.count == 1 ? "Пример" : "Примеры") {
                    ForEach(examples, id: \.self) { example in
                        ExampleLine(example: example)
                    }
                }
            }
            if !word.linkedKanji.isEmpty {
                Section("Изучаемые кандзи") {
                    ForEach(word.linkedKanji, id: \.self) { glyph in
                        glyphLink(glyph)
                        if let task = store.planner.contextTask(word, glyph: glyph, page: page, lesson: lesson) {
                            Button { start([task], .practice) } label: {
                                Label("Выбрать кандзи с пропуском", systemImage: "character.cursor.ibeam")
                            }
                        }
                    }
                }
            }
            if !word.components.isEmpty {
                Section("Кандзи в слове") { ForEach(word.components, id: \.self, content: glyphLink) }
            }
            if !tasks.isEmpty {
                Section("Квиз") {
                    ForEach(tasks, id: \.key) { task in
                        Button(task.key.skill.title) { start([task], .practice) }
                    }
                }
            }
            if !word.minnaLessons.isEmpty {
                Section("Minna no Nihongo") {
                    ForEach(word.minnaLessons) { id in
                        let pages = word.entries.compactMap(\.minna).filter { $0.lesson == id }
                            .flatMap(\.pdfPages).unique.sorted()
                        NavigationLink(value: CatalogRoute.minnaLesson(id)) {
                            LessonRow(title: "Урок \(id.number) · \(id.level.minnaTitle)",
                                      detail: pages.isEmpty ? "" : "Стр. PDF \(pages.map(String.init).joined(separator: ", "))")
                        }
                    }
                }
            }
            PageLinks(pages: word.pages, levels: word.entries.filter { $0.minna == nil }.map(\.level))
        }
        .scrollContentBackground(.hidden)
        .studyBackground()
        .navigationTitle(word.spelling)
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func glyphLink(_ glyph: String) -> some View {
        if let card = store.catalog.kanjiByID[glyph] {
            KanjiLink(card: card)
        } else {
            Text(glyph).font(.title2).environment(\.locale, Locale(identifier: "ja"))
        }
    }
}

private struct PageLinks: View {
    let pages: [PageID]
    let levels: [JLPT]

    var body: some View {
        if !levels.isEmpty {
            Section("В учебнике") {
                ForEach(JLPT.allCases.filter { levels.contains($0) }) { level in
                    let local = pages.filter { $0.level == level }.sorted { $0.number < $1.number }
                    if local.isEmpty {
                        NavigationLink(level.rawValue, value: CatalogRoute.level(level))
                    }
                    ForEach(local) { page in
                        NavigationLink(page.label, value: CatalogRoute.page(page))
                    }
                }
            }
        }
    }
}

private func prioritized<Entry>(_ entries: [Entry], matching: (Entry) -> Bool) -> [Entry] {
    entries.filter(matching) + entries.filter { !matching($0) }
}
