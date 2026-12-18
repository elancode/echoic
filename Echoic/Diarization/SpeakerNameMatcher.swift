import Foundation

/// Names diarized speakers by matching when they talk against who was unmuted in the call app.
///
/// A remote person can only be heard while unmuted, so a speaker's name must be unmuted for
/// (nearly) all of their speech. People who stay unmuted all meeting fit every speaker, so a
/// name is chosen only when it fits one speaker clearly better than the others.
///
/// When Zoom is in Speaker view it shows who is talking, which is stronger evidence and is used first.
enum SpeakerNameMatcher {
    /// Share of a speaker's Speaker-view time that one name must hold to be chosen from it.
    static let minimumActiveSpeakerShare = 0.6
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
    /// - Parameter audioHasOnlyRemoteVoices: True when the diarized audio can't contain the local user
    ///   (system audio, where the user's own voice never plays), so in a 1:1 call every speaker is the other person.
    static func match(
        timeline: ParticipantTimeline,
        speakerSegments: [DiarizationService.DiarizationSegment],
        audioHasOnlyRemoteVoices: Bool = false
    ) -> [String: String] {
        guard !timeline.isEmpty else { return [:] }
        let names = timeline.remoteParticipantNames

        // 1:1 call: the only other person is everyone heard in remote-only audio.
        if audioHasOnlyRemoteVoices, timeline.isComplete, timeline.localUserName != nil,
           names.count == 1, let other = names.first {
            let speakers = Set(speakerSegments.map(\.speakerId)).subtracting([TranscriptSegment.localSpeakerId])
            return Dictionary(uniqueKeysWithValues: speakers.map { ($0, other) })
        }
        guard !names.isEmpty else { return [:] }

        // Per speaker: total speech, observed speech, and unmuted time per name.
        var speechMs: [String: Int64] = [:]
        var observedMs: [String: Int64] = [:]
        var unmutedMs: [String: [String: Int64]] = [:]
        var activeObservedMs: [String: Int64] = [:]
        var activeMs: [String: [String: Int64]] = [:]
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
                    if let active = snapshot.activeSpeaker {
                        activeObservedMs[segment.speakerId, default: 0] += step
                        activeMs[segment.speakerId, default: [:]][active, default: 0] += step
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
        let remoteNames = Set(names)
        for speaker in speakers {
            // Speaker view: who Zoom showed as talking during this speaker's speech.
            let activeObserved = activeObservedMs[speaker] ?? 0
            if activeObserved >= minimumObservedSpeechMs,
               let top = activeMs[speaker]?.filter({ remoteNames.contains($0.key) }).max(by: { $0.value < $1.value }) {
                let share = Double(top.value) / Double(activeObserved)
                if share >= minimumActiveSpeakerShare {
                    // Ranks above any mute-state match.
                    choices.append(Choice(speaker: speaker, name: top.key, score: 1 + share))
                    continue
                }
            }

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
