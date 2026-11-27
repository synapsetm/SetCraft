import CryptoKit
import Foundation

/// Parameter des `ChromaKeyAnalyzer`. Defaults nach Sha'ath 2011, Tabelle C.8
/// (siehe docs/design/KEY-spec.md §3.7). Alles ist einstellbar, damit der
/// Harness `KeyBench` die Werte variieren kann.
public struct ChromaKeyConfig: Sendable, Hashable, Codable {

    // MARK: Vorverarbeitung (§2.2)

    /// Ziel-Sample-Rate nach der Dezimierung. Der ganzzahlige Faktor wird so
    /// gewählt, dass die effektive Rate nicht darunter fällt
    /// (44.1 kHz → Faktor 10, 48 kHz → Faktor 10 = 4.8 kHz).
    public var targetSampleRate: Double = 4410
    /// Grenzfrequenz des Anti-Aliasing-Tiefpasses vor der Dezimierung.
    /// Muss unter der halben effektiven Rate liegen und oberhalb der höchsten
    /// analysierten Note (B6 ≈ 1976 Hz).
    public var lowpassCutoffHz: Double = 2100
    /// Filterlänge bei 44.1 kHz; wird mit der Quell-Rate skaliert, damit das
    /// Übergangsband in Hz gleich breit bleibt.
    public var lowpassTapsAt44k: Int = 511

    // MARK: Spektralanalyse (§2.3)

    /// FFT-Grösse N (nach der Dezimierung). Muss eine Zweierpotenz sein.
    public var fftSize: Int = 1 << 14
    /// Abstand zwischen Frames, Default N/4.
    public var hopSize: Int = 1 << 12
    /// Q-Stretch p in Formel (2.6). 0.8 = keine Überlappung der Notenfenster.
    public var qStretch: Double = 0.8
    /// Tiefste analysierte Note als MIDI-Nummer (24 = C1).
    public var lowestMIDINote: Int = 24
    /// Anzahl Oktaven ab `lowestMIDINote`, je ein Bin pro Halbton.
    public var octaves: Int = 6

    // MARK: Klassifikation (§2.5)

    public var profiles: KeyProfiles = .krumhansl
    public var similarity: Similarity = .cosine

    /// Unter diesem RMS (über den ganzen Track, in dBFS) gilt der Track als Stille → `nil`.
    public var silenceThresholdDB: Double = -70

    public enum Similarity: String, Sendable, Hashable, Codable {
        /// Kosinus-Ähnlichkeit, Formel (2.10).
        case cosine
        /// Pearson-Korrelation, Formel (2.9).
        case correlation
    }

    public init() {}

    public static let `default` = ChromaKeyConfig()

    /// Stabile Kurz-ID aus allen Parametern, z. B. als Cache-Schlüssel im
    /// Harness. Ändert sich ein Wert, ändert sich die ID.
    public var configID: String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        let data = (try? enc.encode(self)) ?? Data()
        return SHA256.hash(data: data).prefix(6).map { String(format: "%02x", $0) }.joined()
    }

    /// Anzahl Chroma-Bins vor der Faltung auf 12 (Default 72).
    var binCount: Int { octaves * 12 }

    /// Ganzzahliger Dezimierungsfaktor für eine Quell-Rate.
    func decimationFactor(for sampleRate: Double) -> Int {
        max(1, Int((sampleRate / targetSampleRate).rounded(.down)))
    }
}
