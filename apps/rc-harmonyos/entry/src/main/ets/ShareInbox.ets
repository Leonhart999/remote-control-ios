import { Want } from '@kit.AbilityKit';
import { systemShare } from '@kit.ShareKit';
import { shareDraft } from './PlatformPolicy';

let generation: number = 0;

// Only accept Share Kit records. Never treat a caller-supplied raw path, peer or
// command as trusted, even when the ability is launched using an explicit Want.
export async function receiveShare(want: Want, bundle: string): Promise<void> {
  if (want.action !== 'ohos.want.action.sendData' && want.action !== 'ohos.want.action.sendMultipleData') return;
  const current = ++generation;
  AppStorage.setOrCreate('incomingShare', `loading:${current}`);
  try {
    const data = await systemShare.getSharedData(want);
    if (current !== generation || AppStorage.get<string>('incomingShare') !== `loading:${current}`) return;
    const draft = shareDraft(data.getRecords(), bundle);
    AppStorage.setOrCreate('incomingShare', JSON.stringify({ generation: current, draft }));
  } catch {
    if (current === generation && AppStorage.get<string>('incomingShare') === `loading:${current}`) {
      AppStorage.setOrCreate('incomingShare', `invalid:${current}`);
    }
  }
}
