import NeoifyCore
import SwiftUI

struct LyricsView: View {
    enum StageStyle {
        case compact
        case immersive
        case desktopStage
    }

    let session: AppSessionStore
    var compact: Bool = false
    var stageStyle: StageStyle? = nil
    var accentColor: Color = .green

    @State private var showEnhancementSheet = false
    @State private var showTrackNotesSheet = false
    @State private var showAIInsightSheet = false

    private var resolvedStyle: StageStyle {
        if let stageStyle { return stageStyle }
        return compact ? .compact : .immersive
    }

    private var playerStore: PlayerStore { session.playerStore }
    private var lyricsStore: LyricsStore { session.lyricsStore }

    var body: some View {
        VStack(spacing: 0) {
            if let track = playerStore.currentTrack {
                content(for: track)
            } else {
                emptyTrackState
            }
        }
        .task(id: playerStore.currentTrack?.uri) {
            await lyricsStore.loadLyrics(for: playerStore.currentTrack)
        }
        .sheet(isPresented: $showEnhancementSheet) {
            if let track = playerStore.currentTrack {
                LyricsEnhancementSheetView(session: session, track: track)
            }
        }
        .sheet(isPresented: $showTrackNotesSheet) {
            if let track = playerStore.currentTrack {
                TrackNotesSheetView(session: session, track: track)
            }
        }
        .sheet(isPresented: $showAIInsightSheet) {
            if let track = playerStore.currentTrack {
                AIInsightSheetView(session: session, target: .track(track))
            }
        }
    }

