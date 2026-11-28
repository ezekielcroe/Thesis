import XCTest
@testable import Thesis

/// Fixed calendar and dates, so results don't depend on where or when the tests run.
private let utc: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}()

private func date(_ day: Int, _ hour: Int = 9, _ minute: Int = 0) -> Date {
    utc.date(from: DateComponents(year: 2027, month: 3, day: day, hour: hour, minute: minute))!
}

private func entry(_ day: Int, _ hour: Int = 9, _ minute: Int = 0, added: Int, cut: Int = 0,
                   startedMinutesEarlier: Int? = 20, total: Int = 0, kinds: ChangeWords? = nil,
                   baseline: Bool = false) -> ActivityEntry {
    let at = date(day, hour, minute)
    return ActivityEntry(date: at, startedAt: startedMinutesEarlier.map { at.addingTimeInterval(Double(-$0 * 60)) },
                         wordsAdded: added, wordsCut: cut, totalWords: total,
                         byKind: kinds ?? ChangeWords(added: added, cut: cut), isBaseline: baseline)
}

// MARK: - Recording

@MainActor
final class ActivityLogTests: XCTestCase {

    func testWordsAddedAndCutByKindOfChange() {
        let added = ActivityLog.entry(changes: ProseDiff.changes(from: "One two.", to: "One two. Three four five."),
                                      date: Date(), startedAt: nil, totalWords: 5, isBaseline: false)
        XCTAssertEqual(added.wordsAdded, 3)
        XCTAssertEqual(added.byKind.added, 3)

        let cut = ActivityLog.entry(changes: ProseDiff.changes(from: "Keep this. Cut these three.", to: "Keep this."),
                                    date: Date(), startedAt: nil, totalWords: 2, isBaseline: false)
        XCTAssertEqual(cut.wordsCut, 3)
        XCTAssertEqual(cut.wordsAdded, 0)

        // Rewording counts only the words that changed.
        let reworded = ActivityLog.entry(
            changes: ProseDiff.changes(from: "The quick brown fox jumps over the dog.",
                                       to: "The quick red fox jumps over the dog."),
            date: Date(), startedAt: nil, totalWords: 8, isBaseline: false)
        XCTAssertEqual(reworded.wordsAdded, 1)
        XCTAssertEqual(reworded.wordsCut, 1)
        XCTAssertEqual(reworded.byKind.reworded, 2)

        // Moving is neither writing nor cutting.
        let moved = ActivityLog.entry(changes: ProseDiff.changes(from: "Alpha one.\nBeta two.", to: "Beta two.\nAlpha one."),
                                      date: Date(), startedAt: nil, totalWords: 4, isBaseline: false)
        XCTAssertEqual(moved.wordsAdded, 0)
        XCTAssertEqual(moved.wordsCut, 0)
        XCTAssertEqual(moved.byKind.moved, 2)
    }

    func testEachSnapshotRecordsAnEntryWithWhenTheWritingStarted() {
        let doc = Document()
        doc.content = "First sentence here."
        doc.takeSnapshot()
        doc.content = "First sentence here. And a second one."
        doc.takeSnapshot()
        XCTAssertEqual(doc.activity?.count, 2)
        let last = doc.activity!.last!
        XCTAssertEqual(last.wordsAdded, 4)
        XCTAssertEqual(last.totalWords, 7)
        XCTAssertNotNil(last.startedAt)
        XCTAssertLessThanOrEqual(last.startedAt!, last.date)

        XCTAssertNil(doc.takeSnapshot(), "no change, no snapshot")
        XCTAssertEqual(doc.activity?.count, 2, "and no entry")
    }

    func testImportedTextIsABaselineNotWriting() {
        let doc = Document()
        doc.content = "A whole chapter that came from somewhere else."
        doc.takeSnapshot(name: Snapshot.importedName, baseline: true)
        XCTAssertEqual(doc.activity?.first?.isBaseline, true)
        XCTAssertEqual(doc.activity?.first?.totalWords, 8)
        XCTAssertEqual(Velocity.summary(doc.activity!, since: nil, calendar: utc).added, 0)
    }

