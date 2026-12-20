import { Configuration, ConfigurationConstant, UIAbility } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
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
  onCreate(): void {
    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    } catch {
      hilog.warn(0x0000, 'RemoteControl', 'Could not follow system color mode.');
    }
    const isDark = this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    AppStorage.setOrCreate('systemDark', isDark);
    AppStorage.setOrCreate('systemEn', detectSystemEnglish(this.context.config.language));
  }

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
