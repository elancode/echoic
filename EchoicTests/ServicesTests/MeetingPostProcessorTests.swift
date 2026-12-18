import XCTest
import GRDB
@testable import Echoic

final class MeetingPostProcessorTests: XCTestCase {
    private typealias Segment = DiarizationService.DiarizationSegment

    private var dbQueue: DatabaseQueue!
    private var audioURL: URL!

    override func setUp() async throws {
        dbQueue = try DatabaseQueue()
        try DatabaseManager.migrate(dbQueue)
        try await dbQueue.write { db in
            for id in ["m1", "m2"] {
                try Meeting(id: id, title: "Meeting \(id)", startedAt: 0, status: .processing).insert(db)
                var first = TranscriptSegment(meetingId: id, startMs: 0, endMs: 20_000, speakerId: nil, text: "Hi", confidence: 0.9)
                try first.insert(db)
                var second = TranscriptSegment(meetingId: id, startMs: 20_000, endMs: 40_000, speakerId: nil, text: "Hey", confidence: 0.9)
                try second.insert(db)
            }
        }
        audioURL = FileManager.default.temporaryDirectory.appendingPathComponent("post-processor-\(UUID().uuidString).m4a")
        FileManager.default.createFile(atPath: audioURL.path, contents: Data())
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: audioURL)
        dbQueue = nil
    }

    private let twoTurns = [
        Segment(startMs: 0, endMs: 20_000, speakerId: "speaker_0"),
        Segment(startMs: 20_000, endMs: 40_000, speakerId: "speaker_1"),
    ]

    private func steps(
        diarize: @escaping @Sendable (URL) async throws -> [Segment],
        summarize: @escaping @Sendable (String, [String]) async throws -> Void
    ) -> MeetingPostProcessor.Steps {
        let url = audioURL!
        return MeetingPostProcessor.Steps(
            audioURL: { _ in url },
            diarize: diarize,
            identifyLocalSpeaker: { _, _, _ in nil },
            summarize: summarize,
            deleteAudio: { _ in }
        )
    }

    private func meeting(_ id: String) throws -> Meeting? {
        try dbQueue.read { try Meeting.fetchOne($0, key: id) }
    }

    func test_process_summarySucceeds_marksMeetingReadyAndProcessed() async throws {
        let processor = MeetingPostProcessor(
            databaseWriter: dbQueue,
            steps: steps(diarize: { _ in [] }, summarize: { _, _ in })
        )

        await processor.process(.init(meetingId: "m1"))

        XCTAssertEqual(try meeting("m1")?.status, .ready)
        XCTAssertEqual(try meeting("m1")?.processed, true)
    }

    func test_process_summaryFails_marksMeetingReadyButUnprocessed() async throws {
        struct SummaryFailed: Error {}
        let processor = MeetingPostProcessor(
            databaseWriter: dbQueue,
            steps: steps(diarize: { _ in [] }, summarize: { _, _ in throw SummaryFailed() })
        )

        await processor.process(.init(meetingId: "m1"))

        XCTAssertEqual(try meeting("m1")?.status, .ready)
        XCTAssertEqual(try meeting("m1")?.processed, false)
    }

    func test_process_zoomTimeline_namesSpeakersAndPassesParticipantsToSummary() async throws {
        let timeline = makeTimeline(names: ["Ana", "Ben"], durationMs: 40_000) { t in t < 20_000 ? ["Ana"] : ["Ben"] }
        let received = Recorder<[String]>()
        let segments = twoTurns
        let processor = MeetingPostProcessor(
            databaseWriter: dbQueue,
            steps: steps(diarize: { _ in segments }, summarize: { _, participants in await received.append(participants) })
        )

        await processor.process(.init(meetingId: "m1", callParticipants: timeline))

        let labels = try await dbQueue.read { try SpeakerNaming.labels(meetingId: "m1", db: $0) }
        XCTAssertEqual(labels, ["speaker_0": "Ana", "speaker_1": "Ben"])
        let participants = await received.values
        XCTAssertEqual(participants, [["Ana", "Ben"]])
    }

    func test_process_twoMeetings_processesOneAtATimeInOrder() async throws {
        let events = Recorder<String>()
        let processor = MeetingPostProcessor(
            databaseWriter: dbQueue,
            steps: steps(diarize: { _ in [] }, summarize: { meetingId, _ in
                await events.append("start \(meetingId)")
                try await Task.sleep(nanoseconds: 50_000_000)
                await events.append("end \(meetingId)")
            })
        )

        async let first: Void = processor.process(.init(meetingId: "m1"))
        try await Task.sleep(nanoseconds: 10_000_000) // m1 is queued first
        async let second: Void = processor.process(.init(meetingId: "m2"))
        _ = await (first, second)

        let order = await events.values
        XCTAssertEqual(order, ["start m1", "end m1", "start m2", "end m2"])
    }

    func test_process_missingAudio_skipsDiarizationButSummarizes() async throws {
        let diarized = Recorder<URL>()
        let summarized = Recorder<String>()
        let processor = MeetingPostProcessor(
            databaseWriter: dbQueue,
            steps: MeetingPostProcessor.Steps(
                audioURL: { _ in nil },
                diarize: { url in await diarized.append(url); return [] },
                identifyLocalSpeaker: { _, _, _ in nil },
                summarize: { id, _ in await summarized.append(id) },
                deleteAudio: { _ in }
            )
        )

        await processor.process(.init(meetingId: "m1"))

        let diarizedURLs = await diarized.values
        let summarizedIds = await summarized.values
        XCTAssertEqual(diarizedURLs, [])
        XCTAssertEqual(summarizedIds, ["m1"])
    }
}

/// Collects values from concurrent closures.
private actor Recorder<Value> {
    private(set) var values: [Value] = []
    func append(_ value: Value) { values.append(value) }
}
