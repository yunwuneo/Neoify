import Foundation

public protocol UserServicing: Sendable {
    func fetchCurrentUser() async throws -> SpotifyUser
}

public final class UserService: UserServicing, Sendable {
    private let apiClient: any SpotifyAPIClientProtocol

    public init(apiClient: any SpotifyAPIClientProtocol) {
        self.apiClient = apiClient
    }

    public func fetchCurrentUser() async throws -> SpotifyUser {
        try await apiClient.request(.currentUser, as: SpotifyUser.self)
    }
}
