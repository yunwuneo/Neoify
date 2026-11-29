# AGENTS.md — Neoify 开发与架构规范

本文档是 **Neoify** 仓库的最高工程准则，供所有参与研发的 AI Agent 与开发者遵循。任何架构变更、接口调用与功能实现均不得违背本文档确立的边界。

---

## 1. 项目定位与核心边界

**Neoify** 是一款原生的 **iOS / macOS 第三方 Spotify 播放控制端客户端**（含 macOS 菜单栏常驻控制面板）。

### 核心定位（Musts）
- **纯控制端模式（Controller-Only）**：音频解码与播放始终由已在线的原版 Spotify 客户端（或同一账号下任意活跃的 Spotify Connect 设备）承担，Neoify 仅负责歌单/收藏浏览、播放状态展示与远程控制指令下发。
- **纯 Spotify Web API (Connect) 单一通道**：全平台（iOS、macOS 主窗口、macOS 菜单栏）共享 **100% 统一的 Web API 控制与状态同步逻辑**。
- **双端原生体验**：基于 **iOS 26.0+ / macOS 26.0+** 最新 SwiftUI 原生体系构建，适配最新系统视觉规范（如 Liquid Glass 材质、原生导航容器与 macOS `MenuBarExtra`）。
- **BYOK + 本地调试双支持**：支持用户在 App 引导/设置页自行填入个人开发者 `Client ID`（存入 Keychain），同时支持开发者通过未追踪的本地 `Config/Secrets.xcconfig` 注入默认 `Client ID` 实现免配置调试。
- **Local-First + 可选后端增强**：核心播放控制与 Spotify OAuth 始终端侧直连，未登录 Neoify 账号时客户端全部核心功能 100% 可用；自建 Neoify 后端与账号体系作为**可选增强层**（支持配置自托管后端地址），用于承载长期听歌档案、歌单防丢快照、跨设备同步、歌词增强与 AI 音乐助手。

### 明确不做（Non-Goals）
- **不直接处理音频流**：不接入任何音频解码库或 Web Playback SDK，不缓存音频文件。
- **不引入平台私有本地桥接**：不集成官方 `SpotifyiOS.xcframework`（App Remote IPC），不使用 macOS AppleScript / `ScriptingBridge` / `DistributedNotificationCenter` 本地控制通道，确保跨平台架构纯粹与可维护性。
- **不经后端中转 Spotify 控制流与凭证**：Neoify 后端不代理 Spotify Web API 播放控制请求、不集中托管用户 Spotify Token（规避 2026 Development Mode 配额池与合规风险）；不依赖 Supabase / Cloudflare Workers 等第三方 BaaS/Serverless 平台，坚持单机 Docker Compose 自托管。
- **不做社交与实时“一起听”房间**：不引入好友系统、公开动态或 WebSocket 同步播放房间，后端保持简洁的无状态 REST API 形态。

---

## 2. 环境基线与技术栈

- **开发语言**：Swift 6（强制开启 **Strict Concurrency**，全面使用 `async/await`、`actor`、`@MainActor` 与 `Sendable` 值类型）。
- **最低部署目标**：**iOS 26.0** / **macOS 26.0**。
- **UI 与状态管理**：SwiftUI + Observation 框架（`@Observable`、`@Bindable`）；新代码严禁引入旧式 `ObservableObject` / `@Published` / Combine 胶水代码（除非系统底层 API 强制要求）。
- **工程生成与模块化**：
  - 使用 **XcodeGen**（`project.yml`）生成并维护 `Neoify.xcodeproj`，禁止手动编辑 `.pbxproj` 解决结构变更。
  - 核心业务逻辑沉淀在本地 Swift Package **`Packages/NeoifyCore`**（零 UI 框架耦合，可直接通过 `swift test` 快速验证）。
- **受限命令行沙盒构建说明**：
  - 若在 CLI 沙盒中遇到 `xcode-select` 无法读取链接或 `xcrun_db` 缓存权限报错，执行命令时需显式指定 `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`，并将派生构建目录指向 `/tmp`（如 `-derivedDataPath /tmp/NeoifyDerivedData` 或 `--scratch-path /tmp/NeoifySwiftBuild`）。
