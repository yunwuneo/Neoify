import CryptoKit
import Foundation
import Security

public enum PKCEGenerator {
    public static func generateVerifier(byteCount: Int = 64) -> String {
        let clampedBytes = max(32, min(byteCount, 96))
        return base64URLEncoded(randomBytes(count: clampedBytes))
    }

    public static func generateState(byteCount: Int = 24) -> String {
        base64URLEncoded(randomBytes(count: max(16, byteCount)))
    }

    public static func codeChallenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return base64URLEncoded(Data(digest))
    }

    public static func base64URLEncoded(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public static func generateChallenge() -> PKCEChallenge {
        let verifier = generateVerifier()
        let challenge = codeChallenge(for: verifier)
        let state = generateState()
        return PKCEChallenge(codeVerifier: verifier, codeChallenge: challenge, state: state)
    }

    public static func makeAuthorizationRequest(
        clientID: String,
        scopes: [String] = SpotifyOAuthConfiguration.requiredScopes,
        pkce: PKCEChallenge = generateChallenge(),
        showDialog: Bool = false
    ) throws -> AuthorizationRequest {
        let trimmedClientID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedClientID.isEmpty else {
            throw SpotifyError.missingClientID
        }

        var components = URLComponents(
            url: SpotifyOAuthConfiguration.authorizeBaseURL,
            resolvingAgainstBaseURL: false
        )
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "client_id", value: trimmedClientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: SpotifyOAuthConfiguration.redirectURI),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: pkce.codeChallenge),
            URLQueryItem(name: "state", value: pkce.state),
            URLQueryItem(name: "scope", value: scopes.joined(separator: " "))
        ]
        if showDialog {
            queryItems.append(URLQueryItem(name: "show_dialog", value: "true"))
        }
        components?.queryItems = queryItems

        guard let url = components?.url else {
            throw SpotifyError.invalidCallback("Failed to construct Spotify authorization URL.")
        }
        return AuthorizationRequest(url: url, pkce: pkce, clientID: trimmedClientID)
    }

    public static func parseCallbackURL(_ url: URL, expectedState: String) throws -> String {
        guard url.scheme?.lowercased() == SpotifyOAuthConfiguration.callbackScheme,
              url.host?.lowercased() == SpotifyOAuthConfiguration.callbackHost else {
            throw SpotifyError.invalidCallback("Unexpected callback URL: \(url.absoluteString)")
        }

        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw SpotifyError.invalidCallback("Malformed callback URL.")
        }

        let queryMap = Dictionary(
            (components.queryItems ?? []).compactMap { item -> (String, String)? in
                guard let value = item.value else { return nil }
                return (item.name, value)
            },
            uniquingKeysWith: { _, latest in latest }
        )

        if let error = queryMap["error"] {
            throw SpotifyError.oauthDenied(error)
        }

        guard let returnedState = queryMap["state"], returnedState == expectedState else {
            throw SpotifyError.invalidCallback("OAuth state mismatch.")
        }

        guard let code = queryMap["code"], !code.isEmpty else {
            throw SpotifyError.invalidCallback("Authorization code is missing.")
        }

        return code
    }

    private static func randomBytes(count: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        let status = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        if status == errSecSuccess {
            return Data(bytes)
        }
        var generator = SystemRandomNumberGenerator()
        for index in bytes.indices {
            bytes[index] = UInt8.random(in: .min ... .max, using: &generator)
        }
        return Data(bytes)
    }
}
