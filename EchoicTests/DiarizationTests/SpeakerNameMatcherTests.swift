import XCTest
@testable import Echoic

final class SpeakerNameMatcherTests: XCTestCase {
    private typealias Segment = DiarizationService.DiarizationSegment

    private let twoTurns = [
        Segment(startMs: 0, endMs: 20_000, speakerId: "speaker_0"),
        Segment(startMs: 20_000, endMs: 40_000, speakerId: "speaker_1"),
    ]

    func test_match_speakersUnmuteOnlyToTalk_namesEachSpeaker() {
        let timeline = makeTimeline(names: ["Ana", "Ben", "Cy"], durationMs: 40_000) { t in t < 20_000 ? ["Ana"] : ["Ben"] }

        XCTAssertEqual(SpeakerNameMatcher.match(timeline: timeline, speakerSegments: twoTurns),
                       ["speaker_0": "Ana", "speaker_1": "Ben"])
    }

    func test_match_twoPeopleNeverMute_leavesSpeakersUnnamed() {
        let timeline = makeTimeline(names: ["Ana", "Ben", "Cy"], durationMs: 40_000) { _ in ["Ana", "Ben"] }

        XCTAssertEqual(SpeakerNameMatcher.match(timeline: timeline, speakerSegments: twoTurns), [:])
    }

    func test_match_onlyUnmutedPersonWithCompleteRoster_namesSpeaker() {
        // Ana never mutes; Ben unmutes only to talk. While speaker_0 talks, only Ana could be heard.
        let timeline = makeTimeline(names: ["Ana", "Ben"], durationMs: 40_000) { t in t < 20_000 ? ["Ana"] : ["Ana", "Ben"] }

        XCTAssertEqual(SpeakerNameMatcher.match(timeline: timeline, speakerSegments: twoTurns),
                       ["speaker_0": "Ana", "speaker_1": "Ben"])
    }

    func test_match_onlyUnmutedPersonWithPagedRoster_needsSpecificity() {
        // Zoom shows one page of tiles, so speaker_0 might be someone off-screen.
        let timeline = makeTimeline(names: ["Ana", "Ben"], durationMs: 40_000, isComplete: false) { t in
            t < 20_000 ? ["Ana"] : ["Ana", "Ben"]
        }

        let names = SpeakerNameMatcher.match(timeline: timeline, speakerSegments: twoTurns)

        XCTAssertNil(names["speaker_0"])
        XCTAssertEqual(names["speaker_1"], "Ben")
    }

    func test_match_candidateMutedForMostOfSpeech_leavesSpeakerUnnamed() {
        let timeline = makeTimeline(names: ["Ana", "Ben"], durationMs: 20_000) { t in t < 5_000 ? ["Ana"] : [] }
        let segments = [Segment(startMs: 0, endMs: 20_000, speakerId: "speaker_0")]

        XCTAssertEqual(SpeakerNameMatcher.match(timeline: timeline, speakerSegments: segments), [:])
    }

    func test_match_tooLittleSpeech_leavesSpeakerUnnamed() {
        let timeline = makeTimeline(names: ["Ana"], durationMs: 10_000) { _ in ["Ana"] }
        let segments = [Segment(startMs: 0, endMs: 1_500, speakerId: "speaker_0")]

        XCTAssertEqual(SpeakerNameMatcher.match(timeline: timeline, speakerSegments: segments), [:])
    }

    func test_match_emptyTimeline_returnsEmpty() {
        XCTAssertEqual(SpeakerNameMatcher.match(timeline: ParticipantTimeline(), speakerSegments: twoTurns), [:])
    }

    func test_match_snapshotGap_isNotTreatedAsUnmuted() {
        var timeline = ParticipantTimeline()
        timeline.append(CallParticipantSnapshot(
            offsetMs: 0, participants: [CallParticipant(name: "Ana", audio: .unmuted)], selfUnmuted: nil, isComplete: true
        ))
        let segments = [Segment(startMs: 0, endMs: 60_000, speakerId: "speaker_0")]

        XCTAssertEqual(SpeakerNameMatcher.match(timeline: timeline, speakerSegments: segments), [:])
    }

