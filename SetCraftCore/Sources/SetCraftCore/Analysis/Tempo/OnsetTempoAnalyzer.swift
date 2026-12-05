import Accelerate
import Foundation

/// Tempo-Erkennung im Eigenbau, umgesetzt nach der publizierten Beschreibung in
/// G. Tzanetakis & G. Percival: *An effective, simple tempo estimation method
/// based on self-similarity and regularity*, ICASSP 2013. Nur Accelerate, kein
/// Fremdcode (docs/design/BPM-spec.md).
///
/// Pipeline: Mono → Onset-Stärke-Signal (positiver Flux des log-Spektrums,
/// Tiefpass) → verallgemeinerte Autokorrelation je 6-s-Fenster → Beat-Histogramm
/// → Kandidaten → Bewertung per Pulsfolgen → Verdopplungs-Heuristik →
/// Präzision: Beat-Positionen per dynamischer Programmierung nach D. P. W. Ellis,
/// *Beat Tracking by Dynamic Programming* (JNMR 2007), Tempo per robuster
/// Regression. Die Oktav-Korrektur des `BPMRangePreset` kommt erst danach.
public struct OnsetTempoAnalyzer: BPMAnalyzer {

    public let config: TempoConfig

    public init(config: TempoConfig = .default) {
        self.config = config
    }

    /// Datei-I/O kann bei Netz-Quellen blockieren, deshalb weder auf dem
    /// MainActor noch auf dem Cooperative Pool (siehe CLAUDE.md).
    private static let queue = DispatchQueue(label: "ch.setcraft.core.onset-tempo",
                                             qos: .utility, attributes: .concurrent)

    public func analyzeBPM(url: URL, expectedRange: BPMRangePreset) async throws -> Double {
        expectedRange.corrected(try await analyzeRawBPM(url: url))
    }

    /// Tempo ohne Oktav-Korrektur.
    public func analyzeRawBPM(url: URL) async throws -> Double {
        try await analyzeTempo(url: url).bpm
    }

    /// Tempo mit Zusatzangaben (grobes Tempo, erster Beat), ohne Oktav-Korrektur.
    public func analyzeTempo(url: URL) async throws -> TempoEstimate {
        try await withCheckedThrowingContinuation { continuation in
            Self.queue.async {
                continuation.resume(with: Result { try self.analyzeTempoSync(url: url) })
            }
        }
    }

    /// Synchrone Variante; blockiert, bis die Datei dekodiert ist.
    public func analyzeTempoSync(url: URL) throws -> TempoEstimate {
        let signal = try onsetSignal(url: url)
        guard let estimate = estimateTempo(signal) else {
            throw AnalysisError.analysisFailed(url, reason: "kein Tempo erkennbar")
        }
        return estimate
    }

    /// Wie weit ein starres Beatgrid mit `bpm` am Trackende von den Onsets
    /// abweicht (BPM-spec §6.2). `bpm` in der Oktave, in der das Grid liegen soll.
    public func gridDrift(url: URL, bpm: Double) async throws -> GridDrift? {
        try await withCheckedThrowingContinuation { continuation in
            Self.queue.async {
                continuation.resume(with: Result {
                    let signal = try self.onsetSignal(url: url)
                    return BeatTracker(config: self.config).drift(signal, bpm: bpm)
                })
            }
        }
    }

    private func onsetSignal(url: URL) throws -> OnsetSignal {
        var oss: OnsetStrength?
        try PCMLoader.stream(
            url: url,
            onStart: { format in
                // Kann nach einem Decoder-Neustart erneut kommen: von vorn beginnen.
                oss = OnsetStrength(config: config, sampleRate: format.sampleRate)
            },
            onBlock: { block in oss?.feed(block) }
        )
        guard let oss else { throw AnalysisError.noSamples(url) }
        return oss.finish()
    }

    /// Tempo ohne Oktav-Korrektur aus bereits dekodiertem Mono-PCM (gemeinsame
    /// Dekodierung mit der Key-Analyse); `nil` bei Stille.
    public func analyzeRawBPM(pcm: PCMLoader.PCM) -> Double? {
        analyzeTempo(pcm: pcm)?.bpm
    }

