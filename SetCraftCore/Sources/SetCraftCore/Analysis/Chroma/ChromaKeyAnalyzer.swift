import Accelerate
import Foundation

/// Key-Erkennung im Eigenbau, umgesetzt nach der publizierten Beschreibung in
/// Ibrahim Sha'ath: *Estimation of key in digital music recordings*, MSc,
/// Birkbeck 2011, Kapitel 2. Nur Accelerate, kein Fremdcode
/// (docs/design/KEY-spec.md).
///
/// Pipeline: Mono → Tiefpass + Dezimierung → Blackman-gefensterte FFT-Frames
/// → Direct Spectral Kernel (72 Bins, C1–B6) → über die Zeit summiert →
/// auf 12 Tonklassen gefaltet → Vergleich mit 24 Tonprofilen.
public struct ChromaKeyAnalyzer: KeyAnalyzer {

    public let config: ChromaKeyConfig

    public init(config: ChromaKeyConfig = .default) {
        self.config = config
    }

    /// Datei-I/O kann bei Netz-Quellen blockieren, deshalb weder auf dem
    /// MainActor noch auf dem Cooperative Pool (siehe CLAUDE.md).
    private static let queue = DispatchQueue(label: "ch.setcraft.core.chroma-key",
                                             qos: .utility, attributes: .concurrent)

    public func analyzeKey(url: URL) async throws -> CamelotKey? {
        classify(try await analyzeChroma(url: url))
    }

    /// Nur die Spektralanalyse, ohne Klassifikation – für Harness und Cache.
    public func analyzeChroma(url: URL) async throws -> ChromaResult {
        try await withCheckedThrowingContinuation { continuation in
            Self.queue.async {
                continuation.resume(with: Result { try self.analyzeChromaSync(url: url) })
            }
        }
    }

    /// Synchrone Variante; blockiert, bis die Datei dekodiert ist.
    public func analyzeKeySync(url: URL) throws -> CamelotKey? {
        classify(try analyzeChromaSync(url: url))
    }

    /// Synchrone Spektralanalyse; blockiert, bis die Datei dekodiert ist.
    public func analyzeChromaSync(url: URL) throws -> ChromaResult {
        var pipeline: ChromaPipeline?
        try PCMLoader.stream(
            url: url,
            onStart: { format in
                // Kann nach einem Decoder-Neustart erneut kommen: von vorn beginnen.
                pipeline = ChromaPipeline(config: config, sampleRate: format.sampleRate)
            },
            onBlock: { block in pipeline?.feed(block) }
        )
        guard let pipeline else { throw AnalysisError.noSamples(url) }
        return pipeline.finish()
    }

    /// Spektralanalyse auf bereits dekodiertem Mono-PCM (aus `PCMLoader.load`),
    /// damit BPM- und Key-Analyse dieselbe Dekodierung teilen. Gefüttert wird
    /// blockweise, damit die internen Puffer klein bleiben.
    public func analyzeChroma(pcm: PCMLoader.PCM) -> ChromaResult {
        let pipeline = ChromaPipeline(config: config, sampleRate: pcm.sampleRate)
        pcm.samples.withUnsafeBytes { raw in
            let all = raw.bindMemory(to: Float.self)
            let chunk = 1 << 16
            var offset = 0
            while offset < all.count {
                let n = min(chunk, all.count - offset)
                pipeline.feed(UnsafeBufferPointer(rebasing: all[offset..<offset + n]))
                offset += n
            }
        }
        return pipeline.finish()
    }

    /// Tonart aus bereits dekodiertem Mono-PCM; `nil` bei Stille.
    public func analyzeKey(pcm: PCMLoader.PCM) -> CamelotKey? {
        classify(analyzeChroma(pcm: pcm))
    }

    /// Bestimmt die Tonart aus einem fertigen Chromagramm mit den
    /// Klassifikations-Parametern dieser Konfiguration. `nil` bei Stille.
    public func classify(_ result: ChromaResult) -> CamelotKey? {
        classify(result, using: KeyClassifier(profiles: config.profiles, similarity: config.similarity))
    }

    /// Wie `classify(_:)`, aber mit einem vorberechneten Klassifikator – für
    /// viele Tracks mit derselben Konfiguration (Harness). `classifier` muss aus
    /// `config.profiles` und `config.similarity` gebaut sein.
    public func classify(_ result: ChromaResult, using classifier: KeyClassifier) -> CamelotKey? {
        estimate(result, using: classifier)?.key
    }

    /// Wie `classify(_:)`, zusätzlich mit Sicherheitsmass (`KeyClassifier.Estimate.margin`).
    public func estimate(_ result: ChromaResult) -> KeyClassifier.Estimate? {
        estimate(result, using: KeyClassifier(profiles: config.profiles, similarity: config.similarity))
    }

