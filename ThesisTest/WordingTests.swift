import XCTest
@testable import Thesis

/// A “version” is one the writer saves and names, an “automatic version” any other. The code calls
/// both snapshots; nothing the writer reads should.
@MainActor
final class WordingTests: XCTestCase {
    private func check(_ text: String?, _ place: String, file: StaticString = #filePath, line: UInt = #line) {
        guard let text else { return }
        XCTAssertFalse(text.localizedCaseInsensitiveContains("snapshot"), "\(place): \(text)", file: file, line: line)
    }

    private func items(of menu: NSMenu?) -> [NSMenuItem] {
        (menu?.items ?? []).flatMap { [$0] + items(of: $0.submenu) }
    }

    func testCommandsAndMenus() {
        for command in Command.allCases {
            check(command.details.title, "title")
            check(command.details.summary, "summary")
            check(command.details.argument.label, "argument")
            check(command.hint, "hint")
        }
        for line in ["", "save x", "changes ", "export "] {
            for row in CommandSuggestions(for: line, snapshots: []).list {
                check([row.line, row.argument, row.detail].compactMap { $0 }.joined(separator: " "), "list")
            }
        }
        for item in items(of: NSApp.mainMenu) {
            check(item.title, "menu")
            check(item.toolTip, "tooltip")
        }
    }

    func testSettingsAndHistory() {
        for trigger in SnapshotTrigger.allCases {
            check(trigger.title, "setting")
            check(trigger.detail, "setting")
        }
        XCTAssertEqual(HistoryFilter.allCases.map(\.title), ["Everything", "Versions", "Darlings", "Notes"])
    }

    /// With no version, with an automatic one only, and with named ones and changes since.
    func testMessagesStatusAndTheExportedLog() {
        let doc = Thesis.Document(title: "Wording")
        doc.content = "One is here. Two is here."
        let engine = EditorEngine(document: doc)
        let buffer = TestBuffer(doc.content)
        engine.attach(buffer)
        engine.handle(.escape)
        func run(_ line: String) {
            for key in ":" + line { engine.handle(.char(key)) }
            engine.handle(.enter)
        }
        func checkAll(_ stage: String) {
            check(engine.message, stage)
            check(ChangeStatus(of: doc).full, stage)
            for snapshot in doc.snapshots { check(ChangeStatus(of: doc, since: snapshot).full, stage) }
            check(EvolutionReport.markdown(for: doc), stage)
        }
        run("review")
        XCTAssertNotNil(engine.message)
        checkAll("no version")
        doc.takeSnapshot()
        checkAll("automatic")
        run("save First")
        XCTAssertEqual(engine.message, "Saved version “First”")
        checkAll("saved")
        doc.content += " Three is here."
        doc.takeSnapshot()
        checkAll("changed")
        run("changes nowhere")
        XCTAssertNotNil(engine.message)
        checkAll("unknown name")
        engine.restore(doc.snapshots.last!)
        XCTAssertTrue(engine.message?.hasPrefix("Restored the automatic version from ") == true, engine.message ?? "nil")
        checkAll("restored")
        XCTAssertTrue(EvolutionReport.markdown(for: doc).contains("1 version, "))
    }
}