    public func analyzeTempo(pcm: PCMLoader.PCM) -> TempoEstimate? {
        let oss = OnsetStrength(config: config, sampleRate: pcm.sampleRate)
        pcm.samples.withUnsafeBytes { raw in
            let all = raw.bindMemory(to: Float.self)
            let chunk = 1 << 16
            var offset = 0
            while offset < all.count {
                let n = min(chunk, all.count - offset)
                oss.feed(UnsafeBufferPointer(rebasing: all[offset..<offset + n]))
                offset += n
            }
        }
        return estimateTempo(oss.finish())
    }

    // MARK: - Für Tests

    func rawBPM(samples: [Float], sampleRate: Double) -> Double? {
        tempo(samples: samples, sampleRate: sampleRate)?.bpm
    }

    func tempo(samples: [Float], sampleRate: Double) -> TempoEstimate? {
        estimateTempo(onsetSignal(samples: samples, sampleRate: sampleRate))
    }

    func onsetSignal(samples: [Float], sampleRate: Double) -> OnsetSignal {
        let oss = OnsetStrength(config: config, sampleRate: sampleRate)
        samples.withUnsafeBufferPointer { oss.feed($0) }
        return oss.finish()
    }

    func estimateTempo(_ signal: OnsetSignal) -> TempoEstimate? {
        guard signal.rmsDB >= config.silenceThresholdDB,
              let coarse = TempoInduction(config: config).tempo(signal) else { return nil }
        guard config.refinePrecision,
              let fine = BeatTracker(config: config).refine(signal, coarseBPM: coarse) else {
            return TempoEstimate(bpm: coarse, coarseBPM: coarse, firstBeatSeconds: nil, beatsUsed: 0)
        }
        return fine
    }
}

/// Ergebnis der Tempo-Analyse, ohne Oktav-Korrektur.
public struct TempoEstimate: Sendable, Equatable {
    /// Tempo; mit Präzisionsschritt aus der Regression über alle Beats.
    public let bpm: Double
    /// Grobes Tempo aus dem Beat-Histogramm (0.25-BPM-Raster).
    public let coarseBPM: Double
    /// Zeit des ersten Grid-Beats ab Trackbeginn in Sekunden (nur mit Präzisionsschritt).
    public let firstBeatSeconds: Double?
    /// Anzahl Beats, die in die Regression eingingen (0 = nicht verfeinert).
    public let beatsUsed: Int

    public var isRefined: Bool { beatsUsed > 0 }
}

/// Abweichung eines starren Beatgrids am Trackende (BPM-spec §6.2).
public struct GridDrift: Sendable, Equatable {
    /// Verschiebung des Rhythmus-Musters am Ende gegenüber dem Anfang, in Beats (−0.5…0.5).
    public let driftBeats: Double
    /// Korrelation der beiden Muster (−1…1). Niedrig, wenn das Grid schon
    /// innerhalb der Abschnitte verrutscht und die Muster verschmieren.
    public let coherence: Double
    /// Abstand zwischen frühem und spätem Abschnitt in Sekunden.
    public let spanSeconds: Double
    public let durationSeconds: Double

    /// „Liegt am Trackende noch auf dem Kick": Muster ähnlich und höchstens ¼ Beat verschoben.
    public var isOnBeat: Bool { coherence >= 0.5 && abs(driftBeats) <= 0.25 }
}

// MARK: - Onset-Stärke-Signal (§2.1)

struct OnsetSignal: Sendable {
    /// Onset-Stärke je STFT-Hop, tiefpassgefiltert.
    let values: [Double]
    /// Abtastrate des Signals in Hz (Sample-Rate / Hop).
    let rate: Double
    /// RMS des Eingangs in dBFS, nach unten auf −200 begrenzt.
    let rmsDB: Double
}

/// Spectral Flux auf dem log-komprimierten Betragsspektrum, blockweise gefüttert.
final class OnsetStrength {

    private let config: TempoConfig
    private let n: Int
    private let hop: Int
    private let rate: Double
    private let log2n: vDSP_Length
    private let fft: FFTSetup
    private let window: [Float]
    /// Faktor von zrip-Betrag auf normierten Betrag (Vollaussteuerung ≈ 1).
    private let scale: Float
    private let bassBins: Int

