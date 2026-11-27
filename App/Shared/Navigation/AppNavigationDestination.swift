import NeoifyCore
import SwiftUI

enum AppNavigationDestination: Hashable {
    case likedSongs
    case playlist(SpotifyPlaylist)
    case album(SpotifyAlbum)
    case artist(SpotifyArtist)
    case listeningArchive
    case snapshotsOverview
    case playlistSnapshots(playlistID: String, playlistName: String)
    case aiPlaylistBuilder
}

typealias NeoifyNavigateAction = @MainActor @Sendable (AppNavigationDestination) -> Void

private struct NeoifyNavigateKey: EnvironmentKey {
    static let defaultValue: NeoifyNavigateAction? = nil
}

extension EnvironmentValues {
    var neoifyNavigate: NeoifyNavigateAction? {
        get { self[NeoifyNavigateKey.self] }
        set { self[NeoifyNavigateKey.self] = newValue }
    }
}

extension View {
    func neoifyCatalogDestinations(session: AppSessionStore) -> some View {
        self.navigationDestination(for: AppNavigationDestination.self) { destination in
            switch destination {
            case .likedSongs:
                LikedSongsDetailView(session: session)
            case .playlist(let playlist):
                PlaylistDetailView(session: session, playlist: playlist)
            case .album(let album):
                AlbumDetailView(session: session, album: album)
            case .artist(let artist):
                ArtistDetailView(session: session, artist: artist)
            case .listeningArchive:
                ListeningArchiveView(session: session)
            case .snapshotsOverview:
                SnapshotsOverviewView(session: session)
            case .playlistSnapshots(let playlistID, let playlistName):
                PlaylistSnapshotsView(
                    session: session,
                    spotifyPlaylistID: playlistID,
                    playlistName: playlistName
                )
            case .aiPlaylistBuilder:
                AIPlaylistBuilderView(session: session)
            }
        }
    }
}

extension SpotifyAlbum {
    var navigableID: String? {
        if let id, !id.isEmpty { return id }
        guard let uri, uri.hasPrefix("spotify:album:") else { return nil }
        let extracted = String(uri.dropFirst("spotify:album:".count))
        return extracted.isEmpty ? nil : extracted
    }
}

extension SpotifyArtist {
    var navigableID: String? {
        if let id, !id.isEmpty { return id }
        guard let uri, uri.hasPrefix("spotify:artist:") else { return nil }
        let extracted = String(uri.dropFirst("spotify:artist:".count))
        return extracted.isEmpty ? nil : extracted
    }
}

/// Reusable context-menu / menu items to jump from any track to its Album or Artist detail page.
struct TrackCatalogMenuItems: View {
    let track: SpotifyTrack
    var includeAlbum: Bool = true
    var includeArtist: Bool = true
    var onNavigate: ((AppNavigationDestination) -> Void)? = nil

    @Environment(\.neoifyNavigate) private var envNavigate

    private var navigate: ((AppNavigationDestination) -> Void)? {
        onNavigate ?? envNavigate
    }

    private var navigableAlbum: SpotifyAlbum? {
        guard includeAlbum, let album = track.album, album.navigableID != nil else { return nil }
        return album
    }

    private var navigableArtists: [SpotifyArtist] {
        guard includeArtist else { return [] }
        return (track.artists ?? []).filter { $0.navigableID != nil }
    }

    var body: some View {
        if let navigate, (navigableAlbum != nil || !navigableArtists.isEmpty) {
            Divider()

            if let album = navigableAlbum {
                Button {
                    navigate(.album(album))
                } label: {
                    Label("查看专辑", systemImage: "square.stack")
                }
            }

            if navigableArtists.count == 1, let artist = navigableArtists.first {
                Button {
                    navigate(.artist(artist))
                } label: {
                    Label("查看艺人：\(artist.name)", systemImage: "person.wave.2")
                }
            } else if navigableArtists.count > 1 {
                Menu {
                    ForEach(navigableArtists, id: \.stableID) { artist in
                        Button {
                            navigate(.artist(artist))
                        } label: {
                            Text(artist.name)
                        }
                    }
                } label: {
                    Label("查看艺人", systemImage: "person.wave.2")
                }
            }
        }
    }
}
