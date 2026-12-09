# Lethe Push — Mac 菜单栏 → 鸿蒙手机 多端消息推送方案

> 灵感与设计语言参考：[NameJaho/Lethe](https://github.com/NameJaho/Lethe)（极简、自托管、轻量无外部数据库、松柏绿视觉体系）。

---

## 1. 产品目标与核心体验

构建一套开箱即用、面向个人自托管且对**鸿蒙零基础开发者友好**的多端即时消息推送应用 **Lethe Push**：

1. **macOS 菜单栏客户端 (`macos/`)**
   - 常驻 macOS 顶部菜单栏（`LSUIElement = true`，不占 Dock）。
   - 支持点击图标或全局快捷键（`⌘⇧P`）秒开弹窗，输入框自动聚焦。
   - **一键发送**（`⌘ + Enter` 或按钮）将文本/链接/代码片段即时推送到鸿蒙手机；支持**一键推送当前剪贴板**。
   - 继承 Lethe 的实用能力：可选标题、可选**阅后即焚**、可选**过期时间**（永不过期 / 10 分钟 / 1 小时 / 1 天 / 7 天）、最近发送历史与**送达/已读状态回执**。
2. **鸿蒙手机端 (`harmonyos/`)**
   - 基于 **HarmonyOS NEXT（API 12+ / Stage 模型 / ArkTS + ArkUI / Hvigor）** 标准工程，使用 **DevEco Studio** 打开即可在模拟器或真机运行。
   - 收到推送后展示系统通知栏提醒，并在收件箱中支持**一键复制**、**自动识别链接一键打开**、**阅后即焚解锁查看**、**下拉刷新与自动补同步**。
3. **自托管推送服务端 + 内置 Web 控制台 (`server/`)**
   - 延续 Lethe 技术路线：**Node.js (>=22.5) + TypeScript + 内置 `node:sqlite` (WAL)**，零外部数据库依赖，支持 **Docker Compose 一条命令部署**，也支持在 Mac 本机直接启动进行局域网联调。
   - 内置轻量 Web 控制台（延续 Lethe `#F6F7F4` / `#176F54` 视觉风格），可在浏览器快速测试发消息、查看收件箱、生成 **6 位临时配对码**、查看本机局域网地址与在线设备。

---

## 2. 核心架构：双通道推送（零基础立即可用 + 进阶离线强推）

HarmonyOS NEXT 对后台功耗管控严格，同时华为官方 Push Kit 需要开发者实名、AGC 配置与服务账号密钥。为了让零基础用户在 **第 1 天无需等待任何华为审核** 就能跑通完整体验，同时保留生产级杀后台离线推送能力，采用**双通道推送架构**：

```text
┌─────────────────────────┐          HTTP POST /api/messages          ┌───────────────────────────────┐
│   macOS 菜单栏 App       │ ───────────────────────────────────────► │      Lethe Push Server        │
│  (SwiftUI MenuBarExtra) │ ◄─────────────────────────────────────── │  Node.js + node:sqlite + WS   │
└─────────────────────────┘      WebSocket 状态回执 / 在线设备同步      └───────────────┬───────────────┘
                                                                                      │
                                                 ┌────────────────────────────────────┴────────────────────────────────────┐
                                                 │                                                                         │
                                                 ▼  通道 A（默认开箱即用，零审核）                                               ▼  通道 B（可选进阶，杀后台离线推送）
                                   WebSocket 实时长连接 + HTTP 增量同步                                              Huawei Push Kit V3 REST API
                                 (@kit.NetworkKit + @kit.NotificationKit)                                        (Service Account PS256 JWT)
                                                 │                                                                         │
                                                 └────────────────────────────────────┬────────────────────────────────────┘
                                                                                      ▼
                                                                      ┌───────────────────────────────┐
                                                                      │     HarmonyOS NEXT 手机端      │
                                                                      │   ArkTS + ArkUI (API 12+)     │
                                                                      │  系统通知 / 一键复制 / 链接打开  │
                                                                      └───────────────────────────────┘
```

### 通道策略
- **通道 A（默认必选，开箱即用）**：
  - 鸿蒙端通过 `@kit.NetworkKit` 的 `webSocket` 维持实时连接（带心跳与指数退避重连），收到消息立即通过 `@kit.NotificationKit` (`notificationManager.publish`) 发布本地系统横幅通知并刷新列表。
  - 若手机离线或 App 被系统挂起/杀死，消息持久化在服务端 SQLite；下次打开 App 时在 `onForeground` / 启动阶段自动按 `afterSeq` 增量拉取所有未收消息，**绝不漏消息**。
  - 可选提供“后台保活开关”（`@kit.BackgroundTasksKit` `DATA_TRANSFER` 长时任务），并在 UI 清楚说明用途与系统限制。
- **通道 B（可选进阶，代码已完整内置）**：
  - 服务端内置 **Huawei Push Kit V3 Adapter** (`server/src/huawei-push.ts`)：
    - 使用 HarmonyOS NEXT 官方要求的 **V3 API**：`POST https://push-api.cloud.huawei.com/v3/{projectId}/messages:send`。
    - 使用 **Service Account JWT 鉴权**（Node 内置 `node:crypto` 实现 **PS256 / RSASSA-PSS + SHA-256** 签名并缓存令牌，不依赖已废弃的旧版 OAuth2.0）。
    - 请求头携带 `Authorization: Bearer <jwt>`、`Content-Type: application/json`、`push-type: 0`，消息体包含标准 `payload.notification` 与 `clickAction` (`actionType: 0`, `data: { messageId }`)。
  - 鸿蒙端通过 `@kit.PushKit` (`pushService.getToken()`) 尝试获取 Push Token 并上报服务端；若未配置 AGC，优雅捕获错误并降级到通道 A，不崩溃，仅在设置页显示当前推送通道状态。

---

## 3. 统一目录结构

```text
.
├── PLAN.md
├── README.md
├── docker-compose.yml
├── docs/
│   ├── PROTOCOL.md
│   └── HARMONYOS_BEGINNER_GUIDE.md
├── server/
│   ├── package.json
│   ├── tsconfig.json
│   ├── Dockerfile
│   ├── .env.example
│   ├── src/
│   │   ├── index.ts
│   │   ├── config.ts
│   │   ├── db.ts
│   │   ├── auth.ts
│   │   ├── ws.ts
│   │   ├── huawei-push.ts
│   │   ├── routes.ts
│   │   ├── rate-limit.ts
│   │   └── web-ui.ts
│   └── test/
│       └── server.test.ts
├── macos/
│   ├── Package.swift
│   ├── Scripts/
│   │   └── build-app.sh
│   ├── Sources/LethePushMac/
│   │   ├── LethePushApp.swift
│   │   ├── Models/PushModels.swift
│   │   ├── Services/
│   │   │   ├── SettingsStore.swift
│   │   │   ├── PushAPIClient.swift
│   │   │   ├── WebSocketClient.swift
│   │   │   └── HotKeyManager.swift
│   │   └── Views/
│   │       ├── MenuBarPopoverView.swift
│   │       ├── ComposerView.swift
│   │       ├── HistoryListView.swift
│   │       ├── SettingsView.swift
│   │       └── Theme.swift
│   └── Tests/LethePushMacTests/
│       └── PushModelsTests.swift
└── harmonyos/
    ├── build-profile.json5
    ├── oh-package.json5
    ├── hvigorfile.ts
    ├── hvigor/hvigor-config.json5
    ├── AppScope/
    │   ├── app.json5
    │   └── resources/base/
    │       ├── element/string.json
    │       └── media/app_icon.png
    └── entry/
        ├── build-profile.json5
        ├── oh-package.json5
        ├── hvigorfile.ts
        └── src/main/
            ├── module.json5
            ├── resources/base/
            │   ├── profile/main_pages.json
            │   ├── element/string.json
            │   ├── element/color.json
            │   └── media/
            └── ets/
                ├── entryability/EntryAbility.ets
                ├── model/PushModels.ets
                ├── services/
                │   ├── PreferencesService.ets
                │   ├── HttpService.ets
                │   ├── WebSocketService.ets
                │   ├── NotificationService.ets
                │   ├── PushKitService.ets
                │   ├── BackgroundKeepAliveService.ets
                │   └── PushRepository.ets
                └── pages/
                    ├── Index.ets
                    └── SettingsPage.ets
```

---

## 4. 协议与数据模型规范

### 4.1 鉴权与配对
- 服务端使用 `CHANNEL_SECRET` 环境变量；若未设置，首次启动自动生成高熵密钥并持久化到 SQLite `app_meta` 表，启动日志中清晰打印（方便零配置开箱使用）。
- 所有 `/api/*`（`/api/health` 与 `/api/pairing/claim` 除外）通过 `Authorization: Bearer <CHANNEL_SECRET>` 鉴权（使用 `crypto.timingSafeEqual`）。
- 支持 **6 位临时配对码**：
  - `POST /api/pairing`（需鉴权）：生成 10 分钟有效的 6 位数字配对码。
  - `POST /api/pairing/claim`（限流，免提前输入长密钥）：提交 `{ code, deviceId, name, platform }` 换取 `{ channelSecret, device }`，让手机端只需输 6 位数字即可完成绑定。

### 4.2 SQLite 表结构 (`node:sqlite`, WAL 模式)
- `app_meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)`
- `devices (id TEXT PRIMARY KEY, name TEXT NOT NULL, platform TEXT NOT NULL, pushToken TEXT, pushProvider TEXT, lastSeenAt TEXT NOT NULL, createdAt TEXT NOT NULL)`
- `messages`:
  - `seq INTEGER PRIMARY KEY AUTOINCREMENT`
  - `id TEXT UNIQUE NOT NULL`
  - `title TEXT`
  - `content TEXT NOT NULL`（阅后即焚被读取后清空为 `""`）
  - `contentType TEXT NOT NULL DEFAULT 'text'` (`'text' | 'url'`)
  - `senderDeviceId TEXT`
  - `senderName TEXT NOT NULL DEFAULT 'Mac'`
  - `targetDeviceId TEXT`（`NULL` 表示推送给全部接收设备）
  - `burnAfterRead INTEGER NOT NULL DEFAULT 0`
  - `expiresAt TEXT`（`NULL` 表示永不过期）
  - `deliveredAt TEXT`
  - `readAt TEXT`
  - `burnedAt TEXT`
  - `createdAt TEXT NOT NULL`
- `pairing_codes (code TEXT PRIMARY KEY, expiresAt TEXT NOT NULL, usedAt TEXT, createdAt TEXT NOT NULL)`

### 4.3 REST API 列表
- `GET /api/health` -> `{ ok, version, huaweiPushEnabled, onlineDevices, lanUrls, serverTime }`
- `POST /api/pairing` -> `{ code, expiresAt }`
- `POST /api/pairing/claim` -> `{ channelSecret, device }`
- `POST /api/devices/register` -> 注册/更新设备
- `GET /api/devices` -> 列出已注册设备及实时 `online` 状态
- `POST /api/devices/push-token` -> 上报/更新鸿蒙 Push Kit Token
- `POST /api/messages` -> 创建并推送消息，返回 `{ message, delivery: { websocketDeliveredCount, huaweiPushAttempted, huaweiPushSucceeded, huaweiPushErrors } }`
- `GET /api/messages?afterSeq=0&limit=50&includeBurned=false` -> 拉取未过期消息列表。注意：**对于未读的 `burnAfterRead=true` 消息，列表接口返回 `locked: true` 且隐藏 `content`（返回空串），必须由接收端主动调用 `POST /api/messages/:id/read` 解锁读取一次并销毁，防止自动同步导致消息被静默烧毁！**
- `POST /api/messages/:id/ack` -> 标记已送达并广播 `message:status`
- `POST /api/messages/:id/read` -> 标记已读；若是阅后即焚则原子性返回明文一次并清空数据库内容 + 置 `burnedAt`；广播 `message:status`
- `DELETE /api/messages/:id` -> 删除消息并广播 `message:deleted`

### 4.4 WebSocket 事件 (`/ws?token=...&deviceId=...&platform=...&name=...`)
- Server → Client：
  - `connected`: `{ type, deviceId, latestSeq, devices }`
  - `message:new`: `{ type, message }`（若 `burnAfterRead=true` 同样按 locked 摘要下发，点击查看时调用 `/read`）
  - `message:status`: `{ type, id, deliveredAt, readAt, burnedAt }`
  - `message:deleted`: `{ type, id }`
  - `devices:updated`: `{ type, devices }`
  - `pong`: `{ type, ts }`
- Client → Server：
  - `ping`: `{ type: "ping", ts }`
  - `ack`: `{ type: "ack", messageId }`

---

## 5. 视觉与交互规范（延续 Lethe 风格）

- **配色体系**：
  - Canvas / Background: `#F6F7F4`（浅色）/ `#141815`（深色适配）
  - Card / Panel: `#FFFFFF` / `#1D231F`
  - Primary Pine Green: `#176F54`（Hover/Strong `#0F563F`，Soft `#E6F3EE`）
  - Ink / Primary Text: `#1F251F`；Muted: `#656D65`；Border: `#D8DED4`
  - Burn-After-Read Amber: `#9B5D06`（Soft `#FFF4DF`）
  - Danger: `#A73737`（Soft `#FFF0F0`）
- **交互细节**：
  - Mac 菜单栏弹窗宽度约 `380pt`、高度自适应，支持一键“发送剪贴板”、`⌘+Enter` 发送、发送成功后轻提示并保留最新历史与送达勾号。
  - 鸿蒙端采用清晰卡片流 + 顶部连接状态胶囊 + 底部操作栏（一键复制 / 打开链接 / 解锁阅后即焚 / 删除）。

---

## 6. 零基础鸿蒙上手文档要求 (`docs/HARMONYOS_BEGINNER_GUIDE.md`)

面向完全没写过鸿蒙代码的开发者，用通俗中文按步骤写清楚：
1. 在 Mac 上下载安装 **DevEco Studio** 与配置 HarmonyOS SDK。
2. 打开 `harmonyos/` 目录并等待 Hvigor 同步完成。
3. 两种运行方式对比与步骤：
   - **模拟器运行**（最快验证 UI 与推送）
   - **华为真机运行**（开启开发者模式 + USB 调试 + 登录华为账号使用 **自动签名 Automatically generate signature**）
4. **阶段一（5 分钟跑通局域网推送）**：启动本地 Server + 打开 Mac 菜单栏 App + 手机连同一 Wi-Fi 输入局域网地址与 6 位配对码 → 立刻互推！
5. **阶段二（进阶公网与杀后台推送）**：VPS Docker Compose / Tailscale 部署，以及如何在华为 AppGallery Connect (AGC) 开通 Push Kit V3、下载服务账号 JSON 密钥并填入 `.env`。

---

## 7. 验证与验收标准

1. **服务端**：`npm run typecheck`、`npm run build`、`npm test` 全绿（覆盖鉴权、配对码、消息发送、WS 实时推送与 ACK、离线增量同步、阅后即焚原子性、TTL 过期、Huawei Push Kit V3 PS256 JWT 签发与 payload 格式测试）。
2. **macOS 客户端**：`swift test` 与 `swift build` 零错误通过；执行 `macos/Scripts/build-app.sh` 成功生成可运行的 `LethePush.app`（含正确 `Info.plist` 与 `LSUIElement=true`）。
3. **鸿蒙客户端**：所有 `.json` / `.json5` 文件语法合法，所有资源引用 (`$string`/`$color`/`$media`/`$profile`) 完整且图标为合法 PNG，所有 `.ets` 文件严格遵守 HarmonyOS NEXT API 12+ ArkTS 规范（无 `any`、无 `var`、无隐式 `unknown`、所有 `@kit.*` 导入与官方 API 12+ 签名一致）。
