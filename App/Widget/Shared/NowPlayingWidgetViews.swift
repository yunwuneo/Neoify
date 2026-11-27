import AppIntents
import ImageIO
import NeoifyCore
import SwiftUI
import WidgetKit

struct NowPlayingWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme
    let entry: NowPlayingWidgetEntry

    private var snapshot: WidgetPlaybackSnapshot { entry.snapshot }

    private var widgetAccentColor: Color {
        guard let palette = entry.palette else { return .green }
        let tuned = palette.accent.tunedForAccent(isDarkMode: colorScheme == .dark)
        return Color(red: tuned.red, green: tuned.green, blue: tuned.blue)
    }

    private var widgetDominantColor: Color {
        guard let palette = entry.palette else { return .green }
        let tuned = palette.dominant.tunedForAmbient(isDarkMode: colorScheme == .dark)
        return Color(red: tuned.red, green: tuned.green, blue: tuned.blue)
    }

    private var widgetSecondaryColor: Color {
        guard let palette = entry.palette else { return .teal }
        let tuned = palette.secondary.tunedForAmbient(isDarkMode: colorScheme == .dark)
        return Color(red: tuned.red, green: tuned.green, blue: tuned.blue)
    }

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                smallView
            case .systemMedium:
                mediumView
            case .systemLarge:
                largeView
            #if os(iOS)
            case .accessoryRectangular:
                accessoryRectangularView
            #endif
            default:
                mediumView
            }
        }
        .widgetURL(snapshot.isAuthenticated ? NeoifyDeepLink.openNowPlaying.url : NeoifyDeepLink.openApp.url)
        .containerBackground(for: .widget) {
            widgetBackground
        }
    }

    @ViewBuilder
    private var widgetBackground: some View {
        let primaryOpacity = snapshot.isPlaying ? (colorScheme == .dark ? 0.30 : 0.18) : (colorScheme == .dark ? 0.16 : 0.10)
        let secondaryOpacity = snapshot.isPlaying ? (colorScheme == .dark ? 0.18 : 0.10) : 0.04

        #if os(iOS)
        if family == .accessoryRectangular {
            Color.clear
        } else {
            ZStack {
                Color(.systemBackground).opacity(0.2)
                LinearGradient(
                    colors: [
                        widgetDominantColor.opacity(primaryOpacity),
                        widgetSecondaryColor.opacity(secondaryOpacity),
                        Color.clear
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
        #else
        LinearGradient(
            colors: [
                widgetDominantColor.opacity(primaryOpacity),
                widgetSecondaryColor.opacity(secondaryOpacity),
                Color.clear
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        #endif
    }

    // MARK: - Small Widget

    @ViewBuilder
    private var smallView: some View {
        if !snapshot.isAuthenticated {
            unauthenticatedCompactView
        } else if !snapshot.hasTrack {
            emptyPlaybackCompactView
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    WidgetArtworkView(data: entry.artworkData, cornerRadius: 10)
                        .frame(width: 52, height: 52)
                        .shadow(color: .black.opacity(0.18), radius: 6, y: 3)

                    Spacer(minLength: 4)

                    statusIndicator
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(snapshot.trackName ?? "")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .widgetAccentable()
                    Text(snapshot.artistNames ?? "")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                HStack(spacing: 14) {
                    Button(intent: SkipToPreviousWidgetIntent()) {
                        Image(systemName: "backward.fill")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.plain)

                    Button(intent: TogglePlaybackWidgetIntent()) {
                        Image(systemName: snapshot.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.primary)
                            .widgetAccentable()
                    }
                    .buttonStyle(.plain)

                    Button(intent: SkipToNextWidgetIntent()) {
                        Image(systemName: "forward.fill")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 0)
                }
            }
            .padding(2)
        }
    }

    // MARK: - Medium Widget

    @ViewBuilder
    private var mediumView: some View {
        if !snapshot.isAuthenticated {
            unauthenticatedWideView
        } else if !snapshot.hasTrack {
            emptyPlaybackWideView
        } else {
            HStack(spacing: 14) {
                WidgetArtworkView(data: entry.artworkData, cornerRadius: 14)
                    .frame(width: 96, height: 96)
                    .shadow(color: .black.opacity(0.2), radius: 8, y: 4)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .top, spacing: 6) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(snapshot.trackName ?? "")
                                .font(.headline)
                                .lineLimit(1)
                                .widgetAccentable()
                            Text(snapshot.artistNames ?? "")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 4)

                        statusIndicator
                    }

                    if let deviceName = snapshot.deviceName, !deviceName.isEmpty {
                        Label(deviceName, systemImage: "hifispeaker.fill")
                            .font(.caption2)
                            .foregroundStyle(widgetAccentColor)
                            .lineLimit(1)
                    }

                    widgetProgressBar

                    HStack(spacing: 18) {
                        Button(intent: SkipToPreviousWidgetIntent()) {
                            Image(systemName: "backward.fill")
                                .font(.subheadline)
                        }
                        .buttonStyle(.plain)

                        Button(intent: TogglePlaybackWidgetIntent()) {
                            Image(systemName: snapshot.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                .font(.title)
                                .widgetAccentable()
                        }
                        .buttonStyle(.plain)

                        Button(intent: SkipToNextWidgetIntent()) {
                            Image(systemName: "forward.fill")
                                .font(.subheadline)
                        }
                        .buttonStyle(.plain)

                        Spacer(minLength: 4)

                        Button(intent: ToggleFavoriteWidgetIntent()) {
                            Image(systemName: (snapshot.isCurrentTrackSaved ?? false) ? "heart.fill" : "heart")
                                .font(.subheadline)
                                .foregroundStyle((snapshot.isCurrentTrackSaved ?? false) ? .green : .secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(2)
        }
    }

    // MARK: - Large Widget

    @ViewBuilder
    private var largeView: some View {
        if !snapshot.isAuthenticated {
            unauthenticatedWideView
        } else if !snapshot.hasTrack {
            emptyPlaybackWideView
        } else {
            VStack(spacing: 14) {
                HStack(spacing: 8) {
                    Label("Neoify", systemImage: snapshot.isPlaying ? "waveform" : "music.note")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                        .widgetAccentable()

                    Spacer()

                    if snapshot.isRateLimited(at: entry.date) {
                        Label("配额冷却中", systemImage: "hourglass")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    } else if let deviceName = snapshot.deviceName, !deviceName.isEmpty {
                        Label(deviceName, systemImage: "hifispeaker.fill")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                WidgetArtworkView(data: entry.artworkData, cornerRadius: 18)
                    .frame(width: 148, height: 148)
                    .shadow(color: .black.opacity(0.22), radius: 14, y: 6)

                VStack(spacing: 3) {
                    Text(snapshot.trackName ?? "")
                        .font(.headline)
                        .lineLimit(1)
                        .widgetAccentable()
                    Text(snapshot.artistNames ?? "")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let album = snapshot.albumTitle, !album.isEmpty {
                        Text(album)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
                .multilineTextAlignment(.center)

                widgetProgressBar

                HStack(spacing: 24) {
                    Button(intent: ToggleFavoriteWidgetIntent()) {
                        Image(systemName: (snapshot.isCurrentTrackSaved ?? false) ? "heart.fill" : "heart")
                            .font(.body)
                            .foregroundStyle((snapshot.isCurrentTrackSaved ?? false) ? .green : .secondary)
                    }
                    .buttonStyle(.plain)

                    Button(intent: SkipToPreviousWidgetIntent()) {
                        Image(systemName: "backward.fill")
                            .font(.title3)
                    }
                    .buttonStyle(.plain)

                    Button(intent: TogglePlaybackWidgetIntent()) {
                        Image(systemName: snapshot.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 40))
                            .widgetAccentable()
                    }
                    .buttonStyle(.plain)

                    Button(intent: SkipToNextWidgetIntent()) {
                        Image(systemName: "forward.fill")
                            .font(.title3)
                    }
                    .buttonStyle(.plain)

                    Button(intent: RefreshPlaybackWidgetIntent()) {
                        Image(systemName: "arrow.clockwise")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
        }
    }

    // MARK: - iOS Lock Screen Accessory

    #if os(iOS)
    private var accessoryRectangularView: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: snapshot.isPlaying ? "waveform" : "music.note")
                    .font(.caption2)
                    .widgetAccentable()
                Text(snapshot.hasTrack ? (snapshot.trackName ?? "Neoify") : "Neoify")
                    .font(.headline)
                    .lineLimit(1)
            }

            if snapshot.hasTrack {
                Text(snapshot.artistNames ?? "")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Text(snapshot.isAuthenticated ? "暂无活跃设备" : "打开 Neoify 连接")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    #endif

    // MARK: - Shared Components

    @ViewBuilder
    private var widgetProgressBar: some View {
        if snapshot.durationMs > 0 {
            if let range = snapshot.playbackDateRange(at: entry.date) {
                ProgressView(timerInterval: range, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .progressViewStyle(.linear)
                .tint(widgetAccentColor)
            } else {
                ProgressView(value: snapshot.progressFraction(at: entry.date))
                    .progressViewStyle(.linear)
                    .tint(widgetAccentColor)
            }
        }
    }

    @ViewBuilder
    private var statusIndicator: some View {
        if snapshot.isRateLimited(at: entry.date) {
            Image(systemName: "hourglass")
                .font(.caption)
                .foregroundStyle(.orange)
        } else {
            Image(systemName: snapshot.isPlaying ? "waveform" : "music.note")
                .font(.caption.weight(.semibold))
                .foregroundStyle(snapshot.isPlaying ? widgetAccentColor : .secondary)
                .widgetAccentable()
        }
    }

    private var unauthenticatedCompactView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "waveform.circle.fill")
                .font(.title)
                .foregroundStyle(.green)
                .widgetAccentable()
            Spacer(minLength: 0)
            Text("连接 Spotify")
                .font(.headline)
            Text("点按打开 Neoify 完成授权")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(2)
    }

    private var unauthenticatedWideView: some View {
        HStack(spacing: 14) {
            Image(systemName: "waveform.circle.fill")
                .font(.system(size: 44))
                .foregroundStyle(.green)
                .widgetAccentable()

            VStack(alignment: .leading, spacing: 4) {
                Text("尚未连接 Spotify")
                    .font(.headline)
                Text("打开 Neoify 完成 Client ID 与 OAuth 登录，即可在桌面实时查看并远程控制播放。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
            Spacer(minLength: 0)
        }
        .padding(4)
    }

    private var emptyPlaybackCompactView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "hifispeaker.badge.exclamationmark")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(intent: RefreshPlaybackWidgetIntent()) {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
            Text("暂无活跃设备")
                .font(.subheadline.weight(.semibold))
            Text("请先在原版 Spotify 启动播放")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(2)
    }

    private var emptyPlaybackWideView: some View {
        HStack(spacing: 14) {
            Image(systemName: "hifispeaker.badge.exclamationmark")
                .font(.system(size: 38))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 4) {
                Text("当前没有活跃的 Spotify 设备")
                    .font(.subheadline.weight(.semibold))
                Text("在手机或电脑打开原版 Spotify 播放后，点击右侧按钮同步状态。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 4)

            Button(intent: RefreshPlaybackWidgetIntent()) {
                Image(systemName: "arrow.clockwise.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.green)
            }
            .buttonStyle(.plain)
        }
        .padding(4)
    }
}

private struct WidgetArtworkView: View {
    let data: Data?
    var cornerRadius: CGFloat = 10

    var body: some View {
        Group {
            if let image = decodedImage {
                image
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    LinearGradient(
                        colors: [
                            Color.green.opacity(0.35),
                            Color.teal.opacity(0.22)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Image(systemName: "music.note")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(.white.opacity(0.1), lineWidth: 0.5)
        )
    }

    private var decodedImage: Image? {
        guard let data, !data.isEmpty else { return nil }
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return nil
        }
        // Decode directly to a WidgetKit-safe CGImage thumbnail (<= 300px, @2x scale = 150pt),
        // avoiding macOS NSImage Retina point-size bloat and WidgetArchiver drops.
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 300
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary)
            ?? CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        return Image(decorative: cgImage, scale: 2.0)
    }
}
