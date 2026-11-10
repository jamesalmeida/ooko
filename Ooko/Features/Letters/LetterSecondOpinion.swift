import FoundationModels
import UIKit

/// A second look before saying "try again". `LetterJudge` compares shapes, so a
/// real letter with an extra stroke (a "q" with a second tail) can fail it. When
/// that happens and the kid clearly drew something letter-like, the on-device
/// Apple Intelligence model (iOS 27+, with vision) reads each failing letter
/// without being told the answer. If it reads the target letter, the try passes.
///
/// Fully offline. Never turns a pass into a fail, and gives up quietly (keeping
/// "try again") when the model is unavailable, slow, or unsure.
@MainActor
enum LetterSecondOpinion {
    /// Long enough for the on-device model, short enough that a kid isn't left waiting.
    private static let timeout: Duration = .seconds(4)

    /// Lowercase and uppercase of these differ only in size, which a crop of
    /// one letter can't show — accept either case.
    private static let sameShapeLetters: Set<Character> = ["c", "o", "s", "u", "v", "w", "x", "z"]

    static var isAvailable: Bool {
        guard #available(iOS 27.0, *) else { return false }
        let model = SystemLanguageModel.default
        return model.isAvailable && model.capabilities.contains(.vision)
    }

    /// Load the model while the kid draws, so the first second look is quick too.
    static func prewarm() {
        guard isAvailable else { return }
        LanguageModelSession(instructions: instructions).prewarm()
    }

    /// Worth a second look when every letter has ink and each failing one still
    /// covers most of a real stroke. A thin I that only misses on proportion
    /// still qualifies. A blank half, a speck, or a slash does not.
    static func isNearMiss(_ scores: [LetterJudge.Score?]) -> Bool {
        scores.allSatisfy { score in
            guard let score else { return false }
            if score.passes { return true }
            // A scribble parked in a real wedge (V) is not a near miss. The
            // dot-stem gap is not a wedge, so a thin i still qualifies.
            if score.counterCount >= LetterJudge.Thresholds.minCounterCount,
               score.counterFill > LetterJudge.Thresholds.counterFill {
                return false
            }
            // Most of the stroke is there. A slash sits under 0.6 recall and skips this.
            return score.recall >= 0.6 && score.size >= LetterJudge.Thresholds.minSize
        }
    }

    /// True when the model reads every failing letter as its target.
    static func confirms(
        inkImage: UIImage,
        letter: Character,
        mode: LetterCaseMode,
        scores: [LetterJudge.Score?]
    ) async -> Bool {
        guard #available(iOS 27.0, *), isAvailable else { return false }
        let targets = mode.glyphs(for: letter)
        let crops = letterCrops(of: inkImage, letter: letter, mode: mode)
        guard crops.count == targets.count, crops.count == scores.count else { return false }

        for index in scores.indices where !(scores[index]?.passes ?? false) {
            guard let crop = crops[index],
                  let reading = await withTimeout({ try await read(crop) }),
                  matches(reading, target: targets[index])
            else { return false }
        }
        return true
    }

    static func matches(_ reading: String, target: String) -> Bool {
        let letters = reading.filter { $0.isLetter || $0.isNumber }
        guard letters.count == 1, let read = letters.first, let want = target.first else { return false }
        if read == want { return true }
        // A kid's zero is the letter O's circle; a plain-stick one is an I or l.
        if want == "0", read == "O" || read == "o" { return true }
        if want == "1", read == "I" || read == "l" { return true }
        let lower = Character(read.lowercased())
        return lower == Character(want.lowercased()) && sameShapeLetters.contains(lower)
    }

    // MARK: - Model

    @Generable
    struct Reading {
        @Guide(description: "The one letter or digit drawn, uppercase or lowercase exactly as written, or none if it is neither")
        let letter: String
    }

    private static let instructions = """
        You read young children's handwriting. Each image shows one hand-drawn letter \
        of the English alphabet or one digit 0–9, in dark ink on white. Children's \
        writing is wobbly. These are still the right letter, not a different one: \
        I or 1 with top and bottom bars, J with a top bar, 7 or z or Z with a middle \
        bar, 4 open or closed, a or g with one story or two, y with a straight or \
        curved tail, t with or without a hook, q with or without a small flick. \
        Say which letter or digit it is, keeping a letter's case. If it is a scribble, \
        a picture, or neither, say none.
        """

    @available(iOS 27.0, *)
    private static func read(_ image: CGImage) async throws -> String {
        let session = LanguageModelSession(instructions: instructions)
        let response = try await session.respond(generating: Reading.self) {
            "Which letter or digit is this?"
            Attachment(image)
        }
        return response.content.letter
    }

    /// First of the model's answer or the timeout; a hung model can't hold the pad.
    private static func withTimeout(_ work: @escaping @MainActor () async throws -> String) async -> String? {
        await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
            var finished = false
            func finish(_ value: String?) {
                guard !finished else { return }
                finished = true
                continuation.resume(returning: value)
            }
            let job = Task { @MainActor in
                let value = try? await work()
                finish(value)
            }
            Task { @MainActor in
                try? await Task.sleep(for: timeout)
                job.cancel()
                finish(nil)
            }
        }
    }

    // MARK: - Images

    /// One image per letter (each half of "Aa" on its own): that letter's ink,
    /// band of the writing lines plus a margin, on white.
    static func letterCrops(of inkImage: UIImage, letter: Character, mode: LetterCaseMode) -> [CGImage?] {
        guard let cg = inkImage.cgImage else { return [] }
        let width = cg.width, height = cg.height
        let layout = LetterGuideLayout(letter: letter, mode: mode, size: CGSize(width: width, height: height))
        let margin = (layout.baselineY - layout.topLineY) * 0.25
        let top = max(0, layout.topLineY - margin)
        let bottom = min(CGFloat(height), layout.descenderY + margin)

        return LetterJudge.columnRanges(for: layout, width: width).map { columns in
            let rect = CGRect(
                x: CGFloat(columns.lowerBound),
                y: top,
                width: CGFloat(columns.count),
                height: bottom - top
            ).integral
            guard let ink = cg.cropping(to: rect) else { return nil }
            return onWhite(ink, maxSide: 384)
        }
    }

    /// Any crayon colour (even yellow) becomes black ink on white, scaled down.
    private static func onWhite(_ ink: CGImage, maxSide: CGFloat) -> CGImage? {
        let scale = min(1, maxSide / CGFloat(max(ink.width, ink.height)))
        let size = CGSize(width: CGFloat(ink.width) * scale, height: CGFloat(ink.height) * scale)
        let bounds = CGRect(origin: .zero, size: size)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1

        format.opaque = false
        let black = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIImage(cgImage: ink).draw(in: bounds)
            ctx.cgContext.setBlendMode(.sourceIn)
            UIColor.black.setFill()
            ctx.fill(bounds)
        }

        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(bounds)
            black.draw(in: bounds)
        }.cgImage
    }
}