    private var pending: [Float] = []
    private var prevLog: [Float]
    private var isFirstFrame = true
    private var flux: [Double] = []
    private var sumSquares: Double = 0
    private var inputCount = 0

    private var windowed: [Float]
    private var real: [Float]
    private var imag: [Float]
    private var magnitude: [Float]
    private var logMag: [Float]

    init(config: TempoConfig, sampleRate: Double) {
        self.config = config
        n = config.fftSize(for: sampleRate)
        hop = n / 2
        rate = sampleRate / Double(hop)
        log2n = vDSP_Length(n.trailingZeroBitCount)
        fft = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))!
        window = vDSP.window(ofType: Float.self, usingSequence: .hamming, count: n, isHalfWindow: false)
        // zrip liefert das Doppelte des DFT-Betrags; ein Sinus der Amplitude A
        // hat im DFT-Betrag ≈ A·Σw/2.
        scale = 0.5 / (window.reduce(0, +) / 2)
        // Bins, deren Mittenfrequenz unter der Grenze liegt (bei 256 Punkten: Bin 0 und 1,
        // denn ein Bin ist 172 Hz breit; Bin 0 wird als Gleichanteil ohnehin genullt).
        bassBins = min(n / 2, Int(config.bassCutoffHz / (sampleRate / Double(n))) + 1)
        prevLog = Array(repeating: 0, count: n / 2)
        windowed = Array(repeating: 0, count: n)
        real = Array(repeating: 0, count: n / 2)
        imag = Array(repeating: 0, count: n / 2)
        magnitude = Array(repeating: 0, count: n / 2)
        logMag = Array(repeating: 0, count: n / 2)
    }

    deinit { vDSP_destroy_fftsetup(fft) }

    func feed(_ block: UnsafeBufferPointer<Float>) {
        guard !block.isEmpty else { return }
        inputCount += block.count
        var sq: Float = 0
        vDSP_svesq(block.baseAddress!, 1, &sq, vDSP_Length(block.count))
        sumSquares += Double(sq)

        pending.append(contentsOf: block)
        var start = 0
        while pending.count - start >= n {
            processFrame(at: start)
            start += hop
        }
        if start > 0 { pending.removeFirst(start) }
    }

    private func processFrame(at start: Int) {
        pending.withUnsafeBufferPointer { src in
            vDSP_vmul(src.baseAddress! + start, 1, window, 1, &windowed, 1, vDSP_Length(n))
        }
        real.withUnsafeMutableBufferPointer { rp in
            imag.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                windowed.withUnsafeBytes { raw in
                    vDSP_ctoz(raw.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(n / 2))
                }
                vDSP_fft_zrip(fft, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                // DC und Nyquist (in imagp[0]) tragen nichts zum Rhythmus bei.
                split.realp[0] = 0
                split.imagp[0] = 0
                vDSP_zvabs(&split, 1, &magnitude, 1, vDSP_Length(n / 2))
            }
        }
        let gamma = Float(config.logGamma)
        var sum = 0.0
        for f in 0..<(n / 2) {
            let lm = log1pf(gamma * magnitude[f] * scale)
            logMag[f] = lm
            let d = lm - prevLog[f]
            if d > 0 { sum += Double(d) * (f < bassBins ? config.bassWeight : 1) }
        }
        swap(&prevLog, &logMag)
        // Der erste Frame hat keinen Vorgänger – sein „Flux" wäre nur der Einsatz des Signals.
        flux.append(isFirstFrame ? 0 : sum)
        isFirstFrame = false
    }

    func finish() -> OnsetSignal {
        let taps = Self.lowpass(taps: config.ossLowpassTaps, cutoff: config.ossLowpassHz, rate: rate)
        var filtered = [Double](repeating: 0, count: flux.count)
        for i in flux.indices {
            var v = 0.0
            for (j, h) in taps.enumerated() where i - j >= 0 { v += h * flux[i - j] }
            filtered[i] = v
        }
        let rms = inputCount > 0 ? (sumSquares / Double(inputCount)).squareRoot() : 0
        let rmsDB = rms > 0 ? max(-200, 20 * log10(rms)) : -200
        return OnsetSignal(values: filtered, rate: rate, rmsDB: rmsDB)
    }

    /// FIR-Tiefpass nach der Fenstermethode (Hamming), DC-Verstärkung 1.
    static func lowpass(taps: Int, cutoff: Double, rate: Double) -> [Double] {
        guard taps > 1 else { return [1] }
        let fc = min(0.5, cutoff / rate)
        let mid = Double(taps - 1) / 2
        let h = (0..<taps).map { i -> Double in
            let x = Double(i) - mid
            let sinc = x == 0 ? 2 * fc : sin(2 * .pi * fc * x) / (.pi * x)
            return sinc * (0.54 - 0.46 * cos(2 * .pi * Double(i) / Double(taps - 1)))
        }
        let sum = h.reduce(0, +)
        return h.map { $0 / sum }
    }
}

