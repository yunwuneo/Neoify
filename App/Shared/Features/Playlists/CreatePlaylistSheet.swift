import NeoifyCore
import SwiftUI

struct CreatePlaylistSheet: View {
    let session: AppSessionStore
    var onCreated: ((SpotifyPlaylist) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var description = ""
    @State private var isPublic = false
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("歌单名称", text: $name)
                    TextField("歌单简介（可选）", text: $description, axis: .vertical)
                        .lineLimit(2 ... 4)
                }

                Section {
                    Toggle("公开歌单", isOn: $isPublic)
                } footer: {
                    Text("通过 Spotify 2026 标准端点 POST /v1/me/playlists 创建。")
                }

                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("新建歌单")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                    .disabled(isSubmitting)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await submit() }
                    } label: {
                        if isSubmitting {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Text("创建")
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(trimmedName.isEmpty || isSubmitting)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 280)
        #endif
    }

    private func submit() async {
        guard !trimmedName.isEmpty, !isSubmitting else { return }
        isSubmitting = true
        errorMessage = nil

        let cleanedDescription = description.trimmingCharacters(in: .whitespacesAndNewlines)
        let created = await session.createPlaylist(
            name: trimmedName,
            description: cleanedDescription.isEmpty ? nil : cleanedDescription,
            isPublic: isPublic
        )
        isSubmitting = false

        if let created {
            ClipboardHelper.triggerSelectionHaptic()
            onCreated?(created)
            dismiss()
        } else {
            errorMessage = session.libraryStore.lastErrorMessage ?? "创建歌单失败，请检查账号权限后重试。"
        }
    }
}
