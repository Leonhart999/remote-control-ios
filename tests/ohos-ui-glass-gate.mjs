import { existsSync, readdirSync, readFileSync } from 'node:fs';
import { basename, join, relative, sep } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const tokensPath = join(root, 'spec/mobile/tokens.json');
const ui = join(root, 'apps/rc-harmonyos/entry/src/main/ets/v2/ui');
const toolbar = join(ui, 'FullscreenToolbar.ets');
const forbidden = /\b(?:systemMaterial|HdsSheet|illuminatedBorder|AmbientHalo|SubtleGlassRing|HubTrayPrismOverlay|GlassRimStroke|CapsuleRimCanvas|SymbolRenderingStrategy\s*\.\s*HIERARCHICAL|AdaptiveColor\s*\.\s*AVERAGE)\b|@ohos\.arkui\.uiMaterial\b/;

function fail(file, line, message) {
  console.error(`${relative(root, file).split(sep).join('/')}:${line}: ${message}`);
  process.exit(1);
}

function* etsFiles(dir) {
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) yield* etsFiles(path);
    else if (entry.isFile() && entry.name.endsWith('.ets')) yield path;
  }
}

// Mask comments and strings, except the banned module literal. Keep source offsets intact.
function codeOnly(source) {
  return source.replace(/\/\/[^\r\n]*|\/\*[\s\S]*?\*\/|'(?:\\[\s\S]|[^'\\])*'|"(?:\\[\s\S]|[^"\\])*"|`(?:\\[\s\S]|[^`\\])*`/g,
    token => /^(['"])@ohos\.arkui\.uiMaterial\1$/.test(token) ? token : token.replace(/[^\r\n]/g, ' '));
}

const tokens = JSON.parse(readFileSync(tokensPath, 'utf8'));
if (tokens.capsule?.standaloneRotate !== true) fail(tokensPath, 1, 'capsule.standaloneRotate must be true');
if (!existsSync(toolbar)) fail(toolbar, 1, 'missing toolbar with standaloneRotate');
for (const file of etsFiles(ui)) {
  const code = codeOnly(readFileSync(file, 'utf8'));
  const lineAt = index => code.slice(0, index).split('\n').length;
  const hit = forbidden.exec(code);
  if (hit) fail(file, lineAt(hit.index), `forbidden: ${hit[0].replace(/\s+/g, '')}`);

  const name = basename(file);
  if (name === 'VirtualKbmControlCenter.ets') {
    const blur = /\bFloatingGlass\b/.exec(code);
    if (blur) fail(file, lineAt(blur.index), 'nested FloatingGlass');
  }
  if (file === toolbar && !/\bonRotateScreen\s*\(/.test(code)) {
    const declaration = code.search(/\bstruct\s+FullscreenToolbar\b/);
    fail(file, lineAt(Math.max(0, declaration)), 'missing standaloneRotate action (onRotateScreen)');
  }

  // Only these two glass surfaces owned the retired timers; the QR scan beam also ticks at 33 ms.
  if (name !== 'DesignSystem.ets' && name !== 'HubScreen.ets') continue;
  for (const timer of code.matchAll(/\bsetInterval\s*\(/g)) {
    let end = timer.index + timer[0].length;
    for (let depth = 1; end < code.length && depth; end++) {
      if (code[end] === '(') depth++;
      if (code[end] === ')') depth--;
    }
    if (/,\s*(?:33|90|HALO_FRAME_MS)\s*\)$/.test(code.slice(timer.index, end))) {
      fail(file, lineAt(timer.index), 'retired glass interval');
    }
  }
}
console.log('HarmonyOS glass gate passed.');
