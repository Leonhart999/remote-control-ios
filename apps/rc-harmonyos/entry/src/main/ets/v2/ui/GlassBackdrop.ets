import {
  argbToCssRgba,
  DARK_GLASS_RIM_STOPS,
  scaleGlassBlurRadius,
  scaleGlassOverlayAlpha,
} from './Theme';

export { scaleGlassBlurRadius, scaleGlassOverlayAlpha };

/** HarmonyOS ArkUI provides native GPU backdropBlur on all supported API 12+ targets. */
export const supportsBackdropBlur: boolean = true;

/**
 * Shared frosted backdrop state handle matching Android `GlassBackdrop` (`GlassBackdrop.kt`).
 * Callers can toggle `active = false` during heavy scrolling for zero-cost frames.
 */
@ObservedV2
export class GlassBackdrop {
  @Trace active: boolean = true;
  @Trace radius: number = 14;
  @Trace saturation: number = 1.15;

  constructor(active: boolean = true, radius: number = 14, saturation: number = 1.15) {
    this.active = active;
    this.radius = radius;
    this.saturation = saturation;
  }
}

export function createGlassBackdrop(
  active: boolean = true,
  radius: number = 14,
  saturation: number = 1.15,
): GlassBackdrop {
  return new GlassBackdrop(active, radius, saturation);
}

export function traceRoundedRect(
  ctx: CanvasRenderingContext2D,
  x: number,
  y: number,
  w: number,
  h: number,
  radius: number,
): void {
  const r: number = Math.max(0, Math.min(radius, Math.min(w, h) / 2));
  ctx.beginPath();
  ctx.moveTo(x + r, y);
  ctx.lineTo(x + w - r, y);
  if (r > 0) {
    ctx.arc(x + w - r, y + r, r, -Math.PI / 2, 0, false);
  }
  ctx.lineTo(x + w, y + h - r);
  if (r > 0) {
    ctx.arc(x + w - r, y + h - r, r, 0, Math.PI / 2, false);
  }
  ctx.lineTo(x + r, y + h);
  if (r > 0) {
    ctx.arc(x + r, y + h - r, r, Math.PI / 2, Math.PI, false);
  }
  ctx.lineTo(x, y + r);
  if (r > 0) {
    ctx.arc(x + r, y + r, r, Math.PI, Math.PI * 1.5, false);
  }
  ctx.closePath();
}

/**
 * Non-interactive 4-stop diagonal specular rim stroke drawn around a rounded rectangle perimeter,
 * matching Android Compose `Modifier.border(width, Brush.linearGradient(...), RoundedCornerShape(...))`.
 */
@ComponentV2
export struct GlassRimStroke {
  @Param strokeW: number = 0;
  @Param strokeH: number = 0;
  @Param cornerRadius: number = 20;
  @Param strokeWidth: number = 0.9;
  @Param stops: Array<[number, string]> = DARK_GLASS_RIM_STOPS;

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private ready: boolean = false;

  @Monitor('strokeW', 'strokeH', 'cornerRadius', 'strokeWidth', 'stops')
  onVisualChange(): void {
    this.drawRim();
  }

  private drawRim(): void {
    if (!this.ready) {
      return;
    }
    const w: number = this.ctx.width;
    const h: number = this.ctx.height;
    if (w <= 0 || h <= 0) {
      return;
    }
    const ctx: CanvasRenderingContext2D = this.ctx;
    ctx.clearRect(0, 0, w, h);
    const sw: number = Math.max(0.25, this.strokeWidth);
    const inset: number = sw * 0.5;
    const rw: number = w - sw;
    const rh: number = h - sw;
    if (rw <= 0 || rh <= 0) {
      return;
    }
    const r: number = Math.max(0, Math.min(this.cornerRadius - inset, Math.min(rw, rh) / 2));
    const grad: CanvasGradient = ctx.createLinearGradient(0, 0, w, h);
    for (let i = 0; i < this.stops.length; i++) {
      grad.addColorStop(this.stops[i][0], argbToCssRgba(this.stops[i][1]));
    }
    traceRoundedRect(ctx, inset, inset, rw, rh, r);
    ctx.strokeStyle = grad;
    ctx.lineWidth = sw;
    ctx.stroke();
  }

  build() {
    Canvas(this.ctx)
      .width(this.strokeW)
      .height(this.strokeH)
      .hitTestBehavior(HitTestMode.None)
      .focusable(false)
      .onReady(() => {
        this.ready = true;
        this.drawRim();
      })
      .onAreaChange(() => {
        this.drawRim();
      })
  }
}
