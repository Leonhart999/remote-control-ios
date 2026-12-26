import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const TOKENS_PATH = path.join(ROOT, "spec/mobile/tokens.json");
const STRINGS_PATH = path.join(ROOT, "spec/mobile/strings.json");
const OUTPUTS = {
  android: path.join(ROOT, "apps/rc-android/app/src/main/java/com/rc/android/ui/MobileUiSpec.kt"),
  ios: path.join(ROOT, "apps/rc-ios/RemoteControl/UI/MobileUiSpec.swift"),
  harmony: path.join(ROOT, "apps/rc-harmonyos/entry/src/main/ets/v2/ui/MobileUiSpec.ts"),
};

const HEX_RGBA = /^#[0-9A-Fa-f]{8}$/;
const PLACEHOLDER = /\{([a-zA-Z][a-zA-Z0-9_]*)\}/g;

function readJsonNoDupTopKeys(filePath) {
  const raw = fs.readFileSync(filePath, "utf8");
  const value = JSON.parse(raw);
  // Track depth in valid JSON, not indentation: a compact or escaped key can duplicate one too.
  const seen = new Set();
  let depth = 0;
  for (const match of raw.matchAll(/"(?:\\.|[^"\\])*"\s*:?|[{}\[\]]/g)) {
    const token = match[0];
    if (token === "{" || token === "[") depth++;
    else if (token === "}" || token === "]") depth--;
    else if (depth === 1 && token.endsWith(":")) {
      const key = JSON.parse(token.slice(0, -1));
      if (seen.has(key)) throw new Error(`${filePath}: duplicate key "${key}"`);
      seen.add(key);
    }
  }
  return value;
}

function assertFiniteNumbers(obj, section) {
  if (!obj || typeof obj !== "object") throw new Error(`tokens.json: missing "${section}"`);
  for (const [k, v] of Object.entries(obj)) {
    if (typeof v !== "number" || !Number.isFinite(v)) {
      throw new Error(`tokens.json: ${section}.${k} must be a finite number`);
    }
  }
}

function validateTokens(tokens) {
  assertFiniteNumbers(tokens.dock, "dock");
  assertFiniteNumbers(tokens.gesture, "gesture");
  assertFiniteNumbers(tokens.hubLayout, "hubLayout");
  assertFiniteNumbers(tokens.displaySpec, "displaySpec");
  assertFiniteNumbers(tokens.radii, "radii");
  assertFiniteNumbers(tokens.controlCenter, "controlCenter");
  const { standaloneRotate, toggleActiveFill, toggleActiveInk } = tokens.capsule;
  if (typeof standaloneRotate !== "boolean" || ![toggleActiveFill, toggleActiveInk].every((v) => HEX_RGBA.test(v))) {
    throw new Error("tokens.json: capsule needs a boolean rotate flag and two #RRGGBBAA colors");
  }
  const { controlCenterMenuOrder, ...iosMetrics } = tokens.platformOverrides.ios;
  assertFiniteNumbers(iosMetrics, "platformOverrides.ios");
  assertFiniteNumbers(tokens.platformOverrides.harmonyos, "platformOverrides.harmonyos");
  for (const order of [tokens.controlCenterMenuOrder, controlCenterMenuOrder]) {
    if (!Array.isArray(order) || !order.length || order.some((id) => !/^[a-z][A-Za-z0-9]*$/.test(id)) ||
        new Set(order).size !== order.length) throw new Error("tokens.json: invalid control center menu order");
  }
  for (const mode of ["dark", "light"]) {
    const palette = tokens.colors?.[mode];
    if (!palette || typeof palette !== "object") throw new Error(`tokens.json: missing colors.${mode}`);
    for (const [k, v] of Object.entries(palette)) {
      if (typeof v !== "string" || !HEX_RGBA.test(v)) {
        throw new Error(`tokens.json: colors.${mode}.${k} must be #RRGGBBAA (got ${v})`);
      }
    }
  }
  const darkKeys = Object.keys(tokens.colors.dark).sort().join(",");
  const lightKeys = Object.keys(tokens.colors.light).sort().join(",");
  if (darkKeys !== lightKeys) throw new Error("tokens.json: colors.dark and colors.light keys differ");
}

function placeholdersOf(str) {
  return [...new Set([...str.matchAll(PLACEHOLDER)].map((m) => m[1]))].sort();
}

