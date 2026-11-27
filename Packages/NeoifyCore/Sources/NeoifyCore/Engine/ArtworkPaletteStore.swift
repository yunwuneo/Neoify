import Foundation
import Observation

/// Observable LRU cache and asynchronous color extractor for Spotify artwork URLs.
/// Uses injected `HTTPClientProtocol` and optional `WidgetSnapshotStoring` disk reuse
/// so palette extraction is fast, deduplicated, and 100% unit-testable.
@MainActor
@Observable
public final class ArtworkPaletteStore {
    public private(set) var palettesByURL: [String: ArtworkPalette] = [:]

    private let httpClient: any HTTPClientProtocol
    private let widgetSnapshotStore: (any WidgetSnapshotStoring)?
    private let maxEntries: Int

    private var accessOrder: [String] = []
    private var inFlightTasks: [String: Task<ArtworkPalette?, Never>] = [:]

    public init(
        httpClient: any HTTPClientProtocol = URLSessionHTTPClient(),
        widgetSnapshotStore: (any WidgetSnapshotStoring)? = nil,
        maxEntries: Int = 64
    ) {
        self.httpClient = httpClient
        self.widgetSnapshotStore = widgetSnapshotStore
        self.maxEntries = max(4, maxEntries)
    }

    /// Returns the cached palette for `url`, or `.defaultSpotify` when not yet extracted.
    public func palette(for url: URL?) -> ArtworkPalette {
        guard let key = url?.absoluteString, !key.isEmpty else {
            return .defaultSpotify
        }
        return palettesByURL[key] ?? .defaultSpotify
    }

    /// Returns true if a palette has already been extracted and cached for `url`.
    public func hasCachedPalette(for url: URL?) -> Bool {
        guard let key = url?.absoluteString, !key.isEmpty else { return false }
        return palettesByURL[key] != nil
    }

    /// Loads or retrieves the extracted palette for `url`. Concurrent callers for the same URL
    /// share a single in-flight extraction task.
    @discardableResult
    public func loadPalette(for url: URL?) async -> ArtworkPalette {
        guard let url else {
            return .defaultSpotify
        }
        let key = url.absoluteString
        guard !key.isEmpty else {
            return .defaultSpotify
        }

        if let cached = palettesByURL[key] {
            touchLRU(key)
            return cached
        }

        if let existingTask = inFlightTasks[key] {
            return await existingTask.value ?? .defaultSpotify
        }

        let httpClient = self.httpClient
        let cachedDiskData = widgetSnapshotStore?.loadArtworkData(for: key)

        let task = Task<ArtworkPalette?, Never> {
            let imageData: Data?
            if let cachedDiskData, !cachedDiskData.isEmpty {
                imageData = cachedDiskData
            } else {
                let request = HTTPRequest(url: url, method: .get, timeoutInterval: 10)
                if let response = try? await httpClient.send(request),
                   (200 ..< 300).contains(response.statusCode),
                   !response.body.isEmpty {
                    imageData = response.body
                } else {
                    imageData = nil
                }
            }

            guard let imageData, !Task.isCancelled else { return nil }
            return await Task.detached(priority: .utility) {
                ArtworkPaletteExtractor.extract(from: imageData)
            }.value
        }

        inFlightTasks[key] = task
        let extracted = await task.value
        inFlightTasks[key] = nil

        if let extracted {
            storePalette(extracted, forKey: key)
            return extracted
        }
        return .defaultSpotify
    }

    /// Injects an already-extracted palette (for example from cached widget thumbnail bytes).
    public func cachePalette(_ palette: ArtworkPalette, for url: URL) {
        let key = url.absoluteString
        guard !key.isEmpty else { return }
        storePalette(palette, forKey: key)
    }

    public func clearCache() {
        for task in inFlightTasks.values {
            task.cancel()
        }
        inFlightTasks.removeAll()
        palettesByURL.removeAll()
        accessOrder.removeAll()
    }

    private func storePalette(_ palette: ArtworkPalette, forKey key: String) {
        palettesByURL[key] = palette
        touchLRU(key)

        while accessOrder.count > maxEntries {
            let evicted = accessOrder.removeFirst()
            palettesByURL.removeValue(forKey: evicted)
        }
    }

    private func touchLRU(_ key: String) {
        if let index = accessOrder.firstIndex(of: key) {
            accessOrder.remove(at: index)
        }
        accessOrder.append(key)
    }
}
