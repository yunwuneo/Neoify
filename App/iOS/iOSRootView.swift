#if os(iOS)
import NeoifyCore
import SwiftUI

enum iOSTab: Hashable {
    case nowPlaying
    case library
    case settings
    case search
}

struct iOSRootView: View {
    let session: AppSessionStore
    @Binding var focusNowPlayingTrigger: Int

    @AppStorage(NeoifyPreferencesKey.dynamicAmbientEnabled) private var dynamicAmbientEnabled = true
    @Environment(\.colorScheme) private var colorScheme

    /// Opens directly into the primary Now Playing tab on launch.
    @State private var selectedTab: iOSTab = .nowPlaying
    @State private var nowPlayingPath = NavigationPath()
    @State private var libraryPath = NavigationPath()
    @State private var searchPath = NavigationPath()

    private var palette: ArtworkPalette {
        session.artworkPaletteStore.palette(for: session.playerStore.currentTrack?.artworkURL)
    }

    private var accentColor: Color {
        palette.resolvedAccentColor(for: colorScheme, dynamicEnabled: dynamicAmbientEnabled)
    }

    /// Hide the bottom MiniPlayer while viewing the root Now Playing tab so controls never duplicate.
    private var shouldShowMiniPlayer: Bool {
        selectedTab != .nowPlaying || !nowPlayingPath.isEmpty
    }

    var body: some View {
        tabContent
            .tint(accentColor)
            .tabBarMinimizeBehavior(.onScrollDown)
            .neoifyTabBottomAccessory(isEnabled: shouldShowMiniPlayer) {
                MiniPlayerBar(session: session) {
                    jumpToNowPlaying()
                }
            }
            .actionFeedbackOverlay(session: session)
            .onChange(of: focusNowPlayingTrigger) { _, _ in
                jumpToNowPlaying()
            }
    }

    private var tabContent: some View {
        TabView(selection: $selectedTab) {
            Tab("播放", systemImage: "play.circle.fill", value: iOSTab.nowPlaying) {
                NavigationStack(path: $nowPlayingPath) {
                    NowPlayingDetailView(session: session)
                        .toolbar(.hidden, for: .navigationBar)
                        .neoifyCatalogDestinations(session: session)
                }
                .neoifyIOS26FallbackMiniPlayer(
                    isVisible: !nowPlayingPath.isEmpty,
                    session: session,
                    accentColor: accentColor,
                    onExpand: jumpToNowPlaying
                )
                .environment(\.neoifyNavigate) { destination in
                    nowPlayingPath.append(destination)
                }
            }

            Tab("音乐库", systemImage: "square.stack.fill", value: iOSTab.library) {
                NavigationStack(path: $libraryPath) {
                    PlaylistsListView(session: session)
                        .neoifyCatalogDestinations(session: session)
                }
                .neoifyIOS26FallbackMiniPlayer(
                    isVisible: true,
                    session: session,
                    accentColor: accentColor,
                    onExpand: jumpToNowPlaying
                )
                .environment(\.neoifyNavigate) { destination in
                    libraryPath.append(destination)
                }
            }

            Tab("设置", systemImage: "gearshape.fill", value: iOSTab.settings) {
                NavigationStack {
                    SettingsView(session: session)
                }
                .neoifyIOS26FallbackMiniPlayer(
                    isVisible: true,
                    session: session,
                    accentColor: accentColor,
                    onExpand: jumpToNowPlaying
                )
            }

            Tab("搜索", systemImage: "magnifyingglass", value: iOSTab.search, role: .search) {
                NavigationStack(path: $searchPath) {
                    SearchView(session: session)
                        .neoifyCatalogDestinations(session: session)
                }
                .neoifyIOS26FallbackMiniPlayer(
                    isVisible: true,
                    session: session,
                    accentColor: accentColor,
                    onExpand: jumpToNowPlaying
                )
                .environment(\.neoifyNavigate) { destination in
                    searchPath.append(destination)
                }
            }
        }
    }

    private func jumpToNowPlaying() {
        withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
            nowPlayingPath = NavigationPath()
            selectedTab = .nowPlaying
        }
    }
}

private extension View {
    @ViewBuilder
    func neoifyTabBottomAccessory<Accessory: View>(
        isEnabled: Bool,
        @ViewBuilder content: @escaping () -> Accessory
    ) -> some View {
        if #available(iOS 26.1, *) {
            self.tabViewBottomAccessory(isEnabled: isEnabled, content: content)
        } else {
            self
        }
    }

    /// On iOS 26.0 (prior to `tabViewBottomAccessory(isEnabled:)`), renders a matching floating Liquid Glass
    /// MiniPlayer pill only on non-root-Now-Playing screens so the primary Now Playing tab stays spotless.
    @ViewBuilder
    func neoifyIOS26FallbackMiniPlayer(
        isVisible: Bool,
        session: AppSessionStore,
        accentColor: Color,
        onExpand: @escaping () -> Void
    ) -> some View {
        if #available(iOS 26.1, *) {
            self
        } else {
            self.safeAreaInset(edge: .bottom, spacing: 0) {
                if isVisible {
                    MiniPlayerBar(session: session, onExpand: onExpand)
                        .neoifyGlassPill(tint: accentColor.opacity(0.08), interactive: true)
                        .shadow(color: .black.opacity(0.16), radius: 14, y: 6)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 8)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.34, dampingFraction: 0.84), value: isVisible)
        }
    }
}
#endif
