import AVFoundation
import XCTest
@testable import SetCraftCore

final class ChromaKeyAnalyzerTests: XCTestCase {

    private let analyzer = ChromaKeyAnalyzer()

    // MARK: - Chroma-Bins

    func test_sine440_peaksOnA4() {
        let r = analyzer.chroma(samples: Self.tone([440], seconds: 10, sampleRate: 44100), sampleRate: 44100)
        XCTAssertGreaterThan(r.frameCount, 5)
        XCTAssertEqual(Self.argmax(r.noteBins), 69 - 24, "A4 = MIDI 69, Bin 0 = C1 = MIDI 24")
        XCTAssertEqual(Self.argmax(r.chroma12), 9)
        // p = 0.8: Die Nachbarbins dürfen fast nichts abbekommen.
        let a = r.noteBins[45]
        XCTAssertLessThan(r.noteBins[44], a * 0.05)
        XCTAssertLessThan(r.noteBins[46], a * 0.05)
    }

    func test_sineInLowestAndHighestOctave() {
        // C1 (32.7 Hz) und B6 (1975.5 Hz) – Ränder des Bereichs, B6 knapp unter dem Tiefpass.
        let low = analyzer.chroma(samples: Self.tone([Self.hz(24)], seconds: 10, sampleRate: 44100), sampleRate: 44100)
        XCTAssertEqual(Self.argmax(low.noteBins), 0)
        let high = analyzer.chroma(samples: Self.tone([Self.hz(95)], seconds: 10, sampleRate: 44100), sampleRate: 44100)
        XCTAssertEqual(Self.argmax(high.noteBins), 71)
    }

    func test_sine_at48kHz_peaksOnA() {
        let r = analyzer.chroma(samples: Self.tone([440], seconds: 10, sampleRate: 48000), sampleRate: 48000)
        XCTAssertEqual(Self.argmax(r.noteBins), 45)
    }

    func test_aboveRange_isSuppressedByLowpass() {
        // 3 kHz liegt über dem Analysebereich und würde ohne Tiefpass bei 4.41 kHz
        // auf 1410 Hz gespiegelt (≈ F6). Mit Tiefpass darf davon kaum etwas ankommen.
        let loud = analyzer.chroma(samples: Self.tone([440], seconds: 10, sampleRate: 44100), sampleRate: 44100)
        let alias = analyzer.chroma(samples: Self.tone([3000], seconds: 10, sampleRate: 44100), sampleRate: 44100)
        XCTAssertLessThan(alias.noteBins.max()!, loud.noteBins.max()! * 0.01)
    }

    // MARK: - Tonarten

    func test_cMajorCadence_is8B() {
        // C – F – G – C, Dreiklänge mit Obertönen, Bass eine Oktave tiefer.
        let prog: [[Int]] = [[48, 60, 64, 67], [41, 60, 65, 69], [43, 59, 62, 67], [48, 60, 64, 67]]
        let samples = Self.progression(prog, repeats: 4, sampleRate: 44100)
        XCTAssertEqual(analyzer.analyzeKey(samples: samples, sampleRate: 44100), CamelotKey("8B"))
    }

    func test_aMinorCadence_is8A() {
        // Am – Dm – E – Am (harmonisches Moll, G♯ im Dominantakkord).
        let prog: [[Int]] = [[45, 57, 60, 64], [38, 57, 62, 65], [40, 56, 59, 64], [45, 57, 60, 64]]
        let samples = Self.progression(prog, repeats: 4, sampleRate: 44100)
        XCTAssertEqual(analyzer.analyzeKey(samples: samples, sampleRate: 44100), CamelotKey("8A"))
    }

    func test_transposedCadence_followsTransposition() {
        // Gleiche Moll-Kadenz 3 Halbtöne höher → Cm = 5A.
        let prog: [[Int]] = [[45, 57, 60, 64], [38, 57, 62, 65], [40, 56, 59, 64], [45, 57, 60, 64]]
            .map { $0.map { $0 + 3 } }
        let samples = Self.progression(prog, repeats: 4, sampleRate: 44100)
        XCTAssertEqual(analyzer.analyzeKey(samples: samples, sampleRate: 44100), CamelotKey("5A"))
    }

