/// Dimensions sent to the Windows virtual-display driver.
struct VirtualDisplaySpec: Equatable {
    var width: Int = MobileUiTokens.DisplaySpec.followFallbackW
    var height: Int = MobileUiTokens.DisplaySpec.followFallbackH
    var hz: Int = MobileUiTokens.DisplaySpec.hzMin

    /// Match the host's validation in either orientation.
    var isValid: Bool {
        (MobileUiTokens.DisplaySpec.longMin...MobileUiTokens.DisplaySpec.longMax).contains(max(width, height)) &&
            (MobileUiTokens.DisplaySpec.shortMin...MobileUiTokens.DisplaySpec.shortMax).contains(min(width, height)) &&
            (MobileUiTokens.DisplaySpec.hzMin...MobileUiTokens.DisplaySpec.hzMax).contains(hz)
    }

    /// The driver uses even dimensions; do not swap or landscape-lock the user's custom size.
    var evenDimensions: Self { Self(width: width & ~1, height: height & ~1, hz: hz) }

    /// Match upstream's follow-controller size: native landscape dimensions, bounded by the driver.
    static func followingController(width: Int, height: Int, hz: Int) -> Self {
        let long = max(width, height)
        let short = min(width, height)
        let refresh = min(max(hz, MobileUiTokens.DisplaySpec.hzMin), MobileUiTokens.DisplaySpec.hzMax)
        guard long >= MobileUiTokens.DisplaySpec.followMinLong,
              short >= MobileUiTokens.DisplaySpec.followMinShort else { return Self(hz: refresh) }
        return Self(
            width: min(max(long, MobileUiTokens.DisplaySpec.longMin), MobileUiTokens.DisplaySpec.longMax),
            height: min(max(short, MobileUiTokens.DisplaySpec.shortMin), MobileUiTokens.DisplaySpec.shortMax),
            hz: refresh
        ).evenDimensions
    }
}
