import CryptoKit
import Foundation

/// Parameter des `OnsetTempoAnalyzer`. Defaults nach Tzanetakis & Percival:
/// *An effective, simple tempo estimation method based on self-similarity and
/// regularity*, ICASSP 2013 (docs/design/BPM-spec.md §3). Alles ist einstellbar,
/// damit der Harness `KeyBench --mode tempo` die Werte variieren kann.
public struct TempoConfig: Sendable, Hashable, Codable {

    // MARK: Onset-Stärke-Signal (§2.1)

    /// FFT-Grösse bei 44.1 kHz (Paper: 256); bei anderen Raten auf die nächste
    /// Zweierpotenz skaliert. Hop = halbe FFT (Paper: 128 → OSS-Rate ≈ 344 Hz).
    public var fftSizeAt44k: Int = 256
    /// γ in ln(1 + γ·|X|). |X| ist so normiert, dass ein voll ausgesteuerter
    /// Sinus den Wert 1 erreicht.
    public var logGamma: Double = 1000
    /// Tiefpass des Onset-Signals (FIR, Hamming-Fenster): Grenzfrequenz und
    /// Anzahl Koeffizienten (Paper: Ordnung 7 = 8 Koeffizienten, 30 Hz).
    public var ossLowpassHz: Double = 30
    public var ossLowpassTaps: Int = 8
    /// Gewicht der FFT-Bins unter `bassCutoffHz` im Spectral Flux (1 = wie im
    /// Paper). Für EDM zu prüfen, weil die Kick das Tempo trägt (BPM-spec §3.2).
    public var bassWeight: Double = 1
    public var bassCutoffHz: Double = 200

    // MARK: Periodizität (§2.2)

    /// Länge eines Analysefensters in OSS-Samples (Paper: 2048 ≈ 6 s).
    public var analysisFrame: Int = 2048
    /// Abstand der Analysefenster in OSS-Samples (Paper: 128 ≈ 0.37 s).
    public var analysisHop: Int = 128
    /// Exponent k der verallgemeinerten Autokorrelation (Paper: 0.5).
    public var acfExponent: Double = 0.5
    /// Mittelwert je Fenster vor der Autokorrelation abziehen (nicht im Paper,
    /// BPM-spec §3.2).
    public var subtractMean: Bool = true
    /// Bereich und Auflösung des Beat-Histogramms (Paper: 50–200 BPM, 0.25 BPM).
    public var minBPM: Double = 50
    public var maxBPM: Double = 200
    public var binWidth: Double = 0.25
    /// Kandidaten: die stärksten Spitzen des verstärkten Histogramms bis
    /// `candidateMaxBPM` (Paper: 8 bis 180 BPM, Spitze = höher als ±1.5 BPM ringsum).
    public var candidateMaxBPM: Double = 180
    public var candidateCount: Int = 8
    public var peakNeighborhoodBPM: Double = 1.5

    // MARK: Pulsfolgen (§2.3)

    /// Anzahl Pulse je Folge (Paper: 4), Gewicht der Nebenfolgen mit 2P und 1.5P (Paper: 0.5).
    public var pulseCount: Int = 4
    public var secondaryPulseWeight: Double = 0.5

    // MARK: Verdopplung (§2.4)

    /// Bilden zwei Kandidaten ein Verhältnis 2:1, gewinnt bis zu dieser Grenze
    /// das doppelte Tempo, darüber das einfache (Paper: 68 BPM). `nil` = aus.
    public var doublingThreshold: Double? = 68

    /// Unter diesem RMS (über den ganzen Track, in dBFS) gilt der Track als Stille.
    public var silenceThresholdDB: Double = -70

    public init() {}

    public static let `default` = TempoConfig()

    /// Stabile Kurz-ID aus allen Parametern, z. B. als Cache-Schlüssel im Harness.
    public var configID: String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        let data = (try? enc.encode(self)) ?? Data()
        return SHA256.hash(data: data).prefix(6).map { String(format: "%02x", $0) }.joined()
    }

    /// FFT-Grösse für eine Sample-Rate: 256 bei 44.1/48 kHz, 128 bei 22.05 kHz, 512 bei 88.2/96 kHz.
    func fftSize(for sampleRate: Double) -> Int {
        let target = Double(fftSizeAt44k) * sampleRate / 44100
        let exponent = max(5, Int(log2(target).rounded()))
        return 1 << exponent
    }

    var binCount: Int { Int(((maxBPM - minBPM) / binWidth).rounded()) + 1 }
    func bpm(ofBin i: Int) -> Double { minBPM + Double(i) * binWidth }
    func bin(ofBPM bpm: Double) -> Int? {
        let i = Int(((bpm - minBPM) / binWidth).rounded())
        return (0..<binCount).contains(i) ? i : nil
    }
}
