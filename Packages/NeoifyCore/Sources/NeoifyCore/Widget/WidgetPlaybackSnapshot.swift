import Foundation

public enum NeoifySharedIdentifiers {
    public static let widgetKind = "com.neo.neoify.now-playing-widget"
    public static let appGroupInfoPlistKey = "NEOIFY_APP_GROUP_ID"
    public static let keychainAccessGroupInfoPlistKey = "NEOIFY_KEYCHAIN_ACCESS_GROUP"

    public static func resolvedAppGroupID(bundle: Bundle = .main) -> String? {
        normalizedEntitlementValue(bundle.object(forInfoDictionaryKey: appGroupInfoPlistKey) as? String)
    }

    public static func resolvedKeychainAccessGroup(bundle: Bundle = .main) -> String? {
        normalizedEntitlementValue(bundle.object(forInfoDictionaryKey: keychainAccessGroupInfoPlistKey) as? String)
    }

    public static func normalizedEntitlementValue(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.contains("$(") {
            return nil
        }
        return trimmed
    }
}

public enum NeoifyDeepLink: Equatable, Sendable {
    case openApp
    case openNowPlaying
    case togglePlayPause
    case skipToNext
    case skipToPrevious
    case toggleFavorite
    case refreshPlayback

    public var url: URL {
        switch self {
        case .openApp:
            return URL(string: "neoify://open")!
        case .openNowPlaying:
            return URL(string: "neoify://now-playing")!
        case .togglePlayPause:
            return URL(string: "neoify://control/toggle-play-pause")!
        case .skipToNext:
            return URL(string: "neoify://control/next")!
        case .skipToPrevious:
            return URL(string: "neoify://control/previous")!
        case .toggleFavorite:
            return URL(string: "neoify://control/toggle-favorite")!
        case .refreshPlayback:
            return URL(string: "neoify://control/refresh")!
        }
    }

    public static func parse(_ url: URL) -> NeoifyDeepLink? {
        guard url.scheme?.lowercased() == "neoify" else { return nil }
        let host = url.host?.lowercased() ?? ""
        let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()

        if host == "callback" {
            return nil
        }

        switch host {
        case "open":
            return .openApp
        case "now-playing":
            return .openNowPlaying
        case "control":
            switch path {
            case "toggle-play-pause": return .togglePlayPause
            case "next": return .skipToNext
            case "previous": return .skipToPrevious
            case "toggle-favorite": return .toggleFavorite
            case "refresh": return .refreshPlayback
            default: return nil
            }
        default:
            return nil
        }
    }
}

public struct WidgetUpcomingTrack: Codable, Sendable, Equatable {
    public let trackID: String?
    public let trackURI: String
    public let trackName: String
    public let artistNames: String
    public let albumTitle: String?
    public let artworkURLString: String?
    public let durationMs: Int

    public init(
        trackID: String? = nil,
        trackURI: String,
        trackName: String,
        artistNames: String,
        albumTitle: String? = nil,
        artworkURLString: String? = nil,
        durationMs: Int
    ) {
        self.trackID = trackID
        self.trackURI = trackURI
        self.trackName = trackName
        self.artistNames = artistNames
        self.albumTitle = albumTitle
        self.artworkURLString = artworkURLString
        self.durationMs = max(0, durationMs)
    }

    public static func from(_ track: SpotifyTrack) -> WidgetUpcomingTrack {
        WidgetUpcomingTrack(
            trackID: track.id,
            trackURI: track.uri,
            trackName: track.name,
            artistNames: track.artistNames,
            albumTitle: track.albumTitle.isEmpty ? nil : track.albumTitle,
            artworkURLString: track.widgetArtworkURL?.absoluteString,
            durationMs: track.effectiveDurationMs
        )
    }
}

public struct WidgetPlaybackSnapshot: Codable, Sendable, Equatable {
    public let isAuthenticated: Bool
    public let trackID: String?
    public let trackURI: String?
    public let trackName: String?
    public let artistNames: String?
    public let albumTitle: String?
    public let artworkURLString: String?
    public let isPlaying: Bool
    public let isCurrentTrackSaved: Bool?
    public let deviceID: String?
    public let deviceName: String?
    public let progressMs: Int
    public let durationMs: Int
    public let isNoActiveDevice: Bool
    public let rateLimitCooldownUntil: Date?
    public let repeatMode: RepeatMode?
    public let upcomingTracks: [WidgetUpcomingTrack]
    public let updatedAt: Date

