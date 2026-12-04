import SwiftUI

struct SessionScreen: View {
    @Environment(StudyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @ScaledMetric(relativeTo: .largeTitle) private var kanjiSize: CGFloat = 58
    @State private var confirmEnd = false
    @FocusState private var readingFocused: Bool

    var body: some View {
        Group {
            if let session = store.session {
                if let task = session.current, let question = session.question {
                    currentTask(task, question: question, session: session)
                        .id(session.index)
                } else {
                    summary(session)
                }
            }
        }
        .studyBackground()
        .navigationTitle("Занятие")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Закрыть") { dismiss() }
                    .accessibilityIdentifier("closeSession")
            }
            if store.session?.complete == false {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if let task = store.session?.current {
                            Button {
                                readingFocused = false
                                store.setKnown(task.key.card, known: true)
                            } label: {
                                Label("Уже знаю", systemImage: CardStatus.known.symbol)
                            }
                            .accessibilityIdentifier("markCurrentKnown")
                        }
                        Button("Завершить занятие", role: .destructive) { confirmEnd = true }
                    } label: {
                        Label("Действия", systemImage: "ellipsis.circle")
                    }
                    .accessibilityIdentifier("sessionActions")
                }
            }
        }
        .confirmationDialog("Завершить занятие?", isPresented: $confirmEnd, titleVisibility: .visible) {
            Button("Завершить занятие", role: .destructive) {
                store.end()
                dismiss()
            }
        } message: {
            Text("Результаты выполненных заданий сохранятся.")
        }
    }

    private func currentTask(_ task: StudyTask, question: QuizQuestion, session: Session) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(task.label ?? session.source.title)
                        Spacer()
                        Text("\(session.index + 1) из \(session.tasks.count)").monospacedDigit()
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.muted)
                    ProgressView(value: Double(session.index + (session.result == nil ? 0 : 1)),
                                 total: Double(session.tasks.count))
                        .tint(Theme.accent)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text(question.instruction)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                        .accessibilityAddTraits(.isHeader)
                    quizText(question.prompt, prominence: question.prompt.japanese && task.key.skill != .sentence
                                ? .largeTitle : .title2,
                             identifier: "quizPrompt", subtitleIdentifier: "quizContext")
                }
                .panel()

                if question.expectedReading == nil {
                    QuizChoices(question: question, selected: session.selectedChoice, answered: session.result != nil) {
                        store.answer($0)
                    }
                } else if session.result == nil {
                    readingEntry
                }

                if let result = session.result {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(result.title, systemImage: result == .remembered ? "checkmark.circle.fill" : "arrow.clockwise.circle")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(result == .remembered ? Theme.success : Theme.accent)
                            .accessibilityIdentifier("taskResult")
                        if let comparison = question.comparison {
                            ComparisonFeedback(comparison: comparison)
                        } else {
                            quizText(question.explanation, prominence: .title2,
                                     identifier: question.expectedReading == nil ? "" : "readingCorrect")
                        }
                        if result == .again, let input = session.readingInput {
                            LabeledContent("Ваш ответ", value: input)
                                .font(.subheadline)
                                .foregroundStyle(Theme.muted)
                            if let expected = question.expectedReading,
                               let correction = ReadingAnswer.correction(for: input, expected: expected) {
                                ReadingCorrectionView(correction: correction)
                            }
                        }
                        if let example = question.studyExample {
                            Divider()
                            ExampleLine(example: example, japaneseIdentifier: "quizExample")
                        }
                    }
                    .panel()
                }
            }
            .padding(16)
            .frame(maxWidth: 550)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.top)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            Group {
                if session.result == nil {
                    HStack(spacing: 10) {
                        Button("Не знаю") {
                            readingFocused = false
                            store.answer(nil)
                        }
                        .buttonStyle(StudyButton())
                        .accessibilityIdentifier("quizUnknown")
                        if question.expectedReading != nil {
                            Button("Проверить", action: checkReading)
                                .buttonStyle(StudyButton(filled: true))
                                .disabled(!ReadingAnswer.hasInput(session.readingInput ?? ""))
                                .accessibilityIdentifier("checkReading")
                        }
                    }
                } else {
                    Button("Дальше") { store.advance() }
                        .buttonStyle(StudyButton(filled: true))
                        .accessibilityIdentifier("nextTask")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: 550)
            .frame(maxWidth: .infinity)
            .background(Theme.page)
        }
    }

    private var readingEntry: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Хирагана, катакана или ромадзи")
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
            TextField("Чтение", text: Binding(get: { store.session?.readingInput ?? "" }, set: store.enterReading))
                .font(.title3)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .focused($readingFocused)
                .onSubmit(checkReading)
                .accessibilityIdentifier("readingInput")
        }
        .panel()
    }

    private func checkReading() {
        guard ReadingAnswer.hasInput(store.session?.readingInput ?? "") else { return }
        readingFocused = false
        store.checkReading()
    }

    private func summary(_ session: Session) -> some View {
        let extraLevel: JLPT?
        let title: String
        switch session.source {
        case let .daily(level): (extraLevel, title) = (level, "Дневной план выполнен")
        case let .extra(level): (extraLevel, title) = (level, "Раунд завершён")
        default: (extraLevel, title) = (nil, "Занятие завершено")
        }
        let extra = extraLevel.map { store.planner.extraRound(for: $0, at: Date()) } ?? []
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(title)
                    .font(.system(.title, design: .serif, weight: .semibold))
                VStack(alignment: .leading, spacing: 10) {
                    LabeledContent("Верные ответы", value: session.remembered.formatted())
                    LabeledContent("Ответы к повторению", value: session.repeatCount.formatted())
                    if session.assisted > 0 {
                        LabeledContent("С подсказкой", value: session.assisted.formatted())
                    }
                }
                .panel()
                if let extraLevel, !extra.isEmpty {
                    Button("Ещё один раунд") { store.start(extra, source: .extra(extraLevel)) }
                        .buttonStyle(StudyButton(filled: true))
                        .accessibilityIdentifier("startExtraRound")
                }
                Button("Готово") {
                    store.end()
                    dismiss()
                }
                .buttonStyle(StudyButton(filled: extra.isEmpty))
            }
            .padding(18)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
    }

    private func quizText(_ text: QuizText, prominence: Font.TextStyle, identifier: String = "",
                          subtitleIdentifier: String = "") -> some View {
        let font: Font = text.japanese && text.title.count == 1 && prominence == .largeTitle
            ? .system(size: kanjiSize, design: .serif)
            : .system(prominence, design: text.japanese ? .serif : .default, weight: .medium)
        return VStack(alignment: .leading, spacing: 4) {
            Text(text.title)
                .font(font)
                .environment(\.locale, Locale(identifier: text.japanese ? "ja" : "ru_RU"))
                .accessibilityIdentifier(identifier)
            if !text.subtitle.isEmpty {
                Text(text.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                    .accessibilityIdentifier(subtitleIdentifier)
            }
        }
    }
}

