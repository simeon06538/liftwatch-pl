import SwiftUI

/// Colors and labels shared by the widget and the Live Activity.
enum LW {
  static let accent = Color(red: 0.24, green: 0.86, blue: 1.0)
  static let good = Color(red: 0.24, green: 0.86, blue: 0.59)
  static let deck = Color(red: 1.0, green: 0.82, blue: 0.25)
  static let hole = Color(red: 1.0, green: 0.62, blue: 0.26)
  static let red = Color(red: 1.0, green: 0.23, blue: 0.19)
  static let need = Color(red: 1.0, green: 0.82, blue: 0.25)

  static func outColor(_ out: Int) -> Color {
    switch out {
    case ..<0: return .gray
    case 0: return good
    case 1: return deck
    case 2: return hole
    default: return accent
    }
  }

  /// Big text: "3", "~7", "UP", "✓".
  static func bigOut(_ out: Int, estimated: Bool) -> String {
    switch out {
    case ..<0: return "✓"
    case 0: return "UP"
    case 1, 2: return "\(out)"
    default: return estimated ? "~\(out)" : "\(out)"
    }
  }

  /// Small label under the number.
  static func outCaption(_ out: Int) -> String {
    switch out {
    case ..<0: return "DONE"
    case 0: return "LIFTING"
    case 1: return "ON DECK"
    case 2: return "IN HOLE"
    default: return "OUT"
    }
  }

  static func inline(_ out: Int) -> String {
    switch out {
    case ..<0: return "done"
    case 0: return "lifting now"
    case 1: return "on deck"
    case 2: return "in the hole"
    default: return "\(out) out"
    }
  }
}

/// Three referee lights from "WWR"-style text (W white, R red, - pending).
struct RefLights: View {
  let lights: String
  var size: CGFloat = 10

  var body: some View {
    HStack(spacing: 3) {
      ForEach(Array(lights.prefix(3).enumerated()), id: \.offset) { _, ch in
        Circle()
          .fill(ch == "W" ? Color.white : (ch == "R" ? LW.red : Color.white.opacity(0.2)))
          .frame(width: size, height: size)
      }
    }
  }
}
