export const consoleHTML = `<!doctype html>
<html lang="zh-CN">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="theme-color" content="#F6F7F4">
  <title>Lethe Push · 控制台</title>
  <link rel="stylesheet" href="/console.css">
  <script src="/console.js" defer></script>
</head>
<body>
  <main class="shell">
    <header class="top">
      <div class="brand"><span class="mark" aria-hidden="true">↗</span> Lethe Push</div>
      <p id="connection" class="connection" role="status" data-state="idle"><span></span>未连接</p>
    </header>
    <div class="layout">
      <div class="stack">
        <section class="panel" aria-labelledby="send-heading">
          <h1 id="send-heading">发送消息</h1>
          <form id="compose">
            <fieldset id="composer-fields" disabled>
              <label for="content">消息内容</label>
              <textarea id="content" rows="5" maxlength="65536" placeholder="写点什么，或粘贴链接、代码片段…" required></textarea>
              <details>
                <summary>发送选项</summary>
                <label for="title">标题（可选）</label>
                <input id="title" maxlength="200">
                <div class="options">
                  <label>目标设备<select id="target"><option value="">所有接收设备</option></select></label>
                  <label>过期时间<select id="expiry">
                    <option value="">永不过期</option><option value="600">10 分钟</option>
                    <option value="3600">1 小时</option><option value="86400">1 天</option>
                    <option value="604800">7 天</option>
                  </select></label>
                </div>
                <label class="check"><input id="burn" type="checkbox"> 阅后即焚</label>
              </details>
              <button id="send" type="submit">发送消息</button>
            </fieldset>
          </form>
          <p class="feedback" id="send-result" role="status"></p>
        </section>
        <section class="panel" aria-labelledby="inbox-heading">
          <header class="row"><h2 id="inbox-heading">收件箱</h2><button type="button" class="secondary" id="refresh" disabled>刷新</button></header>
          <p class="feedback" id="inbox-result" role="status"></p>
          <ul id="inbox" class="items"></ul>
        </section>
      </div>
      <aside class="stack">
        <section class="panel" aria-labelledby="connect-heading">
          <h2 id="connect-heading">连接服务器</h2>
          <form id="connect">
            <label for="secret">Channel Secret</label>
            <input id="secret" type="password" placeholder="粘贴启动日志中的密钥" autocomplete="off" required>
            <button type="submit" id="connect-button">连接</button>
          </form>
          <p class="feedback" id="connect-result" role="status"></p>
          <div class="lan"><h3>局域网地址</h3><ul id="addresses" class="items"></ul></div>
        </section>
        <section class="panel" aria-labelledby="pair-heading">
          <h2 id="pair-heading">配对手机</h2>
          <p class="muted">在手机上输入局域网地址和 6 位配对码。</p>
          <button id="pair" type="button" class="secondary" disabled>生成配对码</button>
          <div id="pair-details" hidden>
            <div class="row code-row"><output id="code" aria-label="配对码"></output><button type="button" id="copy-code" class="secondary">复制</button></div>
            <p class="muted" id="pair-expiry"></p>
          </div>
          <p class="feedback" id="pair-result" role="status"></p>
        </section>
        <section class="panel" aria-labelledby="devices-heading">
          <header class="row"><h2 id="devices-heading">设备</h2><span id="device-count" class="muted"></span></header>
          <ul id="devices" class="items"></ul>
        </section>
      </aside>
    </div>
  </main>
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

export const consoleCSS = `
:root {
  color-scheme: light dark;
  --canvas: #F6F7F4; --panel: #FFFFFF; --ink: #1F251F; --muted: #656D65;
  --line: #D8DED4; --field: #FBFCFA; --primary: #176F54; --strong: #0F563F;
  --accent: #176F54; --soft: #E6F3EE; --amber: #9B5D06; --amber-soft: #FFF4DF;
  --danger: #A73737;
}
@media (prefers-color-scheme: dark) {
  :root {
    --canvas: #141815; --panel: #1D231F; --ink: #EDF3ED; --muted: #AAB6AB;
    --line: #3A463C; --field: #171D19; --primary: #176F54; --strong: #218362;
    --accent: #9BD7BF; --soft: #233F35; --amber: #F4C47A; --amber-soft: #3C2E19;
    --danger: #F0A5A5;
  }
}
* { box-sizing: border-box; }
body {
  margin: 0; color: var(--ink); background: var(--canvas);
  font: 15px/1.5 system-ui, -apple-system, "PingFang SC", sans-serif;
}
.shell { width: min(1050px, calc(100% - 36px)); margin: 0 auto; padding: 28px 0 56px; }
.top, .row { display: flex; justify-content: space-between; align-items: center; gap: 12px; }
.top { padding-bottom: 24px; margin-bottom: 24px; border-bottom: 1px solid var(--line); }
.brand { display: flex; align-items: center; gap: 11px; font-size: 19px; font-weight: 750; }
.mark { color: white; background: var(--primary); width: 34px; height: 34px; display: grid;
  place-items: center; border-radius: 9px; font-size: 23px; }
