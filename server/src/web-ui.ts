export function renderConsoleHTML(basePath = "/push"): string {
  const base = basePath.replace(/\/+$/, "");
  const backLink = base ? `<a class="nav-btn" href="/">临时交换</a>` : "";
  return `<!doctype html>
<html lang="zh-CN">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
  <meta name="theme-color" content="#F6F7F4">
  <title>Lethe Push</title>
  <link rel="stylesheet" href="${base}/console.css">
  <script src="${base}/console.js" defer></script>
</head>
<body>
  <div id="banner" class="banner" role="alert" aria-live="polite" hidden>
    <div class="banner-body">
      <div class="banner-head">
        <span class="banner-dot" aria-hidden="true"></span>
        <strong id="banner-sender">收到新消息</strong>
      </div>
      <p id="banner-text" class="banner-text"></p>
    </div>
    <div class="banner-actions">
      <button type="button" id="banner-copy" class="primary-sm">复制</button>
      <button type="button" id="banner-close" class="icon-btn" aria-label="关闭提醒">×</button>
    </div>
  </div>

  <main class="shell">
    <header class="top">
      <div class="brand-group">
        <div class="brand"><span class="mark" aria-hidden="true">↗</span> Lethe Push</div>
        <button type="button" id="connection" class="connection" data-state="idle" title="查看连接与设备">
          <span></span><em id="connection-label">未连接</em>
        </button>
      </div>
      <div class="top-actions">
        ${backLink}
        <button type="button" id="open-settings" class="nav-btn">配置</button>
      </div>
    </header>

    <section id="setup-notice" class="setup-notice" hidden>
      <div>
        <strong>尚未连接服务器</strong>
        <p class="muted">首次使用请在配置页填写 Channel Secret，配置完成后会自动记住。</p>
      </div>
      <button type="button" id="setup-open-btn">去配置</button>
    </section>

    <section class="panel composer-panel" aria-label="快速发送">
      <form id="compose">
        <fieldset id="composer-fields" disabled>
          <textarea id="content" rows="4" maxlength="65536" placeholder="输入内容或粘贴链接，一键发送到手机 / 电脑…" required></textarea>
          <details id="more-options" class="more-options">
            <summary>更多选项（标题 / 目标设备 / 阅后即焚）</summary>
            <div class="options-body">
              <label for="title">标题（可选）</label>
              <input id="title" maxlength="200" placeholder="给消息加个标题">
              <div class="options">
                <label>目标设备<select id="target"><option value="">所有其他设备</option></select></label>
                <label>过期时间<select id="expiry">
                  <option value="">永不过期</option><option value="600">10 分钟</option>
                  <option value="3600">1 小时</option><option value="86400">1 天</option>
                  <option value="604800">7 天</option>
                </select></label>
              </div>
              <label class="check"><input id="burn" type="checkbox"> 阅后即焚（对方解锁查看一次后销毁）</label>
            </div>
          </details>
          <div class="composer-bar">
            <span class="hint muted">⌘/Ctrl + Enter 发送</span>
            <button id="send" type="submit">发送</button>
          </div>
        </fieldset>
      </form>
      <p class="feedback" id="send-result" role="status"></p>
    </section>

    <section class="panel inbox-panel" aria-labelledby="inbox-heading">
      <header class="row">
        <div class="row-left">
          <h2 id="inbox-heading">收件箱</h2>
          <span id="inbox-count" class="muted"></span>
        </div>
        <button type="button" class="secondary" id="refresh" disabled>刷新</button>
      </header>
      <p class="feedback" id="inbox-result" role="status"></p>
      <ul id="inbox" class="items"></ul>
    </section>
  </main>

  <dialog id="settings-modal" class="settings-modal" aria-labelledby="settings-title">
    <div class="modal-head">
      <h2 id="settings-title">连接与设备配置</h2>
      <button type="button" id="close-settings" class="icon-btn" aria-label="关闭配置">×</button>
    </div>
    <div class="modal-body">
      <section class="setting-block">
        <h3>服务器连接</h3>
        <form id="connect">
          <label for="secret">Channel Secret</label>
          <input id="secret" type="password" placeholder="粘贴服务端设置的密钥" autocomplete="off" required>
          <div class="row action-row">
            <button type="submit" id="connect-button">保存并连接</button>
            <button type="button" id="disconnect-button" class="secondary" hidden>断开连接</button>
          </div>
        </form>
        <p class="feedback" id="connect-result" role="status"></p>
      </section>

      <section class="setting-block">
        <h3>横幅与系统通知</h3>
        <p class="muted" id="notify-status">收到电脑端消息时，页面顶部会自动弹出横幅并支持一键复制。</p>
        <button type="button" id="enable-notify" class="secondary">开启后台系统通知</button>
      </section>

      <section class="setting-block">
        <h3>配对手机 / 客户端</h3>
        <p class="muted">在 Mac 菜单栏或鸿蒙 App 中填入以下服务地址和 6 位配对码：</p>
        <ul id="addresses" class="items compact-items"></ul>
        <button id="pair" type="button" class="secondary" disabled>生成配对码</button>
        <div id="pair-details" hidden>
          <div class="row code-row">
            <output id="code" aria-label="配对码"></output>
            <button type="button" id="copy-code" class="secondary">复制</button>
          </div>
          <p class="muted" id="pair-expiry"></p>
        </div>
        <p class="feedback" id="pair-result" role="status"></p>
      </section>

      <section class="setting-block">
        <header class="row"><h3>已连接设备</h3><span id="device-count" class="muted"></span></header>
        <ul id="devices" class="items compact-items"></ul>
      </section>
    </div>
  </dialog>

  <dialog id="reveal">
    <form method="dialog">
      <h2 id="reveal-title"></h2>
      <p class="amber">这条消息已销毁。关闭后，本页会清除内容。</p>
      <pre id="reveal-content"></pre>
      <div class="row"><button type="button" id="copy-revealed" class="secondary">复制内容</button><button>完成</button></div>
    </form>
  </dialog>
</body>
</html>`;
}

