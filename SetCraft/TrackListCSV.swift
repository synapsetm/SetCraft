import Foundation
import SetCraftCore

/// Spalten und Werte für den CSV-Export der Bibliotheksliste — dieselben
/// Spalten wie die Tabelle, in derselben Reihenfolge, dazu der volle Pfad.
///
/// Ist ein globales Master-BPM gesetzt, folgt auf «Key» eine Spalte mit dem
/// Key, in dem der Track bei diesem Tempo klingt (SetCraft spielt ohne
/// Key-Lock). Ihr Titel nennt das Tempo, etwa «Key @ 128 BPM». Der Wert ist
/// wie in der Tabelle mit «~» relativiert, wenn der Track zwischen zwei
/// Tonarten liegt. Er steht nur in der CSV — in die Musikdatei geht nie ein
/// berechneter Wert (CLAUDE.md).
///
/// Zahlen nehmen beim Semikolon das Dezimalzeichen der Ländereinstellung
/// (dazu gehört das Semikolon in Excel), beim Komma immer den Punkt.
struct TrackListCSV {
    let separator: CSVWriter.Separator
    /// Nur ein *globales* Master-BPM; `nil` lässt die Zusatzspalte weg.
    let masterBPM: Double?

    func data(for tracks: [Track]) -> Data {
        CSVWriter.data(header: header, rows: tracks.map(row), separator: separator)
    }

    var header: [String] {
        var columns = [
            "#",
            String(localized: "Plays"),
            String(localized: "Title"),
            String(localized: "Artist"),
            String(localized: "Time"),
            "BPM",
            String(localized: "Key"),
        ]
        if let masterBPM {
            columns.append(String(localized: "Key @ \(number(masterBPM, maxDecimals: 2)) BPM"))
        }
        columns += [
            String(localized: "Rating"),
            String(localized: "Genre"),
            String(localized: "Album"),
            String(localized: "Label"),
            String(localized: "Year"),
            String(localized: "Filename"),
            String(localized: "Type"),
            String(localized: "Bitrate (kbps)"),
            String(localized: "Size (MB)"),
            String(localized: "Modified"),
            String(localized: "Comment"),
            String(localized: "Path"),
        ]
        return columns
    }

    func row(_ track: Track) -> [String] {
        var values = [
            track.playlistIndex.map(String.init) ?? "",
            String(track.playCount),
            track.title,
            track.artist,
            Self.time(track.durationSeconds),
            track.bpm.map { number($0, maxDecimals: 2) } ?? "",
            track.key?.description ?? "",
        ]
        if masterBPM != nil {
            values.append(soundingKey(track))
        }
        values += [
            String(track.rating.stars),
            track.genre,
            track.album,
            track.label,
            track.year.map(String.init) ?? "",
            track.fileName,
            track.fileType,
            track.bitrate.map(String.init) ?? "",
            track.fileSize.map { number(Double($0) / 1_000_000, maxDecimals: 1) } ?? "",
            track.modifiedDate.map(Self.dateFormatter.string(from:)) ?? "",
            track.comment,
            track.url.path,
        ]
        return values
    }

    /// Der Key beim Master-Tempo. Ohne eigene BPM wird der Track nicht
    /// angeglichen und klingt im Original — dann steht hier der Original-Key.
    private func soundingKey(_ track: Track) -> String {
        guard let sounding = track.playingKey(masterBPM: masterBPM) else {
            return track.key?.description ?? ""
        }
        return (sounding.isAmbiguous ? "~" : "") + sounding.sounding.description
    }

    private func number(_ value: Double, maxDecimals: Int) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = maxDecimals
        formatter.decimalSeparator = separator == .semicolon
            ? (Locale.current.decimalSeparator ?? ".")
            : "."
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    private static func time(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "" }
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// Sortierbar und von Tabellenprogrammen als Datum erkannt.
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()
}
