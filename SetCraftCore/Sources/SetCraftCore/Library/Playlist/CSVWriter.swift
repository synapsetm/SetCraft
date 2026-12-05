import Foundation

/// Schreibt eine Tabelle als CSV nach RFC 4180 — für den Export der
/// Bibliotheksliste in eine Tabellenkalkulation.
///
/// - UTF-8 **mit BOM**: Ohne erkennt Excel die Kodierung nicht und zeigt
///   Umlaute in Titeln und Artists kaputt an. Numbers und Google Sheets
///   stören sich nicht daran.
/// - Zeilenende CRLF, wie die RFC es vorsieht und Excel es erwartet.
/// - Ein Feld kommt in Anführungszeichen, sobald es das Trennzeichen, ein
///   Anführungszeichen, einen Zeilenumbruch oder Rand-Leerzeichen enthält;
///   Anführungszeichen darin werden verdoppelt.
///
/// Was in den Feldern steht und wie Zahlen formatiert sind, entscheidet der
/// Aufrufer — hier passiert nur die Kodierung.
public enum CSVWriter {
    public enum Separator: String, Sendable, CaseIterable {
        /// Excel mit Schweizer oder deutscher Ländereinstellung erwartet das.
        case semicolon = ";"
        /// Internationaler Standard (Numbers, Google Sheets, Excel en-US).
        case comma = ","
    }

    public static func data(header: [String], rows: [[String]], separator: Separator) -> Data {
        var text = line(header, separator: separator)
        for row in rows {
            text += line(row, separator: separator)
        }
        return Data([0xEF, 0xBB, 0xBF]) + Data(text.utf8)
    }

    static func line(_ fields: [String], separator: Separator) -> String {
        fields.map { field($0, separator: separator) }.joined(separator: separator.rawValue) + "\r\n"
    }

    static func field(_ value: String, separator: Separator) -> String {
        // `isNewline` statt `contains("\n")`: In Swift ist "\r\n" *ein*
        // Zeichen, das weder "\n" noch "\r" enthält — ein Kommentar mit
        // Windows-Zeilenumbruch rutschte sonst ungequotet durch.
        let needsQuotes = value.contains(separator.rawValue)
            || value.contains("\"")
            || value.contains(where: \.isNewline)
            || value.first == " " || value.last == " "
        guard needsQuotes else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