    private var emptyTrackState: some View {
        VStack(spacing: 12) {
            Image(systemName: "quote.bubble")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(.secondary.opacity(0.75))
            Text("暂无播放曲目")
                .font(.headline)
            Text("开始播放音乐后将自动从 LRCLIB 匹配同步歌词。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 260)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    @ViewBuilder
    private func content(for track: SpotifyTrack) -> some View {
        if lyricsStore.isLoading {
            VStack(spacing: 12) {
                ProgressView()
                    .tint(accentColor)
                Text("正在匹配同步歌词…")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding()
        } else if let error = lyricsStore.errorMessage {
            VStack(spacing: 12) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(.secondary)
                Text("歌词加载失败")
                    .font(.headline)
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 280)
                Button {
                    HapticFeedbackManager.selection()
                    Task { await lyricsStore.loadLyrics(for: track, forceReload: true) }
                } label: {
                    Label("重试", systemImage: "arrow.clockwise")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                }
                .buttonStyle(NeoifyPressScaleButtonStyle())
                .neoifyGlassPill(interactive: true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding()
        } else if let lyrics = lyricsStore.lyrics {
            if lyrics.instrumental {
                VStack(spacing: 14) {
                    Image(systemName: "pianokeys")
                        .font(.system(size: 42, weight: .light))
                        .foregroundStyle(accentColor.opacity(0.9))
                    Text("纯音乐，请静心欣赏")
                        .font(.title3.weight(.semibold))
                    Text("\(track.name) · \(track.artistNames)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding()
            } else if lyrics.hasSyncedLyrics {
                TimelineView(.periodic(from: .now, by: playerStore.isPlaying ? 0.18 : 2.0)) { _ in
                    let progressMs = playerStore.interpolatedProgressMs()
                    let activeIndex = lyrics.activeLineIndex(at: progressMs)
                    let showIntroDots = activeIndex == nil
                        && (lyrics.syncedLines.first?.timeMs ?? 0) > 1500
                        && playerStore.isPlaying
                    SyncedLyricsListView(
                        lyrics: lyrics,
                        activeIndex: activeIndex,
                        showIntroDots: showIntroDots,
                        style: resolvedStyle,
                        accentColor: accentColor,
                        onSelectLine: { line in
                            HapticFeedbackManager.scrubCommit()
                            playerStore.commitSeek(progressMs: max(0, line.timeMs - lyrics.offsetMs))
                        }
                    )
                }
                let offsetBadge = lyrics.offsetMs == 0 ? "" : " · 偏移 \(lyrics.offsetMs > 0 ? "+\(lyrics.offsetMs)" : "\(lyrics.offsetMs)")ms"
                lyricsFooter(for: track, hint: "\(lyrics.source == "custom" ? "自定义歌词" : "LRCLIB")\(offsetBadge) · 点击行跳转")
            } else if lyrics.hasPlainLyrics, let plain = lyrics.plainLyrics {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        Label("纯文本歌词（无时间轴）", systemImage: "text.alignleft")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)

                        Text(plain)
                            .font(resolvedStyle == .desktopStage ? .title3.weight(.medium) : (resolvedStyle == .compact ? .callout : .body))
                            .lineSpacing(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(resolvedStyle == .compact ? 16 : 24)
                }
                .mask(verticalFadeMask)
                lyricsFooter(for: track, hint: "歌词由 LRCLIB 提供")
            } else {
                notFoundView(for: track)
            }
        } else {
            notFoundView(for: track)
        }
    }

    private var verticalFadeMask: some View {
        LinearGradient(
            stops: [
                .init(color: .clear, location: 0.0),
                .init(color: .black, location: 0.08),
                .init(color: .black, location: 0.90),
                .init(color: .clear, location: 1.0)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private func notFoundView(for track: SpotifyTrack) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "text.badge.xmark")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(.secondary)
            Text("暂未找到歌词")
                .font(.headline)
            Text("LRCLIB 曲库暂未收录《\(track.name)》的歌词。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 280)
            Button {
                HapticFeedbackManager.selection()
                Task { await lyricsStore.loadLyrics(for: track, forceReload: true) }
            } label: {
                Label("重新匹配", systemImage: "arrow.clockwise")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
            }
            .buttonStyle(NeoifyPressScaleButtonStyle())
            .neoifyGlassPill(interactive: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    private func lyricsFooter(for track: SpotifyTrack, hint: String) -> some View {
        HStack(spacing: 8) {
            Text(hint)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
            Spacer()
            if session.backendSession.isSignedIn {
                Button {
                    HapticFeedbackManager.selection()
                    showAIInsightSheet = true
                } label: {
                    Image(systemName: "sparkles")
                        .font(.caption)
                        .foregroundStyle(accentColor)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(NeoifyPressScaleButtonStyle())
                .help("AI 曲目背景与风格解读")

                Button {
                    HapticFeedbackManager.selection()
                    showTrackNotesSheet = true
                } label: {
                    Image(systemName: session.cloudSyncStore.note(for: track.uri) != nil ? "note.text.badge.plus" : "note.text")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(NeoifyPressScaleButtonStyle())
                .help("单曲笔记与时间戳书签")

                Button {
                    HapticFeedbackManager.selection()
                    showEnhancementSheet = true
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.caption)
                        .foregroundStyle((lyricsStore.lyrics?.offsetMs ?? 0) != 0 ? accentColor : .secondary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(NeoifyPressScaleButtonStyle())
                .help("歌词偏移校准与双语增强")
            }
            Button {
                HapticFeedbackManager.selection()
                Task { await lyricsStore.loadLyrics(for: track, forceReload: true) }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(NeoifyPressScaleButtonStyle())
            .help("重新加载歌词")
        }
        .padding(.horizontal, resolvedStyle == .compact ? 14 : 22)
        .padding(.vertical, 6)
    }
}

private struct SyncedLyricsListView: View {
    let lyrics: TrackLyrics
    let activeIndex: Int?
    let showIntroDots: Bool
    let style: LyricsView.StageStyle
    let accentColor: Color
    let onSelectLine: (LyricLine) -> Void

    private var lines: [LyricLine] { lyrics.syncedLines }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isUserBrowsing = false
    @State private var isHoveringLyrics = false
    @State private var resumeAutoScrollTask: Task<Void, Never>?

    private var shouldClearBlur: Bool {
        isUserBrowsing || isHoveringLyrics || reduceMotion
    }

    var body: some View {
        ScrollViewReader { proxy in
            ZStack(alignment: .bottomTrailing) {
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: lineSpacing) {
                        Spacer(minLength: topSpacerHeight)

                        if showIntroDots {
                            InterludeDotsView(tint: accentColor)
                                .padding(.horizontal, horizontalInset)
                                .padding(.bottom, 6)
                                .transition(.opacity)
                        }

                        ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                            let isActive = (index == activeIndex)
                            let isPast = activeIndex.map { index < $0 } ?? false
                            let distance = activeIndex.map { abs(index - $0) } ?? 1

                            Button {
                                isUserBrowsing = false
                                resumeAutoScrollTask?.cancel()
                                onSelectLine(line)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(line.text)
                                        .font(lineFont(isActive: isActive))
                                        .foregroundStyle(lineColor(isActive: isActive, isPast: isPast, distance: distance))
                                        .multilineTextAlignment(.leading)
                                        .lineSpacing(style == .desktopStage ? 4 : 2)

                                    if let translation = lyrics.translation(for: line) {
                                        let translationColor: Color = isActive
                                            ? Color.primary.opacity(0.78)
                                            : Color.secondary.opacity(0.65)
                                        Text(translation)
                                            .font(isActive ? .subheadline.weight(.medium) : .caption)
                                            .foregroundStyle(translationColor)
                                            .multilineTextAlignment(.leading)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, horizontalInset)
                                .padding(.vertical, verticalPadding)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(isActive ? accentColor.opacity(0.11) : Color.clear)
                                )
                                .shadow(
                                    color: isActive ? accentColor.opacity(0.24) : .clear,
                                    radius: isActive ? 14 : 0,
                                    y: 0
                                )
                                .scaleEffect(isActive ? 1.0 : 0.96, anchor: .leading)
                                .blur(radius: blurRadius(isActive: isActive, distance: distance))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .id(line.id)
                            .animation(.spring(response: 0.38, dampingFraction: 0.84), value: isActive)
                            .animation(.easeOut(duration: 0.22), value: shouldClearBlur)
                        }

                        Spacer(minLength: bottomSpacerHeight)
                    }
                    .padding(.horizontal, style == .compact ? 6 : 12)
                }
                .onScrollPhaseChange { _, newPhase in
                    switch newPhase {
                    case .interacting, .decelerating:
                        markUserBrowsing()
                    case .idle, .tracking, .animating:
                        break
                    }
                }
                #if os(macOS)
                .onHover { hovering in
                    isHoveringLyrics = hovering
                }
                #endif
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .black, location: 0.10),
                            .init(color: .black, location: 0.88),
                            .init(color: .clear, location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .onChange(of: activeIndex) { _, newIndex in
                    guard !isUserBrowsing, let newIndex, lines.indices.contains(newIndex) else { return }
                    scrollToLine(index: newIndex, proxy: proxy, animated: !reduceMotion)
                }
                .onAppear {
                    if let activeIndex, lines.indices.contains(activeIndex) {
                        scrollToLine(index: activeIndex, proxy: proxy, animated: false)
                    }
                }

                if isUserBrowsing, let activeIndex, lines.indices.contains(activeIndex) {
                    Button {
                        HapticFeedbackManager.selection()
                        isUserBrowsing = false
                        resumeAutoScrollTask?.cancel()
                        scrollToLine(index: activeIndex, proxy: proxy, animated: true)
                    } label: {
                        Label("回到当前", systemImage: "scope")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                    }
                    .buttonStyle(NeoifyPressScaleButtonStyle())
                    .neoifyGlassPill(tint: accentColor.opacity(0.24), interactive: true)
                    .padding(.trailing, 18)
                    .padding(.bottom, 12)
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.82), value: isUserBrowsing)
        }
    }

    private func markUserBrowsing() {
        isUserBrowsing = true
        resumeAutoScrollTask?.cancel()
        resumeAutoScrollTask = Task {
            try? await Task.sleep(for: .seconds(4.2))
            guard !Task.isCancelled else { return }
            isUserBrowsing = false
        }
    }

    private func scrollToLine(index: Int, proxy: ScrollViewProxy, animated: Bool) {
        let targetID = lines[index].id
        if animated {
            withAnimation(.spring(response: 0.52, dampingFraction: 0.86)) {
                proxy.scrollTo(targetID, anchor: UnitPoint(x: 0.5, y: 0.38))
            }
        } else {
            proxy.scrollTo(targetID, anchor: UnitPoint(x: 0.5, y: 0.38))
        }
    }

    private var lineSpacing: CGFloat {
        switch style {
        case .compact: return 10
        case .immersive: return 14
        case .desktopStage: return 18
        }
    }

    private var horizontalInset: CGFloat {
        switch style {
        case .compact: return 10
        case .immersive: return 14
        case .desktopStage: return 18
        }
    }

    private var verticalPadding: CGFloat {
        switch style {
        case .compact: return 5
        case .immersive: return 7
        case .desktopStage: return 8
        }
    }

    private var topSpacerHeight: CGFloat {
        switch style {
        case .compact: return 20
        case .immersive: return 48
        case .desktopStage: return 84
        }
    }

    private var bottomSpacerHeight: CGFloat {
        switch style {
        case .compact: return 36
        case .immersive: return 96
        case .desktopStage: return 160
        }
    }

    private func lineFont(isActive: Bool) -> Font {
        switch style {
        case .compact:
            return isActive ? .callout.weight(.bold) : .subheadline.weight(.medium)
        case .immersive:
            return isActive ? .title2.weight(.bold) : .title3.weight(.semibold)
        case .desktopStage:
            return isActive
                ? .system(size: 26, weight: .bold, design: .default)
                : .system(size: 21, weight: .semibold, design: .default)
        }
    }

    private func lineColor(isActive: Bool, isPast: Bool, distance: Int) -> Color {
        if isActive {
            return .primary
        }
        if shouldClearBlur {
            return isPast ? .primary.opacity(0.45) : .primary.opacity(0.68)
        }
        if isPast {
            return .primary.opacity(distance <= 1 ? 0.38 : 0.24)
        }
        return .primary.opacity(distance <= 1 ? 0.58 : 0.34)
    }

    private func blurRadius(isActive: Bool, distance: Int) -> CGFloat {
        guard !isActive, !shouldClearBlur, style != .compact else { return 0 }
        if distance <= 1 { return 0.5 }
        return min(1.8, CGFloat(distance - 1) * 0.6)
    }
}

private struct InterludeDotsView: View {
    let tint: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            dots(phases: [0.55, 0.75, 0.55])
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { context in
                let t = context.date.timeIntervalSinceReferenceDate * 2.8
                dots(phases: [
                    0.35 + 0.65 * (sin(t) + 1) * 0.5,
                    0.35 + 0.65 * (sin(t - 0.8) + 1) * 0.5,
                    0.35 + 0.65 * (sin(t - 1.6) + 1) * 0.5
                ])
            }
        }
    }

    private func dots(phases: [Double]) -> some View {
        HStack(spacing: 8) {
            ForEach(0 ..< phases.count, id: \.self) { index in
                Circle()
                    .fill(tint.opacity(phases[index]))
                    .frame(width: 8, height: 8)
                    .scaleEffect(0.85 + phases[index] * 0.25)
            }
        }
        .accessibilityHidden(true)
    }
}
