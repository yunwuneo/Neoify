import NeoifyCore
import SwiftUI

struct LikedSongsDetailView: View {
    let session: AppSessionStore

    @AppStorage(NeoifyPreferencesKey.dynamicAmbientEnabled) private var dynamicAmbientEnabled = true
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.neoifyNavigate) private var navigate
    @State private var trackForAddToPlaylist: SpotifyTrack?

    private var libraryStore: LibraryStore { session.libraryStore }
    private var playerStore: PlayerStore { session.playerStore }

    private var entries: [SpotifySavedTrack] {
        libraryStore.savedTracks
    }

    private var allLoadedURIs: [String] {
        entries.map(\.track.uri)
    }

    private static let likedSongsPalette = ArtworkPalette(
        dominant: NeoifyCore.RGBColor(red: 0.34, green: 0.28, blue: 0.88),
        secondary: NeoifyCore.RGBColor(red: 0.16, green: 0.68, blue: 0.72),
        accent: NeoifyCore.RGBColor(red: 0.54, green: 0.48, blue: 0.98),
        ambientBase: NeoifyCore.RGBColor(red: 0.10, green: 0.08, blue: 0.22)
    )

    private var accentColor: Color {
        Self.likedSongsPalette.resolvedAccentColor(for: colorScheme, dynamicEnabled: dynamicAmbientEnabled)
    }

    var body: some View {
        List {
            EditorialHeroHeader(
                palette: Self.likedSongsPalette,
                badge: "个人收藏",
                title: "我点赞的歌曲",
                description: nil,
                metadataItems: ["\(libraryStore.savedTracksTotal ?? entries.count) 首已收藏曲目"]
            ) {
                ZStack {
                    LinearGradient(
                        colors: [
                            Color.indigo,
                            Color.purple.opacity(0.88),
                            Color.teal.opacity(0.80)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Image(systemName: "heart.fill")
                        .font(.system(size: 64, weight: .semibold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
                }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(.white.opacity(0.22), lineWidth: 0.75)
                )
            } subtitle: {
                EmptyView()
            } actions: {
                GlassEffectContainer(spacing: 12) {
                    HStack(spacing: 12) {
                        HeroPrimaryActionButton(
                            title: "播放",
                            systemImage: "play.fill",
                            accentColor: accentColor,
                            isDisabled: entries.isEmpty
                        ) {
                            Task { await playerStore.playTracks(uris: allLoadedURIs) }
                        }

                        HeroSecondaryActionButton(
                            title: "随机播放",
                            systemImage: "shuffle",
                            accentColor: accentColor,
                            isDisabled: entries.isEmpty
                        ) {
                            HapticFeedbackManager.selection()
                            Task { await playerStore.playTracks(uris: allLoadedURIs.shuffled()) }
                        }
                    }
                }
            }
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)

            if libraryStore.isLoadingSavedTracks && entries.isEmpty {
                HStack {
                    Spacer()
                    ProgressView("正在加载我点赞的歌曲…")
                        .tint(accentColor)
                    Spacer()
                }
                .padding(.vertical, 36)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            } else if entries.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "heart")
                        .font(.title)
                        .foregroundStyle(.secondary)
                    Text("你还没有点赞的歌曲")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 36)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            } else {
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    trackRow(track: entry.track, index: index)
                        .listRowInsets(EdgeInsets(top: 2, leading: 12, bottom: 2, trailing: 12))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .onAppear {
                            Task {
                                await libraryStore.loadMoreSavedTracksIfNeeded(currentIndex: index)
                            }
                        }
                }

                if libraryStore.hasMoreSavedTracks {
                    HStack {
                        Spacer()
                        if libraryStore.isLoadingSavedTracks {
                            ProgressView()
                                .tint(accentColor)
                        } else {
                            Button("加载更多") {
                                Task { await libraryStore.loadSavedTracks(reset: false) }
                            }
                            .buttonStyle(NeoifyPressScaleButtonStyle())
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .neoifyGlassPill(interactive: true)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 14)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .navigationTitle("我点赞的歌曲")
        .toolbar {
            if let navigate, let snapshotID = session.likedSongsSnapshotID {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        HapticFeedbackManager.selection()
                        navigate(.playlistSnapshots(
                            playlistID: snapshotID,
                            playlistName: PlaylistSnapshotStore.likedSongsName
                        ))
                    } label: {
                        Label("防丢快照", systemImage: "externaldrive.badge.timemachine")
                            .labelStyle(.iconOnly)
                    }
                    .help("防丢快照与版本对比")
                }
            }
        }
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #else
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        #endif
        .refreshable {
            await libraryStore.loadSavedTracks(reset: true)
        }
        .task {
            if entries.isEmpty {
                await libraryStore.loadSavedTracks(reset: true)
            }
        }
        .sheet(item: $trackForAddToPlaylist) { track in
            AddToPlaylistSheet(session: session, track: track)
        }
    }

    private func trackRow(track: SpotifyTrack, index: Int) -> some View {
        let isCurrent = playerStore.currentTrack?.uri == track.uri
        let isSaved = libraryStore.isSaved(uri: track.uri)

        return TrackRowView(
            track: track,
            leadingStyle: .indexAndArtwork(index + 1),
            isCurrent: isCurrent,
            isPlaying: playerStore.isPlaying,
            isSaved: isSaved,
            accentColor: accentColor,
            onTap: {
                Task {
                    await playerStore.playTracks(uris: allLoadedURIs, offsetURI: track.uri)
                }
            },
            onToggleFavorite: {
                Task { await session.toggleTrackFavorite(uri: track.uri) }
            }
        ) {
            likedTrackActionButtons(for: track)
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                HapticFeedbackManager.selection()
                Task { await session.addTrackToQueue(track) }
            } label: {
                Label("待播队列", systemImage: "text.badge.plus")
            }
            .tint(accentColor)
        }
    }

    @ViewBuilder
    private func likedTrackActionButtons(for track: SpotifyTrack) -> some View {
        Button {
            Task {
                await playerStore.playTracks(uris: allLoadedURIs, offsetURI: track.uri)
            }
        } label: {
            Label("立即播放", systemImage: "play.fill")
        }

        Button {
            Task { await session.addTrackToQueue(track) }
        } label: {
            Label("添加到待播队列", systemImage: "text.badge.plus")
        }

        Button {
            trackForAddToPlaylist = track
        } label: {
            Label("添加到歌单…", systemImage: "music.note.list")
        }

        Button {
            Task { await session.toggleTrackFavorite(uri: track.uri) }
        } label: {
            Label("取消点赞", systemImage: "heart.slash")
        }

        TrackCatalogMenuItems(track: track)
    }
}
