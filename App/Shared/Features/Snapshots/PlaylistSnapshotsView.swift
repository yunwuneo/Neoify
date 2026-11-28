import NeoifyCore
import SwiftUI

struct PlaylistSnapshotsView: View {
    let session: AppSessionStore
    let spotifyPlaylistID: String
    let playlistName: String

    @AppStorage(NeoifyPreferencesKey.dynamicAmbientEnabled) private var dynamicAmbientEnabled = true
    @Environment(\.colorScheme) private var colorScheme

    @State private var noteDraft = ""
    @State private var fromSnapshotID: String = ""
    @State private var toSnapshotID: String = ""
    @State private var exportedContent: ExportedPayload?

    private struct ExportedPayload: Identifiable {
        let id = UUID()
        let title: String
        let filename: String
        let text: String
    }

    private var snapshotStore: PlaylistSnapshotStore { session.playlistSnapshotStore }
    private var backendSession: BackendSessionStore { session.backendSession }

    private var snapshots: [PlaylistSnapshotSummary] {
        snapshotStore.snapshots(for: spotifyPlaylistID)
    }

    private var matchingPlaylist: SpotifyPlaylist? {
        session.libraryStore.playlists.first(where: { $0.id == spotifyPlaylistID })
    }

    private var canCreateSnapshot: Bool {
        session.likedSongsSnapshotID == spotifyPlaylistID || matchingPlaylist != nil
    }

    private var accentColor: Color {
        session.artworkPaletteStore
            .palette(for: matchingPlaylist?.artworkURL ?? snapshots.first?.artworkURL)
            .resolvedAccentColor(for: colorScheme, dynamicEnabled: dynamicAmbientEnabled)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if !backendSession.isSignedIn {
                    unauthenticatedCard
                } else {
                    if canCreateSnapshot {
                        backupActionCard
                    }

                    if let error = snapshotStore.errorMessage {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .neoifyGlassCard(cornerRadius: 12)
                    }

                    if snapshots.count >= 2 {
                        diffSection
                    }

                    historySection
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .navigationTitle("\(playlistName) · 快照")
        .toolbar {
            if backendSession.isSignedIn {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        Task { await reloadAll() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(snapshotStore.isLoadingHistory)
                }
            }
        }
        .task(id: backendSession.isSignedIn ? spotifyPlaylistID : nil) {
            if backendSession.isSignedIn {
                await reloadAll()
            }
        }
        .sheet(item: $exportedContent) { payload in
            exportPreviewSheet(payload)
        }
    }

    private var backupActionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("增量备份", systemImage: "externaldrive.badge.timemachine")
                    .font(.headline)
                Spacer()
                if let latest = snapshots.first {
                    Text("最新 v\(latest.version)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(accentColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(accentColor.opacity(0.14), in: Capsule())
                }
            }

            Text("备份会读取全部曲目。曲目内容与上次备份一致时，将沿用最新版本。")
                .font(.caption)
                .foregroundStyle(.secondary)

            TextField("快照备注（可选，如：清理前备份）", text: $noteDraft)
                .textFieldStyle(.roundedBorder)

            Button {
                Task { await createIncrementalBackup() }
            } label: {
                HStack(spacing: 8) {
                    if snapshotStore.isCreatingSnapshot {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "arrow.up.doc.fill")
                    }
                    Text(snapshotStore.isCreatingSnapshot ? "正在抓取并备份…" : "立即创建防丢快照")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(accentColor)
            .disabled(snapshotStore.isCreatingSnapshot)
        }
        .padding(16)
        .neoifyGlassCard(cornerRadius: 18, tint: accentColor.opacity(0.06))
    }

