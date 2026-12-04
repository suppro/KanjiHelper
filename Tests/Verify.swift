import Foundation

@main
enum Verify {
    static func main() throws {
        let resources = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let catalog = try Catalog.load(from: resources)
        try catalogChecks(catalog)
        try minnaChecks(catalog)
        try quizChecks(catalog)
        try typedReadingChecks(catalog)
        try studyChecks(catalog)
        try continuationChecks(catalog)
        try knownCardChecks(catalog)
        try migrationCheck(catalog)
        print("Проверки каталога, квизов, расписания, сохранения и миграции пройдены.")
    }

    private static func catalogChecks(_ catalog: Catalog) throws {
        try require(catalog.kanji.count == 451 && catalog.words.count == 2472, "Количество карточек")
        try require(catalog.pages(in: .n4).map(\.id.number) == Array(1...55), "Страницы N4")
        try require(catalog.pages(in: .n5).map(\.id.number) == Array(1...31), "Страницы N5")

        for word in catalog.words {
            for page in word.pages {
                try require(catalog.page(page)?.words.contains { $0.id == word.id } == true,
                            "Все привязки слова \(word.spelling)")
            }
        }
        for card in catalog.kanji {
            for page in card.pages {
                try require(catalog.page(page)?.kanji.contains { $0.id == card.id } == true,
                            "Все привязки кандзи \(card.glyph)")
            }
        }

        let n4 = PageID(level: .n4, number: 1)
        let n5 = PageID(level: .n5, number: 1)
        let word = try unwrap(catalog.words.first { $0.spelling == "医者" }, "Слово 医者")
        try require(word.masked(with: "医") == "□者" && word.reading == "いしゃ", "Задание с пропуском")
        try require(word.translations == ["врач"] && word.examples.contains("父は医者です。"), "Исходные данные 医者")
        try require(word.linkedKanji == ["医"] && word.components == ["医", "者"], "Разные связи слова")
        try require(catalog.linkedWords(for: "医").contains { $0.id == word.id }, "Обратная связь со словом")
        try require(catalog.linkedWords(for: "者").allSatisfy { $0.id != word.id }, "Связь по полю карточки")
        try require(catalog.page(n4)?.kanji.contains { $0.glyph == "者" } == true, "Страница составного знака")
        try require(catalog.page(n5)?.kanji.contains { $0.glyph == "医" } == false, "Раздельная нумерация")

        let multi = try unwrap(catalog.words.first { Set($0.pages.map(\.level)).count == 2 }, "Слово на двух уровнях")
        try require(multi.pages.count >= 2, "Привязки слова между уровнями")
        try require(catalog.searchableWords("ВРАЧ", level: .n4).contains { $0.id == word.id }, "Поиск перевода")
        try require(catalog.searchableWords("イシャ", level: nil).contains { $0.id == word.id }, "Поиск чтения")
        try require(catalog.searchableWords("医", level: .n4).contains { $0.id == word.id }, "Поиск по знаку")
        let otherReading = WordCard(spelling: "医者", reading: "い", entries: word.entries)
        try require(otherReading.id != word.id, "Отдельные карточки для разных чтений")
    }


