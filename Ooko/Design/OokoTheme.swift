import SwiftUI

enum OokoTheme {
    static let ink = Color(red: 0.10, green: 0.14, blue: 0.22)
    static let ocean = Color(red: 0.12, green: 0.50, blue: 0.72)
    static let deepOcean = Color(red: 0.06, green: 0.31, blue: 0.52)
    static let coral = Color(red: 0.96, green: 0.48, blue: 0.42)
    static let sand = Color(red: 0.98, green: 0.95, blue: 0.86)
    static let foam = Color.white.opacity(0.92)
}

struct OokoFace: View {
    var size: CGFloat = 96

    var body: some View {
        Text("🐙")
            .font(.system(size: size * 0.72))
            .frame(width: size, height: size)
            .background(OokoTheme.foam, in: Circle())
            .overlay {
                Circle().stroke(OokoTheme.ocean.opacity(0.18), lineWidth: 2)
            }
            .accessibilityLabel("Ooko the octopus")
    }
}
