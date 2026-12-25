import CoreGraphics

/// Where the hub puts the desktop preview ("TV") and the window cards, in points relative to
/// the hub content area. A port of Android's HubLayout.kt, so both apps arrange the hub the
/// same way.
struct HubLayoutResult: Equatable {
    var sideBySide: Bool
    var tv: CGRect
    var list: CGRect
    var columns: Int
}

enum HubLayout {
    static let gap: CGFloat = MobileUiTokens.HubLayout.gap
    static let cardGap: CGFloat = MobileUiTokens.HubLayout.cardGap
    static let cardMinW: CGFloat = MobileUiTokens.HubLayout.cardMinW
    static let cardMaxW: CGFloat = MobileUiTokens.HubLayout.cardMaxW
    static let sideListMinW: CGFloat = MobileUiTokens.HubLayout.sideListMinW
    static let tvMaxFraction: CGFloat = MobileUiTokens.HubLayout.tvMaxFraction
    /// Outer corner radius of the hub desktop preview ("TV"), matching Android `HUB_TV_RADIUS`.
    static let tvRadius: CGFloat = 14
    /// Side by side wins when its picture is at least this share of the stacked one's.
    static let sideBias: CGFloat = MobileUiTokens.HubLayout.sideBias
    /// Room the floating dock needs below the TV (side-by-side) or cards (stacked).
    static let dockRoom: CGFloat = MobileUiTokens.HubLayout.dockRoom

    /// Height of a window card: a full-bleed 16:10.8 thumbnail.
    static func cardHeight(_ cardW: CGFloat) -> CGFloat {
        cardW * MobileUiTokens.HubLayout.cardAspectHeight / MobileUiTokens.HubLayout.cardAspectWidth
    }

    /// Cards stay between `cardMinW` and `cardMaxW` wide; up to 4 columns, 5 on very wide screens.
    static func columns(for listW: CGFloat) -> Int {
        let byMin = min(max(Int(((listW + cardGap) / (cardMinW + cardGap)).rounded(.down)), 1), 4)
        let byMax = Int(((listW + cardGap) / (cardMaxW + cardGap)).rounded(.up))
        return min(max(max(byMin, byMax), 1), 5)
    }

    private static func cardW(_ listW: CGFloat, _ cols: Int) -> CGFloat {
        (listW - CGFloat(cols - 1) * cardGap) / CGFloat(cols)
    }

    /// Picks side by side or stacked by which shows the PC picture larger.
    /// - Parameters:
    ///   - w: width of the content area (below the top bar)
    ///   - h: height of the content area
    ///   - pcRatio: width / height of the PC's main monitor
    ///   - dockRoom: space reserved under the cards for the floating dock (0 when hidden)
    ///   - forceSide: reuse an earlier decision (the top bar depends on it)
    static func compute(
        w: CGFloat,
        h: CGFloat,
        pcRatio: CGFloat,
        dockRoom: CGFloat = HubLayout.dockRoom,
        forceSide: Bool? = nil
    ) -> HubLayoutResult {
        let ratio: CGFloat = (pcRatio.isFinite && pcRatio > 0.1) ? pcRatio : 16.0 / 9.0
        let aw = max(w, 1)
        let ah = max(h, 1)
        let sideAvailH = max(ah - dockRoom, 1)

        // Side by side: the card column always fits two balanced cards.
        let listMin = max(
            sideListMinW,
            2 * cardMinW + cardGap,
            min(370, (aw * 0.34).rounded())
        )
        let sideW = max(min(sideAvailH * ratio, aw - gap - listMin), 0)
        let sideArea = sideW * (sideW / ratio)

        // Stacked: TV full width (or centered if narrower), at most tvMaxFraction of the height,
        // and one whole row of cards (at their real size) plus the dock must stay visible below it.
        let topCols = max(columns(for: aw), 2)
        let minRow = cardHeight(cardW(aw, topCols)) + dockRoom
        let topH = max(min(aw / ratio, ah * tvMaxFraction, ah - gap - minRow), 0)
        let topArea = min(topH * ratio, aw) * topH

        let side = forceSide ?? (sideArea >= sideBias * topArea && sideW > 0)
        if side {
            let tvW = min(max(sideW, aw * 0.35), max(aw - gap - listMin, aw * 0.35))
            // The frame hugs the picture: a narrower column makes the frame shorter instead
            // of leaving empty strips above and below.
            let tvH = min(sideAvailH, tvW / ratio)
            // Centred in the space above the floating dock.
            let tvY = max((sideAvailH - tvH) * 0.5, 0)
            let list = CGRect(x: tvW + gap, y: 0, width: max(aw - tvW - gap, 1), height: ah)
            return HubLayoutResult(
                sideBySide: true,
                tv: CGRect(x: 0, y: tvY, width: tvW, height: tvH),
                list: list,
                columns: columns(for: list.width)
            )
        }
        // Never taller than the picture, so no empty strips above and below it.
        let tvH = max(topH, 60)
        let tvW = min(aw, tvH * ratio)
        let tvX = max((aw - tvW) * 0.5, 0)
        let list = CGRect(x: 0, y: tvH + gap, width: aw, height: max(ah - tvH - gap, 1))
        return HubLayoutResult(
            sideBySide: false,
            tv: CGRect(x: tvX, y: 0, width: tvW, height: tvH),
            list: list,
            columns: topCols
        )
    }
}

