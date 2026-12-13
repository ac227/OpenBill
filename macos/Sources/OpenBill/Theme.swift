import SwiftUI
import OpenBillCore

enum Palette {
    static let ink = Color(red: 7 / 255, green: 16 / 255, blue: 13 / 255)
    static let inkElevated = Color(red: 12 / 255, green: 23 / 255, blue: 19 / 255)
    static let mint = Color(red: 185 / 255, green: 248 / 255, blue: 74 / 255)
    static let cyan = Color(red: 109 / 255, green: 229 / 255, blue: 211 / 255)
    static let orange = Color(red: 253 / 255, green: 186 / 255, blue: 116 / 255)
    static let danger = Color(red: 248 / 255, green: 113 / 255, blue: 113 / 255)
    static let secondaryText = Color.white.opacity(0.45)
    static let tertiaryText = Color.white.opacity(0.28)
}

extension Color {
    init(hex: String) {
        var value = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") { value.removeFirst() }
        var number: UInt64 = 0
        Scanner(string: value).scanHexInt64(&number)
        let red, green, blue: Double
        if value.count == 8 {
            red = Double((number >> 16) & 0xFF) / 255
            green = Double((number >> 8) & 0xFF) / 255
            blue = Double(number & 0xFF) / 255
        } else {
            red = Double((number >> 16) & 0xFF) / 255
            green = Double((number >> 8) & 0xFF) / 255
            blue = Double(number & 0xFF) / 255
        }
        self.init(red: red, green: green, blue: blue)
    }
}

// MARK: - Formatting

enum Format {
    /// Follows the app's interface language, not just the system language.
    static var locale = Locale(identifier: "zh-CN")

    static func money(_ value: Decimal, currency: String) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .currency
        formatter.currencyCode = currency.uppercased()
        let digits = CurrencyCatalog.fractionDigits(for: currency)
        formatter.maximumFractionDigits = digits
        formatter.minimumFractionDigits = digits
        return formatter.string(from: NSDecimalNumber(decimal: value)) ?? "\(value) \(currency)"
    }

    static func plain(_ value: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 6
        formatter.usesGroupingSeparator = false
        return formatter.string(from: NSDecimalNumber(decimal: value)) ?? "\(value)"
    }

    static func percent(_ value: Double) -> String {
        "\(Int(value.rounded()))%"
    }

    static func shortDate(_ date: Date) -> String {
        date.formatted(.dateTime.locale(locale).month().day())
    }

    static func day(_ date: Date) -> String {
        date.formatted(.dateTime.locale(locale).year().month().day())
    }

    static func dateTime(_ date: Date) -> String {
        date.formatted(.dateTime.locale(locale).year().month().day().hour().minute())
    }

    static func monthTitle(_ month: String) -> String {
        let parts = month.split(separator: "-")
        guard parts.count == 2,
              let year = Int(parts[0]),
              let monthValue = Int(parts[1]) else {
            return month
        }
        var components = DateComponents()
        components.year = year
        components.month = monthValue
        components.day = 1
        guard let date = Calendar(identifier: .gregorian).date(from: components) else {
            return month
        }
        return date.formatted(.dateTime.locale(locale).year().month(.wide))
    }
}

// MARK: - Shared styling

struct PanelModifier: ViewModifier {
    var padding: CGFloat = 20

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.white.opacity(0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.18), radius: 24, y: 12)
    }
}

struct Panel<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .panel(padding: 20)
    }
}

extension View {
    func panel(padding: CGFloat = 20) -> some View {
        modifier(PanelModifier(padding: padding))
    }

    func fieldBackground() -> some View {
        padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(0.055))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
            )
    }
}

struct FieldLabel: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(LocalizedStringKey(text))
            .font(.system(size: 11, weight: .semibold))
            .tracking(1.4)
            .foregroundStyle(Palette.secondaryText)
            .textCase(.uppercase)
    }
}

struct SectionHeader: View {
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(LocalizedStringKey(title))
                .font(.system(size: 26, weight: .black))
            if let subtitle {
                Text(LocalizedStringKey(subtitle))
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.secondaryText)
            }
        }
    }
}

struct EmptyStateView: View {
    let text: String
    var symbol = "tray"

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 26))
                .foregroundStyle(Palette.tertiaryText)
            Text(LocalizedStringKey(text))
                .font(.system(size: 13))
                .foregroundStyle(Palette.secondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
    }
}

struct KindBadge: View {
    let kind: TransactionKind

    var body: some View {
        let (label, color): (String, Color) = switch kind {
        case .income: ("收入", Palette.mint)
        case .expense: ("支出", Palette.orange)
        case .transfer: ("转账", Palette.cyan)
        }
        Text(LocalizedStringKey(label))
            .font(.system(size: 11, weight: .bold))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Capsule().fill(color.opacity(0.16)))
            .foregroundStyle(color)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Palette.mint)
            )
            .foregroundStyle(Palette.ink)
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

struct GhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(configuration.isPressed ? 0.12 : 0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
            )
            .foregroundStyle(Color.white.opacity(0.85))
    }
}

struct DestructiveButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Palette.danger.opacity(configuration.isPressed ? 0.24 : 0.14))
            )
            .foregroundStyle(Palette.danger)
    }
}

struct AppBackground: View {
    var body: some View {
        ZStack {
            Palette.ink
            RadialGradient(
                colors: [Palette.cyan.opacity(0.07), .clear],
                center: .topLeading,
                startRadius: 40,
                endRadius: 700
            )
            RadialGradient(
                colors: [Palette.mint.opacity(0.05), .clear],
                center: .bottomTrailing,
                startRadius: 40,
                endRadius: 700
            )
        }
        .ignoresSafeArea()
    }
}
