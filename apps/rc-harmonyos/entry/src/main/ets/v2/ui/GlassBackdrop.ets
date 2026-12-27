import {
  scaleGlassBlurRadius,
  scaleGlassOverlayAlpha,
} from './Theme';

export { scaleGlassBlurRadius, scaleGlassOverlayAlpha };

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
