import AuthenticationServices
import Foundation
import NeoifyCore
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

@MainActor
final class WebAuthSessionPresenter: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var activeSession: ASWebAuthenticationSession?

    func startAuthorization(
        url: URL,
        callbackScheme: String = SpotifyOAuthConfiguration.callbackScheme
    ) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let session = Self.makeSession(url: url, callbackScheme: callbackScheme) { [weak self] callbackURL, error in
                // ASWebAuthenticationSession invokes completionHandler on a background XPC queue on macOS.
                // Keeping makeSession nonisolated + @Sendable avoids Swift 6 inserting a main-queue assertion here.
                let result: Result<URL, Error>
                if let callbackURL {
                    result = .success(callbackURL)
                } else if let authError = error as? ASWebAuthenticationSessionError,
                          authError.code == .canceledLogin {
                    result = .failure(SpotifyError.oauthDenied("用户已取消登录"))
                } else if let error {
                    result = .failure(SpotifyError.transportError(error.localizedDescription))
                } else {
                    result = .failure(SpotifyError.invalidCallback("未收到 Spotify 授权回调。"))
                }

                Task { @MainActor in
                    self?.activeSession = nil
                    continuation.resume(with: result)
                }
            }

            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.activeSession = session

            if !session.start() {
                self.activeSession = nil
                continuation.resume(throwing: SpotifyError.transportError("无法启动系统授权浏览器会话。"))
            }
        }
    }

    private nonisolated static func makeSession(
        url: URL,
        callbackScheme: String,
        completion: @escaping @Sendable (URL?, (any Error)?) -> Void
    ) -> ASWebAuthenticationSession {
        ASWebAuthenticationSession(
            url: url,
            callbackURLScheme: callbackScheme,
            completionHandler: completion
        )
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        #if os(iOS)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let keyWindow = scenes.flatMap(\.windows).first(where: \.isKeyWindow) {
            return keyWindow
        }
        if let firstScene = scenes.first {
            return UIWindow(windowScene: firstScene)
        }
        return ASPresentationAnchor()
        #elseif os(macOS)
        if let window = NSApplication.shared.keyWindow
            ?? NSApplication.shared.mainWindow
            ?? NSApplication.shared.windows.first(where: { $0.isVisible && $0.canBecomeKey })
            ?? NSApplication.shared.windows.first {
            return window
        }
        return NSWindow()
        #endif
    }
}
