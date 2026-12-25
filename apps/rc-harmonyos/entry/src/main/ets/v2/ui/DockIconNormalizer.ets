import { image } from '@kit.ImageKit';
import { LengthMetricsUnit } from '@kit.ArkUI';

const MAX_STRIP_PIXELS: number = 512 * 512;

export interface DockIconAsset {
  bitmap: image.PixelMap;
}

export class DockIconNormalizer {
  static async normalize(src: image.PixelMap): Promise<DockIconAsset> {
    const info: image.ImageInfo = await src.getImageInfo();
    const w: number = info.size.width;
    const h: number = info.size.height;
    if (w <= 0 || h <= 0) {
      return { bitmap: src };
    }

    // PixelMap.readPixels supplies BGRA_8888; reuse at most 64 KiB, even for a single wide row.
    const tileW: number = Math.min(w, 16 * 1024);
    const tileH: number = Math.min(h, Math.floor(16 * 1024 / tileW));
    const buf: ArrayBuffer = new ArrayBuffer(tileW * tileH * 4);
    const pixels: Uint8Array = new Uint8Array(buf);
    let minX: number = w;
    let maxX: number = -1;
    let minY: number = h;
    let maxY: number = -1;
    let count: number = 0;
    for (let top: number = 0; top < h; top += tileH) {
      const rows: number = Math.min(tileH, h - top);
      for (let left: number = 0; left < w; left += tileW) {
        const cols: number = Math.min(tileW, w - left);
        const area: image.PositionArea = {
          pixels: buf, offset: 0, stride: cols * 4,
          region: { x: left, y: top, size: { width: cols, height: rows } },
        };
        await src.readPixels(area);
        for (let y: number = 0; y < rows; y++) {
          for (let x: number = 0; x < cols; x++) {
            if (pixels[(y * cols + x) * 4 + 3] >= 16) {
              minX = Math.min(minX, left + x);
              maxX = Math.max(maxX, left + x);
              minY = Math.min(minY, top + y);
              maxY = Math.max(maxY, top + y);
              count++;
            }
          }
        }
      }
    }
    if (count === 0) {
      return { bitmap: src };
    }

    const out: number = 192;
    const cw: number = maxX - minX + 1;
    const ch: number = maxY - minY + 1;

    let drawSrc: image.PixelMap = src;
    let drawX: number = minX;
    let drawY: number = minY;
    let drawW: number = cw;
    let drawH: number = ch;
    let tempCleaned: image.PixelMap | undefined = undefined;

    if (cw >= 4 && ch >= 4 && cw * ch <= MAX_STRIP_PIXELS) {
      const cropBuf: ArrayBuffer = new ArrayBuffer(cw * ch * 4);
      const cropPixels: Uint8Array = new Uint8Array(cropBuf);
      await src.readPixels({
        pixels: cropBuf,
        offset: 0,
        stride: cw * 4,
        region: { x: minX, y: minY, size: { width: cw, height: ch } },
      });

      const cornerOffsets: number[] = [
        0,
        (cw - 1) * 4,
        ((ch - 1) * cw) * 4,
        ((ch - 1) * cw + (cw - 1)) * 4,
      ];
      let cornersOk: boolean = true;
      let sumR: number = 0;
      let sumG: number = 0;
      let sumB: number = 0;
      for (let i = 0; i < 4; i++) {
        const off: number = cornerOffsets[i];
        const b: number = cropPixels[off];
        const g: number = cropPixels[off + 1];
        const r: number = cropPixels[off + 2];
        const a: number = cropPixels[off + 3];
        const chroma: number = Math.max(r, g, b) - Math.min(r, g, b);
        const luma: number = 0.299 * r + 0.587 * g + 0.114 * b;
        if (a < 220 || chroma > 20 || luma < 60 || luma > 225) {
          cornersOk = false;
          break;
        }
        sumR += r;
        sumG += g;
        sumB += b;
      }

      if (cornersOk) {
        const bgR: number = sumR / 4;
        const bgG: number = sumG / 4;
        const bgB: number = sumB / 4;
        for (let i = 0; i < 4; i++) {
          const off: number = cornerOffsets[i];
          if (
            Math.abs(cropPixels[off + 2] - bgR) > 16 ||
            Math.abs(cropPixels[off + 1] - bgG) > 16 ||
            Math.abs(cropPixels[off] - bgB) > 16
          ) {
            cornersOk = false;
            break;
          }
        }

        if (cornersOk) {
          let perimTotal: number = 0;
          let perimMatch: number = 0;
          const checkPerim = (px: number, py: number): void => {
            perimTotal++;
            const off: number = (py * cw + px) * 4;
            if (
              cropPixels[off + 3] >= 220 &&
              Math.abs(cropPixels[off + 2] - bgR) <= 22 &&
              Math.abs(cropPixels[off + 1] - bgG) <= 22 &&
              Math.abs(cropPixels[off] - bgB) <= 22
            ) {
              perimMatch++;
            }
          };
          for (let x = 0; x < cw; x++) {
            checkPerim(x, 0);
            checkPerim(x, ch - 1);
          }
          for (let y = 1; y < ch - 1; y++) {
            checkPerim(0, y);
            checkPerim(cw - 1, y);
          }

          if (perimTotal > 0 && perimMatch / perimTotal >= 0.85) {
            const totalPx: number = cw * ch;
            const bgMask: Uint8Array = new Uint8Array(totalPx);
            const queue: Int32Array = new Int32Array(totalPx);
            let head: number = 0;
            let tail: number = 0;

            const isBg = (idx: number): boolean => {
              const off: number = idx * 4;
              const a: number = cropPixels[off + 3];
              if (a < 16) {
                return true;
              }
              return (
                Math.abs(cropPixels[off + 2] - bgR) <= 24 &&
                Math.abs(cropPixels[off + 1] - bgG) <= 24 &&
                Math.abs(cropPixels[off] - bgB) <= 24
              );
            };
            const trySeed = (px: number, py: number): void => {
              const idx: number = py * cw + px;
              if (bgMask[idx] === 0 && isBg(idx)) {
                bgMask[idx] = 1;
                queue[tail++] = idx;
              }
            };

            for (let x = 0; x < cw; x++) {
              trySeed(x, 0);
              trySeed(x, ch - 1);
            }
            for (let y = 1; y < ch - 1; y++) {
              trySeed(0, y);
              trySeed(cw - 1, y);
            }

            while (head < tail) {
              const cur: number = queue[head++];
              const cx: number = cur % cw;
              const cy: number = (cur - cx) / cw;
              if (cx > 0) {
                const n: number = cur - 1;
                if (bgMask[n] === 0 && isBg(n)) {
                  bgMask[n] = 1;
                  queue[tail++] = n;
                }
              }
              if (cx + 1 < cw) {
                const n: number = cur + 1;
                if (bgMask[n] === 0 && isBg(n)) {
                  bgMask[n] = 1;
                  queue[tail++] = n;
                }
              }
              if (cy > 0) {
                const n: number = cur - cw;
                if (bgMask[n] === 0 && isBg(n)) {
                  bgMask[n] = 1;
                  queue[tail++] = n;
                }
              }
              if (cy + 1 < ch) {
                const n: number = cur + cw;
                if (bgMask[n] === 0 && isBg(n)) {
                  bgMask[n] = 1;
                  queue[tail++] = n;
                }
              }
            }

            let fgMinX: number = cw;
            let fgMaxX: number = -1;
            let fgMinY: number = ch;
            let fgMaxY: number = -1;
            let fgCount: number = 0;
            for (let y = 0; y < ch; y++) {
              const rowBase: number = y * cw;
              for (let x = 0; x < cw; x++) {
                const idx: number = rowBase + x;
                if (bgMask[idx] === 0 && cropPixels[idx * 4 + 3] >= 16) {
                  if (x < fgMinX) {
                    fgMinX = x;
                  }
                  if (x > fgMaxX) {
                    fgMaxX = x;
                  }
                  if (y < fgMinY) {
                    fgMinY = y;
                  }
                  if (y > fgMaxY) {
                    fgMaxY = y;
                  }
                  fgCount++;
                }
              }
            }

            if (fgCount >= 16 && fgCount < totalPx * 0.85) {
              for (let idx = 0; idx < totalPx; idx++) {
                if (bgMask[idx] === 1) {
                  const off: number = idx * 4;
                  cropPixels[off] = 0;
                  cropPixels[off + 1] = 0;
                  cropPixels[off + 2] = 0;
                  cropPixels[off + 3] = 0;
                }
              }
              tempCleaned = await image.createPixelMap(cropBuf, {
                size: { width: cw, height: ch },
                srcPixelFormat: image.PixelMapFormat.BGRA_8888,
                pixelFormat: image.PixelMapFormat.BGRA_8888,
                alphaType: image.AlphaType.PREMUL,
              });
              drawSrc = tempCleaned;
              drawX = fgMinX;
              drawY = fgMinY;
              drawW = fgMaxX - fgMinX + 1;
              drawH = fgMaxY - fgMinY + 1;
            }
          }
        }
      }

      // Also strip Windows jumbo-icon hollow neutral-gray 1-2px border boxes (transparent interior + gray outline).
      if (tempCleaned === undefined && cw >= 16 && ch >= 16) {
        let outerTotal: number = 0;
        let outerGray: number = 0;
        const checkOuter = (px: number, py: number): void => {
          outerTotal++;
          const off: number = (py * cw + px) * 4;
          const a: number = cropPixels[off + 3];
          if (a >= 16) {
            const b: number = cropPixels[off];
            const g: number = cropPixels[off + 1];
            const r: number = cropPixels[off + 2];
            if (Math.max(r, g, b) - Math.min(r, g, b) <= 24) {
              outerGray++;
            }
          }
        };
        for (let x = 0; x < cw; x++) {
          checkOuter(x, 0);
          checkOuter(x, ch - 1);
        }
        for (let y = 1; y < ch - 1; y++) {
          checkOuter(0, y);
          checkOuter(cw - 1, y);
        }

        if (outerTotal > 0 && outerGray / outerTotal >= 0.85) {
          const inset: number = Math.min(4, Math.floor(Math.min(cw, ch) / 8));
          let innerTotal: number = 0;
          let innerTrans: number = 0;
          const checkInner = (px: number, py: number): void => {
            innerTotal++;
            if (cropPixels[(py * cw + px) * 4 + 3] < 16) {
              innerTrans++;
            }
          };
          for (let x = inset; x <= cw - 1 - inset; x++) {
            checkInner(x, inset);
            checkInner(x, ch - 1 - inset);
          }
          for (let y = inset + 1; y < ch - 1 - inset; y++) {
            checkInner(inset, y);
            checkInner(cw - 1 - inset, y);
          }

          if (innerTotal > 0 && innerTrans / innerTotal >= 0.95) {
            let fgMinX: number = cw;
            let fgMaxX: number = -1;
            let fgMinY: number = ch;
            let fgMaxY: number = -1;
            let fgCount: number = 0;
            for (let y = inset; y <= ch - 1 - inset; y++) {
              const rowBase: number = y * cw;
              for (let x = inset; x <= cw - 1 - inset; x++) {
                if (cropPixels[(rowBase + x) * 4 + 3] >= 16) {
                  if (x < fgMinX) {
                    fgMinX = x;
                  }
                  if (x > fgMaxX) {
                    fgMaxX = x;
                  }
                  if (y < fgMinY) {
                    fgMinY = y;
                  }
                  if (y > fgMaxY) {
                    fgMaxY = y;
                  }
                  fgCount++;
                }
              }
            }
            if (fgCount >= 16) {
              drawX = minX + fgMinX;
              drawY = minY + fgMinY;
              drawW = fgMaxX - fgMinX + 1;
              drawH = fgMaxY - fgMinY + 1;
            }
          }
        }
      }
    }

    const scale: number = out / Math.max(drawW, drawH);
    const dstW: number = drawW * scale;
    const dstH: number = drawH * scale;
    const dx: number = (out - dstW) / 2;
    const dy: number = (out - dstH) / 2;
    const canvas: OffscreenCanvas = new OffscreenCanvas(out, out, LengthMetricsUnit.PX);
    const ctx: OffscreenCanvasRenderingContext2D = canvas.getContext('2d', new RenderingContextSettings(true));
    ctx.imageSmoothingEnabled = true;
    ctx.imageSmoothingQuality = 'high';
    try {
      ctx.drawImage(drawSrc, drawX, drawY, drawW, drawH, dx, dy, dstW, dstH);
      return { bitmap: ctx.getPixelMap(0, 0, out, out) };
    } finally {
      if (tempCleaned !== undefined) {
        await tempCleaned.release();
      }
    }
  }
}
