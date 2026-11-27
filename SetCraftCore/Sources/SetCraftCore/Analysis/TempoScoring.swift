import Foundation

/// Bewertung einer Tempo-Schätzung gegen eine Referenz nach MIREX
/// (Audio Tempo Estimation): Toleranz ±4 %, Accuracy1 und Accuracy2.
/// Grundlage für den Tempo-Modus des Harness (docs/design/BPM-spec.md §7).
public enum TempoRelation: String, CaseIterable, Sendable, Codable {
    case correct, half, double, twoThirds, threeHalves, third, triple, other

    /// Schätzung = Faktor × Referenz.
    public var factor: Double? {
        switch self {
        case .correct: 1
        case .half: 0.5
        case .double: 2
        case .twoThirds: 2.0 / 3
        case .threeHalves: 1.5
        case .third: 1.0 / 3
        case .triple: 3
        case .other: nil
        }
    }

    public var label: String {
        switch self {
        case .correct: "richtig"
        case .half: "×½"
        case .double: "×2"
        case .twoThirds: "×⅔"
        case .threeHalves: "×1½"
        case .third: "×⅓"
        case .triple: "×3"
        case .other: "sonst"
        }
    }

    /// MIREX Accuracy2 zählt ×2, ×3, ½ und ⅓ als richtig (nicht ⅔ und 1½).
    public var countsForAcc2: Bool { [.correct, .half, .double, .third, .triple].contains(self) }

    /// Ordnet `estimated` relativ zu `reference` ein; `nil` oder ≤ 0 → `.other`.
    public init(estimated: Double?, reference: Double, tolerance: Double = 0.04) {
        guard let e = estimated, e > 0, reference > 0 else { self = .other; return }
        for r in Self.allCases {
            guard let f = r.factor else { continue }
            if abs(e - f * reference) <= tolerance * f * reference {
                self = r
                return
            }
        }
        self = .other
    }
}

/// Aufsummierte Tempo-Metriken über eine Track-Menge.
public struct TempoScore: Sendable {
    public private(set) var counts: [TempoRelation: Int] = [:]
    public private(set) var withinHalfBPM = 0
    public private(set) var total = 0

    public init() {}

    public mutating func add(estimated: Double?, reference: Double) {
        counts[TempoRelation(estimated: estimated, reference: reference), default: 0] += 1
        if let e = estimated, abs(e - reference) <= 0.5 { withinHalfBPM += 1 }
        total += 1
    }

    public func count(_ r: TempoRelation) -> Int { counts[r] ?? 0 }
    private func pct(_ n: Int) -> Double { total > 0 ? Double(n) / Double(total) * 100 : 0 }

    /// Anteil innerhalb ±4 % der Referenz, in Prozent.
    public var acc1: Double { pct(count(.correct)) }
    /// Wie `acc1`, zusätzlich ×2, ×3, ½, ⅓ als richtig, in Prozent.
    public var acc2: Double { pct(TempoRelation.allCases.filter(\.countsForAcc2).reduce(0) { $0 + count($1) }) }
    /// Anteil mit höchstens 0.5 BPM Abweichung, in Prozent.
    public var halfBPM: Double { pct(withinHalfBPM) }
}
