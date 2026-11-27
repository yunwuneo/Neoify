import NeoifyCore
import SwiftUI

struct AddToPlaylistSheet: View {
    let session: AppSessionStore
    let track: SpotifyTrack

    @Environment(\.dismiss) private var dismiss

    @State private var filterText = ""
    @State private var addingPlaylistID: String?
    @State private var showCreatePlaylist = false

    private var libraryStore: LibraryStore { session.libraryStore }

    private var editablePlaylists: [SpotifyPlaylist] {
        let base = libraryStore.editablePlaylists(for: session.currentUser?.id)
        let trimmed = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return base }
        return base.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        ArtworkView(url: track.artworkURL, cornerRadius: 8)
                            .frame(width: 44, height: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.name)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            Text(track.artistNames)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .padding(.vertical, 2)
                }

                Section {
                    Button {
                        showCreatePlaylist = true
                    } label: {
                        Label("新建歌单并添加", systemImage: "plus.circle.fill")
                            .foregroundStyle(.green)
                    }
                }

                Section("选择目标歌单") {
                    if libraryStore.isLoadingPlaylists && libraryStore.playlists.isEmpty {
                        HStack {
                            Spacer()
                            ProgressView("正在加载歌单…")
                            Spacer()
                        }
                        .padding(.vertical, 12)
                    } else if editablePlaylists.isEmpty {
                        Text(filterText.isEmpty ? "没有可编辑的歌单，可点击上方新建歌单。" : "没有匹配的歌单")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(editablePlaylists) { playlist in
                            Button {
                                Task { await add(to: playlist) }
                            } label: {
                                HStack(spacing: 12) {
                                    PlaylistRowView(playlist: playlist)
                                    Spacer()
                                    if addingPlaylistID == playlist.id {
                                        ProgressView()
                                            .controlSize(.small)
                                    } else {
                                        Image(systemName: "plus")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(addingPlaylistID != nil)
                        }
                    }
                }
            }
            .searchable(text: $filterText, prompt: "筛选可编辑歌单")
            .navigationTitle("添加到歌单")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .sheet(isPresented: $showCreatePlaylist) {
                CreatePlaylistSheet(session: session) { created in
                    Task {
                        let ok = await session.addTrack(track, to: created)
                        if ok {
                            dismiss()
                        }
                    }
                }
            }
            .task {
                if libraryStore.playlists.isEmpty {
                    await libraryStore.loadPlaylists(reset: true)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 420)
        #endif
    }

    private func add(to playlist: SpotifyPlaylist) async {
        addingPlaylistID = playlist.id
        let succeeded = await session.addTrack(track, to: playlist)
        addingPlaylistID = nil
        if succeeded {
            ClipboardHelper.triggerSelectionHaptic()
            dismiss()
        }
    }
}
