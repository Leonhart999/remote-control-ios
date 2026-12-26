import { image } from '@kit.ImageKit';
import { LengthMetricsUnit } from '@kit.ArkUI';
import { RcNative } from '../nativebridge/RcNative';

const MAX_STRIP_PIXELS: number = 512 * 512;
const DOCK_CANVAS_PX: number = 192;

interface DockCrop {
  x: number;
  y: number;
  w: number;
  h: number;
}

interface DockIconLayoutResponse {
  ok?: boolean;
  crop?: DockCrop;
  dest?: number[];
  pixels?: number[][];
}

export interface DockIconAsset {
  bitmap: image.PixelMap;
}

export class DockIconNormalizer {
  static async normalize(src: image.PixelMap): Promise<DockIconAsset> {
    const info: image.ImageInfo = await src.getImageInfo();
    const w: number = info.size.width;
    const h: number = info.size.height;
    if (w <= 0 || h <= 0 || w * h > MAX_STRIP_PIXELS) {
      return { bitmap: src };
    }

    const totalPx: number = w * h;
    const buf: ArrayBuffer = new ArrayBuffer(totalPx * 4);
    const raw: Uint8Array = new Uint8Array(buf);
    await src.readPixels({
      pixels: buf,
      offset: 0,
      stride: w * 4,
      region: { x: 0, y: 0, size: { width: w, height: h } },
    });

    // PixelMap.readPixels supplies BGRA_8888; pack as RGBA rows for Rust dock_icon_layout.
    const rgba: number[][] = new Array<number[]>(totalPx);
    for (let i = 0; i < totalPx; i++) {
      const off: number = i * 4;
      rgba[i] = [raw[off + 2], raw[off + 1], raw[off], raw[off + 3]];
    }

    const reqJson: string = JSON.stringify({
      op: 'dock_icon_layout',
      width: w,
      height: h,
      format: 'rgba',
      fit: 'tight',
      canvas: DOCK_CANVAS_PX,
      pixels: rgba,
    });
    const respText: string = await RcNative.dispatchJsonAsync(reqJson);
    const resp: DockIconLayoutResponse = JSON.parse(respText) as DockIconLayoutResponse;
    if (!resp.ok || resp.crop === undefined || resp.dest === undefined || resp.dest.length < 4) {
      return { bitmap: src };
    }

    let drawSrc: image.PixelMap = src;
    let tempCleaned: image.PixelMap | undefined = undefined;
    if (resp.pixels !== undefined && resp.pixels.length === totalPx) {
      const outBuf: ArrayBuffer = new ArrayBuffer(totalPx * 4);
      const outBytes: Uint8Array = new Uint8Array(outBuf);
      for (let i = 0; i < totalPx; i++) {
        const px: number[] = resp.pixels[i];
        const off: number = i * 4;
        outBytes[off] = px[0];
        outBytes[off + 1] = px[1];
        outBytes[off + 2] = px[2];
        outBytes[off + 3] = px[3];
      }
      tempCleaned = await image.createPixelMap(outBuf, {
        size: { width: w, height: h },
        srcPixelFormat: image.PixelMapFormat.RGBA_8888,
        pixelFormat: image.PixelMapFormat.RGBA_8888,
        alphaType: image.AlphaType.UNPREMUL,
      });
      drawSrc = tempCleaned;
    }

    const crop: DockCrop = resp.crop;
    const dest: number[] = resp.dest;
    const canvas: OffscreenCanvas = new OffscreenCanvas(DOCK_CANVAS_PX, DOCK_CANVAS_PX, LengthMetricsUnit.PX);
    const ctx: OffscreenCanvasRenderingContext2D = canvas.getContext('2d', new RenderingContextSettings(true));
    ctx.imageSmoothingEnabled = true;
    ctx.imageSmoothingQuality = 'high';
    try {
      ctx.drawImage(drawSrc, crop.x, crop.y, crop.w, crop.h, dest[0], dest[1], dest[2], dest[3]);
      return { bitmap: ctx.getPixelMap(0, 0, DOCK_CANVAS_PX, DOCK_CANVAS_PX) };
    } finally {
      if (tempCleaned !== undefined) {
        await tempCleaned.release();
      }
    }
  }
}
