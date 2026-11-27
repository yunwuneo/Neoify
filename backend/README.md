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

## Phase 5A API 端点一览

| 方法 | 路径 | 鉴权 | 说明 |
| :--- | :--- | :--- | :--- |
| `GET` | `/health` | 无 | 服务健康检查、版本号及 Apple Sign In 可用状态 |
| `POST` | `/v1/auth/register` | 无 | 邮箱 + 密码注册（`crypto.scrypt`），签发 Access JWT + Refresh Token |
| `POST` | `/v1/auth/login` | 无 | 邮箱 + 密码登录 |
| `POST` | `/v1/auth/apple` | 无 | Sign in with Apple（`jose` 校验 Apple 官方 JWKS `identityToken` 与 `nonce`） |
| `POST` | `/v1/auth/refresh` | 无 | Refresh Token 轮换（含家族重放检测与自动吊销） |
| `POST` | `/v1/auth/logout` | 可选 Bearer | 吊销当前会话（传 `refreshToken`）或全部设备会话（`allDevices: true`） |
| `GET` | `/v1/auth/me` | Bearer JWT | 获取当前登录用户信息 |