- **后端技术栈（规划中，`backend/` Monorepo）**：
  - **Runtime 与框架**：Node.js 22 LTS + TypeScript + **Hono**（配合 Zod 请求/响应校验）。
  - **数据库与 ORM**：**PostgreSQL 17** + **Drizzle ORM**（通过 `drizzle-kit` 管理 SQL 迁移；初期无需 Redis）。
  - **账号与认证**：支持 **邮箱 + 密码**（Node 内置 `crypto.scrypt` 哈希，零原生 C++ 编译依赖）与 **Sign in with Apple**（后端通过 `jose` 校验 Apple 官方 JWKS `identityToken`，绑定 `apple_sub`）；签发短效 Access JWT（15 分钟）+ 数据库可吊销 Refresh Token（30 天）。
  - **自托管部署**：基于 `backend/docker-compose.yml` 一键编排（`api` + `postgres` + 可选 `caddy` 自动 HTTPS profile）。

---

## 3. Spotify Web API (2026 新政) 强制规范

> [!IMPORTANT]
> Spotify 在 2025–2026 年对个人开发者（Development Mode）与 Web API 端点进行了重大重构。编写网络层与数据模型时，**严禁沿用旧版预训练知识中的废弃接口**。

### 3.1 新旧端点对照表（严禁调用左侧废弃路径）

| 业务领域 | 严禁使用的旧端点（已废弃/移除） | 必须使用的 2026 标准端点 |
| :--- | :--- | :--- |
| **读取/修改歌单曲目** | `/v1/playlists/{id}/tracks` | **`GET / POST / PUT / DELETE /v1/playlists/{id}/items`** |
| **创建用户歌单** | `POST /v1/users/{user_id}/playlists` | **`POST /v1/me/playlists`** |
| **当前用户歌单列表** | `GET /v1/users/{user_id}/playlists` | **`GET /v1/me/playlists`** |
| **曲目/实体收藏读写** | `PUT / DELETE /v1/me/tracks`、`GET /v1/me/tracks/contains`（及 `/me/albums` 等分散写/查接口） | **`GET /v1/me/library/contains`、`PUT / DELETE /v1/me/library`**（使用统一 Spotify URI 参数，如 `spotify:track:...`）；分页拉取“我点赞的歌曲”列表继续使用官方保留的 **`GET /v1/me/tracks`** |
| **OAuth 授权模式** | Implicit Grant (`response_type=token`) 或携带 `client_secret` | **Authorization Code + PKCE (`S256`)** |
| **OAuth 回调地址** | `http://localhost:*` | **`neoify://callback`**（精确字符匹配，严禁末尾斜杠） |

### 3.2 Development Mode 约束与解码容错
1. **账号前提**：应用所有者与被控账号均须持有有效 **Spotify Premium**；Development Mode 下 Dashboard 最多配置 **5 名白名单测试用户**。
2. **裁剪字段防御**：Development Mode 下诸如 `popularity`、艺人 `followers`、专辑 `album_group`、批量 `available_markets` 等深度统计字段可能缺失或受限；搜索接口与艺人作品列表（`GET /v1/artists/{id}/albums`）单页 `limit` 上限收紧（默认按 `<= 10` 安全处理）。所有非主键/非核心展示属性在 `Codable` 模型中**必须声明为 Optional (`?`)**，禁止因次要元数据缺失导致整包解码失败。
3. **第三方歌单曲目读取受限（`403 Forbidden`）**：2026 年 Spotify Development Mode 下，`GET /v1/playlists/{id}/items` 仅允许读取当前用户拥有或协作的歌单明细，对搜索到的第三方公开歌单或 Spotify 官方歌单会返回 `403 Forbidden`；UI 必须明确区分该接口策略受限态与空歌单态，并引导用户通过 `PUT /v1/me/player/play`（`context_uri`）直接远程播放该歌单。
4. **专辑 / 艺人曲库端点约束**：2026 Development Mode 已移除批量查询（`GET /v1/albums`、`GET /v1/artists`）与 `GET /v1/artists/{id}/top-tracks`。详情页须使用单体端点 `GET /v1/albums/{id}`、`GET /v1/albums/{id}/tracks`、`GET /v1/artists/{id}` 与 `GET /v1/artists/{id}/albums`（`limit <= 10`），艺人代表曲目改由 `GET /v1/search`（`artist:"..."`、`type=track`、`limit <= 10`）合规匹配。

