import SwiftUI

/// Colours from prototype/index.html.
extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    static let ground = Color(hex: 0xEAF0F2)
    static let ink = Color(hex: 0x12212B)
    static let quietInk = Color(hex: 0x40525D)
    static let track = Color(hex: 0xDCE5E9)
    static let softButton = Color(hex: 0xEEF2F4)
    static let stopRed = Color(hex: 0xC4281C)
}

extension Pump {
    var color: Color {
        switch self {
        case .magnesium: Color(hex: 0x2B3A8C)
        case .calcium: Color(hex: 0xE8772E)
        case .bicarbonate: Color(hex: 0x67B9BD)
        }
    }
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
        return kind == .soft ? .ink : .white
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

func mlText(_ ml: Double, decimals: Int = 1) -> String {
    ml.formatted(.number.precision(.fractionLength(decimals))) + " ml"
}
