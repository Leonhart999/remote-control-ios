import { Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { display, KeyboardAvoidMode, UIContext, window } from '@kit.ArkUI';
import { i18n } from '@kit.LocalizationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import * as core from 'libentry.so';
import { receiveShare } from '../ShareInbox';

function detectSystemEnglish(lang?: string): boolean {
  try {
    const raw = (lang && lang.length > 0 ? lang : i18n.System.getSystemLanguage()).toLowerCase();
    return !raw.startsWith('zh');
  } catch {
    return false;
  }
}

export default class EntryAbility extends UIAbility {
  private mainWindow?: window.Window;
  private uiContext?: UIContext;
  private mainWindowAttached: boolean = false;
  private avoidAreaListener = (data: window.AvoidAreaOptions): void => {
    if (
      data.type === window.AvoidAreaType.TYPE_SYSTEM ||
      data.type === window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR ||
      data.type === window.AvoidAreaType.TYPE_CUTOUT
    ) {
      this.syncSafeAreas();
    }
  };

  private pxToVp(px: number): number {
    if (!Number.isFinite(px) || px <= 0) return 0;
    try {
      if (this.uiContext) {
        return Math.max(0, this.uiContext.px2vp(px));
      }
    } catch {
      // Fall back to default display density when UIContext is unavailable.
    }
    try {
      const density = display.getDefaultDisplaySync().densityPixels;
      if (density > 0) return Math.max(0, px / density);
    } catch {
      // Ignore display query failures.
    }
    return 0;
  }

  private syncSafeAreas(): void {
    const win = this.mainWindow;
    if (!win) return;
    try {
      const systemArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      const navArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      const cutoutArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT);

      const systemTop = this.pxToVp(systemArea.topRect.height);
      const systemBottom = this.pxToVp(systemArea.bottomRect.height);
      const systemLeft = this.pxToVp(systemArea.leftRect.width);
      const systemRight = this.pxToVp(systemArea.rightRect.width);

      const navBottom = this.pxToVp(navArea.bottomRect.height);

      const cutoutTop = this.pxToVp(cutoutArea.topRect.height);
      const cutoutBottom = this.pxToVp(cutoutArea.bottomRect.height);
      const cutoutLeft = this.pxToVp(cutoutArea.leftRect.width);
      const cutoutRight = this.pxToVp(cutoutArea.rightRect.width);

      AppStorage.setOrCreate('rcSafeTop', Math.max(systemTop, cutoutTop));
      AppStorage.setOrCreate('rcSafeBottom', Math.max(navBottom, systemBottom, cutoutBottom));
      AppStorage.setOrCreate('rcSafeLeft', Math.max(systemLeft, cutoutLeft));
      AppStorage.setOrCreate('rcSafeRight', Math.max(systemRight, cutoutRight));
    } catch {
      hilog.warn(0x0000, 'RemoteControl', 'Could not read window avoid areas.');
    }
  }

  onNewWant(want: Want): void {
    receiveShare(want, this.context.abilityInfo.bundleName);
  }

  onCreate(want: Want): void {
    receiveShare(want, this.context.abilityInfo.bundleName);
    // themeMode is persisted via ArkUI PersistentStorage in pages/Index.ets and cannot be
    // read synchronously before UIContext initialization; keep COLOR_MODE_NOT_SET as safe default.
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

  private attachMainWindow(win: window.Window): void {
    if (this.mainWindow === win && this.mainWindowAttached) {
      return;
    }
    this.mainWindow = win;
    this.mainWindowAttached = true;
    try {
      win.setWindowLayoutFullScreen(true).then(() => {
        this.syncSafeAreas();
      }).catch(() => {
        hilog.warn(0x0000, 'RemoteControl', 'Could not enable full-screen window layout.');
      });
    } catch {
      hilog.warn(0x0000, 'RemoteControl', 'Could not request full-screen window layout.');
    }
    try {
      win.on('avoidAreaChange', this.avoidAreaListener);
    } catch {
      hilog.warn(0x0000, 'RemoteControl', 'Could not register avoidAreaChange listener.');
    }
    this.syncSafeAreas();
  }

  onWindowStageCreate(stage: window.WindowStage): void {
    AppStorage.setOrCreate('rcSafeTop', 0);
    AppStorage.setOrCreate('rcSafeBottom', 0);
    AppStorage.setOrCreate('rcSafeLeft', 0);
    AppStorage.setOrCreate('rcSafeRight', 0);

    try {
      this.attachMainWindow(stage.getMainWindowSync());
    } catch {
      hilog.warn(0x0000, 'RemoteControl', 'Could not acquire main window.');
    }

    stage.loadContent('pages/Index', (error) => {
      if (error.code) {
        hilog.error(0x0000, 'RemoteControl', 'Page load failed: %{public}d', error.code);
        return;
      }
      try {
        const mainWindow = this.mainWindow ?? stage.getMainWindowSync();
        this.attachMainWindow(mainWindow);
        const uiContext = mainWindow.getUIContext();
        this.uiContext = uiContext;
        uiContext.setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
      } catch {
        hilog.warn(0x0000, 'RemoteControl', 'Could not configure keyboard avoid mode.');
      }
      this.syncSafeAreas();
    });
  }

  onWindowStageDestroy(): void {
    if (this.mainWindow) {
      if (this.mainWindowAttached) {
        try {
          this.mainWindow.off('avoidAreaChange', this.avoidAreaListener);
        } catch {
          // Ignore listener cleanup errors during teardown.
        }
      }
      this.mainWindow = undefined;
    }
    this.mainWindowAttached = false;
    this.uiContext = undefined;
  }
}
