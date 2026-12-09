import Foundation

/// Parses the accessibility descriptions of Zoom's meeting window
/// (Zoom 7.x, e.g. "Jane Doe, Computer audio unmuted, Video on").
enum ZoomTileParser {
    /// A parsed video tile and its on-screen area in points².
    struct Tile: Equatable {
        let participant: CallParticipant
        let area: Double
    }

    /// In Speaker view the active speaker's tile is at least this many times larger than any other.
    static let activeSpeakerAreaRatio = 4.0

    /// Parses a video tile's description into a participant, or nil if it isn't a participant tile.
    static func parse(_ description: String) -> CallParticipant? {
        let parts = description.components(separatedBy: ", ")
        // The name may itself contain ", ", so find the first audio part after it.
        for index in parts.indices.dropFirst() {
            guard let audio = audioState(parts[index]) else { continue }
            let name = parts[..<index].joined(separator: ", ").trimmingCharacters(in: .whitespaces)
            return name.isEmpty ? nil : CallParticipant(name: name, audio: audio)
        }
        return nil
    }

    /// The local user's mute state from the toolbar mute button's description.
    static func selfUnmuted(audioButtonDescription: String) -> Bool? {
        switch audioButtonDescription {
        case "Mute my audio": return true
        case "Unmute my audio": return false
        default: return nil
        }
    }

    /// Whether a button is the gallery's page control, meaning not every tile is visible.
    static func isPageControl(_ description: String) -> Bool {
        description.hasPrefix("Next page.") || description.hasPrefix("Previous page.")
    }

    /// Whether the "View options" button says the meeting window is in Speaker view.
    static func isSpeakerView(viewOptionsDescription: String) -> Bool {
        viewOptionsDescription.hasPrefix("View options") && viewOptionsDescription.hasSuffix(", Speaker")
    }

    /// Participant count from the toolbar's participants button, e.g. "Open participants panel, closed, 12 participants".
    static func participantCount(participantsButtonDescription: String) -> Int? {
        let words = participantsButtonDescription.split(separator: " ")
        guard words.count >= 2, let last = words.last, last == "participants" || last == "participant" else { return nil }
        return Int(words[words.count - 2])
    }

    /// The speaker shown in Speaker view's large tile; nil outside Speaker view or without one clearly larger tile.
    static func activeSpeaker(in tiles: [Tile], isSpeakerView: Bool) -> String? {
        guard isSpeakerView else { return nil }
        let bySize = tiles.sorted { $0.area > $1.area }
        guard let largest = bySize.first else { return nil }
        guard let runnerUp = bySize.dropFirst().first else { return largest.participant.name }
        return largest.area >= runnerUp.area * activeSpeakerAreaRatio ? largest.participant.name : nil
    }

    /// The name in a "Talking: <Name>" label (Speaker view, floating video window during screen share).
    static func talkingName(_ text: String) -> String? {
        let prefix = "Talking: "
        guard text.hasPrefix(prefix) else { return nil }
        let name = text.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    private static func audioState(_ part: String) -> CallParticipant.Audio? {
        if part == "No audio connected" { return .disconnected }
        if part.hasSuffix(" audio unmuted") { return .unmuted }
        if part.hasSuffix(" audio muted") { return .muted }
        return nil
    }
}
