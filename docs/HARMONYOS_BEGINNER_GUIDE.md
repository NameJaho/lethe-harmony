# 在 Mac 上运行第一个 HarmonyOS NEXT 应用

Lethe Push 的手机应用可以先在模拟器中试用，然后装到自己的华为手机。第一次联调只需要能互通的局域网、一个运行中的 Node 服务和一个 6 位配对码。

## 1. 安装 DevEco Studio

1. 在 Mac 的 Apple 菜单打开「关于本机」，确认是 Apple 芯片还是 Intel。下载当前稳定版 DevEco Studio 对应的 macOS 安装包，把应用拖进「应用程序」。 [DevEco Studio 下载](https://developer.huawei.com/consumer/cn/deveco-studio/)
2. 打开 IDE，按向导安装或启用配套 HarmonyOS SDK、Node.js、ohpm 和 Hvigor。SDK 选择 HarmonyOS NEXT（API 12 或以上），以 IDE 提供的匹配版本为准。IDE 自带的 Node 工具链用于构建鸿蒙应用，运行 Lethe Push 服务端还需要终端上的 Node.js 22.5 或以上。
3. 选择 **Open**，打开本仓库的 `harmonyos/` 文件夹。目录里有 `build-profile.json5` 和 `entry/`。等 Hvigor 同步完成，运行配置选择 `entry`。构建工具报 SDK 或 ohpm 路径问题时，先在 IDE 的 **Settings → SDK Manager** 和 **Build Tools** 里补齐工具，再执行 **Sync Project**。

## 2. 选模拟器或真机

| 方式 | 适合验证 | 需要准备 |
| --- | --- | --- |
| 本地手机模拟器 | 页面、配对、前台 WebSocket、下拉补同步 | IDE 可用的 Phone 模板与 HarmonyOS NEXT 镜像 |
| 华为真机 | 局域网、通知、点击定位、剪贴板、后台和华为 Push Kit | HarmonyOS NEXT 手机、华为账号、支持数据传输的 USB 线 |

### 在模拟器运行

1. 打开 **Tools → Device Manager**，在提供本地模拟器的版本中选择 **Local Emulator**，安装 API 12 或以上的 Phone 镜像，创建并启动模拟器。等桌面出现后，在工具栏设备下拉框选择模拟器，点 **Run ▶**。
2. 模拟器安装并打开 Lethe Push 后，用模拟器浏览器访问 Mac 的 `http://<局域网 IP>:8787/api/health`。看到 `"ok": true` 就可以配对。模拟器里的 `127.0.0.1` 指模拟器自身。云设备需要能路由到你的服务器，可用本地模拟器或真机完成私有网络联调。 [DevEco 模拟器](https://developer.huawei.com/consumer/cn/doc/doccenter-deveco-studio/ide-emulator)

### 在华为真机运行

1. 手机进入「设置 → 关于手机」，连续点「版本号」直到提示已进入开发者模式。再进入「系统和更新 → 开发人员选项」，打开「USB 调试」。连接 Mac 时，手机解锁并允许本机的 USB 调试授权。
2. 用个人华为账号登录 DevEco Studio。首次使用开发者服务时，按界面完成账号认证。选择 **File → Project Structure → Project → Signing Configs**，勾选 **Automatically generate signature**。选择连接的手机并应用，等待 IDE 生成调试签名。账号或设备选项因版本而异，可以从签名配置页打开 IDE 提供的引导。 [自动签名说明](https://developer.huawei.com/consumer/cn/doc/doccenter-deveco-studio/ide-signing-auto)
3. 工具栏选已连接的手机和 `entry`，点 **Run ▶**。手机会看到 Lethe Push 应用。设备未出现时，优先确认手机已解锁、USB 授权弹窗已确认、数据线支持传输。在 IDE 的 Device Manager 中可刷新连接。

## 阶段一 5 分钟跑通局域网推送

1. 在 Mac 的终端进入项目根目录，启动服务。

   ```bash
   cd server
   npm install
   npm run build
   npm start
   ```

   保持终端运行。从日志找到同一 Wi-Fi 的 `LAN | http://192.168.…:8787` 和 `CHANNEL_SECRET (SQLite)`。手机连同一 Wi-Fi，用浏览器打开该 LAN 地址后接 `/api/health`。如果打不开，检查 macOS 是否允许 Node 接收入站连接，确认网络没有开启访客隔离，并核对 IP 所用的网卡。默认监听所有网卡。

2. 新开一个终端，在项目根目录构建并打开菜单栏应用。

   ```bash
   bash macos/Scripts/build-app.sh
   open macos/dist/LethePush.app
   ```

   点击右上角的纸飞机，在设置填 `http://127.0.0.1:8787` 和日志里的密钥，点「测试连接」再点「保存并连接」，然后点「生成 6 位配对码」。也可以在 Mac 浏览器打开 `http://127.0.0.1:8787/`，连接后从 Web 控制台生成。

3. 手机打开 Lethe Push，填日志中的 LAN 地址、设备名称和 6 位码。点「测试连接」确认网络可达，再点「配对码一键绑定」。系统询问时允许通知。配对码十分钟内可用一次。过期后在 Mac 生成新码即可。
4. 保持手机停在收件箱，Mac 用 `⌘⇧P` 打开菜单栏应用，输入「来自 Mac 的第一条消息」，按 `⌘↩`。手机应看到卡片并发布系统通知。复制消息或点「标为已读」，Mac 会显示已读回执。测试打开链接可另发一条 `https://example.com/`。
5. 再试一次离线与阅后即焚。先让手机回桌面，Mac 发送一条普通消息和一条阅后即焚消息。重新打开手机应用，等补同步完成。阅后即焚卡片在点「解锁查看」前没有正文。解锁并点「完成」后，Mac 显示已焚毁。

如果收件箱有消息但系统横幅未出现，在手机应用设置中点「请求权限」，再到系统通知设置检查 Lethe Push 的通知权限和提醒方式。离线期间服务端继续保存有效消息，手机再次打开时即可同步。

## 阶段二 使用公网服务和华为离线推送

### 部署到 VPS

1. 安装 Docker Engine 和 Docker Compose。把项目文件放到 VPS，在项目根目录运行 `docker compose up --build -d`，用 `docker compose logs lethe-push` 查看启动结果和首次生成的密钥。SQLite 和密钥存放在命名卷中。
2. 若用域名，从 HTTPS 反向代理转发服务端的 HTTP 和 `/ws` 升级请求。把根目录 `.env` 中的 `LETHE_PUSH_BIND_ADDRESS` 设成 `127.0.0.1`，让同机反向代理接入，可用自己的域名测试 `/api/health`。在 Mac 和手机填最终的 `https://...` 地址，再生成并认领配对码。
3. 如果 Mac 和手机都已有通往私有网络的路由，也可用 Tailscale 或已有的子网路由来访问 VPS。用手机浏览器打开完整健康接口确认互通，再绑定。保护 `.env`、密钥文件和 SQLite 卷，备份时一起保存。 [Docker Compose 配置](../docker-compose.yml) · [接口与 WebSocket](PROTOCOL.md)

### 开通华为 Push Kit

1. 在 AppGallery Connect 创建 HarmonyOS 应用，并在对应项目开通 Push Kit。应用的包名需与 `harmonyos/AppScope/app.json5` 的 `bundleName` 一致。自己创建项目时可以把示例包名改成你注册的唯一包名，再同步工程和重新签名。按 AGC 指引登记当前应用签名指纹，使用真机安装该构建。 [AGC 开通推送服务](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/push-config-setting)
2. 在华为开发者联盟 **API Console** 的同一个项目创建用于推送服务 API 的**服务账号密钥**并下载 JSON。在 AGC 项目设置中核对 `project_id`。密钥文件中应有 `project_id`、`key_id`、`sub_account` 和 PEM `private_key`。服务端用这些字段直接生成 PS256 JWT。 [服务账号密钥与 JWT](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/push-jwt-token)
3. 如使用 VPS Compose，将配置填到项目根目录的私有 `.env`。把实际下载的 JSON 压成一行，用单引号包住整行值，保留私钥里的 JSON 转义 `\n`。`HUAWEI_PROJECT_ID` 可以从密钥读出，显式填写时必须一致。

   ```dotenv
   HUAWEI_PUSH_ENABLED=true
   HUAWEI_PROJECT_ID=你的项目ID
   HUAWEI_SERVICE_ACCOUNT_JSON='{"project_id":"你的项目ID","key_id":"实际ID","sub_account":"实际子账号","private_key":"实际PEM"}'
   ```

   直接用 Node 运行时，可在 `server/.env` 设置 `HUAWEI_SERVICE_ACCOUNT_FILE=/绝对路径/你的服务账号.json`。Compose 也可用文件路径，把文件只读挂载到容器再填该容器路径。密钥持有人可使用该服务账号，勿上传仓库。
4. 重新运行 `docker compose up -d` 使配置生效，确认 `/api/health` 的 `huaweiPushEnabled` 为 `true`。在真机 Lethe Push 设置点「重新检查 Push Token」，看到「已上报 Push Token」后把 App 退出或清掉后台，再由 Mac 发一条测试。点击华为通知应打开收件箱并定位到对应消息。默认通知分类为 `MARKETING`，系统可以静默入通知中心。有其他分类权益时可配置 `HUAWEI_NOTIFICATION_CATEGORY`。
5. 若 Push Token 获取失败，在 AGC 核对包名、签名指纹和服务开关。若服务器返回华为业务错误，从服务器的发送响应读取错误码并检查项目权限。实时 WebSocket 和 HTTP 补同步可继续使用。 [Push Token 端侧文档](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/push-get-token) · [V3 响应码](https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/push-scenariozed-api-response)

## 阶段三 通过 AGC「邀请测试」发布测试链接（免备案，手机点开安装）

纯血鸿蒙（HarmonyOS NEXT）不允许直接把 `.hap` 文件放网盘或网页里侧载安装；如果你想脱离数据线、生成一个类似 TestFlight 的**测试链接**发给手机直接安装试用，可以使用华为 AGC 的**邀请测试**（个人开发者实名即可，**不需要 APP 备案与软著**）：

1. **修改为自己的唯一包名**：打开 `harmonyos/AppScope/app.json5`，将 `bundleName` 改成你在 AGC 注册的唯一包名（例如 `com.你的标识.lethepush`），然后点击 DevEco Studio 的 **Sync Project**。
2. **申请发布证书与发布 Profile（Release）**：
   - 登录 [AppGallery Connect (AGC)](https://developer.huawei.com/consumer/cn/service/josp/agc/index.html)，在「用户与访问 → 证书管理」申请**发布证书（`.cer`）**，在「项目 → 应用 → Profile 管理」申请该应用的**发布 Profile（`.p7b`）**。
   - 在 DevEco Studio 打开 **File → Project Structure → Project → Signing Configs**，填入你的 `.p12` 密钥库、`.cer` 发布证书和 `.p7b` 发布 Profile（建议新建一个 `release` 签名配置）。
3. **打包 `.app` 发布包**：
   - 在 DevEco Studio 顶部菜单选择 **Build → Build Hap(s)/APP(s) → Build APP(s)**。
   - 构建完成后，在 `harmonyos/build/outputs/default/` 目录下找到生成的签名 `.app` 文件。
4. **创建邀请测试并生成测试链接**：
   - 在 AGC 进入你的应用 → **分发 → 邀请测试**（或测试版本管理）。
   - 上传 `.app` 安装包，创建测试用户组：可以**直接添加你自己的华为账号（手机号/邮箱）**，或勾选开启 **公开链接**（无需提前收集测试者账号）。
   - 提交邀请测试审核（通常几小时～1 个工作日内完成）。
5. **手机点开链接一键安装**：
   - 审核通过后，复制 AGC 生成的邀请测试链接发到华为手机打开（或在手机上打开 **华为应用市场 → 我的 → 测试 / 应用尝鲜**）。
   - 登录被邀请的华为账号，即可直接下载安装试用，后续每次发新版也能在手机上直接更新，并可顺带验证上面的 **华为 Push Kit V3 离线推送**。
