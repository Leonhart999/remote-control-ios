import { userAuth } from '@kit.UserAuthenticationKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';

// A fresh, foreground-only confirmation before using saved credentials. No silent fallback.
export class LocalAuth {
  private abort?: () => void;

  cancel(): void { this.abort?.(); }

  confirm(en: boolean): Promise<boolean> {
    this.cancel();
    return new Promise<boolean>((resolve) => {
      let instance: userAuth.UserAuthInstance | undefined = undefined;
      let finished = false;
      let timer = -1;
      const finish = (success: boolean): void => {
        if (finished) return;
        finished = true;
        clearTimeout(timer);
        this.abort = undefined;
        try { instance?.off('result'); } catch {}
        if (!success) {
          try { instance?.cancel(); } catch {}
        }
        resolve(success);
      };
      try {
        const types: userAuth.UserAuthType[] = [];
        for (const type of [userAuth.UserAuthType.FINGERPRINT, userAuth.UserAuthType.FACE, userAuth.UserAuthType.PIN]) {
          try {
            userAuth.getAvailableStatus(type, userAuth.AuthTrustLevel.ATL1);
            types.push(type);
          } catch {}
        }
        if (!types.length) { finish(false); return; }
        instance = userAuth.getUserAuthInstance({
          challenge: cryptoFramework.createRandom().generateRandomSync(32).data,
          authType: types,
          authTrustLevel: userAuth.AuthTrustLevel.ATL1,
        }, { title: en ? 'Verify to use saved credentials' : '验证身份后使用已保存的解锁凭据' });
        instance.on('result', {
          onResult: (result: userAuth.UserAuthResult): void => { finish(result.result === userAuth.UserAuthResultCode.SUCCESS); },
        });
        this.abort = () => finish(false);
        timer = setTimeout(() => finish(false), 60000);
        instance.start();
      } catch { finish(false); }
    });
  }
}
