import SwiftUI
import UIKit

enum Theme {
    static let accent = adaptive(0x9C392C, 0xFF9D87)
    static let ink = adaptive(0x1D2E32, 0xE2EBE9)
    static let muted = adaptive(0x526365, 0xA2B2B3)
    static let page = adaptive(0xF4F3ED, 0x151E21)
    static let surface = adaptive(0xFFFEF9, 0x202B2F)
    static let line = adaptive(0xD9DFD9, 0x3B4B4C)
    static let success = adaptive(0x266551, 0x87DABD)
    static let known = adaptive(0x365787, 0xAFC8FF)
    static let dark = Color(red: 0.08, green: 0.18, blue: 0.20)
    static let lightOnDark = Color(red: 0.95, green: 0.95, blue: 0.90)
    static let blush = Color(red: 1, green: 0.72, blue: 0.61)

    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 255) / 255,
                           green: CGFloat((hex >> 8) & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }
}

struct StudyButton: ButtonStyle {
    var filled = false
    var height: CGFloat = 46

    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: height)
            .padding(.horizontal, 10)
            .foregroundStyle(filled ? Theme.lightOnDark : Theme.ink)
            .background(filled ? Theme.dark : Theme.surface, in: RoundedRectangle(cornerRadius: 13))
            .overlay {
                if !filled {
                    RoundedRectangle(cornerRadius: 13).strokeBorder(Theme.line)
                }
            }
            .opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : 0.45)
    }
}

struct Panel: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 17))
            .overlay {
                RoundedRectangle(cornerRadius: 17).strokeBorder(Theme.line)
            }
    }
}

extension View {
    func panel() -> some View { modifier(Panel()) }
    func studyBackground() -> some View {
        background(Theme.page.ignoresSafeArea())
            .foregroundStyle(Theme.ink)
    }
}

struct LevelPicker: View {
    let selection: Binding<JLPT>

    var body: some View {
        Picker("Уровень JLPT", selection: selection) {
            ForEach(JLPT.allCases) { level in
                Text(level.rawValue).tag(level)
            }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("levelPicker")
    }
}

struct LessonRow: View {
    let title: String
    var detail = ""
    var note = ""
    var japanese = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(japanese ? .title3.weight(.medium) : .body.weight(.medium))
            if !detail.isEmpty {
                Text(detail).font(.subheadline).foregroundStyle(Theme.muted)
            }
            if !note.isEmpty {
                Text(note).font(.footnote).foregroundStyle(Theme.muted)
            }
        }
        .padding(.vertical, 4)
    }
}
