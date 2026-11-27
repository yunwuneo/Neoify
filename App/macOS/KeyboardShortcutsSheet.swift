#if os(macOS)
import SwiftUI

struct KeyboardShortcutsSheet: View {
    @Environment(\.dismiss) private var dismiss

    private struct ShortcutItem: Identifiable {
        let id = UUID()
        let title: String
        let keys: [String]
    }

    private struct ShortcutSection: Identifiable {
        let id = UUID()
        let title: String
        let icon: String
        let items: [ShortcutItem]
    }

    private let sections: [ShortcutSection] = [
        ShortcutSection(
            title: "播放控制",
            icon: "play.circle.fill",
            items: [
                ShortcutItem(title: "播放 / 暂停（非文本输入时）", keys: ["Space"]),
                ShortcutItem(title: "播放 / 暂停（任意位置）", keys: ["⌘", "P"]),
                ShortcutItem(title: "上一首", keys: ["⌘", "←"]),
                ShortcutItem(title: "下一首", keys: ["⌘", "→"]),
                ShortcutItem(title: "快退 10 秒", keys: ["⌥", "⌘", "←"]),
                ShortcutItem(title: "快进 10 秒", keys: ["⌥", "⌘", "→"]),
                ShortcutItem(title: "切换随机播放", keys: ["⇧", "⌘", "S"]),
                ShortcutItem(title: "切换循环模式", keys: ["⇧", "⌘", "R"]),
                ShortcutItem(title: "收藏 / 取消收藏当前曲目", keys: ["⌘", "L"])
            ]
        ),
        ShortcutSection(
            title: "音量调节",
            icon: "speaker.wave.2.fill",
            items: [
                ShortcutItem(title: "增大音量 (+10%)", keys: ["⌘", "↑"]),
                ShortcutItem(title: "减小音量 (-10%)", keys: ["⌘", "↓"]),
                ShortcutItem(title: "静音 / 恢复音量", keys: ["⌥", "⌘", "↓"])
            ]
        ),
        ShortcutSection(
            title: "导航与面板",
            icon: "sidebar.left",
            items: [
                ShortcutItem(title: "现正播放", keys: ["⌘", "1"]),
                ShortcutItem(title: "全局搜索", keys: ["⌘", "2"]),
                ShortcutItem(title: "快速搜索", keys: ["⌘", "F"]),
                ShortcutItem(title: "我点赞的歌曲", keys: ["⌘", "3"]),
                ShortcutItem(title: "设置", keys: ["⌘", "4"]),
                ShortcutItem(title: "切换同步歌词", keys: ["⇧", "⌘", "L"]),
                ShortcutItem(title: "打开播放队列", keys: ["⇧", "⌘", "Q"]),
                ShortcutItem(title: "切换播放设备", keys: ["⇧", "⌘", "D"]),
                ShortcutItem(title: "新建歌单", keys: ["⌘", "N"]),
                ShortcutItem(title: "立即同步播放状态", keys: ["⌘", "R"]),
                ShortcutItem(title: "显示键盘快捷键", keys: ["⌘", "/"])
            ]
        )
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    ForEach(sections) { section in
                        VStack(alignment: .leading, spacing: 10) {
                            Label(section.title, systemImage: section.icon)
                                .font(.headline)
                                .foregroundStyle(.primary)

                            VStack(spacing: 8) {
                                ForEach(section.items) { item in
                                    HStack {
                                        Text(item.title)
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        HStack(spacing: 4) {
                                            ForEach(item.keys, id: \.self) { key in
                                                Text(key)
                                                    .font(.system(.caption, design: .rounded).weight(.semibold))
                                                    .foregroundStyle(.primary)
                                                    .padding(.horizontal, key.count > 1 ? 8 : 6)
                                                    .padding(.vertical, 3)
                                                    .background(.secondary.opacity(0.16), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                            .strokeBorder(.white.opacity(0.14), lineWidth: 0.5)
                                                    )
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        .padding(16)
                        .neoifyGlassCard(cornerRadius: 16)
                    }
                }
                .padding(20)
            }
            .navigationTitle("键盘快捷键")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        dismiss()
                    }
                    .keyboardShortcut(.escape, modifiers: [])
                }
            }
        }
        .frame(minWidth: 460, minHeight: 520)
    }
}
#endif
