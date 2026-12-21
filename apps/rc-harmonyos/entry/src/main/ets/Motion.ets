import { curves } from '@kit.ArkUI';

export const MOTION_FAST_MS: number = 160;
export const MOTION_STANDARD_MS: number = 240;
export const MOTION_SLOW_MS: number = 320;

/**
 * Standard HarmonyOS spring curve for page transitions and container shifts.
 */
export function springStandard(): curves.ICurve {
  return curves.springMotion(0.38, 0.86);
}

/**
 * Responsive spring curve for interactive panels, KeyBar, and floating banners.
 */
export function springSnappy(): curves.ICurve {
  return curves.responsiveSpringMotion(0.28, 0.88);
}

/**
 * Physical interpolating spring for drawers, sheets, and collapsible sections.
 */
export function springGentle(): curves.ICurve {
  return curves.interpolatingSpring(0, 1, 228, 30);
}

/**
 * Short non-spring ease for micro-feedback (opacity, color, hover, quick dismiss).
 */
export function easeMicro(): curves.ICurve {
  return curves.cubicBezierCurve(0.2, 0.0, 0.2, 1.0);
}

/**
 * Interruptible slide-and-fade transition for pushing secondary views (e.g. Settings).
 */
export function pageForwardTransition(): TransitionEffect {
  return TransitionEffect.asymmetric(
    TransitionEffect.OPACITY
      .combine(TransitionEffect.move(TransitionEdge.END))
      .animation({ curve: springStandard() }),
    TransitionEffect.OPACITY
      .combine(TransitionEffect.move(TransitionEdge.END))
      .animation({ duration: MOTION_FAST_MS, curve: easeMicro() }),
  );
}

/**
 * Subtle counterpart transition for the root lobby container during view switches.
 */
export function pageLobbyTransition(): TransitionEffect {
  return TransitionEffect.asymmetric(
    TransitionEffect.OPACITY
      .combine(TransitionEffect.translate({ x: -16 }))
      .animation({ curve: springStandard() }),
    TransitionEffect.OPACITY
      .combine(TransitionEffect.translate({ x: -16 }))
      .animation({ duration: MOTION_FAST_MS, curve: easeMicro() }),
  );
}

/**
 * Standard bottom sheet enter/exit transition.
 */
export function bottomSheetTransition(): TransitionEffect {
  return TransitionEffect.asymmetric(
    TransitionEffect.OPACITY
      .combine(TransitionEffect.move(TransitionEdge.BOTTOM))
      .animation({ curve: springGentle() }),
    TransitionEffect.OPACITY
      .combine(TransitionEffect.move(TransitionEdge.BOTTOM))
      .animation({ duration: MOTION_FAST_MS, curve: easeMicro() }),
  );
}

/**
 * Drawer enter/exit transition from the specified edge.
 */
export function drawerTransition(edge: TransitionEdge = TransitionEdge.END): TransitionEffect {
  return TransitionEffect.asymmetric(
    TransitionEffect.OPACITY
      .combine(TransitionEffect.move(edge))
      .animation({ curve: springStandard() }),
    TransitionEffect.OPACITY
      .combine(TransitionEffect.move(edge))
      .animation({ duration: MOTION_FAST_MS, curve: easeMicro() }),
  );
}

/**
 * Interruptible collapse/expand transition for inline panels (e.g. EasyTier config, Fn row).
 */
export function collapseTransition(): TransitionEffect {
  return TransitionEffect.asymmetric(
    TransitionEffect.OPACITY
      .combine(TransitionEffect.translate({ y: -8 }))
      .animation({ curve: springSnappy() }),
    TransitionEffect.OPACITY
      .combine(TransitionEffect.translate({ y: -6 }))
      .animation({ duration: MOTION_FAST_MS, curve: easeMicro() }),
  );
}

/**
 * Bottom-anchored KeyBar enter/exit transition.
 */
export function keyBarTransition(): TransitionEffect {
  return TransitionEffect.asymmetric(
    TransitionEffect.OPACITY
      .combine(TransitionEffect.move(TransitionEdge.BOTTOM))
      .animation({ curve: springSnappy() }),
    TransitionEffect.OPACITY
      .combine(TransitionEffect.move(TransitionEdge.BOTTOM))
      .animation({ duration: MOTION_FAST_MS, curve: easeMicro() }),
  );
}

/**
 * Floating notice and file-transfer banner transition.
 */
export function bannerTransition(): TransitionEffect {
  return TransitionEffect.asymmetric(
    TransitionEffect.OPACITY
      .combine(TransitionEffect.translate({ y: -10 }))
      .animation({ curve: springSnappy() }),
    TransitionEffect.OPACITY
      .combine(TransitionEffect.translate({ y: -8 }))
      .animation({ duration: MOTION_FAST_MS, curve: easeMicro() }),
  );
}
