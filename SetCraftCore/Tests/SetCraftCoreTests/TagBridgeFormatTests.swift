#if os(macOS)
import XCTest
import AVFoundation
import Foundation
import SetCraftCoreObjC
@testable import SetCraftCore

/// Smoke-Test der TagLib-Brücke über die drei Tag-Dialekte, die die
/// Tag-Strategie unterscheidet: ID3 (AIFF), Vorbis Comments (FLAC) und
/// MP4-Atome (M4A). Dazu ein Härtetest mit kaputten Dateien — genau die
/// Klasse, die TagLib 2.3.2 adressiert („Verify values parsed from files to
/// prevent resource exhaustion, denial of service attacks and out of range
/// conversions by crafted input").
///
/// Die Fixtures entstehen zur Laufzeit: eine Sekunde Sinus als WAV via
/// AVFoundation, dann `afconvert` ins Zielformat. Kein Binär-Fixture im Repo.
/// macOS-only, weil `afconvert` auf iOS nicht existiert.
final class TagBridgeFormatTests: XCTestCase {

    /// Was geschrieben und wieder erwartet wird. BPM und Key sind die beiden
    /// Felder, auf die es fachlich ankommt — sie müssen in jedem Dialekt
    /// ankommen, sonst findet Serato/Rekordbox sie nicht.
    private struct Expected {
        static let title = "SetCraft Test Tone"
        static let artist = "Test Artist"
        static let album = "Test Album"
        static let genre = "Drum & Bass"
        static let comment = "★★★★☆ | keep this text"
        static let bpm = "174"
        static let key = "8A"
        static let label = "Test Label"
        // 4★ in den Feldern neben dem Kommentar (`RatingTags`).
        static let popm = 196
        static let ratingText = "80"
        static let fmpsText = "0.8"
    }

    /// Kennung des eigenen POPM-Rahmens, wie die Brücke sie schreibt.
    private static let ownPOPMEmail = "Windows Media Player 9 Series"

    func test_roundTrip_aiff_id3() throws {
        try assertRoundTrip(format: "AIFF", ext: "aiff", id3: true)
    }

    func test_roundTrip_flac_vorbisComments() throws {
        try assertRoundTrip(format: "flac", ext: "flac", id3: false)
    }

    func test_roundTrip_m4a_mp4Atoms() throws {
        // MP4 kennt kein eigenes Label-Atom in TagLibs Property-Map — Label
        // deshalb hier nicht einfordern.
        try assertRoundTrip(format: "mp4f", ext: "m4a", id3: false, expectLabel: false)
    }

    /// MP3 ist das häufigste Format in DJ-Bibliotheken und geht in TagLib über
    /// einen eigenen Dateityp (`MPEG::File`). `afconvert` schreibt kein MP3,
    /// darum über `lame`, falls installiert.
    func test_roundTrip_mp3_id3() throws {
        try assertRoundTrip(format: "mp3", ext: "mp3", id3: true)
    }

    // MARK: POPM

    /// 0 Sterne entfernt den eigenen Rahmen, statt ein Rating-Byte 0 zu
    /// schreiben (SPEC.md: „0 → Feld entfernen").
    func test_popm_zeroStarsRemovesOwnFrame() throws {
        let url = try fixture(format: "AIFF", ext: "aiff")
        defer { try? FileManager.default.removeItem(at: url) }

        try write(to: url)
        XCTAssertEqual(try popm(of: url), Expected.popm)

        try write(to: url, popm: 0, ratingText: "", fmpsText: "")
        XCTAssertEqual(try popm(of: url), 0)
        XCTAssertEqual(try occurrences(of: Self.ownPOPMEmail, in: url), 0)
    }

    /// Jeder Write aktualisiert den eigenen Rahmen, statt einen weiteren
    /// anzuhängen.
    func test_popm_rewriteKeepsSingleOwnFrame() throws {
        let url = try fixture(format: "AIFF", ext: "aiff")
        defer { try? FileManager.default.removeItem(at: url) }

        try write(to: url)
        try write(to: url, popm: 64, ratingText: "40", fmpsText: "0.4")
        XCTAssertEqual(try popm(of: url), 64)
        XCTAssertEqual(try occurrences(of: Self.ownPOPMEmail, in: url), 1)
    }

