import Accelerate
import AVFoundation
import XCTest
@testable import SetCraftCore

/// Laufzeit-Kriterium aus docs/design/KEY-spec.md §9: die Analyse eines
/// 7-min-Tracks dauert auf dem iPhone höchstens 2 s, Dekodieren inklusive.
///
/// Läuft nur mit `SETCRAFT_PERF=1`, weil Erzeugen und Kodieren der Datei ein
/// paar Sekunden dauern. Auf dem Mac:
///
///     SETCRAFT_PERF=1 swift test -c release --filter ChromaKeyPerformanceTests
///
/// Auf dem Gerät (xcodebuild reicht `TEST_RUNNER_`-Variablen an den Test durch):
///
///     TEST_RUNNER_SETCRAFT_PERF=1 xcodebuild test -scheme SetCraftCore-Package \
///       -configuration Release ENABLE_TESTABILITY=YES \
///       -destination 'platform=iOS,id=<UDID>' \
///       -only-testing:SetCraftCoreTests/ChromaKeyPerformanceTests \
///       -allowProvisioningUpdates DEVELOPMENT_TEAM=<Team-ID>
///
/// Massgeblich ist der Release-Build (so wird ausgeliefert): unoptimiert ist die
/// Analyse auf dem Mac rund 18-mal langsamer (4.5 s statt 0.25 s).
final class ChromaKeyPerformanceTests: XCTestCase {