// MARK: - Periodizität und Pulsfolgen (§2.2–2.4)

struct TempoInduction {
    let config: TempoConfig

    func tempo(_ signal: OnsetSignal) -> Double? {
        var oss = signal.values
        guard oss.contains(where: { $0 > 0 }) else { return nil }
        let frame = config.analysisFrame
        if oss.count < frame { oss += [Double](repeating: 0, count: frame - oss.count) }

        let lagMap = LagMap(config: config, rate: signal.rate)
        guard lagMap.tMax < frame else { return nil }
        let acf = GeneralizedACF(length: frame, exponent: config.acfExponent)
        let nb = config.binCount
        let neighborhood = Int((config.peakNeighborhoodBPM / config.binWidth).rounded())
        let candidateRange = 0...(config.bin(ofBPM: config.candidateMaxBPM) ?? (nb - 1))

        var bh = [Double](repeating: 0, count: nb)
        var pbh = [Double](repeating: 0, count: nb)
        let frameCount = 1 + (oss.count - frame) / config.analysisHop
        for m in 0..<frameCount {
            let start = m * config.analysisHop
            let segment = Array(oss[start..<(start + frame)])
            var x = segment
            if config.subtractMean {
                let mean = x.reduce(0, +) / Double(x.count)
                x = x.map { $0 - mean }
            }
            let h = lagMap.histogram(acf.compute(x))
            for i in 0..<nb { bh[i] += h[i] }
            let candidates = Self.peaks(enhanced(bh), in: candidateRange, neighborhood: neighborhood,
                                        count: config.candidateCount)
            guard !candidates.isEmpty else { continue }
            let scores = pulseScores(segment, bpms: candidates.map(config.bpm(ofBin:)), rate: signal.rate)
            if let best = scores.indices.max(by: { scores[$0] < scores[$1] }) {
                pbh[candidates[best]] += scores[best]
            }
        }

        let all = 0...(nb - 1)
        guard let tEBH = Self.peaks(enhanced(bh), in: all, neighborhood: neighborhood, count: 1).first else { return nil }
        let pbhPeaks = Self.peaks(pbh, in: all, neighborhood: neighborhood, count: 2)
        guard let t1 = pbhPeaks.first else { return config.bpm(ofBin: tEBH) }
        var bpms = [config.bpm(ofBin: tEBH), config.bpm(ofBin: t1)]
        if pbhPeaks.count > 1 { bpms.append(config.bpm(ofBin: pbhPeaks[1])) }
        return doubling(bpms)
    }

    /// Verstärktes Histogramm EBH(b) = BH(b) + BH(b/2), Formel (6).
    func enhanced(_ bh: [Double]) -> [Double] {
        bh.indices.map { i in
            let half = config.bpm(ofBin: i) / 2
            return bh[i] + (config.bin(ofBPM: half).map { bh[$0] } ?? 0)
        }
    }