    func test_match_localUserUnmutedWithSpeaker_isNeverChosen() {
        let timeline = makeTimeline(names: ["Me", "Ana", "Ben"], durationMs: 40_000, selfUnmuted: { t in t < 20_000 }) { t in
            // Ana also briefly unmutes during Ben's turn, so only "Me" mirrors the local mute button.
            t < 20_000 ? ["Me", "Ana"] : (t < 22_000 ? ["Ana", "Ben"] : ["Ben"])
        }

        XCTAssertEqual(timeline.localUserName, "Me")
        XCTAssertEqual(SpeakerNameMatcher.match(timeline: timeline, speakerSegments: twoTurns),
                       ["speaker_0": "Ana", "speaker_1": "Ben"])
    }

    func test_match_twoClustersSameBestName_namesOnlyOne() {
        // Diarization split Ana into two clusters; a name is used for one speaker at most.
        let timeline = makeTimeline(names: ["Ana", "Ben"], durationMs: 40_000) { _ in ["Ana"] }

        let names = SpeakerNameMatcher.match(timeline: timeline, speakerSegments: twoTurns)

        XCTAssertLessThanOrEqual(names.values.filter { $0 == "Ana" }.count, 1)
    }

    func test_match_speakerViewShowsSpeaker_namesSpeakersEvenWhenEveryoneUnmuted() {
        // Everyone stays unmuted, so mute state can't tell them apart, but Speaker view can.
        let timeline = makeTimeline(
            names: ["Ana", "Ben", "Cy"],
            durationMs: 40_000,
            isComplete: false,
            activeSpeaker: { t in t < 21_000 ? "Ana" : "Ben" } // Zoom switches about a second late
        ) { _ in ["Ana", "Ben", "Cy"] }

        XCTAssertEqual(SpeakerNameMatcher.match(timeline: timeline, speakerSegments: twoTurns),
                       ["speaker_0": "Ana", "speaker_1": "Ben"])
    }

    func test_match_speakerViewSplitBetweenNames_fallsBackToMuteState() {
        // Speaker view flips between Ana and Cy during speaker_0, so it doesn't decide; mute state does.
        let timeline = makeTimeline(
            names: ["Ana", "Ben", "Cy"],
            durationMs: 40_000,
            activeSpeaker: { t in t < 20_000 ? ((t / 1000) % 2 == 0 ? "Ana" : "Cy") : nil }
        ) { t in t < 20_000 ? ["Ana"] : ["Ben"] }

        XCTAssertEqual(SpeakerNameMatcher.match(timeline: timeline, speakerSegments: twoTurns),
                       ["speaker_0": "Ana", "speaker_1": "Ben"])
    }

    func test_match_speakerViewAndMuteStateDisagree_prefersSpeakerView() {
        // Zoom shows Ben speaking during speaker_0 while only Ana is unmuted (e.g. Ana is a room with Ben in it).
        let timeline = makeTimeline(
            names: ["Ana", "Ben"],
            durationMs: 20_000,
            activeSpeaker: { _ in "Ben" }
        ) { _ in ["Ana"] }
        let segments = [Segment(startMs: 0, endMs: 20_000, speakerId: "speaker_0")]

        XCTAssertEqual(SpeakerNameMatcher.match(timeline: timeline, speakerSegments: segments), ["speaker_0": "Ben"])
    }

    func test_match_oneOnOneCallWithRemoteOnlyAudio_namesEveryRemoteSpeakerAfterTheOtherPerson() {
        // Two people; "Me" is identified from the mute button, so Ana is the only remote person.
        // Ana stays unmuted while Me unmutes too, which mute matching alone couldn't separate.
        let timeline = makeTimeline(names: ["Me", "Ana"], durationMs: 40_000, selfUnmuted: { t in t < 10_000 }) { t in
            t < 10_000 ? ["Me", "Ana"] : ["Ana"]
        }

        let names = SpeakerNameMatcher.match(timeline: timeline, speakerSegments: twoTurns, audioHasOnlyRemoteVoices: true)

        XCTAssertEqual(names, ["speaker_0": "Ana", "speaker_1": "Ana"])
    }

    func test_match_oneOnOneCallWithMicInAudio_doesNotNameEveryone() {
        // In microphone recordings the user's own voice is in the audio, so not every speaker is Ana.
        let timeline = makeTimeline(names: ["Me", "Ana"], durationMs: 40_000, selfUnmuted: { t in t < 10_000 }) { t in
            t < 10_000 ? ["Me", "Ana"] : ["Ana"]
        }

        let names = SpeakerNameMatcher.match(timeline: timeline, speakerSegments: twoTurns, audioHasOnlyRemoteVoices: false)

        XCTAssertLessThanOrEqual(names.values.filter { $0 == "Ana" }.count, 1)
    }
}
