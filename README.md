# Neoify

原生 **iOS / macOS** 第三方 Spotify 播放控制端客户端（支持 macOS 菜单栏常驻控制面板）。

> **工作原理**：Neoify 本身不解码或输出音频流，音频播放继续由原版 Spotify 客户端（或同一账号下任意在线的 Spotify Connect 设备）负责；Neoify 通过个人开发者 **Spotify Web API (Connect)** 提供轻量、原生的歌单浏览、收藏管理与全套远程播放控制体验。

## 特性概览

- **全平台统一控制底座**：纯 Swift 6 + Spotify Web API (2026 标准端点)，一套核心引擎驱动 iOS App、macOS 主窗口与 macOS `MenuBarExtra` 菜单栏面板。
- **播放页作为默认首屏独立 Tab**：iOS 打开即进入全视口沉浸式「播放」主 Tab（支持滑动封面切歌、双击快速收藏、无边框流畅胶囊进度条/音量条与内联景深同步歌词），切换至「音乐库」「搜索」「设置」时自动浮现底部悬浮迷你栏；macOS / iPad 宽屏默认采用分栏舞台（左侧封面主控 + 右侧歌词/队列/设备切换，可一键切换纯粹模式）与悬浮玻璃底部控制坞。
- **现正播放全套控制**：播放/暂停、切歌、平滑本地插值进度条（点按切换剩余/总时长）与拖拽 Seek、随机/循环模式、远程音量、Connect 多设备无缝切换及播放队列预览。
- **现代音乐库、搜索与详情页**：音乐库支持封面网格/列表切换、排序筛选与快速点播；歌单、我点赞的歌曲、专辑与艺人详情页均采用全出血氛围头图与「播放 / 随机播放」双按钮，支持左滑入队操作。
- **全局搜索与专辑/艺人详情页**：支持按曲目、专辑、艺人、歌单分类搜索（遵循 2026 Development Mode 单页 `limit <= 10` 限制），并支持从搜索结果、歌单、我点赞的歌曲、队列及正在播放页直达专辑详情页（含分碟曲目、分页加载与收藏）与艺人详情页（含代表曲目、专辑/单曲筛选与关注）。
- **第三方同步歌词（LRCLIB）**：自动从 LRCLIB 获取 LRC 时间轴歌词与纯文本歌词，复用本地单调时钟进度插值实现自动滚动高亮与点击歌词行 Seek（零额外 Spotify 配额消耗）。
- **歌单、队列与收藏管理**：支持新建歌单（`POST /v1/me/playlists`）、向歌单添加/移除曲目（`POST / DELETE /v1/playlists/{id}/items`）、添加到待播队列（`POST /v1/me/player/queue`）与操作反馈、以及曲目/专辑/艺人红心收藏同步（`/v1/me/library`）。
- **iOS / macOS 桌面小组件（WidgetKit）**：提供 Small / Medium / Large（及 iOS 锁屏 Rectangular）交互式小组件，通过 App Group 共享播放快照、封面缓存与封面动态取色，并借助 AppIntents 直接完成播放/暂停、切歌与红心收藏。
- **沉浸式氛围背景与 Liquid Glass 精修**：基于 CoreGraphics 实时提取封面主色/辅色/强调色，结合自适应深浅模式的 `MeshGradient` 氛围背景、`GlassEffectContainer` 交互材质、动态音阶指示器、iOS 分层触觉反馈以及完整的 macOS 键盘快捷键体系（按 `⌘/` 查看快捷键速查表）。
- **安全与灵活配置（BYOK）**：采用 OAuth 2.0 + PKCE (`S256`) 无密钥安全授权；既支持在 App 内填写个人 `Client ID`（存入 Keychain），也支持本地 `Config/Secrets.xcconfig` 编译期默认注入。

## 前置准备

1. **Spotify Premium 订阅**：Spotify 个人开发者模式（Development Mode）及远程播放控制 API 均强制要求有效 Premium 账号。
2. **创建 Spotify Developer App**：
   - 前往 [Spotify Developer Dashboard](https://developer.spotify.com/dashboard) 创建应用，记录 **`Client ID`**。
   - 在应用设置中添加 Redirect URI：**`neoify://callback`**（注意不要加末尾斜杠）。
   - 在 *User Management* 中添加你的 Spotify 账号邮箱（Development Mode 最多支持 5 名授权用户）。
   - *APIs used* 勾选 **Web API**。
3. **开发环境**：macOS 26+、Xcode 26+（Swift 6）及 `xcodegen`（`brew install xcodegen`）。

## 本地开发配置

复制配置模板并填入你的个人调试信息（`Config/Secrets.xcconfig` 已被 Git 忽略，不会提交到仓库）：

```bash
cp Config/Secrets.xcconfig.example Config/Secrets.xcconfig
```

若不配置 `Secrets.xcconfig`，也可直接运行 App 并在首次启动引导页中手动输入 `Client ID`。

## 工程规范

架构边界、2026 Spotify API 端点规范、防限流策略与目录设计详见 [AGENTS.md](./AGENTS.md)。
