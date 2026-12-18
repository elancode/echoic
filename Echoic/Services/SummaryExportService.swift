import Foundation
import GRDB
import os.log

private let exportLogger = Logger(subsystem: "com.echoic.app", category: "SummaryExport")

/// Keeps the summaries folder (Settings > General) in sync with the database:
/// one Markdown file per summarized meeting, updated when a summary, title,
/// speaker name or action item changes, and deleted with the meeting.
@MainActor
final class SummaryExportService: ObservableObject {
    static let enabledKey = "summaryExportEnabled"
    static let folderPathKey = "summaryExportFolderPath"

    /// The app-wide instance, created at launch once the database is open.
    private(set) static var shared: SummaryExportService?

    nonisolated static var standardFolderURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Documents", isDirectory: true)
            .appendingPathComponent("Echoic Summaries", isDirectory: true)
    }

    enum Status: Equatable {
        case off
        case upToDate(fileCount: Int)
        /// The folder doesn't exist (e.g. an unplugged drive). Export waits instead
        /// of recreating it somewhere unexpected.
        case folderMissing
        case failed(String)
    }

    @Published private(set) var status: Status = .off

    private let databaseWriter: any DatabaseWriter
    private let defaults: UserDefaults
    private let defaultFolderURL: URL
    private let debounceNanoseconds: UInt64
    private var observation: AnyDatabaseCancellable?
    private var pendingSync: Task<Void, Never>?
    private var runningSync: Task<Void, Never>?

    init(
        databaseWriter: any DatabaseWriter,
        defaults: UserDefaults = .standard,
        defaultFolderURL: URL = SummaryExportService.standardFolderURL,
        debounce: TimeInterval = 2
    ) {
        self.databaseWriter = databaseWriter
        self.defaults = defaults
        self.defaultFolderURL = defaultFolderURL
        self.debounceNanoseconds = UInt64(max(0, debounce) * 1_000_000_000)
    }

    /// Creates the shared instance and starts watching for changes.
    static func startShared(databaseWriter: any DatabaseWriter) {
        let service = SummaryExportService(databaseWriter: databaseWriter)
        shared = service
        service.start()
    }

    // MARK: - Settings

    var isEnabled: Bool { defaults.bool(forKey: Self.enabledKey) }

    var folderURL: URL {
        guard let path = defaults.string(forKey: Self.folderPathKey), !path.isEmpty else { return defaultFolderURL }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    func setEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: Self.enabledKey)
        // Only the default folder is created for the user; a chosen folder that's
        // gone is reported instead (see `Status.folderMissing`).
        if enabled, folderURL.standardizedFileURL == defaultFolderURL.standardizedFileURL {
            do {
                try FileManager.default.createDirectory(at: defaultFolderURL, withIntermediateDirectories: true)
            } catch {
                exportLogger.error("Couldn't create summaries folder: \(error.localizedDescription)")
            }
        }
        scheduleSync(immediately: true)
    }

    func setFolder(_ url: URL) {
        defaults.set(url.standardizedFileURL.path, forKey: Self.folderPathKey)
        scheduleSync(immediately: true)
    }

    // MARK: - Syncing

    /// Watches the tables a summary file is built from and syncs shortly after
    /// they change. Also syncs once right away.
    func start() {
        observation = DatabaseRegionObservation(tracking:
            Table(Meeting.databaseTableName),
            Table(Summary.databaseTableName),
            Table(MeetingSpeaker.databaseTableName),
            Table("actionItemStatus")
        )
        .start(
            in: databaseWriter,
            onError: { error in exportLogger.error("Change observation failed: \(error.localizedDescription)") },
            onChange: { [weak self] _ in
                Task { @MainActor in self?.scheduleSync() }
            }
        )
        scheduleSync(immediately: true)
    }

    /// Syncs after changes have settled, so a burst of writes (e.g. speaker
    /// naming right after a summary) produces one sync.
    func scheduleSync(immediately: Bool = false) {
        pendingSync?.cancel()
        let delay = immediately ? 0 : debounceNanoseconds
        pendingSync = Task { [weak self] in
            if delay > 0 { try? await Task.sleep(nanoseconds: delay) }
            guard !Task.isCancelled else { return }
            await self?.syncNow()
        }
    }

    /// Runs one sync, after any sync already in progress.
    func syncNow() async {
        let previous = runningSync
        let current = Task { [weak self] in
            await previous?.value
            await self?.performSync()
        }
        runningSync = current
        await current.value
    }

    private func performSync() async {
        guard isEnabled else {
            status = .off
            return
        }
        let folder = folderURL
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            exportLogger.warning("Summaries folder not found; export paused")
            status = .folderMissing
            return
        }

        let writer = databaseWriter
        do {
            let count = try await Task.detached(priority: .utility) {
                let items = try writer.read { try SummaryExporter.loadAll(db: $0) }
                try SummaryExporter(rootURL: folder).sync(items)
                return items.count
            }.value
            status = .upToDate(fileCount: count)
        } catch {
            exportLogger.error("Summary export failed: \(error.localizedDescription)")
            status = .failed(error.localizedDescription)
        }
    }
}