    func testOlderFilesRebuildTheirActivityFromSnapshots() throws {
        let doc = Document()
        doc.content = "Imported text."
        doc.takeSnapshot(name: Snapshot.importedName, baseline: true)
        doc.content = "Imported text. Then I wrote this."
        doc.takeSnapshot(name: "Mine")

        // Saved without activity (as before this was recorded).
        var json = try JSONSerialization.jsonObject(with: DocumentExport.archiveData([doc])) as! [String: Any]
        var docs = json["documents"] as! [[String: Any]]
        docs[0].removeValue(forKey: "activity")
        json["documents"] = docs
        let old = try DocumentExport.library(fromArchive: JSONSerialization.data(withJSONObject: json)).documents[0]
        XCTAssertNil(old.activity)

        // A snapshot taken while the rebuild runs is picked up too.
        let texts = old.snapshotTexts
        let through = old.snapshots.last?.id
        old.content = "Imported text. Then I wrote this. And more."
        old.takeSnapshot()
        XCTAssertNil(old.activity, "nothing is recorded until the rebuild is in")

        old.setRebuiltActivity(ActivityLog.rebuild(texts), through: through)
        XCTAssertEqual(old.activity?.map(\.isBaseline), [true, false, false])
        XCTAssertEqual(old.activity?.map(\.wordsAdded), [2, 4, 2])
    }

    func testActivityAndMilestonesAreSaved() throws {
        let doc = Document(title: "Essay")
        doc.content = "Some words here."
        doc.takeSnapshot()
        doc.milestone = Milestone(name: "Draft", targetWords: 5000, deadline: date(30))
        var project = LibraryGroup(name: "Thesis", kind: .project)
        project.milestone = Milestone(name: "Submission", targetWords: 80000, deadline: nil)

        let restored = try DocumentExport.library(fromArchive: DocumentExport.archiveData([doc], groups: [project]))
        // The archive stores dates to the second.
        let saved = try XCTUnwrap(restored.documents[0].activity?.first), original = try XCTUnwrap(doc.activity?.first)
        XCTAssertEqual(saved.wordsAdded, original.wordsAdded)
        XCTAssertEqual(saved.totalWords, original.totalWords)
        XCTAssertEqual(saved.date.timeIntervalSince1970, original.date.timeIntervalSince1970, accuracy: 1)
        XCTAssertNotNil(saved.startedAt)
        XCTAssertEqual(restored.documents[0].milestone, doc.milestone)
        XCTAssertEqual(restored.groups[0].milestone, project.milestone)
    }

    func testProgressScopeFollowsTheProject() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let manager = DocumentManager(directory: directory)
        let project = LibraryGroup(name: "Book", kind: .project)
        let shelf = LibraryGroup(name: "Shelf", kind: .shelf)
        let inProject = Document(title: "Ch 1"), onShelf = Document(title: "Loose")
        inProject.groupID = project.id
        onShelf.groupID = shelf.id
        manager.groups = [project, shelf]
        manager.documents = [inProject, onShelf]

        XCTAssertEqual(manager.progressScope(for: inProject), .project(project.id))
        XCTAssertEqual(manager.progressScope(for: onShelf), .document(onShelf.id))
        XCTAssertEqual(manager.documents(in: .project(project.id)).map(\.title), ["Ch 1"])

        manager.setMilestone(Milestone(name: "Draft", targetWords: 1000, deadline: nil), for: .project(project.id))
        XCTAssertEqual(manager.milestone(for: .project(project.id))?.targetWords, 1000)
        manager.setMilestone(Milestone(name: "Mine", targetWords: 50, deadline: nil), for: .document(onShelf.id))
        XCTAssertEqual(onShelf.milestone?.name, "Mine")
    }
}

// MARK: - Velocity

