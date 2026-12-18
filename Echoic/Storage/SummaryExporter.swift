import Foundation
import GRDB

/// Everything needed to render one meeting's summary file.
struct MeetingExport {
    var meeting: Meeting
    var response: SummaryResponse
    /// Speaker display labels keyed by speaker ID.
    var labels: [String: String]
    var completedActionItems: Set<String>
}

/// Mirrors meeting summaries into a folder as Markdown files, so tools like
/// Claude Code can read them. Layout: `YYYY/YYYY-MM/YYYY-MM-DD Title – <id suffix>.md`.
///
/// Files are matched to meetings by the `echoic_id` in their frontmatter, not by
/// path, so renamed meetings move their file. Files without an `echoic_id` belong
/// to the user and are never modified or deleted.
struct SummaryExporter: Sendable {
    let rootURL: URL
    var timeZone: TimeZone = .current

    private static let idSuffixLength = 6
    private static let maxTitleLength = 100

    // MARK: - Public operations

    /// Writes one meeting's file, renaming or replacing any earlier file for it.
    func write(_ item: MeetingExport) throws {
        var index = try existingFiles()
        try write(item, index: &index)
    }

    /// Makes the folder match `items` exactly: writes each one and deletes the
    /// files of meetings that aren't in the list.
    func sync(_ items: [MeetingExport]) throws {
        var index = try existingFiles()
        for item in items {
            try write(item, index: &index)
        }
        let keep = Set(items.map(\.meeting.id))
        for (meetingId, urls) in index where !keep.contains(meetingId) {
            try urls.forEach(delete)
        }
    }

    /// Deletes a meeting's file, if it has one.
    func remove(meetingId: String) throws {
        let index = try existingFiles()
        try index[meetingId, default: []].forEach(delete)
    }

    // MARK: - Rendering

