import Foundation

/// Vergleicht einen 12er-Chroma-Vektor mit den 24 rotierten Tonprofilen
/// (Sha'ath 2011, §2.5). Die Templates werden einmal vorberechnet, damit der
/// Harness Tausende Profil-Varianten schnell durchprobieren kann.
public struct KeyClassifier: Sendable {
    public let profiles: KeyProfiles
    public let similarity: ChromaKeyConfig.Similarity

    /// 24 × 12 Werte, Reihenfolge Moll (Tonika 0…11), dann Dur (Tonika 0…11).
    /// Auf Länge 1 normiert, bei der Korrelation vorher zentriert. Ein
    /// Nullvektor bleibt null und erreicht damit immer Ähnlichkeit 0.
    private let templates: [Double]
    private let keys: [CamelotKey]

    public init(profiles: KeyProfiles, similarity: ChromaKeyConfig.Similarity) {
        self.profiles = profiles
        self.similarity = similarity
        var templates: [Double] = []
        templates.reserveCapacity(24 * 12)
        var keys: [CamelotKey] = []
        for mode in [CamelotKey.Mode.minor, .major] {
            for tonic in 0..<12 {
                var t = profiles.rotated(mode, tonic: tonic)
                if similarity == .correlation { t = Self.centered(t) }
                let norm = t.reduce(0) { $0 + $1 * $1 }.squareRoot()
                templates += norm > 0 ? t.map { $0 / norm } : t
                keys.append(CamelotKey(tonic: tonic, mode: mode))
            }
        }
        self.templates = templates
        self.keys = keys
    }

    /// Tonart mit der höchsten Ähnlichkeit; `nil`, wenn der Vektor keine Energie hat.
    /// Bei Gleichstand gewinnt die zuerst geprüfte Tonart (Moll vor Dur, Tonika aufsteigend).
    public func classify(_ chroma12: [Double]) -> CamelotKey? {
        guard chroma12.count == 12, chroma12.contains(where: { $0 > 0 }) else { return nil }
        // Die Länge von x muss nicht normiert werden: ein positiver Faktor
        // ändert nichts an der Reihenfolge der 24 Werte.
        let x = similarity == .correlation ? Self.centered(chroma12) : chroma12
        var best = -Double.infinity
        var bestIndex = 0
        templates.withUnsafeBufferPointer { t in
            for k in 0..<24 {
                var s = 0.0
                for i in 0..<12 { s += x[i] * t[k * 12 + i] }
                if s > best {
                    best = s
                    bestIndex = k
                }
            }
        }
        return keys[bestIndex]
    }

    private static func centered(_ v: [Double]) -> [Double] {
        let mean = v.reduce(0, +) / Double(v.count)
        return v.map { $0 - mean }
    }
}
