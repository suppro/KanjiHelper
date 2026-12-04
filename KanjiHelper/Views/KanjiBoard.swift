import SwiftUI

struct KanjiBoard: View {
    @Environment(StudyStore.self) private var store
    @State private var level: JLPT?
    @State private var filter: CardStatus?
    @State private var markMode = false
    @State private var query = ""

    private let columns = [GridItem(.adaptive(minimum: 72, maximum: 118), spacing: 9)]

    var body: some View {
        let progress = StudyProgress(catalog: store.catalog, state: store.state)
        let catalog = store.catalog
        let cards = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? catalog.kanji.filter { card in level == nil || card.entries.contains { $0.level == level } }
            : catalog.searchableKanji(query, level: level)
        let statuses = Dictionary(uniqueKeysWithValues: cards.map { ($0.id, progress.kanjiStatus($0)) })
        let counts = Dictionary(grouping: statuses.values, by: { $0 }).mapValues(\.count)
        let visible = cards.filter { filter == nil || statuses[$0.id] == filter }

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Picker("Уровень JLPT", selection: $level) {
                    Text("Все").tag(JLPT?.none)
                    ForEach(JLPT.allCases) { Text($0.rawValue).tag(Optional($0)) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("kanjiBoardLevel")
                filters(total: cards.count, counts: counts)
                if markMode {
                    Label("Коснитесь знака, чтобы поставить или снять отметку «Уже знаю».",
                          systemImage: CardStatus.known.symbol)
                        .font(.footnote)
                        .foregroundStyle(Theme.known)
                }

                if visible.isEmpty {
                    ContentUnavailableView("Нет кандзи с таким фильтром", systemImage: "magnifyingglass")
                } else {
                    LazyVGrid(columns: columns, spacing: 9) {
                        ForEach(visible) { card in
                            tile(card, status: statuses[card.id] ?? .new)
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: 670)
            .frame(maxWidth: .infinity)
        }
        .studyBackground()
        .navigationTitle("Таблица кандзи")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Знак, значение или чтение")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(markMode ? "Готово" : "Отметить") {
                    markMode.toggle()
                }
                .accessibilityIdentifier("kanjiBoardMarkMode")
            }
        }
    }

    private func filters(total: Int, counts: [CardStatus: Int]) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 7) {
                chip("Все", count: total, status: nil)
                ForEach(CardStatus.allCases) { status in
                    chip(status.title, count: counts[status, default: 0], status: status)
                }
            }
            .padding(.vertical, 1)
        }
        .scrollIndicators(.hidden)
    }

    private func chip(_ title: String, count: Int, status: CardStatus?) -> some View {
        let selected = filter == status
        return Button {
            filter = status
        } label: {
            HStack(spacing: 5) {
                if let status {
                    Image(systemName: status.symbol)
                        .foregroundStyle(selected ? Theme.lightOnDark : status.tint)
                        .accessibilityHidden(true)
                }
                Text(title).fontWeight(.semibold)
                Text(count.formatted()).monospacedDigit()
            }
            .font(.caption)
            .padding(.horizontal, 10)
            .frame(minHeight: 34)
            .foregroundStyle(selected ? Theme.lightOnDark : Theme.ink)
            .background(selected ? Theme.dark : Theme.surface, in: Capsule())
            .overlay {
                if !selected { Capsule().strokeBorder(Theme.line) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("kanjiBoardFilter-\(status?.rawValue ?? "all")")
    }

    @ViewBuilder private func tile(_ card: KanjiCard, status: CardStatus) -> some View {
        if markMode {
            Button {
                store.setKnown(.kanji(card.id), known: status != .known)
            } label: {
                KanjiTile(card: card, status: status)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("boardTile-\(card.id)")
        } else {
            NavigationLink(value: CatalogRoute.kanji(card.id, nil)) {
                KanjiTile(card: card, status: status)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("boardTile-\(card.id)")
            .contextMenu {
                Button(status == .known ? "Вернуть в занятия" : "Отметить «Уже знаю»") {
                    store.setKnown(.kanji(card.id), known: status != .known)
                }
            }
        }
    }
}

private struct KanjiTile: View {
    let card: KanjiCard
    let status: CardStatus

    var body: some View {
        VStack(alignment: .center, spacing: 4) {
            Text(card.glyph)
                .font(.system(.title, design: .serif, weight: .medium))
                .environment(\.locale, Locale(identifier: "ja"))
            Image(systemName: status.symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(status.tint)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, minHeight: 76)
        .padding(.vertical, 3)
        .foregroundStyle(Theme.ink)
        .background {
            RoundedRectangle(cornerRadius: 13).fill(Theme.surface)
            RoundedRectangle(cornerRadius: 13).fill(status.tint.opacity(0.08))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 13).strokeBorder(status.tint.opacity(status == .new ? 0.25 : 0.5))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([card.glyph, card.meanings.first, status.title].compactMap { $0 }.joined(separator: " · "))
    }
}
