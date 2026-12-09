import { constants, createPrivateKey, sign } from "node:crypto";
import type { KeyObject } from "node:crypto";
import { readFileSync } from "node:fs";
import type { Message } from "./models.js";

const PUSH_ORIGIN = "https://push-api.cloud.huawei.com";
const JWT_AUDIENCE = "https://oauth-login.cloud.huawei.com/oauth2/v3/token";

interface ServiceAccount {
  projectId: string;
  keyId: string;
  subAccount: string;
  privateKey: string;
}

interface PushOptions {
  baseUrl?: string;
  category?: string;
  now?: () => number;
}

function field(value: unknown, name: string): string {
  if (typeof value !== "string" || !value.trim()) throw new Error(`缺少华为服务账号字段 ${name}`);
  return value.trim();
}

export function loadServiceAccount(raw: string, projectIdOverride?: string): ServiceAccount {
  let json: unknown;
  try {
    json = JSON.parse(raw);
  } catch {
    throw new Error("华为服务账号密钥需要是有效 JSON");
  }
  if (!json || typeof json !== "object" || Array.isArray(json)) throw new Error("华为服务账号密钥需要是 JSON 对象");
  const input = json as Record<string, unknown>;
  const project = projectIdOverride?.trim();
  if (project && input.project_id && input.project_id !== project) {
    throw new Error("HUAWEI_PROJECT_ID 与服务账号 project_id 不符");
  }
  return {
    projectId: field(project || input.project_id, "project_id"),
    keyId: field(input.key_id, "key_id"),
    subAccount: field(input.sub_account, "sub_account"),
    privateKey: field(input.private_key, "private_key").replace(/\\n/g, "\n"),
  };
}

export function huaweiPushFromEnv(env: NodeJS.ProcessEnv, now: () => number): HuaweiPush {
  const file = env.HUAWEI_SERVICE_ACCOUNT_FILE?.trim();
  const inline = env.HUAWEI_SERVICE_ACCOUNT_JSON?.trim();
  if (file && inline) throw new Error("请选择服务账号密钥文件或 JSON，设置其中一个即可");
  if (!file && !inline) throw new Error("启用华为推送需要 HUAWEI_SERVICE_ACCOUNT_FILE 或 HUAWEI_SERVICE_ACCOUNT_JSON");
  let raw = inline ?? "";
  if (file) {
    try {
      raw = readFileSync(file, "utf8");
    } catch {
      throw new Error("无法读取 HUAWEI_SERVICE_ACCOUNT_FILE");
    }
  }
  return new HuaweiPush(loadServiceAccount(raw, env.HUAWEI_PROJECT_ID), {
    category: env.HUAWEI_NOTIFICATION_CATEGORY?.trim() || "MARKETING", now,
  });
}

export class HuaweiPush {
  private readonly key: KeyObject;
  private readonly endpoint: URL;
  private readonly category: string;
  private readonly now: () => number;
  private cached: { token: string; issuedAt: number; expiresAt: number } | undefined;

  constructor(private readonly account: ServiceAccount, options: PushOptions = {}) {
    this.endpoint = new URL(`/v3/${encodeURIComponent(account.projectId)}/messages:send`, options.baseUrl ?? PUSH_ORIGIN);
    this.category = options.category ?? "MARKETING";
    this.now = options.now ?? Date.now;
    try {
      this.key = createPrivateKey(account.privateKey);
    } catch {
      throw new Error("华为服务账号 private_key 无法作为 PEM 私钥读取");
    }
    if (this.key.asymmetricKeyType !== "rsa" && this.key.asymmetricKeyType !== "rsa-pss") {
      throw new Error("华为服务账号 private_key 需要是 RSA 私钥");
    }
  }

  private authorizationToken(): string {
    const issuedAt = Math.floor(this.now() / 1000);
    if (this.cached && issuedAt >= this.cached.issuedAt && issuedAt < this.cached.expiresAt - 60) {
      return this.cached.token;
    }
    const expiresAt = issuedAt + 3600;
    const encode = (value: object) => Buffer.from(JSON.stringify(value)).toString("base64url");
    const header = encode({ alg: "PS256", typ: "JWT", kid: this.account.keyId });
    const payload = encode({ aud: JWT_AUDIENCE, iss: this.account.subAccount, iat: issuedAt, exp: expiresAt });
    const data = `${header}.${payload}`;
    const signature = sign("sha256", Buffer.from(data), {
      key: this.key, padding: constants.RSA_PKCS1_PSS_PADDING, saltLength: 32,
    });
    const token = `${data}.${signature.toString("base64url")}`;
    this.cached = { token, expiresAt, issuedAt };
    return token;
  }

  async send(token: string, message: Message): Promise<void> {
    const clip = (value: string, length: number) => Array.from(value).slice(0, length).join("");
    const ttl = message.expiresAt ? Math.floor((Date.parse(message.expiresAt) - this.now()) / 1000) : null;
    if (ttl !== null && ttl < 0) throw new Error("消息已过期");
    const payload = {
      target: { token: [token] },
      payload: {
        notification: {
          category: this.category,
          title: clip(message.title ?? `来自 ${message.senderName}`, 64),
          body: message.burnAfterRead ? "收到一条阅后即焚消息，打开 Lethe Push 查看。" : clip(message.content, 240),
          appMessageId: message.id,
          clickAction: { actionType: 0, data: { messageId: message.id } },
        },
      },
      ...(ttl === null ? {} : { pushOptions: { ttl: Math.min(ttl, 1_296_000) } }),
    };
    let response: Response;
    try {
      response = await fetch(this.endpoint, {
        method: "POST",
        headers: {
          authorization: `Bearer ${this.authorizationToken()}`,
          "content-type": "application/json",
          "push-type": "0",
        },
        body: JSON.stringify(payload),
        signal: AbortSignal.timeout(5000),
        redirect: "error",
      });
    } catch {
      throw new Error("Huawei Push Kit 请求失败或超时");
    }
    const json: unknown = await response.json().catch(() => undefined);
    const code = json && typeof json === "object" && "code" in json && /^\d{8}$/.test(String(json.code))
      ? String(json.code) : undefined;
    if (response.status === 401) this.cached = undefined;
    if (!response.ok || code !== "80000000") {
      throw new Error(`Huawei Push Kit HTTP ${response.status}${code ? ` / ${code}` : ""}`);
    }
  }
}
