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
                            Text("已备份（\(snapshotStore.overviews.count)）")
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
                            Text("还没有防丢快照")
                                .font(.headline)
                            Text("在下方选择「我点赞的歌曲」或歌单，即可创建首次快照。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: 360)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(24)
                        .neoifyGlassCard(cornerRadius: 18)
                    }
                }

                if backendSession.isSignedIn, let likedSongsID = session.likedSongsSnapshotID {
                    let editablePlaylists = session.libraryStore.editablePlaylists(for: session.currentUser?.id)
                    VStack(alignment: .leading, spacing: 12) {
                        Text("快速备份")
                            .font(.headline)

                        quickBackupRow(
                            playlistID: likedSongsID,
                            name: PlaylistSnapshotStore.likedSongsName,
                            count: session.libraryStore.savedTracksTotal,
                            placeholderSymbol: "heart.fill"
                        )

                        ForEach(editablePlaylists.prefix(12)) { playlist in
                            quickBackupRow(
                                playlistID: playlist.id,
                                name: playlist.name,
                                artworkURL: playlist.artworkURL,
                                count: playlist.knownItemCount
                            )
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
        .task(id: backendSession.isSignedIn) {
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

    private func quickBackupRow(
        playlistID: String,
        name: String,
        artworkURL: URL? = nil,
        count: Int?,
        placeholderSymbol: String = "music.note.list"
    ) -> some View {
        HStack(spacing: 12) {
            ArtworkView(url: artworkURL, cornerRadius: 8, placeholderSymbol: placeholderSymbol)
                .frame(width: 42, height: 42)

            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                if let count {
                    Text("\(count) 首曲目")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 8)

            Button("备份 / 管理") {
                navigate?(.playlistSnapshots(playlistID: playlistID, playlistName: name))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .accessibilityLabel("备份或管理\(name)")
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
