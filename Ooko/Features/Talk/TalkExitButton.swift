import SwiftUI

/// Red Soft Reef exit control — same toy language as Draw’s trash, with an X.
struct TalkExitButton: View {
    @Environment(\.kidControls) private var kid
    let action: () -> Void

    private var size: CGFloat { kid.back }

    var body: some View {
        Button(action: action) {
            ZStack {
                SoftReefToyCircle(
                    fill: OokoTheme.danger,
                    depth: OokoTheme.dangerDeep,
                    diameter: size
                )

                Image(systemName: "xmark")
                    .font(.system(size: KidControlSize.backIcon(for: size), weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .offset(y: -1)
            }
        }
        .buttonStyle(SoftReefPressStyle())
        .accessibilityLabel("Close")
        .accessibilityHint("Returns to the home screen")
    }
}
