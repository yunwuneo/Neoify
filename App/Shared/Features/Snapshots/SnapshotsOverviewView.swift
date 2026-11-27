import NeoifyCore
import SwiftUI

struct SnapshotsOverviewView: View {
    let session: AppSessionStore

    @AppStorage(NeoifyPreferencesKey.dynamicAmbientEnabled) private var dynamicAmbientEnabled = true
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.neoifyNavigate) private var navigate

    private var snapshotStore: PlaylistSnapshotStore { session.playlistSnapshotStore }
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
                    unauthenticatedCard
                } else if snapshotStore.isLoadingOverviews && snapshotStore.overviews.isEmpty {
                    ProgressView("正在加载歌单快照总览…")
                        .tint(accentColor)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 60)
                } else {
                    if !snapshotStore.overviews.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("已备份歌单（\(snapshotStore.overviews.count)）")
                                .font(.headline)

                            ForEach(snapshotStore.overviews) { overview in
                                overviewRow(overview)
                            }
                        }
                    } else {
                        VStack(spacing: 12) {
                            Image(systemName: "externaldrive.badge.timemachine")
                                .font(.system(size: 36, weight: .light))
                                .foregroundStyle(.secondary)
                            Text("还没有歌单防丢快照")
                                .font(.headline)
                            Text("在下方选择一个你的歌单立即创建首次快照，或在任意歌单详情页右上角点击快照图标备份。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: 360)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(24)
                        .neoifyGlassCard(cornerRadius: 18)
                    }

                    let editablePlaylists = session.libraryStore.editablePlaylists(for: session.currentUser?.id)
                    if !editablePlaylists.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("快速备份我的歌单")
                                .font(.headline)

                            ForEach(editablePlaylists.prefix(12)) { playlist in
                                quickBackupRow(playlist)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .navigationTitle("歌单防丢快照")
        .toolbar {
            if backendSession.isSignedIn {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        Task { await snapshotStore.loadOverviews() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(snapshotStore.isLoadingOverviews)
                }
            }
        }
        .refreshable {
            await snapshotStore.loadOverviews()
        }
        .task {
            if backendSession.isSignedIn {
                await snapshotStore.loadOverviews()
            }
        }
    }

    private func overviewRow(_ overview: PlaylistSnapshotOverview) -> some View {
        HStack(spacing: 12) {
            ArtworkView(url: overview.artworkURL, cornerRadius: 10, placeholderSymbol: "music.note.list")
                .frame(width: 52, height: 52)

            VStack(alignment: .leading, spacing: 4) {
                Text(overview.playlistName)
                    .font(.headline)
                    .lineLimit(1)
                Text("v\(overview.latestVersion) · 共 \(overview.snapshotCount) 个版本 · \(overview.latestTrackCount) 首曲目")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("最近备份：\(overview.lastSnapshotAt, format: .dateTime.year().month().day().hour().minute())")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            Spacer(minLength: 8)

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(12)
        .neoifyGlassCard(cornerRadius: 16)
        .contentShape(Rectangle())
        .onTapGesture {
            navigate?(.playlistSnapshots(
                playlistID: overview.spotifyPlaylistId,
                playlistName: overview.playlistName
            ))
        }
    }

    private func quickBackupRow(_ playlist: SpotifyPlaylist) -> some View {
        HStack(spacing: 12) {
            ArtworkView(url: playlist.artworkURL, cornerRadius: 8, placeholderSymbol: "music.note.list")
                .frame(width: 42, height: 42)

            VStack(alignment: .leading, spacing: 2) {
                Text(playlist.name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                if let count = playlist.knownItemCount {
                    Text("\(count) 首曲目")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 8)

            Button("备份 / 管理") {
                navigate?(.playlistSnapshots(playlistID: playlist.id, playlistName: playlist.name))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .neoifyGlassCard(cornerRadius: 14)
    }

    private var unauthenticatedCard: some View {
        VStack(spacing: 14) {
            Image(systemName: "externaldrive.badge.timemachine")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(accentColor)
            Text("登录 Neoify 自托管后端以开启歌单防丢快照")
                .font(.headline)
            Text("为你的 Spotify 歌单按内容哈希留存多版本备份，随时对比新增、移除与疑似版权下架曲目，支持一键导出 JSON 与 Markdown。")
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