    /// Bewertung je Kandidat: grösste Kreuzkorrelation mit einer Pulsfolge über
    /// alle Phasen plus Varianz über die Phasen, beides auf Summe 1 normiert (8)–(9).
    func pulseScores(_ segment: [Double], bpms: [Double], rate: Double) -> [Double] {
        var maxima: [Double] = []
        var variances: [Double] = []
        let w2 = config.secondaryPulseWeight
        func value(_ x: Double) -> Double {
            let i = Int(x.rounded())
            return i < segment.count ? segment[i] : 0
        }
        for bpm in bpms {
            let p = 60 * rate / bpm
            let phases = max(1, Int(p))
            var rho = [Double](repeating: 0, count: phases)
            for phi in 0..<phases {
                let f = Double(phi)
                var v = 0.0
                for k in 0..<config.pulseCount {
                    v += value(f + Double(k) * p)
                    if k > 0 {
                        v += w2 * value(f + Double(k) * 2 * p)
                        v += w2 * value(f + Double(k) * 1.5 * p)
                    }
                }
                rho[phi] = v
            }
            let mean = rho.reduce(0, +) / Double(rho.count)
            maxima.append(rho.max() ?? 0)
            variances.append(rho.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(rho.count))
        }
        let sx = maxima.reduce(0, +), sv = variances.reduce(0, +)
        var sc = maxima.indices.map { i in (sx > 0 ? maxima[i] / sx : 0) + (sv > 0 ? variances[i] / sv : 0) }
        let total = sc.reduce(0, +)
        if total > 0 { sc = sc.map { $0 / total } }
        return sc
    }

    /// Formel (11): Bilden zwei der drei Kandidaten ein Verhältnis 2:1 (±4 %),
    /// gewinnt bis zur Schwelle das doppelte, darüber das einfache Tempo; sonst
    /// der stärkste Pulsfolgen-Kandidat.
    func doubling(_ t: [Double]) -> Double {
        guard let threshold = config.doublingThreshold else { return t[1] }
        for (i, j) in [(0, 1), (0, 2), (1, 2)] where j < t.count {
            let lo = min(t[i], t[j]), hi = max(t[i], t[j])
            if abs(hi - 2 * lo) <= 0.04 * 2 * lo {
                return lo <= threshold ? 2 * lo : lo
            }
        }
        return t[1]
    }

    /// Indizes der stärksten Spitzen: grösser als alle Werte im Umkreis von
    /// `neighborhood` Bins (bei Gleichstand gewinnt die linke Seite).
    static func peaks(_ h: [Double], in range: ClosedRange<Int>, neighborhood: Int, count: Int) -> [Int] {
        var found: [Int] = []
        for i in range where h[i] > 0 {
            var isPeak = true
            for j in max(0, i - neighborhood)...min(h.count - 1, i + neighborhood) where j != i {
                if j < i ? h[j] >= h[i] : h[j] > h[i] {
                    isPeak = false
                    break
                }
            }
            if isPeak { found.append(i) }
        }
        return Array(found.sorted { h[$0] > h[$1] }.prefix(count))
    }
}

/// Abbildung der Autokorrelations-Lags auf die BPM-Bins des Beat-Histogramms,
/// Formeln (3)–(4): Mittelwert aller Lags pro Bin, leere Bins linear interpoliert.
struct LagMap {
    let tMin: Int
    let tMax: Int
    private let binOfLag: [Int]
    private let binCount: Int

    init(config: TempoConfig, rate: Double) {
        tMin = max(1, Int((60 * rate / config.maxBPM).rounded(.up)))
        tMax = Int((60 * rate / config.minBPM).rounded(.down))
        binCount = config.binCount
        binOfLag = (tMin...max(tMin, tMax)).map { t in config.bin(ofBPM: 60 * rate / Double(t)) ?? -1 }
    }

    func histogram(_ a: [Double]) -> [Double] {
        var sum = [Double](repeating: 0, count: binCount)
        var count = [Int](repeating: 0, count: binCount)
        for (i, b) in binOfLag.enumerated() where b >= 0 && tMin + i < a.count {
            sum[b] += a[tMin + i]
            count[b] += 1
        }
        var h = [Double](repeating: 0, count: binCount)
        var last: Int?
        for b in 0..<binCount where count[b] > 0 {
            h[b] = sum[b] / Double(count[b])
            if let l = last, b - l > 1 {
                for k in (l + 1)..<b {
                    let t = Double(k - l) / Double(b - l)
                    h[k] = h[l] + t * (h[b] - h[l])
                }
            }
            last = b
        }
        if let l = last, l + 1 < binCount {
            for k in (l + 1)..<binCount { h[k] = h[l] }
        }
        return h
    }
}

