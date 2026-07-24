import SwiftUI

/// Full reply caption with karaoke-style highlight of words already spoken.
struct TalkSpokenCaption: View {
    let text: String
    /// 0…1 through the reply (Gemini audio / Apple speech progress).
    let spokenProgress: Double
    /// When true, treat the whole reply as spoken (turn finished).
    let revealAll: Bool

    var body: some View {
        Text(attributed)
            .font(.system(size: 24, weight: .bold, design: .rounded))
            .multilineTextAlignment(.center)
            .lineSpacing(4)
            .frame(maxWidth: 360)
            .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
            .animation(.easeOut(duration: 0.12), value: spokenProgress)
            .animation(.easeOut(duration: 0.12), value: text)
            .accessibilityLabel(text)
    }

    private var attributed: AttributedString {
        var words: [(String, Range<String.Index>)] = []
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .localized]) { substring, range, _, _ in
            guard let substring else { return }
            words.append((substring, range))
        }

        guard !words.isEmpty else {
            var fallback = AttributedString(text)
            fallback.foregroundColor = OokoTheme.foam
            return fallback
        }

        let progress = revealAll ? 1.0 : min(1, max(0, spokenProgress))
        // Map progress onto words; keep at least the first word lit once speech starts.
        let spokenCount: Int = {
            if progress <= 0 { return 0 }
            if progress >= 1 { return words.count }
            return max(1, Int((progress * Double(words.count)).rounded(.down)))
        }()
        let currentIndex = min(words.count - 1, max(0, spokenCount - 1))

        var result = AttributedString()
        var cursor = text.startIndex

        for (index, word) in words.enumerated() {
            // Preserve intervening punctuation / spaces exactly.
            if cursor < word.1.lowerBound {
                var gap = AttributedString(String(text[cursor..<word.1.lowerBound]))
                gap.foregroundColor = OokoTheme.foam.opacity(index < spokenCount ? 0.95 : 0.45)
                result.append(gap)
            }

            var piece = AttributedString(word.0)
            if index < spokenCount {
                if index == currentIndex, !revealAll, progress < 1 {
                    piece.foregroundColor = OokoTheme.sun
                    piece.underlineStyle = .single
                } else {
                    piece.foregroundColor = OokoTheme.foam
                }
            } else {
                piece.foregroundColor = OokoTheme.foam.opacity(0.42)
            }
            result.append(piece)
            cursor = word.1.upperBound
        }

        if cursor < text.endIndex {
            var tail = AttributedString(String(text[cursor...]))
            tail.foregroundColor = OokoTheme.foam.opacity(0.45)
            result.append(tail)
        }

        return result
    }
}
