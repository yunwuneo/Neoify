import AuthenticationServices
import CryptoKit
import NeoifyCore
import Security
import SwiftUI
#if os(iOS)
import UIKit
#endif

struct BackendAuthSheetView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case login = "登录"
        case register = "注册"

        var id: String { rawValue }
    }

    let backendSession: BackendSessionStore
    let onAuthenticated: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var mode: Mode = .login
    @State private var email = ""
    @State private var password = ""
    @State private var displayName = ""
    @State private var currentAppleNonce: String?
    @State private var localValidationError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("操作模式", selection: $mode) {
                        ForEach(Mode.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: mode) { _, _ in
                        localValidationError = nil
                        backendSession.clearError()
                    }
                }

                Section {
                    TextField("邮箱地址", text: $email)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        #endif
                        .textContentType(.emailAddress)

                    SecureField(mode == .register ? "密码（至少 8 位）" : "密码", text: $password)
                        .textContentType(mode == .register ? .newPassword : .password)

                    if mode == .register {
                        TextField("昵称（可选）", text: $displayName)
                            .textContentType(.name)
                    }
                } header: {
                    Text("邮箱账号")
                } footer: {
                    if let serverURL = backendSession.serverStatus.baseURL?.absoluteString {
                        Text("目标后端：\(serverURL)")
                    }
                }

                if let errorText = localValidationError ?? backendSession.errorMessage {
                    Section {
                        Label(errorText, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    Button {
                        Task { await submitEmailForm() }
                    } label: {
                        HStack {
                            Spacer()
                            if backendSession.isBusy {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Text(mode == .login ? "登录 Neoify 账号" : "创建 Neoify 账号")
                                    .fontWeight(.semibold)
                            }
                            Spacer()
                        }
                    }
                    .disabled(backendSession.isBusy || !isFormValid)
                }

                Section {
                    SignInWithAppleButton(.continue) { request in
                        localValidationError = nil
                        backendSession.clearError()
                        let rawNonce = Self.generateRandomNonce()
                        currentAppleNonce = rawNonce
                        request.requestedScopes = [.fullName, .email]
                        request.nonce = Self.sha256Hex(rawNonce)
                    } onCompletion: { result in
                        Task { await handleAppleResult(result) }
                    }
                    .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                    .frame(height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .disabled(backendSession.isBusy)
                } header: {
                    Text("或使用 Apple 账号")
                } footer: {
                    Text("Sign in with Apple 由后端校验 Apple 官方 JWKS 身份令牌；需要后端配置 APPLE_ALLOWED_AUDIENCES 并使用付费 Apple 开发者账号签名。")
                }
            }
            .formStyle(.grouped)
            .navigationTitle(mode == .login ? "登录 Neoify 后端" : "注册 Neoify 账号")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        dismiss()
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 480)
        #endif
    }

    private var isFormValid: Bool {
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedEmail.contains("@"), trimmedEmail.contains(".") else { return false }
        if mode == .register {
            return password.count >= 8
        }
        return !password.isEmpty
    }

    private func submitEmailForm() async {
        localValidationError = nil
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let deviceName = Self.currentDeviceName()

        let succeeded: Bool
        switch mode {
        case .login:
            succeeded = await backendSession.login(
                email: trimmedEmail,
                password: password,
                deviceName: deviceName
            )
        case .register:
            let trimmedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
            succeeded = await backendSession.register(
                email: trimmedEmail,
                password: password,
                displayName: trimmedName.isEmpty ? nil : trimmedName,
                deviceName: deviceName
            )
        }

        if succeeded {
            HapticFeedbackManager.success()
            onAuthenticated(mode == .login ? "已登录 Neoify 后端账号" : "已注册并登录 Neoify 后端账号")
            dismiss()
        } else {
            HapticFeedbackManager.error()
        }
    }

    private func handleAppleResult(_ result: Result<ASAuthorization, any Error>) async {
        switch result {
        case .failure(let error):
            if let authError = error as? ASAuthorizationError, authError.code == .canceled {
                return
            }
            localValidationError = "Apple 授权失败：\(error.localizedDescription)"
            HapticFeedbackManager.error()

        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let identityToken = String(data: tokenData, encoding: .utf8),
                  !identityToken.isEmpty else {
                localValidationError = "未能读取 Apple 身份令牌（identityToken）。"
                HapticFeedbackManager.error()
                return
            }

            let formattedName: String? = {
                guard let components = credential.fullName else { return nil }
                let formatter = PersonNameComponentsFormatter()
                let value = formatter.string(from: components).trimmingCharacters(in: .whitespacesAndNewlines)
                return value.isEmpty ? nil : value
            }()

            let succeeded = await backendSession.signInWithApple(
                identityToken: identityToken,
                nonce: currentAppleNonce,
                displayName: formattedName,
                deviceName: Self.currentDeviceName()
            )
            currentAppleNonce = nil

            if succeeded {
                HapticFeedbackManager.success()
                onAuthenticated("已通过 Apple 登录 Neoify 后端")
                dismiss()
            } else {
                HapticFeedbackManager.error()
            }
        }
    }

    private static func currentDeviceName() -> String {
        #if os(iOS)
        return UIDevice.current.name
        #elseif os(macOS)
        return Host.current().localizedName ?? "Mac"
        #else
        return "Neoify"
        #endif
    }

    private static func generateRandomNonce(length: Int = 32) -> String {
        precondition(length > 0)
        var bytes = [UInt8](repeating: 0, count: length)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status == errSecSuccess {
            return Data(bytes).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
        }
        return UUID().uuidString.replacingOccurrences(of: "-", with: "")
    }

    private static func sha256Hex(_ input: String) -> String {
        let digest = SHA256.hash(data: Data(input.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