    private static func minnaChecks(_ catalog: Catalog) throws {
        try require(catalog.minnaLessons(in: .n5).map(\.id.number) == Array(1...25), "Minna I соответствует N5")
        try require(catalog.minnaLessons(in: .n4).map(\.id.number) == Array(26...50), "Minna II соответствует N4")
        let refs = catalog.words.flatMap(\.entries).compactMap(\.minna)
        try require(refs.count == 2156 && refs.filter { $0.lesson.level == .n5 }.count == 1023,
                    "Все строки Minna с правильными уровнями")
        try require(catalog.words.filter { word in
            word.entries.contains { $0.minna != nil } && word.entries.contains { $0.minna == nil }
        }.count == 411, "Общие карточки с прежним учебником")

        let first = MinnaLessonID(level: .n5, number: 1)
        let minna = try unwrap(catalog.minnaLesson(first), "Первый урок")
        try require(minna.words.prefix(3).map(\.spelling) == ["わたし", "わたしたち", "あなた"], "Порядок слов в уроке")
        let wordID = "医者\u{1F}いしゃ"
        let shared = try unwrap(minna.words.first { $0.id == wordID }, "Общая карточка врача")
        let minnaEntry = try unwrap(shared.entries.first { $0.minna?.lesson == first }, "Источник Minna")
        try require(minnaEntry.pages.isEmpty && minnaEntry.minna?.pdfPages == [3], "Страницы двух учебников отделены")
        try require(shared.pages.contains(PageID(level: .n4, number: 1)), "Сохранены старые страницы")
        let builder = QuizBuilder(catalog: catalog)
        let review = ReviewKey(skill: .reading, cardID: wordID)
        let old = try unwrap(builder.question(for: StudyTask(key: review, page: PageID(level: .n4, number: 1))),
                             "Квиз из первой базы")
        let lesson = try unwrap(builder.question(for: StudyTask(key: review, lesson: first)), "Квиз Minna")
        try require(old.example == "父は医者です。" && lesson.example == "彼は医者になるために猛勉強した。",
                    "Источник вопроса учитывает урок")
        try require(lesson.exampleTranslation?.contains("врачом") == true &&
                    lesson.exampleSource?.contains("110060") == true, "Перевод примера и атрибуция")
        let plan = StudyPlanner(catalog: catalog, state: LearnerState()).daily(at: Date())
        try require(plan.tasks.contains { $0.lesson == first }, "Minna входит в ежедневный план")
    }

    private static func quizChecks(_ catalog: Catalog) throws {
        let page = PageID(level: .n4, number: 1)
        let planner = StudyPlanner(catalog: catalog, state: LearnerState())
        let kanji = try unwrap(catalog.kanjiByID["医"], "Карточка 医")
        let tasks = planner.kanjiTasks(kanji, page: page)
        let builder = QuizBuilder(catalog: catalog)

        let meaning = try unwrap(builder.question(for: tasks[0]), "Значение по знаку")
        let meaningAnswer = try correctChoice(meaning)
        try require(meaning.prompt.title == "医" && !meaning.glyphChoices, "Вопрос показывает знак")
        try require(meaningAnswer.title == "медицина, врач", "Значение из таблицы")
        let recognition = try unwrap(builder.question(for: tasks[1]), "Знак по значению")
        let recognized = try correctChoice(recognition)
        try require(recognition.glyphChoices && recognized.title == "医",
                    "Выбор знака по значению")

        let word = try unwrap(catalog.wordsByID["医者\u{1F}いしゃ"], "Карточка 医者")
        let context = try unwrap(planner.contextTask(word, glyph: "医", page: page), "Связь слова и кандзи")
        let contextQuestion = try unwrap(builder.question(for: context), "Контекстный квиз")
        try require(contextQuestion.prompt.title == "□者" && contextQuestion.prompt.subtitle == "いしゃ · врач",
                    "Подсказка и пропуск в слове")
        let contextAnswer = try correctChoice(contextQuestion)
        try require(contextAnswer.title == "医", "Кандзи в слове")
        try require(planner.contextTask(word, glyph: "者", page: page) == nil, "Контекст требует связи из таблицы")

        let wordTasks = planner.wordTasks(word, page: page)
        let reading = try unwrap(builder.question(for: wordTasks[0]), "Чтение и перевод")
        let readingChoice = try correctChoice(reading)
        try require(readingChoice == QuizText(title: "いしゃ", subtitle: "врач", japanese: true),
                    "Чтение и перевод в ответе")
        try require(reading.example == "父は医者です。", "Пример в обратной связи")
        let recall = try unwrap(builder.question(for: wordTasks[1]), "Слово по переводу")
        let recalled = try correctChoice(recall)
        try require(recall.prompt.title == "врач" && recalled.title == "医者",
                    "Выбор написания по переводу")

        let plusContext = try unwrap(wordTasks.first { $0.key.skill == .sentence }, "Квиз из примера")
        let gap = try unwrap(builder.question(for: plusContext), "Пропуск в предложении")
        let filled = try correctChoice(gap)
        try require(gap.prompt.title == "父は［　］です。" && gap.example == "父は医者です。" && filled.title == "医者",
                    "Маскируется только слово в примере")

        let pair = try unwrap(builder.question(for: StudyTask(key: ReviewKey(skill: .similarKanji, cardID: "士"))),
                              "Квиз на похожие знаки")
        let contrasted = try correctChoice(pair)
        try require(Set(pair.choices.map(\.title)) == ["土", "士"] && contrasted.title == "士",
                    "Выбор по значению из пары знаков")
        try require(pair.comparison?.signs.map(\.region) == [.lowerBar, .upperBar],
                    "В обратной связи выделены нужные детали пары")

        let allTasks = catalog.kanji.flatMap { planner.kanjiTasks($0, page: $0.pages.first) }
            + catalog.words.flatMap { planner.wordTasks($0, page: $0.pages.first) }
        for task in allTasks {
            let question = try unwrap(builder.question(for: task), "Квиз для \(task.key.cardID)")
            if task.key.skill == .typedReading {
                let expected = try unwrap(question.expectedReading, "Ожидаемое чтение")
                try require(ReadingAnswer.matches(expected, expected: expected), "Чтение из источника принимается")
                try require(question.choices.isEmpty && question.correctIndex == nil, "Квиз с вводом без вариантов")
                continue
            }
            let labels = question.choices.map { "\($0.title)\u{1F}\($0.subtitle)" }
            let count = task.key.skill == .similarKanji ? 2 : 4
            try require(labels.count == count && Set(labels).count == count, "Разные варианты")
            _ = try correctChoice(question)
        }
    }

