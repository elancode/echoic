import AppKit
import ApplicationServices
import os.log

private let logger = Logger(subsystem: "com.echoic.app", category: "ZoomParticipants")

/// Records who is in a Zoom call, who is unmuted, and (in Speaker view) who is talking, by reading Zoom's meeting window
/// through the Accessibility API. Reads only names and mute state; never video or screen content.
/// Needs the Accessibility permission; without it, nothing is recorded.
final class ZoomParticipantObserver {
    static let zoomBundleIdentifier = "us.zoom.xos"
    private static let meetingWindowIdentifier = "zm.meeting.window.main"
    private static let pollIntervalNanoseconds: UInt64 = 1_000_000_000
    /// Upper bound for each accessibility call, so a busy Zoom can't stall polling.
    private static let messagingTimeoutSeconds: Float = 0.5

    private var task: Task<ParticipantTimeline, Never>?

    /// Whether Echoic has the Accessibility permission.
    static var hasPermission: Bool { AXIsProcessTrusted() }

    /// Adds Echoic to Privacy & Security → Accessibility, showing the system prompt the first time.
    static func requestPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    /// Starts polling Zoom. Offsets are measured from `recordingStartedAtMs` (Unix ms).
    /// - Parameter onSelfMuteState: Called after every poll with the user's own Zoom mute state
    ///   (true = unmuted), or nil when Zoom isn't in a meeting.
    func start(recordingStartedAtMs: Int64, onSelfMuteState: (@Sendable (Bool?) -> Void)? = nil) {
        guard task == nil, Self.hasPermission else { return }
        task = Task.detached(priority: .utility) {
            var timeline = ParticipantTimeline()
            while !Task.isCancelled {
                let offsetMs = Int64(Date().timeIntervalSince1970 * 1000) - recordingStartedAtMs
                let snapshot = Self.readSnapshot(offsetMs: offsetMs)
                onSelfMuteState?(snapshot?.selfUnmuted)
                if let snapshot {
                    timeline.append(snapshot)
                }
                try? await Task.sleep(nanoseconds: Self.pollIntervalNanoseconds)
            }
            return timeline
        }
    }

    /// Stops polling and returns what was observed. Empty if Zoom wasn't in a meeting.
    func stop() async -> ParticipantTimeline {
        guard let task else { return ParticipantTimeline() }
        self.task = nil
        task.cancel()
        let timeline = await task.value
        logger.info("Observed \(timeline.remoteParticipantNames.count) Zoom participant(s) in \(timeline.snapshots.count) state(s)")
        return timeline
    }

    /// Reads Zoom's meeting window once. Nil when Zoom isn't running or isn't in a meeting.
    static func readSnapshot(offsetMs: Int64) -> CallParticipantSnapshot? {
        guard let zoom = NSRunningApplication.runningApplications(withBundleIdentifier: zoomBundleIdentifier).first else {
            return nil
        }
        let application = AXUIElementCreateApplication(zoom.processIdentifier)
        AXUIElementSetMessagingTimeout(application, messagingTimeoutSeconds)

        let windows: [AXUIElement] = value(of: kAXWindowsAttribute, in: application) ?? []
        // "Talking: <Name>" appears in Speaker view and in the floating window during screen share.
        let talking = windows.lazy.compactMap { talkingName(in: $0, depth: 0) }.first
        guard let window = windows.first(where: {
            value(of: kAXIdentifierAttribute, in: $0) == meetingWindowIdentifier
        }) else {
            guard let talking else { return nil }
            return CallParticipantSnapshot(
                offsetMs: offsetMs,
                participants: [CallParticipant(name: talking, audio: .unmuted)],
                selfUnmuted: nil,
                isComplete: false,
                activeSpeaker: talking
            )
        }

        var tiles: [ZoomTileParser.Tile] = []
        var selfUnmuted: Bool?
        var isPaged = false
        var isSpeakerView = false
        var participantCount: Int?
        let children: [AXUIElement] = value(of: kAXChildrenAttribute, in: window) ?? []
        for child in children {
            let role: String? = value(of: kAXRoleAttribute, in: child)
            let description: String = value(of: kAXDescriptionAttribute, in: child) ?? ""
            switch role {
            case kAXTabGroupRole:
                if let participant = ZoomTileParser.parse(description) {
                    tiles.append(ZoomTileParser.Tile(participant: participant, area: area(of: child)))
                }
            case kAXButtonRole:
                let identifier: String? = value(of: kAXIdentifierAttribute, in: child)
                if identifier == "audio" {
                    selfUnmuted = ZoomTileParser.selfUnmuted(audioButtonDescription: description)
                } else if identifier == "participant" {
                    participantCount = ZoomTileParser.participantCount(participantsButtonDescription: description)
                } else if ZoomTileParser.isPageControl(description) {
                    isPaged = true
                } else if ZoomTileParser.isSpeakerView(viewOptionsDescription: description) {
                    isSpeakerView = true
                }
            default:
                break
            }
        }

        // Speaker view shows the active speaker twice (large tile and thumbnail).
        var seen = Set<String>()
        let participants = tiles.map(\.participant).filter { seen.insert($0.name).inserted }
        guard !participants.isEmpty else { return nil }
        let everyoneVisible = !isPaged && participants.count >= (participantCount ?? participants.count)
        return CallParticipantSnapshot(
            offsetMs: offsetMs,
            participants: participants,
            selfUnmuted: selfUnmuted,
            isComplete: everyoneVisible,
            activeSpeaker: talking ?? ZoomTileParser.activeSpeaker(in: tiles, isSpeakerView: isSpeakerView)
        )
    }

    /// Finds a "Talking: <Name>" label in a window's subtree.
    private static func talkingName(in element: AXUIElement, depth: Int) -> String? {
        if value(of: kAXRoleAttribute, in: element) == kAXStaticTextRole,
           let text: String = value(of: kAXValueAttribute, in: element),
           let name = ZoomTileParser.talkingName(text) {
            return name
        }
        guard depth < 6 else { return nil }
        let children: [AXUIElement] = value(of: kAXChildrenAttribute, in: element) ?? []
        return children.lazy.compactMap { talkingName(in: $0, depth: depth + 1) }.first
    }

    private static func area(of element: AXUIElement) -> Double {
        var size = CGSize.zero
        guard let sizeValue: AXValue = value(of: kAXSizeAttribute, in: element),
              AXValueGetValue(sizeValue, .cgSize, &size) else { return 0 }
        return Double(size.width * size.height)
    }

    private static func value<T>(of attribute: String, in element: AXUIElement) -> T? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success else { return nil }
        return result as? T
    }
}
