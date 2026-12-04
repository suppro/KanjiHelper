import Combine
import SwiftUI

struct TodayView: View {
    @Environment(StudyStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var now = Date()
    private let clock = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    let begin: () -> Void
    let openTextbook: () -> Void
    let practice: ([StudyTask]) -> Void

    var body: some View {
        let plan = store.planner.today(at: now)
        let active = store.session
        let level = store.state.level
        let similar = store.planner.focusedRound(.similarKanji, for: level, at: now)
        let sentences = store.planner.focusedRound(.sentence, for: level, at: now)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                LevelPicker(selection: Binding(get: { store.state.level }, set: store.setLevel))
                sessionPanel(plan, session: active)

                if let daily = plan.daily {
                    VStack(alignment: .leading, spacing: 0) {
                        countRow("Повторения к сроку", value: daily.dueCount, symbol: "clock.arrow.circlepath")
                        Divider().padding(.leading, 44)
                        countRow("Новые кандзи", value: daily.newKanji, symbol: "character")
                        Divider().padding(.leading, 44)
                        countRow("Новые слова", value: daily.newWords, symbol: "text.book.closed")
                    }
                    .panel()
                }

                if !similar.isEmpty || !sentences.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Тренировки")
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                        if !similar.isEmpty {
                            Button { practice(similar) } label: {
                                Label("Похожие кандзи", systemImage: "square.on.square")
                            }
                            .buttonStyle(StudyButton())
                            .accessibilityIdentifier("similarKanjiQuiz")
                        }
                        if !sentences.isEmpty {
                            Button { practice(sentences) } label: {
                                Label("Слова в предложениях", systemImage: "text.quote")
                            }
                            .buttonStyle(StudyButton())
                            .accessibilityIdentifier("sentenceQuiz")
                        }
                    }
                }

                Button(action: openTextbook) {
                    Label("Открыть учебник", systemImage: "books.vertical")
                }
                .buttonStyle(StudyButton())
            }
            .padding(16)
            .frame(maxWidth: 580)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Сегодня")
        .studyBackground()
        .onReceive(clock) { now = $0 }
        .onChange(of: scenePhase) { _, phase in if phase == .active { now = Date() } }
    }

    private func sessionPanel(_ plan: TodayPlan, session: Session?) -> some View {
        let paused = session?.complete == false
        let available = paused || !plan.tasks.isEmpty
        let title = paused ? session?.source.title ?? "Занятие"
            : plan.dailyCompleted ? "Дневной план выполнен"
            : plan.daily != nil ? "Дневной план" : "Дополнительная тренировка"
        let button = paused ? "Продолжить"
            : plan.daily != nil ? "Начать квиз" : "Начать ещё один раунд"
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 7) {
                Text(title)
                    .font(.system(.title, design: .serif, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                if let session, paused {
                    Text("Задание \(session.index + 1) из \(session.tasks.count)")
                        .font(.subheadline)
                        .foregroundStyle(Theme.lightOnDark.opacity(0.82))
                } else if available {
                    Text(plan.daily != nil ? "Заданий в очереди: \(plan.tasks.count)"
                                           : "В следующем раунде \(plan.tasks.count) заданий")
                        .font(.subheadline)
                        .foregroundStyle(Theme.lightOnDark.opacity(0.82))
                } else {
                    Text("На сегодня заданий больше нет.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.lightOnDark.opacity(0.82))
                }
            }
            if available {
                Button(action: begin) {
                    Label(button, systemImage: "arrow.right")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .foregroundStyle(Theme.dark)
                        .background(Theme.blush, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("beginDaily")
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(Theme.lightOnDark)
        .background(Theme.dark, in: RoundedRectangle(cornerRadius: 21))
    }

    private func countRow(_ title: String, value: Int, symbol: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(Theme.accent)
                .frame(width: 32)
                .accessibilityHidden(true)
            Text(title).font(.subheadline)
            Spacer()
            Text(value.formatted(.number.locale(Locale(identifier: "ru_RU"))))
                .font(.title3.weight(.semibold).monospacedDigit())
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}
