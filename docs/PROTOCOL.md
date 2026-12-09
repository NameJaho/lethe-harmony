# Lethe Push 协议

REST 使用 UTF-8 JSON，时间字段为 UTC ISO 8601 字符串，未设值用 `null`。服务端默认使用端口 `8787`。客户端可以从健康接口或启动日志获取服务端检测到的 LAN 地址。

## 鉴权、配对和设备

除 `GET /api/health` 和 `POST /api/pairing/claim` 外，所有 REST 接口都需要 `Authorization: Bearer <CHANNEL_SECRET>`。未设置环境变量时，服务端生成 32 字节随机密钥，在 SQLite 的 `app_meta` 表持久化，并在启动时打印。所有持有同一密钥的设备共享读写权限。`deviceId`、`senderDeviceId` 和 `targetDeviceId` 用于路由和筛选。

| 方法和路径 | 请求 | 成功响应 |
| --- | --- | --- |
| `GET /api/health` | 无 | `200`，`{ ok, version, huaweiPushEnabled, onlineDevices, lanUrls, serverTime }` |
| `POST /api/pairing` | 无 | `201`，`{ code, expiresAt }`，`code` 是保留前导零的 6 位字符串 |
| `POST /api/pairing/claim` | `{ code, deviceId, name, platform }` | `200`，`{ channelSecret, device }` |
| `POST /api/devices/register` | `{ deviceId, name, platform }` | `200`，`{ device }` |
| `GET /api/devices` | 无 | `200`，`{ devices }` |
| `POST /api/devices/push-token` | `{ deviceId, pushToken, pushProvider: "huawei" }` | `200`，`{ device }`。设备须已注册为 `harmonyos` |

`platform` 取 `macos`、`harmonyos` 或 `web`。设备 ID 可使用英文字母、数字、点、下划线和短横线，长度为 1–128。设备对象包含 `id`、`name`、`platform`、`pushProvider`、`lastSeenAt`、`createdAt` 和 `online`。存在有效 WebSocket 会话即为在线，设备列表只显示推送提供商名称。

配对码在生成后 10 分钟内可用一次，认领和设备注册在同一事务完成。无效、过期或用过的码返回 `404`。创建配对码每来源 IP 每分钟最多 20 次。认领每来源 IP 每 10 分钟最多 10 次。超出返回 `429` 及以秒为单位的 `Retry-After`。来源取服务端 TCP 对端地址，反向代理下由同一代理转发的请求共享额度。

## 消息

| 方法和路径 | 行为 |
| --- | --- |
| `POST /api/messages` | 保存并投递消息。`201` 返回 `{ message, delivery }` |
| `GET /api/messages?afterSeq=0&limit=50&includeBurned=false` | 增量读取。`200` 返回 `{ messages }` |
| `POST /api/messages/:id/ack` | 记录首个送达时间，可重复调用。`200` 返回 `{ id, deliveredAt, readAt, burnedAt }` |
| `POST /api/messages/:id/read` | 记录首个已读时间，必要时同时写送达；`200` 返回 `{ message }` |
| `DELETE /api/messages/:id` | 删除消息，成功时返回 `204` 和空正文 |

创建消息示例。

```json
{
  "content": "https://example.com/",
  "title": "稍后在手机上打开",
  "senderDeviceId": "mac-work",
  "senderName": "工作 Mac",
  "targetDeviceId": null,
  "burnAfterRead": false,
  "expiresInSeconds": 3600
}
```

`content` 必填，最多 64 KiB UTF-8。`title` 最多 200 字符，其他字段可省略。可显式传 `contentType: "text"` 或 `"url"`，默认由服务判断整段内容是否为 HTTP/HTTPS URL。`targetDeviceId` 为空时广播，已注册 ID 用于单设备投递。广播跳过发送设备。可传正整数 `expiresInSeconds` 或未来的 `expiresAt`，省略即永不过期。

