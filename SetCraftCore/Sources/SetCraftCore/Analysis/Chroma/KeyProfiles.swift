import Foundation

/// Tonprofile für Dur und Moll, jeweils mit Tonika C (Index 0 = C … 11 = H).
/// Die übrigen 22 Tonarten entstehen durch Rotation.
///
/// Nur Werte aus Publikationen (docs/design/KEY-spec.md §1 und §4) –
/// nichts aus dem Code von libKeyFinder oder Essentia.
public struct KeyProfiles: Sendable, Hashable, Codable {
    public var name: String
    public var major: [Double]
    public var minor: [Double]

    public init(name: String, major: [Double], minor: [Double]) {
        precondition(major.count == 12 && minor.count == 12, "Tonprofile brauchen je 12 Werte")
        self.name = name
        self.major = major
        self.minor = minor
    }

    /// Krumhansl, C. L. (1990): *Cognitive Foundations of Musical Pitch*, S. 30.
    public static let krumhansl = KeyProfiles(
        name: "krumhansl",
        major: [6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88],
        minor: [6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17]
    )

    /// Temperley, D. (1999): What's Key for Key? *Music Perception* 17(1), S. 74.
    public static let temperley = KeyProfiles(
        name: "temperley",
        major: [5.0, 2.0, 3.5, 2.0, 4.5, 4.0, 2.0, 4.5, 2.0, 3.5, 1.5, 4.0],
        minor: [5.0, 2.0, 3.5, 4.5, 2.0, 4.0, 2.0, 4.5, 3.5, 2.0, 1.5, 4.0]
    )

    public static let builtIn: [KeyProfiles] = [.krumhansl, .temperley]

    /// Profil für `mode` mit Tonika `tonic`: Wert an Tonklasse i = Grundprofil[(i − tonic) mod 12].
    func rotated(_ mode: CamelotKey.Mode, tonic: Int) -> [Double] {
        let base = (mode == .major) ? major : minor
        return (0..<12).map { base[(($0 - tonic) % 12 + 12) % 12] }
    }
}