    private static func typedReadingChecks(_ catalog: Catalog) throws {
        let accepted: [(String, String)] = [
            (" い しゃ ", "いしゃ"), ("イシャ", "いしゃ"), ("ｲｼｬ", "いしゃ"),
            ("ＩＳＨＡ", "いしゃ"), ("byouki", "びょうき"), ("byōki", "びょうき"),
            ("がっこう", "がっこう"), ("gakkō", "がっこう"), ("しょく", "～しょく"),
            ("kōnai", "こうない"), ("sukī jō", "スキーじょう"), ("raamen’ya", "ラーメンや"),
            ("onna", "おんな"), ("shin’you", "しんよう"), ("tsuzuku", "つづく"),
            ("しろ", "[お]しろ"), ("おしろ", "[お]しろ"), ("だします", "だします [てがみを〜]"),
            ("pun", "〜ふん(〜ぷん)"), ("しゅじん", "おっと / しゅじん"),
        ]
        for (input, expected) in accepted {
            try require(ReadingAnswer.matches(input, expected: expected), "Принимается \(input) для \(expected)")
        }
        try require(!ReadingAnswer.supportsTyping("東京ディズニーランド") && !ReadingAnswer.supportsTyping("CD"),
                    "Ввод чтения требует чтения из источника")
        for (input, expected) in [("", "いしゃ"), ("~", "いしゃ"), ("医者", "いしゃ"), ("ша", "いしゃ"),
                                  ("sha", "いしゃ"), ("byoki", "びょうき"), ("gakou", "がっこう"),
                                  ("shin'you", "しにょう"), ("いしや", "いしゃ")] {
            try require(!ReadingAnswer.matches(input, expected: expected), "Отклоняется \(input) для \(expected)")
        }
        let short = try unwrap(ReadingAnswer.correction(for: "byoki", expected: "びょうき"), "Долгота гласного")
        try require(short.prefix == "びょ" && short.highlight == "う" && short.suffix == "き"
                    && short.detail.contains("долгого"), "Подсвечен гласный, который был пропущен")
        let geminate = try unwrap(ReadingAnswer.correction(for: "gakou", expected: "がっこう"), "Маленькое っ")
        try require(geminate.highlight == "っ" && geminate.detail.contains("удваивает"), "Подсвечено маленькое っ")
        let nasal = try unwrap(ReadingAnswer.correction(for: "しよう", expected: "しんよう"), "Знак ん")
        try require(nasal.highlight == "ん" && nasal.detail.contains("пропущено"), "Подсвечено пропущенное ん")
        let small = try unwrap(ReadingAnswer.correction(for: "イシヤ", expected: "いしゃ"), "Маленькое ゃ")
        try require(small.highlight == "ゃ" && small.detail.contains("маленькое"), "Подсвечен размер знака")
        try require(ReadingAnswer.correction(for: "gakkō", expected: "がっこう") == nil, "Верный ввод без исправлений")

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("progress.json")
        let store = try StudyStore(catalog: catalog, url: url)
        let wordID = "医者\u{1F}いしゃ"
        let typed = ReviewKey(skill: .typedReading, cardID: wordID)
        let recognition = ReviewKey(skill: .reading, cardID: wordID)
        let now = Date()
        store.start([StudyTask(key: typed)], source: .practice)
        store.checkReading(at: now)
        try require(store.session?.result == nil, "Пустой ответ не оценивается")
        store.enterReading("ish")
        let restored = try StudyStore(catalog: catalog, url: url)
        try require(restored.session?.readingInput == "ish", "Черновик переживает перезапуск")
        restored.checkReading(at: now)
        try require(restored.state.reviews[typed]?.mistakes == 1, "Ошибка учитывается отдельно")
        try require(restored.state.reviews[recognition] == nil, "Выбор ответа не затронут")
        try require(restored.session?.question?.explanation.title == "いしゃ", "Обратная связь показывает чтение")
        restored.advance()
        try require(restored.session?.readingInput == nil, "Повторное задание открывается с пустым полем")
        restored.enterReading("isha")
        restored.checkReading(at: now)
        try require(restored.state.reviews[typed]?.remembered == 1, "Верный ввод увеличивает интервал")
    }

