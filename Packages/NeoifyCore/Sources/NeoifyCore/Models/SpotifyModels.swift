import Foundation

public struct SpotifyImage: Codable, Sendable, Equatable, Hashable {
    public let url: String
    public let width: Int?
    public let height: Int?

    public var imageURL: URL? {
        URL(string: url)
    }

    public init(url: String, width: Int? = nil, height: Int? = nil) {
        self.url = url
        self.width = width
        self.height = height
    }
}

public struct SpotifyUser: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let displayName: String?
    public let product: String?
    public let country: String?
    public let images: [SpotifyImage]?

    public var bestName: String {
        if let displayName, !displayName.isEmpty {
            return displayName
        }
        return id
    }

    public var avatarURL: URL? {
        images?.first?.imageURL
    }

    public init(
        id: String,
        displayName: String? = nil,
        product: String? = nil,
        country: String? = nil,
        images: [SpotifyImage]? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.product = product
        self.country = country
        self.images = images
    }

    enum CodingKeys: String, CodingKey {
        case id
        case displayName = "display_name"
        case product
        case country
        case images
    }
}

public struct SpotifyFollowers: Codable, Sendable, Equatable, Hashable {
    public let href: String?
    public let total: Int?

    public init(href: String? = nil, total: Int? = nil) {
        self.href = href
        self.total = total
    }
}

public struct SpotifyCopyright: Codable, Sendable, Equatable, Hashable {
    public let text: String?
    public let type: String?

    public init(text: String? = nil, type: String? = nil) {
        self.text = text
        self.type = type
    }
}

public enum SpotifyArtistAlbumGroup: String, Codable, Sendable, Equatable, Hashable, CaseIterable {
    case album
    case single
    case appearsOn = "appears_on"
    case compilation

    public var displayTitle: String {
        switch self {
        case .album: return "专辑"
        case .single: return "单曲 / EP"
        case .compilation: return "合辑"
        case .appearsOn: return "参与作品"
        }
    }
}

public struct SpotifyArtist: Codable, Sendable, Equatable, Hashable, Identifiable {
    public let id: String?
    public let name: String
    public let uri: String?
    public let images: [SpotifyImage]?
    public let genres: [String]?
    public let followers: SpotifyFollowers?
    public let popularity: Int?

    public var stableID: String {
        id ?? uri ?? name
    }

    public var resolvedURI: String? {
        if let uri, !uri.isEmpty { return uri }
        if let id, !id.isEmpty { return "spotify:artist:\(id)" }
        return nil
    }

    public var artworkURL: URL? {
        images?.first?.imageURL
    }

    public init(
        id: String? = nil,
        name: String,
        uri: String? = nil,
        images: [SpotifyImage]? = nil,
        genres: [String]? = nil,
        followers: SpotifyFollowers? = nil,
        popularity: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.uri = uri
        self.images = images
        self.genres = genres
        self.followers = followers
        self.popularity = popularity
    }
}

public struct SpotifyAlbum: Codable, Sendable, Equatable, Hashable, Identifiable {
    public let id: String?
    public let name: String
    public let uri: String?
    public let images: [SpotifyImage]?
    public let releaseDate: String?
    public let artists: [SpotifyArtist]?
    public let albumType: String?
    public let totalTracks: Int?
    public let label: String?

    public var stableID: String {
        id ?? uri ?? name
    }

    public var resolvedURI: String? {
        if let uri, !uri.isEmpty { return uri }
        if let id, !id.isEmpty { return "spotify:album:\(id)" }
        return nil
    }

    public var artworkURL: URL? {
        images?.first?.imageURL
    }

    public var artistNames: String {
        if let artists, !artists.isEmpty {
            return artists.map(\.name).joined(separator: ", ")
        }
        return ""
    }

    public var releaseYear: String? {
        guard let releaseDate, releaseDate.count >= 4 else { return nil }
        return String(releaseDate.prefix(4))
    }

