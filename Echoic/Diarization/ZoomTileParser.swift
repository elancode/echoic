import Foundation

/// Parses the accessibility descriptions of Zoom's meeting window
/// (Zoom 7.x, e.g. "Jane Doe, Computer audio unmuted, Video on").
enum ZoomTileParser {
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

    private static func audioState(_ part: String) -> CallParticipant.Audio? {
        if part == "No audio connected" { return .disconnected }
        if part.hasSuffix(" audio unmuted") { return .unmuted }
        if part.hasSuffix(" audio muted") { return .muted }
        return nil
    }
}
