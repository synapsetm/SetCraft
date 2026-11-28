import AVFoundation
import XCTest
@testable import SetCraftCore

/// Synthetische Tests nach docs/design/BPM-spec.md §5, mit Präzisionsschritt.
final class OnsetTempoAnalyzerTests: XCTestCase {

    private let analyzer = OnsetTempoAnalyzer()

    func test_fourOnTheFloorWithOffbeatHat_128() {
        let s = Self.drums(bpm: 128, seconds: 40, kickEvery: 1, offbeatHat: true)
        XCTAssertEqual(analyzer.rawBPM(samples: s, sampleRate: 44100) ?? 0, 128, accuracy: 0.05)
    }

    func test_clickTrack_145_37() {
        // Kandidatenpaar 72.7 / 145.4: Das tiefere Tempo liegt unter der Verdopplungs-
        // Schwelle (90 BPM), also gewinnt schon roh das doppelte.
        let s = Self.drums(bpm: 145.37, seconds: 60, kickEvery: 1, click: true)
        let raw = analyzer.rawBPM(samples: s, sampleRate: 44100) ?? 0
        XCTAssertEqual(raw, 145.37, accuracy: 0.05)
        XCTAssertEqual(BPMRangePreset.universal.corrected(raw), 145.37, accuracy: 0.05)
    }

    func test_kickOnEverySecondBeat_withBackbeat_findsFullTempo() {
        // Kick auf 1 und 3, Clap auf 2 und 4: richtige Periode, nicht das halbe Tempo.
        let s = Self.drums(bpm: 128, seconds: 40, kickEvery: 2, backbeatClap: true)
        XCTAssertEqual(analyzer.rawBPM(samples: s, sampleRate: 44100) ?? 0, 128, accuracy: 0.5)
    }

    func test_drumAndBass_174_rawAndWithPreset() {
        // Kick auf 1 und „3-und", Snare auf 2 und 4. Das halbe Tempo (87) liegt unter der
        // Verdopplungs-Schwelle (90, auf EDM getunt): 174 schon ohne Preset, damit auch
        // der Universal-Preset stimmt.
        let s = Self.dnb(bpm: 174, seconds: 40)
        let raw = analyzer.rawBPM(samples: s, sampleRate: 44100) ?? 0
        XCTAssertEqual(raw, 174, accuracy: 0.1)
        XCTAssertEqual(BPMRangePreset.universal.corrected(raw), 174, accuracy: 0.1)
        XCTAssertEqual(BPMRangePreset.dnb.corrected(raw), 174, accuracy: 0.1)
    }

    func test_hipHop_88_withPreset() {
        // Gegenstück zur Verdopplungs-Schwelle: Ein echtes 88-BPM-Stück kann roh auf 176
        // landen; der HipHop-Preset (75–110) muss es zurückholen.
        let s = Self.drums(bpm: 88, seconds: 40, kickEvery: 2, offbeatHat: true, backbeatClap: true)
        let raw = analyzer.rawBPM(samples: s, sampleRate: 44100) ?? 0
        XCTAssertTrue(abs(raw - 88) <= 0.1 || abs(raw - 176) <= 0.2, "roh \(raw)")
        XCTAssertEqual(BPMRangePreset.hipHop.corrected(raw), 88, accuracy: 0.1)
    }

    func test_sampleRate48k() {
        let s = Self.drums(bpm: 128, seconds: 40, kickEvery: 1, offbeatHat: true, sampleRate: 48000)
        XCTAssertEqual(analyzer.rawBPM(samples: s, sampleRate: 48000) ?? 0, 128, accuracy: 0.05)
    }

    func test_beatRegressionAlternative_staysPrecise() {
        var config = TempoConfig()
        config.refinement = .beatRegression
        let s = Self.drums(bpm: 128, seconds: 40, kickEvery: 1, offbeatHat: true)
        let t = OnsetTempoAnalyzer(config: config).tempo(samples: s, sampleRate: 44100)
        XCTAssertEqual(t?.bpm ?? 0, 128, accuracy: 0.05)
        XCTAssertTrue(t?.isRefined ?? false)
    }

