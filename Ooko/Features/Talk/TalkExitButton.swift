import SwiftUI

/// Red Soft Reef exit control — same toy language as Draw’s trash, with an X.
struct TalkExitButton: View {
    let action: () -> Void

    private let size: CGFloat = OokoTheme.backButtonSize

    var body: some View {
        Button(action: action) {
            ZStack {
                SoftReefToyCircle(
                    fill: OokoTheme.danger,
                    depth: OokoTheme.dangerDeep,
                    diameter: size
                )

                Image(systemName: "xmark")
                    .font(.system(size: OokoTheme.backIconSize, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .offset(y: -1)
            }
        }
        .buttonStyle(SoftReefPressStyle())
        .accessibilityLabel("Close")
        .accessibilityHint("Returns to the home screen")
    }
}
