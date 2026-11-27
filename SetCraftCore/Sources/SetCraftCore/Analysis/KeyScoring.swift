import Foundation

/// Bewertung einer erkannten Tonart gegen eine Referenz nach dem MIREX-Schema
/// (Audio Key Detection), wie es Sha'ath 2011 in Tabelle 4.1/4.2 verwendet.
/// Grundlage für den Mess-Harness `KeyBench` (docs/design/KEY-spec.md §7).
public enum KeyRelation: String, CaseIterable, Sendable, Codable {
    /// Gleicher Camelot-Code.
    case exact
    /// Erkannt ist die Dominante der Referenz: gleicher Mode, Camelot-Zahl +1.
    case fifth
    /// Erkannt ist die Subdominante der Referenz: gleicher Mode, Camelot-Zahl −1.
    case fourth
    /// Paralleltonart im deutschen Sinn = englisch „relative" (Am ↔ C):
    /// gleiche Camelot-Zahl, anderer Mode.
    case relative
    /// Gleichnamige Tonart = englisch „parallel" (Am ↔ A): Moll nA ↔ Dur (n+3)B.
    case parallel
    /// Alles andere – auch „nichts erkannt".
    case other

    /// Für harmonisches Mixen verträglich: gleicher Key oder Nachbar auf dem
    /// Camelot-Rad (Zahl ±1, oder A↔B bei gleicher Zahl). Gleichnamig und
    /// „sonst" stören beim Mixen (docs/design/KEY-spec.md §9).
    public var isMixCompatible: Bool {
        switch self {
        case .exact, .fifth, .fourth, .relative: true
        case .parallel, .other: false
        }
    }

    /// MIREX-Punkte pro Track.
    public var points: Double {
        switch self {
        case .exact: 1.0
        case .fifth, .fourth: 0.5
        case .relative: 0.3
        case .parallel: 0.2
        case .other: 0.0
        }
    }

    /// Ordnet `estimated` relativ zu `reference` ein. `nil` (keine Erkennung) → `.other`.
    public init(estimated: CamelotKey?, reference: CamelotKey) {
        guard let est = estimated else { self = .other; return }
        let step = ((est.number - reference.number) % 12 + 12) % 12   // 0…11
        if est.mode == reference.mode {
            switch step {
            case 0: self = .exact
            case 1: self = .fifth
            case 11: self = .fourth
            default: self = .other
            }
        } else if step == 0 {
            self = .relative
        } else if reference.mode == .minor, step == 3 {
            self = .parallel                       // Ref nA, erkannt (n+3)B
        } else if reference.mode == .major, step == 9 {
            self = .parallel                       // Ref nB, erkannt (n−3)A
        } else {
            self = .other
        }
    }
}

/// Aufsummiertes MIREX-Ergebnis über eine Track-Menge.
public struct MIREXScore: Sendable, Codable, Equatable {
    public private(set) var counts: [KeyRelation: Int] = [:]

    public init() {}

    public mutating func add(_ relation: KeyRelation) {
        counts[relation, default: 0] += 1
    }

    public var total: Int { counts.values.reduce(0, +) }

    public func count(_ relation: KeyRelation) -> Int { counts[relation] ?? 0 }

    /// Anteil der Tracks mit Camelot-inkompatiblem Ergebnis (gleichnamig + sonst)
    /// in Prozent. Leere Menge → 0.
    public var incompatiblePercent: Double {
        guard total > 0 else { return 0 }
        let n = counts.filter { !$0.key.isMixCompatible }.reduce(0) { $0 + $1.value }
        return Double(n) / Double(total) * 100
    }

    /// Summe der Punkte / Anzahl Tracks × 100. Leere Menge → 0.
    public var score: Double {
        guard total > 0 else { return 0 }
        let sum = counts.reduce(0.0) { $0 + $1.key.points * Double($1.value) }
        return sum / Double(total) * 100
    }
}

public extension CamelotKey {
    /// Camelot-Code aus Tonika (Tonklasse, C = 0 … H = 11) und Mode.
    /// Umkehrung von `tonicChromatic`.
    init(tonic: Int, mode: Mode) {
        let anchor = (mode == .major) ? 8 : 5          // 8B = C, 5A = Cm
        let anchorKey = CamelotKey(number: anchor, mode: mode)!
        self = anchorKey.nudged(bySemitones: tonic)
    }
}
