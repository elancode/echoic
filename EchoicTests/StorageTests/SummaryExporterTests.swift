import GRDB
import XCTest
@testable import Echoic

final class SummaryExporterTests: XCTestCase {
    private var root: URL!
    private let timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .current
    private let meetingId = "01JFAB3XYZ0000000000MK2XYZ"

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("SummaryExporterTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
        root = nil
    }

    // MARK: - Fixtures

    /// 2026-12-18 10:00 in Los Angeles.
    private var startedAt: Int64 {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 10)) ?? Date()
        return Int64(date.timeIntervalSince1970 * 1000)
    }

    private func meeting(id: String? = nil, title: String = "Weekly sync") -> Meeting {
        Meeting(
            id: id ?? meetingId, title: title, startedAt: startedAt,
            endedAt: startedAt + 2_700_000, durationMs: 2_700_000, status: .ready, processed: true
        )
    }

    private func response(type: String? = "Status update") throws -> SummaryResponse {
        let typeJSON = type.map { "\"meeting_type\": \"\($0)\"," } ?? ""
        return try JSONDecoder().decode(SummaryResponse.self, from: Data("""
        {"title": "Weekly sync", \(typeJSON) "executive_summary": "We shipped it.", "decisions": [],
         "action_items": [{"task": "Write notes", "owner": "speaker_1"}, {"task": "Book room"}]}
        """.utf8))
    }

    private func export(
        _ meeting: Meeting? = nil,
        labels: [String: String] = ["speaker_1": "Alice", "you": "You"],
        completed: Set<String> = []
    ) throws -> MeetingExport {
        MeetingExport(
            meeting: meeting ?? self.meeting(), response: try response(),
            labels: labels, completedActionItems: completed
        )
    }

    private func exporter() -> SummaryExporter {
        SummaryExporter(rootURL: root, timeZone: timeZone)
    }

    private func markdownFiles() throws -> [String] {
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
        let rootPath = root.resolvingSymlinksInPath().path + "/"
        return (enumerator?.allObjects as? [URL] ?? [])
            .filter { $0.pathExtension == "md" }
            .map { $0.resolvingSymlinksInPath().path.replacingOccurrences(of: rootPath, with: "") }
            .sorted()
    }

    // MARK: - Paths

    func test_relativePath_meeting_isYearMonthDateTitleAndIdSuffix() {
        let path = SummaryExporter.relativePath(for: meeting(), timeZone: timeZone)

        XCTAssertEqual(path, "2026/2026-12/2026-12-18 Weekly sync – MK2XYZ.md")
    }

    func test_relativePath_unsafeTitle_replacesPathCharacters() {
        let path = SummaryExporter.relativePath(for: meeting(title: "Q1/Q2: plan?\nnext"), timeZone: timeZone)

        XCTAssertEqual(path, "2026/2026-12/2026-12-18 Q1-Q2- plan- next – MK2XYZ.md")
    }

    func test_relativePath_blankTitle_usesMeeting() {
        let path = SummaryExporter.relativePath(for: meeting(title: "  "), timeZone: timeZone)

        XCTAssertEqual(path, "2026/2026-12/2026-12-18 Meeting – MK2XYZ.md")
    }

    // MARK: - Document

    func test_document_export_hasFrontmatterThenSummary() throws {
        let document = SummaryExporter.document(for: try export(completed: ["Book room"]), timeZone: timeZone)

        XCTAssertTrue(document.hasPrefix("""
        ---
        echoic_id: \(meetingId)
        title: "Weekly sync"
        date: 2026-12-18T10:00:00-08:00
        duration_min: 45
        meeting_type: "Status update"
        speakers: ["Alice", "You"]
        ---

        # Weekly sync

        """))
        XCTAssertTrue(document.contains("- [ ] Write notes — Alice\n- [x] Book room"))
    }

    func test_document_titleWithQuotes_isEscaped() throws {
        let document = SummaryExporter.document(for: try export(meeting(title: #"The "big" \ one"#)), timeZone: timeZone)

        XCTAssertTrue(document.contains(#"title: "The \"big\" \\ one""#))
    }

    func test_echoicId_ownDocument_returnsId() throws {
        let document = SummaryExporter.document(for: try export(), timeZone: timeZone)

        XCTAssertEqual(SummaryExporter.echoicId(in: document), meetingId)
    }

    func test_echoicId_userNote_returnsNil() {
        XCTAssertNil(SummaryExporter.echoicId(in: "# My notes\n\necho_id: nope\n"))
        XCTAssertNil(SummaryExporter.echoicId(in: "---\ntitle: mine\n---\n\nechoic_id: \(meetingId)\n"))
    }

    // MARK: - Write

    func test_write_newMeeting_createsFileWithDocument() throws {
        let item = try export()

        try exporter().write(item)

        XCTAssertEqual(try markdownFiles(), ["2026/2026-12/2026-12-18 Weekly sync – MK2XYZ.md"])
        let url = root.appendingPathComponent("2026/2026-12/2026-12-18 Weekly sync – MK2XYZ.md")
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), SummaryExporter.document(for: item, timeZone: timeZone))
    }

    func test_write_titleChanged_renamesFile() throws {
        try exporter().write(try export())

        try exporter().write(try export(meeting(title: "Roadmap")))

        XCTAssertEqual(try markdownFiles(), ["2026/2026-12/2026-12-18 Roadmap – MK2XYZ.md"])
    }

    func test_write_unchangedContent_leavesFileUntouched() throws {
        try exporter().write(try export())
        let url = root.appendingPathComponent("2026/2026-12/2026-12-18 Weekly sync – MK2XYZ.md")
        let past = Date(timeIntervalSince1970: 1_000_000)
        try FileManager.default.setAttributes([.modificationDate: past], ofItemAtPath: url.path)

        try exporter().write(try export())

        let modified = try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
        XCTAssertEqual(modified, past)
    }

    func test_write_pathTakenByOtherMeeting_usesFullId() throws {
        let otherId = "01JFZZZZZZ0000000000MK2XYZ"
        try exporter().write(try export(meeting(id: otherId)))

        try exporter().write(try export())

        XCTAssertEqual(try markdownFiles(), [
            "2026/2026-12/2026-12-18 Weekly sync – \(meetingId).md",
            "2026/2026-12/2026-12-18 Weekly sync – MK2XYZ.md",
        ])
    }

    // MARK: - Sync

    func test_sync_meetingNoLongerPresent_deletesItsFileAndEmptyFolders() throws {
        let other = meeting(id: "01JFZZZZZZ0000000000ABC123", title: "Other")
        try exporter().write(try export())
        try exporter().write(try export(Meeting(
            id: "01JGOLD000000000000000OLD1", title: "Old", startedAt: 1_700_000_000_000, status: .ready
        )))

        try exporter().sync([try export(), try export(other)])

        XCTAssertEqual(try markdownFiles(), [
            "2026/2026-12/2026-12-18 Other – ABC123.md",
            "2026/2026-12/2026-12-18 Weekly sync – MK2XYZ.md",
        ])
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("2023").path))
    }

    func test_sync_userFiles_areKept() throws {
        let notes = root.appendingPathComponent("my notes.md")
        try "# Mine\n".write(to: notes, atomically: true, encoding: .utf8)
        let readme = root.appendingPathComponent("2026/README.txt")
        try FileManager.default.createDirectory(at: readme.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "keep".write(to: readme, atomically: true, encoding: .utf8)

        try exporter().sync([])

        XCTAssertTrue(FileManager.default.fileExists(atPath: notes.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: readme.path))
    }

    func test_remove_exportedMeeting_deletesFile() throws {
        try exporter().write(try export())

        try exporter().remove(meetingId: meetingId)

        XCTAssertEqual(try markdownFiles(), [])
    }

    // MARK: - Loading from the database

    func test_loadAll_database_returnsOnlyMeetingsWithReadableSummaries() throws {
        let dbQueue = try DatabaseQueue()
        try DatabaseManager.migrate(dbQueue)
        try dbQueue.write { db in
            try meeting().insert(db)
            try meeting(id: "01JFZZZZZZ0000000000NOSUMM").insert(db)
            try meeting(id: "01JFZZZZZZ0000000000BADSUM").insert(db)
            try Summary(
                meetingId: meetingId,
                rawJson: #"{"title": "Weekly sync", "executive_summary": "S", "decisions": [], "action_items": [{"task": "Book room"}]}"#,
                createdAt: 0
            ).insert(db)
            try Summary(meetingId: "01JFZZZZZZ0000000000BADSUM", rawJson: "{}", createdAt: 0).insert(db)
            try MeetingSpeaker(meetingId: meetingId, speakerId: "speaker_1", label: "Alice").insert(db)
            try MeetingAnnotations.setActionItem("Book room", done: true, meetingId: meetingId, db: db)
        }

        let exports = try dbQueue.read { try SummaryExporter.loadAll(db: $0) }

        XCTAssertEqual(exports.map(\.meeting.id), [meetingId])
        XCTAssertEqual(exports.first?.labels, ["speaker_1": "Alice"])
        XCTAssertEqual(exports.first?.completedActionItems, ["Book room"])
    }
}
