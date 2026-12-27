import { DrawContext, Size } from '@kit.ArkUI';
import { common2D, drawing } from '@kit.ArkGraphics2D';
import { deviceInfo } from '@kit.BasicServicesKit';
import { hdsEffect } from '@kit.UIDesignKit';
import { DARK_GLASS_RIM_STOPS } from './Theme';

/** HarmonyOS native system accent color. */
export const OHOS_EMPHASIZE_COLOR: Resource = $r('sys.color.ohos_id_color_emphasize');

/** High-contrast dark-overlay scrim (`alpha = 0xC0 / 255 = 0.753 >= 0.56`). */
export const ROOT_BACKDROP_SCRIM_COLOR: string = '#C0141519';

/** High-contrast text colors on `#C0141519` dark overlay scrim (`>= 5.9:1` worst-case). */
export const DARK_OVERLAY_TEXT_PRIMARY: string = '#FFFFFFFF';
export const DARK_OVERLAY_TEXT_SECONDARY: string = '#FFD8DCE2';
export const DARK_OVERLAY_TEXT_MUTED: string = '#CCFFFFFF';

/** White active pill / button surface and high-contrast dark ink on dark glass overlay. */
export const GLASS_ACTIVE_PILL_BG: string = '#E6FFFFFF';
export const GLASS_ACTIVE_PILL_INK: string = '#FF171A1F';

/**
 * Single-layer root backdrop blur options (Plan D Option 1).
 * Uses dark scrim `alpha >= 0.56` and omits `AdaptiveColor.AVERAGE`.
 */
export const ROOT_BACKDROP_BLUR_OPTIONS: BackgroundEffectOptions = {
  radius: 24,
  saturation: 1.15,
  brightness: 1.0,
  color: ROOT_BACKDROP_SCRIM_COLOR,
};

function parseArgbHexToUint32(hex: string): number {
  const clean: string = hex.startsWith('#') ? hex.substring(1) : hex;
  if (clean.length === 8) {
    return parseInt(clean, 16) >>> 0;
  }
  if (clean.length === 6) {
    return (0xFF000000 | parseInt(clean, 16)) >>> 0;
  }
  return 0xFFFFFFFF;
}

function stopsEqual(a: Array<[number, string]>, b: Array<[number, string]>): boolean {
  if (a === b) {
    return true;
  }
  if (a.length !== b.length) {
    return false;
  }
  for (let i = 0; i < a.length; i++) {
    if (a[i][0] !== b[i][0] || a[i][1] !== b[i][1]) {
      return false;
    }
  }
  return true;
}

/**
 * Lightweight API 12 `DrawModifier` that draws a cached 4-stop diagonal specular glass rim
 * in `drawFront` using native ArkGraphics2D `drawing.Pen` + `drawing.RoundRect`.
 * Zero 2D Canvas views, zero per-frame timers, zero allocations on steady-state redraws.
 */
export class GlassRimDrawModifier extends DrawModifier {
  private cornerRadius: number;
  private strokeWidth: number;
  private stops: Array<[number, string]>;
  private cachedPen: drawing.Pen | undefined = undefined;
  private cachedRoundRect: drawing.RoundRect | undefined = undefined;
  private cachedW: number = -1;
  private cachedH: number = -1;
  private dirty: boolean = true;

  constructor(
    cornerRadius: number = 20,
    strokeWidth: number = 0.9,
    stops: Array<[number, string]> = DARK_GLASS_RIM_STOPS,
  ) {
    super();
    this.cornerRadius = cornerRadius;
    this.strokeWidth = strokeWidth;
    this.stops = stops;
  }

  /**
   * Updates rim parameters in place and invalidates only when a value changed.
   */
  update(
    cornerRadius: number,
    strokeWidth: number = this.strokeWidth,
    stops: Array<[number, string]> = this.stops,
  ): GlassRimDrawModifier {
    if (
      this.cornerRadius === cornerRadius &&
      this.strokeWidth === strokeWidth &&
      stopsEqual(this.stops, stops)
    ) {
      return this;
    }
    this.cornerRadius = cornerRadius;
    this.strokeWidth = strokeWidth;
    this.stops = stops;
    this.dirty = true;
    this.invalidate();
    return this;
  }