export const consoleCSS = `
:root {
  color-scheme: light dark;
  --canvas: #F6F7F4; --panel: #FFFFFF; --ink: #1F251F; --muted: #656D65;
  --line: #DDE3DA; --field: #FBFCFA; --primary: #176F54; --strong: #0F563F;
  --accent: #176F54; --soft: #E6F3EE; --amber: #9B5D06; --amber-soft: #FFF4DF;
  --danger: #A73737; --shadow: 0 12px 32px rgba(15, 42, 31, 0.14);
}
@media (prefers-color-scheme: dark) {
  :root {
    --canvas: #141815; --panel: #1D231F; --ink: #EDF3ED; --muted: #AAB6AB;
    --line: #333E35; --field: #171D19; --primary: #176F54; --strong: #218362;
    --accent: #9BD7BF; --soft: #233F35; --amber: #F4C47A; --amber-soft: #3C2E19;
    --danger: #F0A5A5; --shadow: 0 14px 36px rgba(0, 0, 0, 0.45);
  }
}
* { box-sizing: border-box; }
body {
  margin: 0; color: var(--ink); background: var(--canvas);
  font: 15px/1.55 system-ui, -apple-system, "PingFang SC", sans-serif;
}
.shell { width: min(740px, calc(100% - 28px)); margin: 0 auto; padding: 20px 0 56px; display: flex; flex-direction: column; gap: 16px; }
.top, .row { display: flex; justify-content: space-between; align-items: center; gap: 10px; }
.top { padding-bottom: 14px; border-bottom: 1px solid var(--line); }
.brand-group, .top-actions, .row-left { display: flex; align-items: center; gap: 10px; flex-wrap: wrap; }
.brand { display: flex; align-items: center; gap: 9px; font-size: 18px; font-weight: 750; }
.mark { color: white; background: var(--primary); width: 32px; height: 32px; display: grid;
  place-items: center; border-radius: 9px; font-size: 20px; }
.connection { display: inline-flex; align-items: center; gap: 6px; font-size: 12px; font-weight: 650;
  border-radius: 999px; padding: 4px 10px; color: var(--muted); background: var(--panel); border: 1px solid var(--line);
  cursor: pointer; }
.connection em { font-style: normal; }
.connection span { width: 7px; height: 7px; border-radius: 50%; background: currentColor; }
.connection[data-state="ready"] { background: var(--soft); color: var(--accent); border-color: transparent; }
.nav-btn { display: inline-flex; align-items: center; gap: 6px; font-size: 13px; font-weight: 650;
  color: var(--ink); text-decoration: none; border: 1px solid var(--line); background: var(--panel);
  border-radius: 9px; padding: 7px 12px; cursor: pointer; }
.nav-btn:hover { border-color: var(--accent); color: var(--accent); }

.banner {
  position: fixed; top: 14px; left: 50%; transform: translateX(-50%);
  width: min(680px, calc(100% - 24px)); z-index: 999;
  display: flex; align-items: center; justify-content: space-between; gap: 12px;
  background: var(--panel); border: 1px solid var(--primary); border-left: 4px solid var(--primary);
  border-radius: 14px; padding: 12px 14px; box-shadow: var(--shadow);
  animation: banner-in 0.22s ease-out;
}
.banner[hidden] { display: none; }
@keyframes banner-in {
  from { opacity: 0; transform: translate(-50%, -16px); }
  to { opacity: 1; transform: translate(-50%, 0); }
}
.banner-body { min-width: 0; flex: 1; }
.banner-head { display: flex; align-items: center; gap: 7px; font-size: 13px; color: var(--accent); }
.banner-dot { width: 8px; height: 8px; border-radius: 50%; background: var(--primary); flex-shrink: 0; }
.banner-text { margin: 3px 0 0; font-size: 14px; color: var(--ink); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.banner-actions { display: flex; align-items: center; gap: 6px; flex-shrink: 0; }

.setup-notice {
  display: flex; align-items: center; justify-content: space-between; gap: 14px; flex-wrap: wrap;
  background: var(--soft); border: 1px solid var(--line); border-radius: 14px; padding: 14px 16px;
}
.setup-notice[hidden] { display: none; }
.setup-notice p { margin: 2px 0 0; }

.panel, dialog { background: var(--panel); border: 1px solid var(--line); border-radius: 16px; padding: 18px; }
h2 { margin: 0; font-size: 16px; }
h3 { margin: 0 0 8px; font-size: 14px; }
fieldset { border: 0; margin: 0; padding: 0; min-width: 0; }
label { display: block; font-size: 13px; font-weight: 600; color: var(--muted); margin-top: 10px; }
input:not([type="checkbox"]), textarea, select {
  width: 100%; margin-top: 5px; border: 1px solid var(--line); border-radius: 11px;
  background: var(--field); color: var(--ink); font: inherit; padding: 10px 12px;
}
textarea { margin-top: 0; resize: vertical; min-height: 98px; line-height: 1.5; }
textarea:focus, input:focus, select:focus { outline: 2px solid color-mix(in srgb, var(--primary) 30%, transparent); border-color: var(--primary); }
button {
  font: inherit; font-weight: 650; border: 0; border-radius: 10px; padding: 9px 16px;
  background: var(--primary); color: white; cursor: pointer;
}
button:hover:not(:disabled) { background: var(--strong); }
button:disabled { opacity: 0.45; cursor: not-allowed; }
button.secondary { background: var(--field); color: var(--ink); border: 1px solid var(--line); }
button.secondary:hover:not(:disabled) { background: var(--soft); color: var(--accent); border-color: var(--accent); }
button.primary-sm { padding: 6px 12px; font-size: 13px; border-radius: 8px; }
button.delete { background: transparent; color: var(--danger); border: 1px solid var(--line); }
button.delete:hover:not(:disabled) { background: color-mix(in srgb, var(--danger) 10%, transparent); border-color: var(--danger); }
.icon-btn { width: 32px; height: 32px; padding: 0; display: grid; place-items: center; font-size: 18px;
  background: transparent; color: var(--muted); border: 1px solid transparent; border-radius: 8px; }
.icon-btn:hover { background: var(--field); color: var(--ink); border-color: var(--line); }

.more-options { margin-top: 10px; }
.more-options summary { cursor: pointer; color: var(--muted); font-size: 13px; font-weight: 600; user-select: none; }
.options-body { padding: 10px 12px; margin-top: 8px; background: var(--field); border: 1px solid var(--line); border-radius: 11px; }
.options { display: grid; grid-template-columns: 1fr 1fr; gap: 10px; }
.check { display: flex; align-items: center; gap: 8px; color: var(--ink); margin-top: 12px; font-weight: 500; }
.composer-bar { display: flex; justify-content: space-between; align-items: center; gap: 10px; margin-top: 12px; }
.hint { font-size: 12px; }

.items { list-style: none; margin: 12px 0 0; padding: 0; display: flex; flex-direction: column; gap: 10px; }
.items li { padding: 13px 14px; border: 1px solid var(--line); border-radius: 12px; background: var(--field); }
.compact-items li { padding: 9px 11px; display: flex; justify-content: space-between; align-items: center; gap: 8px; }
.message-title { font-weight: 700; margin-bottom: 4px; font-size: 15px; }
pre {
  margin: 8px 0 0; white-space: pre-wrap; word-break: break-word;
  font: 14px/1.55 ui-monospace, SFMono-Regular, Menlo, monospace;
}
.muted, .meta { color: var(--muted); font-size: 12.5px; }
.meta { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; }
.badge { font-size: 11.5px; font-weight: 650; border-radius: 999px; padding: 2px 8px; background: var(--soft); color: var(--accent); }
.badge.amber { background: var(--amber-soft); color: var(--amber); }
.feedback:not(:empty) { margin: 8px 0 0; font-size: 13px; color: var(--accent); }
.feedback[data-error="true"] { color: var(--danger); }
.actions { display: flex; flex-wrap: wrap; gap: 6px; margin-top: 10px; }
.actions button, .actions a { padding: 5px 11px; font-size: 12.5px; border-radius: 8px; text-decoration: none; }
.actions a.link-btn { background: var(--soft); color: var(--accent); font-weight: 650; border: 1px solid transparent; display: inline-flex; align-items: center; }

.settings-modal { width: min(520px, calc(100% - 24px)); max-height: 88vh; padding: 0; overflow: hidden; }
.modal-head { display: flex; justify-content: space-between; align-items: center; padding: 14px 18px; border-bottom: 1px solid var(--line); }
.modal-body { padding: 16px 18px 20px; overflow-y: auto; max-height: calc(88vh - 58px); display: flex; flex-direction: column; gap: 18px; }
.setting-block { padding-bottom: 16px; border-bottom: 1px solid var(--line); }
.setting-block:last-child { padding-bottom: 0; border-bottom: 0; }
.action-row { margin-top: 10px; justify-content: flex-start; }
.code-row { margin-top: 10px; }
#code { font: 700 28px ui-monospace, monospace; letter-spacing: 0.14em; color: var(--accent); }
.addr-text { font-family: ui-monospace, monospace; font-size: 12.5px; word-break: break-all; }
.amber { color: var(--amber); }

dialog { color: var(--ink); }
dialog::backdrop { background: rgba(14, 22, 18, 0.55); backdrop-filter: blur(2px); }
dialog pre { max-height: 48vh; overflow-y: auto; }
@media (max-width: 560px) {
  .options { grid-template-columns: 1fr; }
  .hint { display: none; }
  .shell { width: calc(100% - 20px); padding-top: 14px; }
}
`;