    public func estimate(_ result: ChromaResult, using classifier: KeyClassifier) -> KeyClassifier.Estimate? {
        guard !result.isSilent(thresholdDB: config.silenceThresholdDB) else { return nil }
        return classifier.estimate(result.chroma12(octaveWeights: config.octaveWeights, overtones: config.overtones))
    }

    // MARK: - Für Tests

    /// Chroma eines Mono-Signals im Speicher.
    func chroma(samples: [Float], sampleRate: Double) -> ChromaResult {
        let p = ChromaPipeline(config: config, sampleRate: sampleRate)
        samples.withUnsafeBufferPointer { p.feed($0) }
        return p.finish()
    }

    func analyzeKey(samples: [Float], sampleRate: Double) -> CamelotKey? {
        classify(chroma(samples: samples, sampleRate: sampleRate))
    }
}

/// Ergebnis der Spektralanalyse eines Tracks: das über alle Frames summierte
/// Chromagramm vor der Faltung auf 12 Tonklassen.
public struct ChromaResult: Sendable, Codable, Equatable {
    /// Ein Bin pro Halbton ab `lowestMIDINote` (Default 72 Bins, C1–B6).
    public let noteBins: [Double]
    /// MIDI-Nummer von `noteBins[0]`.
    public let lowestMIDINote: Int
    public let frameCount: Int
    /// RMS des ganzen Tracks in dBFS, nach unten auf −200 begrenzt (auch für leere Eingaben).
    public let rmsDB: Double
    /// Bei `tuningSearch`: gewählte Verschiebung der Notenfenster in Cent (sonst 0).
    public let tuningCents: Double

    public init(noteBins: [Double], lowestMIDINote: Int, frameCount: Int, rmsDB: Double, tuningCents: Double = 0) {
        self.noteBins = noteBins
        self.lowestMIDINote = lowestMIDINote
        self.frameCount = frameCount
        self.rmsDB = rmsDB
        self.tuningCents = tuningCents
    }

    public func isSilent(thresholdDB: Double) -> Bool { rmsDB < thresholdDB }

    /// Auf Tonklassen gefaltet (Index 0 = C … 11 = H), alle Oktaven gleich gewichtet.
    public var chroma12: [Double] { chroma12(octaveWeights: []) }

    /// Auf Tonklassen gefaltet, Oktave `o` (ab `lowestMIDINote`) mit
    /// `octaveWeights[o]` gewichtet. Fehlende Einträge zählen als 1.
    public func chroma12(octaveWeights: [Double]) -> [Double] {
        Self.fold(noteBins, lowestMIDINote: lowestMIDINote, octaveWeights: octaveWeights)
    }

    /// Wie `chroma12(octaveWeights:)`, vorher mit Obertonkorrektur.
    public func chroma12(octaveWeights: [Double], overtones: ChromaKeyConfig.OvertoneCorrection) -> [Double] {
        Self.fold(correctedNoteBins(overtones), lowestMIDINote: lowestMIDINote, octaveWeights: octaveWeights)
    }

    /// Zieht von jedem Bin den Anteil ab, den die Obertöne tieferer Töne
    /// beisteuern, und schneidet bei 0 ab. Linear – wirkt auf das summierte
    /// Chromagramm deshalb wie Frame für Frame (bis auf das Abschneiden).
    public func correctedNoteBins(_ overtones: ChromaKeyConfig.OvertoneCorrection) -> [Double] {
        guard !overtones.isNone else { return noteBins }
        var out = noteBins
        for (k, v) in noteBins.enumerated() where v > 0 {
            for term in overtones.terms where term.amount > 0 && k + term.offset < out.count {
                out[k + term.offset] -= term.amount * v
            }
        }
        return out.map { max(0, $0) }
    }

    private static func fold(_ bins: [Double], lowestMIDINote: Int, octaveWeights: [Double]) -> [Double] {
        var out = [Double](repeating: 0, count: 12)
        for (k, v) in bins.enumerated() {
            let octave = k / 12
            let w = octave < octaveWeights.count ? octaveWeights[octave] : 1
            out[(lowestMIDINote + k) % 12] += w * v
        }
        return out
    }
}

// MARK: - Pipeline

/// Zustand einer laufenden Analyse. Nimmt beliebig grosse Blöcke entgegen,
/// damit der Track nie komplett in voller Auflösung im Speicher liegt.
final class ChromaPipeline {

    private let config: ChromaKeyConfig
    private let factor: Int
    private let lowpass: [Float]
    /// Ein Kernel, oder drei bei `tuningSearch` (⅓ Halbton tiefer, Mitte, höher).
    private let kernels: [SpectralKernel]
    private let offsetsCents: [Double]
    private let fft: FFTSetup
    private let log2n: vDSP_Length
    private let window: [Float]

