import XCTest
@testable import Ooko

final class TalkLiveModelTests: XCTestCase {
    func testEveryCloudModelHasAProviderAndModelID() {
        for model in TalkModelSettings.Model.allCases {
            if model == .appleIntelligence {
                XCTAssertEqual(model.engine, .appleIntelligence)
                XCTAssertNil(model.liveModelID)
            } else {
                XCTAssertEqual(model.engine, .live, model.title)
                XCTAssertNotNil(model.liveProvider, model.title)
                XCTAssertNotNil(model.liveModelID, model.title)
            }
        }
        XCTAssertEqual(TalkModelSettings.Model.openAIRealtime.liveProvider?.keyName, "OPENAI_API_KEY")
        XCTAssertEqual(TalkModelSettings.Model.grokVoice.liveProvider?.keyName, "XAI_API_KEY")
    }

    func testUpsample16kTo24kKeepsDurationAndShape() {
        let input: [Int16] = (0..<1600).map { Int16(clamping: Int(sin(Double($0) / 10) * 10_000)) }
        let data = input.withUnsafeBufferPointer { Data(buffer: $0) }
        let output = RealtimeVoiceSession.upsample16kTo24k(data)
        let samples: [Int16] = output.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }

        // 100 ms at 16 kHz → 100 ms at 24 kHz.
        XCTAssertEqual(samples.count, 2400)
        // Every third output sample lands exactly on an input sample.
        for i in stride(from: 0, to: 2400, by: 3) {
            XCTAssertEqual(samples[i], input[i * 2 / 3])
        }
    }
}