  drawFront(drawContext: DrawContext): void {
    const sz: Size = drawContext.sizeInPixel;
    const w: number = sz.width;
    const h: number = sz.height;
    if (w <= 0 || h <= 0 || this.stops.length === 0) {
      return;
    }
    if (
      this.dirty ||
      this.cachedPen === undefined ||
      this.cachedRoundRect === undefined ||
      Math.abs(w - this.cachedW) > 0.5 ||
      Math.abs(h - this.cachedH) > 0.5
    ) {
      const swPx: number = Math.max(1, vp2px(Math.max(0.25, this.strokeWidth)));
      const insetPx: number = swPx * 0.5;
      const rw: number = w - swPx;
      const rh: number = h - swPx;
      if (rw <= 0 || rh <= 0) {
        return;
      }
      const crPx: number = vp2px(Math.max(0, this.cornerRadius));
      const rPx: number = Math.max(0, Math.min(crPx - insetPx, Math.min(rw, rh) * 0.5));

      const colors: Array<number> = [];
      const pos: Array<number> = [];
      if (this.stops.length === 1) {
        const c: number = parseArgbHexToUint32(this.stops[0][1]);
        colors.push(c, c);
        pos.push(0.0, 1.0);
      } else {
        for (let i = 0; i < this.stops.length; i++) {
          pos.push(this.stops[i][0]);
          colors.push(parseArgbHexToUint32(this.stops[i][1]));
        }
      }

      const startPt: common2D.Point = { x: 0, y: 0 };
      const endPt: common2D.Point = { x: w, y: h };
      const shader: drawing.ShaderEffect = drawing.ShaderEffect.createLinearGradient(
        startPt,
        endPt,
        colors,
        drawing.TileMode.CLAMP,
        pos,
      );
      const pen: drawing.Pen = this.cachedPen ?? new drawing.Pen();
      pen.setAntiAlias(true);
      pen.setStrokeWidth(swPx);
      pen.setShaderEffect(shader);

      const rect: common2D.Rect = {
        left: insetPx,
        top: insetPx,
        right: w - insetPx,
        bottom: h - insetPx,
      };
      this.cachedPen = pen;
      this.cachedRoundRect = new drawing.RoundRect(rect, rPx, rPx);
      this.cachedW = w;
      this.cachedH = h;
      this.dirty = false;
    }

    if (this.cachedPen === undefined || this.cachedRoundRect === undefined) {
      return;
    }
    const canvas: drawing.Canvas = drawContext.canvas;
    canvas.attachPen(this.cachedPen);
    canvas.drawRoundRect(this.cachedRoundRect);
    canvas.detachPen();
  }
}

const HUB_GLOW_RGB: Array<number> = [
  0x5AC8FA,
  0x0A84FF,
  0xBF5AF2,
  0xFF375F,
  0xFF9F0A,
  0x5AC8FA,
];
const HUB_GLOW_POS: Array<number> = [0.0, 0.2, 0.4, 0.6, 0.8, 1.0];

function buildGlowColors(alpha: number): Array<number> {
  const a: number = Math.max(0, Math.min(255, Math.round(alpha * 255)));
  const out: Array<number> = [];
  for (let i = 0; i < HUB_GLOW_RGB.length; i++) {
    out.push((((a & 0xFF) << 24) | HUB_GLOW_RGB[i]) >>> 0);
  }
  return out;
}

/**
 * Zero-timer native `DrawModifier` that renders a 5-color blurred outer ambient glow
 * around a target rounded rectangle using ArkGraphics2D `drawing.Brush` + `createSweepGradient`
 * + `createBlurMaskFilter`, with the interior clipped out via `ClipOp.DIFFERENCE`.
 */
