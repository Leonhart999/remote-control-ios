/// Dimensions sent to the Windows virtual-display driver.
struct VirtualDisplaySpec: Equatable {
    var width: Int = MobileUiTokens.displaySpecFollowFallbackW
    var height: Int = MobileUiTokens.displaySpecFollowFallbackH
    var hz: Int = MobileUiTokens.displaySpecHzMin

    /// Match the host's validation in either orientation.
    var isValid: Bool {
        (MobileUiTokens.displaySpecLongMin...MobileUiTokens.displaySpecLongMax).contains(max(width, height)) &&
            (MobileUiTokens.displaySpecShortMin...MobileUiTokens.displaySpecShortMax).contains(min(width, height)) &&
            (MobileUiTokens.displaySpecHzMin...MobileUiTokens.displaySpecHzMax).contains(hz)
    }

    /// The driver uses even dimensions; do not swap or landscape-lock the user's custom size.
    var evenDimensions: Self { Self(width: width & ~1, height: height & ~1, hz: hz) }

    /// Match upstream's follow-controller size: native landscape dimensions, bounded by the driver.
    static func followingController(width: Int, height: Int, hz: Int) -> Self {
        let long = max(width, height)
        let short = min(width, height)
        let refresh = min(max(hz, MobileUiTokens.displaySpecHzMin), MobileUiTokens.displaySpecHzMax)
        guard long >= MobileUiTokens.displaySpecFollowMinLong,
              short >= MobileUiTokens.displaySpecFollowMinShort else { return Self(hz: refresh) }
        return Self(
            width: min(max(long, MobileUiTokens.displaySpecLongMin), MobileUiTokens.displaySpecLongMax),
            height: min(max(short, MobileUiTokens.displaySpecShortMin), MobileUiTokens.displaySpecShortMax),
            hz: refresh
        ).evenDimensions
    }
}
