import XCTest
@testable import Echoic

final class ParticipantTimelineTests: XCTestCase {
    func test_localUserName_tileMirrorsMuteButton_returnsThatName() {
        let timeline = makeTimeline(names: ["Me", "Ana"], durationMs: 10_000, selfUnmuted: { t in t < 5_000 }) { t in
            t < 5_000 ? ["Me", "Ana"] : ["Ana"]
        }
        XCTAssertEqual(timeline.localUserName, "Me")
    }

    func test_localUserName_muteNeverToggled_returnsNil() {
        // Every always-muted tile matches the local mute button equally.
        let timeline = makeTimeline(names: ["Me", "Cy", "Ana"], durationMs: 10_000, selfUnmuted: { _ in false }) { _ in ["Ana"] }
        XCTAssertNil(timeline.localUserName)
    }

    func test_remoteParticipantNames_multipleSnapshots_orderedByFirstAppearanceWithoutLocalUser() {
        var timeline = makeTimeline(names: ["Me", "Ana"], durationMs: 4_000, selfUnmuted: { t in t < 2_000 }) { t in
            t < 2_000 ? ["Me"] : []
        }
        timeline.append(CallParticipantSnapshot(
            offsetMs: 4_000,
            participants: [CallParticipant(name: "Ana", audio: .muted), CallParticipant(name: "Zed", audio: .muted)],
            selfUnmuted: false,
            isComplete: true
        ))

        XCTAssertEqual(timeline.remoteParticipantNames, ["Ana", "Zed"])
    }

    func test_state_withinSnapshotSpacing_usesLatestSnapshot() {
        let timeline = makeTimeline(names: ["Ana"], durationMs: 4_000) { t in t < 2_000 ? ["Ana"] : [] }
        XCTAssertEqual(timeline.state(of: "Ana", at: 1_500), true)
        XCTAssertEqual(timeline.state(of: "Ana", at: 2_500), false)
    }

    func test_state_longGapOrBeforeFirstSnapshot_returnsNil() {
        var timeline = ParticipantTimeline()
        timeline.append(CallParticipantSnapshot(
            offsetMs: 1_000, participants: [CallParticipant(name: "Ana", audio: .unmuted)], selfUnmuted: nil, isComplete: true
        ))
        XCTAssertNil(timeline.state(of: "Ana", at: 500))
        XCTAssertNil(timeline.state(of: "Ana", at: 30_000))
    }

    func test_append_differentActiveSpeaker_keepsSeparateSnapshots() {
        var timeline = ParticipantTimeline()
        let people = [CallParticipant(name: "Ana", audio: .unmuted), CallParticipant(name: "Ben", audio: .unmuted)]
        timeline.append(CallParticipantSnapshot(offsetMs: 0, participants: people, selfUnmuted: nil, isComplete: true, activeSpeaker: "Ana"))
        timeline.append(CallParticipantSnapshot(offsetMs: 1_000, participants: people, selfUnmuted: nil, isComplete: true, activeSpeaker: "Ben"))

        XCTAssertEqual(timeline.snapshots.count, 2)
        XCTAssertEqual(timeline.snapshot(at: 500)?.activeSpeaker, "Ana")
        XCTAssertEqual(timeline.snapshot(at: 1_500)?.activeSpeaker, "Ben")
    }
}
