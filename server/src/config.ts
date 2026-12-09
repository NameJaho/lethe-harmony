import { networkInterfaces } from "node:os";
import { resolve } from "node:path";

export interface Config {
  host: string;
  port: number;
  dbPath: string;
  channelSecret: string;
  huaweiPushEnabled: boolean;
  cleanupIntervalMs: number;
}

export function readConfig(env: NodeJS.ProcessEnv = process.env): Config {
  const port = Number(env.PORT || "8787");
  if (!Number.isInteger(port) || port < 0 || port > 65535) {
    throw new Error("PORT must be an integer between 0 and 65535");
  }
  return {
    host: env.HOST || "0.0.0.0",
    port,
    dbPath: resolve(env.DB_PATH || "./data/lethe-push.sqlite"),
    channelSecret: env.CHANNEL_SECRET?.trim() ?? "",
    huaweiPushEnabled: env.HUAWEI_PUSH_ENABLED === "true",
    cleanupIntervalMs: 30_000,
  };
}

export function lanUrls(host: string, port: number): string[] {
  const urls = new Set<string>();
  for (const addresses of Object.values(networkInterfaces())) {
    for (const address of addresses ?? []) {
      if (address.family !== "IPv4" || address.internal) continue;
      if (host !== "0.0.0.0" && host !== "::" && address.address !== host) continue;
      urls.add(`http://${address.address}:${port}`);
    }
  }
  return [...urls];
}
