import Foundation

/// Vergleicht einen 12er-Chroma-Vektor mit den rotierten Tonprofilen
/// (Sha'ath 2011, §2.5): 24 Templates für Dur und Moll, dazu je 12 für jede
/// modale Variante. Die Templates werden einmal vorberechnet, damit der
/// Harness Tausende Profil-Varianten schnell durchprobieren kann.
public struct KeyClassifier: Sendable {
    public let profiles: KeyProfiles
    public let similarity: ChromaKeyConfig.Similarity

    /// Ergebnis mit Sicherheitsmass.
    public struct Estimate: Sendable, Equatable {
        public let key: CamelotKey
        /// Abstand der Ähnlichkeit zur besten *anderen* Tonart (normierte
        /// Vektoren, 0…2). Klein heisst: zwei Tonarten passen fast gleich gut.
        public let margin: Double
    }

    /// Je 12 Werte pro Template-Instanz (Template × Tonika), in der Reihenfolge
    /// Moll (Tonika 0…11), Dur (0…11), dann die modalen Varianten. Auf Länge 1
    /// normiert, bei der Korrelation vorher zentriert. Ein Nullvektor bleibt
    /// null und erreicht damit immer Ähnlichkeit 0.
    private let templates: [Double]
    /// Erkannter Key je Template-Instanz.
    private let keys: [CamelotKey]
    /// Index 0…23 des Keys je Instanz (Moll 0…11, Dur 12…23), für das Sicherheitsmass.
    private let keyIndex: [Int]

    public init(profiles: KeyProfiles, similarity: ChromaKeyConfig.Similarity) {
        self.profiles = profiles
        self.similarity = similarity
        var templates: [Double] = []
        var keys: [CamelotKey] = []
        var keyIndex: [Int] = []
        for template in profiles.templates {
            for tonic in 0..<12 {
                var t = KeyProfiles.rotate(template.values, tonic: tonic)
                if similarity == .correlation { t = Self.centered(t) }
                let norm = t.reduce(0) { $0 + $1 * $1 }.squareRoot()
                templates += norm > 0 ? t.map { $0 / norm } : t
                keys.append(CamelotKey(tonic: tonic, mode: template.mode))
                keyIndex.append((template.mode == .minor ? 0 : 12) + tonic)
            }
        }
        self.templates = templates
        self.keys = keys
        self.keyIndex = keyIndex
    }

    /// Tonart mit der höchsten Ähnlichkeit; `nil`, wenn der Vektor keine Energie hat.
    /// Bei Gleichstand gewinnt das zuerst geprüfte Template (Moll vor Dur vor den
    /// modalen Varianten, Tonika aufsteigend).
    public func classify(_ chroma12: [Double]) -> CamelotKey? {
        estimate(chroma12)?.key
    }

    /// Wie `classify`, zusätzlich mit dem Sicherheitsmass `margin`.
    public func estimate(_ chroma12: [Double]) -> Estimate? {
        guard chroma12.count == 12, chroma12.contains(where: { $0 > 0 }) else { return nil }
        var x = similarity == .correlation ? Self.centered(chroma12) : chroma12
        let norm = x.reduce(0) { $0 + $1 * $1 }.squareRoot()
        if norm > 0 { x = x.map { $0 / norm } }

        var best = -Double.infinity
        var bestInstance = 0
        var bestPerKey = [Double](repeating: -Double.infinity, count: 24)
        let count = keys.count
        templates.withUnsafeBufferPointer { t in
            for k in 0..<count {
                var s = 0.0
                for i in 0..<12 { s += x[i] * t[k * 12 + i] }
                if s > best {
                    best = s
                    bestInstance = k
                }
                let ki = keyIndex[k]
                if s > bestPerKey[ki] { bestPerKey[ki] = s }
            }
        }
        let winner = keyIndex[bestInstance]
        var second = -Double.infinity
        for (ki, s) in bestPerKey.enumerated() where ki != winner && s > second { second = s }
        return Estimate(key: keys[bestInstance], margin: second.isFinite ? best - second : 0)
    }

    private static func centered(_ v: [Double]) -> [Double] {
        let mean = v.reduce(0, +) / Double(v.count)
        return v.map { $0 - mean }
    }
}