### 3.3 防限流与播放状态同步引擎（防 `429 QUOTA_EXCEEDED`）
配额按开发者账号池汇总计算，因此 `PlayerEngine` **严禁无脑高频轮询 `/v1/me/player`**：
- **本地单调时钟线性插值**：播放进度条由上次服务端返回的 `progress_ms`、`is_playing` 与本地 `ContinuousClock.Instant` 推算驱动，UI 层按需刷新显示，**不因进度条走动发起网络请求**。
- **分层自适应轮询间隔**：
  - 前台活跃且播放中：每 **`5s – 8s`** 拉取一次 `GET /v1/me/player`。
  - 曲目临近结束校准：在推算剩余时长到达 **`+500ms`** 时主动触发一次换曲同步。
  - 暂停状态：降频至 **`20s – 30s`**。
  - iOS 退入后台 / macOS 主窗口最小化且菜单栏弹窗关闭：**立即挂起轮询**，待重回可见态时立即拉取一次。
- **乐观更新与防抖校准（Optimistic UI）**：
  - 用户触发播放/暂停、切歌、Seek、随机/循环、音量或红心收藏时，**立即更新本地内存态反馈 UI**；音量与 Seek 拖动需经过 **`250ms – 400ms` 防抖**后再发请求，操作完成后延迟 **`500ms`** 拉取一次真实状态对齐服务端。
- **429 退避策略**：收到 HTTP `429 Too Many Requests`（含 JSON `"reason": "QUOTA_EXCEEDED"`）时，必须解析 `Retry-After` 响应头暂停后续轮询，并在 UI 温和提示配额冷却状态，严禁立即重试风暴。
- **无活跃设备兜底（`204` / `404`）**：
  - 由于采用纯 Web API (Connect) 方案，Neoify 无法冷启动唤醒已彻底退出的原版 Spotify。
  - 当 `GET /v1/me/player` 返回 `204 No Content` 或控制请求返回 `404 NO_ACTIVE_DEVICE` 时，先查询 `GET /v1/me/player/devices`：
    - 若存在可用在线设备：允许用户一键调用 `PUT /v1/me/player`（`transfer_playback`）激活目标设备并开始播放；
    - 若设备列表为空：UI 展示清晰的空状态指引（提示用户先在手机/电脑打开原版 Spotify App 以上线 Connect 会话，并提供“重新检测设备”按钮）。

---

## 4. 认证、权限与密钥安全

### 4.1 OAuth 2.0 + PKCE 规范
- 使用 `CryptoKit` (`SHA256`) 生成随机高熵 `code_verifier`（43–128 字符）及 Base64URL 编码（无 `=` 填充）的 `code_challenge`。
- 通过系统 `ASWebAuthenticationSession` 唤起 `https://accounts.spotify.com/authorize`，拦截 `neoify://callback` 提取 `code` 换取 `access_token` 与 `refresh_token`。
- **单飞刷新（Single-Flight Refresh）**：由全局唯一的 `AuthManager` (`actor`) 管理凭证生命周期；当多个并发请求同时遇到 `401 Unauthorized` 或 Token 即将过期（提前 60 秒）时，必须合并为单次 `/api/token` 刷新请求，避免并发刷新导致 `refresh_token` 轮换失效。

### 4.2 最小权限 Scopes 集合
```text
user-read-private
user-read-playback-state
user-modify-playback-state
user-read-currently-playing
user-read-recently-played
playlist-read-private
playlist-read-collaborative
playlist-modify-public
playlist-modify-private
user-library-read
user-library-modify
```

