import XCTest
@testable import Echoic

final class ZoomTileParserTests: XCTestCase {
    func test_parse_unmutedTile_returnsUnmutedParticipant() {
        let participant = ZoomTileParser.parse("Aanchal Budhiraja, Computer audio unmuted, Video on")
        XCTAssertEqual(participant, CallParticipant(name: "Aanchal Budhiraja", audio: .unmuted))
    }

    func test_parse_mutedTileWithReaction_returnsMutedParticipant() {
        let participant = ZoomTileParser.parse("Tarun Khemani, Computer audio muted, Video on, Reaction: Raise hand")
        XCTAssertEqual(participant, CallParticipant(name: "Tarun Khemani", audio: .muted))
    }

    func test_parse_noAudioConnected_returnsDisconnectedParticipant() {
        let participant = ZoomTileParser.parse("Klaidi Gorishti, No audio connected, Video off")
        XCTAssertEqual(participant, CallParticipant(name: "Klaidi Gorishti", audio: .disconnected))
    }

    func test_parse_phoneAudio_returnsUnmutedParticipant() {
        let participant = ZoomTileParser.parse("Sam Lee, Phone audio unmuted, Video off")
        XCTAssertEqual(participant, CallParticipant(name: "Sam Lee", audio: .unmuted))
    }

    func test_parse_nameWithComma_keepsWholeName() {
        let participant = ZoomTileParser.parse("Smith, Jane, Computer audio muted, Video off")
        XCTAssertEqual(participant, CallParticipant(name: "Smith, Jane", audio: .muted))
    }

    func test_parse_nonParticipantText_returnsNil() {
        XCTAssertNil(ZoomTileParser.parse("Next page. Currently on page 1, there are 2 pages in total"))
        XCTAssertNil(ZoomTileParser.parse(""))
    }

    func test_selfUnmuted_audioButtonDescriptions_returnLocalMuteState() {
        XCTAssertEqual(ZoomTileParser.selfUnmuted(audioButtonDescription: "Unmute my audio"), false)
        XCTAssertEqual(ZoomTileParser.selfUnmuted(audioButtonDescription: "Mute my audio"), true)
        XCTAssertNil(ZoomTileParser.selfUnmuted(audioButtonDescription: "Join audio"))
    }

    func test_isPageControl_pageButton_returnsTrue() {
        XCTAssertTrue(ZoomTileParser.isPageControl("Next page. Currently on page 1, there are 2 pages in total"))
        XCTAssertTrue(ZoomTileParser.isPageControl("Previous page. Currently on page 2, there are 2 pages in total"))
        XCTAssertFalse(ZoomTileParser.isPageControl("Leave"))
    }
}
