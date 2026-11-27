# Neoify Self-Hosted Backend

Neoify 的可选自托管后端服务（Phase 5A：底座与账号体系）。采用 **Node.js 22 LTS + TypeScript + Hono + PostgreSQL 17 + Drizzle ORM**，以单机 `Docker Compose` 一键运行。

> **架构红线**：本后端仅作为可选增强层，**不代理 Spotify Web API 播放控制流量，不托管任何 Spotify OAuth Token**。

## 快速开始（Docker Compose）

```bash
cd backend
cp .env.example .env
# 编辑 .env，至少替换 POSTGRES_PASSWORD 与 JWT_ACCESS_SECRET（>= 32 位随机字符）
openssl rand -base64 48
```

### 1. 本地 / 内网 HTTP 启动
```bash
docker compose up -d --build
curl http://127.0.0.1:8787/health
```

### 2. 公网自动 HTTPS 启动（含 Caddy）
在 `.env` 中设置 `CADDY_DOMAIN=neoify.yourdomain.com` 并解析 DNS 后执行：
```bash
docker compose --profile https up -d --build
```

## 本地开发与测试

```bash
cd backend
npm install
npm run typecheck
npm test
```

## API 端点一览

### Phase 5A：账号与认证

| 方法 | 路径 | 鉴权 | 说明 |
| :--- | :--- | :--- | :--- |
| `GET` | `/health` | 无 | 服务健康检查、版本号及 Apple Sign In 可用状态 |
| `POST` | `/v1/auth/register` | 无 | 邮箱 + 密码注册（`crypto.scrypt`），签发 Access JWT + Refresh Token |
| `POST` | `/v1/auth/login` | 无 | 邮箱 + 密码登录 |
| `POST` | `/v1/auth/apple` | 无 | Sign in with Apple（`jose` 校验 Apple 官方 JWKS `identityToken` 与 `nonce`） |
| `POST` | `/v1/auth/refresh` | 无 | Refresh Token 轮换（含家族重放检测与自动吊销） |
| `POST` | `/v1/auth/logout` | 可选 Bearer | 吊销当前会话（传 `refreshToken`）或全部设备会话（`allDevices: true`） |
| `GET` | `/v1/auth/me` | Bearer JWT | 获取当前登录用户信息 |

### Phase 5B：长期听歌档案与歌单防丢快照

| 方法 | 路径 | 鉴权 | 说明 |
| :--- | :--- | :--- | :--- |
| `POST` | `/v1/scrobbles` | Bearer JWT | 批量幂等上报听歌流水（按 `user_id + idempotency_key` 自动去重） |
| `GET` | `/v1/scrobbles/stats` | Bearer JWT | 个人听歌档案统计（`period=day\|week\|month\|year\|all`，含热力图、Top 榜、首次发现时间） |
| `GET` | `/v1/scrobbles/recent` | Bearer JWT | 最近听歌流水（附带单曲累计播放次数与首次发现时间） |
| `GET` | `/v1/scrobbles/tracks/stats` | Bearer JWT | 单曲累计播放次数、听歌时长与首次发现时间查询 |
| `GET` | `/v1/playlists/snapshots` | Bearer JWT | 已备份歌单概览列表 |
| `POST` | `/v1/playlists/:spotifyId/snapshots` | Bearer JWT | 按 SHA-256 内容哈希增量上传歌单快照（内容无变化时自动去重） |
| `GET` | `/v1/playlists/:spotifyId/snapshots` | Bearer JWT | 查询某歌单全部历史快照版本 |
| `GET` | `/v1/playlists/:spotifyId/snapshots/diff` | Bearer JWT | 任意两版本 Diff（`?from=<id>&to=<id>`，含新增/移除/疑似下架曲目） |
| `GET` | `/v1/playlists/:spotifyId/snapshots/:snapshotId` | Bearer JWT | 获取指定快照完整曲目明细 |
| `GET` | `/v1/playlists/:spotifyId/snapshots/:snapshotId/export` | Bearer JWT | 导出快照（`?format=json\|markdown`） |

### Phase 5C：跨设备同步与歌词增强中心

| 方法 | 路径 | 鉴权 | 说明 |
| :--- | :--- | :--- | :--- |
| `GET` | `/v1/sync/state` | Bearer JWT | 拉取跨设备同步状态（偏好、设备别名、置顶歌单/分组、单曲笔记，支持 `sinceVersion` 增量判断） |
| `PUT` | `/v1/sync/state` | Bearer JWT | 乐观版本锁更新同步状态（冲突返回 `409 SYNC_VERSION_CONFLICT`） |
| `GET` / `PUT` / `DELETE` | `/v1/sync/notes` | Bearer JWT | 单曲个人笔记与时间戳书签读写删 |
| `GET` | `/v1/lyrics` | Bearer JWT | 后端 LRCLIB 缓存聚合 + 合并用户 `offset_ms`、自定义/双语歌词 |
| `PUT` / `DELETE` | `/v1/lyrics/override` | Bearer JWT | 保存或重置用户单曲时间轴偏移、自定义歌词与双语歌词 |

### Phase 5D：AI 音乐助手

| 方法 | 路径 | 鉴权 | 说明 |
| :--- | :--- | :--- | :--- |
| `GET` | `/v1/ai/status` | Bearer JWT | 查询服务端 AI 模型可用状态与当前模型名（零密钥暴露） |
| `POST` | `/v1/ai/playlist-draft` | Bearer JWT | 结合个人听歌档案自然语言生成候选歌单草案 |
| `POST` | `/v1/ai/insights` | Bearer JWT | 生成曲目/专辑创作背景、音乐风格与关联推荐（按 `spotify_uri + language` 持久化缓存） |
