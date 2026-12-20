import { Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { receiveShare } from '../ShareInbox';
import { window } from '@kit.ArkUI';
import * as core from 'libentry.so';
import { i18n } from '@kit.LocalizationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

function detectSystemEnglish(lang?: string): boolean {
  try {
    const raw = (lang && lang.length > 0 ? lang : i18n.System.getSystemLanguage()).toLowerCase();
    return !raw.startsWith('zh');
  } catch {
    return false;
  }
}

export default class EntryAbility extends UIAbility {
  onNewWant(want: Want): void {
    receiveShare(want, this.context.abilityInfo.bundleName);
  }

  onCreate(want: Want): void {
    receiveShare(want, this.context.abilityInfo.bundleName);
    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    } catch {
      hilog.warn(0x0000, 'RemoteControl', 'Could not follow system color mode.');
    }
    const isDark = this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    AppStorage.setOrCreate('systemDark', isDark);
    AppStorage.setOrCreate('systemEn', detectSystemEnglish(this.context.config.language));
  }

  onBackground(): void {
    AppStorage.setOrCreate('captureEpoch', (AppStorage.get<number>('captureEpoch') || 0) + 1);
    core.stopMicrophone();
  }

  onDestroy(): void { core.stopMicrophone(); }

  onConfigurationUpdate(newConfig: Configuration): void {
    if (newConfig.colorMode !== undefined) {
      const isDark = newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
      AppStorage.setOrCreate('systemDark', isDark);
    }
    if (newConfig.language !== undefined) {
      AppStorage.setOrCreate('systemEn', detectSystemEnglish(newConfig.language));
    }
  }

  onWindowStageCreate(stage: window.WindowStage): void {
    stage.loadContent('pages/Index', (error) => {
      if (error.code) {
        hilog.error(0x0000, 'RemoteControl', 'Page load failed: %{public}d', error.code);
      }
    });
  }
}