function validateStrings(strings) {
  const helpers = new Set(["prefersChinese", "resolve"]);
  for (const [key, entry] of Object.entries(strings)) {
    const fn = toCamel(key);
    if (!/^[a-z][a-zA-Z0-9]*(\.[a-z][a-zA-Z0-9]*)*$/.test(key) || helpers.has(fn)) {
      throw new Error(`strings.json: invalid or colliding helper ${key} -> ${fn}`);
    }
    helpers.add(fn);
    for (const lang of ["zh", "en"]) {
      if (typeof entry?.[lang] !== "string" || entry[lang].length === 0) {
        throw new Error(`strings.json: ${key}.${lang} must be a non-empty string`);
      }
    }
    const declared = [...(entry.args ?? [])].sort();
    const zhArgs = placeholdersOf(entry.zh);
    const enArgs = placeholdersOf(entry.en);
    if (zhArgs.join(",") !== enArgs.join(",")) {
      throw new Error(`strings.json: ${key} placeholder mismatch zh=[${zhArgs}] en=[${enArgs}]`);
    }
    if (declared.join(",") !== zhArgs.join(",")) {
      throw new Error(`strings.json: ${key} args=[${declared}] does not match placeholders=[${zhArgs}]`);
    }
  }
}

const toCamel = (key) => key.replace(/\.([a-zA-Z0-9])/g, (_, c) => c.toUpperCase());
const rgbaToArgb = (hex) => hex.slice(7, 9).toUpperCase() + hex.slice(1, 7).toUpperCase();
const esc = (s) => JSON.stringify(s);
const escKt = (s) => JSON.stringify(s).replace(/\$/g, "\\$");
const fmtNum = (n) => String(n);
const fmtKtDp = (n) => `${fmtNum(n)}.dp`;
const fmtKtFloat = (n) => `${fmtNum(n)}f`;
const fmtSwiftColor = (hex) => {
  const r = parseInt(hex.slice(1, 3), 16) / 255;
  const g = parseInt(hex.slice(3, 5), 16) / 255;
  const b = parseInt(hex.slice(5, 7), 16) / 255;
  const a = parseInt(hex.slice(7, 9), 16) / 255;
  const f = (x) => Number(x.toFixed(4));
  return `Color(.sRGB, red: ${f(r)}, green: ${f(g)}, blue: ${f(b)}, opacity: ${f(a)})`;
};

const upper = (key) => key[0].toUpperCase() + key.slice(1);
const tokenGroups = ["dock", "gesture", "hubLayout", "displaySpec", "radii", "controlCenter"];

// Only the existing grouped surface forwards; the flat API is generated from literals.
function groupedAliases(tokens, target) {
  const ts = target === "harmony", kt = target === "android";
  const wrapper = kt ? "object" : "enum";
  function group(parts, values, indent) {
    const name = parts[parts.length - 1];
    const head = ts ? `${indent}${name}: {` : `${indent}${wrapper} ${upper(name)} {`;
    const body = Object.entries(values).flatMap(([key, value]) => {
      const path = [...parts, key];
      if (typeof value === "object") return group(path, value, indent + "    ");
      let flat = toCamel(path.join("."));
      // Swift's Theme.Radius.inner still consumes Radii.card at the original 16pt.
      if (target === "ios" && flat === "radiiCard") flat = "panelInnerRadius";
      const constant = ["gesture", "displaySpec", "hubLayout"].includes(name);
      const line = ts ? `${key}: flatTokens.${flat},` : kt
        ? `${constant ? "const " : ""}val ${key} = MobileUiTokens.${flat}`
        : `static let ${key} = MobileUiTokens.${flat}`;
      return indent + "    " + line;
    });
    return [head, ...body, indent + (ts ? "}," : "}")];
  }
  return [...tokenGroups, "colors"].flatMap((key) => group([key], tokens[key], ts ? "  " : "    "));
}

function groupedTokenPaths(tokens) {
  return [
    ...tokenGroups.flatMap((g) => Object.keys(tokens[g]).map((k) => [g, k])),
    ...["dark", "light"].flatMap((mode) => Object.keys(tokens.colors[mode]).map((k) => ["colors", mode, k])),
  ];
}

function menuIds(tokens) {
  return [...new Set([...tokens.controlCenterMenuOrder, ...tokens.platformOverrides.ios.controlCenterMenuOrder])];
}

