import AppKit
import ApplicationServices
import os.log

private let logger = Logger(subsystem: "com.echoic.app", category: "ZoomParticipants")

/// Records who is in a Zoom call and who is unmuted, by reading Zoom's meeting window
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
    func start(recordingStartedAtMs: Int64) {
        guard task == nil, Self.hasPermission else { return }
        task = Task.detached(priority: .utility) {
            var timeline = ParticipantTimeline()
            while !Task.isCancelled {
                let offsetMs = Int64(Date().timeIntervalSince1970 * 1000) - recordingStartedAtMs
                if let snapshot = Self.readSnapshot(offsetMs: offsetMs) {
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
        guard let window = windows.first(where: {
            value(of: kAXIdentifierAttribute, in: $0) == meetingWindowIdentifier
        }) else { return nil }

        var participants: [CallParticipant] = []
        var selfUnmuted: Bool?
        var isPaged = false
        let children: [AXUIElement] = value(of: kAXChildrenAttribute, in: window) ?? []
        for child in children {
            let role: String? = value(of: kAXRoleAttribute, in: child)
            let description: String = value(of: kAXDescriptionAttribute, in: child) ?? ""
            switch role {
            case kAXTabGroupRole:
                if let participant = ZoomTileParser.parse(description) { participants.append(participant) }
            case kAXButtonRole:
                if value(of: kAXIdentifierAttribute, in: child) == "audio" {
                    selfUnmuted = ZoomTileParser.selfUnmuted(audioButtonDescription: description)
                } else if ZoomTileParser.isPageControl(description) {
                    isPaged = true
                }
            default:
                break
            }
        }

        guard !participants.isEmpty else { return nil }
        return CallParticipantSnapshot(
            offsetMs: offsetMs,
            participants: participants,
            selfUnmuted: selfUnmuted,
            isComplete: !isPaged
        )
    }

    private static func value<T>(of attribute: String, in element: AXUIElement) -> T? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success else { return nil }
        return result as? T
    }
}