    private static func continuationChecks(_ catalog: Catalog) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("progress.json")
        let store = try StudyStore(catalog: catalog, url: url)
        let now = Date()
        let today = store.planner.today(at: now)
        try require(today.source == .daily(.n5), "Дневной план открыт")
        store.start(today.tasks, source: today.source)
        for _ in today.tasks {
            let question = try unwrap(store.session?.question, "Следующее задание плана")
            if let expected = question.expectedReading {
                store.enterReading(expected)
                store.checkReading(at: now)
            } else {
                store.answer(question.correctIndex, at: now)
            }
            store.advance(at: now)
        }
        try require(store.session?.complete == true, "Дневное занятие завершено")
        let extra = store.planner.today(at: now)
        try require(extra.dailyCompleted && extra.source == .extra(.n5), "Следующий раунд доступен после плана")
        try require(extra.tasks.count == 10, "Короткий дополнительный раунд")
        store.start(extra.tasks, source: extra.source)
        store.answer(nil, at: now)

        let reopened = try StudyStore(catalog: catalog, url: url)
        try require(reopened.session?.source == .extra(.n5) && reopened.session?.result == .again,
                    "Дополнительный раунд возобновляется")
        try require(reopened.planner.today(at: now).dailyCompleted, "Отметка о плане сохранена")
        let tomorrow = try unwrap(Calendar.current.date(byAdding: .day, value: 1, to: now), "Завтра")
        try require(reopened.planner.today(at: tomorrow).source == .daily(.n5), "На новый день открывается план")
        let progress = StudyProgress(catalog: catalog, state: reopened.state)
        try require(progress.week(ending: now).last?.activity.correct == today.tasks.count &&
                    progress.week(ending: now).last?.activity.needsReview == 1, "График считает реальные ответы")
        try require(progress.kanji.practiced >= 3 && progress.kanji.established == 0, "Покрытие и закрепление различаются")