.connection, .badge { font-size: 12px; font-weight: 650; border-radius: 999px; padding: 4px 10px; }
.connection { display: flex; align-items: center; gap: 7px; color: var(--muted); border: 1px solid var(--line); margin: 0; }
.connection span { width: 7px; height: 7px; border-radius: 50%; background: currentColor; }
.connection[data-state="ready"], .badge { background: var(--soft); color: var(--accent); }
.layout { display: grid; grid-template-columns: minmax(0, 1.65fr) minmax(280px, 1fr); gap: 20px; }
.stack { display: grid; gap: 16px; align-content: start; }
.panel, dialog {
  background: var(--panel); border: 1px solid var(--line); border-radius: 15px; padding: 20px;
}
h1, h2, h3, p { margin: 0; }
h1 { font-size: 24px; margin-bottom: 16px; letter-spacing: -.025em; }
h2 { font-size: 17px; }
h3 { font-size: 13px; }
form, fieldset { display: grid; gap: 10px; min-width: 0; }
fieldset { border: 0; padding: 0; margin: 0; }
#connect, .lan, .code-row { margin-top: 12px; }
label { display: grid; gap: 5px; font-size: 13px; font-weight: 600; }
input, button, textarea, select { font: inherit; }
input:not([type="checkbox"]), select, textarea {
  width: 100%; min-width: 0; border: 1px solid var(--line); border-radius: 8px;
  padding: 8px 11px; color: var(--ink); background: var(--field);
}
textarea { resize: vertical; min-height: 112px; }
button { justify-self: start; border: 1px solid transparent; border-radius: 8px; padding: 8px 14px;
  font-weight: 650; cursor: pointer; background: var(--primary); color: white; }