export function renderConsoleJS(basePath = "/push"): string {
  const base = basePath.replace(/\/+$/, "");
  return `const BASE = ${JSON.stringify(base)};\n` + String.raw`
"use strict";
const $ = (id) => document.getElementById(id);
const calendar = new Intl.DateTimeFormat("zh-CN", { dateStyle: "short", timeStyle: "short" });
const randomId = () => Array.from(crypto.getRandomValues(new Uint8Array(12)), (n) => n.toString(16).padStart(2, "0")).join("");
const selectedId = localStorage.getItem("lethe-device") || sessionStorage.getItem("lethe-device") || ("web-" + randomId());
localStorage.setItem("lethe-device", selectedId);
const isMobile = /Android|iPhone|iPad|HarmonyOS|Mobile/i.test(navigator.userAgent);
const identity = { deviceId: selectedId, name: isMobile ? "手机浏览器" : "Web 控制台", platform: "web" };

let secret = "";
let socket;
let retry;
let heartbeat;
let pollTimer;
let bannerTimer;
let activeBannerMessage = null;
let epoch = 0;
let retryDelay = 1000;
let inbox = new Map();
let inboxLoaded = false;
let revision = 0;

function report(id, message = "", error = false) {
  const element = $(id);
  element.textContent = message;
  element.dataset.error = String(error);
}

function connection(state, message) {
  const label = $("connection");
  label.dataset.state = state;
  $("connection-label").textContent = message;
}

async function request(path, method = "GET", body) {
  const response = await fetch(BASE + path, {
    method,
    headers: { Authorization: "Bearer " + secret, ...(body ? { "Content-Type": "application/json" } : {}) },
    body: body ? JSON.stringify(body) : undefined,
  });
  if (response.status === 204) return;
  const data = await response.json();
  if (!response.ok) throw new Error(data.error || "请求失败（" + response.status + "）");
  return data;
}

function text(tag, value, className) {
  const element = document.createElement(tag);
  element.textContent = value;
  if (className) element.className = className;
  return element;
}

function firstLink(content) {
  const match = content.match(/https?:\/\/[^\s<>"']+/i);
  return match ? match[0].replace(/[),.;!?]+$/, "") : null;
}

async function copy(value) {
  if (navigator.clipboard) {
    try { await navigator.clipboard.writeText(value); return; } catch {}
  }
  const input = document.createElement("textarea");
  input.value = value;
  const openDialog = $("reveal").open ? $("reveal") : $("settings-modal").open ? $("settings-modal") : document.body;
  openDialog.append(input);
  input.select();
  const copied = document.execCommand("copy");
  input.remove();
  if (!copied) throw new Error("请选中文本后手动复制");
}

function showBanner(message) {
  activeBannerMessage = message;
  $("banner-sender").textContent = "来自 " + message.senderName + (message.title ? " · " + message.title : "");
  $("banner-text").textContent = message.locked ? "收到一条阅后即焚消息，点击收件箱解锁查看" : message.content;
  $("banner-copy").textContent = message.locked ? "去查看" : "复制";
  $("banner").hidden = false;
  clearTimeout(bannerTimer);
  bannerTimer = setTimeout(() => { $("banner").hidden = true; }, 10_000);

  if ("Notification" in window && Notification.permission === "granted" && document.hidden) {
    try {
      const n = new Notification(message.title || ("来自 " + message.senderName), {
        body: message.locked ? "收到一条阅后即焚消息" : message.content.slice(0, 140),
        tag: message.id,
      });
      n.onclick = () => { window.focus(); n.close(); };
    } catch {}
  }
}

function updateNotifyStatus() {
  if (!("Notification" in window)) {
    $("notify-status").textContent = "当前浏览器不支持系统通知，但页面顶部横幅仍可正常提醒并一键复制。";
    $("enable-notify").hidden = true;
    return;
  }
  if (Notification.permission === "granted") {
    $("notify-status").textContent = "已开启系统通知（切到后台也会弹出横幅提醒）。";
    $("enable-notify").textContent = "已开启系统通知";
    $("enable-notify").disabled = true;
  } else if (Notification.permission === "denied") {
    $("notify-status").textContent = "浏览器已拒绝系统通知，请在浏览器站点设置中重新允许。";
    $("enable-notify").disabled = true;
  } else {
    $("notify-status").textContent = "开启后，即使切到其他标签页也能收到系统横幅提醒。";
    $("enable-notify").disabled = false;
  }
}

function devices(list) {
  const previous = $("target").value;
  const onlineCount = list.filter((device) => device.online).length;
  $("device-count").textContent = onlineCount + " 台在线";
  if ($("connection").dataset.state === "ready") {
    $("connection-label").textContent = "在线 · " + onlineCount + " 台设备";
  }
  $("devices").replaceChildren(...(list.length ? list.map((device) => {
    const item = document.createElement("li");
    const platform = { harmonyos: "HarmonyOS", macos: "Mac", web: "Web" }[device.platform] || device.platform;
    item.append(
      text("span", device.name),
      text("span", platform + " · " + (device.online ? "在线" : "离线"), device.online ? "badge" : "muted"),
    );
    return item;
  }) : [text("li", "暂无已注册设备", "muted")]));
  $("target").replaceChildren(new Option("所有其他设备", ""), ...list.filter((d) => d.id !== selectedId)
    .map((device) => {
      const platform = { harmonyos: "HarmonyOS", macos: "Mac", web: "Web" }[device.platform] || device.platform;
      return new Option(device.name + "（" + platform + (device.online ? "" : " · 离线") + "）", device.id);
    }));
  if (Array.from($("target").options).some((option) => option.value === previous)) $("target").value = previous;
}

function action(label, callback, className = "secondary") {
  const button = text("button", label, className);
  button.type = "button";
  button.addEventListener("click", async () => {
    button.disabled = true;
    try { await callback(button); } catch (error) { report("inbox-result", error.message, true); }
    finally { button.disabled = false; }
  });
  return button;
}

function renderInbox() {
  const messages = [...inbox.values()].filter((row) => !row.expiresAt || Date.parse(row.expiresAt) > Date.now())
    .sort((a, b) => b.seq - a.seq).slice(0, 50);
  $("inbox-count").textContent = messages.length ? messages.length + " 条" : "";
  if (!messages.length) {
    $("inbox").replaceChildren(text("li", secret ? "还没有收到消息，从电脑端发送后这里会实时弹出提醒。" : "请先点击右上角「配置」完成连接。", "muted"));
    return;
  }
  $("inbox").replaceChildren(...messages.map((message) => {
    const item = document.createElement("li");
    const meta = text("div", message.senderName + " · " + calendar.format(new Date(message.createdAt)), "meta");
    if (message.burnAfterRead) meta.append(text("span", message.burnedAt ? "已销毁" : "阅后即焚", "badge amber"));
    else if (message.readAt) meta.append(text("span", "已读", "badge"));
    if (message.title) item.append(text("div", message.title, "message-title"));
    item.append(meta, text("pre", message.locked ? "点击解锁查看阅后即焚内容。" : message.burnedAt ? "内容已清除。" : message.content));
    const buttons = text("div", "", "actions");
    if (message.locked) {
      buttons.append(action("解锁一次", async () => {
        const { message: revealed } = await request("/api/messages/" + message.id + "/read", "POST");
        added({ ...revealed, content: "" }, false, false);
        $("reveal-title").textContent = revealed.title || "阅后即焚";
        $("reveal-content").textContent = revealed.content;
        $("reveal").showModal();
      }, ""));
    }
    if (!message.locked && !message.burnedAt) {
      buttons.append(action("复制", async (btn) => {
        await copy(message.content);
        btn.textContent = "✓ 已复制";
        report("inbox-result", "已复制到剪贴板");
        setTimeout(() => { btn.textContent = "复制"; }, 1800);
      }, ""));
      const url = firstLink(message.content);
      if (url) {
        const link = text("a", "打开链接", "link-btn");
        link.href = url;
        link.target = "_blank";
        link.rel = "noopener noreferrer";
        buttons.append(link);
      }
      if (!message.readAt) {
        buttons.append(action("标为已读", async () => {
          const { message: read } = await request("/api/messages/" + message.id + "/read", "POST");
          added(read, false, false);
        }));
      }
    }
    buttons.append(action("删除", async () => {
      await request("/api/messages/" + message.id, "DELETE");
      remove(message.id);
    }, "delete"));
    item.append(buttons);
    return item;
  }));
}

function acknowledge(message) {
  if (message.deliveredAt) return;
  if (socket && socket.readyState === WebSocket.OPEN) {
    socket.send(JSON.stringify({ type: "ack", messageId: message.id }));
  } else {
    request("/api/messages/" + message.id + "/ack", "POST").catch(() => {});
  }
}

function added(message, ack = true, notify = false) {
  const isNew = !inbox.has(message.id);
  revision++;
  inbox.set(message.id, message);
  if (ack) acknowledge(message);
  renderInbox();
  if (notify && isNew && message.senderDeviceId !== selectedId) {
    showBanner(message);
  }
}

function remove(id) {
  revision++;
  inbox.delete(id);
  renderInbox();
}

async function refresh(notifyNew = false) {
  const previousEpoch = epoch;
  const previousRevision = revision;
  const query = new URLSearchParams({ deviceId: selectedId, includeBurned: "true", order: "desc" });
  const data = await request("/api/messages?" + query);
  if (previousEpoch !== epoch) return;
  if (previousRevision !== revision) {
    setTimeout(() => {
      if (previousEpoch === epoch) refresh(notifyNew).catch((error) => report("inbox-result", error.message, true));
    }, 200);
    return;
  }
  const previousIds = new Set(inbox.keys());
  const newestIncoming = notifyNew && inboxLoaded
    ? data.messages.find((m) => !previousIds.has(m.id) && m.senderDeviceId !== selectedId)
    : null;
  inbox = new Map(data.messages.map((message) => [message.id, message]));
  inboxLoaded = true;
  for (const message of data.messages) acknowledge(message);
  renderInbox();
  if (newestIncoming) showBanner(newestIncoming);
}

function startPolling(current) {
  clearInterval(pollTimer);
  pollTimer = setInterval(() => {
    if (current !== epoch || !secret) return;
    if (socket && socket.readyState === WebSocket.OPEN) return;
    refresh(true).catch(() => {});
  }, 3000);
}

function openSocket(current) {
  const url = new URL(BASE + "/ws", location.href);
  url.protocol = location.protocol === "https:" ? "wss:" : "ws:";
  url.search = new URLSearchParams({ ...identity, token: secret });
  socket = new WebSocket(url);
  let lastPong = Date.now();
  socket.addEventListener("open", () => {
    if (current !== epoch) return;
    lastPong = Date.now();
    heartbeat = setInterval(() => {
      if (socket.readyState !== WebSocket.OPEN) return;
      if (Date.now() - lastPong > 55_000) { socket.close(); return; }
      socket.send(JSON.stringify({ type: "ping", ts: Date.now() }));
    }, 20_000);
  });
  socket.addEventListener("message", ({ data }) => {
    if (current !== epoch) return;
    const event = JSON.parse(data);
    if (event.type === "connected") {
      retryDelay = 1000;
      connection("ready", "在线");
      devices(event.devices);
      refresh().catch((error) => report("inbox-result", error.message, true));
    } else if (event.type === "devices:updated") devices(event.devices);
    else if (event.type === "message:new") added(event.message, true, true);
    else if (event.type === "message:deleted") remove(event.id);
    else if (event.type === "pong") lastPong = Date.now();
    else if (event.type === "message:status" && inbox.has(event.id)) {
      const { deliveredAt, readAt, burnedAt, id } = event;
      const old = inbox.get(id);
      added({ ...old, deliveredAt, readAt, burnedAt, locked: old.locked && !burnedAt,
        content: burnedAt ? "" : old.content }, false, false);
    }
  });
  socket.addEventListener("close", () => {
    if (current !== epoch) return;
    clearInterval(heartbeat);
    connection("idle", "自动刷新中");
    retry = setTimeout(() => openSocket(current), retryDelay);
    retryDelay = Math.min(retryDelay * 2, 30_000);
  });
}

function enableControls(enabled) {
  for (const id of ["composer-fields", "pair", "refresh"]) $(id).disabled = !enabled;
  $("setup-notice").hidden = enabled;
  $("disconnect-button").hidden = !enabled;
}

async function connect(closeModalOnSuccess = false) {
  const current = ++epoch;
  clearInterval(heartbeat);
  clearInterval(pollTimer);
  clearTimeout(retry);
  if (socket) socket.close();
  enableControls(false);
  secret = $("secret").value.trim();
  inbox.clear();
  inboxLoaded = false;
  devices([]);
  renderInbox();
  $("pair-details").hidden = true;
  $("code").value = "";
  report("connect-result");
  connection("idle", "连接中");
  try {
    await request("/api/devices/register", "POST", identity);
    if (current !== epoch) return;
    localStorage.setItem("lethe-secret", secret);
    enableControls(true);
    retryDelay = 1000;
    refresh(false).catch(() => {});
    startPolling(current);
    openSocket(current);
    report("connect-result", "连接成功");
    if (closeModalOnSuccess && $("settings-modal").open) {
      $("settings-modal").close();
      $("content").focus();
    }
  } catch (error) {
    if (current !== epoch) return;
    localStorage.removeItem("lethe-secret");
    secret = "";
    connection("idle", "未连接");
    enableControls(false);
    renderInbox();
    report("connect-result", error.message, true);
  }
}

function disconnect() {
  epoch++;
  clearInterval(heartbeat);
  clearInterval(pollTimer);
  clearTimeout(retry);
  if (socket) socket.close();
  localStorage.removeItem("lethe-secret");
  secret = "";
  $("secret").value = "";
  inbox.clear();
  inboxLoaded = false;
  devices([]);
  enableControls(false);
  connection("idle", "未连接");
  renderInbox();
  report("connect-result", "已断开连接");
}

$("open-settings").addEventListener("click", () => { $("settings-modal").showModal(); });
$("connection").addEventListener("click", () => { $("settings-modal").showModal(); });
$("setup-open-btn").addEventListener("click", () => { $("settings-modal").showModal(); $("secret").focus(); });
$("close-settings").addEventListener("click", () => { $("settings-modal").close(); });
$("settings-modal").addEventListener("click", (event) => {
  if (event.target === $("settings-modal")) $("settings-modal").close();
});
$("disconnect-button").addEventListener("click", disconnect);

$("banner-close").addEventListener("click", () => { $("banner").hidden = true; });
$("banner-copy").addEventListener("click", async () => {
  if (!activeBannerMessage) return;
  if (activeBannerMessage.locked) {
    $("banner").hidden = true;
    $("inbox-heading").scrollIntoView({ behavior: "smooth" });
    return;
  }
  try {
    await copy(activeBannerMessage.content);
    $("banner-copy").textContent = "✓ 已复制";
    setTimeout(() => { $("banner").hidden = true; }, 900);
  } catch (error) {
    report("inbox-result", error.message, true);
  }
});

$("enable-notify").addEventListener("click", async () => {
  if (!("Notification" in window)) return;
  await Notification.requestPermission();
  updateNotifyStatus();
});

$("connect").addEventListener("submit", async (event) => {
  event.preventDefault();
  $("connect-button").disabled = true;
  try { await connect(true); } finally { $("connect-button").disabled = false; }
});

$("compose").addEventListener("submit", async (event) => {
  event.preventDefault();
  $("send").disabled = true;
  const content = $("content").value;
  try {
    const { delivery } = await request("/api/messages", "POST", {
      content, title: $("title").value.trim() || null, senderDeviceId: selectedId, senderName: identity.name,
      targetDeviceId: $("target").value || null, burnAfterRead: $("burn").checked,
      expiresInSeconds: Number($("expiry").value) || null,
    });
    if ($("content").value === content) $("content").value = "";
    const push = delivery.huaweiPushAttempted
      ? " · 华为推送 " + delivery.huaweiPushSucceeded + "/" + delivery.huaweiPushAttempted : "";
    report("send-result", "已发送 · 实时到达 " + delivery.websocketDeliveredCount + " 台设备" + push,
      delivery.huaweiPushErrors.length > 0);
  } catch (error) { report("send-result", error.message, true); }
  finally { $("send").disabled = false; }
});

$("content").addEventListener("keydown", (event) => {
  if (!event.isComposing && event.key === "Enter" && (event.metaKey || event.ctrlKey)) {
    event.preventDefault();
    if (!$("send").disabled) $("compose").requestSubmit();
  }
});

$("refresh").addEventListener("click", () => refresh().catch((error) => report("inbox-result", error.message, true)));

$("pair").addEventListener("click", async () => {
  $("pair").disabled = true;
  report("pair-result");
  try {
    const data = await request("/api/pairing", "POST");
    $("code").value = data.code;
    $("pair-expiry").textContent = calendar.format(new Date(data.expiresAt)) + " 过期 · 仅可使用一次";
    $("pair-details").hidden = false;
  } catch (error) { report("pair-result", error.message, true); }
  finally { $("pair").disabled = false; }
});

$("copy-code").addEventListener("click", async () => {
  try { await copy($("code").value); report("pair-result", "已复制配对码"); }
  catch (error) { report("pair-result", error.message, true); }
});

$("copy-revealed").addEventListener("click", async () => {
  try { await copy($("reveal-content").textContent); $("copy-revealed").textContent = "已复制"; }
  catch { $("copy-revealed").textContent = "请手动复制"; }
});

function clearReveal() {
  $("reveal-content").textContent = "";
  $("copy-revealed").textContent = "复制内容";
}
$("reveal").querySelector("form").addEventListener("submit", clearReveal);
$("reveal").addEventListener("cancel", clearReveal);
$("reveal").addEventListener("close", clearReveal);

setInterval(renderInbox, 30_000);
updateNotifyStatus();
renderInbox();

fetch(BASE + "/api/health").then((response) => response.json()).then(({ lanUrls }) => {
  const currentUrl = location.origin + BASE;
  const allUrls = [currentUrl, ...lanUrls.filter((url) => url !== currentUrl)];
  $("addresses").replaceChildren(...allUrls.map((url) => {
    const li = document.createElement("li");
    li.append(
      text("span", url, "addr-text"),
      action("复制", async (btn) => {
        await copy(url);
        btn.textContent = "✓";
        setTimeout(() => { btn.textContent = "复制"; }, 1400);
      }),
    );
    return li;
  }));
}).catch(() => { $("addresses").replaceChildren(text("li", "服务暂不可用", "muted")); });

const savedSecret = localStorage.getItem("lethe-secret") || sessionStorage.getItem("lethe-secret") || "";
$("secret").value = savedSecret;
if (savedSecret) {
  void connect(false);
} else {
  enableControls(false);
}
`;
}

export const consoleHTML = renderConsoleHTML("");
export const consoleJS = renderConsoleJS("");
