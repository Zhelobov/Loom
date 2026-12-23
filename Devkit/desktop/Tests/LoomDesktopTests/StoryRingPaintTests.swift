@testable import LoomDesktop
import LoomCore
import XCTest

final class StoryRingPaintTests: XCTestCase {
    private func ring(_ fields: [String: Value], theme: String = "Day") throws -> StoryRingPaint {
        StoryRingPaint(.record(fields), palette: try Palette(file: nil, name: theme))
    }

    func testLiveRingHasOneOutlineAndUsesItsOwnGradient() throws {
        let paint = try ring(["count": .int(3), "unseen": .int(1), "live": .bool(true), "close": .bool(true),
                              "liveColors": .list([.string("#ff0000"), .string("#0000ff")])])
        XCTAssertNil(paint.model.arcs(diameter: 64))
        XCTAssertEqual(paint.model.activeColors, [Ink(rgb: 0xff0000), Ink(rgb: 0x0000ff)])
        XCTAssertEqual(paint.model.ringWidth, 2)
    }

    func testSeenColorsAndGradientDefaultsFollowTheTheme() throws {
        XCTAssertEqual(try ring([:]).model.seen, Array(repeating: Ink(rgb: 0xd8d8e1), count: 2))
        XCTAssertEqual(try ring([:], theme: "Night").model.seen, Array(repeating: Ink(rgb: 0x8e8e93, 0.5), count: 2))
        let custom = try ring(["seen": .string("#ab1234"), "count": .int(1)], theme: "Night")
        XCTAssertEqual(custom.model.seen, Array(repeating: Ink(rgb: 0xab1234), count: 2))
    }

    func testLoadingAndUploadSelectTheRightTrackAndColors() throws {
        let loading = try ring(["loading": .bool(true), "active": .bool(true), "close": .bool(true), "colors": .string("#ff0000")])
        XCTAssertEqual(loading.progressColors, [Ink(rgb: 0x7cd636), Ink(rgb: 0x26b470)])
        let upload = try ring(["upload": .double(0.1), "loading": .bool(true), "colors": .string("#ff0000")])
        XCTAssertEqual(upload.progressColors, Array(repeating: Ink(rgb: 0xff0000), count: 2))
        XCTAssertTrue(upload.model.showsProgress)
        XCTAssertFalse(try ring(["count": .int(1)]).model.showsProgress)
    }
}
