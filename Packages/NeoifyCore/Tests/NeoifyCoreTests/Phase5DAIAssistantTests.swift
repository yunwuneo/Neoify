import Foundation
import Testing
@testable import NeoifyCore

private actor MockAIAssistantService: AIAssistantServicing {
    var insightCalls = 0

    func fetchStatus() async throws -> AIStatusResponse {
        AIStatusResponse(enabled: true, model: "gpt-4.1-mini")
    }

    func generatePlaylistDraft(
        prompt: String,
        trackCount: Int,
        useListeningHistory: Bool,
        language: String
    ) async throws -> AIPlaylistDraft {
        AIPlaylistDraft(
            title: "深夜编码合成器",
            description: "专注氛围歌单",
            reasoning: "结合你常听的电子风格",
            tags: ["Synthwave", "专注"],
            usedListeningHistory: useListeningHistory,
            model: "gpt-4.1-mini",
            tracks: [
                AIPlaylistDraftTrack(title: "Nightcall", artistName: "Kavinsky", reason: "经典开场"),
                AIPlaylistDraftTrack(title: "Unmatched Song", artistName: "Ghost", reason: "测试未命中")
            ]
        )
    }

    func fetchEntityInsight(
        spotifyURI: String,
        entityType: AIEntityType,
        title: String,
        artistName: String,
        albumName: String?,
        releaseYear: String?,
        language: String,
        forceRefresh: Bool
    ) async throws -> AIEntityInsight {
        insightCalls += 1
        return AIEntityInsight(
            spotifyUri: spotifyURI,
            entityType: entityType,
            language: language,
            title: title,
            artistName: artistName,
            summary: "经典合成器单曲",
            background: "创作背景说明",
            musicalStyle: "Synthwave / Dream Pop",
            moodTags: ["夜景", "合成器"],
            relatedRecommendations: [
                AIRelatedRecommendation(title: "Resonance", artistName: "HOME", reason: "相似氛围")
            ],
            model: "gpt-4.1-mini",
            cacheHit: insightCalls > 1,
            updatedAt: Date()
        )
    }
}

private actor MockSearchServiceForAI: SearchServicing {
    func search(query: String, types: [SpotifySearchType], limit: Int, offset: Int) async throws -> SpotifySearchResponse {
        if query.localizedCaseInsensitiveContains("Nightcall") {
            let track = SpotifyTrack(
                id: "nightcall-id",
                uri: "spotify:track:nightcall-id",
                name: "Nightcall",
                durationMs: 258_000,
                artists: [SpotifyArtist(id: "k1", name: "Kavinsky")]
            )
            return SpotifySearchResponse(tracks: [track])
        }
        return SpotifySearchResponse(tracks: [])
    }
}

@Suite("Phase 5D — AI Music Assistant")
struct Phase5DAIAssistantTests {
    @Test("AIAssistantStore generates draft, matches Spotify track URIs, toggles selection, and caches insights")
    @MainActor
    func aiDraftMatchingAndInsightCaching() async {
        let aiService = MockAIAssistantService()
        let searchService = MockSearchServiceForAI()
        let store = AIAssistantStore(
            aiService: aiService,
            searchService: searchService,
            isBackendSignedIn: { true }
        )

        let ok = await store.generateAndMatchPlaylistDraft(
            prompt: "深夜写代码电子歌单",
            trackCount: 6,
            useListeningHistory: true
        )
        #expect(ok == true)
        #expect(store.currentDraft?.title == "深夜编码合成器")
        #expect(store.matchedTracks.count == 2)
        #expect(store.matchedTracks[0].matchedTrack?.uri == "spotify:track:nightcall-id")
        #expect(store.matchedTracks[0].isSelected == true)
        #expect(store.matchedTracks[1].isMatched == false)
        #expect(store.selectedMatchedTrackURIs == ["spotify:track:nightcall-id"])

        // Toggle selection off
        store.toggleTrackSelection(id: store.matchedTracks[0].id)
        #expect(store.selectedMatchedTrackURIs.isEmpty)

        // Entity insight caches in memory on repeat calls
        let track = SpotifyTrack(id: "m83", uri: "spotify:track:m83", name: "Midnight City", artists: [SpotifyArtist(name: "M83")])
        let insight1 = await store.loadInsight(for: track)
        let insight2 = await store.loadInsight(for: track)
        #expect(insight1?.summary == "经典合成器单曲")
        #expect(insight2?.summary == "经典合成器单曲")
        #expect(await aiService.insightCalls == 1)
    }
}
