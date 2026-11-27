import Foundation
import Observation

@MainActor
@Observable
public final class AIAssistantStore {
    public private(set) var status: AIStatusResponse?
    public private(set) var currentDraft: AIPlaylistDraft?
    public var matchedTracks: [MatchedAIPlaylistTrack] = []
    public private(set) var isGeneratingDraft = false
    public private(set) var isMatchingSpotifyTracks = false
    public private(set) var matchingProgress: (completed: Int, total: Int) = (0, 0)
    public private(set) var isCreatingSpotifyPlaylist = false

    public private(set) var insightsByURI: [String: AIEntityInsight] = [:]
    public private(set) var loadingInsightURIs: Set<String> = []
    public private(set) var errorMessage: String?

    private let aiService: any AIAssistantServicing
    private let searchService: any SearchServicing
    private let isBackendSignedIn: @MainActor () -> Bool

    public init(
        aiService: any AIAssistantServicing,
        searchService: any SearchServicing,
        isBackendSignedIn: @escaping @MainActor () -> Bool
    ) {
        self.aiService = aiService
        self.searchService = searchService
        self.isBackendSignedIn = isBackendSignedIn
    }

    public var selectedMatchedTrackURIs: [String] {
        matchedTracks.compactMap { entry in
            entry.isSelected ? entry.matchedTrack?.uri : nil
        }
    }

    public func refreshStatus() async {
        guard isBackendSignedIn() else {
            status = nil
            return
        }
        status = try? await aiService.fetchStatus()
    }

    /// Generates an AI playlist draft from natural language and resolves candidate tracks via Spotify Search (2026 limit <= 10).
    @discardableResult
    public func generateAndMatchPlaylistDraft(
        prompt: String,
        trackCount: Int = 12,
        useListeningHistory: Bool = true
    ) async -> Bool {
        guard isBackendSignedIn() else {
            errorMessage = BackendError.unauthenticated.localizedDescription
            return false
        }

        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            errorMessage = "请输入想要创建的歌单风格或场景描述。"
            return false
        }

        isGeneratingDraft = true
        isMatchingSpotifyTracks = false
        errorMessage = nil
        currentDraft = nil
        matchedTracks = []
        matchingProgress = (0, 0)

