import Foundation
import Observation

@MainActor
@Observable
public final class LyricsStore {
    public private(set) var currentTrackURI: String?
    public private(set) var lyrics: TrackLyrics?
    public private(set) var isLoading = false
    public private(set) var isSavingOverride = false
    public private(set) var errorMessage: String?

    private let lyricsService: any LyricsServicing
    private let enhancedService: (any EnhancedLyricsServicing)?
    private var cache: [String: TrackLyrics?] = [:]
    private var activeFetchTask: Task<Void, Never>?

    public init(lyricsService: any LyricsServicing) {
        self.lyricsService = lyricsService
        self.enhancedService = lyricsService as? any EnhancedLyricsServicing
    }

    public var supportsEnhancementOverrides: Bool {
        enhancedService != nil
    }

    /// Immediately updates the local offset for smooth live preview and persists it to the backend.
    @discardableResult
    public func updateOffsetMs(for track: SpotifyTrack, offsetMs: Int) async -> Bool {
        let clamped = max(-30_000, min(30_000, offsetMs))
        if currentTrackURI == track.uri, let existing = lyrics {
            let updated = existing.withOffsetMs(clamped)
            lyrics = updated
            cache[track.uri] = updated
        }

        guard let enhancedService else { return false }
        isSavingOverride = true
        defer { isSavingOverride = false }

        do {
            _ = try await enhancedService.saveOverride(
                trackURI: track.uri,
                offsetMs: clamped,
                customSyncedLyrics: nil,
                customPlainLyrics: nil,
                bilingualLyrics: nil
            )
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func saveLyricsOverride(
        for track: SpotifyTrack,
        offsetMs: Int,
        customSyncedLyrics: String?,
        customPlainLyrics: String?,
        bilingualLyrics: String?
    ) async -> Bool {
        guard let enhancedService else { return false }
        isSavingOverride = true
        errorMessage = nil
        defer { isSavingOverride = false }

        do {
            _ = try await enhancedService.saveOverride(
                trackURI: track.uri,
                offsetMs: offsetMs,
                customSyncedLyrics: customSyncedLyrics,
                customPlainLyrics: customPlainLyrics,
                bilingualLyrics: bilingualLyrics
            )
            await loadLyrics(for: track, forceReload: true)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func resetLyricsOverride(for track: SpotifyTrack) async -> Bool {
        guard let enhancedService else { return false }
        isSavingOverride = true
        errorMessage = nil
        defer { isSavingOverride = false }

        do {
            try await enhancedService.deleteOverride(trackURI: track.uri)
            await loadLyrics(for: track, forceReload: true)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    public func loadLyrics(for track: SpotifyTrack?, forceReload: Bool = false) async {
        guard let track else {
            activeFetchTask?.cancel()
            activeFetchTask = nil
            currentTrackURI = nil
            lyrics = nil
            isLoading = false
            errorMessage = nil
            return
        }

        let uri = track.uri
        if !forceReload && currentTrackURI == uri && (lyrics != nil || isLoading) {
            return
        }

        activeFetchTask?.cancel()
        currentTrackURI = uri
        errorMessage = nil

        if forceReload {
            cache.removeValue(forKey: uri)
        } else if let cached = cache[uri] {
            lyrics = cached
            isLoading = false
            return
        }

        lyrics = nil
        isLoading = true

        let task = Task { [weak self] in
            guard let self else { return }
            defer {
                if currentTrackURI == uri {
                    isLoading = false
                }
            }

            do {
                let fetched = try await lyricsService.fetchLyrics(for: track)
                guard !Task.isCancelled, currentTrackURI == uri else { return }
                cache[uri] = fetched
                lyrics = fetched
                errorMessage = nil
            } catch {
                guard !Task.isCancelled, currentTrackURI == uri else { return }
                errorMessage = error.localizedDescription
            }
        }
        activeFetchTask = task
        await task.value
    }

    public func clearState() {
        activeFetchTask?.cancel()
        activeFetchTask = nil
        currentTrackURI = nil
        lyrics = nil
        isLoading = false
        errorMessage = nil
        cache.removeAll()
    }
}
