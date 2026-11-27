#if os(iOS)
import NeoifyCore
import SwiftUI

struct iOSRootView: View {
    let session: AppSessionStore
    @Binding var focusNowPlayingTrigger: Int

    @State private var selectedTab = 0
    @State private var showNowPlayingSheet = false
    @State private var playlistsPath = NavigationPath()
    @State private var searchPath = NavigationPath()
    @State private var nowPlayingPath = NavigationPath()

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("歌单", systemImage: "music.note.list", value: 0) {
                NavigationStack(path: $playlistsPath) {
                    PlaylistsListView(session: session)
                        .neoifyCatalogDestinations(session: session)
                }
                .environment(\.neoifyNavigate) { destination in
                    playlistsPath.append(destination)
                }
            }

            Tab("搜索", systemImage: "magnifyingglass", value: 1, role: .search) {
                NavigationStack(path: $searchPath) {
                    SearchView(session: session)
                        .neoifyCatalogDestinations(session: session)
                }
                .environment(\.neoifyNavigate) { destination in
                    searchPath.append(destination)
                }
            }

            Tab("设置", systemImage: "gearshape.fill", value: 2) {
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
        .actionFeedbackOverlay(session: session)
        .onChange(of: focusNowPlayingTrigger) { _, _ in
            showNowPlayingSheet = true
        }
        .sheet(isPresented: $showNowPlayingSheet) {
            NavigationStack(path: $nowPlayingPath) {
                NowPlayingDetailView(session: session)
                    .navigationTitle("现正播放")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("完成") { showNowPlayingSheet = false }
                        }
                    }
                    .neoifyCatalogDestinations(session: session)
            }
            .environment(\.neoifyNavigate) { destination in
                nowPlayingPath.append(destination)
            }
            .actionFeedbackOverlay(session: session)
        }
        .onChange(of: showNowPlayingSheet) { _, isPresented in
            if !isPresented {
                nowPlayingPath = NavigationPath()
            }
        }
    }
}
#endif
