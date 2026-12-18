import Foundation

/// A person shown in the call app's window, with their audio state.
struct CallParticipant: Equatable, Sendable {
    enum Audio: Equatable, Sendable {
        case unmuted, muted, disconnected
    }

    let name: String
    let audio: Audio
}

/// What the call app showed at one moment, relative to the start of the recording.
struct CallParticipantSnapshot: Equatable, Sendable {
    let offsetMs: Int64
    let participants: [CallParticipant]
    /// The local user's own mute state (from the call app's mute button), if known.
    let selfUnmuted: Bool?
    /// False when some participants were not visible (paged gallery, Speaker view thumbnails).
    let isComplete: Bool
    /// Who the call app showed as currently speaking (Zoom's Speaker view), if anyone.
    let activeSpeaker: String?
    /// Last time this exact state was observed. Identical consecutive snapshots are merged.
    var lastSeenMs: Int64

    init(
        offsetMs: Int64,
        participants: [CallParticipant],
        selfUnmuted: Bool?,
        isComplete: Bool,
        activeSpeaker: String? = nil
    ) {
        self.offsetMs = offsetMs
        self.participants = participants
        self.selfUnmuted = selfUnmuted
        self.isComplete = isComplete
        self.activeSpeaker = activeSpeaker
        self.lastSeenMs = offsetMs
    }

    fileprivate func hasSameState(as other: CallParticipantSnapshot) -> Bool {
        participants == other.participants && selfUnmuted == other.selfUnmuted
            && isComplete == other.isComplete && activeSpeaker == other.activeSpeaker
    }
}

/// Who was unmuted when, as observed in the call app during a recording.
struct ParticipantTimeline: Sendable {
    /// A snapshot's state is trusted for this long after it was last observed.
    static let maximumGapMs: Int64 = 3_000

    private(set) var snapshots: [CallParticipantSnapshot] = []

    var isEmpty: Bool { snapshots.isEmpty }

    /// True when every snapshot showed all participants.
    var isComplete: Bool { snapshots.allSatisfy(\.isComplete) }

    /// Adds a snapshot. Snapshots must be appended in time order.
    mutating func append(_ snapshot: CallParticipantSnapshot) {
        if let last = snapshots.last, last.hasSameState(as: snapshot),
           snapshot.offsetMs - last.lastSeenMs <= Self.maximumGapMs {
            snapshots[snapshots.count - 1].lastSeenMs = snapshot.offsetMs
        } else {
            snapshots.append(snapshot)
        }
    }

    /// The snapshot in effect at `offsetMs`, or nil if nothing was observed recently enough.
    func snapshot(at offsetMs: Int64) -> CallParticipantSnapshot? {
        var low = 0
        var high = snapshots.count
        while low < high {
            let mid = (low + high) / 2
            if snapshots[mid].offsetMs <= offsetMs { low = mid + 1 } else { high = mid }
        }
        guard low > 0 else { return nil }
        let candidate = snapshots[low - 1]
        return offsetMs - candidate.lastSeenMs <= Self.maximumGapMs ? candidate : nil
    }

    /// Whether `name` was unmuted at `offsetMs`; nil when unknown.
    func state(of name: String, at offsetMs: Int64) -> Bool? {
        guard let participant = snapshot(at: offsetMs)?.participants.first(where: { $0.name == name }) else { return nil }
        return participant.audio == .unmuted
    }

    /// The local user's tile: the only one whose mute state always mirrors the local mute button,
    /// across at least one mute and one unmute. Nil when that can't be told.
    var localUserName: String? {
        var mirrors: [String: Bool] = [:]
        var statesSeen: [String: Set<Bool>] = [:]
        for snapshot in snapshots {
            guard let selfUnmuted = snapshot.selfUnmuted else { continue }
            for participant in snapshot.participants {
                let agrees = (participant.audio == .unmuted) == selfUnmuted
                mirrors[participant.name] = (mirrors[participant.name] ?? true) && agrees
                statesSeen[participant.name, default: []].insert(selfUnmuted)
            }
        }
        let matches = mirrors.filter { $0.value && statesSeen[$0.key]?.count == 2 }.map(\.key)
        return matches.count == 1 ? matches.first : nil
    }

    /// Everyone seen in the call except the local user, in order of first appearance.
    var remoteParticipantNames: [String] {
        let localName = localUserName
        var seen = Set<String>()
        var names: [String] = []
        for participant in snapshots.flatMap(\.participants) where participant.name != localName {
            if seen.insert(participant.name).inserted { names.append(participant.name) }
        }
        return names
    }
}
