import Foundation
import Observation

@MainActor
@Observable
public final class CatalogStore {
    public private(set) var albumDetailsByID: [String: SpotifyAlbumDetail] = [:]
    public private(set) var albumTracksByID: [String: [SpotifyTrack]] = [:]
    public private(set) var albumTracksHasMoreByID: [String: Bool] = [:]
    public private(set) var loadingAlbumIDs: Set<String> = []
    public private(set) var albumErrorByID: [String: String] = [:]

    public private(set) var artistsByID: [String: SpotifyArtist] = [:]
    public private(set) var artistAlbumsByID: [String: [SpotifyAlbum]] = [:]
    public private(set) var artistAlbumsHasMoreByID: [String: Bool] = [:]
    public private(set) var artistTracksByID: [String: [SpotifyTrack]] = [:]
    public private(set) var loadingArtistIDs: Set<String> = []
    public private(set) var loadingArtistAlbumsIDs: Set<String> = []
    public private(set) var artistErrorByID: [String: String] = [:]

    private let catalogService: any CatalogServicing
    private let searchService: any SearchServicing

    public init(
        catalogService: any CatalogServicing,
        searchService: any SearchServicing
    ) {
        self.catalogService = catalogService
        self.searchService = searchService
    }

    // MARK: - Album Detail

    @discardableResult
    public func loadAlbum(id: String, forceReload: Bool = false) async -> [String] {
        guard !id.isEmpty else { return [] }
        if !forceReload, albumDetailsByID[id] != nil, albumTracksByID[id] != nil {
            return (albumTracksByID[id] ?? []).map(\.uri)
        }
        guard !loadingAlbumIDs.contains(id) else { return [] }

        loadingAlbumIDs.insert(id)
        albumErrorByID[id] = nil
        defer { loadingAlbumIDs.remove(id) }

        do {
            let detail = try await catalogService.fetchAlbum(id: id)
            albumDetailsByID[id] = detail
            let summary = detail.asAlbum

            if let embeddedTracks = detail.tracks {
                let enriched = embeddedTracks.items.map { $0.withAlbum(summary) }
                albumTracksByID[id] = enriched
                albumTracksHasMoreByID[id] = embeddedTracks.hasMore
            } else {
                let page = try await catalogService.fetchAlbumTracks(albumID: id, limit: 50, offset: 0)
                let enriched = page.items.map { $0.withAlbum(summary) }
                albumTracksByID[id] = enriched
                albumTracksHasMoreByID[id] = page.hasMore
            }

            albumErrorByID[id] = nil
            var uris = (albumTracksByID[id] ?? []).map(\.uri)
            uris.append(detail.uri)
            return uris
        } catch {
            albumErrorByID[id] = error.localizedDescription
            return []
        }
    }

    @discardableResult
    public func loadMoreAlbumTracks(albumID: String) async -> [String] {
        guard !albumID.isEmpty,
              albumTracksHasMoreByID[albumID] == true,
              !loadingAlbumIDs.contains(albumID) else {
            return []
        }

        let existing = albumTracksByID[albumID] ?? []
        loadingAlbumIDs.insert(albumID)
        defer { loadingAlbumIDs.remove(albumID) }

        do {
            let page = try await catalogService.fetchAlbumTracks(
                albumID: albumID,
                limit: 50,
                offset: existing.count
            )
            let summary = albumDetailsByID[albumID]?.asAlbum
            let enriched = page.items.map { track in
                summary.map { track.withAlbum($0) } ?? track
            }
            let existingURIs = Set(existing.map(\.uri))
            let newItems = enriched.filter { !existingURIs.contains($0.uri) }
            albumTracksByID[albumID] = existing + newItems
            albumTracksHasMoreByID[albumID] = page.hasMore
            albumErrorByID[albumID] = nil
            return newItems.map(\.uri)
        } catch {
            albumErrorByID[albumID] = error.localizedDescription
            return []
        }
    }

    // MARK: - Artist Detail

