# Lethe Push

从 Mac 菜单栏把文本、链接和代码片段发到 HarmonyOS NEXT 手机。服务端内置 SQLite 和 Web 控制台，可在局域网直接运行。手机开启应用时通过 WebSocket 实时收信，重新打开时会从服务器补同步。配置华为 Push Kit V3 后，服务端也能给离线手机发送系统通知。

## 局域网快速开始

需要 Node.js 22.5 或以上。Mac 菜单栏应用需要 macOS 14 或以上及 Swift 6。手机端使用 DevEco Studio 和 HarmonyOS NEXT API 12 或以上。

1. 在 Mac 启动服务端。

   ```bash
   cd server
   npm install
   npm run build
   npm start
   ```

   服务默认监听 `0.0.0.0:8787`。终端会显示 `CHANNEL_SECRET (SQLite)` 和可用的 `LAN` 地址。浏览器打开 `http://127.0.0.1:8787/`，粘贴密钥即可连接控制台、发送消息和生成 6 位配对码。

2. 在项目根目录构建并打开 Mac 菜单栏应用。

   ```bash
   bash macos/Scripts/build-app.sh
   open macos/dist/LethePush.app
   ```

   点击菜单栏纸飞机，在设置里输入 `http://127.0.0.1:8787` 和终端里的密钥，点「测试连接」「保存并连接」。用 `⌘⇧P` 打开发送面板，`⌘↩` 发送，或者点「发送剪贴板」。在设置里可以更换快捷键组合并开启开机启动。

3. 在 DevEco Studio 打开 `harmonyos/`，运行到模拟器或真机。手机和 Mac 连同一 Wi-Fi，在手机输入终端的 `LAN` 地址和 Mac 或 Web 控制台生成的 6 位配对码，点「配对码一键绑定」。允许系统通知后发送一条消息，手机收件箱和 Mac 的送达回执会随连接更新。配对码有效期 10 分钟，每个码可用一次。 [鸿蒙零基础操作指南](docs/HARMONYOS_BEGINNER_GUIDE.md)

## 发送与收信

- **双向互通**：支持 **Mac ↔ 鸿蒙手机 / 网页控制台** 互相推送文本、链接和代码片段。
- Mac 菜单栏面板内置「**收件箱 / 已发送**」切换：既可发送消息（支持标题、指定目标设备、阅后即焚、有效期与一键发送剪贴板），也可实时接收来自手机和网页的消息并触发 macOS 系统通知、自动回传已送达回执，支持一键复制、打开链接与阅后即焚解锁。
- 手机端顶部提供「**发送到电脑**」快捷输入栏；收件箱支持复制文本、打开正文里的 HTTP/HTTPS 链接、标为已读或删除。阅后即焚卡片仅显示摘要，主动解锁后才展示一次正文，退出页面或切走应用后清除明文。
- 手机默认在切到后台时暂停 WebSocket，回到前台后增量同步。设置里的后台保活会请求系统的数据传输长时任务，运行时长受系统控制。华为 Push Kit V3 适用于已启用服务且上报过 Push Token 的离线设备。 [协议与回执定义](docs/PROTOCOL.md)

## Docker Compose

在装有 Docker Compose 的主机上，在项目根目录运行。

```bash
docker compose up --build -d
docker compose logs lethe-push
```

SQLite 和自动生成的密钥保存在 `lethe-data` 命名卷中。用主机的局域网 IP 或 HTTPS 域名配置客户端。容器日志中检测到的 IP 属于容器网络。可将 `server/.env.example` 复制到项目根目录的 `.env` 来设置宿主端口 `PORT`、固定 `CHANNEL_SECRET` 或启用华为推送。公网使用 HTTPS/WSS，或让客户端与服务端通过同一个私有网络互通。 [VPS 与华为推送配置步骤](docs/HARMONYOS_BEGINNER_GUIDE.md#阶段二-使用公网服务和华为离线推送)

直接运行 Node 时，可将示例复制成 `server/.env`。`HOST`、`PORT` 和 `DB_PATH` 分别控制监听地址、端口和持久化文件路径。

## 验证

```bash
(cd server && npm install && npm run typecheck && npm run build && npm test)
(cd macos && swift test && swift build)
bash macos/Scripts/build-app.sh
(cd server && npm run verify:harmonyos)
docker compose config --quiet
```

服务端测试包含本地 HTTP、WebSocket、真实 SQLite 和模拟华为接口的 PS256 验签。鸿蒙校验覆盖 JSON/JSON5、资源引用、PNG 数据和 ArkTS 静态规则。安装运行和通知权限按上手指南在 DevEco Studio 的模拟器或真机中验证。图标可用 `python3 harmonyos/scripts/generate-icons.py` 重新生成。

| 目录或文件 | 内容 |
| --- | --- |
| [server](server/) | Node.js 服务端、内置 Web 控制台、华为推送适配器、集成测试与容器镜像 |
| [macos](macos/) | SwiftUI 菜单栏客户端、Swift 单元测试与 `.app` 构建脚本 |
| [harmonyos](harmonyos/) | HarmonyOS NEXT Stage 工程、ArkUI 页面、入口 Ability、资源与校验脚本 |
| [docs](docs/) | API 协议和鸿蒙从安装到真机离线推送的教程 |
| [docker-compose.yml](docker-compose.yml) | 服务与 SQLite 持久卷 |
