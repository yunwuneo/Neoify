import Foundation

public protocol SyncServicing: Sendable {
    func pullState(sinceVersion: Int?, since: Date?) async throws -> SyncPullResponse
    func updateState(
        baseVersion: Int?,
        preferences: SyncPreferencesPayload?,
        deviceAliases: [String: String]?,
        playlistGroups: [PlaylistGroupItem]?,
        pinnedPlaylistIds: [String]?
    ) async throws -> CloudSyncState
    func listNotes(trackURI: String?) async throws -> [TrackNoteItem]
    func upsertNote(
        trackURI: String,
        trackName: String?,
        artistName: String?,
        note: String,
        bookmarks: [TrackBookmarkItem]
    ) async throws -> TrackNoteItem
    func deleteNote(trackURI: String) async throws
}

public final class BackendSyncService: SyncServicing, Sendable {
    private let apiClient: any BackendAPIClientProtocol

    public init(apiClient: any BackendAPIClientProtocol) {
        self.apiClient = apiClient
    }

    public func pullState(sinceVersion: Int? = nil, since: Date? = nil) async throws -> SyncPullResponse {
        var queryItems: [URLQueryItem] = []
        if let sinceVersion {
            queryItems.append(URLQueryItem(name: "sinceVersion", value: String(sinceVersion)))
        }
        if let since {
            let formatter = ISO8601DateFormatter()
            queryItems.append(URLQueryItem(name: "since", value: formatter.string(from: since)))
        }
        return try await apiClient.send(
            path: "/v1/sync/state",
            method: .get,
            queryItems: queryItems,
            body: nil,
            requiresAuth: true
        )
    }

    public func updateState(
        baseVersion: Int? = nil,
        preferences: SyncPreferencesPayload? = nil,
        deviceAliases: [String: String]? = nil,
        playlistGroups: [PlaylistGroupItem]? = nil,
        pinnedPlaylistIds: [String]? = nil
    ) async throws -> CloudSyncState {
        struct UpdatePayload: Encodable {
            let baseVersion: Int?
            let preferences: SyncPreferencesPayload?
            let deviceAliases: [String: String]?
            let playlistGroups: [PlaylistGroupItem]?
            let pinnedPlaylistIds: [String]?
        }
        struct ResponseEnvelope: Decodable, Sendable {
            let state: CloudSyncState
        }

        let body = try BackendJSONCoding.makeEncoder().encode(
            UpdatePayload(
                baseVersion: baseVersion,
                preferences: preferences,
                deviceAliases: deviceAliases,
                playlistGroups: playlistGroups,
                pinnedPlaylistIds: pinnedPlaylistIds
            )
        )
        let response: ResponseEnvelope = try await apiClient.send(
            path: "/v1/sync/state",
            method: .put,
            queryItems: [],
            body: body,
            requiresAuth: true
        )
        return response.state
    }

    public func listNotes(trackURI: String? = nil) async throws -> [TrackNoteItem] {
        struct NotesEnvelope: Decodable, Sendable {
            let notes: [TrackNoteItem]
        }
        let query = trackURI.map { [URLQueryItem(name: "trackUri", value: $0)] } ?? []
        let response: NotesEnvelope = try await apiClient.send(
            path: "/v1/sync/notes",
            method: .get,
            queryItems: query,
            body: nil,
            requiresAuth: true
        )
        return response.notes
    }

    public func upsertNote(
        trackURI: String,
        trackName: String?,
        artistName: String?,
        note: String,
        bookmarks: [TrackBookmarkItem]
    ) async throws -> TrackNoteItem {
        struct UpsertPayload: Encodable {
            let trackUri: String
            let trackName: String?
            let artistName: String?
            let note: String
            let bookmarks: [TrackBookmarkItem]
        }
        struct NoteEnvelope: Decodable, Sendable {
            let note: TrackNoteItem
        }

        let body = try BackendJSONCoding.makeEncoder().encode(
            UpsertPayload(
                trackUri: trackURI,
                trackName: trackName,
                artistName: artistName,
                note: note,
                bookmarks: bookmarks
            )
        )
        let response: NoteEnvelope = try await apiClient.send(
            path: "/v1/sync/notes",
            method: .put,
            queryItems: [],
            body: body,
            requiresAuth: true
        )
        return response.note
    }

    public func deleteNote(trackURI: String) async throws {
        try await apiClient.sendVoid(
            path: "/v1/sync/notes",
            method: .delete,
            queryItems: [URLQueryItem(name: "trackUri", value: trackURI)],
            body: nil,
            requiresAuth: true
        )
    }
}