    @discardableResult
    public func loadArtist(
        id: String,
        seedArtist: SpotifyArtist? = nil,
        forceReload: Bool = false
    ) async -> [String] {
        guard !id.isEmpty else { return [] }
        if !forceReload,
           artistsByID[id] != nil,
           artistAlbumsByID[id] != nil {
            return (artistTracksByID[id] ?? []).map(\.uri)
        }
        guard !loadingArtistIDs.contains(id) else { return [] }

        loadingArtistIDs.insert(id)
        artistErrorByID[id] = nil
        defer { loadingArtistIDs.remove(id) }

        if let seedArtist, artistsByID[id] == nil {
            artistsByID[id] = seedArtist
        }

        do {
            async let artistTask = catalogService.fetchArtist(id: id)
            async let albumsTask = catalogService.fetchArtistAlbums(
                artistID: id,
                includeGroups: [.album, .single, .compilation, .appearsOn],
                limit: 10,
                offset: 0
            )

            let (fetchedArtist, albumsPage) = try await (artistTask, albumsTask)
            artistsByID[id] = fetchedArtist
            artistAlbumsByID[id] = Self.deduplicateAlbums(albumsPage.items)
            artistAlbumsHasMoreByID[id] = albumsPage.hasMore
            artistErrorByID[id] = nil

            // 2026 Development Mode removes `GET /v1/artists/{id}/top-tracks`.
            // Use `GET /v1/search` with artist filter (limit <= 10) as a compliant representative tracks feed.
            let representativeTracks = await fetchRepresentativeTracks(for: fetchedArtist, artistID: id)
            artistTracksByID[id] = representativeTracks

            var uris = representativeTracks.map(\.uri)
            if let artistURI = fetchedArtist.resolvedURI {
                uris.append(artistURI)
            }
            return uris
        } catch {
            artistErrorByID[id] = error.localizedDescription
            return []
        }
    }

    public func loadMoreArtistAlbums(artistID: String) async {
        guard !artistID.isEmpty,
              artistAlbumsHasMoreByID[artistID] == true,
              !loadingArtistAlbumsIDs.contains(artistID) else {
            return
        }

        let current = artistAlbumsByID[artistID] ?? []
        loadingArtistAlbumsIDs.insert(artistID)
        defer { loadingArtistAlbumsIDs.remove(artistID) }

        do {
            let page = try await catalogService.fetchArtistAlbums(
                artistID: artistID,
                includeGroups: [.album, .single, .compilation, .appearsOn],
                limit: 10,
                offset: current.count
            )
            artistAlbumsByID[artistID] = Self.deduplicateAlbums(current + page.items)
            artistAlbumsHasMoreByID[artistID] = page.hasMore
        } catch {
            artistErrorByID[artistID] = error.localizedDescription
        }
    }

    public func clearState() {
        albumDetailsByID = [:]
        albumTracksByID = [:]
        albumTracksHasMoreByID = [:]
        loadingAlbumIDs = []
        albumErrorByID = [:]

        artistsByID = [:]
        artistAlbumsByID = [:]
        artistAlbumsHasMoreByID = [:]
        artistTracksByID = [:]
        loadingArtistIDs = []
        loadingArtistAlbumsIDs = []
        artistErrorByID = [:]
    }

    private func fetchRepresentativeTracks(for artist: SpotifyArtist, artistID: String) async -> [SpotifyTrack] {
        let trimmedName = artist.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return [] }
        let escapedName = trimmedName.replacingOccurrences(of: "\"", with: "")
        do {
            let response = try await searchService.search(
                query: "artist:\"\(escapedName)\"",
                types: [.track],
                limit: 10,
                offset: 0
            )
            let matched = response.tracks.filter { track in
                guard let trackArtists = track.artists else { return false }
                return trackArtists.contains { candidate in
                    if let candidateID = candidate.id, candidateID == artistID {
                        return true
                    }
                    return candidate.name.compare(trimmedName, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
                }
            }
            return matched.isEmpty ? response.tracks : matched
        } catch {
            return []
        }
    }

    private static func deduplicateAlbums(_ albums: [SpotifyAlbum]) -> [SpotifyAlbum] {
        var seen: Set<String> = []
        var unique: [SpotifyAlbum] = []
        for album in albums {
            let key = album.id ?? album.uri ?? "\(album.name)_\(album.releaseDate ?? "")"
            if seen.insert(key).inserted {
                unique.append(album)
            }
        }
        return unique
    }
}
