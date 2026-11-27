import Foundation
import Observation

@MainActor
@Observable
public final class SearchStore {
    public enum Filter: String, CaseIterable, Sendable, Identifiable {
        case all = "全部"
        case tracks = "曲目"
        case albums = "专辑"
        case artists = "艺人"
        case playlists = "歌单"

        public var id: String { rawValue }

        var searchTypes: [SpotifySearchType] {
            switch self {
            case .all: return SpotifySearchType.allCases
            case .tracks: return [.track]
            case .albums: return [.album]
            case .artists: return [.artist]
            case .playlists: return [.playlist]
            }
        }
    }

    public var query: String = ""
    public var selectedFilter: Filter = .all
    public private(set) var tracks: [SpotifyTrack] = []
    public private(set) var albums: [SpotifyAlbum] = []
    public private(set) var artists: [SpotifyArtist] = []
    public private(set) var playlists: [SpotifyPlaylist] = []
    public private(set) var isSearching = false
    public private(set) var hasSearched = false
    public private(set) var lastErrorMessage: String?

    private let searchService: any SearchServicing
    private let clock: any NeoifyClock
    private let debounceDuration: Duration
    private var activeSearchTask: Task<Void, Never>?
    private var debounceTask: Task<Void, Never>?

    public init(
        searchService: any SearchServicing,
        clock: any NeoifyClock = SystemNeoifyClock(),
        debounceDuration: Duration = .milliseconds(350)
    ) {
        self.searchService = searchService
        self.clock = clock
        self.debounceDuration = debounceDuration
    }

    public var isEmptyResult: Bool {
        hasSearched && tracks.isEmpty && albums.isEmpty && artists.isEmpty && playlists.isEmpty
    }

    public func scheduleSearch() {
        debounceTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            clearResults()
            return
        }

        debounceTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await clock.sleep(for: debounceDuration)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            await performSearch()
        }
    }

    public func performSearch() async {
        debounceTask?.cancel()
        debounceTask = nil

        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            clearResults()
            return
        }

        activeSearchTask?.cancel()
        isSearching = true
        lastErrorMessage = nil

        let types = selectedFilter.searchTypes
        let task = Task { [weak self] in
            guard let self else { return }
            do {
                let response = try await searchService.search(
                    query: trimmed,
                    types: types,
                    limit: 10,
                    offset: 0
                )
                guard !Task.isCancelled else { return }
                tracks = response.tracks
                albums = response.albums
                artists = response.artists
                playlists = response.playlists
                hasSearched = true
                lastErrorMessage = nil
            } catch {
                guard !Task.isCancelled else { return }
                lastErrorMessage = error.localizedDescription
            }
            if !Task.isCancelled {
                isSearching = false
            }
        }
        activeSearchTask = task
        await task.value
    }

    public func clearError() {
        lastErrorMessage = nil
    }

    public func clearResults() {
        debounceTask?.cancel()
        debounceTask = nil
        activeSearchTask?.cancel()
        activeSearchTask = nil
        tracks = []
        albums = []
        artists = []
        playlists = []
        isSearching = false
        hasSearched = false
        lastErrorMessage = nil
    }

    public func clearState() {
        query = ""
        selectedFilter = .all
        clearResults()
    }
}
