import NeoifyCore
import SwiftUI

struct AIPlaylistBuilderView: View {
    let session: AppSessionStore

    @AppStorage(NeoifyPreferencesKey.dynamicAmbientEnabled) private var dynamicAmbientEnabled = true
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.neoifyNavigate) private var navigate

    @State private var prompt = ""
    @State private var trackCount = 12
    @State private var useListeningHistory = true
    @State private var editableTitle = ""
    @State private var editableDescription = ""
    @State private var isPublic = false

    private let quickPrompts: [String] = [
        "深夜写代码用的复古合成器与氛围电子",
        "雨天咖啡馆爵士与轻柔独立民谣",
        "结合我最近爱听的高能量夜跑歌单",
        "周末清晨阳光感 City Pop 与 Funk"
    ]

    private var aiStore: AIAssistantStore { session.aiAssistantStore }
    private var backendSession: BackendSessionStore { session.backendSession }

    private var accentColor: Color {
        session.artworkPaletteStore
            .palette(for: session.playerStore.currentTrack?.artworkURL)
            .resolvedAccentColor(for: colorScheme, dynamicEnabled: dynamicAmbientEnabled)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if !backendSession.isSignedIn {
                    unauthenticatedNotice
                } else {
                    promptComposerCard

                    if let error = aiStore.errorMessage {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .neoifyGlassCard(cornerRadius: 12)
                    }

                    if aiStore.isGeneratingDraft {
                        VStack(spacing: 12) {
                            ProgressView()
                                .tint(accentColor)
                            Text("AI 正在结合你的听歌偏好构思歌单草案…")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                        .neoifyGlassCard(cornerRadius: 18)
                    } else if let draft = aiStore.currentDraft {
                        draftPreviewSection(draft)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .navigationTitle("AI 音乐助手")
        .task {
            if backendSession.isSignedIn {
                await aiStore.refreshStatus()
            }
        }
    }

    private var promptComposerCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("自然语言智能建单", systemImage: "sparkles")
                    .font(.headline)
                    .foregroundStyle(accentColor)
                Spacer()
                if let status = aiStore.status {
                    Text(status.enabled ? (status.model ?? "AI 已就绪") : "服务端未配置 AI")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(status.enabled ? .green : .orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background((status.enabled ? Color.green : Color.orange).opacity(0.14), in: Capsule())
                }
            }

            TextField("描述你想要的场景、情绪或曲风…", text: $prompt, axis: .vertical)
                .lineLimit(2 ... 4)
                .textFieldStyle(.roundedBorder)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(quickPrompts, id: \.self) { sample in
                        Button(sample) {
                            HapticFeedbackManager.selection()
                            prompt = sample
                        }
                        .font(.caption)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }

            Toggle(isOn: $useListeningHistory) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("结合我的个人听歌档案")
                        .font(.subheadline)
                    Text("参考后端沉淀的 Top 艺人与常听曲目作为口味灵感")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            HStack {
                Text("目标曲目数：\(trackCount) 首")
                    .font(.subheadline)
                    .monospacedDigit()
                Spacer()
                Stepper("曲目数", value: $trackCount, in: 5 ... 25, step: 1)
                    .labelsHidden()
            }

            Button {
                Task {
                    let ok = await aiStore.generateAndMatchPlaylistDraft(
                        prompt: prompt,
                        trackCount: trackCount,
                        useListeningHistory: useListeningHistory
                    )
                    if ok, let draft = aiStore.currentDraft {
                        editableTitle = draft.title
                        editableDescription = draft.description
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    if aiStore.isGeneratingDraft || aiStore.isMatchingSpotifyTracks {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "wand.and.stars")
                    }
                    Text(aiStore.isMatchingSpotifyTracks
                        ? "正在匹配 Spotify 曲库 (\(aiStore.matchingProgress.completed)/\(aiStore.matchingProgress.total))…"
                        : "生成候选歌单并匹配 Spotify")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(accentColor)
            .disabled(prompt.trimmingCharacters(in: .whitespacesAndNewlines).count < 2 || aiStore.isGeneratingDraft || aiStore.isMatchingSpotifyTracks)
        }
        .padding(16)
        .neoifyGlassCard(cornerRadius: 18, tint: accentColor.opacity(0.06))
    }

    private func draftPreviewSection(_ draft: AIPlaylistDraft) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("候选歌单草案")
                        .font(.headline)
                    Spacer()
                    if draft.usedListeningHistory {
                        Label("已融合听歌档案", systemImage: "waveform.path.ecg")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(accentColor)
                    }
                }

                TextField("歌单名称", text: $editableTitle)
                    .textFieldStyle(.roundedBorder)

                TextField("歌单简介", text: $editableDescription, axis: .vertical)
                    .lineLimit(2 ... 3)
                    .textFieldStyle(.roundedBorder)

                if !draft.reasoning.isEmpty {
                    Text("选曲思路：\(draft.reasoning)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if !draft.tags.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(draft.tags, id: \.self) { tag in
                                Text("#\(tag)")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(accentColor)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(accentColor.opacity(0.12), in: Capsule())
                            }
                        }
                    }
                }

                Toggle("设为公开歌单", isOn: $isPublic)
                    .font(.subheadline)
            }
            .padding(16)
            .neoifyGlassCard(cornerRadius: 18)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("曲目匹配预览（已选 \(aiStore.selectedMatchedTrackURIs.count) 首）")
                        .font(.headline)
                    Spacer()
                    if aiStore.isMatchingSpotifyTracks {
                        ProgressView().controlSize(.small)
                    }
                }

                ForEach(aiStore.matchedTracks) { entry in
                    matchedTrackRow(entry)
                }
            }

            Button {
                Task {
                    let finalTitle = editableTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                    let finalDesc = editableDescription.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let created = await aiStore.createSpotifyPlaylistFromDraft(
                        title: finalTitle.isEmpty ? draft.title : finalTitle,
                        description: finalDesc.isEmpty ? draft.description : finalDesc,
                        isPublic: isPublic,
                        using: session.libraryStore
                    ) {
                        HapticFeedbackManager.success()
                        session.showFeedback("已将 AI 歌单「\(created.name)」创建到 Spotify", systemImage: "checkmark.circle.fill")
                        navigate?(.playlist(created))
                    } else {
                        HapticFeedbackManager.error()
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    if aiStore.isCreatingSpotifyPlaylist {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "plus.circle.fill")
                    }
                    Text("一键创建到我的 Spotify（\(aiStore.selectedMatchedTrackURIs.count) 首）")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.green)
            .disabled(aiStore.selectedMatchedTrackURIs.isEmpty || aiStore.isCreatingSpotifyPlaylist || aiStore.isMatchingSpotifyTracks)
        }
    }

    private func matchedTrackRow(_ entry: MatchedAIPlaylistTrack) -> some View {
        HStack(spacing: 12) {
            Button {
                HapticFeedbackManager.selection()
                aiStore.toggleTrackSelection(id: entry.id)
            } label: {
                Image(systemName: entry.isMatched
                    ? (entry.isSelected ? "checkmark.circle.fill" : "circle")
                    : "exclamationmark.circle")
                    .font(.title3)
                    .foregroundStyle(entry.isMatched ? (entry.isSelected ? accentColor : .secondary) : .orange)
            }
            .buttonStyle(.plain)
            .disabled(!entry.isMatched)

            ArtworkView(url: entry.matchedTrack?.artworkURL, cornerRadius: 8, placeholderSymbol: "music.note")
                .frame(width: 42, height: 42)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.matchedTrack?.name ?? entry.recommendation.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(entry.matchedTrack?.artistNames ?? entry.recommendation.artistName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let reason = entry.recommendation.reason, !reason.isEmpty {
                    Text(reason)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 6)

            if !entry.isMatched {
                Text("未匹配")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .neoifyGlassCard(cornerRadius: 14)
    }

    private var unauthenticatedNotice: some View {
        VStack(spacing: 14) {
            Image(systemName: "sparkles")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(accentColor)
            Text("登录 Neoify 自托管后端以开启 AI 音乐助手")
                .font(.headline)
            Text("所有模型地址与 API Key 均托管在你的自托管后端 .env 中，客户端零密钥暴露。登录后可结合个人听歌档案自然语言建单，并查看曲目/专辑 AI 创作背景解读。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
        }
        .frame(maxWidth: .infinity)
        .padding(28)
        .neoifyGlassCard(cornerRadius: 20, tint: accentColor.opacity(0.06))
    }
}
