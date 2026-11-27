import Foundation
import Observation

@MainActor
@Observable
public final class PlaylistSnapshotStore {
    public private(set) var overviews: [PlaylistSnapshotOverview] = []
    public private(set) var snapshotsByPlaylistID: [String: [PlaylistSnapshotSummary]] = [:]
    public private(set) var currentDiff: PlaylistSnapshotDiff?
    public private(set) var isLoadingOverviews = false
    public private(set) var isLoadingHistory = false
    public private(set) var isCreatingSnapshot = false
    public private(set) var isLoadingDiff = false
    public private(set) var isExporting = false
    public private(set) var errorMessage: String?

    private let snapshotService: any PlaylistSnapshotServicing
    private let playlistService: any PlaylistServicing
    private let isBackendSignedIn: @MainActor () -> Bool

    public init(
        snapshotService: any PlaylistSnapshotServicing,
        playlistService: any PlaylistServicing,
        isBackendSignedIn: @escaping @MainActor () -> Bool
    ) {
        self.snapshotService = snapshotService
        self.playlistService = playlistService
        self.isBackendSignedIn = isBackendSignedIn
    }

    public func snapshots(for playlistID: String) -> [PlaylistSnapshotSummary] {
        snapshotsByPlaylistID[playlistID] ?? []
    }

    public func loadOverviews() async {
        guard isBackendSignedIn() else {
            clearState()
            return
        }
        isLoadingOverviews = true
        errorMessage = nil
        defer { isLoadingOverviews = false }

        do {
            overviews = try await snapshotService.listOverviews()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func loadSnapshots(for spotifyPlaylistID: String) async {
        guard isBackendSignedIn() else { return }
        isLoadingHistory = true
        errorMessage = nil
        defer { isLoadingHistory = false }

        do {
            let list = try await snapshotService.listSnapshots(spotifyPlaylistID: spotifyPlaylistID)
            snapshotsByPlaylistID[spotifyPlaylistID] = list
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Fetches all pages of a Spotify playlist and uploads an incremental SHA-256 content-hashed snapshot.
    public func createSnapshot(
        for playlist: SpotifyPlaylist,
        note: String? = nil,
        force: Bool = false
    ) async -> PlaylistSnapshotCreateResponse? {
        guard isBackendSignedIn() else {
            errorMessage = BackendError.unauthenticated.localizedDescription
            return nil
        }

        isCreatingSnapshot = true
        errorMessage = nil
        defer { isCreatingSnapshot = false }

        do {
            let allTracks = try await fetchAllPlaylistTracks(playlistID: playlist.id)
            let result = try await snapshotService.createSnapshot(
                spotifyPlaylistID: playlist.id,
                playlistName: playlist.name,
                playlistDescription: playlist.description,
                artworkURL: playlist.artworkURL?.absoluteString,
                spotifySnapshotID: playlist.snapshotID,
                note: note,
                force: force,
                items: allTracks
            )

            await loadSnapshots(for: playlist.id)
            await loadOverviews()
            return result
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    public func loadDiff(
        spotifyPlaylistID: String,
        fromSnapshotID: String,
        toSnapshotID: String
    ) async {
        guard isBackendSignedIn() else { return }
        isLoadingDiff = true
        errorMessage = nil
        defer { isLoadingDiff = false }

        do {
            currentDiff = try await snapshotService.diffSnapshots(
                spotifyPlaylistID: spotifyPlaylistID,
                fromSnapshotID: fromSnapshotID,
                toSnapshotID: toSnapshotID
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func exportSnapshot(
        spotifyPlaylistID: String,
        snapshotID: String,
        format: PlaylistSnapshotExportFormat
    ) async -> String? {
        guard isBackendSignedIn() else { return nil }
        isExporting = true
        errorMessage = nil
        defer { isExporting = false }

        do {
            return try await snapshotService.exportSnapshot(
                spotifyPlaylistID: spotifyPlaylistID,
                snapshotID: snapshotID,
                format: format
            )
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    public func clearDiff() {
        currentDiff = nil
    }

    public func clearState() {
        overviews = []
        snapshotsByPlaylistID = [:]
        currentDiff = nil
        errorMessage = nil
    }

    private func fetchAllPlaylistTracks(playlistID: String) async throws -> [PlaylistSnapshotTrackPayload] {
        var collected: [PlaylistSnapshotTrackPayload] = []
        var offset = 0
        let pageSize = 50
        let maxPages = 200 // Up to 10,000 tracks

        for _ in 0 ..< maxPages {
            let page = try await playlistService.fetchPlaylistItems(
                playlistID: playlistID,
                limit: pageSize,
                offset: offset
            )
            for item in page.items {
                if let payload = PlaylistSnapshotTrackPayload.from(playlistItem: item) {
                    collected.append(payload)
                }
            }
            if !page.hasMore || page.items.isEmpty {
                break
            }
            offset += page.items.count
        }
        return collected
    }
}
