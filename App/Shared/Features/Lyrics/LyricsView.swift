import NeoifyCore
import SwiftUI

struct LyricsView: View {
    let session: AppSessionStore
    var compact: Bool = false

    private var playerStore: PlayerStore { session.playerStore }
    private var lyricsStore: LyricsStore { session.lyricsStore }

    var body: some View {
        VStack(spacing: 0) {
            if let track = playerStore.currentTrack {
                content(for: track)
            } else {
                ContentUnavailableView(
                    "暂无播放曲目",
                    systemImage: "quote.bubble",
                    description: Text("开始播放音乐后将自动从 LRCLIB 匹配同步歌词。")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: playerStore.currentTrack?.uri) {
            await lyricsStore.loadLyrics(for: playerStore.currentTrack)
        }
    }

    @ViewBuilder
    private func content(for track: SpotifyTrack) -> some View {
        if lyricsStore.isLoading {
            VStack(spacing: 12) {
                ProgressView()
                Text("正在从 LRCLIB 获取歌词…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding()
        } else if let error = lyricsStore.errorMessage {
            VStack(spacing: 12) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text("歌词加载失败")
                    .font(.headline)
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button {
                    Task { await lyricsStore.loadLyrics(for: track, forceReload: true) }
                } label: {
                    Label("重试", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding()
        } else if let lyrics = lyricsStore.lyrics {
            if lyrics.instrumental {
                VStack(spacing: 12) {
                    Image(systemName: "pianokeys")
                        .font(.system(size: 42))
                        .foregroundStyle(.secondary)
                    Text("纯音乐，请欣赏")
                        .font(.headline)
                    Text("\(track.name) · \(track.artistNames)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding()
            } else if lyrics.hasSyncedLyrics {
                TimelineView(.periodic(from: .now, by: playerStore.isPlaying ? 0.2 : 2.0)) { _ in
                    let progressMs = playerStore.interpolatedProgressMs()
                    let activeIndex = lyrics.activeLineIndex(at: progressMs)
                    SyncedLyricsListView(
                        lines: lyrics.syncedLines,
                        activeIndex: activeIndex,
                        compact: compact,
                        onSelectLine: { line in
                            ClipboardHelper.triggerSelectionHaptic()
                            playerStore.commitSeek(progressMs: line.timeMs)
                        }
                    )
                }
                lyricsFooter(for: track, hint: "歌词由 LRCLIB 提供 · 点击任意行跳转进度")
            } else if lyrics.hasPlainLyrics, let plain = lyrics.plainLyrics {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Label("纯文本歌词（无时间轴）", systemImage: "text.alignleft")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)

                        Text(plain)
                            .font(compact ? .callout : .body)
                            .lineSpacing(6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(compact ? 14 : 20)
                }
                lyricsFooter(for: track, hint: "歌词由 LRCLIB 提供")
            } else {
                notFoundView(for: track)
            }
        } else {
            notFoundView(for: track)
        }
    }

    private func notFoundView(for track: SpotifyTrack) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "text.badge.xmark")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("暂未找到歌词")
                .font(.headline)
            Text("LRCLIB 曲库暂未收录《\(track.name)》的歌词。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                Task { await lyricsStore.loadLyrics(for: track, forceReload: true) }
            } label: {
                Label("重新匹配", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    private func lyricsFooter(for track: SpotifyTrack, hint: String) -> some View {
        HStack {
            Text(hint)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
            Spacer()
            Button {
                Task { await lyricsStore.loadLyrics(for: track, forceReload: true) }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("重新加载歌词")
        }
        .padding(.horizontal, compact ? 14 : 20)
        .padding(.vertical, 8)
    }
}

private struct SyncedLyricsListView: View {
    let lines: [LyricLine]
    let activeIndex: Int?
    let compact: Bool
    let onSelectLine: (LyricLine) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: compact ? 12 : 16) {
                    Spacer(minLength: compact ? 12 : 28)

                    ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                        let isActive = (index == activeIndex)
                        let isPast = activeIndex.map { index < $0 } ?? false

                        Button {
                            onSelectLine(line)
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(line.text)
                                    .font(lineFont(isActive: isActive))
                                    .foregroundStyle(lineColor(isActive: isActive, isPast: isPast))
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.horizontal, compact ? 10 : 14)
                            .padding(.vertical, compact ? 4 : 6)
                            .background(
                                isActive ? Color.green.opacity(0.12) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(line.id)
                        .animation(.easeInOut(duration: 0.22), value: isActive)
                    }

                    Spacer(minLength: compact ? 24 : 56)
                }
                .padding(.horizontal, compact ? 8 : 12)
            }
            .onChange(of: activeIndex) { _, newIndex in
                guard let newIndex, lines.indices.contains(newIndex) else { return }
                let targetID = lines[newIndex].id
                withAnimation(.easeInOut(duration: 0.35)) {
                    proxy.scrollTo(targetID, anchor: .center)
                }
            }
            .onAppear {
                if let activeIndex, lines.indices.contains(activeIndex) {
                    proxy.scrollTo(lines[activeIndex].id, anchor: .center)
                }
            }
        }
    }

    private func lineFont(isActive: Bool) -> Font {
        if compact {
            return isActive ? .callout.weight(.bold) : .subheadline.weight(.medium)
        }
        return isActive ? .title3.weight(.bold) : .body.weight(.medium)
    }

    private func lineColor(isActive: Bool, isPast: Bool) -> Color {
        if isActive {
            return .primary
        }
        return isPast ? .secondary.opacity(0.55) : .secondary.opacity(0.85)
    }
}