    /// Eingangs-Samples, die der Dezimierer noch nicht verbraucht hat.
    private var pending: [Float] = []
    /// Dezimiertes Signal, das noch keinen vollen Frame ergibt.
    private var frameBuffer: [Float] = []
    /// Summe der Notenbins je Kernel.
    private var noteSums: [[Double]]
    /// Bei `frameCompression`: alle Frames je Kernel, denn die Kompression
    /// braucht den Höchstwert des ganzen Tracks.
    private var frameStore: [[Float]]
    private var frameNotes: [Double]
    private var frames = 0
    private var sumSquares: Double = 0
    private var inputCount = 0

    // Arbeitsspeicher pro Frame
    private var windowed: [Float]
    private var real: [Float]
    private var imag: [Float]
    private var magnitude: [Float]

    init(config: ChromaKeyConfig, sampleRate: Double) {
        precondition(config.fftSize > 0 && config.fftSize & (config.fftSize - 1) == 0, "fftSize muss eine Zweierpotenz sein")
        self.config = config
        factor = config.decimationFactor(for: sampleRate)
        let decimatedRate = sampleRate / Double(factor)

        var taps = Int((Double(config.lowpassTapsAt44k) * sampleRate / 44100).rounded())
        taps |= 1   // ungerade → symmetrisch um ein Mittel-Sample
        lowpass = factor > 1 ? Self.lowpassFIR(taps: taps, cutoff: config.lowpassCutoffHz, sampleRate: sampleRate) : [1]

        offsetsCents = config.tuningSearch ? [0, -100.0 / 3, 100.0 / 3] : [0]
        kernels = offsetsCents.map { SpectralKernel(config: config, sampleRate: decimatedRate, offsetSemitones: $0 / 100) }
        log2n = vDSP_Length(config.fftSize.trailingZeroBitCount)
        fft = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))!
        window = vDSP.window(ofType: Float.self, usingSequence: .blackman, count: config.fftSize, isHalfWindow: false)

        noteSums = Array(repeating: Array(repeating: 0, count: config.binCount), count: offsetsCents.count)
        frameStore = Array(repeating: [], count: offsetsCents.count)
        frameNotes = Array(repeating: 0, count: config.binCount)
        windowed = Array(repeating: 0, count: config.fftSize)
        real = Array(repeating: 0, count: config.fftSize / 2)
        imag = Array(repeating: 0, count: config.fftSize / 2)
        magnitude = Array(repeating: 0, count: config.fftSize / 2)
    }

    deinit { vDSP_destroy_fftsetup(fft) }

    func feed(_ block: UnsafeBufferPointer<Float>) {
        guard !block.isEmpty else { return }
        inputCount += block.count
        var sq: Float = 0
        vDSP_svesq(block.baseAddress!, 1, &sq, vDSP_Length(block.count))
        sumSquares += Double(sq)

        pending.append(contentsOf: block)
        let p = lowpass.count
        guard pending.count >= p else { return }
        let outCount = (pending.count - p) / factor + 1
        var out = [Float](repeating: 0, count: outCount)
        vDSP_desamp(pending, vDSP_Stride(factor), lowpass, &out, vDSP_Length(outCount), vDSP_Length(p))
        pending.removeFirst(outCount * factor)
        frameBuffer.append(contentsOf: out)

        while frameBuffer.count >= config.fftSize {
            processFrame(frameBuffer[0..<config.fftSize])
            frameBuffer.removeFirst(config.hopSize)
        }
    }

    func finish() -> ChromaResult {
        // Kurze Signale (< 1 Frame): einmal mit Nullen auffüllen statt nichts zu liefern.
        if frames == 0 && !frameBuffer.isEmpty {
            let padded = frameBuffer + [Float](repeating: 0, count: config.fftSize - frameBuffer.count)
            processFrame(padded[...])
        }
        let rms = inputCount > 0 ? (sumSquares / Double(inputCount)).squareRoot() : 0
        let rmsDB = rms > 0 ? max(-200, 20 * log10(rms)) : -200

        // Stimmung: die Kernel-Variante mit der meisten (unkomprimierten) Energie.
        var chosen = 0
        for i in noteSums.indices.dropFirst() where noteSums[i].reduce(0, +) > noteSums[chosen].reduce(0, +) {
            chosen = i
        }
        var bins = noteSums[chosen]
        if let eta = config.frameCompression {
            bins = Self.compressed(frameStore[chosen], binCount: config.binCount, eta: eta)
        }
        return ChromaResult(noteBins: bins, lowestMIDINote: config.lowestMIDINote,
                            frameCount: frames, rmsDB: rmsDB, tuningCents: offsetsCents[chosen])
    }

    /// Summe über die Frames von `log(1 + η·v/M) / log(1 + η)`, M = Höchstwert
    /// aller Frames. η = 0 heisst: nur auf M normiert, ohne Kompression.
    static func compressed(_ store: [Float], binCount: Int, eta: Double) -> [Double] {
        var out = [Double](repeating: 0, count: binCount)
        guard let m = store.max(), m > 0 else { return out }
        let denom = eta > 0 ? log1p(eta) : 1
        for (i, v) in store.enumerated() {
            let x = Double(v) / Double(m)
            out[i % binCount] += eta > 0 ? log1p(eta * x) / denom : x
        }
        return out
    }

    private func processFrame(_ frame: ArraySlice<Float>) {
        let n = config.fftSize
        frame.withUnsafeBufferPointer { src in
            vDSP_vmul(src.baseAddress!, 1, window, 1, &windowed, 1, vDSP_Length(n))
        }
        real.withUnsafeMutableBufferPointer { rp in
            imag.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                windowed.withUnsafeBytes { raw in
                    vDSP_ctoz(raw.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(n / 2))
                }
                vDSP_fft_zrip(fft, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                // imagp[0] enthält bei zrip den Nyquist-Wert; Bin 0 (DC) brauchen wir nicht.
                split.imagp[0] = 0
                vDSP_zvabs(&split, 1, &magnitude, 1, vDSP_Length(n / 2))
            }
        }
        for (i, kernel) in kernels.enumerated() {
            for j in frameNotes.indices { frameNotes[j] = 0 }
            kernel.apply(magnitude, accumulatingInto: &frameNotes)
            for j in frameNotes.indices { noteSums[i][j] += frameNotes[j] }
            if config.frameCompression != nil {
                frameStore[i].append(contentsOf: frameNotes.map(Float.init))
            }
        }
        frames += 1
    }

    /// Gefensterter Sinc-Tiefpass (Hamming), DC-Verstärkung 1.
    static func lowpassFIR(taps: Int, cutoff: Double, sampleRate: Double) -> [Float] {
        let fc = cutoff / sampleRate          // normiert auf die Abtastrate
        let mid = Double(taps - 1) / 2
        var h = (0..<taps).map { i -> Double in
            let x = Double(i) - mid
            let sinc = x == 0 ? 2 * fc : sin(2 * .pi * fc * x) / (.pi * x)
            let w = 0.54 - 0.46 * cos(2 * .pi * Double(i) / Double(taps - 1))
            return sinc * w
        }
        let sum = h.reduce(0, +)
        h = h.map { $0 / sum }
        return h.map(Float.init)
    }
}