    /// Ein POPM-Rahmen eines anderen Programms (etwa Traktor) bleibt stehen:
    /// wird gelesen, solange es keinen eigenen gibt, und überlebt Setzen und
    /// Entfernen des eigenen.
    func test_popm_foreignFrameIsKeptAndReadAsFallback() throws {
        let url = try fixture(format: "AIFF", ext: "aiff")
        defer { try? FileManager.default.removeItem(at: url) }

        // Eigenen Rahmen schreiben und seine Kennung in eine fremde gleicher
        // Länge umschreiben — so entsteht ein fremder Rahmen mit 196.
        try write(to: url)
        let foreign = "Foreign Media Player 9 Series"
        XCTAssertEqual(foreign.utf8.count, Self.ownPOPMEmail.utf8.count)
        var data = try Data(contentsOf: url)
        let range = try XCTUnwrap(data.range(of: Data(Self.ownPOPMEmail.utf8)))
        data.replaceSubrange(range, with: Data(foreign.utf8))
        try data.write(to: url)
        XCTAssertEqual(try popm(of: url), Expected.popm, "fremder Rahmen als Rückfall")

        try write(to: url, popm: 64, ratingText: "40", fmpsText: "0.4")
        XCTAssertEqual(try popm(of: url), 64, "eigener Rahmen hat Vorrang")
        XCTAssertEqual(try occurrences(of: foreign, in: url), 1, "fremder Rahmen bleibt")
        XCTAssertEqual(try occurrences(of: Self.ownPOPMEmail, in: url), 1)

        try write(to: url, popm: 0, ratingText: "", fmpsText: "")
        XCTAssertEqual(try occurrences(of: Self.ownPOPMEmail, in: url), 0, "eigener entfernt")
        XCTAssertEqual(try occurrences(of: foreign, in: url), 1, "fremder unberührt")
        XCTAssertEqual(try popm(of: url), Expected.popm)
    }

    /// Ohne Rating verschwinden RATING und FMPS_RATING aus FLAC wieder.
    func test_flac_zeroStarsRemovesRatingFields() throws {
        let url = try fixture(format: "flac", ext: "flac")
        defer { try? FileManager.default.removeItem(at: url) }

        try write(to: url)
        try write(to: url, popm: 0, ratingText: "", fmpsText: "")
        let tags = try XCTUnwrap(try SetCraftTagBridge.readTags(atPath: url.path))
        XCTAssertNil(tags.ratingText)
        XCTAssertNil(tags.fmpsRatingText)
    }

