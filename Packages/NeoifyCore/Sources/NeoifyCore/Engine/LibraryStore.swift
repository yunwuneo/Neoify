import Foundation
import Observation

@MainActor
@Observable
public final class LibraryStore {
    public enum PlaylistItemsLoadError: Equatable, Sendable {
        case restrictedBySpotifyPolicy(String?)
        case failed(String)
    }

    public private(set) var playlists: [SpotifyPlaylist] = []
    public private(set) var isLoadingPlaylists = false
    public private(set) var hasMorePlaylists = false

    public private(set) var savedTracks: [SpotifySavedTrack] = []
    public private(set) var savedTracksTotal: Int?
    public private(set) var isLoadingSavedTracks = false
    public private(set) var hasMoreSavedTracks = false

    public private(set) var playlistItemsByID: [String: [SpotifyPlaylistItem]] = [:]
    public private(set) var playlistHasMoreByID: [String: Bool] = [:]
    public private(set) var playlistLoadErrorByID: [String: PlaylistItemsLoadError] = [:]
    public private(set) var loadingPlaylistIDs: Set<String> = []

    public private(set) var savedStatusByURI: [String: Bool] = [:]
    public private(set) var lastErrorMessage: String?

    private let playlistService: any PlaylistServicing
    private let libraryService: any LibraryServicing
    private let pageSize: Int

    public init(
        playlistService: any PlaylistServicing,
        libraryService: any LibraryServicing,
        pageSize: Int = 30
    ) {
        self.playlistService = playlistService
        self.libraryService = libraryService
        self.pageSize = pageSize
    }

