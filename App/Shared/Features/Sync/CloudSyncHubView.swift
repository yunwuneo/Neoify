import NeoifyCore
import SwiftUI

struct CloudSyncHubView: View {
    let session: AppSessionStore

    @AppStorage(NeoifyPreferencesKey.dynamicAmbientEnabled) private var dynamicAmbientEnabled = true
    @AppStorage(NeoifyPreferencesKey.hapticsEnabled) private var hapticsEnabled = true
    @AppStorage(NeoifyPreferencesKey.showRemainingTime) private var showRemainingTime = true
    @AppStorage(NeoifyPreferencesKey.libraryGridLayout) private var libraryGridLayout = true
    @AppStorage(NeoifyPreferencesKey.desktopSplitStageEnabled) private var desktopSplitStageEnabled = true

    @State private var aliasDrafts: [String: String] = [:]
    @State private var newGroupName = ""

    private var syncStore: CloudSyncStore { session.cloudSyncStore }
    private var backendSession: BackendSessionStore { session.backendSession }

    var body: some View {
        Form {
            if !backendSession.isSignedIn {
                Section {
                    Label("请先在「设置 → Neoify 自托管后端」登录后启用跨设备同步。", systemImage: "icloud.slash")
                        .foregroundStyle(.secondary)
                }
            } else {
                statusSection
                preferencesSyncSection
                deviceAliasesSection
                playlistGroupsSection
                notesSummarySection
            }
        }
        .formStyle(.grouped)
        .navigationTitle("跨设备同步中心")
        .task {
            if backendSession.isSignedIn {
                _ = await syncStore.pull(fullRefresh: true)
                preloadAliasDrafts()
            }
        }
    }

