@testable import Echoic

/// Builds a timeline sampled every second over `0..<durationMs`; `unmuted(t)` says who is unmuted at `t`.
func makeTimeline(
    names: [String],
    durationMs: Int64,
    isComplete: Bool = true,
    selfUnmuted: ((Int64) -> Bool?)? = nil,
    activeSpeaker: ((Int64) -> String?)? = nil,
    unmuted: (Int64) -> Set<String>
) -> ParticipantTimeline {
    var timeline = ParticipantTimeline()
    for offset in stride(from: Int64(0), to: durationMs, by: 1000) {
        let open = unmuted(offset)
        timeline.append(CallParticipantSnapshot(
            offsetMs: offset,
            participants: names.map { CallParticipant(name: $0, audio: open.contains($0) ? .unmuted : .muted) },
            selfUnmuted: selfUnmuted?(offset),
            isComplete: isComplete,
            activeSpeaker: activeSpeaker?(offset)
        ))
    }
    return timeline
}