### 4.3 Client ID 双源优先级与存储红线
1. **Keychain 覆盖源（最高优先级）**：用户在 App 内引导页/设置页填写的 `Client ID`（支持随时修改或清除并重新授权）。
2. **编译期本地注入源（次优先级）**：读取未纳入 Git 追踪的 `Config/Secrets.xcconfig` -> `Info.plist` (`SPOTIFY_DEFAULT_CLIENT_ID`)，供开发者自用免填调试。
3. **未配置态**：若上述两处均为空，App 启动后直接路由至 Onboarding 配置引导页（展示 Redirect URI `neoify://callback` 一键复制与配置说明）。
4. **安全红线**：
   - `Access Token`、`Refresh Token` 与用户填入的 `Client ID` 统一持久化在系统 **Keychain**（禁止存入 `UserDefaults` 明文）。
   - 严禁在源码、测试夹具或提交记录中硬编码真实的私人 `Client ID` 或任何 Token；仓库仅保留 `Config/Secrets.xcconfig.example` 模板。

---

## 5. 仓库目录结构与模块职责

后续工程脚手架与功能迭代统一遵循以下分层目录规范：

```text
Neoify/
├── AGENTS.md                        # AI Agent 与工程协作核心规范（本文档）
├── README.md                        # 项目说明与快速上手指南
├── project.yml                      # XcodeGen 工程声明文件（单一工程事实源）
├── Config/
│   ├── Base.xcconfig                # 公共构建与版本配置
│   ├── Secrets.xcconfig.example     # 本地密钥配置模板（纳入版本控制）
│   └── Secrets.xcconfig             # 个人本地密钥与签名配置（已被 .gitignore 忽略）
├── Packages/
│   └── NeoifyCore/                  # 纯 Swift 核心业务包（无 SwiftUI 视图强耦合）
│       ├── Package.swift
│       ├── Sources/NeoifyCore/
│       │   ├── Auth/                # PKCE 生成器、KeychainStore（支持共享访问组）、AuthManager (actor)
│       │   ├── Backend/             # BackendConfiguration、BackendAuthManager (actor)、BackendAPIClient、BackendSessionStore、ScrobbleReporter、ScrobbleService、PlaylistSnapshotService、SyncService、EnhancedLyricsService、AIAssistantService
│       │   ├── Networking/          # HTTPClient、SpotifyEndpoint (2026)、429/401 拦截器
│       │   ├── Models/              # DTO 与领域模型（Playlist, Track, AlbumDetail, Artist, PlaybackState, Device）
│       │   ├── Services/            # PlayerService, PlaylistService, LibraryService, SearchService, CatalogService, LyricsService (LRCLIB)
│       │   ├── Theme/               # RGBColor、ArtworkPalette、ArtworkPaletteExtractor（纯 CoreGraphics 封面动态取色）
│       │   ├── Engine/              # AppSessionStore, PlayerStore, LibraryStore, SearchStore, CatalogStore, LyricsStore, ArtworkPaletteStore, ListeningStatsStore, PlaylistSnapshotStore, CloudSyncStore, AIAssistantStore (@Observable)
│       │   └── Widget/              # WidgetPlaybackSnapshot、SharedWidgetSnapshotStore、WidgetPlaybackController、NeoifyDeepLink
│       └── Tests/NeoifyCoreTests/   # Swift Testing 单元测试套件
├── backend/                         # TypeScript 自托管后端服务（Docker Compose）
│   ├── docker-compose.yml           # api + postgres + 可选 caddy (HTTPS) 编排
│   ├── Dockerfile                   # 多阶段 Node.js 22 LTS 镜像构建
│   ├── Caddyfile                    # 可选 Caddy 自动 HTTPS 反向代理配置
│   ├── .env.example                 # 环境变量模板（含 JWT、DB、Apple Bundle ID、OpenAI-Compatible AI 配置）
│   ├── drizzle/                     # PostgreSQL SQL 迁移文件
│   └── src/
│       ├── db/                      # PostgreSQL 连接、Drizzle Schema 与迁移入口
│       ├── middleware/              # Bearer JWT 鉴权、限流与统一错误处理
│       └── modules/
│           ├── auth/                # Phase 5A (已完成): 邮箱注册/登录、Sign in with Apple、Refresh 轮换、登出、/me
│           ├── scrobbles/           # Phase 5B (已完成): 听歌流水批量幂等上报与多维度统计/热力图查询
│           ├── snapshots/           # Phase 5B (已完成): 歌单内容哈希增量快照、任意两版本 Diff 与 JSON/Markdown 导出
│           ├── sync/                # Phase 5C (已完成): 跨设备偏好、设备别名、歌单分组与单曲笔记/书签同步
│           ├── lyrics/              # Phase 5C (已完成): LRCLIB 缓存聚合、offset_ms 校准与自定义/双语歌词
│           └── ai/                  # Phase 5D (已完成): OpenAI-Compatible AI 建单与曲目/专辑背景解读（按 spotify_uri 缓存）
└── App/
    ├── Shared/                      # iOS & macOS 共享 SwiftUI 层
    │   ├── NeoifyApp.swift          # @main 入口（挂载 WindowGroup、macOS MenuBarExtra、快捷键菜单、WidgetCenter 刷新与 Deep Link）
    │   ├── Navigation/              # AppNavigationDestination 统一路由与 TrackCatalogMenuItems
    │   ├── Features/
    │   │   ├── Onboarding/          # Client ID 配置（BYOK）与 OAuth 登录引导
    │   │   ├── Playlists/           # 歌单列表、歌单曲目详情、我点赞的歌曲、新建歌单与曲目增删
    │   │   ├── Search/              # 全局搜索（曲目、专辑、艺人、歌单）
    │   │   ├── Catalog/             # 专辑详情页（AlbumDetailView）与艺人详情页（ArtistDetailView）
    │   │   ├── Lyrics/              # LRCLIB 同步歌词视图与点击 Seek
    │   │   ├── NowPlaying/          # 播放控制栏、全屏/详情播放页、队列抽屉、设备切换器
    │   │   └── Settings/            # 账号状态、外观与交互设置、Client ID 覆盖管理、配额/轮询状态诊断
    │   └── DesignSystem/            # 封面内存缓存与异步加载、MarqueeText、FluidSliderView、EditorialHeroHeader、TrackRowView、AmbientArtworkBackground、LiquidGlassStyles、HapticFeedbackManager、操作反馈横幅
    ├── iOS/                         # iOS 专属适配（播放页独立主 Tab 默认首屏、智能共存 MiniPlayer、分层触觉反馈、Info.plist、Neoify.entitlements）
    ├── macOS/                       # macOS 专属适配（MenuBarExtra 弹窗视图、MacCommandRouter、KeyboardShortcutsSheet、窗口栏、Neoify.entitlements）
    └── Widget/                      # WidgetKit 桌面与锁屏小组件扩展
        ├── Shared/                  # NeoifyWidgetBundle、TimelineProvider、AppIntents 控制指令、Small/Medium/Large/Accessory 视图
        ├── iOS/                     # NeoifyWidget-iOS Info.plist 与 entitlements
        └── macOS/                   # NeoifyWidget-macOS Info.plist 与 entitlements
```

