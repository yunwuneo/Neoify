import Foundation

public protocol LibraryServicing: Sendable {
    func fetchSavedTracks(limit: Int, offset: Int) async throws -> SpotifyPaging<SpotifySavedTrack>
    func checkSaved(uris: [String]) async throws -> [String: Bool]
    func save(uris: [String]) async throws
    func remove(uris: [String]) async throws
}

public final class LibraryService: LibraryServicing, Sendable {
    private static let maxBatchSize = 40
    private let apiClient: any SpotifyAPIClientProtocol

    public init(apiClient: any SpotifyAPIClientProtocol) {
        self.apiClient = apiClient
    }

    public func fetchSavedTracks(
        limit: Int = 50,
        offset: Int = 0
    ) async throws -> SpotifyPaging<SpotifySavedTrack> {
        try await apiClient.request(
            .savedTracks(limit: limit, offset: offset),
            as: SpotifyPaging<SpotifySavedTrack>.self
        )
    }

    public func checkSaved(uris: [String]) async throws -> [String: Bool] {
        let uniqueURIs = Array(NSOrderedSet(array: uris.filter { !$0.isEmpty })) as? [String] ?? []
        guard !uniqueURIs.isEmpty else { return [:] }

        var results: [String: Bool] = [:]
        var index = 0
        while index < uniqueURIs.count {
            let end = min(index + Self.maxBatchSize, uniqueURIs.count)
            let batch = Array(uniqueURIs[index ..< end])
            let flags = try await apiClient.request(.libraryContains(uris: batch), as: [Bool].self)
            for (uri, isSaved) in zip(batch, flags) {
                results[uri] = isSaved
            }
            index = end
        }
        return results
    }

    public func save(uris: [String]) async throws {
        let validURIs = uris.filter { !$0.isEmpty }
        guard !validURIs.isEmpty else { return }
        var index = 0
        while index < validURIs.count {
            let end = min(index + Self.maxBatchSize, validURIs.count)
            let batch = Array(validURIs[index ..< end])
            try await apiClient.send(.saveToLibrary(uris: batch))
            index = end
        }
    }

    public func remove(uris: [String]) async throws {
        let validURIs = uris.filter { !$0.isEmpty }
        guard !validURIs.isEmpty else { return }
        var index = 0
        while index < validURIs.count {
            let end = min(index + Self.maxBatchSize, validURIs.count)
            let batch = Array(validURIs[index ..< end])
            try await apiClient.send(.removeFromLibrary(uris: batch))
            index = end
        }
    }
}
