#if os(iOS)
import NeoifyCore
import SwiftUI

struct iOSRootView: View {
    let session: AppSessionStore

    @State private var selectedTab = 0
    @State private var showNowPlayingSheet = false

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("歌单", systemImage: "music.note.list", value: 0) {
                NavigationStack {
                    PlaylistsListView(session: session)
                        .navigationDestination(for: PlaylistCollectionDestination.self) { destination in
                            switch destination {
                            case .likedSongs:
                                LikedSongsDetailView(session: session)
                            case .playlist(let playlist):
                                PlaylistDetailView(session: session, playlist: playlist)
                            }
                        }
                }
            }

            Tab("设置", systemImage: "gearshape.fill", value: 1) {
                NavigationStack {
                    SettingsView(session: session)
                }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory {
            MiniPlayerBar(session: session) {
                showNowPlayingSheet = true
            }
        }
        .sheet(isPresented: $showNowPlayingSheet) {
            NavigationStack {
                NowPlayingDetailView(session: session)
                    .navigationTitle("现正播放")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("完成") { showNowPlayingSheet = false }
                        }
                    }
            }
        }
    }
}
#endif
