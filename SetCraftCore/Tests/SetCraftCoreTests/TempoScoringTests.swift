import XCTest
@testable import SetCraftCore

final class TempoScoringTests: XCTestCase {

    func test_relation_withinFourPercent() {
        XCTAssertEqual(TempoRelation(estimated: 174, reference: 174), .correct)
        XCTAssertEqual(TempoRelation(estimated: 180, reference: 174), .correct)   // +3.4 %
        XCTAssertEqual(TempoRelation(estimated: 182, reference: 174), .other)     // +4.6 %
    }

    func test_relation_octaveAndTripletFactors() {
        XCTAssertEqual(TempoRelation(estimated: 87, reference: 174), .half)
        XCTAssertEqual(TempoRelation(estimated: 256, reference: 128), .double)
        XCTAssertEqual(TempoRelation(estimated: 97.3, reference: 146), .twoThirds)   // Psytrance-Triole
        XCTAssertEqual(TempoRelation(estimated: 219, reference: 146), .threeHalves)
        XCTAssertEqual(TempoRelation(estimated: 58, reference: 174), .third)
        XCTAssertEqual(TempoRelation(estimated: 261, reference: 87), .triple)
        XCTAssertEqual(TempoRelation(estimated: nil, reference: 120), .other)
        XCTAssertEqual(TempoRelation(estimated: 0, reference: 120), .other)
    }

    func test_score_acc1_acc2_halfBPM() {
        var s = TempoScore()
        s.add(estimated: 174.3, reference: 174)   // richtig, ≤ 0.5
        s.add(estimated: 176, reference: 174)     // richtig, > 0.5
        s.add(estimated: 87, reference: 174)      // ×½ → nur Acc2
        s.add(estimated: 97.3, reference: 146)    // ×⅔ → weder Acc1 noch Acc2
        XCTAssertEqual(s.total, 4)
        XCTAssertEqual(s.acc1, 50)
        XCTAssertEqual(s.acc2, 75)
        XCTAssertEqual(s.halfBPM, 25)
        XCTAssertEqual(s.count(.twoThirds), 1)
        XCTAssertEqual(TempoScore().acc1, 0)
    }
}
