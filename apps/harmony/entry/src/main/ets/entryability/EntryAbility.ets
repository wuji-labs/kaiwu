import UIAbility from '@ohos.app.ability.UIAbility';
import AbilityConstant from '@ohos.app.ability.AbilityConstant';
import Want from '@ohos.app.ability.Want';
import window from '@ohos.window';
import hilog from '@ohos.hilog';

const DOMAIN = 0x0000;
const TAG = 'KaiwuEntryAbility';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onCreate, want: %{public}s', JSON.stringify(want));
    AppStorage.setOrCreate('appLaunchWant', want);
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onWindowStageCreate');

    windowStage.getMainWindow().then((mainWindow: window.Window) => {
      // 启用沉浸式全屏布局
      mainWindow.setWindowLayoutFullScreen(true).catch((err: Error) => {
        hilog.error(DOMAIN, TAG, 'Failed to set full screen: %{public}s', JSON.stringify(err));
      });

      // 设置系统状态栏与导航栏属性
      const sysBarProps: window.SystemBarProperties = {
        statusBarColor: '#00000000',
        navigationBarColor: '#00000000',
        statusBarContentColor: '#131111',
        navigationBarContentColor: '#131111'
      };
      mainWindow.setWindowSystemBarProperties(sysBarProps).catch((err: Error) => {
        hilog.error(DOMAIN, TAG, 'Failed to set system bar properties: %{public}s', JSON.stringify(err));
      });

      // 监听屏幕安全区避让（挖孔屏/状态栏/导航条）
      try {
        const topAvoidArea = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
        const bottomAvoidArea = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
        AppStorage.setOrCreate('topSafeHeight', px2vp(topAvoidArea.topRect.height));
        AppStorage.setOrCreate('bottomSafeHeight', px2vp(bottomAvoidArea.bottomRect.height));

        mainWindow.on('avoidAreaChange', (data) => {
          if (data.type === window.AvoidAreaType.TYPE_SYSTEM) {
            AppStorage.setOrCreate('topSafeHeight', px2vp(data.area.topRect.height));
          } else if (data.type === window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR) {
            AppStorage.setOrCreate('bottomSafeHeight', px2vp(data.area.bottomRect.height));
          }
        });
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'Failed to observe avoid area: %{public}s', JSON.stringify(e));
      }
    });

    // 加载主页面
    windowStage.loadContent('pages/Index', (err, data) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'Failed to load content: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, TAG, 'Succeeded in loading content: %{public}s', JSON.stringify(data));
    });
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onWindowStageDestroy');
  }

  onForeground(): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onForeground');
  }

  onBackground(): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onBackground');
  }
}