    public var localizedAlbumType: String? {
        switch albumType?.lowercased() {
        case "album": return "专辑"
        case "single": return "单曲 / EP"
        case "compilation": return "合辑"
        default: return nil
        }
    }

    public init(
        id: String? = nil,
        name: String,
        uri: String? = nil,
        images: [SpotifyImage]? = nil,
        releaseDate: String? = nil,
        artists: [SpotifyArtist]? = nil,
        albumType: String? = nil,
        totalTracks: Int? = nil,
        label: String? = nil
    ) {
        self.id = id
        self.name = name
        self.uri = uri
        self.images = images
        self.releaseDate = releaseDate
        self.artists = artists
        self.albumType = albumType
        self.totalTracks = totalTracks
        self.label = label
    }

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case uri
        case images
        case releaseDate = "release_date"
        case artists
        case albumType = "album_type"
        case totalTracks = "total_tracks"
        case label
    }
}

public struct SpotifyAlbumDetail: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let uri: String
    public let albumType: String?
    public let totalTracks: Int?
    public let releaseDate: String?
    public let releaseDatePrecision: String?
    public let label: String?
    public let copyrights: [SpotifyCopyright]?
    public let images: [SpotifyImage]?
    public let artists: [SpotifyArtist]?
    public let tracks: SpotifyPaging<SpotifyTrack>?

    public var artworkURL: URL? {
        images?.first?.imageURL
    }

    public var asAlbum: SpotifyAlbum {
        SpotifyAlbum(
            id: id,
            name: name,
            uri: uri,
            images: images,
            releaseDate: releaseDate,
            artists: artists,
            albumType: albumType,
            totalTracks: totalTracks,
            label: label
        )
    }

    public var enrichedTracks: [SpotifyTrack] {
        let summary = asAlbum
        return (tracks?.items ?? []).map { $0.withAlbum(summary) }
    }

    public var totalDurationMs: Int {
        (tracks?.items ?? []).reduce(0) { $0 + $1.effectiveDurationMs }
    }

    public init(
        id: String,
        name: String,
        uri: String,
        albumType: String? = nil,
        totalTracks: Int? = nil,
        releaseDate: String? = nil,
        releaseDatePrecision: String? = nil,
        label: String? = nil,
        copyrights: [SpotifyCopyright]? = nil,
        images: [SpotifyImage]? = nil,
        artists: [SpotifyArtist]? = nil,
        tracks: SpotifyPaging<SpotifyTrack>? = nil
    ) {
        self.id = id
        self.name = name
        self.uri = uri
        self.albumType = albumType
        self.totalTracks = totalTracks
        self.releaseDate = releaseDate
        self.releaseDatePrecision = releaseDatePrecision
        self.label = label
        self.copyrights = copyrights
        self.images = images
        self.artists = artists
        self.tracks = tracks
    }

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case uri
        case albumType = "album_type"
        case totalTracks = "total_tracks"
        case releaseDate = "release_date"
        case releaseDatePrecision = "release_date_precision"
        case label
        case copyrights
        case images
        case artists
        case tracks
    }
}

public struct SpotifyShowSummary: Codable, Sendable, Equatable, Hashable {
    public let id: String?
    public let name: String?
    public let publisher: String?
    public let images: [SpotifyImage]?

    public init(
        id: String? = nil,
        name: String? = nil,
        publisher: String? = nil,
        images: [SpotifyImage]? = nil
    ) {
        self.id = id
        self.name = name
        self.publisher = publisher
        self.images = images
    }
}

public struct SpotifyTrack: Codable, Sendable, Equatable, Hashable, Identifiable {
    public let id: String?
    public let uri: String
    public let name: String
    public let durationMs: Int?
    public let explicit: Bool?
    public let trackNumber: Int?
    public let discNumber: Int?
    public let isLocal: Bool?
    public let type: String?
    public let artists: [SpotifyArtist]?
    public let album: SpotifyAlbum?
    public let show: SpotifyShowSummary?
    public let images: [SpotifyImage]?