export class HubAmbientGlowDrawModifier extends DrawModifier {
  private targetX: number = 0;
  private targetY: number = 0;
  private targetW: number = 0;
  private targetH: number = 0;
  private cornerRadius: number = 14;
  private haloReach: number = 105;
  private isDark: boolean = true;
  private active: boolean = false;
  private cachedInnerBrush: drawing.Brush | undefined = undefined;
  private cachedOuterBrush: drawing.Brush | undefined = undefined;
  private cachedClipRRect: drawing.RoundRect | undefined = undefined;
  private cachedInnerRRect: drawing.RoundRect | undefined = undefined;
  private cachedOuterRRect: drawing.RoundRect | undefined = undefined;
  private dirty: boolean = true;

  update(
    targetX: number,
    targetY: number,
    targetW: number,
    targetH: number,
    cornerRadius: number,
    haloReach: number,
    isDark: boolean,
    active: boolean,
  ): HubAmbientGlowDrawModifier {
    const same: boolean =
      Math.abs(this.targetX - targetX) <= 0.25 &&
      Math.abs(this.targetY - targetY) <= 0.25 &&
      Math.abs(this.targetW - targetW) <= 0.25 &&
      Math.abs(this.targetH - targetH) <= 0.25 &&
      Math.abs(this.cornerRadius - cornerRadius) <= 0.25 &&
      Math.abs(this.haloReach - haloReach) <= 0.25 &&
      this.isDark === isDark &&
      this.active === active;
    if (same) {
      return this;
    }
    const wasInactive: boolean = !this.active;
    this.targetX = targetX;
    this.targetY = targetY;
    this.targetW = targetW;
    this.targetH = targetH;
    this.cornerRadius = cornerRadius;
    this.haloReach = haloReach;
    this.isDark = isDark;
    this.active = active;
    this.dirty = true;
    if (!wasInactive || active) {
      this.invalidate();
    }
    return this;
  }

