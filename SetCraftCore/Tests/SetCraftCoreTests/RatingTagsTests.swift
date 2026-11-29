import XCTest
@testable import SetCraftCore

/// Umrechnung zwischen Sternen und den Rating-Feldern der Formate (POPM,
/// RATING, FMPS_RATING) und die Lese-Reihenfolge. Der Datei-Rundlauf steht
/// in `TagBridgeFormatTests`.
final class RatingTagsTests: XCTestCase {

    // MARK: Schreiben

    func test_popm_writesWMPMapping() {
        let expected = [0: 0, 1: 1, 2: 64, 3: 128, 4: 196, 5: 255]
        for (stars, byte) in expected {
            XCTAssertEqual(RatingTags.popm(for: Rating(stars: stars)), byte, "\(stars)★")
        }
    }

    func test_ratingText_isPercentAndEmptyForNoStars() {
        XCTAssertEqual(RatingTags.ratingText(for: .none), "")
        XCTAssertEqual(RatingTags.ratingText(for: Rating(stars: 1)), "20")
        XCTAssertEqual(RatingTags.ratingText(for: Rating(stars: 4)), "80")
        XCTAssertEqual(RatingTags.ratingText(for: Rating(stars: 5)), "100")
    }

    func test_fmpsText_isFractionAndEmptyForNoStars() {
        XCTAssertEqual(RatingTags.fmpsText(for: .none), "")
        XCTAssertEqual(RatingTags.fmpsText(for: Rating(stars: 1)), "0.2")
        XCTAssertEqual(RatingTags.fmpsText(for: Rating(stars: 3)), "0.6")
        XCTAssertEqual(RatingTags.fmpsText(for: Rating(stars: 5)), "1.0")
    }

    // MARK: Lesen

    /// Die Bereichsgrenzen aus SPEC.md, jeweils beidseits.
    func test_popm_readRangesFollowSpec() {
        let cases: [(Int, Int)] = [
            (0, 0), (1, 1), (31, 1), (32, 2), (95, 2), (96, 3), (159, 3),
            (160, 4), (223, 4), (224, 5), (255, 5),
        ]
        for (byte, stars) in cases {
            XCTAssertEqual(RatingTags.rating(fromPOPM: byte).stars, stars, "POPM \(byte)")
        }
    }

    /// Was SetCraft schreibt, muss es unverändert zurücklesen.
    func test_writeThenRead_roundTripsEveryStarCount() {
        for stars in 0...5 {
            let rating = Rating(stars: stars)
            XCTAssertEqual(RatingTags.rating(fromPOPM: RatingTags.popm(for: rating)), rating)
            XCTAssertEqual(RatingTags.rating(fromRatingText: RatingTags.ratingText(for: rating)), rating)
            XCTAssertEqual(RatingTags.rating(fromFMPSText: RatingTags.fmpsText(for: rating)), rating)
        }
    }

    /// `RATING` kommt je nach Programm in drei Skalen.
    func test_ratingText_understandsAllCommonScales() {
        XCTAssertEqual(RatingTags.rating(fromRatingText: "4").stars, 4, "1–5-Skala")
        XCTAssertEqual(RatingTags.rating(fromRatingText: "60").stars, 3, "0–100-Skala")
        XCTAssertEqual(RatingTags.rating(fromRatingText: "0.8").stars, 4, "0.0–1.0-Skala")
        XCTAssertEqual(RatingTags.rating(fromRatingText: "0,8").stars, 4, "Dezimalkomma")
        XCTAssertEqual(RatingTags.rating(fromRatingText: "10").stars, 1, "kleiner Prozentwert ist ein Stern, nicht keiner")
    }

    func test_ratingText_rejectsNonsense() {
        for text in [nil, "", "0", "-3", "101", "255", "abc", "inf", "nan"] {
            XCTAssertEqual(RatingTags.rating(fromRatingText: text), .none, "\(text ?? "nil")")
        }
    }

    func test_fmpsText_rejectsOutOfRange() {
        for text in [nil, "", "0", "1.5", "80", "x"] {
            XCTAssertEqual(RatingTags.rating(fromFMPSText: text), .none, "\(text ?? "nil")")
        }
        XCTAssertEqual(RatingTags.rating(fromFMPSText: "0.7").stars, 4, "wird gerundet")
    }

    // MARK: Vorrang

    func test_resolve_commentWinsOverEverything() {
        let rating = RatingTags.resolve(comment: Rating(stars: 2), popm: 255,
                                        fmpsText: "1.0", ratingText: "100")
        XCTAssertEqual(rating.stars, 2)
    }

    func test_resolve_fallsBackInOrder() {
        XCTAssertEqual(RatingTags.resolve(comment: .none, popm: 196,
                                          fmpsText: "0.2", ratingText: "20").stars, 4, "POPM vor FMPS")
        XCTAssertEqual(RatingTags.resolve(comment: .none, popm: 0,
                                          fmpsText: "0.6", ratingText: "20").stars, 3, "FMPS vor RATING")
        XCTAssertEqual(RatingTags.resolve(comment: .none, popm: 0,
                                          fmpsText: nil, ratingText: "40").stars, 2, "RATING zuletzt")
        XCTAssertEqual(RatingTags.resolve(comment: .none, popm: 0,
                                          fmpsText: nil, ratingText: nil), .none)
    }
}
