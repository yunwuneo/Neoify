import Foundation
import Observation

@MainActor
@Observable
public final class CloudSyncStore {
    public private(set) var syncState: CloudSyncState = CloudSyncState()
    public private(set) var notesByTrackURI: [String: TrackNoteItem] = [:]
    public private(set) var isSyncing = false
    public private(set) var lastSyncedAt: Date?
    public private(set) var errorMessage: String?

    private let syncService: any SyncServicing
    private let isBackendSignedIn: @MainActor () -> Bool

    public init(
        syncService: any SyncServicing,
        isBackendSignedIn: @escaping @MainActor () -> Bool
    ) {
        self.syncService = syncService
        self.isBackendSignedIn = isBackendSignedIn
    }

    public func displayName(for device: PlaybackDevice) -> String {
        if let id = device.id, let alias = syncState.deviceAliases[id], !alias.isEmpty {
            return alias
        }
        if let alias = syncState.deviceAliases[device.name], !alias.isEmpty {
            return alias
        }
        return device.name
    }

    public func isPlaylistPinned(_ playlistID: String) -> Bool {
        syncState.pinnedPlaylistIds.contains(playlistID)
    }

    public func note(for trackURI: String) -> TrackNoteItem? {
        notesByTrackURI[trackURI]
    }

    @discardableResult
    public func pull(fullRefresh: Bool = false) async -> Bool {
        guard isBackendSignedIn() else {
            clearState()
            return false
        }
        isSyncing = true
        errorMessage = nil
        defer { isSyncing = false }

        do {
            let sinceVersion = fullRefresh ? nil : (syncState.version > 0 ? syncState.version : nil)
            let response = try await syncService.pullState(sinceVersion: sinceVersion, since: nil)
            syncState = response.state
            var map: [String: TrackNoteItem] = [:]
            for item in response.trackNotes {
                map[item.trackUri] = item
            }
            notesByTrackURI = map
            lastSyncedAt = Date()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func pushPreferences(_ preferences: SyncPreferencesPayload) async -> Bool {
        await pushPatch(preferences: preferences)
    }

    @discardableResult
    public func setDeviceAlias(deviceKey: String, alias: String) async -> Bool {
        var updated = syncState.deviceAliases
        let trimmed = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            updated.removeValue(forKey: deviceKey)
        } else {
            updated[deviceKey] = trimmed
        }
        return await pushPatch(deviceAliases: updated)
    }

    @discardableResult
    public func togglePinPlaylist(_ playlistID: String) async -> Bool {
        var pins = syncState.pinnedPlaylistIds
        if let index = pins.firstIndex(of: playlistID) {
            pins.remove(at: index)
        } else {
            pins.insert(playlistID, at: 0)
        }
        return await pushPatch(pinnedPlaylistIds: pins)
    }

    @discardableResult
    public func savePlaylistGroups(_ groups: [PlaylistGroupItem]) async -> Bool {
        await pushPatch(playlistGroups: groups)
    }

    @discardableResult
    public func upsertTrackNote(
        track: SpotifyTrack,
        note: String,
        bookmarks: [TrackBookmarkItem]
    ) async -> TrackNoteItem? {
        guard isBackendSignedIn() else { return nil }
        isSyncing = true
        errorMessage = nil
        defer { isSyncing = false }

        do {
            let saved = try await syncService.upsertNote(
                trackURI: track.uri,
                trackName: track.name,
                artistName: track.artistNames,
                note: note,
                bookmarks: bookmarks
            )
            notesByTrackURI[track.uri] = saved
            lastSyncedAt = Date()
            return saved
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    @discardableResult
    public func deleteTrackNote(trackURI: String) async -> Bool {
        guard isBackendSignedIn() else { return false }
        isSyncing = true
        errorMessage = nil
        defer { isSyncing = false }

        do {
            try await syncService.deleteNote(trackURI: trackURI)
            notesByTrackURI.removeValue(forKey: trackURI)
            lastSyncedAt = Date()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    public func clearState() {
        syncState = CloudSyncState()
        notesByTrackURI = [:]
        lastSyncedAt = nil
        errorMessage = nil
    }

    private func pushPatch(
        preferences: SyncPreferencesPayload? = nil,
        deviceAliases: [String: String]? = nil,
        playlistGroups: [PlaylistGroupItem]? = nil,
        pinnedPlaylistIds: [String]? = nil
    ) async -> Bool {
        guard isBackendSignedIn() else { return false }
        isSyncing = true
        errorMessage = nil
        defer { isSyncing = false }

        do {
            let updated = try await syncService.updateState(
                baseVersion: syncState.version,
                preferences: preferences,
                deviceAliases: deviceAliases,
                playlistGroups: playlistGroups,
                pinnedPlaylistIds: pinnedPlaylistIds
            )
            syncState = updated
            lastSyncedAt = Date()
            return true
        } catch let error as BackendError {
            if case .serverError(let statusCode, let code, _) = error,
               statusCode == 409 || code == "SYNC_VERSION_CONFLICT" {
                // Pull latest version and retry once cleanly without losing user edit.
                _ = await pull(fullRefresh: true)
                do {
                    let retried = try await syncService.updateState(
                        baseVersion: syncState.version,
                        preferences: preferences,
                        deviceAliases: deviceAliases,
                        playlistGroups: playlistGroups,
                        pinnedPlaylistIds: pinnedPlaylistIds
                    )
                    syncState = retried
                    lastSyncedAt = Date()
                    return true
                } catch {
                    errorMessage = error.localizedDescription
                    return false
                }
            }
            errorMessage = error.localizedDescription
            return false
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