    public var stableID: String {
        id ?? uri
    }

    public var effectiveDurationMs: Int {
        max(0, durationMs ?? 0)
    }

    public var artistNames: String {
        if let artists, !artists.isEmpty {
            return artists.map(\.name).joined(separator: ", ")
        }
        if let publisher = show?.publisher, !publisher.isEmpty {
            return publisher
        }
        if let showName = show?.name, !showName.isEmpty {
            return showName
        }
        return "未知艺人"
    }

    public var albumTitle: String {
        album?.name ?? show?.name ?? ""
    }

    public var artworkURL: URL? {
        album?.artworkURL ?? images?.first?.imageURL ?? show?.images?.first?.imageURL
    }

    /// Prefers a medium (~300px) image for WidgetKit to avoid oversized image archiving issues.
    public var widgetArtworkURL: URL? {
        let candidates = album?.images ?? images ?? show?.images ?? []
        if let medium = candidates
            .filter({ ($0.width ?? 0) >= 240 && ($0.width ?? 0) <= 400 })
            .compactMap(\.imageURL)
            .first {
            return medium
        }
        if let smallestAdequate = candidates
            .sorted(by: { ($0.width ?? Int.max) < ($1.width ?? Int.max) })
            .first(where: { ($0.width ?? 0) >= 200 })?.imageURL {
            return smallestAdequate
        }
        return artworkURL
    }

    /// Returns a copy with parent album metadata populated when simplified track payloads omit `album`.
    public func withAlbum(_ parentAlbum: SpotifyAlbum) -> SpotifyTrack {
        guard album == nil else { return self }
        return SpotifyTrack(
            id: id,
            uri: uri,
            name: name,
            durationMs: durationMs,
            explicit: explicit,
            trackNumber: trackNumber,
            discNumber: discNumber,
            isLocal: isLocal,
            type: type,
            artists: artists,
            album: parentAlbum,
            show: show,
            images: images
        )
    }

    public init(
        id: String? = nil,
        uri: String,
        name: String,
        durationMs: Int? = nil,
        explicit: Bool? = nil,
        trackNumber: Int? = nil,
        discNumber: Int? = nil,
        isLocal: Bool? = nil,
        type: String? = "track",
        artists: [SpotifyArtist]? = nil,
        album: SpotifyAlbum? = nil,
        show: SpotifyShowSummary? = nil,
        images: [SpotifyImage]? = nil
    ) {
        self.id = id
        self.uri = uri
        self.name = name
        self.durationMs = durationMs
        self.explicit = explicit
        self.trackNumber = trackNumber
        self.discNumber = discNumber
        self.isLocal = isLocal
        self.type = type
        self.artists = artists
        self.album = album
        self.show = show
        self.images = images
    }

    enum CodingKeys: String, CodingKey {
        case id
        case uri
        case name
        case durationMs = "duration_ms"
        case explicit
        case trackNumber = "track_number"
        case discNumber = "disc_number"
        case isLocal = "is_local"
        case type
        case artists
        case album
        case show
        case images
    }
}

public struct SpotifyPlaylistOwner: Codable, Sendable, Equatable, Hashable {
    public let id: String?
    public let displayName: String?

    public var bestName: String {
        displayName ?? id ?? "Spotify 用户"
    }

    public init(id: String? = nil, displayName: String? = nil) {
        self.id = id
        self.displayName = displayName
    }

    enum CodingKeys: String, CodingKey {
        case id
        case displayName = "display_name"
    }
}

public struct SpotifyPlaylistItemsReference: Codable, Sendable, Equatable, Hashable {
    public let href: String?
    public let total: Int?

    public init(href: String? = nil, total: Int? = nil) {
        self.href = href
        self.total = total
    }
}

public struct SpotifyPlaylist: Codable, Sendable, Equatable, Hashable, Identifiable {
    public let id: String
    public let uri: String
    public let name: String
    public let description: String?
    public let images: [SpotifyImage]?
    public let owner: SpotifyPlaylistOwner?
    public let isPublic: Bool?
    public let collaborative: Bool?
    public let snapshotID: String?
    public let itemsRef: SpotifyPlaylistItemsReference?

