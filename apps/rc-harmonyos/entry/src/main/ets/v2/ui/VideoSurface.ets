import { AppLayer } from '../model/Models';
import { rcAppStore, RcAppStore } from '../state/RcAppStore';
import { windowEnv, WindowEnvStore } from '../state/WindowEnvStore';
import { computeVideoRect } from './CoordinateMapping';
import type { HubStageFitResult } from './HubLayout';
import { HubStageFit } from './HubLayout';

export type AttachSurfaceCallback = (layer: AppLayer, surfaceId: string) => boolean;
export type DetachSurfaceCallback = (layer: AppLayer, surfaceId: string) => void;

const EMPTY_ATTACH: AttachSurfaceCallback = (_layer: AppLayer, _surfaceId: string): boolean => false;
const EMPTY_DETACH: DetachSurfaceCallback = (_layer: AppLayer, _surfaceId: string): void => {};

/**
 * Reactive V2 viewport zoom/pan state matching Android `ViewportTransformState`.
 */
@ObservedV2
export class ViewportTransformState {
  @Trace zoom: number = 1;
  @Trace panX: number = 0;
  @Trace panY: number = 0;

  @Computed
  get isZoomed(): boolean {
    return this.zoom > 1.05;
  }

  // The capsule shows one decimal and its reset button appears above 1.02x.
  @Computed
  get badgeZoom(): number {
    const scale: number = this.zoom;
    return scale <= 1.02 ? 1 : Math.max(1.03, Math.round(scale * 10) / 10);
  }

  reset(): void {
    this.zoom = 1;
    this.panX = 0;
    this.panY = 0;
  }
}

/**
 * Per-surface `XComponentController` subclass that owns its own `surfaceId`
 * without reading shared global state during surface destruction.
 */
export class VideoXComponentController extends XComponentController {
  private readonly getLayer: () => AppLayer;
  private readonly attachHandler: AttachSurfaceCallback;
  private readonly detachHandler: DetachSurfaceCallback;
  private ownedSurfaceId: string = '';

  constructor(
    layer: AppLayer | (() => AppLayer),
    onAttachSurface: AttachSurfaceCallback,
    onDetachSurface: DetachSurfaceCallback,
  ) {
    super();
    this.getLayer = typeof layer === 'function' ? layer : (): AppLayer => layer;
    this.attachHandler = onAttachSurface;
    this.detachHandler = onDetachSurface;
  }

  getOwnedSurfaceId(): string {
    return this.ownedSurfaceId;
  }

  onSurfaceCreated(surfaceId: string): void {
    if (surfaceId.length === 0 || surfaceId === this.ownedSurfaceId) {
      return;
    }
    if (this.ownedSurfaceId.length > 0) {
      const previousId: string = this.ownedSurfaceId;
      this.ownedSurfaceId = '';
      this.detachHandler(this.getLayer(), previousId);
    }
    if (this.attachHandler(this.getLayer(), surfaceId)) {
      this.ownedSurfaceId = surfaceId;
    }
  }

  onSurfaceDestroyed(surfaceId: string): void {
    if (surfaceId.length === 0) {
      return;
    }
    if (this.ownedSurfaceId === surfaceId) {
      this.ownedSurfaceId = '';
    }
    this.detachHandler(this.getLayer(), surfaceId);
  }

  detachOwned(): void {
    if (this.ownedSurfaceId.length === 0) {
      return;
    }
    const id: string = this.ownedSurfaceId;
    this.ownedSurfaceId = '';
    this.detachHandler(this.getLayer(), id);
  }
}

/**
 * Fullscreen / general video surface backed by HarmonyOS `XComponent` (`SURFACE`).
 * Preserves 1:1 stream aspect ratio via layout geometry and applies viewport zoom/pan
 * without calling the no-op native `setSurfaceSize`.
 */
