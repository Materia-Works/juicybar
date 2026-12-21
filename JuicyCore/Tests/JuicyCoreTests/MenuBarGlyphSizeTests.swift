import CoreGraphics
import XCTest
@testable import JuicyCore

final class MenuBarGlyphSizeTests: XCTestCase {
    /// 64 x 88 is the drop's artwork: at 17 pt it is 12.36 wide, which crashed the app between a 1x and a 2x screen.
    func testDropWidthIsAWholePoint() {
        XCTAssertEqual(MenuBarGlyphSize.fitting(CGSize(width: 64, height: 88), height: 17),
                       CGSize(width: 12, height: 17))
    }

    func testArtworkWithoutHeightFallsBackToASquare() {
        XCTAssertEqual(MenuBarGlyphSize.fitting(.zero, height: 17), CGSize(width: 17, height: 17))
    }
}