/// Computes the inner video viewport inside the hub desktop preview stage ("Universal Liquid Glass Stage",
/// matching Android's `HubStageFit`). When the monitor aspect ratio matches the outer frame within 4%,
/// the video fills the entire frame (`hasStage == false`). When an aspect mismatch occurs (e.g. switching
/// between 16:9, 21:9, 16:10, or portrait monitors while the outer card animates), the video floats
/// inside an inset glass stage with concentric corner radii.
struct HubStageFit: Equatable {
    var rect: CGRect
    var innerR: CGFloat
    var hasStage: Bool
    var padH: CGFloat
    var padV: CGFloat

    static func compute(
        fw: CGFloat,
        fh: CGFloat,
        pw: Int,
        ph: Int,
        outerR: CGFloat = HubLayout.tvRadius
    ) -> HubStageFit {
        guard fw > 1, fh > 1 else {
            return HubStageFit(
                rect: CGRect(x: 0, y: 0, width: max(fw, 0), height: max(fh, 0)),
                innerR: outerR,
                hasStage: false,
                padH: 0,
                padV: 0
            )
        }
        let pRatio: CGFloat = (pw > 0 && ph > 0) ? (CGFloat(pw) / CGFloat(ph)) : (fw / fh)
        let fRatio = fw / fh
        let mismatch = max(fRatio / pRatio, pRatio / fRatio) - 1 > MobileUiTokens.HubLayout.stageMismatchThreshold
        let pad: CGFloat = mismatch
            ? min(max((min(fw, fh) * MobileUiTokens.HubLayout.stagePadRatio).rounded(), MobileUiTokens.HubLayout.stagePadMin), MobileUiTokens.HubLayout.stagePadMax)
            : 0
        let availW = max(fw - 2 * pad, 1)
        let availH = max(fh - 2 * pad, 1)
        let vw: CGFloat
        let vh: CGFloat
        if !mismatch {
            vw = fw
            vh = fh
        } else if availW / availH > pRatio {
            vh = availH
            vw = vh * pRatio
        } else {
            vw = availW
            vh = vw / pRatio
        }
        let ox = (fw - vw) * 0.5
        let oy = (fh - vh) * 0.5
        let innerR: CGFloat = mismatch
            ? min(max(min(outerR - pad * 0.38, min(vw, vh) * 0.12).rounded(), MobileUiTokens.HubLayout.stageInnerRadiusMin), MobileUiTokens.HubLayout.stageInnerRadiusMax)
            : outerR
        return HubStageFit(
            rect: CGRect(x: ox, y: oy, width: vw, height: vh),
            innerR: innerR,
            hasStage: mismatch,
            padH: ox,
            padV: oy
        )
    }
}