// MARK: - Direct Spectral Kernel (§2.3.3)

/// Dünn besetzte Kernel-Matrix: pro Notenbin ein zusammenhängender Bereich
/// von FFT-Bins mit Gewichten nach Formel (2.4)–(2.8).
struct SpectralKernel: Sendable {
    struct Row: Sendable {
        let firstBin: Int
        let weights: [Float]
    }
    let rows: [Row]

    init(config: ChromaKeyConfig, sampleRate s: Double, offsetSemitones: Double = 0) {
        let n = Double(config.fftSize)
        let q = config.qStretch * (pow(2, 1.0 / 12) - 1)          // (2.6)
        let maxBin = config.fftSize / 2 - 1
        rows = (0..<config.binCount).map { k in
            let midi = Double(config.lowestMIDINote + k) + offsetSemitones
            let f = 440 * pow(2, (midi - 69) / 12)
            let l = (1 - q / 2) * f * n / s                        // (2.4)
            let r = (1 + q / 2) * f * n / s                        // (2.5)
            let lo = max(1, Int(l.rounded(.up)))
            let hi = min(maxBin, Int(r.rounded(.down)))
            guard hi >= lo else { return Row(firstBin: lo, weights: []) }
            let w = (lo...hi).map { b in 1 - cos(2 * .pi * (Double(b) - l) / (r - l)) }   // (2.8)
            let wSum = w.reduce(0, +)
            let c = w.map { Float(wSum > 0 ? $0 * f / wSum : 0) }                          // (2.7)
            return Row(firstBin: lo, weights: c)
        }
    }

    func apply(_ magnitude: [Float], accumulatingInto sum: inout [Double]) {
        magnitude.withUnsafeBufferPointer { mag in
            for (k, row) in rows.enumerated() where !row.weights.isEmpty {
                var v: Float = 0
                vDSP_dotpr(mag.baseAddress! + row.firstBin, 1, row.weights, 1, &v, vDSP_Length(row.weights.count))
                sum[k] += Double(v)
            }
        }
    }
}
