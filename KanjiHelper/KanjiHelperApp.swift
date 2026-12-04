import SwiftUI

@main
struct KanjiHelperApp: App {
    @Environment(\.scenePhase) private var scenePhase
    private let startup: Result<StudyStore, Error>

    init() {
        startup = Result {
            guard let resources = Bundle.main.resourceURL else { throw CocoaError(.fileNoSuchFile) }
            let catalog = try Catalog.load(from: resources)
            var support = try FileManager.default.url(for: .applicationSupportDirectory,
                                                       in: .userDomainMask, appropriateFor: nil, create: true)
            #if DEBUG
            if let identifier = ProcessInfo.processInfo.environment["KANJIHELPER_TEST_STATE"],
               let testID = UUID(uuidString: identifier) {
                support = support.appendingPathComponent("UITests").appendingPathComponent(testID.uuidString)
            }
            #endif
            return try StudyStore(catalog: catalog, url: support.appendingPathComponent("Учёба/progress.json"))
        }
    }

    var body: some Scene {
        WindowGroup {
            switch startup {
            case let .success(store):
                MainTabs()
                    .environment(store)
                    .environment(\.locale, Locale(identifier: "ru_RU"))
                    .tint(Theme.accent)
                    .onChange(of: scenePhase) { _, phase in
                        if phase == .background && store.saveError != nil { store.save() }
                    }
            case let .failure(error):
                ContentUnavailableView("Не удалось открыть приложение",
                                       systemImage: "exclamationmark.triangle",
                                       description: Text(error.localizedDescription))
            }
        }
    }
}

struct MainTabs: View {
    @Environment(StudyStore.self) private var store
    @State private var showingSession = false
    @State private var selection = Tab.today
    @State private var pendingSession: ([StudyTask], SessionSource)?

    private enum Tab { case today, textbook, progress }

    var body: some View {
        TabView(selection: $selection) {
            NavigationStack {
                TodayView {
                    if store.session?.complete == false {
                        showingSession = true
                    } else {
                        let plan = store.planner.today(at: Date())
                        start(plan.tasks, source: plan.source)
                    }
                } openTextbook: {
                    selection = .textbook
                } practice: { tasks in
                    start(tasks, source: .practice)
                }
                .catalogDestinations(start: start)
            }
            .tabItem { Label("Сегодня", systemImage: "sun.max") }
            .tag(Tab.today)

            NavigationStack {
                TextbookView()
                    .catalogDestinations(start: start)
            }
            .tabItem { Label("Учебник", systemImage: "books.vertical") }
            .tag(Tab.textbook)

            NavigationStack {
                ProgressScreen()
                    .catalogDestinations(start: start)
            }
            .tabItem { Label("Прогресс", systemImage: "chart.bar.xaxis") }
            .tag(Tab.progress)
        }
        .fullScreenCover(isPresented: $showingSession) {
            NavigationStack {
                SessionScreen()
            }
        }
        .alert("Есть незавершённое занятие", isPresented: Binding(
            get: { pendingSession != nil },
            set: { if !$0 { pendingSession = nil } }
        ), presenting: pendingSession) { tasks, source in
            Button("Продолжить сохранённое") { showingSession = true }
            Button("Начать новое занятие", role: .destructive) {
                store.end()
                store.start(tasks, source: source)
                showingSession = store.session != nil
            }
            Button("Отмена", role: .cancel) {}
        } message: { _, _ in
            Text("При начале нового занятия результаты выполненных заданий сохранятся.")
        }
        .alert("Прогресс не сохранён", isPresented: Binding(
            get: { store.saveError != nil && !showingSession },
            set: { if !$0 { store.saveError = nil } }
        )) {
            Button("Повторить сохранение") { store.save() }
            Button("Закрыть", role: .cancel) { store.saveError = nil }
        } message: {
            Text(store.saveError ?? "")
        }
    }

    private func start(_ tasks: [StudyTask], source: SessionSource) {
        if store.session?.complete == false {
            pendingSession = (tasks, source)
            return
        }
        store.start(tasks, source: source)
        showingSession = store.session != nil
    }
}
