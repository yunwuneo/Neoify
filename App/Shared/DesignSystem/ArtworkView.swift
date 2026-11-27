import SwiftUI
#if os(iOS)
import UIKit
typealias NeoifyPlatformImage = UIImage
#elseif os(macOS)
import AppKit
typealias NeoifyPlatformImage = NSImage
#endif

/// Lightweight main-actor memory cache + in-flight deduplicator for album/artist/playlist artwork.
/// Prevents SwiftUI `AsyncImage` flicker when switching tabs, scrolling grids, or skipping tracks.
@MainActor
final class ArtworkImageCache {
    static let shared = ArtworkImageCache()

    private let cache: NSCache<NSURL, NeoifyPlatformImage> = {
        let store = NSCache<NSURL, NeoifyPlatformImage>()
        store.countLimit = 180
        store.totalCostLimit = 64 * 1024 * 1024
        return store
    }()

    private var inFlightTasks: [URL: Task<NeoifyPlatformImage?, Never>] = [:]

    private init() {}

    func cachedImage(for url: URL) -> NeoifyPlatformImage? {
        cache.object(forKey: url as NSURL)
    }

    func loadImage(for url: URL) async -> NeoifyPlatformImage? {
        if let existing = cache.object(forKey: url as NSURL) {
            return existing
        }

        if let task = inFlightTasks[url] {
            return await task.value
        }

        let task = Task<NeoifyPlatformImage?, Never> { [weak self] in
            var request = URLRequest(url: url)
            request.cachePolicy = .returnCacheDataElseLoad
            request.timeoutInterval = 20

            guard let (data, response) = try? await URLSession.shared.data(for: request) else {
                self?.clearInFlight(for: url)
                return nil
            }
            if let http = response as? HTTPURLResponse, !(200 ... 299).contains(http.statusCode) {
                self?.clearInFlight(for: url)
                return nil
            }
            guard let image = NeoifyPlatformImage(data: data) else {
                self?.clearInFlight(for: url)
                return nil
            }
            self?.store(image, for: url, byteCount: data.count)
            self?.clearInFlight(for: url)
            return image
        }

        inFlightTasks[url] = task
        return await task.value
    }

    private func store(_ image: NeoifyPlatformImage, for url: URL, byteCount: Int) {
        cache.setObject(image, forKey: url as NSURL, cost: max(1, byteCount))
    }

    private func clearInFlight(for url: URL) {
        inFlightTasks[url] = nil
    }
}

struct ArtworkView: View {
    let url: URL?
    var cornerRadius: CGFloat = 10
    var placeholderSymbol: String = "music.note"
    /// Keeps the previously rendered image visible while a new URL loads (ideal for Now Playing crossfades).
    var preservePreviousDuringTransition: Bool = false

    @State private var loadedImage: NeoifyPlatformImage?
    @State private var loadedURL: URL?

    private var displayedImage: NeoifyPlatformImage? {
        if let url, let cached = ArtworkImageCache.shared.cachedImage(for: url) {
            return cached
        }
        if let url, loadedURL == url, let loadedImage {
            return loadedImage
        }
        if preservePreviousDuringTransition, let loadedImage {
            return loadedImage
        }
        return nil
    }

    var body: some View {
        ZStack {
            if let image = displayedImage {
                swiftUIImage(from: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .transition(.opacity.animation(.easeInOut(duration: 0.24)))
            } else {
                placeholder
            }
        }
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.24), .white.opacity(0.05)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.75
                )
        )
        .task(id: url?.absoluteString) {
            guard let url else {
                loadedImage = nil
                loadedURL = nil
                return
            }
            if let cached = ArtworkImageCache.shared.cachedImage(for: url) {
                loadedImage = cached
                loadedURL = url
                return
            }
            if !preservePreviousDuringTransition {
                loadedImage = nil
                loadedURL = nil
            }
            let fetched = await ArtworkImageCache.shared.loadImage(for: url)
            guard !Task.isCancelled else { return }
            if let fetched {
                withAnimation(.easeInOut(duration: 0.24)) {
                    loadedImage = fetched
                    loadedURL = url
                }
            }
        }
    }

    private func swiftUIImage(from image: NeoifyPlatformImage) -> Image {
        #if os(iOS)
        Image(uiImage: image)
        #else
        Image(nsImage: image)
        #endif
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color.primary.opacity(0.10),
                    Color.secondary.opacity(0.06)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: placeholderSymbol)
                .font(.title3.weight(.medium))
                .foregroundStyle(.secondary.opacity(0.75))
        }
    }
}

enum PlaybackTimeFormatter {
    static func format(milliseconds: Int) -> String {
        let totalSeconds = max(0, milliseconds / 1000)
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }

    static func formatRemaining(elapsedMs: Int, durationMs: Int) -> String {
        let remaining = max(0, durationMs - elapsedMs)
        return "-\(format(milliseconds: remaining))"
    }
}