    private var statusSection: some View {
        Section("同步状态") {
            LabeledContent("云端版本号") {
                Text("v\(syncStore.syncState.version)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            if let syncedAt = syncStore.lastSyncedAt {
                LabeledContent("最近同步") {
                    Text(syncedAt, style: .relative)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 10) {
                Button {
                    Task {
                        let ok = await syncStore.pull(fullRefresh: true)
                        if ok {
                            applyCloudPreferencesToLocal()
                            preloadAliasDrafts()
                            session.showFeedback("已从云端拉取最新配置 (v\(syncStore.syncState.version))", systemImage: "icloud.and.arrow.down")
                        }
                    }
                } label: {
                    Label("从云端拉取", systemImage: "icloud.and.arrow.down")
                }
                .buttonStyle(.bordered)
                .disabled(syncStore.isSyncing)

                Button {
                    Task {
                        let payload = SyncPreferencesPayload(
                            dynamicAmbientEnabled: dynamicAmbientEnabled,
                            hapticsEnabled: hapticsEnabled,
                            showRemainingTime: showRemainingTime,
                            libraryGridLayout: libraryGridLayout,
                            desktopSplitStageEnabled: desktopSplitStageEnabled
                        )
                        let ok = await syncStore.pushPreferences(payload)
                        if ok {
                            session.showFeedback("已上传本机外观与交互偏好 (v\(syncStore.syncState.version))", systemImage: "icloud.and.arrow.up")
                        }
                    }
                } label: {
                    Label("上传本机偏好", systemImage: "icloud.and.arrow.up")
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .disabled(syncStore.isSyncing)
            }

            if let error = syncStore.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        }
    }

    private var preferencesSyncSection: some View {
        Section("已同步的外观与交互偏好") {
            let prefs = syncStore.syncState.preferences
            LabeledContent("封面动态氛围背景") {
                Text((prefs.dynamicAmbientEnabled ?? dynamicAmbientEnabled) ? "开启" : "关闭")
                    .foregroundStyle(.secondary)
            }
            LabeledContent("显示剩余时长") {
                Text((prefs.showRemainingTime ?? showRemainingTime) ? "开启" : "关闭")
                    .foregroundStyle(.secondary)
            }
            LabeledContent("音乐库网格布局") {
                Text((prefs.libraryGridLayout ?? libraryGridLayout) ? "网格" : "列表")
                    .foregroundStyle(.secondary)
            }
            LabeledContent("macOS 宽屏分栏") {
                Text((prefs.desktopSplitStageEnabled ?? desktopSplitStageEnabled) ? "开启" : "关闭")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var deviceAliasesSection: some View {
        Section {
            let devices = session.playerStore.devices
            if devices.isEmpty && syncStore.syncState.deviceAliases.isEmpty {
                Text("当前未检测到在线 Spotify Connect 设备；打开原版 Spotify 后即可为常用设备设置自定义别名。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(devices, id: \.stableID) { device in
                    let key = device.id ?? device.name
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(device.name)
                                .font(.subheadline.weight(.medium))
                            Text(device.type)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        TextField("自定义别名", text: Binding(
                            get: { aliasDrafts[key] ?? syncStore.syncState.deviceAliases[key] ?? "" },
                            set: { aliasDrafts[key] = $0 }
                        ))
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 160)

                        Button("保存") {
                            let val = aliasDrafts[key] ?? ""
                            Task {
                                if await syncStore.setDeviceAlias(deviceKey: key, alias: val) {
                                    session.showFeedback("已同步设备别名", systemImage: "hifispeaker.fill")
                                }
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
        } header: {
            Text("Connect 设备自定义别名")
        }
    }

    private var playlistGroupsSection: some View {
        Section {
            HStack(spacing: 8) {
                TextField("新建歌单分组名称（如：深夜专注）", text: $newGroupName)
                    .textFieldStyle(.roundedBorder)
                Button("添加") {
                    let trimmed = newGroupName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    var groups = syncStore.syncState.playlistGroups
                    groups.append(PlaylistGroupItem(name: trimmed, order: groups.count))
                    newGroupName = ""
                    Task {
                        if await syncStore.savePlaylistGroups(groups) {
                            session.showFeedback("已添加并同步歌单分组「\(trimmed)」", systemImage: "folder.badge.plus")
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .disabled(newGroupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if syncStore.syncState.playlistGroups.isEmpty {
                Text("暂无自定义歌单分组。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(syncStore.syncState.playlistGroups) { group in
                    HStack {
                        Label(group.name, systemImage: group.pinned ? "pin.fill" : "folder")
                        Spacer()
                        Text("\(group.playlistIds.count) 个歌单")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button(role: .destructive) {
                            let remaining = syncStore.syncState.playlistGroups.filter { $0.id != group.id }
                            Task { _ = await syncStore.savePlaylistGroups(remaining) }
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption)
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        } header: {
            Text("歌单置顶与分组（置顶 \(syncStore.syncState.pinnedPlaylistIds.count) 个）")
        }
    }

    private var notesSummarySection: some View {
        Section("已同步单曲笔记（\(syncStore.notesByTrackURI.count)）") {
            if syncStore.notesByTrackURI.isEmpty {
                Text("在歌词页点击「笔记」按钮即可为任意曲目记录笔记和时间戳书签。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(syncStore.notesByTrackURI.values).sorted(by: { $0.updatedAt > $1.updatedAt }).prefix(10)) { item in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(item.trackName ?? item.trackUri)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                            Spacer()
                            if !item.bookmarks.isEmpty {
                                Text("\(item.bookmarks.count) 个书签")
                                    .font(.caption2)
                                    .foregroundStyle(.green)
                            }
                        }
                        if !item.note.isEmpty {
                            Text(item.note)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                }
            }
        }
    }

    private func applyCloudPreferencesToLocal() {
        let prefs = syncStore.syncState.preferences
        if let v = prefs.dynamicAmbientEnabled { dynamicAmbientEnabled = v }
        if let v = prefs.hapticsEnabled { hapticsEnabled = v }
        if let v = prefs.showRemainingTime { showRemainingTime = v }
        if let v = prefs.libraryGridLayout { libraryGridLayout = v }
        if let v = prefs.desktopSplitStageEnabled { desktopSplitStageEnabled = v }
    }

    private func preloadAliasDrafts() {
        aliasDrafts = syncStore.syncState.deviceAliases
    }
}
