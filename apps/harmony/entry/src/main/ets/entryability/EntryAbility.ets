// Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
import { UIAbility, AbilityConstant, Want, Configuration } from '@kit.AbilityKit';
import { window, KeyboardAvoidMode } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { WindowThemeService } from '../services/WindowThemeService';

const DOMAIN = 0x0000;
const TAG = 'KaiwuEntryAbility';

export default class EntryAbility extends UIAbility {
  private mainWindow: window.Window | null = null;
  private backgroundEnteredAt: number = 0;
  private wantSequence: number = 0;
  private foregroundSequence: number = 0;
  private themeService: WindowThemeService = WindowThemeService.getInstance();

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onCreate, launchReason=%{public}d', launchParam.launchReason);
    this.themeService.initContext(this.context);
    AppStorage.setOrCreate('appLifecycleState', 'created');
    AppStorage.setOrCreate('lastBackgroundDurationMs', 0);
    AppStorage.setOrCreate('appForegroundSeq', 0);
    AppStorage.setOrCreate('keyboardHeightVp', 0);
    this.publishLaunchWant(want);
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onNewWant, launchReason=%{public}d, uri=%{public}s',
      launchParam.launchReason, want.uri ?? '');
    this.publishLaunchWant(want);
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onConfigurationUpdate, colorMode=%{public}s',
      String(newConfig.colorMode));
    this.themeService.onSystemColorModeChanged(newConfig.colorMode);
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onDestroy');
    this.persistCookiesSafely();
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onWindowStageCreate');

    windowStage.getMainWindow().then((win: window.Window) => {
      this.mainWindow = win;
      this.themeService.attachMainWindow(win);

      // 启用沉浸式全屏布局
      win.setWindowLayoutFullScreen(true).catch((err: BusinessError) => {
        hilog.error(DOMAIN, TAG, 'Failed to set full screen: %{public}s', err.message ?? '');
      });

      // 监听屏幕安全区避让（挖孔屏 / 状态栏 / 底部手势条）
      try {
        const topAvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
        const bottomAvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
        AppStorage.setOrCreate('topSafeHeight', px2vp(topAvoidArea.topRect.height));
        AppStorage.setOrCreate('bottomSafeHeight', px2vp(bottomAvoidArea.bottomRect.height));

        win.on('avoidAreaChange', (data: window.AvoidAreaOptions) => {
          if (data.type === window.AvoidAreaType.TYPE_SYSTEM) {
            AppStorage.setOrCreate('topSafeHeight', px2vp(data.area.topRect.height));
          } else if (data.type === window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR) {
            AppStorage.setOrCreate('bottomSafeHeight', px2vp(data.area.bottomRect.height));
          }
        });
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'Failed to observe avoidAreaChange: %{public}s', JSON.stringify(e));
      }

      // 监听软键盘高度变化并实时同步给 Web 壳与页面
      try {
        win.on('keyboardHeightChange', (heightPx: number) => {
          const heightVp = heightPx > 0 ? px2vp(heightPx) : 0;
          AppStorage.setOrCreate('keyboardHeightVp', heightVp);
        });
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'Failed to observe keyboardHeightChange: %{public}s', JSON.stringify(e));
      }
    }).catch((err: BusinessError) => {
      hilog.error(DOMAIN, TAG, 'getMainWindow failed: %{public}s', err.message ?? '');
    });

    // 加载主页面并在内容加载完成后配置全屏软键盘 RESIZE 避让
    windowStage.loadContent('pages/Index', (err: BusinessError) => {
      if (err && err.code) {
        hilog.error(DOMAIN, TAG, 'Failed to load content: code=%{public}d, msg=%{public}s',
          err.code, err.message ?? '');
        return;
      }
      hilog.info(DOMAIN, TAG, 'Succeeded in loading pages/Index');
      try {
        const syncWindow = windowStage.getMainWindowSync();
        syncWindow.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
      } catch (avoidErr) {
        hilog.warn(DOMAIN, TAG, 'setKeyboardAvoidMode(RESIZE) failed: %{public}s', JSON.stringify(avoidErr));
      }
    });
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onWindowStageDestroy');
    if (this.mainWindow !== null) {
      try {
        this.mainWindow.off('avoidAreaChange');
        this.mainWindow.off('keyboardHeightChange');
      } catch (e) {
        hilog.debug(DOMAIN, TAG, 'Detach window listeners ignored');
      }
      this.mainWindow = null;
    }
  }

  onForeground(): void {
    const now = Date.now();
    const durationMs = this.backgroundEnteredAt > 0 ? Math.max(0, now - this.backgroundEnteredAt) : 0;
    this.backgroundEnteredAt = 0;
    this.foregroundSequence += 1;

    hilog.info(DOMAIN, TAG, 'EntryAbility onForeground, backgroundDurationMs=%{public}d', durationMs);
    AppStorage.setOrCreate('appLifecycleState', 'foreground');
    AppStorage.setOrCreate('lastBackgroundDurationMs', durationMs);
    AppStorage.setOrCreate('appForegroundSeq', this.foregroundSequence);
  }

  onBackground(): void {
    this.backgroundEnteredAt = Date.now();
    hilog.info(DOMAIN, TAG, 'EntryAbility onBackground');
    AppStorage.setOrCreate('appLifecycleState', 'background');
    this.persistCookiesSafely();
  }

  private publishLaunchWant(want: Want): void {
    this.wantSequence += 1;
    const clonedWant: Want = {
      bundleName: want.bundleName,
      abilityName: want.abilityName,
      action: want.action,
      uri: want.uri,
      type: want.type,
      entities: want.entities,
      parameters: want.parameters
    };
    AppStorage.setOrCreate('appLaunchWant', clonedWant);
    AppStorage.setOrCreate('appLaunchWantSeq', this.wantSequence);
  }

  private persistCookiesSafely(): void {
    try {
      webview.WebCookieManager.saveCookieAsync().catch(() => {});
    } catch (e) {
      hilog.debug(DOMAIN, TAG, 'saveCookieAsync ignored before web kernel init');
    }
  }
}