    func test_temperleyAndCorrelation_alsoFindCMajor() {
        let prog: [[Int]] = [[48, 60, 64, 67], [41, 60, 65, 69], [43, 59, 62, 67], [48, 60, 64, 67]]
        let samples = Self.progression(prog, repeats: 4, sampleRate: 44100)
        var config = ChromaKeyConfig()
        config.profiles = .temperley
        config.similarity = .correlation
        XCTAssertEqual(ChromaKeyAnalyzer(config: config).analyzeKey(samples: samples, sampleRate: 44100), CamelotKey("8B"))
    }

    // MARK: - Stille und Randfälle

    func test_silence_isNil() {
        let samples = [Float](repeating: 0, count: 44100 * 10)
        XCTAssertNil(analyzer.analyzeKey(samples: samples, sampleRate: 44100))
    }

    func test_nearSilentNoise_isNil() {
        // −90 dBFS Rauschen liegt unter der Stille-Schwelle von −70 dBFS.
        var rng = SystemRandomNumberGenerator()
        let samples = (0..<(44100 * 5)).map { _ in Float.random(in: -3e-5...3e-5, using: &rng) }
        XCTAssertNil(analyzer.analyzeKey(samples: samples, sampleRate: 44100))
    }

    func test_shortSignal_doesNotCrash() {
        // Kürzer als ein Frame (≈ 3.7 s) → wird aufgefüllt und trotzdem analysiert.
        let r = analyzer.chroma(samples: Self.tone([440], seconds: 1.5, sampleRate: 44100), sampleRate: 44100)
        XCTAssertEqual(r.frameCount, 1)
        XCTAssertEqual(Self.argmax(r.chroma12), 9)
        XCTAssertNil(analyzer.analyzeKey(samples: [], sampleRate: 44100))
    }

    func test_configID_isStableAndChangesWithParameters() {
        let a = ChromaKeyConfig()
        XCTAssertEqual(a.configID, ChromaKeyConfig().configID)
        var b = a
        b.qStretch = 1.0
        XCTAssertNotEqual(a.configID, b.configID)
    }

    func test_spectralID_ignoresClassificationParameters() {
        let a = ChromaKeyConfig()
        var b = a
        b.profiles = .braw
        b.similarity = .correlation
        b.octaveWeights = [0, 1, 1, 1, 1, 1]
        b.silenceThresholdDB = -60
        XCTAssertEqual(a.spectralID, b.spectralID, "Klassifikation darf den Chroma-Cache nicht ungültig machen")
        XCTAssertNotEqual(a.configID, b.configID)
        var c = a
        c.qStretch = 1.0
        XCTAssertNotEqual(a.spectralID, c.spectralID)
    }

    // MARK: - Klassifikation auf fertigem Chromagramm

    func test_octaveWeights_foldPerOctave() {
        // Energie auf A1 (Bin 9) und C5 (Bin 48), Bins ab C1.
        var bins = [Double](repeating: 0, count: 72)
        bins[9] = 5
        bins[48] = 2
        let r = ChromaResult(noteBins: bins, lowestMIDINote: 24, frameCount: 1, rmsDB: -20)
        XCTAssertEqual(r.chroma12[9], 5)
        XCTAssertEqual(r.chroma12[0], 2)
        let withoutLowest = r.chroma12(octaveWeights: [0, 1, 1, 1, 1, 1])
        XCTAssertEqual(withoutLowest[9], 0)
        XCTAssertEqual(withoutLowest[0], 2)
        // Kürzere Gewichtsliste: fehlende Oktaven zählen als 1.
        XCTAssertEqual(r.chroma12(octaveWeights: [0.5])[9], 2.5)
        XCTAssertEqual(r.chroma12(octaveWeights: [0.5])[0], 2)
    }

    func test_classifier_scaleChroma() {
        // Tonleiter-Chroma C-Dur mit betonter Tonika/Quinte → 8B; dieselbe Verteilung
        // auf A als Tonika (a-Moll natürlich, A und E betont) → 8A.
        var cMajor = [Double](repeating: 0, count: 12)
        for (pc, v) in [(0, 3.0), (2, 1.0), (4, 2.0), (5, 1.0), (7, 2.5), (9, 1.0), (11, 1.0)] { cMajor[pc] = v }
        var aMinor = [Double](repeating: 0, count: 12)
        for (pc, v) in [(9, 3.0), (11, 1.0), (0, 2.0), (2, 1.0), (4, 2.5), (5, 1.0), (7, 1.0)] { aMinor[pc] = v }
        for similarity in [ChromaKeyConfig.Similarity.cosine, .correlation] {
            let c = KeyClassifier(profiles: .krumhansl, similarity: similarity)
            XCTAssertEqual(c.classify(cMajor), CamelotKey("8B"), "\(similarity)")
            XCTAssertEqual(c.classify(aMinor), CamelotKey("8A"), "\(similarity)")
        }
        XCTAssertNil(KeyClassifier(profiles: .krumhansl, similarity: .cosine).classify([Double](repeating: 0, count: 12)))
    }