---

## 6. 分阶段功能范围与验收基线

### 第一阶段（MVP，已完成）
1. **配置与授权闭环**：支持读取默认 `Secrets.xcconfig` 或在引导页输入 `Client ID`；通过 PKCE 登录 Spotify 并稳定自动续期 Token；支持退出登录与切换 `Client ID`。
2. **歌单浏览与点播**：拉取当前用户歌单（`/v1/me/playlists`）与歌单曲目明细（`/v1/playlists/{id}/items`，支持分页加载），支持点击整张歌单上下文播放或指定单曲起播。
3. **现正播放全套控制**：
   - 封面、歌名、艺人、专辑展示；
   - 播放/暂停、上一首、下一首；
   - 平滑进度条展示与拖拽 Seek；
   - 随机播放（Shuffle）与循环模式（Off / Context / Track）切换；
   - 远程设备音量调节（针对支持音量控制的 Connect 设备）；
   - **Connect 设备切换器**：列出在线设备并支持一键无缝切流（Transfer Playback）；
   - **播放队列预览**：查看当前曲目与待播队列（`GET /v1/me/player/queue`）。
4. **红心收藏联动**：基于 `/v1/me/library` 查询当前播放曲目及歌单曲目的收藏状态，支持一键收藏/取消收藏并即时同步 UI。
5. **双端与菜单栏形态**：
   - **iOS**：以「播放」作为独立首选默认 Tab（打开 App 直达全视口沉浸式播放舞台，支持滑动封面切歌、双击收藏与内联同步歌词），浏览「音乐库」「搜索」「设置」或进入专辑/艺人详情时底部平滑浮现 Liquid Glass `MiniPlayerBar`，点按即切回播放主 Tab。
   - **macOS**：桌面分栏主窗口（默认进入「现正播放」宽屏分栏舞台：左侧大尺寸封面与主控台，右侧内联切换同步歌词/待播队列/设备，并支持一键进入纯粹封面模式；浏览其他页面时底部浮现悬浮玻璃控制坞）+ **系统右上角 `MenuBarExtra(.window)` 常驻迷你控制面板**。