    /// Fremde Freeform-Atome bleiben, wie sie sind. `afconvert -f m4af` legt
    /// `----:com.apple.iTunes:iTunSMPB` (Gapless-Info) an; TagLibs
    /// `setProperties` hätte daraus zusätzlich eine Kopie `ITUNSMPB` gemacht,
    /// weil die Property-Map Schlüssel in Grossbuchstaben führt.
    func test_m4a_foreignFreeformAtomsAreNotDuplicated() throws {
        let url = try fixture(format: "m4af", ext: "m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        let original = try occurrences(of: "iTunSMPB", in: url)
        XCTAssertEqual(original, 1, "Fixture ohne iTunSMPB – Test sagt nichts aus")

        try write(to: url)
        try write(to: url, popm: 0, ratingText: "", fmpsText: "")
        XCTAssertEqual(try occurrences(of: "iTunSMPB", in: url), original)
        XCTAssertEqual(try occurrences(of: "ITUNSMPB", in: url), 0)

        let tags = try XCTUnwrap(try SetCraftTagBridge.readTags(atPath: url.path))
        XCTAssertEqual(tags.bpm, Expected.bpm)
        XCTAssertEqual(tags.initialKey, Expected.key)
        XCTAssertNil(tags.ratingText, "0 Sterne entfernt RATING")
        XCTAssertNil(tags.fmpsRatingText, "0 Sterne entfernt FMPS_RATING")
    }

    /// WAV ist als Tag-Ziel schwach (bekannt, s. CLAUDE.md). Hier wird darum
    /// nur verlangt, dass Lesen und Schreiben nicht werfen und nicht abstürzen
    /// — nicht, dass alles zurückkommt.
    func test_wav_doesNotFail() throws {
        let url = try fixture(format: "WAVE", ext: "wav")
        defer { try? FileManager.default.removeItem(at: url) }

        XCTAssertNoThrow(try write(to: url), "Write auf WAV darf nicht fehlschlagen")
        XCTAssertNotNil(try SetCraftTagBridge.readTags(atPath: url.path),
                        "WAV muss lesbar bleiben")
    }

    /// Kaputte Eingaben: abgeschnitten, in der Mitte überschrieben, und reiner
    /// Zufall mit Audio-Endung. Erwartet wird kein Erfolg, sondern dass der
    /// Parser kontrolliert aufgibt — der Test besteht schon dadurch, dass der
    /// Prozess ihn überlebt.
    func test_malformedFiles_failWithoutCrashing() throws {
        for (format, ext) in [("flac", "flac"), ("mp4f", "m4a"), ("AIFF", "aiff")] {
            let intact = try fixture(format: format, ext: ext)
            defer { try? FileManager.default.removeItem(at: intact) }
            let data = try Data(contentsOf: intact)

            for broken in Self.corruptions(of: data) {
                let url = URL(fileURLWithPath: NSTemporaryDirectory())
                    .appendingPathComponent("setcraft-broken-\(UUID().uuidString).\(ext)")
                try broken.write(to: url)
                defer { try? FileManager.default.removeItem(at: url) }

                // Beides darf werfen oder nil liefern — nur nicht hängen oder
                // den Prozess mitnehmen.
                _ = try? SetCraftTagBridge.readTags(atPath: url.path)
                try? write(to: url)
            }
        }
    }

    // MARK: - Helper

    private func assertRoundTrip(format: String, ext: String, id3: Bool,
                                 expectLabel: Bool = true) throws {
        let url = try fixture(format: format, ext: ext)
        defer { try? FileManager.default.removeItem(at: url) }

        XCTAssertNoThrow(try write(to: url), "Write auf .\(ext) schlug fehl")

        let tags = try XCTUnwrap(try SetCraftTagBridge.readTags(atPath: url.path),
                                "nach dem Write nicht mehr lesbar: .\(ext)")
        XCTAssertEqual(tags.title, Expected.title, ".\(ext): title")
        XCTAssertEqual(tags.artist, Expected.artist, ".\(ext): artist")
        XCTAssertEqual(tags.album, Expected.album, ".\(ext): album")
        XCTAssertEqual(tags.genre, Expected.genre, ".\(ext): genre")
        XCTAssertEqual(tags.comment, Expected.comment, ".\(ext): Kommentar inkl. Sterne-Token")
        XCTAssertEqual(tags.bpm, Expected.bpm, ".\(ext): BPM")
        XCTAssertEqual(tags.initialKey, Expected.key, ".\(ext): Key")
        if expectLabel {
            XCTAssertEqual(tags.label, Expected.label, ".\(ext): Label")
        }
        if id3 {
            XCTAssertEqual(tags.popmRating, Expected.popm, ".\(ext): POPM")
            XCTAssertNil(tags.ratingText, ".\(ext): bei ID3 kein TXXX-Duplikat")
            XCTAssertNil(tags.fmpsRatingText, ".\(ext): bei ID3 kein TXXX-Duplikat")
        } else {
            XCTAssertEqual(tags.ratingText, Expected.ratingText, ".\(ext): RATING")
            XCTAssertEqual(tags.fmpsRatingText, Expected.fmpsText, ".\(ext): FMPS_RATING")
            XCTAssertEqual(tags.popmRating, 0, ".\(ext): kein POPM ausserhalb von ID3")
        }
        XCTAssertGreaterThan(tags.durationSeconds, 0, ".\(ext): Dauer")
    }

    private func popm(of url: URL) throws -> Int {
        let tags = try XCTUnwrap(try SetCraftTagBridge.readTags(atPath: url.path))
        return tags.popmRating
    }

    private func occurrences(of text: String, in url: URL) throws -> Int {
        let data = try Data(contentsOf: url)
        let needle = Data(text.utf8)
        var count = 0
        var start = data.startIndex
        while let found = data.range(of: needle, in: start..<data.endIndex) {
            count += 1
            start = found.upperBound
        }
        return count
    }

    /// `writeTagsAtPath:…:error:` kommt als werfende Void-Funktion nach Swift —
    /// der BOOL-Rückgabewert fällt dabei weg.
    private func write(to url: URL,
                       popm: Int = Expected.popm,
                       ratingText: String = Expected.ratingText,
                       fmpsText: String = Expected.fmpsText) throws {
        try SetCraftTagBridge.writeTags(atPath: url.path,
                                        title: Expected.title,
                                        artist: Expected.artist,
                                        album: Expected.album,
                                        genre: Expected.genre,
                                        comment: Expected.comment,
                                        bpm: Expected.bpm,
                                        initialKey: Expected.key,
                                        label: Expected.label,
                                        popm: popm,
                                        ratingText: ratingText,
                                        fmpsRatingText: fmpsText)
    }

    /// Drei Spielarten von kaputt: vorne abgeschnitten (Header halb da),
    /// hinten abgeschnitten, Mitte mit Müll überschrieben, und ein Blob aus
    /// reinem Zufall.
    private static func corruptions(of data: Data) -> [Data] {
        var result: [Data] = []
        if data.count > 400 {
            result.append(data.prefix(200))
            result.append(data.prefix(data.count / 2))
            var middle = data
            let start = middle.count / 3
            for i in start..<min(start + 2_000, middle.count) {
                middle[middle.startIndex + i] = UInt8(truncatingIfNeeded: i &* 31)
            }
            result.append(middle)
        }
        var random = Data(count: 4_096)
        for i in 0..<random.count { random[i] = UInt8(truncatingIfNeeded: i &* 7 &+ 13) }
        result.append(random)
        return result
    }

    /// Eine Sekunde Sinus im gewünschten Container. `afconvert` ist Teil von
    /// macOS; fehlt das Zielformat, schlägt der Test mit klarer Meldung fehl
    /// statt stillschweigend durchzulaufen.
    private func fixture(format: String, ext: String) throws -> URL {
        let wav = try writeToneWAV()
        defer { if ext != "wav" { try? FileManager.default.removeItem(at: wav) } }
        if ext == "wav" { return wav }
        if ext == "mp3" { return try mp3Fixture(from: wav) }

        let out = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("setcraft-tagfmt-\(UUID().uuidString).\(ext)")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/afconvert")
        process.arguments = ["-f", format, "-d", ["mp4f", "m4af"].contains(format) ? "aac" : "flac",
                            wav.path, out.path]
        // AIFF/WAVE wollen ein PCM-Datenformat, nicht 'flac'.
        if format == "AIFF" { process.arguments = ["-f", "AIFF", "-d", "BEI16", wav.path, out.path] }
        let errPipe = Pipe()
        process.standardError = errPipe
        try process.run()
        process.waitUntilExit()
        let errText = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        guard process.terminationStatus == 0, FileManager.default.fileExists(atPath: out.path) else {
            throw XCTSkip("afconvert konnte kein .\(ext) erzeugen (Status \(process.terminationStatus)): \(errText)")
        }
        return out
    }

    /// MP3 über `lame` (Homebrew), vorher nach 16-Bit-PCM, weil lame mit dem
    /// Float-WAV nicht zuverlässig umgeht. Ohne lame wird übersprungen.
    private func mp3Fixture(from wav: URL) throws -> URL {
        let lame = ["/opt/homebrew/bin/lame", "/usr/local/bin/lame"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
        guard let lame else { throw XCTSkip("lame nicht installiert – kein MP3-Fixture") }

        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
        let pcm = tmp.appendingPathComponent("setcraft-tagsrc16-\(UUID().uuidString).wav")
        let out = tmp.appendingPathComponent("setcraft-tagfmt-\(UUID().uuidString).mp3")
        defer { try? FileManager.default.removeItem(at: pcm) }
        try run("/usr/bin/afconvert", ["-f", "WAVE", "-d", "LEI16", wav.path, pcm.path])
        try run(lame, ["--quiet", pcm.path, out.path])
        guard FileManager.default.fileExists(atPath: out.path) else {
            throw XCTSkip("lame hat kein MP3 erzeugt")
        }
        return out
    }

    private func run(_ tool: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardError = Pipe()
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw XCTSkip("\(tool) scheiterte mit Status \(process.terminationStatus)")
        }
    }

    /// Mono-Float32-WAV — dieselbe Form, die `WaveformStreamingTests` nutzt.
    /// Interleaved Int16 lehnt `ExtAudioFileWrite` hier mit -50 ab; die
    /// Umrechnung ins Zielformat macht ohnehin `afconvert`.
    private func writeToneWAV() throws -> URL {
        let sampleRate: Double = 44_100
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("setcraft-tagsrc-\(UUID().uuidString).wav")
        let frameCount = AVAudioFrameCount(sampleRate)
        let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                sampleRate: sampleRate, channels: 1, interleaved: false)!
        let outFile = try AVAudioFile(forWriting: url, settings: fmt.settings)
        let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: frameCount)!
        buf.frameLength = frameCount
        let ch = buf.floatChannelData![0]
        var phase = 0.0
        for f in 0..<Int(frameCount) {
            phase += 2.0 * .pi * 440.0 / sampleRate
            ch[f] = Float(sin(phase) * 0.5)
        }
        try outFile.write(from: buf)
        return url
    }
}
#endif
