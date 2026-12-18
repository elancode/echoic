import Combine
import GRDB
import XCTest
@testable import Echoic

@MainActor
final class SummaryExportServiceTests: XCTestCase {
    private var dbQueue: DatabaseQueue!
    private var defaults: UserDefaults!
    private var suiteName: String!
    private var tempRoot: URL!
    private var folder: URL!
    private var cancellables: Set<AnyCancellable> = []
    private let meetingId = "01JFAB3XYZ0000000000MK2XYZ"

    override func setUp() async throws {
        dbQueue = try DatabaseQueue()
        try DatabaseManager.migrate(dbQueue)
        suiteName = "SummaryExportServiceTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("SummaryExportServiceTests-\(UUID().uuidString)", isDirectory: true)
        folder = tempRoot.appendingPathComponent("Summaries", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        cancellables.removeAll()
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: tempRoot)
        dbQueue = nil
    }

    // MARK: - Helpers

    private func service(defaultFolder: URL? = nil) -> SummaryExportService {
        SummaryExportService(
            databaseWriter: dbQueue, defaults: defaults,
            defaultFolderURL: defaultFolder ?? folder, debounce: 0.05
        )
    }

    private func insertMeetingWithSummary(id: String? = nil) throws {
        let id = id ?? meetingId
        try dbQueue.write { db in
            try Meeting(id: id, title: "Weekly sync", startedAt: 1_766_080_800_000, status: .ready).insert(db)
            try Summary(
                meetingId: id,
                rawJson: #"{"title": "Weekly sync", "executive_summary": "S", "decisions": [], "action_items": []}"#,
                createdAt: 0
            ).insert(db)
        }
    }

    private func markdownFileCount() -> Int {
        let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)
        return (enumerator?.allObjects as? [URL] ?? []).filter { $0.pathExtension == "md" }.count
    }

    /// Waits until the service reports `expected`.
    private func waitForStatus(_ expected: SummaryExportService.Status, on service: SummaryExportService) async {
        let reached = expectation(description: "status \(expected)")
        reached.assertForOverFulfill = false
        service.$status
            .filter { $0 == expected }
            .sink { _ in reached.fulfill() }
            .store(in: &cancellables)
        await fulfillment(of: [reached], timeout: 3)
    }

    // MARK: - Tests

    func test_syncNow_disabled_isOffAndWritesNothing() async throws {
        try insertMeetingWithSummary()
        let service = service()

        await service.syncNow()

        XCTAssertEqual(service.status, .off)
        XCTAssertEqual(markdownFileCount(), 0)
    }

    func test_syncNow_enabled_writesFilesAndReportsCount() async throws {
        try insertMeetingWithSummary()
        let service = service()
        service.setFolder(folder)
        service.setEnabled(true)

        await service.syncNow()

        XCTAssertEqual(service.status, .upToDate(fileCount: 1))
        XCTAssertEqual(markdownFileCount(), 1)
    }

    func test_syncNow_folderMissing_reportsMissingWithoutCreatingIt() async throws {
        try insertMeetingWithSummary()
        let missing = tempRoot.appendingPathComponent("Unplugged Drive/Summaries", isDirectory: true)
        let service = service()
        service.setFolder(missing)
        service.setEnabled(true)

        await service.syncNow()

        XCTAssertEqual(service.status, .folderMissing)
        XCTAssertFalse(FileManager.default.fileExists(atPath: missing.path))
    }

    func test_setEnabled_defaultFolderMissing_createsIt() async throws {
        let defaultFolder = tempRoot.appendingPathComponent("Echoic Summaries", isDirectory: true)
        let service = service(defaultFolder: defaultFolder)

        service.setEnabled(true)
        await service.syncNow()

        XCTAssertTrue(FileManager.default.fileExists(atPath: defaultFolder.path))
        XCTAssertEqual(service.status, .upToDate(fileCount: 0))
    }

    func test_folderURL_notSet_isDefaultFolder() {
        XCTAssertEqual(service().folderURL, folder)
    }

    func test_start_summarySaved_syncsAfterChange() async throws {
        let service = service()
        service.setEnabled(true)
        service.start()
        await waitForStatus(.upToDate(fileCount: 0), on: service)

        try insertMeetingWithSummary()

        await waitForStatus(.upToDate(fileCount: 1), on: service)
        XCTAssertEqual(markdownFileCount(), 1)
    }

    func test_start_meetingDeleted_removesItsFile() async throws {
        try insertMeetingWithSummary()
        let service = service()
        service.setEnabled(true)
        service.start()
        await waitForStatus(.upToDate(fileCount: 1), on: service)

        _ = try await dbQueue.write { [meetingId] db in try Meeting.deleteOne(db, key: meetingId) }

        await waitForStatus(.upToDate(fileCount: 0), on: service)
        XCTAssertEqual(markdownFileCount(), 0)
    }
}
