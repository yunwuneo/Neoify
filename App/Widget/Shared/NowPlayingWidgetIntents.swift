import AppIntents
import NeoifyCore
import WidgetKit

struct TogglePlaybackWidgetIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "播放或暂停"
    static let description = IntentDescription("切换当前 Spotify Connect 设备的播放与暂停状态。")

    func perform() async throws -> some IntentResult {
        let controller = WidgetPlaybackController.makeDefault()
        _ = await controller.togglePlayPause()
        WidgetCenter.shared.reloadTimelines(ofKind: NeoifySharedIdentifiers.widgetKind)
        return .result()
    }
}

struct SkipToNextWidgetIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "下一首"
    static let description = IntentDescription("切换到 Spotify 播放队列中的下一首曲目。")

    func perform() async throws -> some IntentResult {
        let controller = WidgetPlaybackController.makeDefault()
        _ = await controller.skipToNext()
        WidgetCenter.shared.reloadTimelines(ofKind: NeoifySharedIdentifiers.widgetKind)
        return .result()
    }
}

struct SkipToPreviousWidgetIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "上一首"
    static let description = IntentDescription("切换到上一首曲目或回到曲目开头。")

    func perform() async throws -> some IntentResult {
        let controller = WidgetPlaybackController.makeDefault()
        _ = await controller.skipToPrevious()
        WidgetCenter.shared.reloadTimelines(ofKind: NeoifySharedIdentifiers.widgetKind)
        return .result()
    }
}

struct ToggleFavoriteWidgetIntent: AppIntent {
    static let title: LocalizedStringResource = "收藏或取消收藏"
    static let description = IntentDescription("将当前播放曲目收藏到 Spotify 音乐库或取消收藏。")

    func perform() async throws -> some IntentResult {
        let controller = WidgetPlaybackController.makeDefault()
        _ = await controller.toggleFavorite()
        WidgetCenter.shared.reloadTimelines(ofKind: NeoifySharedIdentifiers.widgetKind)
        return .result()
    }
}

struct RefreshPlaybackWidgetIntent: AppIntent {
    static let title: LocalizedStringResource = "同步播放状态"
    static let description = IntentDescription("向 Spotify Web API 拉取最新播放状态。")

    func perform() async throws -> some IntentResult {
        let controller = WidgetPlaybackController.makeDefault()
        _ = await controller.refreshSnapshotIfNeeded(maxAgeSeconds: 0, force: true)
        WidgetCenter.shared.reloadTimelines(ofKind: NeoifySharedIdentifiers.widgetKind)
        return .result()
    }
}
