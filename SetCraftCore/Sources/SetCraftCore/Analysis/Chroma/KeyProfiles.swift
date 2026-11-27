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
    /// Zusätzliche Templates für modale Färbungen, aus dem Grundprofil
    /// abgeleitet (siehe `ModalVariant`). Leer = nur Dur und Moll.
    public var modalVariants: [ModalVariant]

    public init(name: String, major: [Double], minor: [Double], modalVariants: [ModalVariant] = []) {
        precondition(major.count == 12 && minor.count == 12, "Tonprofile brauchen je 12 Werte")
        self.name = name
        self.major = major
        self.minor = minor
        self.modalVariants = modalVariants
    }

    /// Modale Färbung als zusätzliches Template. Abgeleitet aus dem Grundprofil,
    /// indem das Gewicht der veränderten Stufe mit dem ihrer Nachbarstufe
    /// getauscht wird – reine Musiktheorie, kein eigener Zahlenwert. Erkannt
    /// wird weiterhin Dur oder Moll derselben Tonika (so annotiert auch
    /// GiantSteps+: „F minor phrygian“ gilt als F-Moll).
    public enum ModalVariant: String, CaseIterable, Sendable, Hashable, Codable {
        /// Moll mit ♭2 statt 2.
        case phrygian
        /// Moll mit 6 statt ♭6.
        case dorian
        /// Moll mit 7 statt ♭7.
        case harmonicMinor
        /// Dur mit ♭7 statt 7.
        case mixolydian

        public var mode: CamelotKey.Mode { self == .mixolydian ? .major : .minor }

        /// Die beiden Stufen (Halbtöne über der Tonika), deren Gewichte getauscht werden.
        var swappedDegrees: (Int, Int) {
            switch self {
            case .phrygian: (1, 2)
            case .dorian: (8, 9)
            case .harmonicMinor: (10, 11)
            case .mixolydian: (10, 11)
            }
        }
    }

    /// Dieses Profil mit zusätzlichen modalen Varianten.
    public func adding(_ variants: [ModalVariant]) -> KeyProfiles {
        var p = self
        p.modalVariants = variants
        if !variants.isEmpty { p.name = name + "+" + variants.map(\.rawValue).joined(separator: "+") }
        return p
    }

    /// Alle Templates mit Tonika C: Moll, Dur, dann die modalen Varianten.
    public var templates: [(mode: CamelotKey.Mode, values: [Double])] {
        var out: [(mode: CamelotKey.Mode, values: [Double])] = [(.minor, minor), (.major, major)]
        for v in modalVariants {
            var values = v.mode == .major ? major : minor
            let (a, b) = v.swappedDegrees
            values.swapAt(a, b)
            out.append((v.mode, values))
        }
        return out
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

    // Faraldo, Á. (2017): *Tonality Estimation in Electronic Dance Music*, PhD,
    // Universitat Pompeu Fabra. Werte aus den Abbildungen der Dissertation
    // (dort als Zahlen abgedruckt), nicht aus Essentia.

    /// EDMA – Median-Profile aus ~925 EDM-Tracks (KeyFinder-Datensatz u. a.), Abb. 6.5 oben.
    public static let edma = KeyProfiles(
        name: "edma",
        major: [1.00, 0.29, 0.50, 0.40, 0.60, 0.56, 0.32, 0.80, 0.32, 0.45, 0.42, 0.39],
        minor: [1.00, 0.31, 0.44, 0.58, 0.33, 0.49, 0.29, 0.78, 0.43, 0.29, 0.53, 0.32]
    )

    /// EDMM – EDMA mit manuell angepasstem Moll und flachem Dur, Abb. 6.5 unten.
    /// Das flache Dur drängt fast alles nach Moll.
    public static let edmm = KeyProfiles(
        name: "edmm",
        major: [Double](repeating: 1.00, count: 12),
        minor: [1.00, 0.23, 0.44, 0.70, 0.33, 0.49, 0.29, 0.78, 0.43, 0.29, 0.53, 0.32]
    )

    /// BRAW – Median-Profile aus 600 Tracks (je halb Dur/Moll) des Beatport-Datensatzes
    /// (= GiantSteps MTG Key, unser Train-Set), Abb. 6.12 oben.
    public static let braw = KeyProfiles(
        name: "braw",
        major: [1.00, 0.16, 0.42, 0.16, 0.53, 0.37, 0.16, 0.77, 0.17, 0.38, 0.21, 0.30],
        minor: [1.00, 0.23, 0.36, 0.39, 0.29, 0.38, 0.20, 0.74, 0.27, 0.22, 0.42, 0.23]
    )

    /// BGATE – BRAW mit auf 0 gesetzten nicht-diatonischen Stufen, Abb. 6.12 unten.
    public static let bgate = KeyProfiles(
        name: "bgate",
        major: [1.00, 0.00, 0.42, 0.00, 0.53, 0.37, 0.00, 0.77, 0.00, 0.38, 0.21, 0.30],
        minor: [1.00, 0.00, 0.36, 0.39, 0.00, 0.38, 0.00, 0.74, 0.27, 0.00, 0.42, 0.23]
    )

    public static let builtIn: [KeyProfiles] = [.krumhansl, .temperley, .edma, .edmm, .braw, .bgate]

    /// Profil für `mode` mit Tonika `tonic`: Wert an Tonklasse i = Grundprofil[(i − tonic) mod 12].
    func rotated(_ mode: CamelotKey.Mode, tonic: Int) -> [Double] {
        Self.rotate(mode == .major ? major : minor, tonic: tonic)
    }

    static func rotate(_ values: [Double], tonic: Int) -> [Double] {
        (0..<12).map { values[(($0 - tonic) % 12 + 12) % 12] }
    }
}
