import { stylusInteraction } from '@kit.Penkit';

// Dynamically loaded only on API 19+ products with the Pen Kit service.
export function watchPenGestures(toggle: () => void): () => void {
  let doubleTap = false;
  let squeeze = false;
  try {
    stylusInteraction.on('doubleTap', toggle);
    doubleTap = true;
  } catch { /* Keep the on-screen switch available. */ }
  try {
    stylusInteraction.on('squeeze', toggle);
    squeeze = true;
  } catch { /* The device can support double-tap alone. */ }
  return () => {
    if (doubleTap) {
      try { stylusInteraction.off('doubleTap', toggle); } catch {}
    }
    if (squeeze) {
      try { stylusInteraction.off('squeeze', toggle); } catch {}
    }
  };
}
