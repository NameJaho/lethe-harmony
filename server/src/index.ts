import { createServer } from "node:http";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
import { lanUrls, readConfig } from "./config.js";
import type { Config } from "./config.js";
import { PushDatabase } from "./db.js";
import { huaweiPushFromEnv } from "./huawei-push.js";
import type { HuaweiPush } from "./huawei-push.js";
import { createRoutes } from "./routes.js";
import { WebSocketHub } from "./ws.js";

interface ServerOptions {
  config?: Config;
  huawei?: HuaweiPush;
  now?: () => number;
}

export function createPushServer({
  config = readConfig(), now = Date.now, huawei: adapter,
}: ServerOptions = {}) {
  const huawei = config.huaweiPushEnabled ? adapter ?? huaweiPushFromEnv(process.env, now) : undefined;
  const db = new PushDatabase(config.dbPath);
  const secret = config.channelSecret || db.channelSecret();
  const hub = new WebSocketHub(db, secret, now);
  const addresses = () => {
    const address = server.address();
    return lanUrls(config.host, address && typeof address !== "string" ? address.port : config.port);
  };
  const routes = createRoutes({ db, hub, secret, huawei, now, addresses });
  const server = createServer(routes.handle);
  server.requestTimeout = 15_000;
  server.on("upgrade", (request, socket, head) => {
    try {
      hub.upgrade(request, socket, head);
    } catch {
      socket.end("HTTP/1.1 400 Bad Request\r\nConnection: close\r\nContent-Length: 0\r\n\r\n");
    }
  });
  routes.cleanup(now());
  const cleanup = setInterval(() => {
    try {
      routes.cleanup(now());
    } catch (error) {
      console.error("Expiry cleanup failed", error);
    }
  }, config.cleanupIntervalMs).unref();

  let closing: Promise<void> | undefined;
  return {
    server,
    secret,
    addresses,
    listen(): Promise<number> {
      return new Promise((resolvePort, reject) => {
        server.once("error", reject);
        server.listen(config.port, config.host, () => {
          server.off("error", reject);
          const address = server.address();
          if (!address || typeof address === "string") return reject(new Error("No TCP listening address"));
          resolvePort(address.port);
        });
      });
    },
    close(): Promise<void> {
      closing ??= new Promise<void>((resolveClose) => {
        clearInterval(cleanup);
        hub.close();
        server.close(() => {
          db.close();
          resolveClose();
        });
      });
      return closing;
    },
  };
}

async function main(): Promise<void> {
  try {
    process.loadEnvFile();
  } catch (error) {
    if ((error as NodeJS.ErrnoException).code !== "ENOENT") throw error;
  }
  const config = readConfig();
  const app = createPushServer({ config });
  let port: number;
  try {
    port = await app.listen();
  } catch (error) {
    await app.close();
    throw error;
  }
  const localHost = ["0.0.0.0", "::"].includes(config.host) ? "127.0.0.1" : config.host;
  console.log(`Lethe Push | http://${localHost.includes(":") ? `[${localHost}]` : localHost}:${port}`);
  for (const url of app.addresses()) console.log(`LAN | ${url}`);
  if (!config.channelSecret) console.log(`CHANNEL_SECRET (SQLite) | ${app.secret}`);
  else console.log("CHANNEL_SECRET | 已从环境变量加载");
  console.log(`Huawei Push Kit V3 | ${config.huaweiPushEnabled ? "已启用" : "未启用"}`);
  const shutdown = () => { void app.close(); };
  process.once("SIGINT", shutdown);
  process.once("SIGTERM", shutdown);
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  main().catch((error: unknown) => {
    console.error(error instanceof Error ? error.message : String(error));
    process.exitCode = 1;
  });
}
