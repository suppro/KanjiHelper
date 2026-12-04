import SwiftUI

struct CoverageBar: View {
    let coverage: CardCoverage
    var height: CGFloat = 7

    var body: some View {
        GeometryReader { geometry in
            let scale = geometry.size.width / CGFloat(max(1, coverage.total))
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.line)
                HStack(spacing: 0) {
                    Rectangle().fill(Theme.known).frame(width: scale * CGFloat(coverage.known))
                    Rectangle().fill(Theme.success).frame(width: scale * CGFloat(coverage.established))
                    Rectangle().fill(Theme.accent.opacity(0.55)).frame(width: scale * CGFloat(coverage.learning))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .clipShape(Capsule())
            }
            .clipShape(Capsule())
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

struct CollectionProgressLabel: View {
    let coverage: CardCoverage
    var prominent = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            CoverageBar(coverage: coverage, height: prominent ? 9 : 5)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { numbers }
                VStack(alignment: .leading, spacing: 4) { numbers }
            }
            .font(prominent ? .subheadline : .caption)
        }
        .accessibilityElement(children: .combine)
    }

    private var numbers: some View {
        Group {
            Text("\(coverage.mastered) из \(coverage.total) освоено")
                .foregroundStyle(Theme.ink)
                .monospacedDigit()
            if coverage.learning > 0 {
                Text("\(coverage.learning) в работе")
                    .foregroundStyle(Theme.muted)
                    .monospacedDigit()
            }
        }
    }
}

struct CollectionRow: View {
    let title: String
    var detail = ""
    let coverage: CardCoverage
    var symbol: String?
    var prominent = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 34, height: 34)
                    .background(Theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 7) {
                Text(title)
                    .font(prominent ? .headline : .body.weight(.semibold))
                if !detail.isEmpty {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                }
                CollectionProgressLabel(coverage: coverage, prominent: prominent)
            }
        }
        .padding(.vertical, prominent ? 6 : 4)
    }
}

struct UnitProgressPanel: View {
    let title: String
    let coverage: CardCoverage

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            CollectionProgressLabel(coverage: coverage, prominent: true)
                .accessibilityIdentifier("unitProgress")
        }
        .panel()
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
    }
}

struct MasteredCardsFilter: View {
    @Binding var hidesMastered: Bool

    var body: some View {
        Button {
            hidesMastered.toggle()
        } label: {
            HStack {
                Text("Скрыть освоенные")
                Spacer()
                Image(systemName: hidesMastered ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(hidesMastered ? Theme.success : Theme.muted)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityAddTraits(hidesMastered ? .isSelected : [])
        .accessibilityIdentifier("hideMasteredCards")
    }
}
