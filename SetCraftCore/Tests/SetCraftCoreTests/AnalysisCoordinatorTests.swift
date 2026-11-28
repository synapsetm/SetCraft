import XCTest
@testable import SetCraftCore

/// Der Coordinator ist der Weg der Apps zu BPM und Key: ein Lese-Durchgang,
/// Preset-Korrektur, Ausgabe auf 0.1 BPM.
final class AnalysisCoordinatorTests: XCTestCase {

    private let coordinator = AnalysisCoordinator()
    private let sampleRate = 44100.0

    func test_bpmAndKey_fromOnePass() async throws {
        // Four-on-the-floor bei 128 BPM unter einer C-Dur-Kadenz (24 s).
        let chords = ChromaKeyAnalyzerTests.progression(ChromaKeyAnalyzerTests.cadence(major: true),
                                                        repeats: 3, sampleRate: sampleRate)
        let drums = OnsetTempoAnalyzerTests.drums(bpm: 128, seconds: Double(chords.count) / sampleRate,
                                                  kickEvery: 1, offbeatHat: true)
        let url = try write(zip(drums, chords).map { 0.6 * $0 + 0.4 * $1 })
        defer { try? FileManager.default.removeItem(at: url) }

        let result = try await coordinator.analyze(url: url, needsBPM: true, needsKey: true, bpmRange: .universal)
        XCTAssertEqual(result.bpm, 128)
        XCTAssertEqual(result.key, CamelotKey("8B"))
    }

    func test_keyOnly_leavesBPMEmpty() async throws {
        let url = try ChromaKeyAnalyzerTests.writeCadenceFile(major: false)
        defer { try? FileManager.default.removeItem(at: url) }
        let result = try await coordinator.analyze(url: url, needsBPM: false, needsKey: true, bpmRange: .universal)
        XCTAssertEqual(result.key, CamelotKey("8A"))
        XCTAssertNil(result.bpm)
    }

    func test_bpmOnly_isRoundedToATenth() async throws {
        let url = try write(OnsetTempoAnalyzerTests.drums(bpm: 125.37, seconds: 30, kickEvery: 1, offbeatHat: true))
        defer { try? FileManager.default.removeItem(at: url) }
        let result = try await coordinator.analyze(url: url, needsBPM: true, needsKey: false, bpmRange: .house)
        XCTAssertNil(result.key)
        XCTAssertEqual(result.bpm, 125.4)
    }

    func test_presetIsApplied() async throws {
        // Ein 88-BPM-Stück kann roh auf 176 landen; mit dem HipHop-Preset zählt 88.
        let url = try write(OnsetTempoAnalyzerTests.drums(bpm: 88, seconds: 40, kickEvery: 2,
                                                          offbeatHat: true, backbeatClap: true))
        defer { try? FileManager.default.removeItem(at: url) }
        let result = try await coordinator.analyze(url: url, needsBPM: true, needsKey: false, bpmRange: .hipHop)
        XCTAssertEqual(result.bpm, 88)
    }

    func test_silence_givesNoValuesWithoutThrowing() async throws {
        let url = try write([Float](repeating: 0, count: Int(10 * sampleRate)))
        defer { try? FileManager.default.removeItem(at: url) }
        let result = try await coordinator.analyze(url: url, needsBPM: true, needsKey: true, bpmRange: .universal)
        XCTAssertNil(result.bpm)
        XCTAssertNil(result.key)
    }

    func test_nothingNeeded_doesNotTouchTheFile() async throws {
        let missing = FileManager.default.temporaryDirectory.appending(path: "fehlt-\(UUID().uuidString).wav")
        let result = try await coordinator.analyze(url: missing, needsBPM: false, needsKey: false, bpmRange: .universal)
        XCTAssertNil(result.bpm)
        XCTAssertNil(result.key)
    }

    private func write(_ samples: [Float]) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "coordinator-\(UUID().uuidString).wav")
        try ChromaKeyAnalyzerTests.writeStereoWAV(samples, sampleRate: sampleRate, to: url)
        return url
    }
}
