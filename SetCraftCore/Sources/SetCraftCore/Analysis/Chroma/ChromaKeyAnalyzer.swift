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
        try await withCheckedThrowingContinuation { continuation in
            Self.queue.async {
                continuation.resume(with: Result { try self.analyzeKeySync(url: url) })
            }
        }
    }

    /// Synchrone Variante; blockiert, bis die Datei dekodiert ist.
    public func analyzeKeySync(url: URL) throws -> CamelotKey? {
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
        return classify(pipeline.finish())
    }

    // MARK: - Für Tests und Harness

    /// Chroma eines Mono-Signals im Speicher.
    func chroma(samples: [Float], sampleRate: Double) -> ChromaResult {
        let p = ChromaPipeline(config: config, sampleRate: sampleRate)
        samples.withUnsafeBufferPointer { p.feed($0) }
        return p.finish()
    }

    func analyzeKey(samples: [Float], sampleRate: Double) -> CamelotKey? {
        classify(chroma(samples: samples, sampleRate: sampleRate))
    }

    /// Vergleicht den 12er-Vektor mit allen 24 rotierten Profilen.
    func classify(_ result: ChromaResult) -> CamelotKey? {
        guard !result.isSilent else { return nil }
        let x = result.chroma12
        guard x.contains(where: { $0 > 0 }) else { return nil }
        var best: (score: Double, key: CamelotKey)?
        for mode in [CamelotKey.Mode.minor, .major] {
            for tonic in 0..<12 {
                let y = config.profiles.rotated(mode, tonic: tonic)
                let s = Self.similarity(x, y, config.similarity)
                if best == nil || s > best!.score {
                    best = (s, CamelotKey(tonic: tonic, mode: mode))
                }
            }
        }
        return best?.key
    }

    static func similarity(_ x: [Double], _ y: [Double], _ kind: ChromaKeyConfig.Similarity) -> Double {
        var a = x, b = y
        if kind == .correlation {
            let ma = vDSP.mean(a), mb = vDSP.mean(b)
            a = vDSP.add(-ma, a)
            b = vDSP.add(-mb, b)
        }
        let denom = (vDSP.sumOfSquares(a) * vDSP.sumOfSquares(b)).squareRoot()
        return denom > 0 ? vDSP.dot(a, b) / denom : 0
    }
}

/// Ergebnis der Spektralanalyse eines Tracks.
struct ChromaResult: Sendable {
    /// 72 Bins (Default), über alle Frames summiert. Index 0 = tiefste Note.
    let chroma72: [Double]
    /// Auf Tonklassen gefaltet, Index 0 = C … 11 = H.
    let chroma12: [Double]
    let frameCount: Int
    let rmsDB: Double
    let isSilent: Bool
}

// MARK: - Pipeline

/// Zustand einer laufenden Analyse. Nimmt beliebig grosse Blöcke entgegen,
/// damit der Track nie komplett in voller Auflösung im Speicher liegt.
final class ChromaPipeline {

    private let config: ChromaKeyConfig
    private let factor: Int
    private let lowpass: [Float]
    private let kernel: SpectralKernel
    private let fft: FFTSetup
    private let log2n: vDSP_Length
    private let window: [Float]

    /// Eingangs-Samples, die der Dezimierer noch nicht verbraucht hat.
    private var pending: [Float] = []
    /// Dezimiertes Signal, das noch keinen vollen Frame ergibt.
    private var frameBuffer: [Float] = []
    private var sum72: [Double]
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

        kernel = SpectralKernel(config: config, sampleRate: decimatedRate)
        log2n = vDSP_Length(config.fftSize.trailingZeroBitCount)
        fft = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))!
        window = vDSP.window(ofType: Float.self, usingSequence: .blackman, count: config.fftSize, isHalfWindow: false)

        sum72 = Array(repeating: 0, count: config.binCount)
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
        var chroma12 = [Double](repeating: 0, count: 12)
        for (k, v) in sum72.enumerated() {
            chroma12[(config.lowestMIDINote + k) % 12] += v
        }
        let rms = inputCount > 0 ? (sumSquares / Double(inputCount)).squareRoot() : 0
        let rmsDB = rms > 0 ? 20 * log10(rms) : -.infinity
        return ChromaResult(chroma72: sum72, chroma12: chroma12, frameCount: frames,
                            rmsDB: rmsDB, isSilent: rmsDB < config.silenceThresholdDB)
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
        kernel.apply(magnitude, accumulatingInto: &sum72)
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

    init(config: ChromaKeyConfig, sampleRate s: Double) {
        let n = Double(config.fftSize)
        let q = config.qStretch * (pow(2, 1.0 / 12) - 1)          // (2.6)
        let maxBin = config.fftSize / 2 - 1
        rows = (0..<config.binCount).map { k in
            let midi = Double(config.lowestMIDINote + k)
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