    public var artworkURL: URL? {
        images?.first?.imageURL
    }

    public var knownItemCount: Int? {
        itemsRef?.total
    }

    public var itemCount: Int {
        itemsRef?.total ?? 0
    }

    public func canEdit(userID: String?) -> Bool {
        if collaborative == true {
            return true
        }
        guard let userID, !userID.isEmpty else { return false }
        return owner?.id == userID
    }

    public func updating(itemCountDelta: Int, snapshotID newSnapshotID: String? = nil) -> SpotifyPlaylist {
        let updatedTotal = max(0, itemCount + itemCountDelta)
        let updatedRef = SpotifyPlaylistItemsReference(href: itemsRef?.href, total: updatedTotal)
        return SpotifyPlaylist(
            id: id,
            uri: uri,
            name: name,
            description: description,
            images: images,
            owner: owner,
            isPublic: isPublic,
            collaborative: collaborative,
            snapshotID: newSnapshotID ?? snapshotID,
            itemsRef: updatedRef
        )
    }

    public init(
        id: String,
        uri: String,
        name: String,
        description: String? = nil,
        images: [SpotifyImage]? = nil,
        owner: SpotifyPlaylistOwner? = nil,
        isPublic: Bool? = nil,
        collaborative: Bool? = nil,
        snapshotID: String? = nil,
        itemsRef: SpotifyPlaylistItemsReference? = nil
    ) {
        self.id = id
        self.uri = uri
        self.name = name
        self.description = description
        self.images = images
        self.owner = owner
        self.isPublic = isPublic
        self.collaborative = collaborative
        self.snapshotID = snapshotID
        self.itemsRef = itemsRef
    }

    enum CodingKeys: String, CodingKey {
        case id
        case uri
        case name
        case description
        case images
        case owner
        case isPublic = "public"
        case collaborative
        case snapshotID = "snapshot_id"
        case items
        case tracks
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        uri = try container.decode(String.self, forKey: .uri)
        name = try container.decode(String.self, forKey: .name)
        description = try container.decodeIfPresent(String.self, forKey: .description)
        images = try container.decodeIfPresent([SpotifyImage].self, forKey: .images)
        owner = try container.decodeIfPresent(SpotifyPlaylistOwner.self, forKey: .owner)
        isPublic = try container.decodeIfPresent(Bool.self, forKey: .isPublic)
        collaborative = try container.decodeIfPresent(Bool.self, forKey: .collaborative)
        snapshotID = try container.decodeIfPresent(String.self, forKey: .snapshotID)
        // 2026 Spotify Web API uses `items`; fall back to legacy `tracks` if still returned.
        if let items = try container.decodeIfPresent(SpotifyPlaylistItemsReference.self, forKey: .items) {
            itemsRef = items
        } else {
            itemsRef = try container.decodeIfPresent(SpotifyPlaylistItemsReference.self, forKey: .tracks)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(uri, forKey: .uri)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(description, forKey: .description)
        try container.encodeIfPresent(images, forKey: .images)
        try container.encodeIfPresent(owner, forKey: .owner)
        try container.encodeIfPresent(isPublic, forKey: .isPublic)
        try container.encodeIfPresent(collaborative, forKey: .collaborative)
        try container.encodeIfPresent(snapshotID, forKey: .snapshotID)
        try container.encodeIfPresent(itemsRef, forKey: .items)
    }
}

public struct SpotifyPlaylistItem: Codable, Sendable, Equatable, Hashable, Identifiable {
    public let addedAt: String?
    public let isLocal: Bool?
    public let item: SpotifyTrack?

    public var id: String {
        let trackID = item?.stableID ?? "unavailable"
        return "\(trackID)_\(addedAt ?? "0")"
    }

