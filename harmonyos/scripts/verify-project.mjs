import { readFileSync, readdirSync, existsSync } from "node:fs";
import { createRequire } from "node:module";
import { basename, dirname, extname, join, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { crc32, inflateSync } from "node:zlib";

const root = fileURLToPath(new URL("../", import.meta.url));
const require = createRequire(new URL("../../server/package.json", import.meta.url));
const json5 = require("json5");
const typescript = require("typescript");
const skipped = new Set([".hvigor", ".idea", "build", "oh_modules", "signing"]);
const errors = [];
const parsed = new Map();
const statistics = { json: 0, references: 0, png: 0, ets: 0 };

const kitExports = {
  "@kit.AbilityKit": ["AbilityConstant", "UIAbility", "Want", "common", "wantAgent"],
  "@kit.ArkUI": ["promptAction", "window"],
  "@kit.ArkTS": ["url", "util"],
  "@kit.ArkData": ["preferences"],
  "@kit.NetworkKit": ["http", "webSocket"],
  "@kit.NotificationKit": ["notificationManager"],
  "@kit.PushKit": ["pushService"],
  "@kit.BasicServicesKit": ["BusinessError", "pasteboard"],
  "@kit.BackgroundTasksKit": ["backgroundTaskManager"],
  "@kit.PerformanceAnalysisKit": ["hilog"],
};

function list(directory) {
  return readdirSync(directory, { withFileTypes: true }).flatMap((entry) => {
    const path = join(directory, entry.name);
    if (entry.isDirectory()) return skipped.has(entry.name) ? [] : list(path);
    return entry.isFile() ? [path] : [];
  });
}

function error(file, message) {
  errors.push(relative(root, file) + " — " + message);
}

const files = list(root);
for (const file of files) {
  const extension = extname(file);
  if (extension === ".json" || extension === ".json5") {
    try {
      const text = readFileSync(file, "utf8");
      const data = extension === ".json" ? JSON.parse(text) : json5.parse(text);
      parsed.set(file, data);
      statistics.json++;
    } catch (reason) {
      error(file, reason.message);
    }
  }
}

function resources(base) {
  const index = new Set();
  for (const file of files) {
    if (!file.startsWith(base + "/")) continue;
    const [kind] = relative(base, file).split("/");
    if (kind === "element") {
      for (const [type, values] of Object.entries(parsed.get(file) ?? {})) {
        if (!Array.isArray(values)) continue;
        for (const entry of values) {
          if (typeof entry.name === "string") index.add(type + ":" + entry.name);
        }
      }
    } else if (kind === "media" || kind === "profile") {
      index.add(kind + ":" + basename(file, extname(file)));
    }
  }
  return index;
}

const app = resources(join(root, "AppScope/resources/base"));
const entry = resources(join(root, "entry/src/main/resources/base"));
for (const resource of resources(join(root, "entry/src/main/resources/dark"))) {
  if (!entry.has(resource)) error(join(root, "entry/src/main/resources/dark"), "Missing base override for " + resource);
}
const appAndEntry = new Set([...app, ...entry]);
for (const [file, value] of parsed) {
  const scope = file.startsWith(join(root, "AppScope") + "/") ? app : appAndEntry;
  const references = JSON.stringify(value).matchAll(/\$(string|color|media|profile):([A-Za-z0-9_]+)/g);
  for (const [, type, name] of references) {
    statistics.references++;
    if (!scope.has(type + ":" + name)) error(file, "Missing $" + type + ":" + name);
  }
}

function verifyPNG(file) {
  const png = readFileSync(file);
  if (png.subarray(0, 8).toString("hex") !== "89504e470d0a1a0a") throw new Error("Invalid PNG signature");
  const imageData = [];
  let dimensions;
  let closed = false;
  for (let offset = 8; offset + 12 <= png.length;) {
    const length = png.readUInt32BE(offset);
    const end = offset + length + 12;
    if (end > png.length) throw new Error("Truncated PNG chunk");
    const name = png.toString("ascii", offset + 4, offset + 8);
    const payload = png.subarray(offset + 8, end - 4);
    if (crc32(png.subarray(offset + 4, end - 4)) !== png.readUInt32BE(end - 4)) {
      throw new Error("Invalid " + name + " CRC");
    }
    if (name === "IHDR" && offset === 8 && length === 13) {
      const width = payload.readUInt32BE(0);
      const height = payload.readUInt32BE(4);
      if (!width || !height || payload[8] !== 8 || payload[9] !== 6 || payload[12] !== 0) {
        throw new Error("Expected a non-interlaced 8-bit RGBA icon");
      }
      dimensions = { width, height };
    }
    if (name === "IDAT") imageData.push(payload);
    if (name === "IEND" && length === 0 && end === png.length) closed = true;
    offset = end;
  }
  if (!dimensions || !closed || !imageData.length) throw new Error("Missing PNG image chunks");
  const expected = dimensions.height * (1 + dimensions.width * 4);
  if (inflateSync(Buffer.concat(imageData), { maxOutputLength: expected }).length !== expected) {
    throw new Error("Invalid PNG scanlines");
  }
}

for (const file of files.filter((name) => name.endsWith(".png"))) {
  try {
    verifyPNG(file);
    statistics.png++;
  } catch (reason) {
    error(file, reason.message);
  }
}
for (const icon of [
  "AppScope/resources/base/media/app_icon.png",
  "entry/src/main/resources/base/media/app_icon.png",
  "entry/src/main/resources/base/media/startIcon.png",
]) {
  if (!existsSync(join(root, icon))) error(join(root, icon), "Missing required PNG");
}

function verifyArkTS(file) {
  const source = readFileSync(file, "utf8");
  for (const [, type, name] of source.matchAll(/\$r\(\s*['"]app\.(string|color|media|profile)\.([A-Za-z0-9_]+)['"]\s*\)/g)) {
    statistics.references++;
    if (!appAndEntry.has(type + ":" + name)) error(file, "Missing app." + type + "." + name);
  }
  for (const [, names, specifier] of source.matchAll(/import\s+([\s\S]+?)\s+from\s+['"]([^'"]+)['"]/g)) {
    if (specifier.startsWith(".")) {
      if (!existsSync(resolve(dirname(file), specifier + ".ets"))) error(file, "Unresolved ETS import " + specifier);
      continue;
    }
    const allowed = kitExports[specifier];
    for (const name of names.replace(/[{}]/g, "").split(",").map((name) => name.trim()).filter(Boolean)) {
      if (!allowed?.includes(name)) error(file, "Unrecognised kit export " + name + " from " + specifier);
    }
  }
  const scanner = typescript.createScanner(typescript.ScriptTarget.Latest, true, typescript.LanguageVariant.Standard, source);
  for (let token = scanner.scan(); token !== typescript.SyntaxKind.EndOfFileToken; token = scanner.scan()) {
    if ([typescript.SyntaxKind.AnyKeyword, typescript.SyntaxKind.VarKeyword, typescript.SyntaxKind.UnknownKeyword].includes(token)) {
      error(file, "Forbidden ArkTS token " + scanner.getTokenText());
    }
  }
  if (/\b(?:const|let)\s+[A-Za-z_$][\w$]*\s*=\s*\{/.test(source)) {
    error(file, "Object-literal variable initializers require an explicit type");
  }
  if (!source.includes("@Component")) {
    const ast = typescript.createSourceFile(file, source, typescript.ScriptTarget.Latest, true, typescript.ScriptKind.TS);
    for (const diagnostic of ast.parseDiagnostics) {
      error(file, typescript.flattenDiagnosticMessageText(diagnostic.messageText, "\n"));
    }
  }
  statistics.ets++;
}

for (const file of files.filter((name) => name.endsWith(".ets"))) verifyArkTS(file);

const manifest = join(root, "entry/src/main/module.json5");
const moduleConfig = parsed.get(manifest)?.module;
const ability = moduleConfig?.abilities?.find((item) => item.name === "EntryAbility");
if (!ability?.srcEntry || !existsSync(resolve(dirname(manifest), ability.srcEntry))) error(manifest, "Missing EntryAbility source");
if (!ability?.backgroundModes?.includes("dataTransfer")) error(manifest, "Missing dataTransfer background mode");
for (const name of ["INTERNET", "PUBLISH_NOTIFICATION", "KEEP_BACKGROUND_RUNNING"]) {
  if (!moduleConfig?.requestPermissions?.some((permission) => permission.name === "ohos.permission." + name)) {
    error(manifest, "Missing permission " + name);
  }
}
const pageProfile = join(root, "entry/src/main/resources/base/profile/main_pages.json");
const pages = parsed.get(pageProfile)?.src;
if (!Array.isArray(pages) || !pages.length) error(pageProfile, "No Stage pages listed");
for (const path of pages ?? []) {
  if (!existsSync(join(root, "entry/src/main/ets", path + ".ets"))) error(pageProfile, "Missing page " + path);
}

if (errors.length) {
  for (const issue of errors) console.error(issue);
  process.exitCode = 1;
} else {
  console.log("HarmonyOS static checks passed — " + statistics.json + " JSON/JSON5 files, " +
    statistics.references + " resource references, " + statistics.png + " PNGs, " + statistics.ets + " ArkTS files.");
}