    func test_sevenMinuteTrack_analysedWithinTwoSeconds() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SETCRAFT_PERF"] == "1",
                          "Performance-Test nur mit SETCRAFT_PERF=1")
        let url = FileManager.default.temporaryDirectory.appending(path: "chroma-perf-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        try Self.writeAAC(seconds: 7 * 60, to: url)

        // XCTClockMetric: xcodebuild gibt den Durchschnitt aus ("measured [Clock Monotonic Time, s]").
        let analyzer = ChromaKeyAnalyzer()
        var worst = 0.0
        let options = XCTMeasureOptions()
        options.iterationCount = 4
        measure(metrics: [XCTClockMetric()], options: options) {
            let t0 = Date()
            let key = try? analyzer.analyzeKeySync(url: url)
            worst = max(worst, Date().timeIntervalSince(t0))
            XCTAssertNotNil(key)
        }
        XCTAssertLessThanOrEqual(worst, 2.0,
                                 String(format: "KEY-spec §9: höchstens 2 s pro 7-min-Track, schlechtester Lauf %.2f s", worst))
    }

    /// BPM-spec §9: Tempo ≤ 2 s, Key + Tempo zusammen ≤ 3 s pro 7-min-Track.
    /// Gemessen auf dem Weg der Apps (`AnalysisCoordinator`, ein Lese-Durchgang).
    func test_sevenMinuteTrack_tempoAndKeyWithinLimits() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SETCRAFT_PERF"] == "1",
                          "Performance-Test nur mit SETCRAFT_PERF=1")
        let url = FileManager.default.temporaryDirectory.appending(path: "tempo-perf-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        try Self.writeAAC(seconds: 7 * 60, to: url, withKick: true)

        let tempo = OnsetTempoAnalyzer()
        let key = ChromaKeyAnalyzer()
        func analyze(needsKey: Bool) -> AnalysisCoordinator.Result? {
            try? AnalysisCoordinator.analyzeSync(url: url, needsBPM: true, needsKey: needsKey,
                                                 bpmRange: .universal, tempo: tempo, key: key)
        }
        var worstTempo = 0.0, worstBoth = 0.0
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTClockMetric()], options: options) {
            let t0 = Date()
            let tempoOnly = analyze(needsKey: false)
            let t1 = Date()
            let both = analyze(needsKey: true)
            worstTempo = max(worstTempo, t1.timeIntervalSince(t0))
            worstBoth = max(worstBoth, Date().timeIntervalSince(t1))
            XCTAssertEqual(tempoOnly?.bpm, 128)
            XCTAssertEqual(both?.bpm, 128)
            XCTAssertNotNil(both?.key)
        }
        XCTAssertLessThanOrEqual(worstTempo, 2.0, String(format: "Tempo: schlechtester Lauf %.2f s", worstTempo))
        XCTAssertLessThanOrEqual(worstBoth, 3.0, String(format: "Key + Tempo: schlechtester Lauf %.2f s", worstBoth))
        print(String(format: "Laufzeit 7-min-Track: Tempo %.2f s, Tempo + Key %.2f s (schlechtester Lauf)", worstTempo, worstBoth))
    }

    /// Schreibt eine Akkordfolge (Am – Dm – E – Am, je 2 s; mit Kick durchgehend
    /// Am plus Four-on-the-floor bei 128 BPM) als AAC. Blockweise erzeugt (Blöcke
    /// als Vielfaches der AAC-Framegrösse 1024), damit nie der ganze Track im
    /// Speicher liegt. Eigene Funktion, damit die Datei beim Rücksprung geschlossen ist.
    static func writeAAC(seconds: Int, to url: URL, withKick: Bool = false) throws {
        let sampleRate = 44100.0
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 256_000,
        ]
        let file = try AVAudioFile(forWriting: url, settings: settings,
                                   commonFormat: .pcmFormatFloat32, interleaved: false)
        let block = 1024 * 40
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(block)) else {
            throw XCTSkip("Kein PCM-Puffer verfügbar")
        }
        let chords: [[Double]] = [
            [110.00, 220.00, 261.63, 329.63],   // Am
            [73.42, 220.00, 293.66, 349.23],    // Dm
            [82.41, 207.65, 246.94, 329.63],    // E
            [110.00, 220.00, 261.63, 329.63],   // Am
        ]
        let total = seconds * Int(sampleRate)
        let chordLength = Int(2 * sampleRate)
        let beat = 60.0 / 128 * sampleRate
        let kickLength = Int(0.12 * sampleRate)
        var offset = 0
        while offset < total {
            let n = min(block, total - offset)
            var mix = [Double](repeating: 0, count: n)
            // Abschnitte mit gleichem Akkord innerhalb des Blocks
            var i = 0
            while i < n {
                let absolute = offset + i
                let index = withKick ? 0 : (absolute / chordLength) % chords.count
                let runEnd = withKick ? n : min(n, (absolute / chordLength + 1) * chordLength - offset)
                let count = runEnd - i
                for f in chords[index] {
                    let w = 2 * Double.pi * f / sampleRate
                    let phase = vDSP.ramp(withInitialValue: w * Double(absolute), increment: w, count: count)
                    let sines = vForce.sin(phase)
                    for j in 0..<count { mix[i + j] += sines[j] }
                }
                i = runEnd
            }
            // Mit Kick ein leiser Akkord unter der Kick (wie eine Fläche im Mix). Laute,
            // exakt gestimmte Sinus-Akkorde im selben FFT-Band schweben streng
            // periodisch und täuschen sonst einen zweiten Puls vor (gemessen 124.6 statt 128).
            let level = withKick ? 0.05 : 0.2
            var samples = mix.map { Float($0 * level) }
            if withKick {
                var k = (Double(offset - kickLength) / beat).rounded(.up)
                if k < 0 { k = 0 }
                while k * beat < Double(offset + n) {
                    let start = Int((k * beat).rounded()) - offset
                    for j in 0..<kickLength where start + j >= 0 && start + j < n {
                        let t = Double(j) / sampleRate
                        samples[start + j] += Float(sin(2 * .pi * (50 + 70 * exp(-t * 30)) * t) * exp(-t * 25) * 0.6)
                    }
                    k += 1
                }
            }
            buffer.frameLength = AVAudioFrameCount(n)
            for ch in 0..<2 {
                samples.withUnsafeBufferPointer { src in
                    buffer.floatChannelData![ch].update(from: src.baseAddress!, count: n)
                }
            }
            try file.write(from: buffer)
            offset += n
        }
    }
}