    public init(addedAt: String? = nil, isLocal: Bool? = nil, item: SpotifyTrack?) {
        self.addedAt = addedAt
        self.isLocal = isLocal
        self.item = item
    }

    enum CodingKeys: String, CodingKey {
        case addedAt = "added_at"
        case isLocal = "is_local"
        case item
        case track
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        addedAt = try container.decodeIfPresent(String.self, forKey: .addedAt)
        isLocal = try container.decodeIfPresent(Bool.self, forKey: .isLocal)
        // 2026 `/v1/playlists/{id}/items` returns `item`; fall back to `track` for compatibility.
        // Tolerate unavailable/removed/unsupported items whose payload is null or incomplete.
        if let decodedItem = try? container.decodeIfPresent(SpotifyTrack.self, forKey: .item) {
            item = decodedItem
        } else if let decodedTrack = try? container.decodeIfPresent(SpotifyTrack.self, forKey: .track) {
            item = decodedTrack
        } else {
            item = nil
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(addedAt, forKey: .addedAt)
        try container.encodeIfPresent(isLocal, forKey: .isLocal)
        try container.encodeIfPresent(item, forKey: .item)
    }
}

public struct SpotifySavedTrack: Codable, Sendable, Equatable, Hashable, Identifiable {
    public let addedAt: String?
    public let track: SpotifyTrack

    public var id: String {
        "\(track.stableID)_\(addedAt ?? "0")"
    }

    public init(addedAt: String? = nil, track: SpotifyTrack) {
        self.addedAt = addedAt
        self.track = track
    }

    enum CodingKeys: String, CodingKey {
        case addedAt = "added_at"
        case track
        case item
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        addedAt = try container.decodeIfPresent(String.self, forKey: .addedAt)
        if let decodedTrack = try container.decodeIfPresent(SpotifyTrack.self, forKey: .track) {
            track = decodedTrack
        } else {
            track = try container.decode(SpotifyTrack.self, forKey: .item)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(addedAt, forKey: .addedAt)
        try container.encode(track, forKey: .track)
    }
}

public struct SpotifyPaging<Item: Codable & Sendable & Equatable>: Codable, Sendable, Equatable {
    public let href: String?
    public let items: [Item]
    public let limit: Int?
    public let next: String?
    public let offset: Int?
    public let previous: String?
    public let total: Int?

    public var hasMore: Bool {
        if let next, !next.isEmpty {
            return true
        }
        guard let total else { return false }
        let currentOffset = offset ?? 0
        return (currentOffset + items.count) < total
    }

    public init(
        href: String? = nil,
        items: [Item],
        limit: Int? = nil,
        next: String? = nil,
        offset: Int? = nil,
        previous: String? = nil,
        total: Int? = nil
    ) {
        self.href = href
        self.items = items
        self.limit = limit
        self.next = next
        self.offset = offset
        self.previous = previous
        self.total = total
    }

    enum CodingKeys: String, CodingKey {
        case href
        case items
        case limit
        case next
        case offset
        case previous
        case total
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        href = try container.decodeIfPresent(String.self, forKey: .href)
        let rawItems = try container.decodeIfPresent([Item?].self, forKey: .items) ?? []
        items = rawItems.compactMap { $0 }
        limit = try container.decodeIfPresent(Int.self, forKey: .limit)
        next = try container.decodeIfPresent(String.self, forKey: .next)
        offset = try container.decodeIfPresent(Int.self, forKey: .offset)
        previous = try container.decodeIfPresent(String.self, forKey: .previous)
        total = try container.decodeIfPresent(Int.self, forKey: .total)
    }
}

public enum RepeatMode: String, Codable, Sendable, Equatable, CaseIterable {
    case off
    case context
    case track

    public var nextMode: RepeatMode {
        switch self {
        case .off: return .context
        case .context: return .track
        case .track: return .off
        }
    }
}

public struct PlaybackDevice: Codable, Sendable, Equatable, Hashable, Identifiable {
    public let id: String?
    public let isActive: Bool
    public let isPrivateSession: Bool?
    public let isRestricted: Bool?
    public let name: String
    public let type: String
    public var volumePercent: Int?
    public let supportsVolume: Bool?

