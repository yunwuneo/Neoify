import NeoifyCore
import SwiftUI

struct TrackNotesSheetView: View {
    let session: AppSessionStore
    let track: SpotifyTrack

    @Environment(\.dismiss) private var dismiss

    @State private var noteText = ""
    @State private var bookmarks: [TrackBookmarkItem] = []
    @State private var bookmarkLabelDraft = ""

    private var syncStore: CloudSyncStore { session.cloudSyncStore }
    private var playerStore: PlayerStore { session.playerStore }
    private var backendSession: BackendSessionStore { session.backendSession }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        ArtworkView(url: track.artworkURL, cornerRadius: 8, placeholderSymbol: "music.note")
                            .frame(width: 44, height: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.name)
                                .font(.headline)
                                .lineLimit(1)
                            Text(track.artistNames)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }

                if !backendSession.isSignedIn {
                    Section {
                        Label("请先在「设置 → Neoify 自托管后端」登录后跨设备保存单曲笔记与时间戳书签。", systemImage: "info.circle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Section("个人笔记") {
                        TextEditor(text: $noteText)
                            .frame(minHeight: 110)
                    }

                    Section {
                        HStack(spacing: 8) {
                            TextField("书签备注（如：吉他 Solo）", text: $bookmarkLabelDraft)
                                .textFieldStyle(.roundedBorder)

                            Button {
                                let posMs = playerStore.currentTrack?.uri == track.uri
                                    ? playerStore.interpolatedProgressMs()
                                    : 0
                                let label = bookmarkLabelDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                                let item = TrackBookmarkItem(
                                    positionMs: posMs,
                                    label: label.isEmpty ? "精彩片段" : label
                                )
                                bookmarks.append(item)
                                bookmarks.sort { $0.positionMs < $1.positionMs }
                                bookmarkLabelDraft = ""
                            } label: {
                                Label("打点", systemImage: "bookmark.fill")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.green)
                        }

                        if bookmarks.isEmpty {
                            Text("点击「打点」可将当前播放进度保存为可跳转的时间戳书签。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(bookmarks) { bookmark in
                                HStack {
                                    Button {
                                        if playerStore.currentTrack?.uri == track.uri {
                                            playerStore.commitSeek(progressMs: bookmark.positionMs)
                                            session.showFeedback("已跳转到 \(Self.formatMMSS(bookmark.positionMs))", systemImage: "forward.end.alt")
                                        }
                                    } label: {
                                        HStack(spacing: 10) {
                                            Text(Self.formatMMSS(bookmark.positionMs))
                                                .font(.caption.monospacedDigit().weight(.semibold))
                                                .foregroundStyle(.green)
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 3)
                                                .background(.green.opacity(0.14), in: Capsule())
                                            Text(bookmark.label)
                                                .foregroundStyle(.primary)
                                        }
                                    }
                                    .buttonStyle(.plain)

                                    Spacer()

                                    Button(role: .destructive) {
                                        bookmarks.removeAll { $0.id == bookmark.id }
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.caption)
                                    }
                                    .buttonStyle(.borderless)
                                }
                            }
                        }
                    } header: {
                        Text("时间戳书签（\(bookmarks.count)）")
                    }

                    Section {
                        Button {
                            Task {
                                let saved = await syncStore.upsertTrackNote(
                                    track: track,
                                    note: noteText,
                                    bookmarks: bookmarks
                                )
                                if saved != nil {
                                    HapticFeedbackManager.success()
                                    session.showFeedback("已云端保存单曲笔记与书签", systemImage: "checkmark.circle.fill")
                                    dismiss()
                                }
                            }
                        } label: {
                            HStack {
                                Spacer()
                                if syncStore.isSyncing {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Text("保存并跨设备同步")
                                        .fontWeight(.semibold)
                                }
                                Spacer()
                            }
                        }
                        .disabled(syncStore.isSyncing)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("单曲笔记与书签")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .onAppear {
                if let existing = syncStore.note(for: track.uri) {
                    noteText = existing.note
                    bookmarks = existing.bookmarks
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 500)
        #endif
    }

    private static func formatMMSS(_ ms: Int) -> String {
        let total = max(0, ms / 1000)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
