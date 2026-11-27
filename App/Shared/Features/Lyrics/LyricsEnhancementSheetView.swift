import NeoifyCore
import SwiftUI

struct LyricsEnhancementSheetView: View {
    let session: AppSessionStore
    let track: SpotifyTrack

    @Environment(\.dismiss) private var dismiss

    @State private var offsetMs: Int = 0
    @State private var bilingualDraft: String = ""
    @State private var customSyncedDraft: String = ""
    @State private var customPlainDraft: String = ""

    private var lyricsStore: LyricsStore { session.lyricsStore }
    private var backendSession: BackendSessionStore { session.backendSession }

    var body: some View {
        NavigationStack {
            Form {
                if !backendSession.isSignedIn {
                    Section {
                        Label("请先在「设置 → Neoify 自托管后端」登录后保存云端歌词校准与双语歌词。", systemImage: "info.circle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    HStack {
                        Text("当前偏移")
                        Spacer()
                        Text(formattedOffset(offsetMs))
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(offsetMs == 0 ? Color.secondary : Color.green)
                    }

                    HStack(spacing: 8) {
                        offsetStepButton("-500ms", delta: -500)
                        offsetStepButton("-100ms", delta: -100)
                        Button("归零") {
                            offsetMs = 0
                            Task { _ = await lyricsStore.updateOffsetMs(for: track, offsetMs: 0) }
                        }
                        .buttonStyle(.bordered)
                        offsetStepButton("+100ms", delta: 100)
                        offsetStepButton("+500ms", delta: 500)
                    }
                    .frame(maxWidth: .infinity)
                } header: {
                    Text("时间轴偏移校准 (offset_ms)")
                } footer: {
                    Text("正值让歌词提前显示，负值让歌词延后显示。点击微调按钮可即时预览并同步到多端。")
                }

                Section {
                    TextEditor(text: $bilingualDraft)
                        .font(.system(.caption, design: .monospaced))
                        .frame(minHeight: 110)
                } header: {
                    Text("双语翻译歌词（LRC 时间轴或纯文本）")
                } footer: {
                    Text("粘贴带 [mm:ss.xx] 时间戳的翻译歌词，播放时将自动与原歌词逐行对照展示。")
                }

                Section {
                    TextEditor(text: $customSyncedDraft)
                        .font(.system(.caption, design: .monospaced))
                        .frame(minHeight: 110)
                } header: {
                    Text("自定义 LRC 同步歌词（可选，覆盖默认源）")
                }

                Section {
                    TextEditor(text: $customPlainDraft)
                        .font(.system(.caption, design: .monospaced))
                        .frame(minHeight: 80)
                } header: {
                    Text("自定义纯文本歌词（可选）")
                }

                if backendSession.isSignedIn {
                    Section {
                        Button {
                            Task {
                                let ok = await lyricsStore.saveLyricsOverride(
                                    for: track,
                                    offsetMs: offsetMs,
                                    customSyncedLyrics: customSyncedDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : customSyncedDraft,
                                    customPlainLyrics: customPlainDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : customPlainDraft,
                                    bilingualLyrics: bilingualDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : bilingualDraft
                                )
                                if ok {
                                    HapticFeedbackManager.success()
                                    session.showFeedback("已保存并同步歌词校准与自定义内容", systemImage: "checkmark.circle.fill")
                                    dismiss()
                                }
                            }
                        } label: {
                            HStack {
                                Spacer()
                                if lyricsStore.isSavingOverride {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Text("保存到云端歌词中心")
                                        .fontWeight(.semibold)
                                }
                                Spacer()
                            }
                        }
                        .disabled(lyricsStore.isSavingOverride)

                        if lyricsStore.lyrics?.hasUserOverride == true {
                            Button(role: .destructive) {
                                Task {
                                    let ok = await lyricsStore.resetLyricsOverride(for: track)
                                    if ok {
                                        session.showFeedback("已重置为默认 LRCLIB 歌词", systemImage: "arrow.counterclockwise")
                                        dismiss()
                                    }
                                }
                            } label: {
                                Label("清除自定义与偏移校准", systemImage: "trash")
                            }
                            .disabled(lyricsStore.isSavingOverride)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("歌词校准与增强")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .onAppear {
                offsetMs = lyricsStore.lyrics?.offsetMs ?? 0
            }
        }
        #if os(macOS)
        .frame(minWidth: 500, minHeight: 560)
        #endif
    }

    private func offsetStepButton(_ title: String, delta: Int) -> some View {
        Button(title) {
            offsetMs = max(-30_000, min(30_000, offsetMs + delta))
            if backendSession.isSignedIn {
                Task { _ = await lyricsStore.updateOffsetMs(for: track, offsetMs: offsetMs) }
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    private func formattedOffset(_ value: Int) -> String {
        if value == 0 { return "0 ms" }
        return value > 0 ? "+\(value) ms" : "\(value) ms"
    }
}
