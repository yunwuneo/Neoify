import Foundation
import Observation

@MainActor
@Observable
public final class LyricsStore {
    public private(set) var currentTrackURI: String?
    public private(set) var lyrics: TrackLyrics?
    public private(set) var isLoading = false
    public private(set) var errorMessage: String?

    private let lyricsService: any LyricsServicing
    private var cache: [String: TrackLyrics?] = [:]
    private var activeFetchTask: Task<Void, Never>?

    public init(lyricsService: any LyricsServicing) {
        self.lyricsService = lyricsService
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