    private var diffSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("版本 Diff 对比", systemImage: "arrow.left.arrow.right.square")
                .font(.headline)

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("基准版本 (From)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Picker("基准版本", selection: $fromSnapshotID) {
                        ForEach(snapshots) { snap in
                            Text("v\(snap.version)（\(snap.trackCount) 首）").tag(snap.id)
                        }
                    }
                    .labelsHidden()
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "arrow.right")
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 4) {
                    Text("目标版本 (To)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Picker("目标版本", selection: $toSnapshotID) {
                        ForEach(snapshots) { snap in
                            Text("v\(snap.version)（\(snap.trackCount) 首）").tag(snap.id)
                        }
                    }
                    .labelsHidden()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Button {
                Task { await runDiff() }
            } label: {
                HStack {
                    if snapshotStore.isLoadingDiff {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "doc.text.magnifyingglass")
                    }
                    Text("对比版本差异")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(fromSnapshotID.isEmpty || toSnapshotID.isEmpty || fromSnapshotID == toSnapshotID || snapshotStore.isLoadingDiff)

            if let diff = snapshotStore.currentDiff,
               diff.spotifyPlaylistId == spotifyPlaylistID {
                diffResultView(diff)
            }
        }
        .padding(16)
        .neoifyGlassCard(cornerRadius: 18)
    }

    private func diffResultView(_ diff: PlaylistSnapshotDiff) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                diffBadge(label: "新增", count: diff.summary.addedCount, color: .green)
                diffBadge(label: "移除", count: diff.summary.removedCount, color: .red)
                diffBadge(label: "疑似下架", count: diff.summary.suspectedUnavailableCount, color: .orange)
                diffBadge(label: "未变更", count: diff.summary.unchangedCount, color: .secondary)
            }

            if !diff.suspectedUnavailable.isEmpty {
                diffEntriesBlock(
                    title: "疑似下架 / 不可播放",
                    symbol: "exclamationmark.triangle.fill",
                    color: .orange,
                    entries: diff.suspectedUnavailable
                )
            }

            if !diff.added.isEmpty {
                diffEntriesBlock(
                    title: "新增曲目",
                    symbol: "plus.circle.fill",
                    color: .green,
                    entries: diff.added
                )
            }

            if !diff.removed.isEmpty {
                diffEntriesBlock(
                    title: "已移除曲目",
                    symbol: "minus.circle.fill",
                    color: .red,
                    entries: diff.removed
                )
            }

            if diff.added.isEmpty && diff.removed.isEmpty && diff.suspectedUnavailable.isEmpty {
                Text("这两个版本的曲目内容完全一致。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.top, 4)
    }

    private func diffBadge(label: String, count: Int, color: Color) -> some View {
        VStack(spacing: 2) {
            Text("\(count)")
                .font(.headline.monospacedDigit())
                .foregroundStyle(color)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func diffEntriesBlock(
        title: String,
        symbol: String,
        color: Color,
        entries: [PlaylistSnapshotDiffEntry]
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(color)

            ForEach(entries) { entry in
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.trackName)
                        .font(.subheadline)
                        .lineLimit(1)
                    Text(entry.artistName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let reason = entry.reason, !reason.isEmpty {
                        Text(reason)
                            .font(.caption2)
                            .foregroundStyle(color)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("历史快照版本")
                    .font(.headline)
                Spacer()
                Text("共 \(snapshots.count) 个版本")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if snapshotStore.isLoadingHistory && snapshots.isEmpty {
                ProgressView("正在加载快照列表…")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
            } else if snapshots.isEmpty {
                Text(canCreateSnapshot ? "点击上方按钮创建首个快照。" : "暂无历史快照。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                    .neoifyGlassCard(cornerRadius: 16)
            } else {
                VStack(spacing: 10) {
                    ForEach(snapshots) { snap in
                        snapshotVersionRow(snap)
                    }
                }
            }
        }
    }

    private func snapshotVersionRow(_ snap: PlaylistSnapshotSummary) -> some View {
        HStack(spacing: 12) {
            Text("v\(snap.version)")
                .font(.headline.monospacedDigit())
                .foregroundStyle(accentColor)
                .frame(width: 40, height: 40)
                .background(accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("\(snap.trackCount) 首曲目")
                        .font(.subheadline.weight(.semibold))
                    Text("#\(snap.shortHash)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
                Text(snap.createdAt, format: .dateTime.year().month().day().hour().minute())
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let note = snap.note, !note.isEmpty {
                    Text(note)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }

            Spacer(minLength: 8)

            Menu {
                Button {
                    Task { await exportVersion(snap, format: .markdown) }
                } label: {
                    Label("导出 Markdown", systemImage: "doc.plaintext")
                }

                Button {
                    Task { await exportVersion(snap, format: .json) }
                } label: {
                    Label("导出 JSON", systemImage: "curlybraces")
                }
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.body)
                    .padding(8)
            }
            .disabled(snapshotStore.isExporting)
        }
        .padding(12)
        .neoifyGlassCard(cornerRadius: 14)
    }

    private func exportPreviewSheet(_ payload: ExportedPayload) -> some View {
        NavigationStack {
            ScrollView {
                Text(payload.text)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
            .navigationTitle(payload.title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { exportedContent = nil }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        ClipboardHelper.copy(payload.text)
                        session.showFeedback("已复制导出内容到剪贴板", systemImage: "doc.on.doc")
                    } label: {
                        Label("复制", systemImage: "doc.on.doc")
                    }

                    ShareLink(item: payload.text, subject: Text(payload.filename)) {
                        Label("分享", systemImage: "square.and.arrow.up")
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 480)
        #endif
    }

    private var unauthenticatedCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "externaldrive.badge.timemachine")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(accentColor)
            Text("登录后开启歌单防丢快照")
                .font(.headline)
            Text("请先在「设置 → Neoify 自托管后端」配置并登录账号，即可为歌单保留多版本内容哈希快照、比对增删/疑似下架曲目并导出 JSON/Markdown。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .neoifyGlassCard(cornerRadius: 18)
    }

    private func reloadAll() async {
        snapshotStore.clearDiff()
        await snapshotStore.loadSnapshots(for: spotifyPlaylistID)
        syncDefaultDiffSelection()
        if snapshots.count >= 2 && fromSnapshotID != toSnapshotID {
            await runDiff()
        }
    }

    private func syncDefaultDiffSelection() {
        guard snapshots.count >= 2 else { return }
        if !snapshots.contains(where: { $0.id == toSnapshotID }) {
            toSnapshotID = snapshots[0].id
        }
        if !snapshots.contains(where: { $0.id == fromSnapshotID }) || fromSnapshotID == toSnapshotID {
            fromSnapshotID = snapshots[1].id
        }
    }

    private func createIncrementalBackup() async {
        let trimmedNote = noteDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = trimmedNote.isEmpty ? nil : trimmedNote
        let result: PlaylistSnapshotCreateResponse?
        if session.likedSongsSnapshotID == spotifyPlaylistID, let user = session.currentUser {
            result = await snapshotStore.createLikedSongsSnapshot(for: user.id, note: note)
        } else if let playlist = matchingPlaylist {
            result = await snapshotStore.createSnapshot(for: playlist, note: note)
        } else {
            return
        }

        if let result {
            noteDraft = ""
            if result.created {
                HapticFeedbackManager.success()
                session.showFeedback("已创建快照 v\(result.snapshot.version)", systemImage: "checkmark.circle.fill")
            } else {
                HapticFeedbackManager.selection()
                session.showFeedback("曲目内容无变化，已沿用最新快照 v\(result.snapshot.version)", systemImage: "equal.circle.fill")
            }
            syncDefaultDiffSelection()
            if snapshots.count >= 2 {
                await runDiff()
            }
        } else {
            HapticFeedbackManager.error()
        }
    }

    private func runDiff() async {
        guard !fromSnapshotID.isEmpty, !toSnapshotID.isEmpty, fromSnapshotID != toSnapshotID else { return }
        await snapshotStore.loadDiff(
            spotifyPlaylistID: spotifyPlaylistID,
            fromSnapshotID: fromSnapshotID,
            toSnapshotID: toSnapshotID
        )
    }

    private func exportVersion(_ snap: PlaylistSnapshotSummary, format: PlaylistSnapshotExportFormat) async {
        if let text = await snapshotStore.exportSnapshot(
            spotifyPlaylistID: spotifyPlaylistID,
            snapshotID: snap.id,
            format: format
        ) {
            exportedContent = ExportedPayload(
                title: "导出 v\(snap.version) · \(format.displayName)",
                filename: "\(playlistName)-v\(snap.version).\(format.fileExtension)",
                text: text
            )
        }
    }
}
