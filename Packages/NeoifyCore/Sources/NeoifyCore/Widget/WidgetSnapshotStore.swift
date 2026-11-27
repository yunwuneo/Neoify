import CryptoKit
import Foundation

public protocol WidgetSnapshotStoring: Sendable {
    func loadSnapshot() -> WidgetPlaybackSnapshot?
    func saveSnapshot(_ snapshot: WidgetPlaybackSnapshot)
    func loadArtworkData(for urlString: String) -> Data?
    func saveArtworkData(_ data: Data, for urlString: String)
    func clear()
}

public final class SharedWidgetSnapshotStore: WidgetSnapshotStoring, @unchecked Sendable {
    private static let snapshotFileName = "playback-snapshot.json"
    private static let snapshotDefaultsKey = "neoify.widget.playback_snapshot.v1"
    private static let artworkPrefix = "art_"
    private static let maxCachedArtworkFiles = 6

    private let lock = NSLock()
    private let baseDirectoryURL: URL
    private let sharedDefaults: UserDefaults?

    public init(
        appGroupID: String? = NeoifySharedIdentifiers.resolvedAppGroupID(),
        directoryURL: URL? = nil
    ) {
        if let directoryURL {
            self.baseDirectoryURL = directoryURL
            self.sharedDefaults = nil
        } else if let appGroupID,
                  !appGroupID.isEmpty,
                  let groupContainer = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) {
            let candidate = groupContainer.appendingPathComponent("NeoifyWidget", isDirectory: true)
            if Self.canWriteToDirectory(candidate) {
                self.baseDirectoryURL = candidate
            } else {
                let fallback = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                    ?? FileManager.default.temporaryDirectory
                self.baseDirectoryURL = fallback.appendingPathComponent("NeoifyWidgetShared", isDirectory: true)
            }
            self.sharedDefaults = UserDefaults(suiteName: appGroupID)
        } else {
            let fallback = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.baseDirectoryURL = fallback.appendingPathComponent("NeoifyWidgetShared", isDirectory: true)
            self.sharedDefaults = nil
        }
    }

    public func loadSnapshot() -> WidgetPlaybackSnapshot? {
        lock.withLock {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601

            let fileURL = baseDirectoryURL.appendingPathComponent(Self.snapshotFileName)
            let fileSnapshot: WidgetPlaybackSnapshot? = (try? Data(contentsOf: fileURL))
                .flatMap { try? decoder.decode(WidgetPlaybackSnapshot.self, from: $0) }
            let defaultsSnapshot: WidgetPlaybackSnapshot? = sharedDefaults?
                .data(forKey: Self.snapshotDefaultsKey)
                .flatMap { try? decoder.decode(WidgetPlaybackSnapshot.self, from: $0) }

            switch (fileSnapshot, defaultsSnapshot) {
            case let (file?, defaults?):
                return file.updatedAt >= defaults.updatedAt ? file : defaults
            case let (file?, nil):
                return file
            case let (nil, defaults?):
                return defaults
            case (nil, nil):
                return nil
            }
        }
    }

    public func saveSnapshot(_ snapshot: WidgetPlaybackSnapshot) {
        lock.withLock {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            guard let data = try? encoder.encode(snapshot) else { return }

            ensureDirectoryExists()
            let url = baseDirectoryURL.appendingPathComponent(Self.snapshotFileName)
            try? data.write(to: url, options: [.atomic])
            sharedDefaults?.set(data, forKey: Self.snapshotDefaultsKey)
        }
    }

    public func loadArtworkData(for urlString: String) -> Data? {
        guard !urlString.isEmpty else { return nil }
        return lock.withLock {
            let imageFile = baseDirectoryURL.appendingPathComponent(Self.artworkFileName(for: urlString))
            return try? Data(contentsOf: imageFile)
        }
    }

    public func saveArtworkData(_ data: Data, for urlString: String) {
        guard !urlString.isEmpty, !data.isEmpty else { return }
        lock.withLock {
            ensureDirectoryExists()
            let imageFile = baseDirectoryURL.appendingPathComponent(Self.artworkFileName(for: urlString))
            try? data.write(to: imageFile, options: [.atomic])
            pruneOldArtworkFilesLocked(keeping: imageFile.lastPathComponent)
        }
    }

    public func clear() {
        lock.withLock {
            let fileManager = FileManager.default
            if let contents = try? fileManager.contentsOfDirectory(at: baseDirectoryURL, includingPropertiesForKeys: nil) {
                for item in contents {
                    try? fileManager.removeItem(at: item)
                }
            }
            sharedDefaults?.removeObject(forKey: Self.snapshotDefaultsKey)
        }
    }

    private func ensureDirectoryExists() {
        try? FileManager.default.createDirectory(at: baseDirectoryURL, withIntermediateDirectories: true)
    }

    private func pruneOldArtworkFilesLocked(keeping protectedFileName: String) {
        let fileManager = FileManager.default
        guard let urls = try? fileManager.contentsOfDirectory(
            at: baseDirectoryURL,
            includingPropertiesForKeys: [.contentModificationDateKey]
        ) else {
            return
        }
        let artworkFiles = urls.filter { $0.lastPathComponent.hasPrefix(Self.artworkPrefix) }
        guard artworkFiles.count > Self.maxCachedArtworkFiles else { return }

        let sorted = artworkFiles.sorted { lhs, rhs in
            let lDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let rDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return lDate > rDate
        }
        for file in sorted.dropFirst(Self.maxCachedArtworkFiles) where file.lastPathComponent != protectedFileName {
            try? fileManager.removeItem(at: file)
        }
    }

    private static func artworkFileName(for urlString: String) -> String {
        let digest = SHA256.hash(data: Data(urlString.utf8))
        let hex = digest.prefix(12).map { String(format: "%02x", $0) }.joined()
        return "\(artworkPrefix)\(hex).jpg"
    }

    private static func canWriteToDirectory(_ url: URL) -> Bool {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: url, withIntermediateDirectories: true)
            let probe = url.appendingPathComponent(".write-probe")
            try Data().write(to: probe, options: [.atomic])
            try? fm.removeItem(at: probe)
            return true
        } catch {
            return false
        }
    }
}

public final class InMemoryWidgetSnapshotStore: WidgetSnapshotStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var snapshot: WidgetPlaybackSnapshot?
    private var artworkByURL: [String: Data] = [:]

    public init(initialSnapshot: WidgetPlaybackSnapshot? = nil) {
        self.snapshot = initialSnapshot
    }

    public func loadSnapshot() -> WidgetPlaybackSnapshot? {
        lock.withLock { snapshot }
    }

    public func saveSnapshot(_ snapshot: WidgetPlaybackSnapshot) {
        lock.withLock { self.snapshot = snapshot }
    }

    public func loadArtworkData(for urlString: String) -> Data? {
        lock.withLock { artworkByURL[urlString] }
    }

    public func saveArtworkData(_ data: Data, for urlString: String) {
        lock.withLock {
            artworkByURL[urlString] = data
        }
    }

    public func clear() {
        lock.withLock {
            snapshot = nil
            artworkByURL = [:]
        }
    }
}
