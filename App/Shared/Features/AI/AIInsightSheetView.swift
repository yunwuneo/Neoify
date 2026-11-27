import NeoifyCore
import SwiftUI

struct AIInsightSheetView: View {
    enum Target {
        case track(SpotifyTrack)
        case album(SpotifyAlbumDetail)

        var spotifyURI: String {
            switch self {
            case .track(let track): return track.uri
            case .album(let album): return album.uri
            }
        }

        var displayTitle: String {
            switch self {
            case .track(let track): return track.name
            case .album(let album): return album.name
            }
        }

        var displayArtist: String {
            switch self {
            case .track(let track): return track.artistNames
            case .album(let album): return album.artists?.map(\.name).joined(separator: ", ") ?? "未知艺人"
            }
        }

        var artworkURL: URL? {
            switch self {
            case .track(let track): return track.artworkURL
            case .album(let album): return album.artworkURL
            }
        }
    }

    let session: AppSessionStore
    let target: Target

    @Environment(\.dismiss) private var dismiss

    private var aiStore: AIAssistantStore { session.aiAssistantStore }
    private var insight: AIEntityInsight? { aiStore.insight(for: target.spotifyURI) }
    private var isLoading: Bool { aiStore.loadingInsightURIs.contains(target.spotifyURI) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    headerCard

                    if isLoading && insight == nil {
                        VStack(spacing: 12) {
                            ProgressView()
                            Text("正在生成 AI 音乐背景解读…")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 48)
                    } else if let insight {
                        insightBody(insight)
                    } else if let error = aiStore.errorMessage {
                        VStack(spacing: 12) {
                            Label(error, systemImage: "exclamationmark.triangle.fill")
                                .font(.callout)
                                .foregroundStyle(.orange)
                            Button("重试") {
                                Task { await load(forceRefresh: false) }
                            }
                            .buttonStyle(.bordered)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(20)
                        .neoifyGlassCard(cornerRadius: 16)
                    }
                }
                .padding(20)
            }
            .navigationTitle("AI 音乐解读")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        Task { await load(forceRefresh: true) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(isLoading)
                    .help("重新生成解读")
                }
            }
            .task(id: target.spotifyURI) {
                await load(forceRefresh: false)
            }
        }
        #if os(macOS)
        .frame(minWidth: 500, minHeight: 540)
        #endif
    }

    private var headerCard: some View {
        HStack(spacing: 14) {
            ArtworkView(url: target.artworkURL, cornerRadius: 12, placeholderSymbol: "music.note")
                .frame(width: 60, height: 60)
            VStack(alignment: .leading, spacing: 4) {
                Text(target.displayTitle)
                    .font(.headline)
                    .lineLimit(2)
                Text(target.displayArtist)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let insight {
                    HStack(spacing: 6) {
                        Text(insight.cacheHit ? "服务端缓存命中 · 0 Token" : "实时生成 · 已缓存")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(insight.cacheHit ? .green : .blue)
                        Text("· \(insight.model)")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            Spacer()
        }
        .padding(14)
        .neoifyGlassCard(cornerRadius: 16)
    }

    private func insightBody(_ insight: AIEntityInsight) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if !insight.moodTags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(insight.moodTags, id: \.self) { tag in
                            Text(tag)
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Color.accentColor.opacity(0.14), in: Capsule())
                        }
                    }
                }
            }

            infoBlock(title: "导览摘要", icon: "sparkles", content: insight.summary)
            infoBlock(title: "创作背景", icon: "book.pages.fill", content: insight.background)
            infoBlock(title: "音乐风格与编曲", icon: "waveform.badge.magnifyingglass", content: insight.musicalStyle)

            if !insight.relatedRecommendations.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Label("关联推荐", systemImage: "music.note.list")
                        .font(.headline)
                    ForEach(insight.relatedRecommendations) { rec in
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(rec.title) — \(rec.artistName)")
                                .font(.subheadline.weight(.semibold))
                            if !rec.reason.isEmpty {
                                Text(rec.reason)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .neoifyGlassCard(cornerRadius: 12)
                    }
                }
            }
        }
    }

    private func infoBlock(title: String, icon: String, content: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon)
                .font(.headline)
            Text(content)
                .font(.body)
                .lineSpacing(4)
                .foregroundStyle(.primary.opacity(0.92))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .neoifyGlassCard(cornerRadius: 16)
    }

    private func load(forceRefresh: Bool) async {
        switch target {
        case .track(let track):
            _ = await aiStore.loadInsight(for: track, forceRefresh: forceRefresh)
        case .album(let album):
            _ = await aiStore.loadInsight(for: album, forceRefresh: forceRefresh)
        }
    }
}