  drawFront(drawContext: DrawContext): void {
    if (!this.active || this.targetW <= 0 || this.targetH <= 0) {
      return;
    }
    const sz: Size = drawContext.sizeInPixel;
    if (sz.width <= 0 || sz.height <= 0) {
      return;
    }
    if (
      this.dirty ||
      this.cachedInnerBrush === undefined ||
      this.cachedOuterBrush === undefined ||
      this.cachedClipRRect === undefined ||
      this.cachedInnerRRect === undefined ||
      this.cachedOuterRRect === undefined
    ) {
      const xPx: number = vp2px(this.targetX);
      const yPx: number = vp2px(this.targetY);
      const wPx: number = vp2px(this.targetW);
      const hPx: number = vp2px(this.targetH);
      if (wPx <= 0 || hPx <= 0) {
        return;
      }
      const rPx: number = Math.max(0, Math.min(vp2px(Math.max(0, this.cornerRadius)), Math.min(wPx, hPx) * 0.5));
      const reachPx: number = Math.max(1, vp2px(Math.max(8, this.haloReach)));
      const centerPt: common2D.Point = {
        x: xPx + wPx * 0.5,
        y: yPx + hPx * 0.5,
      };

      const outerAlpha: number = this.isDark ? 0.24 : 0.16;
      const innerAlpha: number = this.isDark ? 0.42 : 0.30;
      const outerSigmaPx: number = Math.max(1, reachPx * 0.42);
      const innerSigmaPx: number = Math.max(1, reachPx * 0.16);
      const outerOutsetPx: number = reachPx * 0.10;
      const innerOutsetPx: number = reachPx * 0.03;

      const outerShader: drawing.ShaderEffect = drawing.ShaderEffect.createSweepGradient(
        centerPt,
        buildGlowColors(outerAlpha),
        drawing.TileMode.CLAMP,
        0,
        360,
        HUB_GLOW_POS,
      );
      const innerShader: drawing.ShaderEffect = drawing.ShaderEffect.createSweepGradient(
        centerPt,
        buildGlowColors(innerAlpha),
        drawing.TileMode.CLAMP,
        0,
        360,
        HUB_GLOW_POS,
      );

      const outerBrush: drawing.Brush = this.cachedOuterBrush ?? new drawing.Brush();
      outerBrush.setAntiAlias(true);
      outerBrush.setAlpha(255);
      outerBrush.setShaderEffect(outerShader);
      outerBrush.setMaskFilter(drawing.MaskFilter.createBlurMaskFilter(drawing.BlurType.NORMAL, outerSigmaPx));

      const innerBrush: drawing.Brush = this.cachedInnerBrush ?? new drawing.Brush();
      innerBrush.setAntiAlias(true);
      innerBrush.setAlpha(255);
      innerBrush.setShaderEffect(innerShader);
      innerBrush.setMaskFilter(drawing.MaskFilter.createBlurMaskFilter(drawing.BlurType.NORMAL, innerSigmaPx));

      const clipRect: common2D.Rect = {
        left: xPx,
        top: yPx,
        right: xPx + wPx,
        bottom: yPx + hPx,
      };
      const outerRect: common2D.Rect = {
        left: xPx - outerOutsetPx,
        top: yPx - outerOutsetPx,
        right: xPx + wPx + outerOutsetPx,
        bottom: yPx + hPx + outerOutsetPx,
      };
      const innerRect: common2D.Rect = {
        left: xPx - innerOutsetPx,
        top: yPx - innerOutsetPx,
        right: xPx + wPx + innerOutsetPx,
        bottom: yPx + hPx + innerOutsetPx,
      };

      this.cachedOuterBrush = outerBrush;
      this.cachedInnerBrush = innerBrush;
      this.cachedClipRRect = new drawing.RoundRect(clipRect, rPx, rPx);
      this.cachedOuterRRect = new drawing.RoundRect(outerRect, rPx + outerOutsetPx, rPx + outerOutsetPx);
      this.cachedInnerRRect = new drawing.RoundRect(innerRect, rPx + innerOutsetPx, rPx + innerOutsetPx);
      this.dirty = false;
    }

    if (
      this.cachedOuterBrush === undefined ||
      this.cachedInnerBrush === undefined ||
      this.cachedClipRRect === undefined ||
      this.cachedOuterRRect === undefined ||
      this.cachedInnerRRect === undefined
    ) {
      return;
    }
    const canvas: drawing.Canvas = drawContext.canvas;
    canvas.save();
    canvas.clipRoundRect(this.cachedClipRRect, drawing.ClipOp.DIFFERENCE, true);
    canvas.attachBrush(this.cachedOuterBrush);
    canvas.drawRoundRect(this.cachedOuterRRect);
    canvas.detachBrush();
    canvas.attachBrush(this.cachedInnerBrush);
    canvas.drawRoundRect(this.cachedInnerRRect);
    canvas.detachBrush();
    canvas.restore();
  }
}

let hdsInteractiveEffectSupported: boolean | undefined = undefined;

function isHdsInteractiveEffectSupported(): boolean {
  if (hdsInteractiveEffectSupported === undefined) {
    try {
      hdsInteractiveEffectSupported =
        deviceInfo.sdkApiVersion >= 20 &&
        canIUse('SystemCapability.UIDesign.HDSComponent.Core');
    } catch {
      hdsInteractiveEffectSupported = false;
    }
  }
  return hdsInteractiveEffectSupported;
}

/**
 * Optional API 20+ HDS interactive border point-light + press-shadow visual effect.
 * Returns `undefined` on API < 20 or simulator environments without UIDesignKit HDS support.
 */
export function createHdsInteractiveEffect(): VisualEffect | undefined {
  if (!isHdsInteractiveEffectSupported()) {
    return undefined;
  }
  try {
    return new hdsEffect.HdsEffectBuilder()
      .pointLight({
        illuminatedType: hdsEffect.PointLightIlluminatedType.BORDER,
      })
      .pressShadow(hdsEffect.PressShadowType.BLEND_GRADIENT)
      .buildEffect();
  } catch {
    return undefined;
  }
}