/// Verallgemeinerte Autokorrelation DFT⁻¹(|DFT(x)|^k), Formel (2), mit
/// Nullauffüllung auf die doppelte Länge.
final class GeneralizedACF {
    private let length: Int
    private let fftN: Int
    private let log2n: vDSP_Length
    private let setup: FFTSetup
    private let exponent: Float
    private var buffer: [Float]
    private var real: [Float]
    private var imag: [Float]

    init(length: Int, exponent: Double) {
        self.length = length
        var n = 1
        while n < 2 * length { n <<= 1 }
        fftN = n
        log2n = vDSP_Length(n.trailingZeroBitCount)
        setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))!
        self.exponent = Float(exponent)
        buffer = Array(repeating: 0, count: n)
        real = Array(repeating: 0, count: n / 2)
        imag = Array(repeating: 0, count: n / 2)
    }

    deinit { vDSP_destroy_fftsetup(setup) }

    func compute(_ x: [Double]) -> [Double] {
        for i in 0..<fftN { buffer[i] = i < x.count ? Float(x[i]) : 0 }
        let half = fftN / 2
        let k = exponent
        real.withUnsafeMutableBufferPointer { rp in
            imag.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                buffer.withUnsafeBytes { raw in
                    vDSP_ctoz(raw.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(half))
                }
                vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                // zrip packt DC in realp[0] und Nyquist in imagp[0].
                let dc = powf(abs(split.realp[0]), k)
                let ny = powf(abs(split.imagp[0]), k)
                for i in 1..<half {
                    let m = (split.realp[i] * split.realp[i] + split.imagp[i] * split.imagp[i]).squareRoot()
                    split.realp[i] = powf(m, k)
                    split.imagp[i] = 0
                }
                split.realp[0] = dc
                split.imagp[0] = ny
                vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_INVERSE))
                buffer.withUnsafeMutableBytes { raw in
                    vDSP_ztoc(&split, 1, raw.bindMemory(to: DSPComplex.self).baseAddress!, 2, vDSP_Length(half))
                }
            }
        }
        return (0..<length).map { Double(buffer[$0]) }
    }
}

// MARK: - Präzision (BPM-spec §3.6) und Drift-Prüfung (§6.2)

/// Beat-Tracking per dynamischer Programmierung nach Ellis (2007), Formeln
/// (1)–(4): maximiert die Onset-Stärke an den Beats minus α·ln(Δ/τ)² für jeden
/// Beat-Abstand Δ. Danach Tempo per gewichteter, robuster Regression.
struct BeatTracker {
    let config: TempoConfig

    func refine(_ signal: OnsetSignal, coarseBPM: Double) -> TempoEstimate? {
        let o = Self.normalized(signal.values, rate: signal.rate, detrendSeconds: config.beatDetrendSeconds)
        let period = 60 * signal.rate / coarseBPM
        let fit: (period: Double, intercept: Double, used: Int)
        switch config.refinement {
        case .beatRegression:
            guard let f = regression(beats(o, period: period), weights: o, period: period) else { return nil }
            fit = f
        case .comb:
            guard let f = combFit(o, period: period) else { return nil }
            fit = f
        }
        let bpm = 60 * signal.rate / fit.period
        guard abs(bpm - coarseBPM) <= config.maxRefinementDeviation * coarseBPM else { return nil }
        var first = fit.intercept.truncatingRemainder(dividingBy: fit.period)
        if first < 0 { first += fit.period }
        return TempoEstimate(bpm: bpm, coarseBPM: coarseBPM, firstBeatSeconds: first / signal.rate, beatsUsed: fit.used)
    }

