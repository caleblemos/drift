import DriftKit
import SwiftUI

// Clear sky, white cards, one lagoon colour to press. Rounded letters for anything big, plain ones for reading.

extension Font {
    static func drift(_ size: CGFloat, _ weight: Weight = .regular, relativeTo style: UIFont.TextStyle = .body) -> Font {
        .system(size: UIFontMetrics(forTextStyle: style).scaledValue(for: size), weight: weight)
    }

    static func big(_ size: CGFloat, _ weight: Weight = .semibold) -> Font {
        .system(size: UIFontMetrics(forTextStyle: .largeTitle).scaledValue(for: size), weight: weight, design: .rounded)
    }
}

extension Color {
    init(hex: Int) {
        self.init(red: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }

    private static func pair(_ light: Int, _ dark: Int) -> Color {
        Color(uiColor: UIColor { UIColor(Color(hex: $0.userInterfaceStyle == .dark ? dark : light)) })
    }

    static let ground = pair(0xEFF7F7, 0x071A23)
    static let card = pair(0xFFFFFF, 0x0F2A36)
    static let ink = pair(0x0A2A33, 0xF1F9F9)
    static let soft = pair(0x4B666E, 0xA5BFC6)
    /// Something to press, and the words on it.
    static let key = pair(0x0B7C7A, 0x62D8CE)
    static let onKey = pair(0xFFFFFF, 0x06222A)
    static let coral = Color(hex: 0xFF6F61)
    /// Water dark enough for white words.
    static let deep = Color(hex: 0x0A4F63)
}

extension Kind {
    /// Checked for colour blindness and contrast on the light and the dark card, side by side in this order.
    var color: Color {
        switch self {
        case .work: Color(hex: 0x0E9C97)
        case .life: Color(hex: 0x4A86E8)
        case .rest: Color(hex: 0xC28A2C)
        case .drift: Color(hex: 0xE4577A)
        }
    }
}

extension View {
    func card(_ inset: CGFloat = 20) -> some View {
        padding(inset)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.card, in: .rect(cornerRadius: 26, style: .continuous))
    }
}

struct RoundAction: View {
    let name: String
    let symbol: String
    let action: () -> Void

    init(_ name: String, _ symbol: String, action: @escaping () -> Void) {
        self.name = name
        self.symbol = symbol
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).frame(width: 44, height: 44)
                .background(Color.card, in: .circle).contentShape(.circle)
        }
        .buttonStyle(.plain).accessibilityLabel(name)
    }
}

/// The main button of a screen. `onWater` is white, for the sea.
struct MainKey: ButtonStyle {
    var onWater = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: UIFontMetrics(forTextStyle: .headline).scaledValue(for: 18), weight: .semibold, design: .rounded))
            .foregroundStyle(onWater ? Color(hex: 0x0A2A33) : .onKey)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(onWater ? .white : Color.key, in: .capsule)
            .opacity(enabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
    }
}

extension Date {
    var clock: String { formatted(date: .omitted, time: .shortened) }
}

/// Minutes after midnight as a clock time.
func clock(_ minutes: Double) -> String {
    Calendar.current.startOfDay(for: .now).addingTimeInterval((minutes.rounded()).truncatingRemainder(dividingBy: 1440) * 60).clock
}

func hourName(_ hour: Int) -> String {
    let twelve = hour % 12 == 0 ? 12 : hour % 12
    return "\(twelve) \(hour % 24 < 12 ? "AM" : "PM")"
}

extension Double {
    /// Hours without a trailing zero: "8h", "7.5h".
    var asHours: String { formatted(.number.precision(.fractionLength(0...1))) + "h" }
}
