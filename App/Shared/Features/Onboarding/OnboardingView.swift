import NeoifyCore
import SwiftUI

struct OnboardingView: View {
    let session: AppSessionStore
    let authPresenter: WebAuthSessionPresenter

    @State private var clientIDInput = ""
    @State private var didCopyRedirectURI = false
    @State private var showClientIDEditor = false

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                headerSection

                if !session.clientIDStatus.isConfigured || showClientIDEditor {
                    clientIDConfigurationCard
                } else {
                    readyToSignInCard
                }

                if let errorMessage = session.errorMessage {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(errorMessage)
                            .font(.callout)
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(14)
                    .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                developerGuideCard
            }
            .padding(24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .onAppear {
            if clientIDInput.isEmpty, let existing = session.clientIDStatus.keychainOverrideValue {
                clientIDInput = existing
            }
        }
    }

    private var headerSection: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(.green.gradient)
                    .frame(width: 72, height: 72)
                Image(systemName: "waveform.circle.fill")
                    .font(.system(size: 38, weight: .semibold))
                    .foregroundStyle(.white)
            }

            Text("Neoify")
                .font(.largeTitle.bold())

            Text("轻量原生 Spotify Connect 远程控制器")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 12)
    }

    private var clientIDConfigurationCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("配置 Spotify Client ID", systemImage: "key.fill")
                .font(.headline)

            Text("Neoify 采用纯客户端直连 Spotify Web API（PKCE 无密钥授权），你的 Client ID 将安全保存在系统 Keychain 中。")
                .font(.footnote)
                .foregroundStyle(.secondary)

            TextField("输入你的 Spotify Developer Client ID", text: $clientIDInput)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif

            HStack(spacing: 12) {
                Button {
                    Task {
                        await session.saveClientIDOverride(clientIDInput)
                        if session.clientIDStatus.isConfigured {
                            showClientIDEditor = false
                        }
                    }
                } label: {
                    Text("保存并继续")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .disabled(clientIDInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                if showClientIDEditor && session.clientIDStatus.isConfigured {
                    Button("取消") {
                        showClientIDEditor = false
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .padding(18)
        .neoifyGlassCard()
    }

    private var readyToSignInCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("已就绪，连接你的 Spotify", systemImage: "checkmark.seal.fill")
                    .font(.headline)
                    .foregroundStyle(.green)
                Spacer()
                Button("修改 Client ID") {
                    clientIDInput = session.clientIDStatus.keychainOverrideValue ?? ""
                    showClientIDEditor = true
                }
                .font(.caption)
                .buttonStyle(.borderless)
            }

            HStack(spacing: 8) {
                Text("当前来源：")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(sourceDescription)
                    .font(.caption.weight(.medium))
            }

            Button {
                Task { await startOAuthFlow() }
            } label: {
                HStack(spacing: 8) {
                    if session.isAuthenticating {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "person.badge.key.fill")
                    }
                    Text(session.isAuthenticating ? "正在等待 Spotify 授权…" : "使用 Spotify 账号登录")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(.green)
            .disabled(session.isAuthenticating)
        }
        .padding(18)
        .neoifyGlassCard()
    }

    private var developerGuideCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Spotify Developer Dashboard 配置要点")
                .font(.subheadline.weight(.semibold))

            VStack(alignment: .leading, spacing: 8) {
                Text("1. 前往 developer.spotify.com/dashboard 创建应用并勾选 Web API。")
                Text("2. 在 Redirect URIs 中精确添加以下回调地址（勿加末尾斜杠）：")
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            HStack {
                Text(SpotifyOAuthConfiguration.redirectURI)
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                Spacer()
                Button {
                    ClipboardHelper.copy(SpotifyOAuthConfiguration.redirectURI)
                    didCopyRedirectURI = true
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        didCopyRedirectURI = false
                    }
                } label: {
                    Label(didCopyRedirectURI ? "已复制" : "复制", systemImage: didCopyRedirectURI ? "checkmark" : "doc.on.doc")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(10)
            .background(.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            Text("3. Development Mode 下请确保当前账号拥有 Spotify Premium，并已加入应用 User Management 白名单。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .neoifyGlassCard()
    }

    private var sourceDescription: String {
        switch session.clientIDStatus.source {
        case .keychainOverride:
            return "个人配置（Keychain 覆盖）"
        case .buildDefault:
            return "本地构建默认配置（Secrets.xcconfig）"
        case .unconfigured:
            return "未配置"
        }
    }

    private func startOAuthFlow() async {
        do {
            let request = try await session.prepareAuthorizationRequest()
            let callbackURL = try await authPresenter.startAuthorization(url: request.url)
            await session.handleAuthorizationCallback(callbackURL)
        } catch {
            session.cancelPendingAuthorization(message: error.localizedDescription)
        }
    }
}
