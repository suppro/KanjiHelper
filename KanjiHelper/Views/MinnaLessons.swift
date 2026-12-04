import SwiftUI

struct MinnaLessonScreen: View {
    @Environment(StudyStore.self) private var store
    @State private var hideMastered = false
    let lesson: MinnaLesson
    let start: ([StudyTask], SessionSource) -> Void

    var body: some View {
        let planner = store.planner
        let progress = StudyProgress(catalog: store.catalog, state: store.state)
        let coverage = progress.coverage(words: lesson.words)
        let visibleWords = lesson.words.filter { !hideMastered || !progress.wordStatus($0).isMastered }
        let tasks = planner.minnaRound(lesson, at: Date())
        let typed = planner.minnaRound(lesson, at: Date(), skill: .typedReading)
        List {
            Section {
                UnitProgressPanel(title: "Прогресс урока", coverage: coverage)
            }
            Section {
                if tasks.isEmpty {
                    Text("Все слова урока отмечены «Уже знаю».")
                        .foregroundStyle(Theme.muted)
                } else {
                    Button { start(tasks, .minna(lesson.id)) } label: {
                        Label("Квиз урока", systemImage: "play.fill")
                    }
                    .accessibilityIdentifier("minnaQuiz")
                    if !typed.isEmpty {
                        Button { start(typed, .minna(lesson.id)) } label: {
                            Label("Ввод чтения", systemImage: "keyboard")
                        }
                    }
                }
            }
            if coverage.mastered > 0 {
                MasteredCardsFilter(hidesMastered: $hideMastered)
            }
            Section("Слова урока") {
                if visibleWords.isEmpty {
                    Text("Все слова освоены.").foregroundStyle(Theme.muted)
                }
                ForEach(visibleWords) { word in
                    WordLink(word: word, lesson: lesson.id)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .studyBackground()
        .navigationTitle("Урок \(lesson.id.number)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Text(lesson.id.level.rawValue).font(.subheadline.monospaced()).foregroundStyle(Theme.accent)
            }
        }
    }
}
