import NeoifyCore
import SwiftUI

struct ListeningArchiveView: View {
    private enum RankingTab: String, CaseIterable, Identifiable {
        case tracks = "Top 曲目"
        case artists = "Top 艺人"
        case albums = "Top 专辑"
        case recent = "最近播放"

        var id: String { rawValue }
    }

    let session: AppSessionStore

    @AppStorage(NeoifyPreferencesKey.dynamicAmbientEnabled) private var dynamicAmbientEnabled = true
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.neoifyNavigate) private var navigate

    @State private var selectedPeriod: ListeningStatsPeriod = .month
    @State private var selectedTab: RankingTab = .tracks

    private var statsStore: ListeningStatsStore { session.listeningStatsStore }
    private var backendSession: BackendSessionStore { session.backendSession }
    private var reporter: ScrobbleReporter { session.scrobbleReporter }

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
                    periodPickerBar

                    if reporter.needsRecentlyPlayedScope {
                        scopeUpgradeNotice
                    }

                    if statsStore.isLoading && statsStore.stats == nil {
                        ProgressView("正在加载个人听歌档案…")
                            .tint(accentColor)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 60)
                    } else if let stats = statsStore.stats {
                        summaryCardsGrid(stats.summary)
                        heatmapCard(stats.heatmap)
                        rankingSection(stats: stats)
                    } else if let error = statsStore.errorMessage {
                        errorCard(error)
                    } else {
                        emptyArchiveNotice
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .navigationTitle("听歌档案")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if reporter.pendingCount > 0 && backendSession.isSignedIn {
                    Button {
                        Task {
                            let uploaded = await reporter.flushPending()
                            if uploaded > 0 {
                                session.showFeedback("已同步 \(uploaded) 条离线听歌记录", systemImage: "icloud.and.arrow.up")
                                await statsStore.loadArchive(period: selectedPeriod)
                            }
                        }
                    } label: {
                        Label("同步 (\(reporter.pendingCount))", systemImage: "icloud.and.arrow.up")
                    }
                    .disabled(reporter.isFlushing)
                }

                if backendSession.isSignedIn {
                    Button {
                        Task {
                            _ = await session.syncListeningArchiveHistory(force: true)
                            await statsStore.loadArchive(period: selectedPeriod)
                        }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(statsStore.isLoading)
                    .help("同步后台听歌历史并刷新档案")
                }
            }
        }
        .refreshable {
            _ = await session.syncListeningArchiveHistory(force: true)
            await statsStore.loadArchive(period: selectedPeriod)
        }
        .task {
            selectedPeriod = statsStore.selectedPeriod
            if backendSession.isSignedIn {
                _ = await session.syncListeningArchiveHistory(force: true)
                await statsStore.loadArchive(period: selectedPeriod)
            }
        }
        .onChange(of: selectedPeriod) { _, nextPeriod in
            guard backendSession.isSignedIn else { return }
            Task { await statsStore.loadArchive(period: nextPeriod) }
        }
    }

    private var periodPickerBar: some View {
        Picker("统计周期", selection: $selectedPeriod) {
            ForEach(ListeningStatsPeriod.allCases) { period in
                Text(period.displayName).tag(period)
            }
        }
        .pickerStyle(.segmented)
    }

    private func summaryCardsGrid(_ summary: ListeningStatsSummary) -> some View {
        let columns = [GridItem(.adaptive(minimum: 148), spacing: 12)]
        return LazyVGrid(columns: columns, spacing: 12) {
            metricTile(
                title: "听歌时长",
                value: Self.formatDurationHuman(summary.totalListenedMs),
                subtitle: "累计有效聆听",
                icon: "clock.fill"
            )
            metricTile(
                title: "播放次数",
                value: "\(summary.totalPlays)",
                subtitle: "\(summary.uniqueTracks) 首不同曲目",
                icon: "waveform"
            )
            metricTile(
                title: "覆盖艺人",
                value: "\(summary.uniqueArtists)",
                subtitle: "\(summary.uniqueAlbums) 张专辑",
                icon: "person.2.fill"
            )
            metricTile(
                title: "活跃天数",
                value: "\(summary.activeDays) 天",
                subtitle: summary.currentStreakDays > 0 ? "当前连续 \(summary.currentStreakDays) 天" : "开启今日聆听",
                icon: "flame.fill"
            )
        }
    }

    private func metricTile(title: String, value: String, subtitle: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(accentColor)
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.title2.weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .neoifyGlassCard(cornerRadius: 16, tint: accentColor.opacity(0.06))
    }

    private func heatmapCard(_ days: [ListeningHeatmapDay]) -> some View {
        let gridWeeks = 14
        let cells = Self.buildHeatmapCells(from: days, weeks: gridWeeks)
        let maxPlays = max(1, cells.map(\.playCount).max() ?? 1)

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("听歌热力图（近 \(gridWeeks) 周）", systemImage: "square.grid.3x3.fill")
                    .font(.headline)
                Spacer()
                HStack(spacing: 4) {
                    Text("少")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    ForEach(0 ..< 5, id: \.self) { level in
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(heatmapColor(level: level))
                            .frame(width: 10, height: 10)
                    }
                    Text("多")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(0 ..< gridWeeks, id: \.self) { weekIndex in
                        VStack(spacing: 4) {
                            ForEach(0 ..< 7, id: \.self) { dayIndex in
                                let idx = weekIndex * 7 + dayIndex
                                if idx < cells.count {
                                    let cell = cells[idx]
                                    let level = Self.heatmapLevel(playCount: cell.playCount, maxPlays: maxPlays)
                                    RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                        .fill(heatmapColor(level: level))
                                        .frame(width: 15, height: 15)
                                        .help("\(cell.dateKey)：\(cell.playCount) 次播放（\(Self.formatDurationHuman(cell.listenedMs))）")
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            if reporter.pendingCount > 0 {
                Label("本地离线队列还有 \(reporter.pendingCount) 条待同步记录", systemImage: "clock.badge.exclamationmark")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if let syncedAt = reporter.lastHistoryBackfillAt {
                Label {
                    Text("已自动校验 Spotify 最近播放历史（")
                    + Text(syncedAt, style: .relative)
                    + Text("前）")
                } icon: {
                    Image(systemName: "checkmark.icloud")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .neoifyGlassCard(cornerRadius: 18, tint: accentColor.opacity(0.05))
    }

    private func rankingSection(stats: ListeningStatsResponse) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("维度", selection: $selectedTab) {
                ForEach(RankingTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)

            switch selectedTab {
            case .tracks:
                if stats.topTracks.isEmpty {
                    emptySectionPlaceholder("当前周期暂无曲目记录")
                } else {
                    VStack(spacing: 8) {
                        ForEach(Array(stats.topTracks.enumerated()), id: \.element.id) { index, track in
                            topTrackRow(rank: index + 1, track: track)
                        }
                    }
                }

            case .artists:
                if stats.topArtists.isEmpty {
                    emptySectionPlaceholder("当前周期暂无艺人记录")
                } else {
                    VStack(spacing: 8) {
                        ForEach(Array(stats.topArtists.enumerated()), id: \.element.id) { index, artist in
                            topArtistRow(rank: index + 1, artist: artist)
                        }
                    }
                }

            case .albums:
                if stats.topAlbums.isEmpty {
                    emptySectionPlaceholder("当前周期暂无专辑记录")
                } else {
                    VStack(spacing: 8) {
                        ForEach(Array(stats.topAlbums.enumerated()), id: \.element.id) { index, album in
                            topAlbumRow(rank: index + 1, album: album)
                        }
                    }
                }

            case .recent:
                if statsStore.recentScrobbles.isEmpty {
                    emptySectionPlaceholder("暂无最近播放流水")
                } else {
                    VStack(spacing: 8) {
                        ForEach(statsStore.recentScrobbles) { item in
                            recentRow(item)
                        }
                    }
                }
            }
        }
    }

    private func topTrackRow(rank: Int, track: TopTrackStat) -> some View {
        HStack(spacing: 12) {
            Text("\(rank)")
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(rank <= 3 ? accentColor : .secondary)
                .frame(width: 24)

            ArtworkView(url: track.artworkURL, cornerRadius: 8, placeholderSymbol: "music.note")
                .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 3) {
                Text(track.trackName)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(track.artistName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text("首次发现：\(Self.shortDateString(track.firstDiscoveredAt))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 3) {
                Text("\(track.playCount) 次")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                Text(Self.formatDurationHuman(track.totalListenedMs))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .neoifyGlassCard(cornerRadius: 14)
        .contentShape(Rectangle())
        .onTapGesture {
            HapticFeedbackManager.selection()
            Task { await session.playerStore.playTracks(uris: [track.trackUri]) }
        }
    }

    private func topArtistRow(rank: Int, artist: TopArtistStat) -> some View {
        HStack(spacing: 12) {
            Text("\(rank)")
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(rank <= 3 ? accentColor : .secondary)
                .frame(width: 24)

            ArtworkView(url: artist.artworkURL, cornerRadius: 22, placeholderSymbol: "person.wave.2")
                .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 3) {
                Text(artist.artistName)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text("\(artist.uniqueTracks) 首曲目 · 首次发现 \(Self.shortDateString(artist.firstDiscoveredAt))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 3) {
                Text("\(artist.playCount) 次")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                Text(Self.formatDurationHuman(artist.totalListenedMs))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .neoifyGlassCard(cornerRadius: 14)
        .contentShape(Rectangle())
        .onTapGesture {
            if let artistID = artist.artistId, !artistID.isEmpty, let navigate {
                navigate(.artist(SpotifyArtist(id: artistID, name: artist.artistName)))
            }
        }
    }

    private func topAlbumRow(rank: Int, album: TopAlbumStat) -> some View {
        HStack(spacing: 12) {
            Text("\(rank)")
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(rank <= 3 ? accentColor : .secondary)
                .frame(width: 24)

            ArtworkView(url: album.artworkURL, cornerRadius: 8, placeholderSymbol: "opticaldisc")
                .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 3) {
                Text(album.albumName)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(album.artistName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text("首次发现：\(Self.shortDateString(album.firstDiscoveredAt))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 3) {
                Text("\(album.playCount) 次")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                Text(Self.formatDurationHuman(album.totalListenedMs))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .neoifyGlassCard(cornerRadius: 14)
        .contentShape(Rectangle())
        .onTapGesture {
            if let albumID = album.albumId, !albumID.isEmpty, let navigate {
                navigate(.album(SpotifyAlbum(id: albumID, name: album.albumName)))
            }
        }
    }

    private func recentRow(_ item: RecentScrobbleItem) -> some View {
        HStack(spacing: 12) {
            ArtworkView(url: item.artworkURL, cornerRadius: 8, placeholderSymbol: "music.note")
                .frame(width: 42, height: 42)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.trackName)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Text("\(item.artistName) · 累计 \(item.totalPlayCount) 次")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                Text(item.playedAt, style: .relative)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                if let device = item.deviceName, !device.isEmpty {
                    Text(device)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .neoifyGlassCard(cornerRadius: 14)
        .contentShape(Rectangle())
        .onTapGesture {
            HapticFeedbackManager.selection()
            Task { await session.playerStore.playTracks(uris: [item.trackUri]) }
        }
    }

    private var scopeUpgradeNotice: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "clock.arrow.trianglehead.counterclockwise.rotate.90")
                .font(.title3)
                .foregroundStyle(.orange)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                Text("需补充 Spotify「最近播放历史」权限")
                    .font(.subheadline.weight(.semibold))
                Text("当前登录态尚未授权 user-read-recently-played，锁屏或后台期间的听歌记录暂时无法自动补全。请前往「设置 → Spotify 账号」退出并重新登录后即可开启自动回补。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .neoifyGlassCard(cornerRadius: 16, tint: .orange.opacity(0.10))
    }

    private var unauthenticatedNotice: some View {
        VStack(spacing: 14) {
            Image(systemName: "chart.bar.xaxis")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(accentColor)
            Text("登录 Neoify 自托管后端以开启听歌档案")
                .font(.headline)
            Text("播放任意歌曲满 30 秒或过半后将自动无感记录并离线缓存，零额外 Spotify API 配额消耗。前往「设置 → Neoify 自托管后端」登录后即可自动同步并生成多维度统计与热力图。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            if reporter.pendingCount > 0 {
                Text("当前已在本地安全暂存 \(reporter.pendingCount) 条听歌记录，登录后自动上传。")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(accentColor)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(28)
        .neoifyGlassCard(cornerRadius: 20, tint: accentColor.opacity(0.06))
    }

    private var emptyArchiveNotice: some View {
        emptySectionPlaceholder("尚未沉淀听歌记录，开始播放音乐满 30 秒后将自动记录。")
    }

    private func errorCard(_ message: String) -> some View {
        VStack(spacing: 10) {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Button("重试") {
                Task { await statsStore.loadArchive(period: selectedPeriod) }
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .neoifyGlassCard(cornerRadius: 16)
    }

    private func emptySectionPlaceholder(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 32)
            .neoifyGlassCard(cornerRadius: 16)
    }

    private func heatmapColor(level: Int) -> Color {
        switch level {
        case 0: return colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.07)
        case 1: return accentColor.opacity(0.28)
        case 2: return accentColor.opacity(0.50)
        case 3: return accentColor.opacity(0.75)
        default: return accentColor
        }
    }

    private struct HeatmapCell {
        let dateKey: String
        let playCount: Int
        let listenedMs: Int
    }

    private static func buildHeatmapCells(from days: [ListeningHeatmapDay], weeks: Int) -> [HeatmapCell] {
        let map = Dictionary(uniqueKeysWithValues: days.map { ($0.date, $0) })
        let totalDays = weeks * 7
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current

        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"

        let today = calendar.startOfDay(for: Date())
        return (0 ..< totalDays).reversed().map { offset in
            let date = calendar.date(byAdding: .day, value: -offset, to: today) ?? today
            let key = formatter.string(from: date)
            let hit = map[key]
            return HeatmapCell(
                dateKey: key,
                playCount: hit?.playCount ?? 0,
                listenedMs: hit?.listenedMs ?? 0
            )
        }
    }

    private static func heatmapLevel(playCount: Int, maxPlays: Int) -> Int {
        guard playCount > 0 else { return 0 }
        let ratio = Double(playCount) / Double(max(1, maxPlays))
        if ratio <= 0.25 { return 1 }
        if ratio <= 0.50 { return 2 }
        if ratio <= 0.75 { return 3 }
        return 4
    }

    private static func formatDurationHuman(_ ms: Int) -> String {
        let totalMinutes = ms / 60_000
        if totalMinutes < 1 {
            let seconds = max(0, ms / 1000)
            return "\(seconds) 秒"
        }
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0 {
            return "\(hours) 小时 \(minutes) 分"
        }
        return "\(minutes) 分钟"
    }

    private static func shortDateString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
