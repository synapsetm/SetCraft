import CryptoKit
import Foundation

/// Parameter des `ChromaKeyAnalyzer`. Alles ist einstellbar, damit der Harness
/// `KeyBench` die Werte variieren kann.
///
/// Defaults: Spektralanalyse nach Sha'ath 2011, Tabelle C.8 (KEY-spec.md §3.7);
/// Klassifikation aus dem Tuning auf dem Train-Set (Schritt 5, 2026-11-27,
/// `docs/research/key-results/2026-11-27-chroma-schritt5-train.md`): Faraldos
/// BRAW-Profil, Kosinus, Oktav-Gewichte mit abgeschwächter tiefster Oktave.
///
/// Die Parameter zerfallen in zwei Gruppen: die **Spektralanalyse** bestimmt das
/// Chromagramm (`spectralID`), die **Klassifikation** wertet ein fertiges
/// Chromagramm aus. Für Letztere muss nichts neu analysiert werden.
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
    /// Log-Kompression der Notenbins vor dem Summieren über die Frames:
    /// `log(1 + η·v/M) / log(1 + η)` mit M = grösster Wert des Tracks. Dämpft
    /// laute Passagen gegenüber leisen. `nil` = ohne (Sha'ath).
    public var frameCompression: Double? = nil
    /// Stimmung suchen: zusätzlich mit Notenfenstern ⅓ Halbton tiefer und höher
    /// analysieren und die Variante mit der meisten Energie nehmen (für Tracks,
    /// die nicht auf A440 gestimmt sind). Sha'ath fand dafür keinen Gewinn.
    public var tuningSearch: Bool = false

    // MARK: Klassifikation (§2.5) – wirkt nicht auf das Chromagramm

    public var profiles: KeyProfiles = .braw
    public var similarity: Similarity = .cosine
    /// Gewicht pro Oktave beim Falten auf 12 Tonklassen, Index 0 = tiefste
    /// Oktave. Fehlende Einträge zählen als 1, ein Gewicht 0 blendet die Oktave
    /// aus (so lässt sich z. B. ein 5-Oktaven-Bereich prüfen).
    ///
    /// Default aus Schritt 5: C1–B1 (Kick, Sub-Bass) ×0.3, C2–B3 ×1.2,
    /// C4–B5 ×1, C6–B6 ×0.8. Gilt für den Default-Bereich ab C1.
    public var octaveWeights: [Double] = [0.3, 1.2, 1.2, 1.0, 1.0, 0.8]

    /// Obertöne herausrechnen, bevor auf 12 Tonklassen gefaltet wird. Default: aus.
    public var overtones = OvertoneCorrection()

    /// Unter diesem RMS (über den ganzen Track, in dBFS) gilt der Track als Stille → `nil`.
    public var silenceThresholdDB: Double = -70

    public enum Similarity: String, Sendable, Hashable, Codable {
        /// Kosinus-Ähnlichkeit, Formel (2.10).
        case cosine
        /// Pearson-Korrelation, Formel (2.9).
        case correlation
    }

    /// Anteil eines Notenbins, der vom Bin seiner Obertöne abgezogen wird. Die
    /// 3. Harmonische liegt 19 Halbtöne über dem Grundton (Oktave + Quinte), die
    /// 5. 28 (zwei Oktaven + grosse Terz), die 6. 31 (zwei Oktaven + Quinte). Ohne
    /// Korrektur füttern sie Quinte und Terz – eine Quelle für Quintfehler.
    public struct OvertoneCorrection: Sendable, Hashable, Codable {
        public var h3: Double
        public var h5: Double
        public var h6: Double

        public init(h3: Double = 0, h5: Double = 0, h6: Double = 0) {
            self.h3 = h3
            self.h5 = h5
            self.h6 = h6
        }

        public var isNone: Bool { h3 == 0 && h5 == 0 && h6 == 0 }

        /// (Abstand in Halbtönen, Anteil) je Harmonischer.
        var terms: [(offset: Int, amount: Double)] { [(19, h3), (28, h5), (31, h6)] }
    }

    public init() {}

    public static let `default` = ChromaKeyConfig()

    /// Stabile Kurz-ID aus allen Parametern. Ändert sich ein Wert, ändert sich die ID.
    public var configID: String { Self.shortHash(self) }

    /// Kurz-ID nur aus den Parametern der Spektralanalyse. Gleiche ID heisst
    /// gleiches Chromagramm – Grundlage für den Chroma-Cache im Harness.
    public var spectralID: String { Self.shortHash(Spectral(self)) }

    /// Gewicht für Oktave `index` (fehlende Einträge = 1).
    func octaveWeight(_ index: Int) -> Double {
        index < octaveWeights.count ? octaveWeights[index] : 1
    }

    /// Anzahl Notenbins vor der Faltung auf 12 (Default 72).
    var binCount: Int { octaves * 12 }

    /// Ganzzahliger Dezimierungsfaktor für eine Quell-Rate.
    func decimationFactor(for sampleRate: Double) -> Int {
        max(1, Int((sampleRate / targetSampleRate).rounded(.down)))
    }

    private struct Spectral: Codable {
        let targetSampleRate: Double
        let lowpassCutoffHz: Double
        let lowpassTapsAt44k: Int
        let fftSize: Int
        let hopSize: Int
        let qStretch: Double
        let lowestMIDINote: Int
        let octaves: Int
        let frameCompression: Double?
        let tuningSearch: Bool

        init(_ c: ChromaKeyConfig) {
            targetSampleRate = c.targetSampleRate
            lowpassCutoffHz = c.lowpassCutoffHz
            lowpassTapsAt44k = c.lowpassTapsAt44k
            fftSize = c.fftSize
            hopSize = c.hopSize
            qStretch = c.qStretch
            lowestMIDINote = c.lowestMIDINote
            octaves = c.octaves
            frameCompression = c.frameCompression
            tuningSearch = c.tuningSearch
        }
    }

    private static func shortHash<T: Encodable>(_ value: T) -> String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        let data = (try? enc.encode(value)) ?? Data()
        return SHA256.hash(data: data).prefix(6).map { String(format: "%02x", $0) }.joined()
    }
}