    /// The file's path relative to the export folder.
    static func relativePath(for meeting: Meeting, timeZone: TimeZone, useFullId: Bool = false) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(meeting.startedAt) / 1000)
        let day = formatted(date, "yyyy-MM-dd", timeZone: timeZone)
        let folder = formatted(date, "yyyy", timeZone: timeZone) + "/" + formatted(date, "yyyy-MM", timeZone: timeZone)
        let id = useFullId ? meeting.id : String(meeting.id.suffix(idSuffixLength))
        return "\(folder)/\(day) \(fileSafeTitle(meeting.title)) – \(id).md"
    }

    /// YAML frontmatter followed by the summary Markdown.
    static func document(for item: MeetingExport, timeZone: TimeZone) -> String {
        let meeting = item.meeting
        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.timeZone = timeZone
        let date = Date(timeIntervalSince1970: TimeInterval(meeting.startedAt) / 1000)

        var lines = [
            "---",
            "echoic_id: \(meeting.id)",
            "title: \(yamlString(meeting.title))",
            "date: \(isoFormatter.string(from: date))",
        ]
        if let durationMs = meeting.durationMs {
            lines.append("duration_min: \((durationMs + 30_000) / 60_000)")
        }
        if let type = item.response.meetingType {
            lines.append("meeting_type: \(yamlString(type))")
        }
        let speakers = Set(item.labels.values).sorted()
        if !speakers.isEmpty {
            lines.append("speakers: [" + speakers.map(yamlString).joined(separator: ", ") + "]")
        }
        lines.append("---")

        let body = SummaryMarkdown.render(
            item.response, title: meeting.title, labels: item.labels,
            completedActionItems: item.completedActionItems
        )
        return lines.joined(separator: "\n") + "\n\n" + body
    }

    /// The meeting ID in a document's frontmatter, or nil if it isn't an Echoic export.
    static func echoicId(in document: String) -> String? {
        let lines = document.split(separator: "\n", omittingEmptySubsequences: false)
        guard lines.first == "---" else { return nil }
        for line in lines.dropFirst() {
            if line == "---" { return nil }
            if line.hasPrefix("echoic_id: ") {
                let id = line.dropFirst("echoic_id: ".count).trimmingCharacters(in: .whitespaces)
                return id.isEmpty ? nil : id
            }
        }
        return nil
    }

    // MARK: - Loading

    /// Every meeting with a readable summary, oldest first.
    static func loadAll(db: Database) throws -> [MeetingExport] {
        let meetings = try Meeting.order(Meeting.Columns.startedAt).fetchAll(db)
        return try meetings.compactMap { try load(meeting: $0, db: db) }
    }

    /// One meeting's export, or nil if it has no readable summary.
    static func load(meetingId: String, db: Database) throws -> MeetingExport? {
        guard let meeting = try Meeting.fetchOne(db, key: meetingId) else { return nil }
        return try load(meeting: meeting, db: db)
    }

    private static func load(meeting: Meeting, db: Database) throws -> MeetingExport? {
        guard let summary = try Summary.fetchOne(db, key: meeting.id),
              let response = try? JSONDecoder().decode(SummaryResponse.self, from: Data(summary.rawJson.utf8)) else {
            return nil
        }
        return MeetingExport(
            meeting: meeting,
            response: response,
            labels: try SpeakerNaming.labels(meetingId: meeting.id, db: db),
            completedActionItems: try MeetingAnnotations.completedActionItems(meetingId: meeting.id, db: db)
        )
    }

    // MARK: - Files

    private func write(_ item: MeetingExport, index: inout [String: [URL]]) throws {
        let meetingId = item.meeting.id
        let document = Self.document(for: item, timeZone: timeZone)
        let existing = index[meetingId, default: []]

        var target = url(for: Self.relativePath(for: item.meeting, timeZone: timeZone))
        if isTakenByAnotherFile(target, meetingId: meetingId) {
            target = url(for: Self.relativePath(for: item.meeting, timeZone: timeZone, useFullId: true))
        }

        let current = try? String(contentsOf: target, encoding: .utf8)
        if current != document {
            try FileManager.default.createDirectory(
                at: target.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            // Atomic: sync clients never see a half-written file.
            try Data(document.utf8).write(to: target, options: .atomic)
        }

        for old in existing where !Self.isSameFile(old, target) {
            try delete(old)
        }
        index[meetingId] = [target]
    }

    /// True if a file other than this meeting's export already sits at `url`.
    private func isTakenByAnotherFile(_ url: URL, meetingId: String) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        let content = try? String(contentsOf: url, encoding: .utf8)
        return content.flatMap(Self.echoicId) != meetingId
    }

    /// Echoic's files in the folder, keyed by meeting ID.
    private func existingFiles() throws -> [String: [URL]] {
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        guard let enumerator = FileManager.default.enumerator(
            at: rootURL, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        ) else { return [:] }

        var index: [String: [URL]] = [:]
        for case let url as URL in enumerator where url.pathExtension == "md" {
            guard let content = try? String(contentsOf: url, encoding: .utf8),
                  let meetingId = Self.echoicId(in: content) else { continue }
            index[meetingId, default: []].append(url)
        }
        return index
    }

    /// Deletes a file, then any folders it leaves empty (up to the export folder).
    private func delete(_ url: URL) throws {
        try FileManager.default.removeItem(at: url)

        let root = rootURL.resolvingSymlinksInPath().path
        var folder = url.deletingLastPathComponent()
        while folder.resolvingSymlinksInPath().path.hasPrefix(root + "/") {
            let contents = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            guard contents.allSatisfy({ $0 == ".DS_Store" }) else { break }
            try FileManager.default.removeItem(at: folder)
            folder = folder.deletingLastPathComponent()
        }
    }

    private func url(for relativePath: String) -> URL {
        rootURL.appendingPathComponent(relativePath, isDirectory: false)
    }

    private static func isSameFile(_ lhs: URL, _ rhs: URL) -> Bool {
        lhs.resolvingSymlinksInPath().path == rhs.resolvingSymlinksInPath().path
    }

    // MARK: - Formatting helpers

    private static func formatted(_ date: Date, _ format: String, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        return formatter.string(from: date)
    }

    /// A title safe to use in a file name: no path separators or shell-hostile
    /// characters, one line, no leading dot, bounded length.
    static func fileSafeTitle(_ title: String) -> String {
        let unsafe = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        var cleaned = title.components(separatedBy: unsafe).joined(separator: "-")
        cleaned = cleaned.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        while cleaned.hasPrefix(".") { cleaned.removeFirst() }
        cleaned = String(cleaned.prefix(maxTitleLength)).trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? "Meeting" : cleaned
    }

    /// A double-quoted YAML scalar.
    private static func yamlString(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "")
        return "\"\(escaped)\""
    }
}
