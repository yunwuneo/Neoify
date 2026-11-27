import NeoifyCore
import SwiftUI

struct NowPlayingDetailView: View {
    private enum WidePanelMode: String, CaseIterable, Identifiable {
        case lyrics = "歌词"
        case queue = "待播队列"
        case devices = "设备"

        var id: String { rawValue }

        var systemImage: String {
            switch self {
            case .lyrics: return "quote.bubble"
            case .queue: return "list.bullet"
            case .devices: return "hifispeaker.2"
            }
        }
    }

    let session: AppSessionStore

    @AppStorage(NeoifyPreferencesKey.dynamicAmbientEnabled) private var dynamicAmbientEnabled = true
    @AppStorage(NeoifyPreferencesKey.desktopSplitStageEnabled) private var desktopSplitStageEnabled = true
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.neoifyNavigate) private var navigate
    #if os(macOS)
    @Environment(\.macCommandRouter) private var commandRouter
    #endif

    @State private var showDevicesSheet = false
    @State private var showQueueSheet = false
    @State private var showCompactLyrics = false
    @State private var widePanelMode: WidePanelMode = .lyrics
    @State private var trackForAddToPlaylist: SpotifyTrack?
    @State private var skipBackwardBounce = 0
    @State private var skipForwardBounce = 0
    @State private var favoriteBounce = 0
    @State private var artworkDragOffsetX: CGFloat = 0
    @State private var showDoubleTapHeartBloom = false

    private var playerStore: PlayerStore { session.playerStore }

    private var palette: ArtworkPalette {
        session.artworkPaletteStore.palette(for: playerStore.currentTrack?.artworkURL)
    }

    private var accentColor: Color {
        palette.resolvedAccentColor(for: colorScheme, dynamicEnabled: dynamicAmbientEnabled)
    }

    private var artworkGlowColor: Color {
        palette.resolvedDominantGlow(for: colorScheme, dynamicEnabled: dynamicAmbientEnabled)
    }

    private var deviceStatusLabel: String {
        if let name = playerStore.activeDevice?.name {
            return name
        }
        if !playerStore.devices.isEmpty {
            return "未连接 · \(playerStore.devices.count) 台可用"
        }
        return "未连接设备"
    }

    private var deviceStatusIcon: String {
        if let type = playerStore.activeDevice?.type {
            return deviceIconName(for: type)
        }
        return playerStore.devices.isEmpty ? "hifispeaker.slash" : "hifispeaker.2"
    }

    var body: some View {
        GeometryReader { geometry in
            let isWideStage = geometry.size.width >= 760

            ZStack {
                AmbientArtworkBackground(
                    palette: palette,
                    isPlaying: playerStore.isPlaying,
                    intensity: .immersive
                )
                .ignoresSafeArea()

                if isWideStage {
                    wideStageLayout(size: geometry.size)
                } else {
                    compactStageLayout(size: geometry.size)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .trackArtworkPalette(
            url: playerStore.currentTrack?.artworkURL,
            store: session.artworkPaletteStore
        )
        #if os(macOS)
        .onChange(of: commandRouter?.toggleLyricsTrigger ?? 0) { _, _ in
            guard playerStore.currentTrack != nil else { return }
            withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
                if desktopSplitStageEnabled && widePanelMode == .lyrics {
                    desktopSplitStageEnabled = false
                } else {
                    widePanelMode = .lyrics
                    desktopSplitStageEnabled = true
                }
                showCompactLyrics.toggle()
            }
        }
        .onChange(of: commandRouter?.openQueueTrigger ?? 0) { _, _ in
            withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
                widePanelMode = .queue
                desktopSplitStageEnabled = true
            }
        }
        .onChange(of: commandRouter?.openDevicesTrigger ?? 0) { _, _ in
            withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
                widePanelMode = .devices
                desktopSplitStageEnabled = true
            }
        }
        #endif
        .sheet(isPresented: $showDevicesSheet) {
            DevicePickerView(playerStore: playerStore, cloudSyncStore: session.cloudSyncStore, accentColor: accentColor)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
                #if os(macOS)
                .frame(minWidth: 360, minHeight: 300)
                #endif
        }
        .sheet(isPresented: $showQueueSheet) {
            QueueSheetView(session: session, accentColor: accentColor) { destination in
                showQueueSheet = false
                navigate?(destination)
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            #if os(macOS)
            .frame(minWidth: 400, minHeight: 440)
            #endif
        }
        .sheet(item: $trackForAddToPlaylist) { track in
            AddToPlaylistSheet(session: session, track: track)
        }
    }

    // MARK: - Compact Stage Layout (iPhone Portrait / Narrow Window — Single-Viewport Full Immersion)

    private func compactStageLayout(size: CGSize) -> some View {
        let artworkSize = min(size.width - 56, max(196, size.height * 0.39))

        return VStack(spacing: 0) {
            compactTopBar
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 6)

            if playerStore.isRateLimited {
                rateLimitBanner
                    .padding(.horizontal, 20)
                    .padding(.bottom, 6)
            }

            if showCompactLyrics {
                compactLyricsStage
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            } else {
                Spacer(minLength: 8)

                heroArtwork(size: artworkSize, cornerRadius: 22)
                    .padding(.horizontal, 24)

                Spacer(minLength: 14)

                VStack(spacing: size.height < 700 ? 14 : 18) {
                    metadataRow(titleFont: .title3.weight(.bold))

                    ProgressScrubberView(playerStore: playerStore, accentColor: accentColor)

                    transportControls(isCompact: size.height < 700)

                    if playerStore.canAdjustVolume {
                        FluidVolumeControl(playerStore: playerStore, accentColor: accentColor)
                    }

                    if let error = playerStore.lastErrorMessage, !playerStore.isRateLimited {
                        inlineErrorBanner(error)
                    }
                }
                .padding(.horizontal, 24)
                .frame(maxWidth: 460)

                Spacer(minLength: 10)
            }

            compactBottomDock
                .padding(.horizontal, 28)
                .padding(.top, 4)
                .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.spring(response: 0.38, dampingFraction: 0.84), value: showCompactLyrics)
    }

    private var compactTopBar: some View {
        HStack(spacing: 10) {
            // Compact Connect Device Pill — understated even when no device is connected.
            Button {
                HapticFeedbackManager.selection()
                showDevicesSheet = true
            } label: {
                HStack(spacing: 6) {
                    if playerStore.activeDevice != nil && playerStore.isPlaying {
                        PlayingEqualizerView(isPlaying: true, tint: accentColor, barWidth: 2, maxHeight: 10)
                    } else {
                        Image(systemName: deviceStatusIcon)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(playerStore.activeDevice != nil ? accentColor : .secondary)
                    }

                    Text(deviceStatusLabel)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(playerStore.activeDevice != nil ? .primary : .secondary)
                        .lineLimit(1)

                    if playerStore.isShowingCachedPlayback {
                        Text("· 上次播放")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }

                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
            }
            .buttonStyle(NeoifyPressScaleButtonStyle())
            .neoifyGlassPill(
                tint: playerStore.activeDevice != nil ? accentColor.opacity(0.14) : nil,
                interactive: true
            )
            .help("切换 Spotify Connect 设备")

            Spacer(minLength: 8)

            // Sync & More Menu
            if let track = playerStore.currentTrack {
                Menu {
                    trackMoreMenuItems(track: track)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(NeoifyPressScaleButtonStyle())
                .neoifyGlassCircle(interactive: true)
                .help("更多曲目操作")
            } else {
                Button {
                    HapticFeedbackManager.selection()
                    Task { await playerStore.refreshPlaybackState(includeQueue: true) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(NeoifyPressScaleButtonStyle())
                .neoifyGlassCircle(interactive: true)
                .help("同步播放状态")
            }
        }
    }

    private var compactLyricsStage: some View {
        VStack(spacing: 10) {
            // Compact floating track pill above lyrics
            HStack(spacing: 12) {
                ArtworkView(
                    url: playerStore.currentTrack?.artworkURL,
                    cornerRadius: 10,
                    preservePreviousDuringTransition: true
                )
                .frame(width: 46, height: 46)
                .shadow(color: artworkGlowColor.opacity(0.32), radius: 10, y: 4)
                .onTapGesture {
                    HapticFeedbackManager.selection()
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
                        showCompactLyrics = false
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    MarqueeText(
                        text: playerStore.currentTrack?.name ?? "未在播放",
                        font: .subheadline.weight(.bold)
                    )
                    Text(playerStore.currentTrack?.artistNames ?? "")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                if playerStore.currentTrack != nil {
                    favoriteHeartButton(size: 32)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .neoifyGlassCard(cornerRadius: 16, tint: accentColor.opacity(0.08))
            .padding(.horizontal, 20)

            LyricsView(session: session, stageStyle: .immersive, accentColor: accentColor)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            VStack(spacing: 10) {
                ProgressScrubberView(playerStore: playerStore, compact: true, accentColor: accentColor)
                transportControls(isCompact: true)
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: 460)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var compactBottomDock: some View {
        HStack(spacing: 0) {
            Button {
                HapticFeedbackManager.selection()
                withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
                    showCompactLyrics.toggle()
                }
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: showCompactLyrics ? "quote.bubble.fill" : "quote.bubble")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(showCompactLyrics ? accentColor : .secondary)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 44, height: 32)
                    ActiveControlDot(isActive: showCompactLyrics, color: accentColor)
                }
            }
            .buttonStyle(NeoifyPressScaleButtonStyle())
            .disabled(playerStore.currentTrack == nil)
            .opacity(playerStore.currentTrack == nil ? 0.38 : 1.0)
            .accessibilityLabel("同步歌词")

            Spacer()

            Button {
                HapticFeedbackManager.selection()
                showDevicesSheet = true
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: "hifispeaker.2.fill")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(playerStore.activeDevice != nil ? accentColor : .secondary)
                        .frame(width: 44, height: 32)
                    ActiveControlDot(isActive: playerStore.activeDevice != nil, color: accentColor)
                }
            }
            .buttonStyle(NeoifyPressScaleButtonStyle())
            .accessibilityLabel("播放设备")

            Spacer()

            Button {
                HapticFeedbackManager.selection()
                showQueueSheet = true
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 32)
                    ActiveControlDot(isActive: false, color: accentColor)
                }
            }
            .buttonStyle(NeoifyPressScaleButtonStyle())
            .accessibilityLabel("待播队列")
        }
        .frame(maxWidth: 320)
    }

    // MARK: - Wide Split-Stage Layout (macOS & iPad Landscape — Cinematic Stage)

    private func wideStageLayout(size: CGSize) -> some View {
        let showSplit = desktopSplitStageEnabled
        let artworkMaxDimension: CGFloat = showSplit
            ? min(size.width * 0.32, size.height * 0.44, 340)
            : min(size.width * 0.42, size.height * 0.46, 390)
        let artworkSize = max(210, artworkMaxDimension)

        return ZStack(alignment: .topTrailing) {
            VStack(spacing: 0) {
                if playerStore.isRateLimited {
                    rateLimitBanner
                        .frame(maxWidth: 640)
                        .padding(.top, 16)
                        .padding(.horizontal, 28)
                }

                HStack(spacing: showSplit ? 44 : 0) {
                    // Left Stage: Hero Cover + Controls
                    VStack(spacing: 0) {
                        Spacer(minLength: 16)

                        heroArtwork(size: artworkSize, cornerRadius: 24)

                        Spacer(minLength: 20)

                        VStack(spacing: 16) {
                            metadataRow(titleFont: .title2.weight(.bold))

                            ProgressScrubberView(playerStore: playerStore, accentColor: accentColor)

                            transportControls(isCompact: false)

                            if playerStore.canAdjustVolume {
                                FluidVolumeControl(playerStore: playerStore, accentColor: accentColor)
                            }

                            wideFooterRow

                            if let error = playerStore.lastErrorMessage, !playerStore.isRateLimited {
                                inlineErrorBanner(error)
                            }
                        }
                        .frame(maxWidth: showSplit ? 400 : 450)

                        Spacer(minLength: 20)
                    }
                    .frame(maxWidth: showSplit ? 440 : 520, maxHeight: .infinity)

                    // Right Stage: Live Synced Lyrics / Queue / Devices
                    if showSplit {
                        wideSidePanel
                            .frame(maxWidth: 560, maxHeight: .infinity)
                            .padding(.vertical, 26)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 36)
                .frame(maxWidth: 1180, maxHeight: .infinity)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            // Floating top-right Zen / Split-Stage toggle
            Button {
                HapticFeedbackManager.selection()
                withAnimation(.spring(response: 0.42, dampingFraction: 0.84)) {
                    desktopSplitStageEnabled.toggle()
                }
            } label: {
                Label(
                    showSplit ? "纯粹模式" : "歌词与队列",
                    systemImage: showSplit ? "rectangle.center.inset.filled" : "sidebar.right"
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
            }
            .buttonStyle(NeoifyPressScaleButtonStyle())
            .neoifyGlassPill(interactive: true)
            .neoifyHoverScale(1.04)
            .padding(.top, 18)
            .padding(.trailing, 24)
            .help(showSplit ? "隐藏右侧歌词与队列面板" : "展开右侧歌词、队列与设备面板")
        }
        .animation(.spring(response: 0.42, dampingFraction: 0.84), value: desktopSplitStageEnabled)
    }

    private var wideSidePanel: some View {
        VStack(spacing: 14) {
            // Segmented Liquid Glass Mode Switcher
            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 4) {
                    ForEach(WidePanelMode.allCases) { mode in
                        let isSelected = (widePanelMode == mode)
                        Button {
                            HapticFeedbackManager.selection()
                            withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
                                widePanelMode = mode
                            }
                        } label: {
                            Label(mode.rawValue, systemImage: mode.systemImage)
                                .font(.caption.weight(isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? .primary : .secondary)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(isSelected ? accentColor.opacity(0.24) : Color.clear)
                                )
                        }
                        .buttonStyle(NeoifyPressScaleButtonStyle())
                    }
                }
                .padding(4)
                .neoifyGlassPill(interactive: false)
            }
            .padding(.top, 20)

            // Active Side Panel Canvas
            Group {
                switch widePanelMode {
                case .lyrics:
                    LyricsView(session: session, stageStyle: .desktopStage, accentColor: accentColor)
                case .queue:
                    QueueSheetView(session: session, embedded: true, accentColor: accentColor) { destination in
                        navigate?(destination)
                    }
                case .devices:
                    ScrollView(showsIndicators: false) {
                        DevicePickerView(playerStore: playerStore, cloudSyncStore: session.cloudSyncStore, accentColor: accentColor)
                            .padding(.top, 8)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id(widePanelMode)
            .transition(.opacity)
        }
        .animation(.easeInOut(duration: 0.2), value: widePanelMode)
    }

    private var wideFooterRow: some View {
        HStack(spacing: 10) {
            Button {
                HapticFeedbackManager.selection()
                withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
                    widePanelMode = .devices
                    desktopSplitStageEnabled = true
                }
            } label: {
                HStack(spacing: 7) {
                    if playerStore.activeDevice != nil && playerStore.isPlaying {
                        PlayingEqualizerView(isPlaying: true, tint: accentColor, barWidth: 2, maxHeight: 10)
                    } else {
                        Image(systemName: deviceStatusIcon)
                            .foregroundStyle(playerStore.activeDevice != nil ? accentColor : .secondary)
                    }
                    Text(deviceStatusLabel)
                        .foregroundStyle(playerStore.activeDevice != nil ? .primary : .secondary)
                        .lineLimit(1)
                    if playerStore.isShowingCachedPlayback {
                        Text("· 上次播放")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
                .font(.caption.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
            }
            .buttonStyle(NeoifyPressScaleButtonStyle())
            .neoifyGlassPill(
                tint: playerStore.activeDevice != nil ? accentColor.opacity(0.16) : nil,
                interactive: true
            )
            .neoifyHoverScale(1.03)
            .help("切换 Spotify Connect 设备 (⇧⌘D)")

            Spacer()

            if let track = playerStore.currentTrack {
                Menu {
                    trackMoreMenuItems(track: track)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(NeoifyPressScaleButtonStyle())
                .neoifyGlassCircle(interactive: true)
                .neoifyHoverScale(1.06)
                .help("更多曲目操作")
            }
        }
    }

    // MARK: - Hero Artwork with Interactive Gestures (Swipe-to-Skip & Double-Tap-to-Like)

    private func heroArtwork(size: CGFloat, cornerRadius: CGFloat) -> some View {
        let playingScale: CGFloat = (playerStore.isPlaying || reduceMotion) ? 1.0 : 0.91
        let dragProgress = min(1.0, abs(artworkDragOffsetX) / 96.0)
        let tiltAngle = reduceMotion ? 0 : Double(artworkDragOffsetX / 22.0)

        return ZStack {
            ArtworkView(
                url: playerStore.currentTrack?.artworkURL,
                cornerRadius: cornerRadius,
                preservePreviousDuringTransition: true
            )
            .frame(width: size, height: size)
            .scaleEffect(playingScale * (1.0 - dragProgress * 0.04))
            .offset(x: artworkDragOffsetX * 0.45)
            .rotation3DEffect(.degrees(tiltAngle), axis: (x: 0, y: 1, z: 0))
            .shadow(
                color: artworkGlowColor.opacity(playerStore.isPlaying ? 0.50 : 0.22),
                radius: playerStore.isPlaying ? 36 : 18,
                y: playerStore.isPlaying ? 18 : 10
            )
            .shadow(color: .black.opacity(0.24), radius: 14, y: 8)
            .overlay {
                if dragProgress > 0.25 {
                    let isSwipingToNext = artworkDragOffsetX < 0
                    Image(systemName: isSwipingToNext ? "forward.fill" : "backward.fill")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(18)
                        .neoifyGlassCircle(tint: accentColor.opacity(0.30), interactive: false)
                        .opacity(min(1.0, (dragProgress - 0.22) * 1.4))
                        .scaleEffect(0.85 + dragProgress * 0.2)
                }
            }
            .overlay {
                if showDoubleTapHeartBloom {
                    Image(systemName: (playerStore.isCurrentTrackSaved ?? false) ? "heart.fill" : "heart.slash.fill")
                        .font(.system(size: 56, weight: .bold))
                        .foregroundStyle(accentColor)
                        .shadow(color: accentColor.opacity(0.55), radius: 18)
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .onTapGesture(count: 2) {
                guard playerStore.currentTrack != nil else { return }
                let willSave = !(playerStore.isCurrentTrackSaved ?? false)
                favoriteBounce += 1
                HapticFeedbackManager.favorite(willSave: willSave)
                Task { await session.toggleCurrentTrackFavorite() }

                withAnimation(.spring(response: 0.30, dampingFraction: 0.65)) {
                    showDoubleTapHeartBloom = true
                }
                Task {
                    try? await Task.sleep(for: .milliseconds(720))
                    withAnimation(.easeOut(duration: 0.25)) {
                        showDoubleTapHeartBloom = false
                    }
                }
            }
            .gesture(
                DragGesture(minimumDistance: 24)
                    .onChanged { value in
                        guard playerStore.currentTrack != nil,
                              abs(value.translation.width) > abs(value.translation.height) * 1.25 else {
                            return
                        }
                        artworkDragOffsetX = max(-140, min(140, value.translation.width))
                    }
                    .onEnded { value in
                        let threshold: CGFloat = 64
                        let dx = value.translation.width
                        withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) {
                            artworkDragOffsetX = 0
                        }
                        guard playerStore.currentTrack != nil,
                              abs(dx) > threshold,
                              abs(dx) > abs(value.translation.height) * 1.25 else {
                            return
                        }
                        HapticFeedbackManager.trackSkip()
                        if dx < 0 {
                            skipForwardBounce += 1
                            Task { await playerStore.skipToNext() }
                        } else {
                            skipBackwardBounce += 1
                            Task { await playerStore.skipToPrevious() }
                        }
                    }
            )
            .animation(.spring(response: 0.52, dampingFraction: 0.74), value: playerStore.isPlaying)
            .animation(.easeInOut(duration: 0.75), value: palette)
        }
    }

    // MARK: - Metadata Row

    private func metadataRow(titleFont: Font) -> some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                MarqueeText(
                    text: playerStore.currentTrack?.name ?? "未在播放",
                    font: titleFont
                )

                HStack(spacing: 6) {
                    artistMetadataLink

                    if let album = playerStore.currentTrack?.album, !album.name.isEmpty {
                        Text("·")
                            .font(.subheadline)
                            .foregroundStyle(.tertiary)
                        albumMetadataLink(album: album)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if playerStore.currentTrack != nil {
                favoriteHeartButton(size: 38)
            }
        }
    }

    private func favoriteHeartButton(size: CGFloat) -> some View {
        let isSaved = playerStore.isCurrentTrackSaved ?? false

        return Button {
            let willSave = !isSaved
            favoriteBounce += 1
            HapticFeedbackManager.favorite(willSave: willSave)
            Task { await session.toggleCurrentTrackFavorite() }
        } label: {
            Image(systemName: isSaved ? "heart.fill" : "heart")
                .font(.system(size: size * 0.54, weight: .semibold))
                .foregroundStyle(isSaved ? accentColor : .secondary)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: favoriteBounce)
                .frame(width: size, height: size)
                .contentShape(Circle())
        }
        .buttonStyle(NeoifyPressScaleButtonStyle())
        .neoifyHoverScale(1.1)
        .help(isSaved ? "取消收藏 (⌘L)" : "收藏到音乐库 (⌘L)")
    }

    @ViewBuilder
    private var artistMetadataLink: some View {
        let artists = (playerStore.currentTrack?.artists ?? []).filter { $0.navigableID != nil }
        if let navigate, artists.count == 1, let artist = artists.first {
            Button {
                HapticFeedbackManager.selection()
                navigate(.artist(artist))
            } label: {
                Text(playerStore.currentTrack?.artistNames ?? artist.name)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .buttonStyle(.plain)
            .help("查看艺人详情")
        } else if let navigate, artists.count > 1 {
            Menu {
                ForEach(artists, id: \.stableID) { artist in
                    Button {
                        HapticFeedbackManager.selection()
                        navigate(.artist(artist))
                    } label: {
                        Label(artist.name, systemImage: "person.wave.2")
                    }
                }
            } label: {
                Text(playerStore.currentTrack?.artistNames ?? "")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .buttonStyle(.plain)
            .help("选择艺人查看详情")
        } else {
            Text(playerStore.currentTrack?.artistNames ?? "从音乐库或搜索选择音乐开始播放")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private func albumMetadataLink(album: SpotifyAlbum) -> some View {
        if album.navigableID != nil, let navigate {
            Button {
                HapticFeedbackManager.selection()
                navigate(.album(album))
            } label: {
                Text(album.name)
                    .font(.subheadline)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            .buttonStyle(.plain)
            .help("查看专辑详情")
        } else {
            Text(album.name)
                .font(.subheadline)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
    }

    // MARK: - Sculpted Transport Controls (Disciplined Glass Hierarchy)

    private func transportControls(isCompact: Bool) -> some View {
        let playSize: CGFloat = isCompact ? 58 : 66
        let skipFont: Font = isCompact ? .title2 : .system(size: 27, weight: .semibold)
        let secondaryFont: Font = isCompact ? .body.weight(.semibold) : .system(size: 18, weight: .semibold)

        return HStack(spacing: 0) {
            // Shuffle
            Button {
                HapticFeedbackManager.selection()
                Task { await playerStore.toggleShuffle() }
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: "shuffle")
                        .font(secondaryFont)
                        .foregroundStyle(playerStore.shuffleEnabled ? accentColor : .secondary)
                        .frame(width: 40, height: 34)
                    ActiveControlDot(isActive: playerStore.shuffleEnabled, color: accentColor)
                }
            }
            .buttonStyle(NeoifyPressScaleButtonStyle())
            .neoifyHoverScale(1.1)
            .help("切换随机播放 (⇧⌘S)")

            Spacer()

            // Previous
            Button {
                skipBackwardBounce += 1
                HapticFeedbackManager.trackSkip()
                Task { await playerStore.skipToPrevious() }
            } label: {
                Image(systemName: "backward.fill")
                    .font(skipFont)
                    .foregroundStyle(.primary)
                    .symbolEffect(.bounce, value: skipBackwardBounce)
                    .frame(width: 48, height: 48)
                    .contentShape(Circle())
            }
            .buttonStyle(NeoifyPressScaleButtonStyle())
            .neoifyHoverScale(1.1)
            .help("上一首 (⌘←)")

            Spacer()

            // Play / Pause — Single Sculptural Glass Centerpiece
            Button {
                HapticFeedbackManager.playPause(willPlay: !playerStore.isPlaying)
                Task { await playerStore.togglePlayPause() }
            } label: {
                Image(systemName: playerStore.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: isCompact ? 24 : 28, weight: .bold))
                    .foregroundStyle(.primary)
                    .contentTransition(.symbolEffect(.replace))
                    .offset(x: playerStore.isPlaying ? 0 : 1.5)
                    .frame(width: playSize, height: playSize)
            }
            .buttonStyle(NeoifyPressScaleButtonStyle(pressedScale: 0.89))
            .neoifyGlassCircle(tint: accentColor.opacity(0.28), interactive: true)
            .shadow(color: artworkGlowColor.opacity(0.32), radius: 18, y: 8)
            .neoifyHoverScale(1.06)
            .help(playerStore.isPlaying ? "暂停 (Space / ⌘P)" : "播放 (Space / ⌘P)")

            Spacer()

            // Next
            Button {
                skipForwardBounce += 1
                HapticFeedbackManager.trackSkip()
                Task { await playerStore.skipToNext() }
            } label: {
                Image(systemName: "forward.fill")
                    .font(skipFont)
                    .foregroundStyle(.primary)
                    .symbolEffect(.bounce, value: skipForwardBounce)
                    .frame(width: 48, height: 48)
                    .contentShape(Circle())
            }
            .buttonStyle(NeoifyPressScaleButtonStyle())
            .neoifyHoverScale(1.1)
            .help("下一首 (⌘→)")

            Spacer()

            // Repeat
            Button {
                HapticFeedbackManager.selection()
                Task { await playerStore.cycleRepeatMode() }
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: repeatIcon)
                        .font(secondaryFont)
                        .foregroundStyle(playerStore.repeatMode == .off ? Color.secondary : accentColor)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 40, height: 34)
                    ActiveControlDot(isActive: playerStore.repeatMode != .off, color: accentColor)
                }
            }
            .buttonStyle(NeoifyPressScaleButtonStyle())
            .neoifyHoverScale(1.1)
            .help("切换循环模式 (⇧⌘R)")
        }
        .padding(.horizontal, 4)
    }

    // MARK: - Menus, Banners & No Active Device Stage

    @ViewBuilder
    private func trackMoreMenuItems(track: SpotifyTrack) -> some View {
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

        TrackCatalogMenuItems(track: track)

        Divider()

        Button {
            Task { await playerStore.refreshPlaybackState(includeQueue: true) }
        } label: {
            Label("立即同步播放状态", systemImage: "arrow.triangle.2.circlepath")
        }
    }

    private var rateLimitBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "hourglass")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Spotify API 配额冷却中")
                    .font(.caption.weight(.semibold))
                Text("为保护开发者配额已自动暂停轮询，约 \(playerStore.rateLimitRemainingSeconds) 秒后恢复。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
            }
            Spacer()
        }
        .padding(12)
        .neoifyGlassCard(cornerRadius: 14, tint: .orange.opacity(0.18))
    }

    private func inlineErrorBanner(_ error: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(.secondary)
            Text(error)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            Spacer()
            Button("关闭") {
                HapticFeedbackManager.selection()
                playerStore.clearError()
            }
            .font(.caption.weight(.semibold))
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .neoifyGlassCard(cornerRadius: 14)
    }

    private var repeatIcon: String {
        switch playerStore.repeatMode {
        case .off, .context: return "repeat"
        case .track: return "repeat.1"
        }
    }

    private func deviceIconName(for type: String?) -> String {
        switch type?.lowercased() {
        case "computer": return "laptopcomputer"
        case "smartphone": return "iphone"
        case "tablet": return "ipad"
        case "speaker": return "hifispeaker.fill"
        case "tv": return "tv"
        case "avr", "stb": return "appletv.fill"
        case "automobile": return "car.fill"
        default: return "hifispeaker.fill"
        }
    }
}