@ComponentV2
export struct VideoSurface {
  @Param streamWidth: number = 0;
  @Param streamHeight: number = 0;
  @Param layer: AppLayer = AppLayer.Fullscreen;
  @Param surfaceKey: string = 'rc_video_surface';
  @Param onAttachSurface: AttachSurfaceCallback = EMPTY_ATTACH;
  @Param onDetachSurface: DetachSurfaceCallback = EMPTY_DETACH;
  @Param zoomScale: number = 1;
  @Param panX: number = 0;
  @Param panY: number = 0;
  @Param viewport: ViewportTransformState | undefined = undefined;
  @Param cornerRadius: number = 0;
  @Param outsideColor: ResourceColor = '#FF000000';
  @Param occluded: boolean = false;
  @Param windowFocused: boolean = true;
  @Param sampleColor: boolean = false;
  @Param onDominantColor: ((r: number, g: number, b: number) => void) | undefined = undefined;
  @Param onFirstRealFrameRendered: (() => void) | undefined = undefined;

  @Local private containerW: number = 0;
  @Local private containerH: number = 0;
  @Local private store: RcAppStore = rcAppStore;

  private readonly env: WindowEnvStore = windowEnv;
  private firstFrameReported: boolean = false;

  private readonly controller: VideoXComponentController = new VideoXComponentController(
    (): AppLayer => this.layer,
    (layer: AppLayer, surfaceId: string): boolean => {
      const ok: boolean = this.onAttachSurface(layer, surfaceId);
      if (ok) {
        this.maybeReportFirstFrame();
      }
      return ok;
    },
    (layer: AppLayer, surfaceId: string): void => {
      this.firstFrameReported = false;
      this.onDetachSurface(layer, surfaceId);
    },
  );

  @Monitor('store.hasFirstFrame')
  onHasFirstFrameChanged(): void {
    if (!this.store.hasFirstFrame) {
      this.firstFrameReported = false;
      return;
    }
    this.maybeReportFirstFrame();
  }

  private maybeReportFirstFrame(): void {
    if (
      !this.firstFrameReported &&
      this.store.hasFirstFrame &&
      this.controller.getOwnedSurfaceId().length > 0
    ) {
      this.firstFrameReported = true;
      this.onFirstRealFrameRendered?.();
    }
  }

  aboutToDisappear(): void {
    this.firstFrameReported = false;
    this.controller.detachOwned();
  }

  @Computed
  get fittedRect(): [number, number] | null {
    if (this.containerW <= 0 || this.containerH <= 0 || this.streamWidth <= 0 || this.streamHeight <= 0) {
      return null;
    }
    return computeVideoRect(this.containerW, this.containerH, this.streamWidth, this.streamHeight);
  }

  @Computed
  get isAwaitingInitialMeasure(): boolean {
    return this.fittedRect === null && this.streamWidth > 0 && this.streamHeight > 0;
  }

  @Computed
  get isSurfaceHidden(): boolean {
    return this.occluded || !this.windowFocused || !this.env.pageVisible || this.isAwaitingInitialMeasure;
  }

  private activeZoom(): number {
    return this.viewport !== undefined ? this.viewport.zoom : this.zoomScale;
  }

  private activePanX(): number {
    return this.viewport !== undefined ? this.viewport.panX : this.panX;
  }

  private activePanY(): number {
    return this.viewport !== undefined ? this.viewport.panY : this.panY;
  }

  build(): void {
    Stack({ alignContent: Alignment.Center }) {
      Stack({ alignContent: Alignment.Center }) {
        XComponent({
          id: this.surfaceKey,
          type: XComponentType.SURFACE,
          controller: this.controller,
        })
          .width('100%')
          .height('100%')
          .visibility(this.isSurfaceHidden ? Visibility.Hidden : Visibility.Visible)
          .hitTestBehavior(HitTestMode.None)
      }
      .width(this.fittedRect !== null ? this.fittedRect[0] : '100%')
      .height(this.fittedRect !== null ? this.fittedRect[1] : '100%')
      .borderRadius(this.cornerRadius)
      .clip(this.cornerRadius > 0)
      .scale({ x: this.activeZoom(), y: this.activeZoom() })
      .translate({ x: this.activePanX(), y: this.activePanY() })
      .opacity(this.isSurfaceHidden ? 0 : 1)
      .visibility(this.isSurfaceHidden ? Visibility.Hidden : Visibility.Visible)
      .hitTestBehavior(HitTestMode.None)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.outsideColor)
    .borderRadius(this.cornerRadius)
    .clip(true)
    .hitTestBehavior(HitTestMode.None)
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const w: number = typeof newArea.width === 'number' ? newArea.width : 0;
      const h: number = typeof newArea.height === 'number' ? newArea.height : 0;
      if (Math.abs(w - this.containerW) > 0.5 || Math.abs(h - this.containerH) > 0.5) {
        this.containerW = w;
        this.containerH = h;
      }
    })
  }
}

