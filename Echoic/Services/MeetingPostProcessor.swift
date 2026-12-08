import Foundation
import GRDB
import os.log

private let logger = Logger(subsystem: "com.echoic.app", category: "MeetingPostProcessor")

/// Runs the work after a meeting ends (diarization, speaker naming, summary) in the background,
/// one meeting at a time, so a new recording can start right away.
actor MeetingPostProcessor {
    struct Job: Sendable {
        let meetingId: String
        /// Names and mute state seen in Zoom during the meeting.
        var callParticipants = ParticipantTimeline()
        /// The local user's mic audio (16 kHz), for finding "You" by voice when the mic
        /// wasn't transcribed as its own track.
        var localVoiceSamples: [Float]?
        /// True when the recorded audio can't contain the local user's voice (system audio).
        var audioHasOnlyRemoteVoices = false
    }

    /// The pieces of work, injectable for tests.
    struct Steps: Sendable {
        /// The meeting's final audio file, or nil if there is none.
        var audioURL: @Sendable (_ meetingId: String) -> URL?
        var diarize: @Sendable (URL) async throws -> [DiarizationService.DiarizationSegment]
        var identifyLocalSpeaker: @Sendable (
            _ micSamples: [Float], _ segments: [DiarizationService.DiarizationSegment], _ audioURL: URL
        ) async throws -> String?
        var summarize: @Sendable (_ meetingId: String, _ participants: [String]) async throws -> Void
        var deleteAudio: @Sendable (_ meetingId: String) -> Void
    }

    private let databaseWriter: any DatabaseWriter
    private let steps: Steps
    /// The most recently queued job; each job waits for the one before it.
    private var tail: Task<Void, Never>?

    init(databaseWriter: any DatabaseWriter, steps: Steps) {
        self.databaseWriter = databaseWriter
        self.steps = steps
    }

    /// The production pipeline: SpeakerKit diarization, voice matching, and Claude summaries.
    static func live(databaseWriter: any DatabaseWriter) -> MeetingPostProcessor {
        let diarizationService = DiarizationService()
        let localSpeakerIdentifier = LocalSpeakerIdentifier()
        return MeetingPostProcessor(databaseWriter: databaseWriter, steps: Steps(
            audioURL: { meetingId in
                guard let url = try? AudioFileManager.finalAudioURL(meetingId: meetingId),
                      FileManager.default.fileExists(atPath: url.path) else { return nil }
                return url
            },
            diarize: { url in try await diarizationService.diarize(audioURL: url) },
            identifyLocalSpeaker: { samples, segments, url in
                try await localSpeakerIdentifier.identify(micSamples: samples, speakerSegments: segments, audioURL: url)
            },
            summarize: { meetingId, participants in
                try await SummarizationService(databaseWriter: databaseWriter)
                    .summarize(meetingId: meetingId, participants: participants)
            },
            deleteAudio: { meetingId in try? AudioFileManager.deleteMeetingFiles(meetingId: meetingId) }
        ))
    }

    /// Queues a meeting and returns once it has been processed.
    func process(_ job: Job) async {
        let previous = tail
        let databaseWriter = databaseWriter
        let steps = steps
        let current = Task.detached(priority: .utility) {
            await previous?.value
            await Self.run(job, steps: steps, databaseWriter: databaseWriter)
        }
        tail = current
        await current.value
    }

    private static func run(_ job: Job, steps: Steps, databaseWriter: any DatabaseWriter) async {
        let meetingId = job.meetingId

        // Diarization and speaker naming (non-fatal — the transcript still works without speakers)
        if let audioURL = steps.audioURL(meetingId) {
            do {
                logger.info("Diarizing \(meetingId, privacy: .public)")
                let speakerSegments = try await steps.diarize(audioURL)
                try SpeakerMerge.merge(meetingId: meetingId, speakerSegments: speakerSegments, databaseWriter: databaseWriter)

                if let samples = job.localVoiceSamples,
                   let matched = try await steps.identifyLocalSpeaker(samples, speakerSegments, audioURL) {
                    try LocalSpeakerIdentifier().relabel(speakerId: matched, meetingId: meetingId, databaseWriter: databaseWriter)
                }

                // Name speakers from who Zoom showed talking or unmuted while they spoke.
                let callNames = SpeakerNameMatcher.match(
                    timeline: job.callParticipants,
                    speakerSegments: speakerSegments,
                    audioHasOnlyRemoteVoices: job.audioHasOnlyRemoteVoices
                )
                if !callNames.isEmpty {
                    try await databaseWriter.write { db in
                        try SpeakerNaming.apply(names: callNames, meetingId: meetingId, db: db)
                    }
                    logger.info("Named \(callNames.count) speaker(s) from Zoom participants")
                }
            } catch {
                logger.error("Diarization failed (non-fatal): \(error.localizedDescription)")
            }
        } else {
            logger.warning("No audio for \(meetingId, privacy: .public); skipping diarization")
        }

        // Summary (non-fatal — the meeting is still saved without one)
        var summarized = false
        do {
            try await steps.summarize(meetingId, job.callParticipants.remoteParticipantNames)
            summarized = true
        } catch {
            logger.error("Summarization failed (non-fatal): \(error.localizedDescription)")
        }

        // Audio is deleted once processed; only the transcript is kept.
        steps.deleteAudio(meetingId)

        let processed = summarized
        do {
            try await databaseWriter.write { db in
                if var meeting = try Meeting.fetchOne(db, key: meetingId) {
                    meeting.audioPath = nil
                    meeting.status = .ready
                    meeting.processed = processed
                    try meeting.update(db)
                }
            }
        } catch {
            logger.error("Failed to mark \(meetingId, privacy: .public) ready: \(error.localizedDescription)")
        }
    }
}