    public init(
        isAuthenticated: Bool,
        trackID: String? = nil,
        trackURI: String? = nil,
        trackName: String? = nil,
        artistNames: String? = nil,
        albumTitle: String? = nil,
        artworkURLString: String? = nil,
        isPlaying: Bool = false,
        isCurrentTrackSaved: Bool? = nil,
        deviceID: String? = nil,
        deviceName: String? = nil,
        progressMs: Int = 0,
        durationMs: Int = 0,
        isNoActiveDevice: Bool = false,
        rateLimitCooldownUntil: Date? = nil,
        repeatMode: RepeatMode? = nil,
        upcomingTracks: [WidgetUpcomingTrack] = [],
        updatedAt: Date = Date()
    ) {
        self.isAuthenticated = isAuthenticated
        self.trackID = trackID
        self.trackURI = trackURI
        self.trackName = trackName
        self.artistNames = artistNames
        self.albumTitle = albumTitle
        self.artworkURLString = artworkURLString
        self.isPlaying = isPlaying
        self.isCurrentTrackSaved = isCurrentTrackSaved
        self.deviceID = deviceID
        self.deviceName = deviceName
        self.progressMs = max(0, progressMs)
        self.durationMs = max(0, durationMs)
        self.isNoActiveDevice = isNoActiveDevice
        self.rateLimitCooldownUntil = rateLimitCooldownUntil
        self.repeatMode = repeatMode
        self.upcomingTracks = upcomingTracks
        self.updatedAt = updatedAt
    }

    enum CodingKeys: String, CodingKey {
        case isAuthenticated
        case trackID
        case trackURI
        case trackName
        case artistNames
        case albumTitle
        case artworkURLString
        case isPlaying
        case isCurrentTrackSaved
        case deviceID
        case deviceName
        case progressMs
        case durationMs
        case isNoActiveDevice
        case rateLimitCooldownUntil
        case repeatMode
        case upcomingTracks
        case updatedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isAuthenticated = try container.decode(Bool.self, forKey: .isAuthenticated)
        trackID = try container.decodeIfPresent(String.self, forKey: .trackID)
        trackURI = try container.decodeIfPresent(String.self, forKey: .trackURI)
        trackName = try container.decodeIfPresent(String.self, forKey: .trackName)
        artistNames = try container.decodeIfPresent(String.self, forKey: .artistNames)
        albumTitle = try container.decodeIfPresent(String.self, forKey: .albumTitle)
        artworkURLString = try container.decodeIfPresent(String.self, forKey: .artworkURLString)
        isPlaying = try container.decodeIfPresent(Bool.self, forKey: .isPlaying) ?? false
        isCurrentTrackSaved = try container.decodeIfPresent(Bool.self, forKey: .isCurrentTrackSaved)
        deviceID = try container.decodeIfPresent(String.self, forKey: .deviceID)
        deviceName = try container.decodeIfPresent(String.self, forKey: .deviceName)
        progressMs = max(0, try container.decodeIfPresent(Int.self, forKey: .progressMs) ?? 0)
        durationMs = max(0, try container.decodeIfPresent(Int.self, forKey: .durationMs) ?? 0)
        isNoActiveDevice = try container.decodeIfPresent(Bool.self, forKey: .isNoActiveDevice) ?? false
        rateLimitCooldownUntil = try container.decodeIfPresent(Date.self, forKey: .rateLimitCooldownUntil)
        repeatMode = try container.decodeIfPresent(RepeatMode.self, forKey: .repeatMode)
        upcomingTracks = try container.decodeIfPresent([WidgetUpcomingTrack].self, forKey: .upcomingTracks) ?? []
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
    }

    public var hasTrack: Bool {
        if let trackName, !trackName.isEmpty {
            return true
        }
        return false
    }

    public func isRateLimited(at date: Date = Date()) -> Bool {
        guard let rateLimitCooldownUntil else { return false }
        return rateLimitCooldownUntil > date
    }

    public func estimatedProgressMs(at date: Date = Date()) -> Int {
        guard isPlaying else {
            return clamped(progressMs)
        }
        let elapsedMs = max(0, Int((date.timeIntervalSince(updatedAt) * 1000).rounded()))
        return clamped(progressMs + elapsedMs)
    }

