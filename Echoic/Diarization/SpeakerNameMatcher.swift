import Foundation

/// Names diarized speakers by matching when they talk against who was unmuted in the call app.
///
/// A remote person can only be heard while unmuted, so a speaker's name must be unmuted for
/// (nearly) all of their speech. People who stay unmuted all meeting fit every speaker, so a
/// name is chosen only when it fits one speaker clearly better than the others.
enum SpeakerNameMatcher {
    /// Minimum observed speech for a speaker before naming them.
    static let minimumObservedSpeechMs: Int64 = 3_000
    /// Minimum share of a speaker's speech that the call app must have been observed for.
    static let minimumObservedShare = 0.5
    /// Share of a speaker's observed speech during which the name must be unmuted.
    static let minimumCoverage = 0.85
    /// How much more a name must fit this speaker than the others' speech.
    static let minimumSpecificity = 0.3
    /// How far ahead of the runner-up the chosen name must be.
    static let minimumMargin = 0.2

    private static let stepMs: Int64 = 250

    /// Returns names keyed by diarization speaker ID. Speakers that can't be named confidently are left out.
    static func match(
        timeline: ParticipantTimeline,
        speakerSegments: [DiarizationService.DiarizationSegment]
    ) -> [String: String] {
        guard !timeline.isEmpty else { return [:] }
        let names = timeline.remoteParticipantNames
        guard !names.isEmpty else { return [:] }

        // Per speaker: total speech, observed speech, and unmuted time per name.
        var speechMs: [String: Int64] = [:]
        var observedMs: [String: Int64] = [:]
        var unmutedMs: [String: [String: Int64]] = [:]
        for segment in speakerSegments where segment.speakerId != TranscriptSegment.localSpeakerId {
            var time = segment.startMs
            while time < segment.endMs {
                let step = min(stepMs, segment.endMs - time)
                speechMs[segment.speakerId, default: 0] += step
                if let snapshot = timeline.snapshot(at: time) {
                    observedMs[segment.speakerId, default: 0] += step
                    for participant in snapshot.participants where participant.audio == .unmuted {
                        unmutedMs[segment.speakerId, default: [:]][participant.name, default: 0] += step
                    }
                }
                time += step
            }
        }

        let speakers = observedMs.keys.filter { speaker in
            let observed = observedMs[speaker] ?? 0
            let total = max(speechMs[speaker] ?? 0, 1)
            return observed >= minimumObservedSpeechMs && Double(observed) / Double(total) >= minimumObservedShare
        }
        let totalObserved = observedMs.values.reduce(0, +)

        struct Choice { let speaker: String; let name: String; let score: Double }
        var choices: [Choice] = []
        for speaker in speakers {
            let observed = Double(observedMs[speaker] ?? 0)
            let otherObserved = Double(totalObserved) - observed

            let candidates: [(name: String, score: Double)] = names.compactMap { name in
                let unmuted = Double(unmutedMs[speaker]?[name] ?? 0)
                let coverage = unmuted / observed
                guard coverage >= minimumCoverage else { return nil }
                let otherUnmuted = speakers.filter { $0 != speaker }
                    .reduce(0.0) { $0 + Double(unmutedMs[$1]?[name] ?? 0) }
                let elsewhere = otherObserved > 0 ? otherUnmuted / otherObserved : 0
                return (name, coverage - elsewhere)
            }
            .sorted { $0.score > $1.score }

            guard let best = candidates.first else { continue }
            let isOnlyPossibleSpeaker = candidates.count == 1 && timeline.isComplete
            let standsOut = best.score >= minimumSpecificity
                && (candidates.count == 1 || best.score - candidates[1].score >= minimumMargin)
            if isOnlyPossibleSpeaker || standsOut {
                choices.append(Choice(speaker: speaker, name: best.name, score: best.score))
            }
        }

        // Strongest matches first; each name goes to one speaker at most.
        var result: [String: String] = [:]
        var usedNames = Set<String>()
        for choice in choices.sorted(by: { ($0.score, $1.speaker) > ($1.score, $0.speaker) })
        where !usedNames.contains(choice.name) {
            result[choice.speaker] = choice.name
            usedNames.insert(choice.name)
        }
        return result
    }
}
