import NeoifyCore
import SwiftUI

struct OnboardingView: View {
    let session: AppSessionStore
    let authPresenter: WebAuthSessionPresenter

    @State private var clientIDInput = ""
    @State private var didCopyRedirectURI = false
    @State private var showClientIDEditor = false

    var body: some View {
        ZStack {
            AmbientArtworkBackground(
                palette: .defaultSpotify,
                isPlaying: true,
                intensity: .onboarding
            )
            .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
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
                        .neoifyGlassCard(cornerRadius: 16, tint: .orange.opacity(0.18))
                    }

                    developerGuideCard
                }
                .padding(24)
                .frame(maxWidth: 500)
                .frame(maxWidth: .infinity)
            }
        }
        .onAppear {
            if clientIDInput.isEmpty, let existing = session.clientIDStatus.keychainOverrideValue {
                clientIDInput = existing
            }
        }
    }

    private var headerSection: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(.green.opacity(0.20))
                    .frame(width: 96, height: 96)
                    .blur(radius: 16)

                ZStack {
                    Circle()
                        .fill(.green.gradient)
                        .frame(width: 76, height: 76)
                        .shadow(color: .green.opacity(0.38), radius: 18, y: 8)
                    Image(systemName: "waveform")
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(.white)
                }
                .overlay(
                    Circle()
                        .strokeBorder(.white.opacity(0.32), lineWidth: 1)
                )
            }

            VStack(spacing: 6) {
                Text("Neoify")
                    .font(.system(size: 34, weight: .bold, design: .default))

                Text("原生极简 Spotify Connect 远程控制端")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.top, 20)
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
                    HapticFeedbackManager.selection()
                    Task {
                        await session.saveClientIDOverride(clientIDInput)
                        if session.clientIDStatus.isConfigured {
                            showClientIDEditor = false
                        }
                    }
                } label: {
                    Text("保存并继续")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(NeoifyPressScaleButtonStyle())
                .neoifyGlassPill(tint: .green.opacity(0.34), interactive: true)
                .disabled(clientIDInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                if showClientIDEditor && session.clientIDStatus.isConfigured {
                    Button {
                        showClientIDEditor = false
                    } label: {
                        Text("取消")
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(NeoifyPressScaleButtonStyle())
                    .neoifyGlassPill(interactive: true)
                }
            }
        }
        .padding(20)
        .neoifyGlassCard(cornerRadius: 22)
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
                .font(.caption.weight(.medium))
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                Text("当前来源：")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(sourceDescription)
                    .font(.caption.weight(.medium))
            }

            Button {
                HapticFeedbackManager.playPause(willPlay: true)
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
                        .font(.subheadline.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }
            .buttonStyle(NeoifyPressScaleButtonStyle())
            .neoifyGlassPill(tint: .green.opacity(0.36), interactive: true)
            .disabled(session.isAuthenticating)
        }
        .padding(20)
        .neoifyGlassCard(cornerRadius: 22)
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
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                }
                .buttonStyle(NeoifyPressScaleButtonStyle())
                .neoifyGlassPill(interactive: true)
            }
            .padding(10)
            .background(.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            Text("3. Development Mode 下请确保当前账号拥有 Spotify Premium，并已加入应用 User Management 白名单。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .neoifyGlassCard(cornerRadius: 22)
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