    public func hasTrackEnded(at date: Date = Date()) -> Bool {
        guard isPlaying, durationMs > 0 else { return false }
        let elapsedMs = max(0, Int((date.timeIntervalSince(updatedAt) * 1000).rounded()))
        return (progressMs + elapsedMs) >= durationMs
    }

    public func progressFraction(at date: Date = Date()) -> Double {
        guard durationMs > 0 else { return 0 }
        return min(1, max(0, Double(estimatedProgressMs(at: date)) / Double(durationMs)))
    }

    /// Date interval for WidgetKit native `ProgressView(timerInterval:countsDown:)` when playing.
    public func playbackDateRange(at referenceDate: Date = Date()) -> ClosedRange<Date>? {
        guard isPlaying, durationMs > 0 else { return nil }
        let currentMs = estimatedProgressMs(at: referenceDate)
        let start = referenceDate.addingTimeInterval(-Double(currentMs) / 1000.0)
        let end = start.addingTimeInterval(Double(durationMs) / 1000.0)
        guard end > start else { return nil }
        return start ... end
    }

    public func nextTrackBoundaryDate(at referenceDate: Date = Date()) -> Date? {
        guard isPlaying, durationMs > 0 else { return nil }
        let elapsedMs = max(0, Int((referenceDate.timeIntervalSince(updatedAt) * 1000).rounded()))
        let rawRemainingMs = durationMs - (progressMs + elapsedMs)
        guard rawRemainingMs > 0 else { return nil }
        return referenceDate.addingTimeInterval(Double(rawRemainingMs) / 1000.0 + 1.5)
    }

    /// Generates predictive timeline snapshots so WidgetKit can automatically advance to upcoming
    /// queued tracks at exact track boundaries even when iOS defers background network wakeups.
    public func predictedTimelineSnapshots(
        from referenceDate: Date = Date(),
        maxFutureTracks: Int = 3
    ) -> [(date: Date, snapshot: WidgetPlaybackSnapshot)] {
        var entries: [(date: Date, snapshot: WidgetPlaybackSnapshot)] = [(referenceDate, self)]
        guard isAuthenticated, isPlaying, durationMs > 0 else {
            return entries
        }

        let elapsedMs = max(0, Int((referenceDate.timeIntervalSince(updatedAt) * 1000).rounded()))
        let remainingMs = durationMs - (progressMs + elapsedMs)
        guard remainingMs > 0 else {
            return entries
        }

        var cursorDate = referenceDate.addingTimeInterval(Double(remainingMs) / 1000.0)

        if repeatMode == .track {
            let repeated = WidgetPlaybackSnapshot(
                isAuthenticated: isAuthenticated,
                trackID: trackID,
                trackURI: trackURI,
                trackName: trackName,
                artistNames: artistNames,
                albumTitle: albumTitle,
                artworkURLString: artworkURLString,
                isPlaying: true,
                isCurrentTrackSaved: isCurrentTrackSaved,
                deviceID: deviceID,
                deviceName: deviceName,
                progressMs: 0,
                durationMs: durationMs,
                isNoActiveDevice: false,
                rateLimitCooldownUntil: rateLimitCooldownUntil,
                repeatMode: repeatMode,
                upcomingTracks: upcomingTracks,
                updatedAt: cursorDate
            )
            entries.append((cursorDate, repeated))
            return entries
        }

        let slice = Array(upcomingTracks.prefix(max(0, maxFutureTracks)))
        for (index, nextTrack) in slice.enumerated() {
            let remainingQueue = Array(slice.dropFirst(index + 1))
            let predicted = WidgetPlaybackSnapshot(
                isAuthenticated: isAuthenticated,
                trackID: nextTrack.trackID,
                trackURI: nextTrack.trackURI,
                trackName: nextTrack.trackName,
                artistNames: nextTrack.artistNames,
                albumTitle: nextTrack.albumTitle,
                artworkURLString: nextTrack.artworkURLString,
                isPlaying: true,
                isCurrentTrackSaved: nil,
                deviceID: deviceID,
                deviceName: deviceName,
                progressMs: 0,
                durationMs: nextTrack.durationMs,
                isNoActiveDevice: false,
                rateLimitCooldownUntil: rateLimitCooldownUntil,
                repeatMode: repeatMode,
                upcomingTracks: remainingQueue,
                updatedAt: cursorDate
            )
            entries.append((cursorDate, predicted))
            guard nextTrack.durationMs > 0 else { break }
            cursorDate = cursorDate.addingTimeInterval(Double(nextTrack.durationMs) / 1000.0)
        }

        return entries
    }