// Direct flat API for the new shells; the current native pages still consume grouped names.
function flatTokens(tokens, target) {
  const ts = target === "harmony", kt = target === "android";
  const decl = (key, expression, constant = false) => ts ? `  ${key}: ${expression},`
    : kt ? `    ${constant ? "const " : ""}val ${key} = ${expression}`
    : `    static let ${key} = ${expression}`;
  const color = (value) => ts ? esc("#" + rgbaToArgb(value)) : kt ? `Color(0x${rgbaToArgb(value)})` : fmtSwiftColor(value);
  const metrics = target === "ios" ? tokens.platformOverrides.ios : ts ? tokens.platformOverrides.harmonyos : {};
  const { controlCenterMenuOrder = tokens.controlCenterMenuOrder, ...platformMetrics } = metrics;
  const order = controlCenterMenuOrder.map((key) => ts ? esc(key) : kt ? "MobileControlCenterMenuItem." + upper(key) : "." + key);
  return [
    ...groupedTokenPaths(tokens).map((parts) => {
      const key = toCamel(parts.join("."));
      const value = parts.reduce((obj, key) => obj[key], tokens);
      const [group, field] = parts;
      if (group === "colors") return decl(key, color(value));
      const dp = ["dock", "radii", "controlCenter"].includes(group);
      const float = group === "hubLayout" || (group === "gesture" && field.endsWith("Dp"));
      const literal = ts ? value : kt
        ? (dp ? fmtKtDp(value) : float ? fmtKtFloat(value) : group === "gesture" ? value + "L" : value)
        : (dp || float ? `CGFloat(${value})` : value);
      return decl(key, literal, !dp);
    }),
    decl("capsuleStandaloneRotate", tokens.capsule.standaloneRotate, true),
    decl("capsuleToggleActiveFill", color(tokens.capsule.toggleActiveFill)),
    decl("capsuleToggleActiveInk", color(tokens.capsule.toggleActiveInk)),
    ...Object.entries(platformMetrics).map(([key, value]) => decl(key, ts ? value : `CGFloat(${value})`)),
    decl("controlCenterMenuOrder", ts ? `[${order.join(", ")}] as const` : kt ? `listOf(${order.join(", ")})` : `[${order.join(", ")}] as [MobileControlCenterMenuItem]`),
  ];
}

function genNativeStringBody(strings, kt) {
  const indent = "    ";
  const quote = kt ? escKt : esc;
  const template = (s) => quote(s).replace(PLACEHOLDER, (_, name) => kt ? "${" + name + "}" : "\\(" + name + ")");
  const lines = [kt
    ? "    fun resolve(zh: Boolean, key: String, args: Map<String, String> = emptyMap()): String = when (key) {"
    : "    static func resolve(isChinese: Bool, key: String, args: [String: String] = [:]) -> String { switch key {"];
  for (const [key, {args = []}] of Object.entries(strings)) {
    const params = [kt ? "zh" : "isChinese: isChinese", ...args.map((name) =>
      (kt ? "" : name + ": ") + `args[${quote(name)}] ${kt ? "?:" : "??"} "{${name}}"`)];
    const call = `${toCamel(key)}(${params.join(", ")})`;
    lines.push(kt ? `        ${quote(key)} -> ${call}` : `        case ${quote(key)}: return ${call}`);
  }
  lines.push(kt ? "        else -> key" : "        default: return key", kt ? "    }" : "    } }", "");
  for (const [key, { zh, en, args = [] }] of Object.entries(strings)) {
    const params = [kt ? "zh: Boolean" : "isChinese: Bool", ...args.map((name) => name + ": String")].join(", ");
    const signature = `${toCamel(key)}(${params})`;
    lines.push(indent + (kt ? `fun ${signature}: String = if (zh) ${template(zh)} else ${template(en)}`
      : `static func ${signature} -> String { isChinese ? ${template(zh)} : ${template(en)} }`));
  }
  return lines;
}

function genKotlin(tokens, strings) {
  const lines = [
    "// GENERATED BY tools/gen-mobile-spec.mjs — DO NOT EDIT.",
    "package com.rc.android.ui",
    "",
    "import androidx.compose.ui.graphics.Color",
    "import androidx.compose.ui.unit.dp",
    "",
    `enum class MobileControlCenterMenuItem { ${menuIds(tokens).map(upper).join(", ")} }`,
    "",
    "object MobileUiTokens {",
    ...flatTokens(tokens, "android"),
    "",
    ...groupedAliases(tokens, "android"),
    "}",
    "",
    "object MobileUiStrings {",
    "    fun prefersChinese(languageCode: String?): Boolean =",
    '        languageCode?.startsWith("zh", ignoreCase = true) == true',
    "",
    ...genNativeStringBody(strings, true),
    "}",
    "",
  ];
  return lines.join("\n");
}