        do {
            let draft = try await aiService.generatePlaylistDraft(
                prompt: trimmed,
                trackCount: trackCount,
                useListeningHistory: useListeningHistory,
                language: "zh-CN"
            )
            currentDraft = draft
            isGeneratingDraft = false

            isMatchingSpotifyTracks = true
            matchingProgress = (0, draft.tracks.count)
            defer { isMatchingSpotifyTracks = false }

            var resolved: [MatchedAIPlaylistTrack] = []
            var seenURIs = Set<String>()

            for (index, item) in draft.tracks.enumerated() {
                let matched = await matchSingleTrackOnSpotify(item, excluding: seenURIs)
                if let uri = matched?.uri {
                    seenURIs.insert(uri)
                }
                resolved.append(MatchedAIPlaylistTrack(recommendation: item, matchedTrack: matched))
                matchedTracks = resolved
                matchingProgress = (index + 1, draft.tracks.count)
            }
            return true
        } catch {
            isGeneratingDraft = false
            isMatchingSpotifyTracks = false
            errorMessage = error.localizedDescription
            return false
        }
    }

    public func toggleTrackSelection(id: UUID) {
        if let index = matchedTracks.firstIndex(where: { $0.id == id }),
           matchedTracks[index].isMatched {
            matchedTracks[index].isSelected.toggle()
        }
    }

    @discardableResult
    public func createSpotifyPlaylistFromDraft(
        title: String,
        description: String?,
        isPublic: Bool = false,
        using libraryStore: LibraryStore
    ) async -> SpotifyPlaylist? {
        let uris = selectedMatchedTrackURIs
        guard !uris.isEmpty else {
            errorMessage = "请至少选择一首已匹配到 Spotify 的曲目。"
            return nil
        }

        isCreatingSpotifyPlaylist = true
        errorMessage = nil
        defer { isCreatingSpotifyPlaylist = false }

        guard let created = await libraryStore.createPlaylist(
            name: title,
            description: description,
            isPublic: isPublic
        ) else {
            errorMessage = libraryStore.lastErrorMessage ?? "创建 Spotify 歌单失败。"
            return nil
        }

        let added = await libraryStore.addTracksToPlaylist(playlistID: created.id, uris: uris)
        if !added {
            errorMessage = libraryStore.lastErrorMessage ?? "歌单已创建，但添加曲目失败。"
        }
        return created
    }

    @discardableResult
    public func loadInsight(
        for track: SpotifyTrack,
        forceRefresh: Bool = false
    ) async -> AIEntityInsight? {
        await loadEntityInsight(
            spotifyURI: track.uri,
            entityType: .track,
            title: track.name,
            artistName: track.artistNames,
            albumName: track.album?.name,
            releaseYear: track.album?.releaseYear,
            forceRefresh: forceRefresh
        )
    }

    @discardableResult
    public func loadInsight(
        for album: SpotifyAlbumDetail,
        forceRefresh: Bool = false
    ) async -> AIEntityInsight? {
        let artistName = album.artists?.map(\.name).joined(separator: ", ") ?? "未知艺人"
        let year = album.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil }
        return await loadEntityInsight(
            spotifyURI: album.uri,
            entityType: .album,
            title: album.name,
            artistName: artistName,
            albumName: album.name,
            releaseYear: year,
            forceRefresh: forceRefresh
        )
    }

    public func insight(for spotifyURI: String) -> AIEntityInsight? {
        insightsByURI[spotifyURI]
    }

    public func clearState() {
        status = nil
        currentDraft = nil
        matchedTracks = []
        insightsByURI = [:]
        loadingInsightURIs = []
        errorMessage = nil
    }

    private func loadEntityInsight(
        spotifyURI: String,
        entityType: AIEntityType,
        title: String,
        artistName: String,
        albumName: String?,
        releaseYear: String?,
        forceRefresh: Bool
    ) async -> AIEntityInsight? {
        guard isBackendSignedIn() else {
            errorMessage = BackendError.unauthenticated.localizedDescription
            return nil
        }
        if !forceRefresh, let cached = insightsByURI[spotifyURI] {
            return cached
        }

        loadingInsightURIs.insert(spotifyURI)
        errorMessage = nil
        defer { loadingInsightURIs.remove(spotifyURI) }

        do {
            let result = try await aiService.fetchEntityInsight(
                spotifyURI: spotifyURI,
                entityType: entityType,
                title: title,
                artistName: artistName,
                albumName: albumName,
                releaseYear: releaseYear,
                language: "zh-CN",
                forceRefresh: forceRefresh
            )
            insightsByURI[spotifyURI] = result
            return result
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    private func matchSingleTrackOnSpotify(
        _ item: AIPlaylistDraftTrack,
        excluding seenURIs: Set<String>
    ) async -> SpotifyTrack? {
        let primaryQuery = "track:\"\(item.title)\" artist:\"\(item.artistName)\""
        if let hit = await searchBestCandidate(query: primaryQuery, target: item, excluding: seenURIs) {
            return hit
        }
        let fallbackQuery = "\(item.title) \(item.artistName)"
        return await searchBestCandidate(query: fallbackQuery, target: item, excluding: seenURIs)
    }

    private func searchBestCandidate(
        query: String,
        target: AIPlaylistDraftTrack,
        excluding seenURIs: Set<String>
    ) async -> SpotifyTrack? {
        do {
            let response = try await searchService.search(query: query, types: [.track], limit: 5, offset: 0)
            let candidates = response.tracks.filter { !seenURIs.contains($0.uri) }
            guard !candidates.isEmpty else { return nil }

            let targetTitle = target.title.lowercased()
            let targetArtist = target.artistName.lowercased()

            return candidates.max { lhs, rhs in
                scoreCandidate(lhs, targetTitle: targetTitle, targetArtist: targetArtist)
                    < scoreCandidate(rhs, targetTitle: targetTitle, targetArtist: targetArtist)
            }
        } catch {
            return nil
        }
    }

    private func scoreCandidate(
        _ track: SpotifyTrack,
        targetTitle: String,
        targetArtist: String
    ) -> Int {
        var score = 0
        let name = track.name.lowercased()
        let artists = track.artistNames.lowercased()

        if name == targetTitle { score += 50 }
        else if name.contains(targetTitle) || targetTitle.contains(name) { score += 25 }

        if artists == targetArtist { score += 50 }
        else if artists.contains(targetArtist) || targetArtist.contains(artists) { score += 25 }

        return score
    }
}