    func test_classify_cachedResultMatchesDirectAnalysis() throws {
        // Ein Chromagramm durch JSON (wie im Harness-Cache) ergibt dieselbe Tonart.
        let prog: [[Int]] = [[45, 57, 60, 64], [38, 57, 62, 65], [40, 56, 59, 64], [45, 57, 60, 64]]
        let result = analyzer.chroma(samples: Self.progression(prog, repeats: 2, sampleRate: 44100), sampleRate: 44100)
        let decoded = try JSONDecoder().decode(ChromaResult.self, from: JSONEncoder().encode(result))
        XCTAssertEqual(decoded, result)
        XCTAssertEqual(analyzer.classify(decoded), CamelotKey("8A"))
    }

    func test_silenceThreshold_isAppliedAtClassification() {
        let quiet = ChromaResult(noteBins: [Double](repeating: 1, count: 72), lowestMIDINote: 24, frameCount: 3, rmsDB: -75)
        XCTAssertNil(analyzer.classify(quiet))
        var config = ChromaKeyConfig()
        config.silenceThresholdDB = -80
        XCTAssertNotNil(ChromaKeyAnalyzer(config: config).classify(quiet))
    }

    // MARK: - Über eine Datei (PCMLoader-Pfad, Stereo)

    func test_analyzeKeyFromFile_cMajor() async throws {
        let prog: [[Int]] = [[48, 60, 64, 67], [41, 60, 65, 69], [43, 59, 62, 67], [48, 60, 64, 67]]
        let samples = Self.progression(prog, repeats: 3, sampleRate: 44100)
        let url = FileManager.default.temporaryDirectory.appending(path: "chroma-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try Self.writeStereoWAV(samples, sampleRate: 44100, to: url)

        let key = try await analyzer.analyzeKey(url: url)
        XCTAssertEqual(key, CamelotKey("8B"))
    }

    // MARK: - Stufe 1: modale Varianten, Obertöne, Confidence, Stimmung, Kompression

    func test_modalVariants_swapTheAlteredDegree() {
        let p = KeyProfiles.braw.adding([.phrygian, .mixolydian])
        XCTAssertEqual(p.templates.count, 4)
        let phrygian = p.templates[2]
        XCTAssertEqual(phrygian.mode, .minor)
        XCTAssertEqual(phrygian.values[1], KeyProfiles.braw.minor[2])   // ♭2 bekommt das Gewicht der 2
        XCTAssertEqual(phrygian.values[2], KeyProfiles.braw.minor[1])
        let mixolydian = p.templates[3]
        XCTAssertEqual(mixolydian.mode, .major)
        XCTAssertEqual(mixolydian.values[10], KeyProfiles.braw.major[11])  // ♭7 bekommt das Gewicht der 7
        XCTAssertEqual(p.name, "braw+phrygian+mixolydian")
    }

    func test_phrygianTemplate_mapsToMinorOfSameTonic() {
        // E phrygisch: E F G A H C D, Tonika E und Quinte H betont, ♭2 (F) deutlich.
        var chroma = [Double](repeating: 0, count: 12)
        for (pc, v) in [(4, 3.0), (5, 1.2), (7, 1.0), (9, 0.8), (11, 2.2), (0, 0.8), (2, 0.6)] { chroma[pc] = v }
        let c = KeyClassifier(profiles: KeyProfiles.braw.adding([.phrygian]), similarity: .cosine)
        XCTAssertEqual(c.classify(chroma), CamelotKey("9A"), "E-Moll")
    }

    func test_estimate_marginIsLargerForClearChroma() {
        let c = KeyClassifier(profiles: .braw, similarity: .cosine)
        var clear = [Double](repeating: 0, count: 12)
        for (pc, v) in [(9, 3.0), (0, 1.5), (4, 2.5), (11, 0.6), (2, 0.6), (5, 0.5), (7, 0.9)] { clear[pc] = v }
        // Nur A und E: passt zu a-Moll wie zu A-Dur und E-Moll fast gleich gut.
        var ambiguous = [Double](repeating: 0, count: 12)
        ambiguous[9] = 1
        ambiguous[4] = 1
        let e1 = c.estimate(clear)!, e2 = c.estimate(ambiguous)!
        XCTAssertEqual(e1.key, CamelotKey("8A"))
        XCTAssertGreaterThan(e1.margin, e2.margin)
        XCTAssertGreaterThanOrEqual(e2.margin, 0)
    }

    func test_overtoneCorrection_subtractsFromHarmonicBins() {
        var bins = [Double](repeating: 0, count: 72)
        bins[9] = 10        // A1
        bins[9 + 19] = 6    // E3 – 3. Harmonische von A1
        bins[9 + 28] = 1    // C#4 – 5. Harmonische
        let r = ChromaResult(noteBins: bins, lowestMIDINote: 24, frameCount: 1, rmsDB: -20)
        let c = r.correctedNoteBins(.init(h3: 0.5, h5: 0.2, h6: 0))
        XCTAssertEqual(c[9], 10)
        XCTAssertEqual(c[28], 1, accuracy: 1e-12)   // 6 − 0.5 · 10
        XCTAssertEqual(c[37], 0)                    // 1 − 0.2 · 10 → abgeschnitten
        XCTAssertEqual(r.correctedNoteBins(.init()), bins)
    }

    func test_tuningSearch_findsDetunedTone() {
        // A4 um +33 Cent verstimmt.
        let f = 440 * pow(2, 0.33 / 12)
        var config = ChromaKeyConfig()
        config.tuningSearch = true
        let r = ChromaKeyAnalyzer(config: config).chroma(samples: Self.tone([f], seconds: 10, sampleRate: 44100), sampleRate: 44100)
        XCTAssertEqual(r.tuningCents, 100.0 / 3, accuracy: 1e-9)
        XCTAssertEqual(Self.argmax(r.noteBins), 45)
        let inTune = ChromaKeyAnalyzer(config: config).chroma(samples: Self.tone([440], seconds: 10, sampleRate: 44100), sampleRate: 44100)
        XCTAssertEqual(inTune.tuningCents, 0)
    }

    func test_frameCompression_normalisesAndCompresses() {
        // Zwei Frames à 2 Bins: [8, 2] und [4, 0]; M = 8.
        let store: [Float] = [8, 2, 4, 0]
        let plain = ChromaPipeline.compressed(store, binCount: 2, eta: 0)
        XCTAssertEqual(plain[0], 1.5, accuracy: 1e-12)    // 8/8 + 4/8
        XCTAssertEqual(plain[1], 0.25, accuracy: 1e-12)
        let log = ChromaPipeline.compressed(store, binCount: 2, eta: 100)
        XCTAssertEqual(log[0], 1 + log1p(50) / log1p(100), accuracy: 1e-12)
        XCTAssertGreaterThan(log[1] / log[0], plain[1] / plain[0], "Kompression hebt leise Bins an")
    }

    func test_spectralID_includesCompressionAndTuning() {
        let a = ChromaKeyConfig()
        var b = a
        b.frameCompression = 10
        var c = a
        c.tuningSearch = true
        var d = a
        d.overtones = .init(h3: 0.3)
        d.profiles = KeyProfiles.braw.adding([.dorian])
        XCTAssertNotEqual(a.spectralID, b.spectralID)
        XCTAssertNotEqual(a.spectralID, c.spectralID)
        XCTAssertEqual(a.spectralID, d.spectralID, "Obertöne und Modi wirken erst bei der Klassifikation")
    }

    // MARK: - PCM-Pfad und AnalysisCoordinator

    func test_analyzeKeyFromPCM_matchesStreamingFromFile() async throws {
        let url = try Self.writeCadenceFile(major: true)
        defer { try? FileManager.default.removeItem(at: url) }
        let pcm = try PCMLoader.load(url: url)
        let fromPCM = analyzer.analyzeChroma(pcm: pcm)
        let fromFile = try await analyzer.analyzeChroma(url: url)
        XCTAssertEqual(fromPCM.frameCount, fromFile.frameCount)
        XCTAssertEqual(fromPCM.noteBins.count, fromFile.noteBins.count)
        // Gleich bis auf Float32-Rundung: vDSP summiert je nach Blockgrenze in
        // leicht anderer Reihenfolge (gemessen ~1e-8 relativ).
        for (a, b) in zip(fromPCM.noteBins, fromFile.noteBins) {
            XCTAssertEqual(a, b, accuracy: max(1e-6, abs(b) * 1e-6), "Blockaufteilung darf das Chromagramm nicht ändern")
        }
        XCTAssertEqual(analyzer.analyzeKey(pcm: pcm), CamelotKey("8B"))
    }

    func test_analysisCoordinator_keyOnly_streamsWithChromaKey() async throws {
        let url = try Self.writeCadenceFile(major: false)
        defer { try? FileManager.default.removeItem(at: url) }
        let result = try await AnalysisCoordinator().analyze(url: url, needsBPM: false, needsKey: true, bpmRange: .universal)
        XCTAssertEqual(result.key, CamelotKey("8A"))
        XCTAssertNil(result.bpm)
    }

    func test_analysisCoordinator_bpmAndKey_shareOneDecode() async throws {
        let url = try Self.writeCadenceFile(major: true)
        defer { try? FileManager.default.removeItem(at: url) }
        let result = try await AnalysisCoordinator().analyze(url: url, needsBPM: true, needsKey: true, bpmRange: .universal)
        XCTAssertEqual(result.key, CamelotKey("8B"))
    }

    /// C-Dur- bzw. a-Moll-Kadenz als Stereo-WAV im Temp-Ordner.
    static func writeCadenceFile(major: Bool) throws -> URL {
        let prog: [[Int]] = major
            ? [[48, 60, 64, 67], [41, 60, 65, 69], [43, 59, 62, 67], [48, 60, 64, 67]]
            : [[45, 57, 60, 64], [38, 57, 62, 65], [40, 56, 59, 64], [45, 57, 60, 64]]
        let url = FileManager.default.temporaryDirectory.appending(path: "cadence-\(UUID().uuidString).wav")
        try writeStereoWAV(progression(prog, repeats: 3, sampleRate: 44100), sampleRate: 44100, to: url)
        return url
    }

    // MARK: - Signal-Helfer

    static func hz(_ midi: Int) -> Double { 440 * pow(2, Double(midi - 69) / 12) }

    /// Summe reiner Sinustöne, Amplitude gesamt ≤ 0.5.
    static func tone(_ freqs: [Double], seconds: Double, sampleRate: Double) -> [Float] {
        let n = Int(seconds * sampleRate)
        let amp = 0.5 / Double(freqs.count)
        return (0..<n).map { i in
            let t = Double(i) / sampleRate
            return Float(freqs.reduce(0) { $0 + amp * sin(2 * .pi * $1 * t) })
        }
    }

    /// Akkordfolge, je Akkord 2 s, Töne mit 4 abklingenden Obertönen.
    static func progression(_ chords: [[Int]], repeats: Int, sampleRate: Double) -> [Float] {
        let chordLen = Int(2 * sampleRate)
        var out: [Float] = []
        out.reserveCapacity(chordLen * chords.count * repeats)
        for _ in 0..<repeats {
            for chord in chords {
                var seg = [Float](repeating: 0, count: chordLen)
                for midi in chord {
                    let f = hz(midi)
                    for h in 1...4 where f * Double(h) < 2000 {
                        let a = Float(0.12 / Double(h))
                        let w = 2 * Double.pi * f * Double(h) / sampleRate
                        for i in 0..<chordLen { seg[i] += a * Float(sin(w * Double(i))) }
                    }
                }
                out += seg
            }
        }
        return out
    }

    /// Schreibt Mono-Samples auf beide Kanäle. Eigene Funktion, damit die
    /// Datei beim Rücksprung geschlossen ist (der WAV-Header wird erst dann fertig).
    static func writeStereoWAV(_ samples: [Float], sampleRate: Double, to url: URL) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))!
        buffer.frameLength = AVAudioFrameCount(samples.count)
        for ch in 0..<2 {
            samples.withUnsafeBufferPointer { src in
                buffer.floatChannelData![ch].update(from: src.baseAddress!, count: samples.count)
            }
        }
        try file.write(from: buffer)
    }

    static func argmax(_ v: [Double]) -> Int { v.indices.max { v[$0] < v[$1] }! }
}