    public func withUpdatedControl(
        isPlaying: Bool? = nil,
        isCurrentTrackSaved: Bool? = nil,
        progressMs: Int? = nil,
        rateLimitCooldownUntil: Date? = nil,
        updatedAt: Date = Date()
    ) -> WidgetPlaybackSnapshot {
        WidgetPlaybackSnapshot(
            isAuthenticated: isAuthenticated,
            trackID: trackID,
            trackURI: trackURI,
            trackName: trackName,
            artistNames: artistNames,
            albumTitle: albumTitle,
            artworkURLString: artworkURLString,
            isPlaying: isPlaying ?? self.isPlaying,
            isCurrentTrackSaved: isCurrentTrackSaved ?? self.isCurrentTrackSaved,
            deviceID: deviceID,
            deviceName: deviceName,
            progressMs: progressMs ?? self.progressMs,
            durationMs: durationMs,
            isNoActiveDevice: isNoActiveDevice,
            rateLimitCooldownUntil: rateLimitCooldownUntil ?? self.rateLimitCooldownUntil,
            repeatMode: repeatMode,
            upcomingTracks: upcomingTracks,
            updatedAt: updatedAt
        )
    }

    public static func from(
        playbackState: PlaybackState?,
        queue: PlaybackQueue? = nil,
        isAuthenticated: Bool,
        isCurrentTrackSaved: Bool?,
        isNoActiveDevice: Bool,
        rateLimitCooldownUntil: Date?,
        activeDevice: PlaybackDevice?,
        progressMs: Int,
        now: Date
    ) -> WidgetPlaybackSnapshot {
        guard isAuthenticated else {
            return .unauthenticated(updatedAt: now)
        }
        let track = playbackState?.item
        let upcoming = Array((queue?.queue ?? []).prefix(3)).map(WidgetUpcomingTrack.from)
        return WidgetPlaybackSnapshot(
            isAuthenticated: true,
            trackID: track?.id,
            trackURI: track?.uri,
            trackName: track?.name,
            artistNames: track?.artistNames,
            albumTitle: track?.albumTitle,
            artworkURLString: track?.widgetArtworkURL?.absoluteString,
            isPlaying: playbackState?.isPlaying ?? false,
            isCurrentTrackSaved: isCurrentTrackSaved,
            deviceID: playbackState?.device?.id ?? activeDevice?.id,
            deviceName: playbackState?.device?.name ?? activeDevice?.name,
            progressMs: progressMs,
            durationMs: track?.effectiveDurationMs ?? 0,
            isNoActiveDevice: isNoActiveDevice,
            rateLimitCooldownUntil: rateLimitCooldownUntil,
            repeatMode: playbackState?.repeatState,
            upcomingTracks: upcoming,
            updatedAt: now
        )
    }

    public static func unauthenticated(updatedAt: Date = Date()) -> WidgetPlaybackSnapshot {
        WidgetPlaybackSnapshot(
            isAuthenticated: false,
            isPlaying: false,
            isNoActiveDevice: false,
            updatedAt: updatedAt
        )
    }

    public static var placeholder: WidgetPlaybackSnapshot {
        WidgetPlaybackSnapshot(
            isAuthenticated: true,
            trackID: "placeholder",
            trackURI: "spotify:track:placeholder",
            trackName: "Instant Crush",
            artistNames: "Daft Punk, Julian Casablancas",
            albumTitle: "Random Access Memories",
            artworkURLString: nil,
            isPlaying: true,
            isCurrentTrackSaved: true,
            deviceID: "preview-device",
            deviceName: "MacBook Pro",
            progressMs: 112_000,
            durationMs: 337_000,
            isNoActiveDevice: false,
            rateLimitCooldownUntil: nil,
            updatedAt: Date()
        )
    }

    private func clamped(_ value: Int) -> Int {
        if durationMs > 0 {
            return max(0, min(value, durationMs))
        }
        return max(0, value)
    }
}
