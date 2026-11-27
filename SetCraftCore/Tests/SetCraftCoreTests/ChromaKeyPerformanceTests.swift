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

    /// Schreibt eine Akkordfolge (Am – Dm – E – Am, je 2 s) als AAC, sekundenweise
    /// erzeugt, damit nie der ganze Track im Speicher liegt. Eigene Funktion,
    /// damit die Datei beim Rücksprung geschlossen ist.
    static func writeAAC(seconds: Int, to url: URL) throws {
        let sampleRate = 44100.0
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 256_000,
        ]
        let file = try AVAudioFile(forWriting: url, settings: settings,
                                   commonFormat: .pcmFormatFloat32, interleaved: false)
        let n = Int(sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(n)) else {
            throw XCTSkip("Kein PCM-Puffer verfügbar")
        }
        let chords: [[Double]] = [
            [110.00, 220.00, 261.63, 329.63],   // Am
            [73.42, 220.00, 293.66, 349.23],    // Dm
            [82.41, 207.65, 246.94, 329.63],    // E
            [110.00, 220.00, 261.63, 329.63],   // Am
        ]
        for second in 0..<seconds {
            let chord = chords[(second / 2) % chords.count]
            var mix = [Double](repeating: 0, count: n)
            for f in chord {
                let w = 2 * Double.pi * f
                let phase = vDSP.ramp(withInitialValue: w * Double(second), increment: w / sampleRate, count: n)
                mix = vDSP.add(mix, vForce.sin(phase))
            }
            let samples = mix.map { Float($0 * 0.2) }
            buffer.frameLength = AVAudioFrameCount(n)
            for ch in 0..<2 {
                samples.withUnsafeBufferPointer { src in
                    buffer.floatChannelData![ch].update(from: src.baseAddress!, count: n)
                }
            }
            try file.write(from: buffer)
        }
    }
}
