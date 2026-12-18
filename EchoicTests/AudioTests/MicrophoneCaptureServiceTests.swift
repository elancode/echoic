import AVFoundation
import XCTest
@testable import Echoic

final class MicrophoneCaptureServiceTests: XCTestCase {
    private func format(_ sampleRate: Double, channels: AVAudioChannelCount = 1) throws -> AVAudioFormat {
        try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: channels))
    }

    func test_tapFormat_matchingHardware_returnsFormat() throws {
        let hardware = try format(48_000)

        let tap = MicrophoneCaptureService.tapFormat(hardware: hardware, output: try format(48_000))

        XCTAssertEqual(tap?.sampleRate, 48_000)
        XCTAssertEqual(tap?.channelCount, 1)
    }

    /// A Bluetooth headset switching to call mode drops the hardware to 24 kHz
    /// while the engine's cached output format still says 48 kHz. Installing a
    /// tap with the stale format raises an Objective-C exception, which Swift
    /// can't catch — so this mismatch must be rejected before `installTap`.
    func test_tapFormat_staleOutputSampleRate_returnsNil() throws {
        let tap = MicrophoneCaptureService.tapFormat(hardware: try format(24_000), output: try format(48_000))

        XCTAssertNil(tap)
    }

    func test_tapFormat_channelMismatch_returnsNil() throws {
        let tap = MicrophoneCaptureService.tapFormat(hardware: try format(48_000, channels: 2), output: try format(48_000))

        XCTAssertNil(tap)
    }

    func test_tapFormat_noHardwareInput_returnsNil() throws {
        let empty = AVAudioFormat()

        XCTAssertNil(MicrophoneCaptureService.tapFormat(hardware: empty, output: empty))
    }

    func test_transcriptionSamples_muted_returnsSilenceOfSameLength() {
        let samples: [Float] = [0.2, -0.3, 0.5]
        XCTAssertEqual(MicrophoneCaptureService.transcriptionSamples(samples, isMuted: true), [0, 0, 0])
    }

    func test_transcriptionSamples_unmuted_returnsSamples() {
        let samples: [Float] = [0.2, -0.3, 0.5]
        XCTAssertEqual(MicrophoneCaptureService.transcriptionSamples(samples, isMuted: false), samples)
    }

    func test_isMuted_setAndRead_returnsLatestValue() {
        let service = MicrophoneCaptureService()
        XCTAssertFalse(service.isMuted)
        service.isMuted = true
        XCTAssertTrue(service.isMuted)
    }

    func test_shouldSilenceMic_zoomMuteStates_silencesOnlyWhenMuted() {
        XCTAssertTrue(MicrophoneCaptureService.shouldSilence(zoomSelfUnmuted: false))
        XCTAssertFalse(MicrophoneCaptureService.shouldSilence(zoomSelfUnmuted: true))
        XCTAssertFalse(MicrophoneCaptureService.shouldSilence(zoomSelfUnmuted: nil), "No Zoom meeting: keep transcribing")
    }
}
