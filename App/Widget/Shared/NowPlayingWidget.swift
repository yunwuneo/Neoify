import Foundation
import NeoifyCore
import SwiftUI
import WidgetKit

struct NowPlayingWidgetEntry: TimelineEntry, Sendable {
    let date: Date
    let snapshot: WidgetPlaybackSnapshot
    let artworkData: Data?
    let palette: ArtworkPalette?

    init(
        date: Date,
        snapshot: WidgetPlaybackSnapshot,
        artworkData: Data?,
        palette: ArtworkPalette? = nil
    ) {
        self.date = date
        self.snapshot = snapshot
        self.artworkData = artworkData
        self.palette = palette ?? artworkData.flatMap { ArtworkPaletteExtractor.extract(from: $0) }
    }
}

private struct SendableTimelineCompletion: @unchecked Sendable {
    let invoke: (Timeline<NowPlayingWidgetEntry>) -> Void
}

struct NowPlayingTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> NowPlayingWidgetEntry {
        NowPlayingWidgetEntry(
            date: Date(),
            snapshot: .placeholder,
            artworkData: nil
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (NowPlayingWidgetEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
            return
        }
        let controller = WidgetPlaybackController.makeDefault()
        let cached = controller.cachedSnapshot()
        let artwork = controller.cachedArtworkData(for: cached)
        completion(NowPlayingWidgetEntry(date: Date(), snapshot: cached, artworkData: artwork))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NowPlayingWidgetEntry>) -> Void) {
        let wrappedCompletion = SendableTimelineCompletion(invoke: completion)
        Task {
            let controller = WidgetPlaybackController.makeDefault()
            // Reuses snapshots written within 15s (unless the track already ended),
            // and guarantees downsampled artwork bytes are loaded in memory before archiving.
            let payload = await controller.loadTimelinePayload(maxAgeSeconds: 15, force: false)
            let now = Date()

            let predicted = payload.snapshot.predictedTimelineSnapshots(from: now, maxFutureTracks: 3)
            let entries = predicted.map { item in
                NowPlayingWidgetEntry(
                    date: item.date,
                    snapshot: item.snapshot,
                    artworkData: payload.artworkData(for: item.snapshot)
                )
            }

            let reloadPolicy = Self.computeReloadPolicy(for: payload.snapshot, now: now)
            wrappedCompletion.invoke(Timeline(entries: entries, policy: reloadPolicy))
        }
    }

    static func computeReloadPolicy(
        for snapshot: WidgetPlaybackSnapshot,
        now: Date
    ) -> TimelineReloadPolicy {
        if !snapshot.isAuthenticated {
            return .never
        }
        if let cooldown = snapshot.rateLimitCooldownUntil, cooldown > now {
            return .after(cooldown.addingTimeInterval(5))
        }
        if snapshot.isPlaying {
            // Wake right after the current track finishes (bounded 15s...180s) to reconcile with Spotify API.
            if let boundary = snapshot.nextTrackBoundaryDate(at: now) {
                let minDate = now.addingTimeInterval(15)
                let maxDate = now.addingTimeInterval(180)
                let clamped = min(max(boundary, minDate), maxDate)
                return .after(clamped)
            }
            return .after(now.addingTimeInterval(120))
        }
        return .after(now.addingTimeInterval(900))
    }
}

struct NowPlayingWidget: Widget {
    let kind: String = NeoifySharedIdentifiers.widgetKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: NowPlayingTimelineProvider()) { entry in
            NowPlayingWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Neoify 现正播放")
        .description("展示当前 Spotify 播放曲目，并支持远程播放/暂停、切歌与红心收藏。")
        .supportedFamilies(supportedFamilies)
    }

    private var supportedFamilies: [WidgetFamily] {
        #if os(iOS)
        return [.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular]
        #else
        return [.systemSmall, .systemMedium, .systemLarge]
        #endif
    }
}