        var finishedDeck = LearnerState()
        var review = ReviewRecord(firstReviewed: now, due: now)
        review.apply(.remembered, at: now)
        let tasks = catalog.pages(in: .n5).flatMap {
            store.planner.pageTasks($0, includeKanji: true, includeWords: true)
        } + catalog.minnaLessons(in: .n5).flatMap { lesson in
            lesson.words.flatMap { store.planner.wordTasks($0, lesson: lesson.id) }
        }
        for task in tasks { finishedDeck.reviews[task.key] = review }
        let fallback = StudyPlanner(catalog: catalog, state: finishedDeck).today(at: now)
        try require(fallback.source == .extra(.n5) && fallback.tasks.count == 10,
                    "Раунд доступен, когда сроки ещё не наступили и новых карточек нет")
    }

    private static func knownCardChecks(_ catalog: Catalog) throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("state.json")
        let store = try StudyStore(catalog: catalog, url: url)
        let now = Date()
        let word = try unwrap(catalog.wordsByID["医者\u{1F}いしゃ"], "Карточка из обеих баз")
        let wordKey = ReviewKey(skill: .reading, cardID: word.id)
        let n4 = PageID(level: .n4, number: 1)
        let minna = try unwrap(catalog.minnaLesson(MinnaLessonID(level: .n5, number: 1)), "Первый урок")
        let kanji = try unwrap(catalog.kanjiByID["医"], "Карточка знака")
        let task = StudyTask(key: wordKey, page: n4)
        store.start([task], source: .page(n4))
        store.answer(store.session?.question?.correctIndex, at: now)
        let due = try unwrap(store.state.reviews[wordKey]?.due, "График до отметки")
        store.end()
        store.start([StudyTask(key: wordKey, lesson: minna.id)] + store.planner.kanjiTasks(kanji),
                    source: .minna(minna.id))
        store.setKnown(.word(word.id), known: true, at: now)
        try require(store.session?.current?.key.card == .kanji(kanji.id), "Знакомое слово сразу пропущено")
        try require(store.planner.wordTasks(word, page: n4).isEmpty, "Слово пропущено в исходном учебнике")
        try require(store.planner.wordTasks(word, lesson: minna.id).isEmpty, "Слово пропущено в Minna")
        try require(store.state.reviews[wordKey]?.due == due, "Отметка сохраняет расписание")
        store.setKnown(.kanji(kanji.id), known: true, at: now)
        try require(store.session?.complete == true, "Оставшиеся квизы знакомого знака сняты")
        try require(store.state.reviews.keys.filter { $0.skill.isKanjiQuiz }.isEmpty, "Отметка не добавляет ответов")
        try require(!store.planner.daily(at: now.addingTimeInterval(90_000)).tasks.contains { $0.key.card == .word(word.id) },
                    "Известные слова не появляются в повторениях")

        let reopened = try StudyStore(catalog: catalog, url: url)
        let progress = StudyProgress(catalog: catalog, state: reopened.state)
        try require(progress.kanjiStatus(kanji) == .known && progress.wordStatus(word) == .known,
                    "Отметки переживают перезапуск")
        try require(progress.kanji.known == 1 && progress.words.known == 1, "Таблица и общий прогресс согласованы")
        let sharedInTwoCourses = progress.coverage(words: [word, word])
        try require(sharedInTwoCourses.total == 1 && sharedInTwoCourses.mastered == 1 &&
                    sharedInTwoCourses.stage == .mastered, "Совпадающее слово считается один раз")
        let minnaCoverage = progress.coverage(words: minna.words)
        try require(minnaCoverage.mastered == 1 && minnaCoverage.stage == .learning, "Освоение урока Minna")
        let page = try unwrap(catalog.page(n4), "Первая страница N4")
        try require(progress.coverage(kanji: page.kanji, words: page.words).mastered == 2,
                    "Те же отметки отражаются на исходных страницах")
        reopened.setKnown(.word(word.id), known: false)
        try require(reopened.planner.canRun(task) && reopened.state.reviews[wordKey]?.due == due,
                    "Снятие отметки возвращает карточку со старым графиком")
        let afterUndo = StudyProgress(catalog: catalog, state: reopened.state).coverage(words: minna.words)
        try require(afterUndo.mastered == 0 && afterUndo.learning == 1 && afterUndo.stage == .learning,
                    "Снятие отметки обновляет прогресс урока")
    }

    private static func studyChecks(_ catalog: Catalog) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("progress.json")
        let store = try StudyStore(catalog: catalog, url: url)
        let date = Date()
        store.setLevel(.n4)
        let initial = store.planner.daily(at: date)
        try require(initial.newKanji == 3 && initial.tasks.count <= 16, "Размер занятия")
        try require(initial.tasks.prefix(3).map(\.key.cardID) == ["医", "薬", "病"], "Порядок новых знаков")
        try require(initial.tasks.contains { $0.key == ReviewKey(skill: .recognition, cardID: "医") },
                    "В ежедневном занятии два направления")
        store.start(initial.tasks, source: .daily(.n4))
        let first = try unwrap(store.session?.current, "Первое задание")
        let quiz = try unwrap(store.session?.question, "Варианты ответа")
        let reopened = try StudyStore(catalog: catalog, url: url)
        try require(reopened.session?.question == quiz && reopened.session?.current == first, "Варианты после перезапуска")
        let correctPosition = try unwrap(quiz.correctIndex, "Правильный вариант")
        let wrong = (correctPosition + 1) % quiz.choices.count
        reopened.answer(wrong, at: date)

        let result = try StudyStore(catalog: catalog, url: url)
        try require(result.session?.selectedChoice == wrong && result.session?.result == .again, "Сохранение ошибки")
        try require(result.session?.tasks[4].key == first.key, "Повтор через три задания")
        let nextPlan = result.planner.daily(at: date.addingTimeInterval(700))
        try require(nextPlan.tasks.first?.key == first.key && nextPlan.newKanji == 2, "Приоритет и суточный лимит")
        try require(result.state.reviews[first.key]?.interval == 600, "Интервал после ошибки")

        result.end()
        let word = try unwrap(catalog.wordsByID["医者\u{1F}いしゃ"], "Карточка слова")
        let vocabulary = result.planner.wordTasks(word)
        result.start(vocabulary, source: .practice)
        let correct = try unwrap(result.session?.question?.correctIndex, "Правильный вариант")
        result.answer(correct, at: date)
        result.answer(correct, at: date)
        try require(result.state.reviews[vocabulary[0].key]?.remembered == 1, "Однократная оценка")
        try require(result.state.reviews[vocabulary[1].key] == nil, "Отдельное расписание направлений")
        try require(result.state.reviews[first.key]?.mistakes == 1, "Слова и кандзи оцениваются независимо")
        result.advance()
        result.answer(nil, at: date)
        try require(result.state.reviews[vocabulary[1].key]?.lastGrade == .again, "Оценка ответа «Не знаю»")
    }

    private static func migrationCheck(_ catalog: Catalog) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("progress.json")
        let date = Date()
        let page = PageID(level: .n4, number: 1)
        let oldWriting = ReviewKey(skill: .legacyWriting, cardID: "医")
        let reading = ReviewKey(skill: .reading, cardID: "医者\u{1F}いしゃ")
        var record = ReviewRecord(firstReviewed: date, due: date)
        record.apply(.remembered, at: date)
        let legacy = LearnerState(level: .n4, reviews: [oldWriting: record, reading: record],
                                  dailyIntroductions: ["医": date],
                                  session: Session(source: .page(page), tasks: [
                                      StudyTask(key: oldWriting, page: page),
                                      StudyTask(key: reading, page: page)
                                  ]))
        var json = try unwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(legacy)) as? [String: Any],
                              "Старое сохранение")
        var oldSession = try unwrap(json["session"] as? [String: Any], "Старая сессия")
        oldSession["strokes"] = [[["x": 0.5, "y": 0.4]]]
        oldSession["hintUsed"] = true
        oldSession["revealed"] = false
        json["session"] = oldSession
        try JSONSerialization.data(withJSONObject: json).write(to: url)

        let migrated = try StudyStore(catalog: catalog, url: url)
        try require(migrated.state.level == .n4 && migrated.state.reviews[reading]?.remembered == 1, "Прогресс слов")
        try require(migrated.state.reviews[reading]?.due == record.due, "Срок повторения перенесён")
        try require(migrated.state.practicedKanji.isEmpty && migrated.planner.daily(at: date).newKanji == 3,
                    "Квизы кандзи начинают собственное расписание")
        try require(migrated.session?.current?.key == reading && migrated.session?.question?.prompt.title == "医者",
                    "Оставшееся занятие открывается как квиз")
        let reopened = try StudyStore(catalog: catalog, url: url)
        try require(reopened.session?.question == migrated.session?.question, "Перенесённый квиз сохраняет варианты")
    }

    private static func correctChoice(_ question: QuizQuestion) throws -> QuizText {
        let index = try unwrap(question.correctIndex, "Индекс правильного варианта")
        try require(question.choices.indices.contains(index), "Правильный вариант выбран")
        return question.choices[index]
    }

    private static func require(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        if !condition() { throw Failure(message: message) }
    }

    private static func unwrap<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw Failure(message: message) }
        return value
    }

    private struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }
}
