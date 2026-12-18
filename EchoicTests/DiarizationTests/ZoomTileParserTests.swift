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

    func test_parse_speakerViewMainTile_returnsParticipant() {
        // Speaker view's large tile omits the video state.
        let participant = ZoomTileParser.parse("Kameshwari Mudgala, Computer audio unmuted")
        XCTAssertEqual(participant, CallParticipant(name: "Kameshwari Mudgala", audio: .unmuted))
    }

    func test_isSpeakerView_viewOptionsButton_detectsLayout() {
        XCTAssertTrue(ZoomTileParser.isSpeakerView(viewOptionsDescription: "View options, Speaker"))
        XCTAssertFalse(ZoomTileParser.isSpeakerView(viewOptionsDescription: "View options, Dynamic gallery"))
        XCTAssertFalse(ZoomTileParser.isSpeakerView(viewOptionsDescription: "Leave"))
    }

    func test_participantCount_participantsButton_returnsCount() {
        XCTAssertEqual(ZoomTileParser.participantCount(participantsButtonDescription: "Open participants panel, closed, 29 participants"), 29)
        XCTAssertEqual(ZoomTileParser.participantCount(participantsButtonDescription: "Close participants panel, open, 1 participant"), 1)
        XCTAssertNil(ZoomTileParser.participantCount(participantsButtonDescription: "Participants options"))
    }

    func test_activeSpeaker_speakerViewTiles_returnsLargeTileName() {
        let tiles = [
            ZoomTileParser.Tile(participant: CallParticipant(name: "Kam", audio: .unmuted), area: 931 * 523),
            ZoomTileParser.Tile(participant: CallParticipant(name: "Matt", audio: .muted), area: 160 * 90),
            ZoomTileParser.Tile(participant: CallParticipant(name: "Kam", audio: .unmuted), area: 160 * 90),
        ]
        XCTAssertEqual(ZoomTileParser.activeSpeaker(in: tiles, isSpeakerView: true), "Kam")
    }

    func test_activeSpeaker_galleryOrSimilarSizes_returnsNil() {
        let tiles = [
            ZoomTileParser.Tile(participant: CallParticipant(name: "Ana", audio: .unmuted), area: 336 * 189),
            ZoomTileParser.Tile(participant: CallParticipant(name: "Ben", audio: .muted), area: 222 * 174),
        ]
        XCTAssertNil(ZoomTileParser.activeSpeaker(in: tiles, isSpeakerView: true))
        XCTAssertNil(ZoomTileParser.activeSpeaker(in: [tiles[0]], isSpeakerView: false))
    }

    func test_talkingName_talkingLabel_returnsName() {
        XCTAssertEqual(ZoomTileParser.talkingName("Talking: Ana Ruiz"), "Ana Ruiz")
        XCTAssertNil(ZoomTileParser.talkingName("Talking: "))
        XCTAssertNil(ZoomTileParser.talkingName("Ana Ruiz"))
    }
}
