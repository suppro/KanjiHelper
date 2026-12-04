import SwiftUI

extension CardStatus {
    var tint: Color {
        switch self {
        case .new: Theme.muted
        case .learning: Theme.accent
        case .established: Theme.success
        case .known: Theme.known
        }
    }

    var symbol: String {
        switch self {
        case .new: "circle"
        case .learning: "circle.lefthalf.filled"
        case .established: "checkmark.circle.fill"
        case .known: "checkmark.seal.fill"
        }
    }
}

struct KnownCardControl: View {
    @Environment(StudyStore.self) private var store
    let card: LearningCard

    var body: some View {
        let known = store.state.isKnown(card)
        Button {
            store.setKnown(card, known: !known)
        } label: {
            HStack {
                Label(known ? "Вернуть в занятия" : "Отметить «Уже знаю»",
                      systemImage: known ? "arrow.uturn.backward" : CardStatus.known.symbol)
                Spacer()
                if known {
                    Text("Уже знаю")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.known)
                }
            }
        }
        .accessibilityIdentifier("knownToggle")
    }
}

struct CardStatusBadge: View {
    let status: CardStatus

    var body: some View {
        Image(systemName: status.symbol)
            .foregroundStyle(status.tint)
            .accessibilityLabel(status.title)
    }
}

struct ExampleLine: View {
    let example: WordExample
    var japaneseIdentifier = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(example.japanese)
                .environment(\.locale, Locale(identifier: "ja"))
                .accessibilityIdentifier(japaneseIdentifier)
            if !example.translation.isEmpty {
                Text(example.translation).font(.subheadline).foregroundStyle(Theme.muted)
            }
            if example.source.hasPrefix("Tatoeba"), let url = attributionURL {
                Link("\(example.source) · CC BY 2.0 FR", destination: url)
                    .font(.caption2)
            } else if !example.source.isEmpty {
                Text(example.source).font(.caption2).foregroundStyle(Theme.muted)
            }
        }
    }

    private var attributionURL: URL? {
        if let sentence = example.source.firstMatch(of: /JP №(\d+)/) {
            return URL(string: "https://tatoeba.org/ja/sentences/show/\(sentence.1)")
        }
        return URL(string: "https://tatoeba.org")
    }
}
