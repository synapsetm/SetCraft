import Foundation

/// Rating in den Tag-Feldern neben dem Sterne-Präfix im Kommentar.
///
/// Die Tag-Strategie (CLAUDE.md, SPEC.md „Rating") schreibt das Rating
/// doppelt: als Sterne-Präfix im Kommentar (`RatingPrefix`, das Feld, das
/// Serato und Rekordbox anzeigen) und im „richtigen" Rating-Feld des Formats:
///
/// | Format | Feld | Skala beim Schreiben |
/// |---|---|---|
/// | ID3 (MP3, AIFF, WAV) | `POPM`, Kennung „Windows Media Player 9 Series" | 1★=1, 2★=64, 3★=128, 4★=196, 5★=255 |
/// | Vorbis (FLAC), MP4 (M4A) | `RATING` | 0–100 (MediaMonkey/MusicBee), 4★ = „80" |
/// | Vorbis (FLAC), MP4 (M4A) | `FMPS_RATING` | 0.0–1.0 (FMPS-Standard), 4★ = „0.8" |
///
/// 0 Sterne entfernt die Felder. Beim Lesen gewinnt das Kommentar-Präfix —
/// es ist SetCrafts eigenes Feld und das, was DJ-Software anzeigt. Fehlt es,
/// kommen Bewertungen aus anderen Programmen über POPM bzw. die beiden
/// Felder herein; der nächste Schreibvorgang gleicht dann alles an.
///
/// `RATING` ist ausserhalb von ID3 nicht einheitlich: manche Programme
/// schreiben 1–5, andere 0–100. Gelesen werden darum beide Skalen (bis 5 als
/// Sterne, darüber als Prozent); geschrieben wird 0–100, dazu das
/// eindeutige `FMPS_RATING`.
public enum RatingTags {

    // MARK: - Schreiben

    /// POPM-Byte für ein Rating, 0 = Rahmen entfernen.
    public static func popm(for rating: Rating) -> Int {
        switch rating.stars {
        case 5:  return 255
        case 4:  return 196
        case 3:  return 128
        case 2:  return 64
        case 1:  return 1
        default: return 0
        }
    }

    /// `RATING` (0–100) für Vorbis und MP4, leer = Feld entfernen.
    public static func ratingText(for rating: Rating) -> String {
        rating.stars > 0 ? String(rating.stars * 20) : ""
    }

    /// `FMPS_RATING` (0.0–1.0), leer = Feld entfernen.
    public static func fmpsText(for rating: Rating) -> String {
        guard rating.stars > 0 else { return "" }
        return rating.stars == 5 ? "1.0" : "0.\(rating.stars * 2)"
    }

    // MARK: - Lesen

    /// POPM-Byte → Sterne, nach den Lese-Bereichen der WMP-Konvention
    /// (SPEC.md): 1–31 → 1, 32–95 → 2, 96–159 → 3, 160–223 → 4, 224–255 → 5.
    public static func rating(fromPOPM value: Int) -> Rating {
        switch value {
        case 224...: return Rating(stars: 5)
        case 160...: return Rating(stars: 4)
        case 96...:  return Rating(stars: 3)
        case 32...:  return Rating(stars: 2)
        case 1...:   return Rating(stars: 1)
        default:     return .none
        }
    }

    /// `FMPS_RATING` (0.0–1.0) → Sterne, gerundet. Unlesbares → `.none`.
    public static func rating(fromFMPSText text: String?) -> Rating {
        guard let value = number(text), value > 0, value <= 1 else { return .none }
        return Rating(stars: Int((value * 5).rounded()))
    }

    /// `RATING` → Sterne. Ein Bruch unter 1 gilt als 0.0–1.0-Skala, bis 5 als
    /// Sterne (1–5-Skala), bis 100 als Prozent (0–100-Skala). Alles andere ist
    /// kein Rating.
    public static func rating(fromRatingText text: String?) -> Rating {
        guard let value = number(text), value > 0 else { return .none }
        if value < 1 { return Rating(stars: Int((value * 5).rounded())) }
        if value <= 5 { return Rating(stars: Int(value.rounded())) }
        guard value <= 100 else { return .none }
        return Rating(stars: max(1, Int((value / 20).rounded())))
    }

    /// Das Rating einer Datei: Kommentar-Präfix vor POPM vor `FMPS_RATING`
    /// vor `RATING` — das erste Feld mit mindestens einem Stern gewinnt.
    public static func resolve(comment: Rating, popm: Int,
                               fmpsText: String?, ratingText: String?) -> Rating {
        for candidate in [comment,
                          rating(fromPOPM: popm),
                          rating(fromFMPSText: fmpsText),
                          rating(fromRatingText: ratingText)] where candidate.stars > 0 {
            return candidate
        }
        return .none
    }

    private static func number(_ text: String?) -> Double? {
        guard let text else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: ",", with: ".")
        guard let value = Double(trimmed), value.isFinite else { return nil }
        return value
    }
}