    public func loadPlaylists(reset: Bool = true) async {
        guard !isLoadingPlaylists else { return }
        let offset = reset ? 0 : playlists.count

        isLoadingPlaylists = true
        defer { isLoadingPlaylists = false }

        do {
            let page = try await playlistService.fetchCurrentUserPlaylists(limit: pageSize, offset: offset)
            if reset {
                playlists = page.items
            } else {
                let existingIDs = Set(playlists.map(\.id))
                let appended = page.items.filter { !existingIDs.contains($0.id) }
                playlists.append(contentsOf: appended)
            }
            hasMorePlaylists = page.hasMore
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func loadMorePlaylistsIfNeeded(currentPlaylistID: String) async {
        guard hasMorePlaylists, !isLoadingPlaylists else { return }
        if playlists.last?.id == currentPlaylistID {
            await loadPlaylists(reset: false)
        }
    }

    public func loadPlaylistItems(playlistID: String, reset: Bool = true) async {
        guard !loadingPlaylistIDs.contains(playlistID) else { return }
        let currentItems = playlistItemsByID[playlistID] ?? []
        let offset = reset ? 0 : currentItems.count

        loadingPlaylistIDs.insert(playlistID)
        playlistLoadErrorByID[playlistID] = nil
        defer { loadingPlaylistIDs.remove(playlistID) }

        do {
            let page = try await playlistService.fetchPlaylistItems(
                playlistID: playlistID,
                limit: 50,
                offset: offset
            )
            if reset {
                playlistItemsByID[playlistID] = page.items
            } else {
                var merged = currentItems
                merged.append(contentsOf: page.items)
                playlistItemsByID[playlistID] = merged
            }
            playlistHasMoreByID[playlistID] = page.hasMore
            playlistLoadErrorByID[playlistID] = nil
            lastErrorMessage = nil

            let uris = page.items.compactMap { $0.item?.uri }
            await refreshSavedStatus(for: uris)
        } catch let error as SpotifyError {
            if case .forbidden(let message) = error {
                playlistLoadErrorByID[playlistID] = .restrictedBySpotifyPolicy(message)
            } else {
                playlistLoadErrorByID[playlistID] = .failed(error.localizedDescription)
            }
            lastErrorMessage = error.localizedDescription
        } catch {
            playlistLoadErrorByID[playlistID] = .failed(error.localizedDescription)
            lastErrorMessage = error.localizedDescription
        }
    }

    public func loadMorePlaylistItems(playlistID: String) async {
        guard playlistHasMoreByID[playlistID] == true else { return }
        await loadPlaylistItems(playlistID: playlistID, reset: false)
    }

    public func loadSavedTracks(reset: Bool = true) async {
        guard !isLoadingSavedTracks else { return }
        let offset = reset ? 0 : savedTracks.count

        isLoadingSavedTracks = true
        defer { isLoadingSavedTracks = false }

        do {
            let page = try await libraryService.fetchSavedTracks(limit: 50, offset: offset)
            if reset {
                savedTracks = page.items
            } else {
                let existingIDs = Set(savedTracks.map(\.id))
                let appended = page.items.filter { !existingIDs.contains($0.id) }
                savedTracks.append(contentsOf: appended)
            }
            savedTracksTotal = page.total ?? savedTracks.count
            hasMoreSavedTracks = page.hasMore
            for entry in page.items {
                savedStatusByURI[entry.track.uri] = true
            }
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func loadMoreSavedTracksIfNeeded(currentIndex: Int) async {
        guard hasMoreSavedTracks, !isLoadingSavedTracks else { return }
        if currentIndex >= savedTracks.count - 5 {
            await loadSavedTracks(reset: false)
        }
    }

    public func refreshSavedStatus(for uris: [String]) async {
        let validURIs = uris.filter { !$0.isEmpty }
        guard !validURIs.isEmpty else { return }
        do {
            let statuses = try await libraryService.checkSaved(uris: validURIs)
            for (uri, isSaved) in statuses {
                savedStatusByURI[uri] = isSaved
            }
        } catch {
            // Non-blocking metadata sync.
        }
    }

    public func isSaved(uri: String) -> Bool {
        savedStatusByURI[uri] ?? false
    }

    @discardableResult
    public func toggleSaved(uri: String) async -> Bool? {
        let previous = savedStatusByURI[uri] ?? false
        let target = !previous
        savedStatusByURI[uri] = target

        do {
            if target {
                try await libraryService.save(uris: [uri])
            } else {
                try await libraryService.remove(uris: [uri])
                if let removedIdx = savedTracks.firstIndex(where: { $0.track.uri == uri }) {
                    savedTracks.remove(at: removedIdx)
                    if let total = savedTracksTotal {
                        savedTracksTotal = max(0, total - 1)
                    }
                }
            }
            lastErrorMessage = nil
            return target
        } catch {
            savedStatusByURI[uri] = previous
            lastErrorMessage = error.localizedDescription
            return nil
        }
    }

    public func syncSavedStateFromExternalToggle(uri: String, isSaved: Bool) {
        savedStatusByURI[uri] = isSaved
        if !isSaved, let removedIdx = savedTracks.firstIndex(where: { $0.track.uri == uri }) {
            savedTracks.remove(at: removedIdx)
            if let total = savedTracksTotal {
                savedTracksTotal = max(0, total - 1)
            }
        }
    }

    @discardableResult
    public func createPlaylist(
        name: String,
        description: String? = nil,
        isPublic: Bool = false
    ) async -> SpotifyPlaylist? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        do {
            let created = try await playlistService.createPlaylist(
                name: trimmed,
                description: description?.trimmingCharacters(in: .whitespacesAndNewlines),
                isPublic: isPublic
            )
            playlists.insert(created, at: 0)
            lastErrorMessage = nil
            return created
        } catch {
            lastErrorMessage = error.localizedDescription
            return nil
        }
    }

    public func editablePlaylists(for userID: String?) -> [SpotifyPlaylist] {
        playlists.filter { $0.canEdit(userID: userID) }
    }

    public func clearError() {
        lastErrorMessage = nil
    }

    @discardableResult
    public func addTracksToPlaylist(playlistID: String, uris: [String]) async -> Bool {
        let validURIs = uris.filter { !$0.isEmpty }
        guard !validURIs.isEmpty else { return false }
        do {
            let snapshotID = try await playlistService.addItems(playlistID: playlistID, uris: validURIs, position: nil)
            lastErrorMessage = nil
            if let idx = playlists.firstIndex(where: { $0.id == playlistID }) {
                playlists[idx] = playlists[idx].updating(itemCountDelta: validURIs.count, snapshotID: snapshotID)
            }
            if playlistItemsByID[playlistID] != nil {
                await loadPlaylistItems(playlistID: playlistID, reset: true)
            }
            return true
        } catch {
            lastErrorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func removeTracksFromPlaylist(
        playlistID: String,
        uris: [String],
        snapshotID: String? = nil
    ) async -> Bool {
        let validURIs = uris.filter { !$0.isEmpty }
        guard !validURIs.isEmpty else { return false }

        let previousItems = playlistItemsByID[playlistID]
        let previousPlaylistIndex = playlists.firstIndex(where: { $0.id == playlistID })
        let previousPlaylist = previousPlaylistIndex.map { playlists[$0] }
        var removedCount = validURIs.count

        if var current = previousItems {
            let beforeCount = current.count
            let uriSet = Set(validURIs)
            current.removeAll { item in
                guard let uri = item.item?.uri else { return false }
                return uriSet.contains(uri)
            }
            removedCount = max(1, beforeCount - current.count)
            playlistItemsByID[playlistID] = current
        }

        if let idx = previousPlaylistIndex {
            playlists[idx] = playlists[idx].updating(itemCountDelta: -removedCount)
        }

        do {
            let newSnapshotID = try await playlistService.removeItems(
                playlistID: playlistID,
                uris: validURIs,
                snapshotID: snapshotID
            )
            if let idx = playlists.firstIndex(where: { $0.id == playlistID }), let newSnapshotID {
                playlists[idx] = playlists[idx].updating(itemCountDelta: 0, snapshotID: newSnapshotID)
            }
            lastErrorMessage = nil
            return true
        } catch {
            if let previousItems {
                playlistItemsByID[playlistID] = previousItems
            }
            if let idx = previousPlaylistIndex, let previousPlaylist {
                playlists[idx] = previousPlaylist
            }
            lastErrorMessage = error.localizedDescription
            return false
        }
    }

    public func clearState() {
        playlists = []
        hasMorePlaylists = false
        savedTracks = []
        savedTracksTotal = nil
        hasMoreSavedTracks = false
        playlistItemsByID = [:]
        playlistHasMoreByID = [:]
        playlistLoadErrorByID = [:]
        loadingPlaylistIDs = []
        savedStatusByURI = [:]
        lastErrorMessage = nil
    }
}
