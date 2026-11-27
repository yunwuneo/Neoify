import Foundation

public struct AIStatusResponse: Codable, Sendable, Equatable {
    public let enabled: Bool
    public let model: String?

    public init(enabled: Bool, model: String? = nil) {
        self.enabled = enabled
        self.model = model
    }
}

public struct AIPlaylistDraftTrack: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(title.lowercased())::\(artistName.lowercased())" }
    public let title: String
    public let artistName: String
    public let albumName: String?
    public let reason: String?

    public init(
        title: String,
        artistName: String,
        albumName: String? = nil,
        reason: String? = nil
    ) {
        self.title = title
        self.artistName = artistName
        self.albumName = albumName
        self.reason = reason
    }
}

public struct AIPlaylistDraft: Codable, Sendable, Equatable {
    public let title: String
    public let description: String
    public let reasoning: String
    public let tags: [String]
    public let usedListeningHistory: Bool
    public let model: String
    public let tracks: [AIPlaylistDraftTrack]

    public init(
        title: String,
        description: String,
        reasoning: String,
        tags: [String],
        usedListeningHistory: Bool,
        model: String,
        tracks: [AIPlaylistDraftTrack]
    ) {
        self.title = title
        self.description = description
        self.reasoning = reasoning
        self.tags = tags
        self.usedListeningHistory = usedListeningHistory
        self.model = model
        self.tracks = tracks
    }
}

public struct MatchedAIPlaylistTrack: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let recommendation: AIPlaylistDraftTrack
    public let matchedTrack: SpotifyTrack?
    public var isSelected: Bool

    public init(
        id: UUID = UUID(),
        recommendation: AIPlaylistDraftTrack,
        matchedTrack: SpotifyTrack?,
        isSelected: Bool? = nil
    ) {
        self.id = id
        self.recommendation = recommendation
        self.matchedTrack = matchedTrack
        self.isSelected = isSelected ?? (matchedTrack != nil)
    }

    public var isMatched: Bool {
        matchedTrack != nil
    }
}

public struct AIRelatedRecommendation: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(title.lowercased())::\(artistName.lowercased())" }
    public let title: String
    public let artistName: String
    public let reason: String

    public init(title: String, artistName: String, reason: String) {
        self.title = title
        self.artistName = artistName
        self.reason = reason
    }
}

public enum AIEntityType: String, Codable, Sendable, Equatable {
    case track
    case album
}

public struct AIEntityInsight: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(spotifyUri)::\(language)" }
    public let spotifyUri: String
    public let entityType: AIEntityType
    public let language: String
    public let title: String
    public let artistName: String
    public let summary: String
    public let background: String
    public let musicalStyle: String
    public let moodTags: [String]
    public let relatedRecommendations: [AIRelatedRecommendation]
    public let model: String
    public let cacheHit: Bool
    public let updatedAt: Date
}