    func test_breakdownWithoutKick_doesNotPullTheTempo() {
        // 16 Takte Kick, 32 Takte Breakdown nur mit Flächen-Akkord, 16 Takte Kick.
        let bpm = 128.0, sr = 44100.0
        let bar = 4 * 60 / bpm
        let groove = Self.drums(bpm: bpm, seconds: 16 * bar, kickEvery: 1, offbeatHat: true)
        var breakdown = ChromaKeyAnalyzerTests.tone([220, 277.18, 329.63], seconds: 32 * bar, sampleRate: sr)
        breakdown = breakdown.map { $0 * 0.5 }
        let s = groove + breakdown + groove
        let t = analyzer.tempo(samples: s, sampleRate: sr)
        XCTAssertNotNil(t)
        XCTAssertTrue(t?.isRefined ?? false)
        XCTAssertEqual(t?.bpm ?? 0, bpm, accuracy: 0.05)
    }

    func test_firstBeat_isFoundWithinTwentyMilliseconds() {
        // Kicks ab 0.3 s; das Onset-Signal reagiert ein paar Millisekunden verzögert.
        let sr = 44100.0
        let s = [Float](repeating: 0, count: Int(0.3 * sr)) + Self.drums(bpm: 128, seconds: 40, kickEvery: 1)
        let t = analyzer.tempo(samples: s, sampleRate: sr)
        let first = t?.firstBeatSeconds ?? -1
        XCTAssertEqual(first, 0.3, accuracy: 0.02)
    }

    func test_gridDrift_detectsTempoErrorsOfATenthBPM() {
        let s = Self.drums(bpm: 128, seconds: 240, kickEvery: 1, offbeatHat: true)
        let signal = analyzer.onsetSignal(samples: s, sampleRate: 44100)
        let tracker = BeatTracker(config: TempoConfig())
        let exact = tracker.drift(signal, bpm: 128)
        XCTAssertNotNil(exact)
        XCTAssertLessThan(abs(exact?.driftBeats ?? 1), 0.05)
        XCTAssertTrue(exact?.isOnBeat ?? false)
        // 0.2 BPM daneben: über ~132 s verschiebt sich das Grid um ~0.44 Beats.
        let off = tracker.drift(signal, bpm: 128.2)
        XCTAssertGreaterThan(abs(off?.driftBeats ?? 0), 0.25)
        XCTAssertFalse(off?.isOnBeat ?? true)
    }

    func test_onsetSignal_peaksOnKicks() {
        let s = Self.drums(bpm: 120, seconds: 10, kickEvery: 1)
        let oss = analyzer.onsetSignal(samples: s, sampleRate: 44100)
        XCTAssertEqual(oss.rate, 44100.0 / 128, accuracy: 1e-9)
        // Bei 120 BPM ein Kick alle 0.5 s: das OSS ist kurz nach dem Kick deutlich höher als in der Mitte dazwischen.
        let beat = Int(0.5 * oss.rate)
        let atKick = (2..<10).map { oss.values[$0 * beat + 3] }.reduce(0, +)
        let between = (2..<10).map { oss.values[$0 * beat + beat / 2] }.reduce(0, +)
        XCTAssertGreaterThan(atKick, 5 * between)
    }