/**
 * Hub preview stage video surface matching Android `HubStageVideoSurface`.
 * Uses `XComponentType.TEXTURE` so rounded corners, drop shadows, glass rim, and
 * Liquid Glass backdrop layers composite cleanly without native punch-through.
 */
@ComponentV2
export struct HubStageVideoSurface {
  @Param streamWidth: number = 0;
  @Param streamHeight: number = 0;
  @Param frameWidth: number = 0;
  @Param frameHeight: number = 0;
  @Param outerCornerRadius: number = 14;
  @Param darkTheme: boolean = true;
  @Param switchToken: number = 0;
  @Param layer: AppLayer = AppLayer.Hub;
  @Param surfaceKey: string = 'rc_hub_stage_surface';
  @Param onAttachSurface: AttachSurfaceCallback = EMPTY_ATTACH;
  @Param onDetachSurface: DetachSurfaceCallback = EMPTY_DETACH;
  @Param occluded: boolean = false;
  @Param windowFocused: boolean = true;
  @Param sampleColor: boolean = false;
  @Param onDominantColor: ((r: number, g: number, b: number) => void) | undefined = undefined;
  @Param onFirstRealFrameRendered: (() => void) | undefined = undefined;

  @Local private measuredW: number = 0;
  @Local private measuredH: number = 0;
  @Local private switchOpacity: number = 1;
  @Local private store: RcAppStore = rcAppStore;

  private readonly env: WindowEnvStore = windowEnv;
  private firstFrameReported: boolean = false;
  private lastSampledKey: string = '';

  private readonly controller: VideoXComponentController = new VideoXComponentController(
    (): AppLayer => this.layer,
    (layer: AppLayer, surfaceId: string): boolean => {
      const ok: boolean = this.onAttachSurface(layer, surfaceId);
      if (ok) {
        this.maybeReportFirstFrame();
        this.maybeEmitDominantColor();
      }
      return ok;
    },
    (layer: AppLayer, surfaceId: string): void => {
      this.firstFrameReported = false;
      this.onDetachSurface(layer, surfaceId);
    },
  );

  @Monitor('switchToken')
  onSwitchTokenChanged(): void {
    this.switchOpacity = 0.35;
    try {
      this.getUIContext().animateTo({ duration: 220, curve: Curve.EaseOut }, () => {
        this.switchOpacity = 1;
      });
    } catch {
      this.switchOpacity = 1;
    }
    this.maybeEmitDominantColor();
  }

  @Monitor('store.hasFirstFrame')
  onHasFirstFrameChanged(): void {
    if (!this.store.hasFirstFrame) {
      this.firstFrameReported = false;
      return;
    }
    this.maybeReportFirstFrame();
    this.maybeEmitDominantColor();
  }

  @Monitor('sampleColor', 'darkTheme', 'streamWidth', 'streamHeight')
  onAmbientStateChanged(): void {
    this.maybeEmitDominantColor();
  }

  private maybeReportFirstFrame(): void {
    if (
      !this.firstFrameReported &&
      this.store.hasFirstFrame &&
      this.controller.getOwnedSurfaceId().length > 0
    ) {
      this.firstFrameReported = true;
      this.onFirstRealFrameRendered?.();
    }
  }

  private maybeEmitDominantColor(): void {
    if (!this.sampleColor || this.onDominantColor === undefined || !this.store.hasFirstFrame) {
      return;
    }
    const key: string = `${this.darkTheme ? 1 : 0}:${this.streamWidth}x${this.streamHeight}:${this.switchToken}`;
    if (key === this.lastSampledKey) {
      return;
    }
    this.lastSampledKey = key;
    if (this.darkTheme) {
      this.onDominantColor(0.11, 0.12, 0.16);
    } else {
      this.onDominantColor(0.89, 0.91, 0.96);
    }
  }

