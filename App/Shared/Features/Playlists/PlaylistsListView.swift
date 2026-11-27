import NeoifyCore
import SwiftUI

enum PlaylistCollectionDestination: Hashable {
    case likedSongs
    case playlist(SpotifyPlaylist)
}

struct PlaylistsListView: View {
    let session: AppSessionStore

    @State private var showCreatePlaylist = false

    private var libraryStore: LibraryStore { session.libraryStore }

    var body: some View {
        List {
            Section("音乐库") {
                NavigationLink(value: PlaylistCollectionDestination.likedSongs) {
                    LikedSongsRowView(count: libraryStore.savedTracksTotal)
                }
            }

            Section("我的歌单") {
                if libraryStore.isLoadingPlaylists && libraryStore.playlists.isEmpty {
                    HStack {
                        Spacer()
                        ProgressView("正在加载歌单…")
                        Spacer()
                    }
                    .padding(.vertical, 16)
                } else if libraryStore.playlists.isEmpty {
                    Text("暂无歌单，下拉或点击右上角刷新。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(libraryStore.playlists) { playlist in
                        NavigationLink(value: PlaylistCollectionDestination.playlist(playlist)) {
                            PlaylistRowView(playlist: playlist)
                        }
                        .onAppear {
                            Task {
                                await libraryStore.loadMorePlaylistsIfNeeded(currentPlaylistID: playlist.id)
                            }
                        }
                    }

                    if libraryStore.hasMorePlaylists {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                        .listRowSeparator(.hidden)
                    }
                }
            }
        }
        .refreshable {
            async let playlistsTask: Void = libraryStore.loadPlaylists(reset: true)
            async let savedTask: Void = libraryStore.loadSavedTracks(reset: true)
            _ = await (playlistsTask, savedTask)
        }
        .navigationTitle("歌单")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    showCreatePlaylist = true
                } label: {
                    Image(systemName: "plus")
                }
                .help("新建歌单")

                Button {
                    Task {
                        async let playlistsTask: Void = libraryStore.loadPlaylists(reset: true)
                        async let savedTask: Void = libraryStore.loadSavedTracks(reset: true)
                        _ = await (playlistsTask, savedTask)
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("刷新歌单与我点赞的歌曲")
            }
        }
        .sheet(isPresented: $showCreatePlaylist) {
            CreatePlaylistSheet(session: session)
        }
        .task {
            if libraryStore.playlists.isEmpty {
                await libraryStore.loadPlaylists(reset: true)
            }
            if libraryStore.savedTracksTotal == nil {
                await libraryStore.loadSavedTracks(reset: true)
            }
        }
    }
}

struct LikedSongsRowView: View {
    let count: Int?

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                LinearGradient(
                    colors: [
                        Color.indigo,
                        Color.purple.opacity(0.85),
                        Color.teal.opacity(0.75)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Image(systemName: "heart.fill")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 44, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text("我点赞的歌曲")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(subtitleText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }

    private var subtitleText: String {
        if let count {
            return "歌单 · \(count) 首"
        }
        return "你收藏的 Spotify 曲目"
    }
}

struct PlaylistRowView: View {
    let playlist: SpotifyPlaylist

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(url: playlist.artworkURL, cornerRadius: 8, placeholderSymbol: "music.note.list")
                .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 2) {
                Text(playlist.name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                HStack(spacing: 4) {
                    if let owner = playlist.owner?.bestName {
                        Text(owner)
                    }
                    if let count = playlist.knownItemCount {
                        Text("·")
                        Text("\(count) 首")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }
}