### 第二阶段（已完成：搜索、歌词与歌单/队列增强）
1. **全局搜索**：支持按曲目、专辑、艺人、歌单搜索（`GET /v1/search`，默认 `limit <= 10` 符合 2026 Development Mode 限制），支持直接点播、加入队列、收藏与加入歌单。
2. **第三方同步歌词（LRCLIB）**：接入 `https://lrclib.net/api/get`（附带 `/api/search` 兜底）解析 LRC 时间轴歌词与纯文本歌词；直接复用 `PlayerStore` 的本地单调时钟进度插值实现自动滚动高亮与点击歌词行 Seek，零额外 Spotify API 配额消耗。
3. **队列与歌单操作增强**：
   - 添加到待播队列（`POST /v1/me/player/queue`）及操作反馈；
   - 新建歌单（`POST /v1/me/playlists`）；
   - 向歌单添加/移除曲目（`POST / DELETE /v1/playlists/{id}/items`）。

### 第三阶段（已完成：专辑/艺人详情与桌面小组件）
1. **专辑 / 艺人详情页**：
   - 基于 2026 合规端点实现 `CatalogService` 与 `CatalogStore`（`GET /v1/albums/{id}`、`GET /v1/albums/{id}/tracks`、`GET /v1/artists/{id}`、`GET /v1/artists/{id}/albums` 限流 `limit <= 10`，以及基于 `GET /v1/search` 的艺人代表曲目）；
   - 支持从搜索结果、歌单曲目、我点赞的歌曲、队列抽屉以及正在播放页（艺人/专辑标题与更多菜单）无缝进入专辑详情页与艺人详情页浏览、分页加载、收藏（`/v1/me/library`）与上下文点播；专辑与艺人页面之间支持互相跳转。
2. **桌面与锁屏小组件（WidgetKit + AppIntents）**：
   - 新增 `NeoifyWidget-iOS` 与 `NeoifyWidget-macOS` 扩展目标（通过 `project.yml` 嵌入主 App），支持 `systemSmall`、`systemMedium`、`systemLarge` 及 iOS 锁屏 `accessoryRectangular`；
   - 基于 App Group 共享目录持久化 `WidgetPlaybackSnapshot` 与封面缩略图缓存，结合 Keychain 访问组与无头 `WidgetPlaybackController` 直接支持交互式播放/暂停、上一首、下一首、红心收藏与手动刷新（严格遵守 429 冷却期与保守刷新频率，进度条采用 `ProgressView(timerInterval:)` 零额外轮询），点击卡片通过 `neoify://now-playing` 直达正在播放界面。

