import CoreGraphics

enum ImeLift {
    /// Floating keyboards leave the bottom edge usable. A docked keyboard covers most of it.
    static func bottomOcclusion(keyboard: CGRect, bounds: CGRect) -> CGFloat {
        let overlap = bounds.intersection(keyboard)
        guard !overlap.isEmpty, overlap.maxY >= bounds.maxY - 1,
              overlap.width >= bounds.width * 0.7 else { return 0 }
        return overlap.height
    }

    /// Vertical displacement in video-container coordinates matching Android `imeViewportShift`.
    /// A floating bar only occludes its own rectangle.
    static func viewportShift(
        focus: CGPoint, height: CGFloat, bar: CGRect?, bottom: CGFloat, margin: CGFloat = 20
    ) -> CGFloat {
        guard height > 0 else { return 0 }
        let upperLimit = max(height - bottom - margin, 0)
        var target = bottom > 0 ? min(focus.y, upperLimit) : focus.y
        if let bar,
           focus.x >= bar.minX && focus.x <= bar.maxX,
           target >= bar.minY - margin && target <= bar.maxY + margin {
            let above = bar.minY - margin
            let below = bar.maxY + margin
            if below <= upperLimit && (above < margin || below - target <= target - above) {
                target = below
            } else if above >= margin {
                target = above
            } else if below <= upperLimit {
                target = below
            }
        }
        return target - focus.y
    }

    /// Vertical offset in view points that keeps the typing focus between the key bar and keyboard.
    static func compute(
        focusNorm: CGPoint, container: CGSize, stream: CGSize, scale: CGFloat, pan: CGPoint,
        topCovered: CGFloat, bottomCovered: CGFloat, margin: CGFloat = 20, bar: CGRect? = nil
    ) -> CGFloat {
        guard bottomCovered > 0 || topCovered > 0 || bar != nil, container.height > 0,
              let cur = ViewMapping.streamToScreen(focusNorm, container: container, stream: stream,
                                                   scale: scale, pan: pan) else { return 0 }
        let visibleTop = topCovered + margin
        let visibleBottom = max(container.height - bottomCovered - margin, visibleTop)
        var shift: CGFloat = 0
        if bottomCovered > 0 && cur.y > visibleBottom {
            shift = -min(cur.y - visibleBottom, bottomCovered)
        } else if topCovered > 0 && cur.y < visibleTop {
            shift = min(visibleTop - cur.y, topCovered)
        }
        if let bar {
            let upperLimit = max(container.height - bottomCovered - margin, 0)
            var target = cur.y + shift
            if cur.x >= bar.minX && cur.x <= bar.maxX,
               target >= bar.minY - margin && target <= bar.maxY + margin {
                let above = bar.minY - margin
                let below = bar.maxY + margin
                if below <= upperLimit && (above < margin || below - target <= target - above) {
                    target = below
                } else if above >= margin {
                    target = above
                } else if below <= upperLimit {
                    target = below
                }
                shift = target - cur.y
            }
        }
        return shift
    }
}