    func test_silence_failsWithoutValue() async throws {
        XCTAssertNil(analyzer.rawBPM(samples: [Float](repeating: 0, count: 44100 * 10), sampleRate: 44100))
        let url = FileManager.default.temporaryDirectory.appending(path: "tempo-silence-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try ChromaKeyAnalyzerTests.writeStereoWAV([Float](repeating: 0, count: 44100 * 10), sampleRate: 44100, to: url)
        do {
            _ = try await analyzer.analyzeRawBPM(url: url)
            XCTFail("Stille darf kein Tempo liefern")
        } catch let error as AnalysisError {
            guard case .analysisFailed = error else { return XCTFail("falscher Fehler: \(error)") }
        }
    }

    func test_fromFile_matchesInMemory() async throws {
        let s = Self.drums(bpm: 126, seconds: 30, kickEvery: 1, offbeatHat: true)
        let url = FileManager.default.temporaryDirectory.appending(path: "tempo-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try ChromaKeyAnalyzerTests.writeStereoWAV(s, sampleRate: 44100, to: url)
        let fromFile = try await analyzer.analyzeRawBPM(url: url)
        XCTAssertEqual(fromFile, 126, accuracy: 0.05)
        let corrected = try await analyzer.analyzeBPM(url: url, expectedRange: .house)
        XCTAssertEqual(corrected, 126, accuracy: 0.05)
        let drift = try await analyzer.gridDrift(url: url, bpm: corrected)
        XCTAssertTrue(drift?.isOnBeat ?? false)
    }

    func test_configID_isStableAndChanges() {
        XCTAssertEqual(TempoConfig().configID, TempoConfig.default.configID)
        var c = TempoConfig()
        c.acfExponent = 1
        XCTAssertNotEqual(c.configID, TempoConfig().configID)
        XCTAssertEqual(TempoConfig().fftSize(for: 44100), 256)
        XCTAssertEqual(TempoConfig().fftSize(for: 48000), 256)
        XCTAssertEqual(TempoConfig().fftSize(for: 22050), 128)
        XCTAssertEqual(TempoConfig().fftSize(for: 96000), 512)
    }

    // MARK: - Signal-Helfer

    /// Deterministisches Rauschen (für Hi-Hat und Clap).
    struct Noise {
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        mutating func next() -> Float {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Float(Int64(bitPattern: state >> 11) % 2_000_001 - 1_000_000) / 1_000_000
        }
    }

    static func addKick(_ s: inout [Float], at start: Int, sr: Double) {
        guard start >= 0, start < s.count else { return }
        for i in 0..<min(Int(0.12 * sr), s.count - start) {
            let t = Double(i) / sr
            let f = 50 + 70 * exp(-t * 30)   // Pitch-Abfall wie bei einer Kick
            s[start + i] += Float(sin(2 * .pi * f * t) * exp(-t * 25) * 0.8)
        }
    }

    static func addBurst(_ s: inout [Float], at start: Int, sr: Double, seconds: Double, decay: Double,
                         gain: Float, noise: inout Noise) {
        guard start >= 0, start < s.count else { return }
        for i in 0..<min(Int(seconds * sr), s.count - start) {
            s[start + i] += noise.next() * gain * Float(exp(-Double(i) / sr * decay))
        }
    }

    static func drums(bpm: Double, seconds: Double, kickEvery: Int, offbeatHat: Bool = false,
                      backbeatClap: Bool = false, click: Bool = false, sampleRate sr: Double = 44100) -> [Float] {
        var s = [Float](repeating: 0, count: Int(seconds * sr))
        var noise = Noise()
        let beat = 60 / bpm * sr
        var k = 0
        while Double(k) * beat < Double(s.count) {
            let pos = Int((Double(k) * beat).rounded())
            if click {
                addBurst(&s, at: pos, sr: sr, seconds: 0.01, decay: 400, gain: 0.7, noise: &noise)
            } else if k % kickEvery == 0 {
                addKick(&s, at: pos, sr: sr)
            }
            if backbeatClap && k % 2 == 1 {
                addBurst(&s, at: pos, sr: sr, seconds: 0.08, decay: 40, gain: 0.4, noise: &noise)
            }
            if offbeatHat {
                addBurst(&s, at: Int((Double(k) * beat + beat / 2).rounded()), sr: sr,
                         seconds: 0.03, decay: 150, gain: 0.15, noise: &noise)
            }
            k += 1
        }
        return s
    }

    static func dnb(bpm: Double, seconds: Double, sampleRate sr: Double = 44100) -> [Float] {
        var s = [Float](repeating: 0, count: Int(seconds * sr))
        var noise = Noise()
        let beat = 60 / bpm * sr
        var bar = 0
        while Double(bar * 4) * beat < Double(s.count) {
            let b0 = Double(bar * 4) * beat
            for kickBeat in [0.0, 2.5] { addKick(&s, at: Int(b0 + kickBeat * beat), sr: sr) }
            for snareBeat in [1.0, 3.0] {
                addBurst(&s, at: Int(b0 + snareBeat * beat), sr: sr, seconds: 0.1, decay: 30, gain: 0.5, noise: &noise)
            }
            for eighth in 0..<8 {
                addBurst(&s, at: Int(b0 + Double(eighth) * beat / 2), sr: sr, seconds: 0.02, decay: 200, gain: 0.1, noise: &noise)
            }
            bar += 1
        }
        return s
    }
}
