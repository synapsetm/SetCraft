import XCTest
@testable import SetCraftCore

final class KeyScoringTests: XCTestCase {

    private func k(_ s: String) -> CamelotKey { CamelotKey(s)! }

    func test_exact() {
        XCTAssertEqual(KeyRelation(estimated: k("8A"), reference: k("8A")), .exact)
    }

    func test_fifthAndFourth_includingWrapAround() {
        // Am (8A): Dominante Em (9A), Subdominante Dm (7A)
        XCTAssertEqual(KeyRelation(estimated: k("9A"), reference: k("8A")), .fifth)
        XCTAssertEqual(KeyRelation(estimated: k("7A"), reference: k("8A")), .fourth)
        // Rand: 12B → 1B ist die Dominante, 1B → 12B die Subdominante
        XCTAssertEqual(KeyRelation(estimated: k("1B"), reference: k("12B")), .fifth)
        XCTAssertEqual(KeyRelation(estimated: k("12B"), reference: k("1B")), .fourth)
    }

    func test_relative() {
        // Am ↔ C
        XCTAssertEqual(KeyRelation(estimated: k("8B"), reference: k("8A")), .relative)
        XCTAssertEqual(KeyRelation(estimated: k("8A"), reference: k("8B")), .relative)
    }

    func test_parallel() {
        // Am (8A) ↔ A-Dur (11B)
        XCTAssertEqual(KeyRelation(estimated: k("11B"), reference: k("8A")), .parallel)
        XCTAssertEqual(KeyRelation(estimated: k("8A"), reference: k("11B")), .parallel)
        // Rand: 10A (Hm) ↔ 1B (H-Dur)
        XCTAssertEqual(KeyRelation(estimated: k("1B"), reference: k("10A")), .parallel)
        XCTAssertEqual(KeyRelation(estimated: k("10A"), reference: k("1B")), .parallel)
    }

    func test_parallel_matchesTonicChromatic() {
        // Gegenprobe über die Halbton-Mathe: gleichnamig heisst gleiche Tonika.
        for n in 1...12 {
            let minor = CamelotKey(number: n, mode: .minor)!
            let major = CamelotKey(tonic: minor.tonicChromatic, mode: .major)
            XCTAssertEqual(KeyRelation(estimated: major, reference: minor), .parallel, "\(minor) ↔ \(major)")
        }
    }

    func test_other_andNil() {
        XCTAssertEqual(KeyRelation(estimated: k("2A"), reference: k("8A")), .other)
        XCTAssertEqual(KeyRelation(estimated: k("9B"), reference: k("8A")), .other)
        XCTAssertEqual(KeyRelation(estimated: nil, reference: k("8A")), .other)
    }

    func test_initFromTonic_roundTrips() {
        XCTAssertEqual(CamelotKey(tonic: 0, mode: .major), k("8B"))   // C
        XCTAssertEqual(CamelotKey(tonic: 9, mode: .minor), k("8A"))   // Am
        XCTAssertEqual(CamelotKey(tonic: 8, mode: .minor), k("1A"))   // G♯m
        XCTAssertEqual(CamelotKey(tonic: 6, mode: .major), k("2B"))   // F♯
        for t in 0..<12 {
            for m in [CamelotKey.Mode.minor, .major] {
                XCTAssertEqual(CamelotKey(tonic: t, mode: m).tonicChromatic, t)
            }
        }
    }

    func test_score_matchesShaathKeyFinderColumn() {
        // Sha'ath 2011, Tabelle 4.2, Spalte KeyFinder: 59/2/11/5/8/15 → 68.6
        var s = MIREXScore()
        let counts: [(KeyRelation, Int)] = [(.exact, 59), (.fifth, 2), (.fourth, 11),
                                            (.relative, 5), (.parallel, 8), (.other, 15)]
        for (r, n) in counts { for _ in 0..<n { s.add(r) } }
        XCTAssertEqual(s.total, 100)
        XCTAssertEqual(s.score, 68.6, accuracy: 0.001)
        // gleichnamig 8 + falsch 15
        XCTAssertEqual(s.incompatiblePercent, 23, accuracy: 0.001)
    }

    func test_mixCompatibility() {
        let compatible = KeyRelation.allCases.filter(\.isMixCompatible)
        XCTAssertEqual(Set(compatible), [.exact, .fifth, .fourth, .relative])
        XCTAssertEqual(MIREXScore().incompatiblePercent, 0)
    }

    func test_score_emptyIsZero() {
        XCTAssertEqual(MIREXScore().score, 0)
    }
}
