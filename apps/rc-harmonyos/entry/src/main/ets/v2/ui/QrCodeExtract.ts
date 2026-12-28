const RC_CODE_REGEX: RegExp = /^rcr?1[1-9A-HJ-NP-Za-km-z]{16,}$/;


export function extractValidRcCode(raw: string | null | undefined, validRoom: (code: string) => boolean): string | null {
  if (raw === null || raw === undefined) {
    return null;
  }
  const trimmed: string = raw.trim();
  if (trimmed.length === 0) {
    return null;
  }
  if (trimmed.startsWith('rcet1:')) {
    return validRoom(trimmed) ? trimmed : null;
  }
  if (RC_CODE_REGEX.test(trimmed)) {
    return trimmed;
  }
  const tokens: string[] = trimmed.split(/\s+/);
  for (let i = 0; i < tokens.length; i++) {
    const token: string = tokens[i];
    if (RC_CODE_REGEX.test(token)) {
      return token;
    }
  }
  return null;
}