function genSwift(tokens, strings) {
  const lines = [
    "// GENERATED BY tools/gen-mobile-spec.mjs — DO NOT EDIT.",
    "import SwiftUI",
    "",
    `enum MobileControlCenterMenuItem: String { case ${menuIds(tokens).join(", ")} }`,
    "",
    "enum MobileUiTokens {",
    ...flatTokens(tokens, "ios"),
    "",
    ...groupedAliases(tokens, "ios"),
    "}",
    "",
    "enum MobileUiStrings {",
    "    static func prefersChinese(languageCode: String?) -> Bool {",
    '        guard let code = languageCode?.lowercased() else { return false }',
    '        return code.hasPrefix("zh")',
    "    }",
    "",
    ...genNativeStringBody(strings, false),
    "}",
    "",
  ];
  return lines.join("\n");
}

function genTs(tokens, strings) {
  const lines = [
    "// GENERATED BY tools/gen-mobile-spec.mjs — DO NOT EDIT.",
    "",
    "const flatTokens = {",
    ...flatTokens(tokens, "harmony"),
    "} as const;",
    "",
    "export const MobileUiTokens = {",
    "  ...flatTokens,",
    ...groupedAliases(tokens, "harmony"),
    "} as const;",
    "",
    "interface MobileUiStringEntry {",
    "  readonly zh: string;",
    "  readonly en: string;",
    "}",
    "",
    "const entries: Record<string, MobileUiStringEntry> = {",
    ...Object.entries(strings).map(([k, v]) => `  ${esc(k)}: { zh: ${esc(v.zh)}, en: ${esc(v.en)} },`),
    "};",
    "",
    "function resolve(zh: boolean, key: string, args?: Record<string, string>): string {",
    "  if (!Object.prototype.hasOwnProperty.call(entries, key)) return key;",
    "  const raw = zh ? entries[key].zh : entries[key].en;",
    "  if (!args) return raw;",
    "  return raw.replace(/\\{([a-zA-Z][a-zA-Z0-9_]*)\\}/g, (token, name: string) =>",
    "    Object.prototype.hasOwnProperty.call(args, name) ? args[name] : token);",
    "}",
    "",
    "export const MobileUiStrings = {",
    '  prefersChinese(languageCode?: string | null): boolean { return languageCode?.toLowerCase().startsWith("zh") === true; },',
    "  resolve,",
    ...Object.entries(strings).map(([key, entry]) => {
      const args = entry.args ?? [];
      const params = ["zh: boolean", ...args.map((name) => name + ": string")].join(", ");
      return `  ${toCamel(key)}(${params}): string { return resolve(zh, ${esc(key)}${args.length ? ", { " + args.join(", ") + " }" : ""}); },`;
    }),
    "};",
    "",
  ];
  return lines.join("\n");
}

const isCheck = process.argv.includes("--check");
const tokens = readJsonNoDupTopKeys(TOKENS_PATH);
const strings = readJsonNoDupTopKeys(STRINGS_PATH);
validateTokens(tokens);
validateStrings(strings);

const generated = {
  android: genKotlin(tokens, strings),
  ios: genSwift(tokens, strings),
  harmony: genTs(tokens, strings),
};

if (isCheck) {
  let drifted = false;
  for (const [target, content] of Object.entries(generated)) {
    const outPath = OUTPUTS[target];
    if (!fs.existsSync(outPath)) {
      console.error(`DRIFT [${target}]: missing ${outPath}`);
      drifted = true;
      continue;
    }
    const existing = fs.readFileSync(outPath, "utf8").replace(/\r\n/g, "\n");
    if (existing !== content) {
      const a = existing.split("\n");
      const b = content.split("\n");
      let line = 1;
      for (let i = 0; i < Math.max(a.length, b.length); i++) {
        if (a[i] !== b[i]) {
          line = i + 1;
          break;
        }
      }
      console.error(`DRIFT [${target}]: ${outPath} differs at line ${line}`);
      drifted = true;
    }
  }
  if (drifted) process.exit(1);
  console.log("OK: all generated mobile UI spec files are up to date.");
} else {
  for (const [target, content] of Object.entries(generated)) {
    const outPath = OUTPUTS[target];
    fs.mkdirSync(path.dirname(outPath), { recursive: true });
    fs.writeFileSync(outPath, content, "utf8");
    console.log(`Generated ${outPath}`);
  }
}