    /// Onset-Signal mit lokalem Mittelwert 0 und Standardabweichung 1 (Ellis §3.1).
    static func normalized(_ x: [Double], rate: Double, detrendSeconds: Double) -> [Double] {
        let n = x.count
        guard n > 0 else { return [] }
        let half = max(1, Int(detrendSeconds * rate / 2))
        var prefix = [Double](repeating: 0, count: n + 1)
        for i in 0..<n { prefix[i + 1] = prefix[i] + x[i] }
        var y = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let lo = max(0, i - half), hi = min(n, i + half + 1)
            y[i] = x[i] - (prefix[hi] - prefix[lo]) / Double(hi - lo)
        }
        let mean = y.reduce(0, +) / Double(n)
        let sd = (y.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(n)).squareRoot()
        return sd > 0 ? y.map { $0 / sd } : y
    }

    /// Beat-Positionen in OSS-Samples für die Zielperiode `period` (OSS-Samples).
    /// Vorgänger werden im Bereich t − 2τ … t − τ/2 gesucht (Ellis §2).
    func beats(_ o: [Double], period p: Double) -> [Int] {
        let n = o.count
        let lo = max(1, Int((p / 2).rounded())), hi = max(lo, Int((2 * p).rounded()))
        guard n > hi else { return [] }
        let cost = (lo...hi).map { d in config.beatTightness * pow(log(Double(d) / p), 2) }
        var score = [Double](repeating: 0, count: n)
        var back = [Int](repeating: -1, count: n)
        score.withUnsafeMutableBufferPointer { sc in
            cost.withUnsafeBufferPointer { c in
                for t in 0..<n {
                    var best = -Double.infinity
                    var arg = -1
                    if t >= lo {
                        for d in lo...min(hi, t) {
                            let v = sc[t - d] - c[d - lo]
                            if v > best {
                                best = v
                                arg = t - d
                            }
                        }
                    }
                    sc[t] = o[t] + (arg >= 0 ? best : 0)
                    back[t] = arg
                }
            }
        }
        guard var t = score.indices.max(by: { score[$0] < score[$1] }) else { return [] }
        var out: [Int] = []
        while t >= 0 {
            out.append(t)
            t = back[t]
        }
        return out.reversed()
    }

    /// Beat-Nummer → Position, gewichtet mit der Onset-Stärke am Beat, mit
    /// wiederholtem Ausschluss der Ausreisser. Liefert Periode und
    /// Achsenabschnitt in OSS-Samples.
    func regression(_ beats: [Int], weights o: [Double], period p: Double) -> (period: Double, intercept: Double, used: Int)? {
        guard beats.count >= 8 else { return nil }
        var index = [Double](repeating: 0, count: beats.count)
        for k in 1..<beats.count {
            index[k] = index[k - 1] + Double(max(1, Int((Double(beats[k] - beats[k - 1]) / p).rounded())))
        }
        let t = beats.map(Double.init)
        let w = beats.map { max(o[$0], 0) + 1e-3 }
        var keep = [Bool](repeating: true, count: beats.count)
        var slope = p, intercept = t[0]
        for _ in 0..<5 {
            var sw = 0.0, sx = 0.0, sy = 0.0, sxx = 0.0, sxy = 0.0
            for k in beats.indices where keep[k] {
                sw += w[k]
                sx += w[k] * index[k]
                sy += w[k] * t[k]
                sxx += w[k] * index[k] * index[k]
                sxy += w[k] * index[k] * t[k]
            }
            let det = sw * sxx - sx * sx
            guard sw > 0, det > 0 else { return nil }
            slope = (sw * sxy - sx * sy) / det
            intercept = (sy - slope * sx) / sw
            let limit = config.beatOutlierFraction * slope
            var changed = false
            for k in beats.indices {
                let ok = abs(t[k] - (intercept + slope * index[k])) <= limit
                if ok != keep[k] {
                    keep[k] = ok
                    changed = true
                }
            }
            if keep.filter({ $0 }).count < 8 { return nil }
            if !changed { break }
        }
        return (slope, intercept, keep.filter { $0 }.count)
    }

    /// Starres Grid über den ganzen Track: Periode (± `combSearchFraction` um die
    /// grobe) und Phase so, dass die Summe des Onset-Signals an den Grid-Punkten
    /// maximal wird. Erst grob (0.05 % / 1 Sample), dann fein (0.005 % / ¼ Sample).
    func combFit(_ o: [Double], period p: Double) -> (period: Double, intercept: Double, used: Int)? {
        let n = o.count
        guard Double(n) > 8 * p else { return nil }
        func value(_ x: Double) -> Double {
            let i = Int(x)
            guard i >= 0, i + 1 < n else { return 0 }
            let f = x - Double(i)
            return o[i] * (1 - f) + o[i + 1] * f
        }
        func score(_ t: Double, _ phi: Double) -> Double {
            var s = 0.0
            var x = phi
            while x < Double(n - 1) {
                s += value(x)
                x += t
            }
            return s
        }
        var best = (score: -Double.infinity, t: p, phi: 0.0)
        let range = config.combSearchFraction
        for r in stride(from: -range, through: range, by: 0.0005) {
            let t = p * (1 + r)
            var phi = 0.0
            while phi < t {
                let v = score(t, phi)
                if v > best.score { best = (v, t, phi) }
                phi += 1
            }
        }
        var fine = best
        for dr in stride(from: -0.0006, through: 0.0006, by: 0.00005) {
            let t = best.t * (1 + dr)
            var dphi = -1.5
            while dphi <= 1.5 {
                let v = score(t, best.phi + dphi)
                if v > fine.score { fine = (v, t, best.phi + dphi) }
                dphi += 0.25
            }
        }
        return (fine.t, fine.phi, Int(Double(n) / fine.t))
    }

    /// Vergleich der Rhythmus-Muster am Anfang und am Ende eines starren Grids:
    /// Für den frühen (5–40 %) und den späten Teil (60–95 % der Länge) wird ein
    /// Profil gebildet, wo innerhalb eines Beats (Periode aus `bpm`) die
    /// Onset-Energie liegt. Liegt das Grid richtig, sind beide Profile
    /// deckungsgleich; die zirkuläre Verschiebung mit der besten Korrelation ist
    /// die Drift. Unabhängig davon, ob Kick oder Bass lauter ist; bei grossem
    /// Tempofehler verschmieren beide Profile und die Ähnlichkeit fällt.
    func drift(_ signal: OnsetSignal, bpm: Double) -> GridDrift? {
        let o = Self.normalized(signal.values, rate: signal.rate, detrendSeconds: config.beatDetrendSeconds)
        let n = o.count
        let p = 60 * signal.rate / bpm
        let m = Int(p.rounded(.down))
        guard bpm > 0, m >= 8, Double(n) > 8 * p else { return nil }
        func profile(from a: Int, to b: Int) -> [Double] {
            var sum = [Double](repeating: 0, count: m)
            var count = [Int](repeating: 0, count: m)
            for pos in a..<b {
                let phase = Double(pos).truncatingRemainder(dividingBy: p) / p
                let j = min(m - 1, Int(phase * Double(m)))
                sum[j] += o[pos]
                count[j] += 1
            }
            let prof = sum.indices.map { count[$0] > 0 ? sum[$0] / Double(count[$0]) : 0 }
            let mean = prof.reduce(0, +) / Double(m)
            return prof.map { $0 - mean }
        }
        let ea = Int(0.05 * Double(n)), eb = Int(0.40 * Double(n))
        let la = Int(0.60 * Double(n)), lb = Int(0.95 * Double(n))
        let early = profile(from: ea, to: eb)
        let late = profile(from: la, to: lb)
        let ne = early.reduce(0) { $0 + $1 * $1 }.squareRoot()
        let nl = late.reduce(0) { $0 + $1 * $1 }.squareRoot()
        guard ne > 0, nl > 0 else { return nil }
        var bestLag = 0, bestCorr = -Double.infinity
        for lag in (-m / 2)..<(m - m / 2) {
            var c = 0.0
            for j in 0..<m { c += early[j] * late[((j + lag) % m + m) % m] }
            if c > bestCorr {
                bestCorr = c
                bestLag = lag
            }
        }
        let span = (Double(la + lb) - Double(ea + eb)) / 2 / signal.rate
        return GridDrift(driftBeats: Double(bestLag) / Double(m), coherence: bestCorr / (ne * nl),
                         spanSeconds: span, durationSeconds: Double(n) / signal.rate)
    }
}
