export const TOUCH_WIRE_WORDS_PER_CONTACT: number = 4;
export const TOUCH_WIRE_MAX_CONTACTS: number = 10;
export const TOUCH_WIRE_MAX_WORDS: number = TOUCH_WIRE_WORDS_PER_CONTACT * TOUCH_WIRE_MAX_CONTACTS;

function clampU16(value: number): number {
  return Math.round(Math.max(0, Math.min(0xFFFF, value)));
}

/** Encodes one contact as the frozen RcTouchContact wire tuple id, phase, x, y. */
export function encodeTouchContact(id: number, phase: number, x: number, y: number): number[] {
  const idByte: number = ((Math.trunc(id) % 16) + 16) % 16;
  return [idByte, Math.trunc(phase), clampU16(x), clampU16(y)];
}