button:hover { background: var(--strong); }
button:disabled { opacity: .5; cursor: default; }
button.secondary { color: var(--accent); background: var(--soft); }
button.secondary:hover { border-color: var(--accent); }
button.delete { color: var(--danger); background: transparent; }
:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
details { border-top: 1px solid var(--line); padding: 9px 0; }
details > * + * { margin-top: 9px; }
summary { cursor: pointer; color: var(--muted); width: fit-content; }
.options { display: grid; grid-template-columns: 1fr 1fr; gap: 8px; }
.check { display: flex; align-items: center; color: var(--amber); gap: 5px; }
.check input { accent-color: var(--amber); }
.items { list-style: none; padding: 0; margin: 8px 0 0; }
.items li { padding: 10px 0; overflow-wrap: anywhere; }
.items li + li { border-top: 1px solid var(--line); }
.items li:last-child { padding-bottom: 0; }
.message-title { font-weight: 700; }
pre { margin: 5px 0; white-space: pre-wrap; overflow-wrap: anywhere; font: inherit; }
.meta, .muted, .feedback { color: var(--muted); font-size: 13px; }
.meta { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; }
.feedback:not(:empty), .panel > .muted { margin: 8px 0; }
.feedback[data-error="true"] { color: var(--danger); }
.actions { display: flex; flex-wrap: wrap; gap: 5px; margin-top: 7px; }
.actions button { padding: 4px 9px; font-size: 12px; }
.amber { color: var(--amber); }
.badge.amber { background: var(--amber-soft); }
#code { font: 700 29px ui-monospace, monospace; letter-spacing: .13em; color: var(--accent); }
dialog { width: min(480px, calc(100% - 36px)); color: var(--ink); }
dialog::backdrop { background: #111a16aa; }
dialog pre { max-height: 48vh; overflow-y: auto; }
@media (max-width: 690px) { .layout { grid-template-columns: 1fr; } .layout aside { grid-row: 1; } }
`;

export const consoleJS = String.raw`
"use strict";
const $ = (id) => document.getElementById(id);
const calendar = new Intl.DateTimeFormat("zh-CN", { dateStyle: "short", timeStyle: "short" });
const tabId = () => Array.from(crypto.getRandomValues(new Uint8Array(12)), (n) => n.toString(16).padStart(2, "0")).join("");
const selectedId = sessionStorage.getItem("lethe-device") || "web-" + tabId();
sessionStorage.setItem("lethe-device", selectedId);
const identity = { deviceId: selectedId, name: "Web 控制台", platform: "web" };
let secret = "";
let socket;
let retry;
let heartbeat;
let epoch = 0;
let retryDelay = 1000;
let inbox = new Map();
let revision = 0;

function report(id, message = "", error = false) {
  const element = $(id);
  element.textContent = message;
  element.dataset.error = String(error);
}

function connection(state, message) {
  const label = $("connection");
  label.dataset.state = state;
  label.replaceChildren(document.createElement("span"), document.createTextNode(message));
}

async function request(path, method = "GET", body) {
  const response = await fetch(path, {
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

function devices(list) {
  const previous = $("target").value;
  $("device-count").textContent = list.filter((device) => device.online).length + " 台在线";
  $("devices").replaceChildren(...list.map((device) => {
    const item = document.createElement("li");
    const platform = { harmonyos: "HarmonyOS", macos: "Mac", web: "Web" }[device.platform];
    item.append(text("div", device.name), text("div", platform + " · " + (device.online ? "在线" : "离线"), "muted"));
    return item;
  }));
  $("target").replaceChildren(new Option("所有接收设备", ""), ...list.filter((d) => d.id !== selectedId)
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
    try { await callback(); } catch (error) { report("inbox-result", error.message, true); }
    finally { button.disabled = false; }
  });
  return button;
}

async function copy(value) {
  if (navigator.clipboard) {
    try { await navigator.clipboard.writeText(value); return; } catch {}
  }
  const input = document.createElement("textarea");
  input.value = value;
  const parent = $("reveal").open ? $("reveal") : document.body;
  parent.append(input);
  input.select();
  const copied = document.execCommand("copy");
  input.remove();
  if (!copied) throw new Error("请选中文本后手动复制");
}

function renderInbox() {
  const messages = [...inbox.values()].filter((row) => !row.expiresAt || Date.parse(row.expiresAt) > Date.now())
    .sort((a, b) => b.seq - a.seq).slice(0, 50);
  if (!messages.length) {
    $("inbox").replaceChildren(text("li", secret ? "还没有收到消息。" : "连接后查看收到的消息。", "muted"));
    return;
  }
  $("inbox").replaceChildren(...messages.map((message) => {
    const item = document.createElement("li");
    const meta = text("div", message.senderName + " · " + calendar.format(new Date(message.createdAt)), "meta");
    if (message.burnAfterRead) meta.append(text("span", message.burnedAt ? "已销毁" : "阅后即焚", "badge amber"));
    else if (message.readAt) meta.append(text("span", "已读", "badge"));
    if (message.title) item.append(text("div", message.title, "message-title"));
    item.append(meta, text("pre", message.locked ? "点击解锁查看内容。" : message.burnedAt ? "内容已清除。" : message.content));
    const buttons = text("div", "", "actions");
    if (message.locked) buttons.append(action("解锁一次", async () => {
      const { message: revealed } = await request("/api/messages/" + message.id + "/read", "POST");
      added({ ...revealed, content: "" }, false);
      $("reveal-title").textContent = revealed.title || "阅后即焚";
      $("reveal-content").textContent = revealed.content;
      $("reveal").showModal();
    }));
    if (!message.locked && !message.burnedAt) {
      buttons.append(action("复制", async () => { await copy(message.content); report("inbox-result", "已复制"); }));
      if (!message.readAt) buttons.append(action("标为已读", async () => {
        const { message: read } = await request("/api/messages/" + message.id + "/read", "POST");
        added(read, false);
      }));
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

function added(message, ack = true) {
  revision++;
  inbox.set(message.id, message);
  if (ack) acknowledge(message);
  renderInbox();
}

function remove(id) {
  revision++;
  inbox.delete(id);
  renderInbox();
}

async function refresh() {
  const previousEpoch = epoch;
  const previousRevision = revision;
  const query = new URLSearchParams({ deviceId: selectedId, includeBurned: "true", order: "desc" });
  const data = await request("/api/messages?" + query);
  if (previousEpoch !== epoch) return;
  if (previousRevision !== revision) {
    setTimeout(() => {
      if (previousEpoch === epoch) refresh().catch((error) => report("inbox-result", error.message, true));
    }, 200);
    return;
  }
  inbox = new Map(data.messages.map((message) => [message.id, message]));
  for (const message of data.messages) acknowledge(message);
  renderInbox();
}

function openSocket(current) {
  const url = new URL("/ws", location.href);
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
      connection("ready", "实时连接");
      devices(event.devices);
      refresh().catch((error) => report("inbox-result", error.message, true));
    } else if (event.type === "devices:updated") devices(event.devices);
    else if (event.type === "message:new") added(event.message);
    else if (event.type === "message:deleted") remove(event.id);
    else if (event.type === "pong") lastPong = Date.now();
    else if (event.type === "message:status" && inbox.has(event.id)) {
      const { deliveredAt, readAt, burnedAt, id } = event;
      const old = inbox.get(id);
      added({ ...old, deliveredAt, readAt, burnedAt, locked: old.locked && !burnedAt,
        content: burnedAt ? "" : old.content }, false);
    }
  });
  socket.addEventListener("close", () => {
    if (current !== epoch) return;
    clearInterval(heartbeat);
    connection("idle", "正在重连");
    retry = setTimeout(() => openSocket(current), retryDelay);
    retryDelay = Math.min(retryDelay * 2, 30_000);
  });
}

function enableControls(enabled) {
  for (const id of ["composer-fields", "pair", "refresh"]) $(id).disabled = !enabled;
}

async function connect() {
  const current = ++epoch;
  clearInterval(heartbeat);
  clearTimeout(retry);
  if (socket) socket.close();
  enableControls(false);
  secret = $("secret").value.trim();
  inbox.clear();
  devices([]);
  renderInbox();
  $("pair-details").hidden = true;
  $("code").value = "";
  report("connect-result");
  connection("idle", "连接中");
  try {
    await request("/api/devices/register", "POST", identity);
    if (current !== epoch) return;
    sessionStorage.setItem("lethe-secret", secret);
    enableControls(true);
    retryDelay = 1000;
    openSocket(current);
  } catch (error) {
    if (current !== epoch) return;
    sessionStorage.removeItem("lethe-secret");
    secret = "";
    connection("idle", "未连接");
    renderInbox();
    report("connect-result", error.message, true);
  }
}

$("connect").addEventListener("submit", async (event) => {
  event.preventDefault();
  $("connect-button").disabled = true;
  try { await connect(); } finally { $("connect-button").disabled = false; }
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
    report("send-result", "已保存 · 实时发送 " + delivery.websocketDeliveredCount + " 台设备" + push,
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
renderInbox();
fetch("/api/health").then((response) => response.json()).then(({ lanUrls }) => {
  $("addresses").replaceChildren(...(lanUrls.length ? lanUrls.map((url) => text("li", url, "muted"))
    : [text("li", "当前监听地址未检测到局域网 IPv4。", "muted")]));
}).catch(() => { $("addresses").replaceChildren(text("li", "服务暂不可用", "muted")); });
$("secret").value = sessionStorage.getItem("lethe-secret") || "";
if ($("secret").value) void connect();
`;