    public var stableID: String {
        id ?? name
    }

    public var canAdjustVolume: Bool {
        if let supportsVolume {
            return supportsVolume
        }
        return volumePercent != nil && !(isRestricted ?? false)
    }

    public init(
        id: String?,
        isActive: Bool,
        isPrivateSession: Bool? = nil,
        isRestricted: Bool? = nil,
        name: String,
        type: String,
        volumePercent: Int? = nil,
        supportsVolume: Bool? = nil
    ) {
        self.id = id
        self.isActive = isActive
        self.isPrivateSession = isPrivateSession
        self.isRestricted = isRestricted
        self.name = name
        self.type = type
        self.volumePercent = volumePercent
        self.supportsVolume = supportsVolume
    }

    enum CodingKeys: String, CodingKey {
        case id
        case isActive = "is_active"
        case isPrivateSession = "is_private_session"
        case isRestricted = "is_restricted"
        case name
        case type
        case volumePercent = "volume_percent"
        case supportsVolume = "supports_volume"
    }
}

public struct PlaybackDevicesResponse: Codable, Sendable, Equatable {
    public let devices: [PlaybackDevice]

    public init(devices: [PlaybackDevice]) {
        self.devices = devices
    }
}

public struct PlaybackContext: Codable, Sendable, Equatable {
    public let type: String?
    public let uri: String?
    public let href: String?

    public init(type: String? = nil, uri: String? = nil, href: String? = nil) {
        self.type = type
        self.uri = uri
        self.href = href
    }
}

public struct PlaybackState: Codable, Sendable, Equatable {
    public var device: PlaybackDevice?
    public var repeatState: RepeatMode?
    public var shuffleState: Bool?
    public var context: PlaybackContext?
    public var timestamp: Int64?
    public var progressMs: Int?
    public var isPlaying: Bool
    public var item: SpotifyTrack?
    public var currentlyPlayingType: String?

    public init(
        device: PlaybackDevice? = nil,
        repeatState: RepeatMode? = .off,
        shuffleState: Bool? = false,
        context: PlaybackContext? = nil,
        timestamp: Int64? = nil,
        progressMs: Int? = 0,
        isPlaying: Bool,
        item: SpotifyTrack? = nil,
        currentlyPlayingType: String? = "track"
    ) {
        self.device = device
        self.repeatState = repeatState
        self.shuffleState = shuffleState
        self.context = context
        self.timestamp = timestamp
        self.progressMs = progressMs
        self.isPlaying = isPlaying
        self.item = item
        self.currentlyPlayingType = currentlyPlayingType
    }

    enum CodingKeys: String, CodingKey {
        case device
        case repeatState = "repeat_state"
        case shuffleState = "shuffle_state"
        case context
        case timestamp
        case progressMs = "progress_ms"
        case isPlaying = "is_playing"
        case item
        case currentlyPlayingType = "currently_playing_type"
    }
}

public struct PlaybackQueue: Codable, Sendable, Equatable {
    public let currentlyPlaying: SpotifyTrack?
    public let queue: [SpotifyTrack]

    public init(currentlyPlaying: SpotifyTrack? = nil, queue: [SpotifyTrack]) {
        self.currentlyPlaying = currentlyPlaying
        self.queue = queue
    }

    enum CodingKeys: String, CodingKey {
        case currentlyPlaying = "currently_playing"
        case queue
    }
}

public struct SpotifyRecentlyPlayedCursors: Codable, Sendable, Equatable {
    public let after: String?
    public let before: String?

    public init(after: String? = nil, before: String? = nil) {
        self.after = after
        self.before = before
    }
}

public struct SpotifyPlayHistoryItem: Codable, Sendable, Equatable, Identifiable {
    public let track: SpotifyTrack
    public let playedAt: String
    public let context: PlaybackContext?

    public var id: String {
        "\(track.uri)#\(playedAt)"
    }

