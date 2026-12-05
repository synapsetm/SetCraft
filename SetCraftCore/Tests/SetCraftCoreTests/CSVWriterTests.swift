import XCTest
@testable import SetCraftCore

final class CSVWriterTests: XCTestCase {

    private func text(_ data: Data) -> String {
        String(decoding: data.dropFirst(3), as: UTF8.self)
    }

    func test_data_startsWithUTF8BOM() {
        let data = CSVWriter.data(header: ["Title"], rows: [], separator: .semicolon)
        XCTAssertEqual(Array(data.prefix(3)), [0xEF, 0xBB, 0xBF])
    }

    func test_data_usesSeparatorAndCRLF() {
        let data = CSVWriter.data(
            header: ["Artist", "Title"],
            rows: [["Charlotte de Witte", "Selected"]],
            separator: .semicolon
        )
        XCTAssertEqual(text(data), "Artist;Title\r\nCharlotte de Witte;Selected\r\n")
    }

    func test_field_withSeparator_isQuoted() {
        XCTAssertEqual(CSVWriter.field("GMS, Avalon", separator: .comma), "\"GMS, Avalon\"")
        // Ein Komma stört nur, wenn es das Trennzeichen ist.
        XCTAssertEqual(CSVWriter.field("GMS, Avalon", separator: .semicolon), "GMS, Avalon")
        XCTAssertEqual(CSVWriter.field("A;B", separator: .semicolon), "\"A;B\"")
    }

    func test_field_withQuotes_doublesThem() {
        XCTAssertEqual(
            CSVWriter.field("12\" Mix", separator: .semicolon),
            "\"12\"\" Mix\""
        )
    }

    func test_field_withLineBreak_isQuoted() {
        XCTAssertEqual(CSVWriter.field("a\nb", separator: .comma), "\"a\nb\"")
        XCTAssertEqual(CSVWriter.field("a\r\nb", separator: .comma), "\"a\r\nb\"")
    }

    func test_field_withEdgeSpaces_isQuoted() {
        XCTAssertEqual(CSVWriter.field(" Intro", separator: .comma), "\" Intro\"")
        XCTAssertEqual(CSVWriter.field("Intro", separator: .comma), "Intro")
    }

    func test_data_keepsUmlautsAndEmptyFields() {
        let data = CSVWriter.data(header: ["Title", "Key"], rows: [["Café Grün", ""]], separator: .comma)
        XCTAssertEqual(text(data), "Title,Key\r\nCafé Grün,\r\n")
    }
}