final class VelocityTests: XCTestCase {

    func testDaysAddUpAndSkipBaselines() {
        let days = Velocity.days([entry(1, added: 300, cut: 50), entry(1, 14, added: 200),
                                  entry(2, added: 0, baseline: true), entry(3, added: 100, cut: 100)],
                                 calendar: utc)
        XCTAssertEqual(days.map(\.date), [date(1, 0), date(3, 0)])
        XCTAssertEqual(days.map(\.added), [500, 100])
        XCTAssertEqual(days.map(\.net), [450, 0])
    }

    func testSessionsSplitOnLongGapsAndGiveWordsPerHour() {
        // 9:00–9:40 in two snapshots, then 11:10–11:30.
        let entries = [entry(1, 9, 20, added: 200, startedMinutesEarlier: 20),
                       entry(1, 9, 40, added: 100, startedMinutesEarlier: 5),
                       entry(1, 11, 30, added: 300, startedMinutesEarlier: 20)]
        let sessions = Velocity.sessions(entries)
        XCTAssertEqual(sessions.count, 2)
        XCTAssertEqual(sessions[0].start, date(1, 9, 0))
        XCTAssertEqual(sessions[0].end, date(1, 9, 40))
        XCTAssertEqual(sessions[0].added, 300)
        // 600 words over 40 + 20 minutes.
        XCTAssertEqual(Velocity.wordsPerHour(sessions)!, 600, accuracy: 0.01)
    }

    func testWordsPerHourNeedsTimedSessions() {
        // Rebuilt history has no start times: sessions of no length can't give a rate.
        let sessions = Velocity.sessions([entry(1, added: 500, startedMinutesEarlier: nil)])
        XCTAssertNil(Velocity.wordsPerHour(sessions))
    }

    func testRevisionRatioAndKindOfWork() {
        let summary = Velocity.summary([entry(1, added: 1000, cut: 420,
                                              kinds: ChangeWords(added: 700, cut: 100, reworded: 300, rewritten: 200, moved: 0))],
                                       since: nil, calendar: utc)
        XCTAssertEqual(summary.revisionRatio!, 0.42, accuracy: 0.001)
        XCTAssertEqual(summary.phase, .drafting)
        XCTAssertEqual(Velocity.phase(ChangeWords(added: 10, cut: 10, reworded: 80)), .lineEditing)
        XCTAssertEqual(Velocity.phase(ChangeWords(added: 40, moved: 60)), .restructuring)
        XCTAssertEqual(Velocity.phase(ChangeWords(added: 30, cut: 30, reworded: 40)), .mixed)
        XCTAssertEqual(Velocity.phase(ChangeWords()), .idle)
    }

    func testTotalsAddUpTheLatestLengthOfEachDocument() {
        let a = [entry(1, added: 100, total: 100), entry(3, added: 50, total: 150)]
        let b = [entry(2, added: 0, total: 1000, baseline: true)]
        let totals = Velocity.totals([a, b], calendar: utc)
        XCTAssertEqual(totals.map(\.words), [100, 1100, 1150])
    }

    // MARK: Pace and projection

    /// 500 net words on 5 of the 7 days 1–7 March; "now" is 7 March.
    private var fiveDaysOfFiveHundred: [Velocity.Day] {
        Velocity.days([1, 2, 4, 5, 7].map { entry($0, added: 600, cut: 100) }, calendar: utc)
    }

    func testPace() {
        let pace = Velocity.pace(fiveDaysOfFiveHundred, now: date(7), calendar: utc)!
        XCTAssertEqual(pace.netPerWritingDay, 500)
        XCTAssertEqual(pace.writingDaysPerWeek, 5, accuracy: 0.001)
        XCTAssertEqual(Velocity.pace(fiveDaysOfFiveHundred, lastWritingDays: 2, now: date(7), calendar: utc)?.writingDays, 2)
        XCTAssertNil(Velocity.pace([], now: date(7), calendar: utc))
    }