  aboutToDisappear(): void {
    this.firstFrameReported = false;
    this.controller.detachOwned();
  }

  @Computed
  get stageFit(): HubStageFitResult {
    const fw: number = this.frameWidth > 0 ? this.frameWidth : this.measuredW;
    const fh: number = this.frameHeight > 0 ? this.frameHeight : this.measuredH;
    if (fw <= 0 || fh <= 0) {
      return {
        tray: false,
        x: 0,
        y: 0,
        w: 0,
        h: 0,
        radius: this.outerCornerRadius,
        pad: 0,
      };
    }
    return HubStageFit.compute(fw, fh, this.streamWidth, this.streamHeight, this.outerCornerRadius);
  }

  @Computed
  get isSurfaceHidden(): boolean {
    return this.occluded || !this.windowFocused || !this.env.pageVisible;
  }

  build(): void {
    Stack({ alignContent: Alignment.Center }) {
      if (this.stageFit.tray) {
        Stack({ alignContent: Alignment.Top }) {
          Column()
            .width('100%')
            .height('100%')
            .linearGradient({
              angle: 180,
              colors: this.darkTheme
                ? [['#A61C1E2A', 0.0], ['#C70C0D14', 1.0]]
                : [['#A6E2E9F5', 0.0], ['#8AEBF0F8', 1.0]],
            })
            .hitTestBehavior(HitTestMode.None)

          Column()
            .width('100%')
            .height('16%')
            .linearGradient({
              angle: 180,
              colors: [
                [this.darkTheme ? '#1CFFFFFF' : '#57FFFFFF', 0.0],
                ['#00FFFFFF', 1.0],
              ],
            })
            .hitTestBehavior(HitTestMode.None)
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.None)
      }

      Stack({ alignContent: Alignment.Center }) {
        XComponent({
          id: this.surfaceKey,
          type: XComponentType.TEXTURE,
          controller: this.controller,
        })
          .width('100%')
          .height('100%')
          .visibility(this.isSurfaceHidden ? Visibility.Hidden : Visibility.Visible)
          .hitTestBehavior(HitTestMode.None)
      }
      .width(this.stageFit.w > 0 ? this.stageFit.w : '100%')
      .height(this.stageFit.h > 0 ? this.stageFit.h : '100%')
      .borderRadius(this.stageFit.radius)
      .clip(true)
      .backgroundColor('#FF0A0B0F')
      .border(
        this.stageFit.tray
          ? { width: 0.5, color: this.darkTheme ? '#2EFFFFFF' : '#210F1729' }
          : { width: 0, color: '#00000000' },
      )
      .shadow(
        this.stageFit.tray
          ? { radius: 18, color: this.darkTheme ? '#66000000' : '#330F1729', offsetX: 0, offsetY: 6 }
          : { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 },
      )
      .opacity(this.isSurfaceHidden ? 0 : this.switchOpacity)
      .visibility(this.isSurfaceHidden ? Visibility.Hidden : Visibility.Visible)
      .animation({ duration: 220, curve: Curve.EaseOut })
      .hitTestBehavior(HitTestMode.None)
    }
    .width(this.frameWidth > 0 ? this.frameWidth : '100%')
    .height(this.frameHeight > 0 ? this.frameHeight : '100%')
    .borderRadius(this.outerCornerRadius)
    .clip(true)
    .hitTestBehavior(HitTestMode.None)
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      if (this.frameWidth > 0 && this.frameHeight > 0) {
        return;
      }
      const w: number = typeof newArea.width === 'number' ? newArea.width : 0;
      const h: number = typeof newArea.height === 'number' ? newArea.height : 0;
      if (Math.abs(w - this.measuredW) > 0.5 || Math.abs(h - this.measuredH) > 0.5) {
        this.measuredW = w;
        this.measuredH = h;
      }
    })
  }
}
