import XCTest
@testable import SpacePaperCore

final class WallpaperSelectionTests: XCTestCase {
    let slots = ["target", "other", "hidden"]
    let previous = ["target": "2", "other": "3", "hidden": "4", "offline": "10"]

    func choices(_ ids: [String], target: String = "target") -> WallpaperSelection {
        let images = ids.map { WallpaperAsset(id: $0, path: "", name: "Photo \($0)") }
        return WallpaperSelection(slot: target, slots: slots, visible: ["target", "other"],
                                  previous: previous, images: WallpaperSelection.sorted(images))
    }

    func testNaturalOrderAndWrapSkipReservationsButAllowDisconnectedDisplay() {
        let s = choices(["10", "3", "4", "1", "2"])
        XCTAssertEqual(s.images.map(\.id), ["1", "2", "3", "4", "10"])
        XCTAssertEqual(s.adjacent(forward: true), "10")
        XCTAssertEqual(s.adjacent(forward: false), "1")
        let wrap = choices(["1", "2", "3", "4"])
        XCTAssertEqual(wrap.adjacent(forward: true), "1")
        XCTAssertEqual(wrap.adjacent(forward: false), "1")
    }

    func testDirectChoiceSwapsAndSurvivesReconciliationWithStaleObservations() throws {
        let s = choices(["2", "3", "4", "10"])
        let next = try XCTUnwrap(s.selecting("3"))
        XCTAssertEqual(next, ["target": "3", "other": "2", "hidden": "4"])
        XCTAssertEqual(Allocator.plan(slots: slots, previous: next, observed: previous,
                                      assets: s.images.map(\.id)).assignments, next)
        XCTAssertNil(s.selecting("deleted"))
    }

    func testFullCatalogCyclesHiddenOnlyAndNeverTakesLastVisibleImage() {
        let s = choices(["2", "3", "4"])
        XCTAssertEqual(s.adjacent(forward: true), "4")
        XCTAssertEqual(s.selecting("4")?["hidden"], "2")
        XCTAssertNil(choices(["2", "3"]).adjacent(forward: true))
        XCTAssertNil(choices([]).adjacent(forward: true))
        XCTAssertNil(choices(["3", "4"]).selecting("3"))
        XCTAssertEqual(choices(["1", "3", "4"]).adjacent(forward: false), "1")
    }
}