    public init(track: SpotifyTrack, playedAt: String, context: PlaybackContext? = nil) {
        self.track = track
        self.playedAt = playedAt
        self.context = context
    }

    enum CodingKeys: String, CodingKey {
        case track
        case playedAt = "played_at"
        case context
    }
}

public struct SpotifyRecentlyPlayedResponse: Codable, Sendable, Equatable {
    public let items: [SpotifyPlayHistoryItem]
    public let next: String?
    public let cursors: SpotifyRecentlyPlayedCursors?
    public let limit: Int?
    public let href: String?

    public init(
        items: [SpotifyPlayHistoryItem],
        next: String? = nil,
        cursors: SpotifyRecentlyPlayedCursors? = nil,
        limit: Int? = nil,
        href: String? = nil
    ) {
        self.items = items
        self.next = next
        self.cursors = cursors
        self.limit = limit
        self.href = href
    }

    enum CodingKeys: String, CodingKey {
        case items
        case next
        case cursors
        case limit
        case href
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawItems = try container.decodeIfPresent([SpotifyPlayHistoryItem?].self, forKey: .items) ?? []
        items = rawItems.compactMap { $0 }
        next = try container.decodeIfPresent(String.self, forKey: .next)
        cursors = try container.decodeIfPresent(SpotifyRecentlyPlayedCursors.self, forKey: .cursors)
        limit = try container.decodeIfPresent(Int.self, forKey: .limit)
        href = try container.decodeIfPresent(String.self, forKey: .href)
    }
}

public enum SpotifySearchType: String, Codable, Sendable, Equatable, CaseIterable {
    case track
    case album
    case artist
    case playlist
}

public struct PlaylistSnapshotResponse: Codable, Sendable, Equatable {
    public let snapshotID: String?

    public init(snapshotID: String? = nil) {
        self.snapshotID = snapshotID
    }

    enum CodingKeys: String, CodingKey {
        case snapshotID = "snapshot_id"
    }
}

public struct SpotifySearchResponse: Codable, Sendable, Equatable {
    public let tracks: [SpotifyTrack]
    public let albums: [SpotifyAlbum]
    public let artists: [SpotifyArtist]
    public let playlists: [SpotifyPlaylist]

    public var isEmpty: Bool {
        tracks.isEmpty && albums.isEmpty && artists.isEmpty && playlists.isEmpty
    }

    public init(
        tracks: [SpotifyTrack] = [],
        albums: [SpotifyAlbum] = [],
        artists: [SpotifyArtist] = [],
        playlists: [SpotifyPlaylist] = []
    ) {
        self.tracks = tracks
        self.albums = albums
        self.artists = artists
        self.playlists = playlists
    }

    private struct CompactPaging<Item: Codable & Sendable>: Codable, Sendable {
        let items: [Item?]
    }

    enum CodingKeys: String, CodingKey {
        case tracks
        case albums
        case artists
        case playlists
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        tracks = try container.decodeIfPresent(CompactPaging<SpotifyTrack>.self, forKey: .tracks)?
            .items.compactMap { $0 } ?? []
        albums = try container.decodeIfPresent(CompactPaging<SpotifyAlbum>.self, forKey: .albums)?
            .items.compactMap { $0 } ?? []
        artists = try container.decodeIfPresent(CompactPaging<SpotifyArtist>.self, forKey: .artists)?
            .items.compactMap { $0 } ?? []
        playlists = try container.decodeIfPresent(CompactPaging<SpotifyPlaylist>.self, forKey: .playlists)?
            .items.compactMap { $0 } ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(CompactPaging(items: tracks.map(Optional.some)), forKey: .tracks)
        try container.encode(CompactPaging(items: albums.map(Optional.some)), forKey: .albums)
        try container.encode(CompactPaging(items: artists.map(Optional.some)), forKey: .artists)
        try container.encode(CompactPaging(items: playlists.map(Optional.some)), forKey: .playlists)
    }
}
