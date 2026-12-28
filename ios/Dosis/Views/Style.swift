import SwiftUI

/// The app is always dark (UIUserInterfaceStyle in the project). The pump colours are those of
/// prototype/index.html, with the indigo lightened to show on a dark background.
extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    static let ground = Color(hex: 0x0E161B)
    static let card = Color(hex: 0x1A252C)
    static let ink = Color(hex: 0xEAF0F2)
    static let quietInk = Color(hex: 0xA9B8C0)
    static let track = Color(hex: 0x2F3E47)
    static let softButton = Color(hex: 0x2A3840)
    static let stopRed = Color(hex: 0xC4281C)
    /// For text, where stopRed is too dark to read.
    static let warning = Color(hex: 0xFF8A7A)
}

extension Bottle {
    var color: Color {
        switch salt {
        case .magnesiumSulfate: Color(hex: 0x7C8CF0)
        case .calciumChloride, .calciumChlorideAnhydrous: Color(hex: 0xE8772E)
        case .sodiumBicarbonate: Color(hex: 0x67B9BD)
        case .calciumSulfate: Color(hex: 0xE3B341)
        case .sodiumChloride: Color(hex: 0xE07A9B)
        case .magnesiumChloride: Color(hex: 0xB57BE0)
        case .potassiumBicarbonate: Color(hex: 0x7FBF6A)
        case nil: Color(hex: 0xC9B79C)
        }
    }

    /// The formula and strength, as far as they are known.
    var detail: String {
        let strength = gramsPerLitre.map { $0.formatted(.number.precision(.fractionLength(0...2))) + " g/L" }
        let known = [salt?.formula, strength].compactMap { $0 }
        return known.isEmpty ? "Own mineral" : known.joined(separator: ", ")
    }
}

extension Dispenser {
    func color(of pump: Pump) -> Color { bottle(in: pump)?.color ?? .quietInk }
}

struct BigButtonStyle: ButtonStyle {
    enum Kind { case primary, soft, stop }

    var kind = Kind.primary
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(kind == .stop ? .title.bold() : .headline)
            .frame(maxWidth: .infinity, minHeight: kind == .stop ? 116 : 52)
            .foregroundStyle(foreground)
            .background(background, in: RoundedRectangle(cornerRadius: kind == .stop ? 24 : 16))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }

    private var foreground: Color {
        if !isEnabled { return .quietInk }
        switch kind {
        case .primary: return .ground
        case .soft: return .ink
        case .stop: return .white
        }
    }

    private var background: Color {
        if !isEnabled { return .track }
        switch kind {
        case .primary: return .ink
        case .soft: return .softButton
        case .stop: return .stopRed
        }
    }
}

/// Shows a second decimal only when there is one, as in 1.75 ml.
func mlText(_ ml: Double) -> String {
    ml.formatted(.number.precision(.fractionLength(1...2))) + " ml"
}

func literText(_ ml: Double) -> String {
    (ml / 1000).formatted(.number.precision(.fractionLength(0...3))) + " L"
}

struct StepButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .frame(width: 56, height: 52)
                .background(Color.softButton, in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
    }
}