消息包含 `seq`、`id`、`title`、`content`、`contentType`、`senderDeviceId`、`senderName`、`targetDeviceId`、`burnAfterRead`、`locked`、`expiresAt`、`deliveredAt`、`readAt`、`burnedAt`、`createdAt`。所有时间保持各自第一次写入的值。对广播，以任一接收设备的首个 ACK 或已读为全局回执。`delivery` 中的 `websocketDeliveredCount` 是已排队的设备数，`huaweiPushAttempted` 和 `huaweiPushSucceeded` 分别是尝试和服务商已受理的数量，`huaweiPushErrors` 是失败摘要数组。

### 分页与断线恢复

- `afterSeq` 的条件是 `seq > afterSeq`，默认升序，`limit` 范围 1–200。客户端处理完一页后将最大 `seq` 用作下次起点，直至页面不足 `limit`。过期、删除、筛选与焚毁会造成序号跳跃。
- 客户端同时使用 WebSocket 时以消息 `id` 去重，仅由处理过的 HTTP 增量页推进游标。WebSocket 的 `latestSeq` 用于描述服务端水位。
- `deviceId` 筛出广播及发给指定设备的消息，排除该设备自己发送的消息。`senderDeviceId` 筛出指定发送者的消息，`order=desc` 用于近期历史。
- `ids=<id1>,<id2>` 只查指定 ID，最多 50 个。可与 `deviceId`、`includeBurned=true` 联用校正断线期间的删除与回执。恢复收件箱时先重新核对已缓存消息，再继续按 `afterSeq` 拉取新消息。

### 阅后即焚与 TTL

未解锁的阅后即焚消息在列表、创建响应和 `message:new` 中返回 `locked: true`、`content: ""`。通知使用固定摘要。接收客户端只在用户明确点解锁时调用 `/read`。第一次调用在事务中写入 `readAt`、`burnedAt` 并清空 SQLite 正文，响应返回一次明文和 `locked: false`。并发调用中只有一个能得到明文，后续返回 `410`。需要保留回执时传 `includeBurned=true`，此时焚毁消息只包含摘要和时间。

TTL 到期后，读取、ACK 和删除都返回 `404`，列表也立即排除该消息。服务端每 30 秒清理过期行，广播 `message:deleted`。删除操作在整个频道内生效。阅后即焚的单次读取约束由 API 保证，接收者仍可在解锁页复制。

## WebSocket

连接 `/ws?token=<secret>&deviceId=<id>&platform=<platform>&name=<name>`。字段须做 URL 编码。服务升级连接时注册设备，同一设备有多条连接时在线计数仍按设备去重。HTTPS 前端使用 `wss://`。

| 方向 | 事件 | 字段 |
| --- | --- | --- |
| 服务端 → 客户端 | `connected` | `deviceId`、`latestSeq`、`devices` |
| 服务端 → 客户端 | `message:new` | `message`，与 REST 的正文可见规则一致 |
| 服务端 → 客户端 | `message:status` | `id`、`deliveredAt`、`readAt`、`burnedAt` |
| 服务端 → 客户端 | `message:deleted` | `id` |
| 服务端 → 客户端 | `devices:updated` | `devices` |
| 服务端 → 客户端 | `pong` | `ts`，原样返回 |
| 客户端 → 服务端 | `ping` | `ts`，毫秒时间戳 |
| 客户端 → 服务端 | `ack` | `messageId` |

每个事件均有 `type` 字段。断开后重连并执行 HTTP 补同步。反向代理日志应避免记录 WebSocket URL 的查询部分，令牌就在该查询中。

## 华为 Push Kit V3

`HUAWEI_PUSH_ENABLED=true` 时，没能经 WebSocket 投递且上报过 Token 的鸿蒙设备会收到 V3 通知尝试。使用华为服务账号键中的 `key_id`、`sub_account` 和 `private_key` 签发 PS256 JWT。JWT 的 `aud` 使用华为文档指定值，直接置于推送请求的 Bearer 头。推送含 `push-type: 0`、`payload.notification`、`target.token`、`clickAction: { actionType: 0, data: { messageId } }`。成功受理仍由客户端随后同步和回 ACK。 [V3 请求结构](https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/push-scenariozed-api-request-struct) · [服务账号 JWT](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/push-jwt-token)

常见 REST 错误返回 `{ error }`。`400` 表示请求无效，`401` 密钥错误，`404` 资源不存在或已过期，`410` 消息已焚毁，`413` 请求体过大，`429` 超出配对频率限制。