### 第四阶段（已完成：UI/UX 深度优化与创意打磨）
1. **封面动态取色与沉浸式氛围背景**：
   - 在 `NeoifyCore` 中以纯 CoreGraphics 实现 `ArtworkPaletteExtractor` 与 LRU 缓存 `ArtworkPaletteStore`（复用已缓存封面数据、支持并发去重），自动提取主色、互补辅色与自适应深浅模式的强调色；
   - 基于 iOS 26 / macOS 26 `MeshGradient` 构建 `AmbientArtworkBackground`（播放时平滑有机律动，暂停与开启「减弱动态效果」时自动静止），覆盖正在播放页、同步歌词、专辑/艺人/歌单详情页头图、macOS 菜单栏控制面板、引导页及 WidgetKit 桌面小组件，并可在设置页随时开关。
2. **macOS 键盘快捷键体系**：
   - 在 `PlayerStore` 新增相对快进/快退（`seekRelative`）、步进音量调节（`adjustVolume`）与记忆式静音切换（`toggleMute`）；
   - 通过 `MacCommandRouter` 与防输入法/文本框冲突的 `SpacebarShortcutMonitor` 实现完整的 macOS 快捷键体系（`Space` / `⌘P`、`⌘←/→`、`⌥⌘←/→`、`⌘↑/↓`、`⌥⌘↓`、`⇧⌘S/R/L/Q/D`、`⌘L`、`⌘1-4`、`⌘F`、`⌘N`、`⌘R`），并提供 `⌘/` 快捷键速查表（`KeyboardShortcutsSheet`）。
3. **iOS 分层触觉反馈**：
   - 新增语义化 `HapticFeedbackManager`，区分播放/暂停、切歌、红心收藏/取消、进度条拖拽起止、设备切换、危险移除与错误提示等不同触觉力度与波形，并支持在设置页独立开关。
4. **Liquid Glass 细节精修与微交互**：
   - 统一封装 `GlassEffectContainer` 光学融合控制组、`neoifyGlassCard` / `neoifyGlassPill` / `neoifyGlassCircle` 材质原语与 `PlayingEqualizerView` 动态音阶指示器，搭配封面播放缩放光晕、SF Symbols 替换/弹跳动效、数字过渡动画与 macOS 悬停微反馈。

### 第五阶段（已完成：Neoify 自托管后端与账号体系）
> [!NOTE]
> 本阶段 **5A / 5B / 5C / 5D** 均已实现并完成自动化测试验证（5B/5C/5D 待人工综合验收）。后端作为客户端的可选增强层，严禁托管用户 Spotify Token 或中转 Spotify 播放控制流量。

#### Phase 5A（已完成）：后端底座、Docker Compose 与 Neoify 账号体系
1. **自托管服务端脚手架（`backend/`）**：
   - 基于 Node.js 22 LTS + TypeScript + Hono + PostgreSQL 17 + Drizzle ORM 搭建单体 REST 服务，提供 `Dockerfile`、`docker-compose.yml`（`api` + `postgres` + 可选 `caddy` HTTPS profile）与 `.env.example`。
2. **账号与认证闭环**：
   - 支持 **邮箱 + 密码**（`crypto.scrypt`）注册/登录，以及 **Sign in with Apple**（客户端使用付费 Apple Developer 账号开启 `com.apple.developer.applesignin` Capability，后端通过 `jose` 校验 Apple 官方 JWKS `identityToken` 与 Bundle ID，绑定 `apple_sub`）。
   - 采用短效 Access JWT（15 分钟）+ 数据库可吊销 Refresh Token（30 天），支持登出、Token 轮换与 `GET /v1/auth/me`。
3. **客户端底座接入**：
   - `NeoifyCore` 新增 `Backend/` 模块（`BackendConfiguration`、`BackendAuthManager` actor 单飞刷新、`BackendAPIClient`），凭证统一存入 Keychain；设置页支持配置后端地址、邮箱登录与 Sign in with Apple。