    func testProjectedFinishAndDeadlines() {
        let pace = Velocity.pace(fiveDaysOfFiveHundred, now: date(7), calendar: utc)!
        // 5,000 words to go at 500 a writing day, 5 days a week: 10 writing days = 14 days.
        let open = Velocity.projection(currentWords: 15_000,
                                       milestone: Milestone(name: "Draft", targetWords: 20_000, deadline: nil),
                                       paces: [pace], now: date(7), calendar: utc)
        XCTAssertEqual(open.status, .projected)
        XCTAssertEqual(open.remainingWords, 5000)
        XCTAssertEqual(open.finish, date(21, 0)...date(21, 0))

        let comfortable = Velocity.projection(currentWords: 15_000,
                                              milestone: Milestone(name: "Draft", targetWords: 20_000, deadline: date(31)),
                                              paces: [pace], now: date(7), calendar: utc)
        XCTAssertEqual(comfortable.status, .onTrack)

        let tight = Velocity.projection(currentWords: 15_000,
                                        milestone: Milestone(name: "Draft", targetWords: 20_000, deadline: date(14)),
                                        paces: [pace], now: date(7), calendar: utc)
        XCTAssertEqual(tight.status, .behind)
        // 7 days left at 5 writing days a week = 5 writing days: 1,000 a day.
        XCTAssertEqual(tight.neededPerWritingDay, 1000)

        let slower = Velocity.Pace(netPerWritingDay: 250, writingDaysPerWeek: 5, writingDays: 20)
        let straddling = Velocity.projection(currentWords: 15_000,
                                             milestone: Milestone(name: "Draft", targetWords: 20_000, deadline: date(25)),
                                             paces: [pace, slower], now: date(7), calendar: utc)
        XCTAssertEqual(straddling.status, .atRisk)
        XCTAssertEqual(straddling.finish?.lowerBound, date(21, 0))
    }

    func testProjectionEdgeCases() {
        let milestone = Milestone(name: "Draft", targetWords: 1000, deadline: date(5))
        XCTAssertEqual(Velocity.projection(currentWords: 1200, milestone: milestone, paces: [],
                                           now: date(1), calendar: utc).status, .reached)
        XCTAssertEqual(Velocity.projection(currentWords: 100, milestone: milestone, paces: [],
                                           now: date(1), calendar: utc).status, .noHistory)
        let shrinking = Velocity.Pace(netPerWritingDay: -40, writingDaysPerWeek: 4, writingDays: 8)
        XCTAssertEqual(Velocity.projection(currentWords: 100, milestone: milestone, paces: [shrinking],
                                           now: date(1), calendar: utc).status, .noForwardPace)
        XCTAssertEqual(Velocity.projection(currentWords: 100, milestone: milestone, paces: [shrinking],
                                           now: date(6), calendar: utc).status, .pastDeadline)
    }

    func testReportForAPeriod() {
        let docA = ProgressInput.Doc(id: UUID(), title: "A", content: "One two three.",
                                     activity: [entry(1, added: 900, total: 900), entry(20, added: 100, cut: 40, total: 960)],
                                     checkpoints: [])
        let docB = ProgressInput.Doc(id: UUID(), title: "B", content: "Four five.",
                                     activity: [entry(19, added: 200, total: 200)], checkpoints: [])
        let input = ProgressInput(documents: [docA, docB], milestone: Milestone(name: "D", targetWords: 5, deadline: nil),
                                  period: .week, now: date(20, 18))
        let report = ProgressReport.build(input, calendar: utc)
        XCTAssertEqual(report.currentWords, 5)
        XCTAssertEqual(report.summary.added, 300, "only the last 7 days")
        XCTAssertEqual(report.summary.cut, 40)
        XCTAssertEqual(report.documents.map(\.added), [100, 200])
        XCTAssertEqual(report.totals.last?.words, 1160)
        XCTAssertEqual(report.projection?.status, .reached)
    }
}
