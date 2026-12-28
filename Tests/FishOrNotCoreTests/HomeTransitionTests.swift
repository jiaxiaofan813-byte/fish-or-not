import XCTest
@testable import FishOrNotCore

final class HomeTransitionTests: XCTestCase {
    func testBothEndingsFollowOneRevealAndStayUnderTwoSeconds() {
        let reveal = HomeTransitionStep.reveal
        XCTAssertEqual(reveal.map(\.phase), [.pressed, .dive, .lineDown])
        XCTAssertEqual(HomeTransitionStep.ending(for: .fish).map(\.phase), [.approach, .strike, .haul])
        XCTAssertEqual(HomeTransitionStep.ending(for: .escape).map(\.phase), [.inspect, .turnAway, .refreeze])
        for outcome in [HomeTransitionOutcome.fish, .escape] {
            let total = (reveal + HomeTransitionStep.ending(for: outcome)).reduce(0) { $0 + $1.milliseconds }
            XCTAssertLessThanOrEqual(total, 2_000)
        }
    }
}