#### Phase 5B（已完成）：长期听歌档案与歌单防丢快照
1. **端侧无感上报与后台历史回补（Scrobbling）**：
   - 在 `PlayerStore` 中挂载 `ScrobbleReporter`：曲目连续播放达到阈值（≥ 30 秒或 ≥ 50% 时长）后按真实 `progress_ms` 推进持续更新完整聆听时长（切歌、暂停、退后台均落盘更新），结合增量 `GET /v1/me/player/recently-played`（`user-read-recently-played`）自动补全锁屏、后台及其他设备期间的播放记录；后端支持按幂等键与同曲目播放时间窗口自动去重合并（保留最大 `listened_ms`）。
2. **个人音乐档案与统计**：
   - 提供按日/周/月/年维度的听歌时长、热力图、Top 曲目/艺人/专辑、单曲累计播放次数与“首次发现时间”统计视图。
3. **歌单防丢快照**：
   - 客户端按内容哈希增量上传歌单快照（`POST /v1/playlists/{spotify_id}/snapshots`），后端支持任意两版本 Diff 对比（标出新增、移除或疑似下架曲目）与 JSON/Markdown 导出。
   - 「我点赞的歌曲」由客户端通过 `GET /v1/me/tracks` 分页读取，按 Spotify 账号保存独立的快照历史，复用相同的去重、版本对比与导出流程。

#### Phase 5C（已完成）：跨设备同步与歌词增强中心
1. **轻量多端同步**：
   - 基于版本号 / `updated_at` 增量同步外观与交互偏好、常用 Connect 设备自定义别名、歌单置顶/分组，以及单曲个人笔记与时间戳书签。
2. **歌词增强中心**：
   - 后端代理并持久化缓存 LRCLIB 歌词结果，支持用户按曲目保存时间轴偏移校准（`offset_ms`）与自定义/双语翻译歌词，多端自动同步；后端未命中或未登录时无感回退直连 LRCLIB。

#### Phase 5D（已完成）：AI 音乐助手
1. **服务端统一 LLM 封装**：
   - 通过 OpenAI-Compatible 接口对接模型服务，模型地址与 API Key 全部托管在服务端 `.env`，客户端零密钥暴露。
2. **结合个人听歌档案的 AI 能力**：
   - **自然语言建单**：结合用户后端沉淀的 Top 艺人/常听曲风与听歌流水生成候选歌单草案，由客户端通过 Spotify 搜索精确匹配 URI 后预览并一键创建到 Spotify。
   - **曲目/专辑背景解读**：在详情页/歌词页展示创作背景、音乐风格与关联推荐，结果按 `spotify_uri` 在后端持久化缓存以控制 Token 消耗。

---

## 7. 编码规范与研发工作流

1. **视图与逻辑严格分离**：SwiftUI `View` 仅负责声明式渲染与用户意图转发，所有网络请求、防抖节流、时间戳插值与错误处理必须封装在 `NeoifyCore` 的 Service / Engine 中。
2. **协议抽象便于测试**：`HTTPClient`、`KeychainStoring`、`Clock` 等外部副作用均通过 `Sendable` 协议注入，严禁在业务模型内直接硬编码 `URLSession.shared` 单例而阻断单元测试。
3. **测试先行要求**：使用 Apple 原生 **Swift Testing**（`import Testing`、`@Test`、`#expect`）为 `NeoifyCore` 编写单元测试，新增或修改核心逻辑时需覆盖：
   - PKCE `S256` 编码正确性与单飞 Token 刷新并发安全；
   - 2026 版 JSON 响应（含字段缺失、`204` 空响应、`429` 限流体）解码测试；
   - `PlayerStore` 本地进度插值、乐观更新及失败回滚状态机。
4. **文档同步更新**：后续若扩展新模块（如搜索、专辑详情、第三方歌词源 LRCLIB、桌面 Widget 等）或调整工程结构，需同步更新本 `AGENTS.md`。
