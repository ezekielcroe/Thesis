import XCTest
@testable import Thesis

final class PaneLayoutTests: XCTestCase {

    func testEverythingShowsWhenThereIsRoom() {
        XCTAssertEqual(PaneLayout.visible(width: 1240, wantsLibrary: true, wantsPanel: true),
                       .init(library: true, panel: true))
    }

    func testTheLibraryGivesWayFirstThenTheEvolutionPanel() {
        // 480 text + 280 panel fits in 800, but not with the 220 library too.
        XCTAssertEqual(PaneLayout.visible(width: 800, wantsLibrary: true, wantsPanel: true),
                       .init(library: false, panel: true))
        XCTAssertEqual(PaneLayout.visible(width: 700, wantsLibrary: true, wantsPanel: true),
                       .init(library: false, panel: false))
        XCTAssertEqual(PaneLayout.visible(width: 720, wantsLibrary: true, wantsPanel: false),
                       .init(library: true, panel: false))
    }

    func testPanesTheWriterHidStayHidden() {
        XCTAssertEqual(PaneLayout.visible(width: 2000, wantsLibrary: false, wantsPanel: false),
                       .init(library: false, panel: false))
    }

    func testRoomChangesOnlyAtTheThresholds() {
        XCTAssertEqual(PaneLayout.room(forWidth: 900), PaneLayout.room(forWidth: 950))
        XCTAssertNotEqual(PaneLayout.room(forWidth: 950), PaneLayout.room(forWidth: 990))
    }

    func testWidthsAddUp() {
        XCTAssertEqual(PaneLayout.width(library: false, panel: false), 480)
        XCTAssertEqual(PaneLayout.width(library: true, panel: true), 980)
    }
}
