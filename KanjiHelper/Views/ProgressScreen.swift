import Charts
import SwiftUI

struct ProgressScreen: View {
    @Environment(StudyStore.self) private var store

    var body: some View {
        let progress = StudyProgress(catalog: store.catalog, state: store.state)
        List {
            Section {
                NavigationLink(value: CatalogRoute.kanjiBoard) {
                    Label("Таблица кандзи", systemImage: "square.grid.3x3.fill")
                        .font(.headline)
                }
                .accessibilityIdentifier("openKanjiBoard")
            }
            Section {
                ActivityPanel(days: progress.week(ending: Date()))
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }
            Section {
                CoveragePanel(kanji: progress.kanji, words: progress.words)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }
            Section("Кандзи") {
                progressValue("Верные ответы · значение", correctAnswers(for: .meaning))
                progressValue("Верные ответы · узнавание знака", correctAnswers(for: .recognition))
                progressValue("Верные ответы · похожие кандзи", correctAnswers(for: .similarKanji))
                difficultLink(.meaning, title: "Трудные значения")
                difficultLink(.recognition, title: "Трудные знаки")
                difficultLink(.similarKanji, title: "Трудные пары")
            }
            Section("Слова") {
                progressValue("Верные ответы · чтение и перевод", correctAnswers(for: .reading))
                    .accessibilityIdentifier("readingSuccess")
                progressValue("Верные ответы · слово по переводу", correctAnswers(for: .recall))
                progressValue("Верные ответы · ввод чтения", correctAnswers(for: .typedReading))
                    .accessibilityIdentifier("typedReadingSuccess")
                progressValue("Верные ответы · предложения", correctAnswers(for: .sentence))
                difficultLink(.reading, title: "Трудные слова · чтение")
                difficultLink(.recall, title: "Трудные слова · перевод")
                difficultLink(.typedReading, title: "Трудные чтения · ввод")
                difficultLink(.sentence, title: "Трудные слова в предложениях")
            }
        }
        .scrollContentBackground(.hidden)
        .studyBackground()
        .navigationTitle("Прогресс")
    }

    private func correctAnswers(for skill: Skill) -> Int {
        store.state.reviews.reduce(0) { total, entry in
            total + (entry.key.skill == skill ? entry.value.remembered : 0)
        }
    }

    private func progressValue(_ label: String, _ count: Int) -> some View {
        LabeledContent(label, value: count.formatted())
            .accessibilityElement(children: .combine)
    }

    private func difficultLink(_ skill: Skill, title: String) -> some View {
        NavigationLink(value: CatalogRoute.difficult(skill)) {
            LabeledContent(title, value: store.planner.difficult(skill).count.formatted())
        }
    }
}

private struct ActivityPanel: View {
    let days: [ActivityDay]
    private let correct = "Верно"
    private let retry = "К повторению"

    private var correctCount: Int { days.reduce(0) { $0 + $1.activity.correct } }
    private var retryCount: Int { days.reduce(0) { $0 + $1.activity.needsReview } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Ответы за 7 дней")
                .font(.headline)
                .accessibilityIdentifier("weeklyActivity")
                .accessibilityAddTraits(.isHeader)

            Chart(days) { day in
                BarMark(x: .value("День", label(for: day)), y: .value("Ответы", day.activity.correct))
                    .foregroundStyle(by: .value("Результат", correct))
                BarMark(x: .value("День", label(for: day)), y: .value("Ответы", day.activity.needsReview))
                    .foregroundStyle(by: .value("Результат", retry))
            }
            .chartXScale(domain: days.map(label))
            .chartYScale(domain: 0...max(1, days.map(\.activity.total).max() ?? 0))
            .chartForegroundStyleScale([correct: Theme.success, retry: Theme.accent])
            .chartLegend(.hidden)
            .chartXAxis {
                AxisMarks(values: days.map(label)) {
                    AxisValueLabel().foregroundStyle(Theme.muted)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) {
                    AxisGridLine().foregroundStyle(Theme.line)
                    AxisValueLabel().foregroundStyle(Theme.muted)
                }
            }
            .frame(height: 145)
            .accessibilityLabel("Ответы по дням")

            if correctCount + retryCount == 0 {
                Text("Здесь появятся ответы из новых занятий.")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) { legendItems }
                    VStack(alignment: .leading, spacing: 6) { legendItems }
                }
            }
        }
        .panel()
    }

    private var legendItems: some View {
        Group {
            legend(correct, count: correctCount, color: Theme.success)
            legend(retry, count: retryCount, color: Theme.accent)
        }
    }

    private func legend(_ title: String, count: Int, color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
            Text(title)
            Text(count.formatted()).monospacedDigit().fontWeight(.semibold)
        }
        .font(.footnote)
        .accessibilityElement(children: .combine)
    }

    private func label(for day: ActivityDay) -> String {
        day.date.formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "ru_RU")))
    }
}

private struct CoveragePanel: View {
    let kanji: CardCoverage
    let words: CardCoverage

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Освоение карточек")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            row("Кандзи", coverage: kanji)
            row("Слова", coverage: words)
            Text("Карточка закреплена после двух верных ответов подряд в каждом основном направлении.")
                .font(.footnote)
                .foregroundStyle(Theme.muted)
        }
        .panel()
    }

    private func row(_ title: String, coverage: CardCoverage) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(coverage.practiced + coverage.known) из \(coverage.total)").font(.subheadline.monospacedDigit())
            }
            CoverageBar(coverage: coverage, height: 8)
            Text("Закреплено \(coverage.established) · уже знаю \(coverage.known)")
                .font(.footnote)
                .foregroundStyle(Theme.muted)
        }
        .accessibilityElement(children: .combine)
    }
}

struct DifficultScreen: View {
    @Environment(StudyStore.self) private var store
    let skill: Skill
    let start: ([StudyTask], SessionSource) -> Void

    var body: some View {
        let tasks = store.planner.difficult(skill)
        List {
            if tasks.isEmpty {
                ContentUnavailableView("Нет трудных карточек", systemImage: "checkmark.circle")
            } else {
                Section {
                    Button { start(Array(tasks.prefix(16)), .difficult) } label: {
                        Label("Повторить трудные карточки", systemImage: "arrow.clockwise")
                    }
                }
                Section(skill.title) {
                    ForEach(tasks, id: \.key) { task in
                        Button { start([task], .difficult) } label: {
                            if let kanji = store.catalog.kanjiByID[task.key.cardID], skill.isKanjiQuiz {
                                row(kanji.glyph, detail: kanji.meanings.first ?? "", task: task)
                            } else if let word = store.catalog.wordsByID[task.key.cardID], !skill.isKanjiQuiz {
                                row(word.spelling, detail: word.translations.first ?? "", task: task)
                            }
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .studyBackground()
        .navigationTitle("Трудные карточки")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ title: String, detail: String, task: StudyTask) -> some View {
        let review = store.state.reviews[task.key]
        return HStack {
            LessonRow(title: title, detail: detail, note: review?.lastGrade?.title ?? "", japanese: true)
            Spacer()
            Image(systemName: "arrow.clockwise").foregroundStyle(Theme.accent)
        }
        .foregroundStyle(Theme.ink)
    }
}
