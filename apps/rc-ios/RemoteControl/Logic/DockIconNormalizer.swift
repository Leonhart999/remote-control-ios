import CoreGraphics
import Foundation

/// Layout and cleaned RGBA8888 pixels returned by Rust's `dock_icon_layout` RPC.
struct DockIconLayout: Equatable {
    var crop: CGRect
    var dest: CGRect
    var rgba: [UInt8]
}

/// Thin CoreGraphics pixel decode/draw glue around Rust's `dock_icon_layout` RPC.
enum DockIconNormalizer {
    /// Output canvas size in pixels (`64 pt @2x`).
    static let outSize: Int = 128

    /// Normalizes a `CGImage` into a 128×128 transparent dock icon using the layout and cleaned
    /// RGBA pixels computed by Rust, adding a soft silhouette drop shadow. Safe to call off-main.
    static func normalize(
        _ src: CGImage,
        layout computeLayout: (_ width: Int, _ height: Int, _ rgba: [UInt8], _ canvas: Int) -> DockIconLayout?
    ) -> CGImage? {
        let w = src.width
        let h = src.height
        guard w > 0, h > 0 else { return nil }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        var pixels = [UInt8](repeating: 0, count: w * h * 4)

        let decoded: Bool = pixels.withUnsafeMutableBytes { rawBuf in
            guard let base = rawBuf.baseAddress,
                  let ctx = CGContext(
                      data: base,
                      width: w,
                      height: h,
                      bitsPerComponent: 8,
                      bytesPerRow: w * 4,
                      space: colorSpace,
                      bitmapInfo: bitmapInfo
                  ) else {
                return false
            }
            ctx.draw(src, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard decoded,
              let layout = computeLayout(w, h, pixels, outSize),
              layout.rgba.count == w * h * 4 else {
            return nil
        }

        var cleaned = layout.rgba
        let cleanedImage: CGImage? = cleaned.withUnsafeMutableBytes { rawBuf in
            guard let base = rawBuf.baseAddress,
                  let ctx = CGContext(
                      data: base,
                      width: w,
                      height: h,
                      bitsPerComponent: 8,
                      bytesPerRow: w * 4,
                      space: colorSpace,
                      bitmapInfo: bitmapInfo
                  ) else {
                return nil
            }
            return ctx.makeImage()
        }
        guard let cropped = cleanedImage?.cropping(to: layout.crop) else { return nil }

        guard let outCtx = CGContext(
            data: nil,
            width: outSize,
            height: outSize,
            bitsPerComponent: 8,
            bytesPerRow: outSize * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        outCtx.interpolationQuality = .high
        // CoreGraphics origin is bottom-left; flip y so dest (top-left origin) maps accurately
        // and the drop shadow falls downward (+2.2 px in top-left coordinates = -2.2 px in CG y).
        let cgDrawRect = CGRect(
            x: layout.dest.origin.x,
            y: CGFloat(outSize) - layout.dest.origin.y - layout.dest.height,
            width: layout.dest.width,
            height: layout.dest.height
        )
        let shadowColor = CGColor(
            colorSpace: colorSpace,
            components: [0, 0, 0, 0.34]
        )
        outCtx.saveGState()
        if let shadowColor {
            outCtx.setShadow(offset: CGSize(width: 0, height: -2.2), blur: 5.5, color: shadowColor)
        }
        outCtx.draw(cropped, in: cgDrawRect)
        outCtx.restoreGState()

        return outCtx.makeImage()
    }
}
