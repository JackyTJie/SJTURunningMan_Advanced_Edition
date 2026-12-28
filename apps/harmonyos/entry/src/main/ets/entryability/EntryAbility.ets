import { ConfigurationConstant, Configuration, AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';

const DOMAIN: number = 0x0000;
const TAG: string = 'EntryAbility';

/**
 * 应用入口 UIAbility
 * 迁移自 Android: com.sjtu.runner.MainActivity（Activity -> UIAbility）
 */
export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onCreate');
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onDestroy');
  }

  private mainWindow?: window.Window;

  // 窗口返回物理像素。保留 px 单位，避免启动时 UIContext 尚未就绪或重复转换密度。
  private readonly updateInsets = (): void => {
    const win = this.mainWindow;
    if (!win) {
      return;
    }
    try {
      const bars = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      const cutout = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT);
      const gesture = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      AppStorage.setOrCreate('safeTop', Math.max(bars.topRect.height, cutout.topRect.height));
      AppStorage.setOrCreate('safeBottom', Math.max(bars.bottomRect.height, gesture.bottomRect.height,
        cutout.bottomRect.height));
      AppStorage.setOrCreate('safeLeft', Math.max(bars.leftRect.width, cutout.leftRect.width));
      AppStorage.setOrCreate('safeRight', Math.max(bars.rightRect.width, cutout.rightRect.width));
    } catch {
      hilog.warn(DOMAIN, TAG, 'Window insets unavailable');
    }
  };

  private updateSystemBars(mode?: ConfigurationConstant.ColorMode): void {
    const ink = mode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK ? '#FFFFFF' : '#000000';
    this.mainWindow?.setWindowSystemBarProperties({
      statusBarColor: '#00000000',
      navigationBarColor: '#00000000',
      statusBarContentColor: ink,
      navigationBarContentColor: ink
    }).catch(() => {
      hilog.warn(DOMAIN, TAG, 'System bar styling unavailable');
    });
  }

  onConfigurationUpdate(config: Configuration): void {
    this.updateSystemBars(config.colorMode);
  }

  onWindowStageDestroy(): void {
    const win = this.mainWindow;
    this.mainWindow = undefined;
    try {
      win?.off('avoidAreaChange', this.updateInsets);
    } catch {
      // Stage 销毁回调可能晚于窗口释放，此时系统已经清理监听。
      hilog.debug(DOMAIN, TAG, 'Window already released');
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onWindowStageCreate');

    try {
      const win = windowStage.getMainWindowSync();
      this.mainWindow = win;
      win.on('avoidAreaChange', this.updateInsets);
      win.setWindowLayoutFullScreen(true).then(() => {
        if (this.mainWindow !== win) {
          return;
        }
        this.updateInsets();
        this.updateSystemBars(this.context.config.colorMode);
      }).catch(() => {
        hilog.warn(DOMAIN, TAG, 'Keeping default window layout');
      });
    } catch {
      hilog.warn(DOMAIN, TAG, 'Main window unavailable');
    }

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'Failed to load content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, TAG, '%{public}s', 'Succeeded in loading content.');
    });
  }

  onForeground(): void {
    this.updateInsets();
  }

  onBackground(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onBackground');
  }
}
