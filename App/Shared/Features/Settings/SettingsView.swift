import NeoifyCore
import SwiftUI

struct SettingsView: View {
    let session: AppSessionStore

    @AppStorage(NeoifyPreferencesKey.dynamicAmbientEnabled) private var dynamicAmbientEnabled = true
    @AppStorage(NeoifyPreferencesKey.hapticsEnabled) private var hapticsEnabled = true
    @AppStorage(NeoifyPreferencesKey.showRemainingTime) private var showRemainingTime = true
    @AppStorage(NeoifyPreferencesKey.desktopSplitStageEnabled) private var desktopSplitStageEnabled = true
    #if os(macOS)
    @Environment(\.macCommandRouter) private var commandRouter
    #endif

    @State private var clientIDDraft = ""
    @State private var didCopyRedirectURI = false
    @State private var showSignOutConfirmation = false

    private var playerStore: PlayerStore { session.playerStore }

    var body: some View {
        Form {
            accountSection
            appearanceAndInteractionSection
            clientIDSection
            diagnosticsSection
        }
        .formStyle(.grouped)
        .navigationTitle("设置")
        .onAppear {
            clientIDDraft = session.clientIDStatus.keychainOverrideValue ?? ""
        }
        .confirmationDialog(
            "确定退出当前 Spotify 账号？",
            isPresented: $showSignOutConfirmation,
            titleVisibility: .visible
        ) {
            Button("退出登录", role: .destructive) {
                HapticFeedbackManager.warning()
                Task { await session.signOut() }
            }
            Button("取消", role: .cancel) {}
        }
    }

    private var appearanceAndInteractionSection: some View {
        Section {
            Toggle(isOn: $dynamicAmbientEnabled) {
                Label("封面动态取色与氛围背景", systemImage: "paintpalette.fill")
            }

            Toggle(isOn: $showRemainingTime) {
                Label("进度条右侧显示剩余时长", systemImage: "clock.arrow.circlepath")
            }

            #if os(macOS)
            Toggle(isOn: $desktopSplitStageEnabled) {
                Label("播放页分栏展示歌词与队列", systemImage: "sidebar.right")
            }
            #endif

            #if os(iOS)
            Toggle(isOn: $hapticsEnabled) {
                Label("触觉反馈", systemImage: "iphone.radiowaves.left.and.right")
            }
            #endif

            #if os(macOS)
            Button {
                commandRouter?.toggleShortcutsSheet()
            } label: {
                HStack {
                    Label("键盘快捷键速查表", systemImage: "command")
                    Spacer()
                    Text("⌘/")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
            #endif
        } header: {
            Text("外观与交互")
        } footer: {
            #if os(iOS)
            Text("动态氛围背景会从当前曲目、专辑或歌单封面实时提取主色调并自适应深浅模式，同时遵循系统「减弱动态效果」无障碍设置。在播放页左右滑动封面可切歌，双击封面可快速收藏。")
            #else
            Text("动态氛围背景会从封面实时提取主色调并自适应深浅模式；按 Space（非文本输入时）或 ⌘P 随时控制播放，按 ⌘/ 查看完整快捷键列表。")
            #endif
        }
    }

    private var accountSection: some View {
        Section("Spotify 账号") {
            if let user = session.currentUser {
                HStack(spacing: 14) {
                    ArtworkView(url: user.avatarURL, cornerRadius: 24, placeholderSymbol: "person.fill")
                        .frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(user.bestName)
                            .font(.headline)
                        HStack(spacing: 6) {
                            if let product = user.product, !product.isEmpty {
                                Text(product.capitalized)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.green)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(.green.opacity(0.14), in: Capsule())
                            }
                            if let country = user.country, !country.isEmpty {
                                Text(country)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .padding(.vertical, 4)

                Button(role: .destructive) {
                    showSignOutConfirmation = true
                } label: {
                    Label("退出 Spotify 登录", systemImage: "rectangle.portrait.and.arrow.right")
                }
            } else {
                Text("当前未登录")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var clientIDSection: some View {
        Section {
            LabeledContent("当前生效来源") {
                Text(sourceLabel)
                    .foregroundStyle(.secondary)
            }

            if let activeID = session.clientIDStatus.clientID {
                LabeledContent("当前 Client ID") {
                    Text(maskedClientID(activeID))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                TextField("填写个人 Keychain Client ID 覆盖", text: $clientIDDraft)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif

                HStack(spacing: 10) {
                    Button("保存并重新授权") {
                        Task { await session.saveClientIDOverride(clientIDDraft) }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                    .disabled(clientIDDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if session.clientIDStatus.source == .keychainOverride {
                        Button("清除覆盖") {
                            Task {
                                await session.clearClientIDOverride()
                                clientIDDraft = ""
                            }
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            .padding(.vertical, 4)

            HStack {
                Text("Redirect URI")
                Spacer()
                Text(SpotifyOAuthConfiguration.redirectURI)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                Button {
                    ClipboardHelper.copy(SpotifyOAuthConfiguration.redirectURI)
                    didCopyRedirectURI = true
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        didCopyRedirectURI = false
                    }
                } label: {
                    Image(systemName: didCopyRedirectURI ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.borderless)
            }
        } header: {
            Text("开发者 Client ID（BYOK）")
        } footer: {
            Text("优先级：Keychain 个人覆盖 > 本地 Secrets.xcconfig 默认值。修改 Client ID 会安全清除旧令牌并要求重新授权。")
        }
    }

    private var diagnosticsSection: some View {
        Section("同步与配额诊断") {
            LabeledContent("前台轮询状态") {
                Text(playerStore.isForegroundActive ? "运行中" : "已挂起")
                    .foregroundStyle(playerStore.isForegroundActive ? .green : .secondary)
            }

            LabeledContent("当前轮询间隔") {
                Text("\(Int(playerStore.currentPollingIntervalSeconds.rounded())) 秒")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            LabeledContent("配额限流状态") {
                if playerStore.isRateLimited {
                    Text("冷却中（剩余 \(playerStore.rateLimitRemainingSeconds) 秒）")
                        .foregroundStyle(.orange)
                } else {
                    Text("正常")
                        .foregroundStyle(.green)
                }
            }

            if let synced = playerStore.lastSyncedAt {
                LabeledContent("上次同步时间") {
                    Text(synced, style: .time)
                        .foregroundStyle(.secondary)
                }
            }

            Button {
                Task { await playerStore.refreshPlaybackState(includeQueue: true) }
            } label: {
                Label("立即同步播放状态", systemImage: "arrow.triangle.2.circlepath")
            }
            .disabled(playerStore.isRateLimited)
        }
    }

    private var sourceLabel: String {
        switch session.clientIDStatus.source {
        case .keychainOverride: return "Keychain 覆盖"
        case .buildDefault: return "Secrets.xcconfig 默认"
        case .unconfigured: return "未配置"
        }
    }

    private func maskedClientID(_ id: String) -> String {
        guard id.count > 10 else { return id }
        return "\(id.prefix(6))…\(id.suffix(4))"
    }
}