private struct ReadingCorrectionView: View {
    let correction: ReadingCorrection

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(markedReading)
                .font(.title3)
                .environment(\.locale, Locale(identifier: "ja"))
            Text(correction.detail)
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
                .accessibilityIdentifier("readingDiagnostic")
        }
    }

    private var markedReading: AttributedString {
        var mark = AttributedString(correction.highlight)
        mark.foregroundColor = Theme.accent
        mark.backgroundColor = Theme.accent.opacity(0.13)
        return AttributedString(correction.prefix) + mark + AttributedString(correction.suffix)
    }
}

private struct ComparisonFeedback: View {
    @ScaledMetric(relativeTo: .largeTitle) private var glyphSize: CGFloat = 52
    let comparison: KanjiContrast

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { signs }
                VStack(alignment: .leading, spacing: 8) { signs }
            }
            Text(comparison.note)
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
                .accessibilityIdentifier("comparisonNote")
        }
    }

    private var signs: some View {
        ForEach(comparison.signs) { sign in
            let size = glyphSize + 20
            let area = area(for: sign.region)
            ZStack {
                RoundedRectangle(cornerRadius: 11).fill(Theme.page)
                RoundedRectangle(cornerRadius: 4)
                    .fill(Theme.accent.opacity(0.20))
                    .frame(width: size * area.width, height: size * area.height)
                    .position(x: size * area.midX, y: size * area.midY)
                    .accessibilityHidden(true)
                Text(sign.glyph)
                    .font(.system(size: glyphSize, design: .serif))
                    .environment(\.locale, Locale(identifier: "ja"))
            }
            .frame(width: size, height: size)
        }
    }

    private func area(for region: KanjiContrast.Region) -> CGRect {
        switch region {
        case .inner: CGRect(x: 0.24, y: 0.37, width: 0.52, height: 0.33)
        case .upper: CGRect(x: 0.22, y: 0.15, width: 0.56, height: 0.27)
        case .upperBar: CGRect(x: 0.16, y: 0.32, width: 0.68, height: 0.19)
        case .lowerBar: CGRect(x: 0.15, y: 0.64, width: 0.70, height: 0.23)
        case .upperRight: CGRect(x: 0.55, y: 0.13, width: 0.32, height: 0.26)
        case .lowerRight: CGRect(x: 0.56, y: 0.53, width: 0.29, height: 0.28)
        }
    }
}

private struct QuizChoices: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let question: QuizQuestion
    let selected: Int?
    let answered: Bool
    let choose: (Int) -> Void

    var body: some View {
        let grid = question.glyphChoices && !typeSize.isAccessibilitySize
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: grid ? 2 : 1), spacing: 10) {
            ForEach(question.choices.indices, id: \.self) { index in
                let option = question.choices[index]
                let correct = answered && index == question.correctIndex
                let wrong = answered && selected == index && !correct
                let outline = correct ? Theme.success : wrong ? Theme.accent : Theme.line

                Button {
                    choose(index)
                } label: {
                    HStack(spacing: 8) {
                        VStack(alignment: grid ? .center : .leading, spacing: 3) {
                            Text(option.title)
                                .font(.system(grid ? .largeTitle : .body, design: option.japanese ? .serif : .default,
                                              weight: .medium))
                                .environment(\.locale, Locale(identifier: option.japanese ? "ja" : "ru_RU"))
                            if !option.subtitle.isEmpty {
                                Text(option.subtitle)
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.muted)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: grid ? .center : .leading)
                        if correct || wrong {
                            Image(systemName: correct ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(outline)
                                .accessibilityHidden(true)
                        }
                    }
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 15)
                    .padding(.vertical, grid ? 12 : 9)
                    .frame(minHeight: grid ? 83 : 55)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
                    .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(outline, lineWidth: correct || wrong ? 2 : 1) }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(answered)
                .accessibilityLabel([option.title, option.subtitle].nonemptyUnique.joined(separator: " · "))
                .accessibilityValue(correct ? "Правильный ответ" : wrong ? "Ваш ответ" : "")
                .accessibilityIdentifier("quizChoice-\(index)")
            }
        }
    }
}
