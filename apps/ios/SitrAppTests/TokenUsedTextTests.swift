/// "Create household" refused with token-used: the sentence never names a
/// month in which the claim would still hand back the used token.
import XCTest

@testable import Sitr

final class TokenUsedTextTests: XCTestCase {
    private func utc(_ y: Int, _ m: Int, _ d: Int) -> Double {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c.date(from: DateComponents(year: y, month: m, day: d))!.timeIntervalSince1970 * 1000
    }

    func testThisMonthsTokenSaysNextMonth() {
        let text = HouseholdView.tokenUsedRefusal(tokenPer: utc(2026, 11, 1), now: utc(2026, 11, 20))
        XCTAssertEqual(text, HouseholdView.tokenUsedRefusal)
    }

    func testAnEarlyTokenNamesTheMonthAfterTheOneItCovers() {
        // Created on 27 November with the December token: a new one only for January.
        let text = HouseholdView.tokenUsedRefusal(tokenPer: utc(2026, 12, 1), now: utc(2026, 12, 10))
        XCTAssertEqual(text, HouseholdView.tokenUsedRefusal, "in December the December token is this month's")
        let early = HouseholdView.tokenUsedRefusal(tokenPer: utc(2026, 12, 1), now: utc(2026, 11, 28))
        XCTAssertTrue(early.contains("for December") && early.hasSuffix("in January."), early)
    }
}
