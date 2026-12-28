import { FloatingSurface, reveal } from '../view/Surface';
import { abilityAccessCtrl, bundleManager, common, Permissions, Want } from '@kit.AbilityKit';
import { geoLocationManager } from '@kit.LocationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { promptAction, window } from '@kit.ArkUI';
import { AppConfig } from '../config/AppConfig';
import {
  GpsSignalLevel,
  LiveRunRecorder,
  LiveRunSnapshot,
  LiveRunStage,
  RecordedRunSummary,
  gpsSignalLabel
} from '../service/LiveRunRecorder';
import { MainViewModel } from '../viewmodel/MainViewModel';
import { RoutePreviewCanvas } from '../view/RoutePreviewCanvas';
import { formatPaceSec } from '../view/Controls';
import { pad2 } from '../utils/FormatUtil';

const DOMAIN: number = 0x0000;
const TAG: string = 'GoRunPage';

const RUN_GREEN: string = '#10B981';
const RUN_BLUE: string = '#0B6BA5';
const RUN_DARK: string = '#0A2239';
const RUN_RED: string = '#BA1A1A';

const LOCATION_PERMISSIONS: Permissions[] = [
  'ohos.permission.APPROXIMATELY_LOCATION',
  'ohos.permission.LOCATION'
];

function formatElapsedClock(ms: number): string {
  const totalSec = Math.max(0, Math.floor(ms / 1000));
  const h = Math.floor(totalSec / 3600);
  const m = Math.floor((totalSec % 3600) / 60);
  const s = totalSec % 60;
  if (h > 0) {
    return `${pad2(h)}:${pad2(m)}:${pad2(s)}`;
  }
  return `${pad2(m)}:${pad2(s)}`;
}

/**
 * 「去跑步」实时跟跑页（二级全屏页，挂载于 Index Navigation 栈）。
 * 最小权限原则：仅用户主动打开本页时才请求前台定位，不申请后台定位权限。
 */
@Component
export struct GoRunPage {
  navStack: NavPathStack = new NavPathStack();
  private viewModel: MainViewModel = MainViewModel.getInstance();

  @State permissionGranted: boolean = false;
  @State permissionDenied: boolean = false;
  @State snapshot: LiveRunSnapshot = new LiveRunSnapshot();
  private mapSurface: FloatingSurface = new FloatingSurface();
  @State countdown: number = 3;
  @State followCurrent: boolean = true;
  @State holdProgress: number = 0;
  @State holdHint: string = '';

  @State wantSaveRoute: boolean = true;
  @State routeNameInput: string = '';

  private recorder: LiveRunRecorder = new LiveRunRecorder();
  private countdownTimer: number = -1;
  private activeClockTimer: number = -1;
  private holdTimer: number = -1;
  private holdStartedAt: number = 0;
  private locationRegistered: boolean = false;
  private locationCallback: ((location: geoLocationManager.Location) => void) | null = null;

  aboutToAppear(): void {
    this.viewModel.resetGoRun();
    this.setKeepScreenOn(true);
    this.checkAndRequestPermission();
  }

  aboutToDisappear(): void {
    this.stopAllTimers();
    this.stopLocationUpdates();
    this.setKeepScreenOn(false);
  }

  private setKeepScreenOn(enabled: boolean): void {
    try {
      const context = getContext(this) as common.UIAbilityContext;
      window.getLastWindow(context).then((win: window.Window) => {
        win.setWindowKeepScreenOn(enabled).catch(() => {
        });
      }).catch(() => {
      });
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'setKeepScreenOn failed: %{public}s', (e as Error).message);
    }
  }

  private async checkAndRequestPermission(): Promise<void> {
    try {
      const atManager = abilityAccessCtrl.createAtManager();
      const bundleInfo = await bundleManager.getBundleInfoForSelf(
        bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION
      );
      const tokenId = bundleInfo.appInfo.accessTokenId;
      let alreadyGranted = true;
      for (let i = 0; i < LOCATION_PERMISSIONS.length; i++) {
        const status = atManager.checkAccessTokenSync(tokenId, LOCATION_PERMISSIONS[i]);
        if (status !== abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED) {
          alreadyGranted = false;
          break;
        }
      }
      if (alreadyGranted) {
        this.onPermissionGranted();
        return;
      }

      const context = getContext(this) as common.UIAbilityContext;
      const result = await atManager.requestPermissionsFromUser(context, LOCATION_PERMISSIONS);
      let grantedAny = false;
      for (let i = 0; i < result.authResults.length; i++) {
        if (result.authResults[i] === 0) {
          grantedAny = true;
          break;
        }
      }
      if (grantedAny) {
        this.onPermissionGranted();
      } else {
        this.permissionGranted = false;
        this.permissionDenied = true;
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'request location permission failed: %{public}s', (e as Error).message);
      this.permissionGranted = false;
      this.permissionDenied = true;
    }
  }

  private openAppSettings(): void {
    try {
      const context = getContext(this) as common.UIAbilityContext;
      const want: Want = {
        bundleName: 'com.huawei.hmos.settings',
        abilityName: 'com.huawei.hmos.settings.MainAbility',
        uri: 'application_info_entry',
        parameters: {
          pushParams: context.abilityInfo.bundleName
        }
      };
      context.startAbility(want).catch(() => {
        promptAction.showToast({ message: '请在系统设置中开启定位权限', duration: 2000 });
      });
    } catch (e) {
      promptAction.showToast({ message: '请在系统设置中开启定位权限', duration: 2000 });
    }
  }

  private onPermissionGranted(): void {
    this.permissionGranted = true;
    this.permissionDenied = false;
    this.startLocationUpdates();
    this.startCountdown();
  }

  private startLocationUpdates(): void {
    if (this.locationRegistered) {
      return;
    }
    try {
      const request: geoLocationManager.ContinuousLocationRequest = {
        interval: 1,
        locationScenario: geoLocationManager.UserActivityScenario.SPORT
      };
      const cb = (loc: geoLocationManager.Location): void => {
        this.snapshot = this.recorder.onLocation(
          loc.longitude,
          loc.latitude,
          Number.isFinite(loc.accuracy) ? loc.accuracy : undefined,
          loc.timeStamp > 0 ? loc.timeStamp : Date.now()
        );
      };
      this.locationCallback = cb;
      geoLocationManager.on('locationChange', request, cb);
      this.locationRegistered = true;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'start location updates failed: %{public}s', (e as Error).message);
      promptAction.showToast({ message: '定位服务不可用，请确认系统定位开关已开启', duration: 2000 });
    }
  }

  private stopLocationUpdates(): void {
    if (!this.locationRegistered) {
      return;
    }
    this.locationRegistered = false;
    try {
      if (this.locationCallback !== null) {
        geoLocationManager.off('locationChange', this.locationCallback);
      } else {
        geoLocationManager.off('locationChange');
      }
    } catch (e) {
      // 忽略关闭定位异常
    }
    this.locationCallback = null;
  }

  private startCountdown(): void {
    this.stopAllTimers();
    this.countdown = 3;
    this.countdownTimer = setInterval(() => {
      if (this.countdown > 1) {
        this.countdown -= 1;
      } else {
        this.clearCountdownTimer();
        this.beginRunning();
      }
    }, 1000);
  }

  private clearCountdownTimer(): void {
    if (this.countdownTimer !== -1) {
      clearInterval(this.countdownTimer);
      this.countdownTimer = -1;
    }
  }

  private beginRunning(): void {
    this.clearCountdownTimer();
    this.snapshot = this.recorder.beginRunning();
    this.startActiveClock();
  }

  private startActiveClock(): void {
    if (this.activeClockTimer !== -1) {
      return;
    }
    this.activeClockTimer = setInterval(() => {
      if (this.snapshot.stage === LiveRunStage.RUNNING) {
        this.snapshot = this.recorder.snapshot();
      }
    }, 1000);
  }

  private stopAllTimers(): void {
    this.clearCountdownTimer();
    if (this.activeClockTimer !== -1) {
      clearInterval(this.activeClockTimer);
      this.activeClockTimer = -1;
    }
    if (this.holdTimer !== -1) {
      clearInterval(this.holdTimer);
      this.holdTimer = -1;
    }
  }

  private finishActiveRun(): void {
    this.stopAllTimers();
    this.stopLocationUpdates();
    this.setKeepScreenOn(false);
    const summary = this.recorder.finish();
    this.routeNameInput = summary.defaultRouteName;
    this.wantSaveRoute = true;
    this.viewModel.setRecordedRun(summary);
  }

  private confirmExitActiveRun(): void {
    if (this.snapshot.stage === LiveRunStage.COUNTDOWN) {
      this.navStack.pop();
      return;
    }
    AlertDialog.show({
      title: '结束或放弃本次跑步？',
      message: '可以直接结算本次跑步（选择是否上传或保存路线），也可以直接放弃并返回工作台。',
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: '放弃返回',
        fontColor: $r('app.color.error_color'),
        action: () => {
          this.navStack.pop();
        }
      },
      secondaryButton: {
        value: '结束并结算',
        action: () => {
          this.finishActiveRun();
        }
      }
    });
  }

  private tryCloseSummary(): void {
    const summary = this.viewModel.recordedRun;
    if (summary !== undefined && !this.viewModel.recordedUploaded
      && this.viewModel.recordedSavedRouteName === undefined && summary.canSaveRoute) {
      AlertDialog.show({
        title: '确定离开结算页？',
        message: '本次跑步记录尚未上传，也尚未保存为固定路线，离开后将清空本次临时记录。',
        autoCancel: true,
        alignment: DialogAlignment.Center,
        primaryButton: {
          value: '留在本页',
          action: () => {
          }
        },
        secondaryButton: {
          value: '确认离开',
          fontColor: $r('app.color.error_color'),
          action: () => {
            this.viewModel.resetGoRun();
            this.navStack.pop();
          }
        }
      });
      return;
    }
    this.viewModel.resetGoRun();
    this.navStack.pop();
  }

  private handleBackPress(): boolean {
    if (this.viewModel.recordedRun !== undefined) {
      this.tryCloseSummary();
      return true;
    }
    if (!this.permissionGranted) {
      this.navStack.pop();
      return true;
    }
    this.confirmExitActiveRun();
    return true;
  }

  private signalColor(level: GpsSignalLevel): string {
    switch (level) {
      case GpsSignalLevel.STRONG:
        return RUN_GREEN;
      case GpsSignalLevel.MEDIUM:
        return '#F59E0B';
      case GpsSignalLevel.WEAK:
        return '#EF4444';
      case GpsSignalLevel.SEARCHING:
      default:
        return '#94A3B8';
    }
  }

  private handleHoldTouch(event: TouchEvent): void {
    if (event.type === TouchType.Down) {
      if (this.holdTimer !== -1) {
        clearInterval(this.holdTimer);
      }
      this.holdHint = '';
      this.holdStartedAt = Date.now();
      this.holdProgress = 0;
      this.holdTimer = setInterval(() => {
        const ratio = Math.min(1, Math.max(0, (Date.now() - this.holdStartedAt) / 1200));
        this.holdProgress = ratio;
        if (ratio >= 1) {
          clearInterval(this.holdTimer);
          this.holdTimer = -1;
          this.finishActiveRun();
        }
      }, 20);
    } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      if (this.holdProgress < 1) {
        if (this.holdTimer !== -1) {
          clearInterval(this.holdTimer);
          this.holdTimer = -1;
        }
        this.holdProgress = 0;
        this.holdHint = '请长按 1.2 秒结束跑步';
      }
    }
  }

  @Builder
  MetricColumn(label: string, value: string, subValue: string = '') {
    Column({ space: 2 }) {
      Text(value)
        .maxFontSize(18)
        .minFontSize(12)
        .maxLines(1)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
      if (subValue.length > 0) {
        Text(subValue)
          .fontSize(11)
          .fontColor($r('app.color.brand_primary'))
      }
      Text(label)
        .fontSize(11)
        .fontColor($r('app.color.text_secondary'))
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  PermissionView() {
    Column() {
      Column({ space: 14 }) {
        Stack() {
          Row().width(64).height(64).borderRadius(32)
            .backgroundColor($r('app.color.brand_primary_container'))
          SymbolGlyph($r('sys.symbol.location_north_up_right_circle_fill'))
            .fontSize(32)
            .fontColor([$r('app.color.brand_primary')])
        }

        Text('开启定位，记录跑步轨迹')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
          .textAlign(TextAlign.Center)

        Text('仅在跟跑时使用前台定位，用于记录里程、配速与轨迹，退出后立即停止。')
          .fontSize(14)
          .lineHeight(21)
          .fontColor($r('app.color.text_secondary'))
          .textAlign(TextAlign.Center)

        Row({ space: 10 }) {
          Button('暂不使用')
            .layoutWeight(1)
            .height(44)
            .borderRadius(22)
            .backgroundColor($r('app.color.outline_variant'))
            .fontColor($r('app.color.text_primary'))
            .onClick(() => {
              this.navStack.pop();
            })

          Button(this.permissionDenied ? '前往设置' : '授权定位')
            .layoutWeight(1)
            .height(44)
            .borderRadius(22)
            .backgroundColor(RUN_BLUE)
            .fontColor('#FFFFFF')
            .onClick(() => {
              if (this.permissionDenied) {
                this.openAppSettings();
              } else {
                this.checkAndRequestPermission();
              }
            })
        }
        .width('100%')

        if (this.permissionDenied) {
          Button('已开启权限，重新检测')
            .backgroundColor(Color.Transparent)
            .fontColor($r('app.color.brand_primary'))
            .onClick(() => {
              this.checkAndRequestPermission();
            })
        }
      }
      .width('90%')
      .constraintSize({ maxWidth: 460 })
      .padding(24)
      .borderRadius(24)
      .backgroundColor($r('app.color.card_surface'))
      .alignItems(HorizontalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor($r('app.color.page_background'))
  }

  @Builder
  ActiveRunView() {
    Stack() {
      Column() {
        // 上半屏：实时地图轨迹画布 + 顶部悬浮条
        Stack({ alignContent: Alignment.Top }) {
          RoutePreviewCanvas({
            samples: this.snapshot.pathSamples,
            currentPoint: this.snapshot.currentPoint,
            followCurrent: this.followCurrent,
            canvasHeight: 0
          })

          Row({ space: 6 }) {
            Button() {
              SymbolGlyph($r('sys.symbol.chevron_left'))
                .fontSize(20)
                .fontColor([$r('app.color.text_primary')])
            }
            .type(ButtonType.Circle)
            .accessibilityText('返回')
            .width(44)
            .height(44)
            .backgroundColor(Color.Transparent)
            .attributeModifier(this.mapSurface)
            .onClick(() => {
              this.confirmExitActiveRun();
            })

            Row({ space: 6 }) {
              Row().width(8).height(8).borderRadius(4)
                .backgroundColor(this.signalColor(this.snapshot.signalLevel))
              Text(gpsSignalLabel(this.snapshot.signalLevel) +
                (this.snapshot.accuracyM !== undefined ? ` ±${Math.round(this.snapshot.accuracyM)}m` : ''))
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.text_primary'))
            }
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
            .padding({ left: 6, right: 6, top: 8, bottom: 8 })
            .borderRadius(20)
            .attributeModifier(this.mapSurface)

            Text(`≥ ${AppConfig.MIN_DISTANCE_KM.toFixed(2)}km`)
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.brand_primary'))
              .padding({ left: 10, right: 10, top: 7, bottom: 7 })
              .borderRadius(20)
              .attributeModifier(this.mapSurface)

            Button() {
              SymbolGlyph($r('sys.symbol.location_north_up_right_circle_fill'))
                .fontSize(18)
                .fontColor([this.followCurrent ? '#FFFFFF' : $r('app.color.text_primary')])
            }
            .type(ButtonType.Circle)
            .width(44)
            .height(44)
            .accessibilityText(this.followCurrent ? '停止跟随定位' : '跟随定位')
            .backgroundColor(this.followCurrent ? RUN_BLUE : $r('app.color.card_surface'))
            .animation({ duration: 180, curve: Curve.EaseOut })
            .onClick(() => {
              this.followCurrent = !this.followCurrent;
            })
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 12 })
        }
        .width('100%')
        .layoutWeight(1)

        // 下半屏：仿交我办体育跑步数据仪表盘
        Column({ space: 12 }) {
          Row({ space: 6 }) {
            Text((this.snapshot.distanceM / 1000.0).toFixed(2))
              .fontSize(48)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.text_primary'))
            Text('公里')
              .fontSize(16)
              .fontColor($r('app.color.text_secondary'))
              .margin({ bottom: 6 })
          }
          .alignItems(VerticalAlign.Bottom)

          Progress({
            value: Math.min(100, Math.round((this.snapshot.distanceM / 1000.0) / AppConfig.MIN_DISTANCE_KM * 100)),
            total: 100,
            type: ProgressType.Linear
          })
            .width('76%')
            .style({ strokeWidth: 6, enableSmoothEffect: true })
            .height(6)
            .color((this.snapshot.distanceM / 1000.0) >= AppConfig.MIN_DISTANCE_KM ? RUN_GREEN : $r('app.color.brand_primary'))

          Text((this.snapshot.distanceM / 1000.0) >= AppConfig.MIN_DISTANCE_KM
            ? `已达到 ${AppConfig.MIN_DISTANCE_KM.toFixed(2)} km 达标距离`
            : `距离 ${AppConfig.MIN_DISTANCE_KM.toFixed(2)} km 达标还差 ${Math.max(0, AppConfig.MIN_DISTANCE_KM - this.snapshot.distanceM / 1000.0).toFixed(2)} km`)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor((this.snapshot.distanceM / 1000.0) >= AppConfig.MIN_DISTANCE_KM
              ? $r('app.color.success_color') : $r('app.color.text_secondary'))

          Row() {
            this.MetricColumn(
              '实时配速',
              this.snapshot.currentPaceSecPerKm !== undefined
                ? formatPaceSec(this.snapshot.currentPaceSecPerKm) : '--\'--"'
            )
            this.MetricColumn('运动用时', formatElapsedClock(this.snapshot.activeElapsedMs))
            this.MetricColumn('步数 / 热量', `${this.snapshot.steps} 步`, `${this.snapshot.caloriesKcal} kcal`)
          }
          .width('100%')
          .padding({ top: 4 })

          if (this.holdHint.length > 0) {
            Text(this.holdHint)
              .fontSize(12)
              .fontColor($r('app.color.error_color'))
              .transition(reveal())
          }

          Row({ space: 36 }) {
            if (this.snapshot.stage === LiveRunStage.RUNNING) {
              Column({ space: 6 }) {
                Button() {
                  SymbolGlyph($r('sys.symbol.pause_fill'))
                    .fontSize(28)
                    .fontColor(['#FFFFFF'])
                }
                .type(ButtonType.Circle)
                .width(74)
                .height(74)
                .transition(reveal())
                .backgroundColor(RUN_BLUE)
                .accessibilityText('暂停跑步')
                .onClick(() => {
                  this.holdHint = '';
                  this.snapshot = this.recorder.pause();
                })
                Text('暂停')
                  .fontSize(13)
                  .fontColor($r('app.color.text_primary'))
              }
            } else if (this.snapshot.stage === LiveRunStage.PAUSED) {
              Column({ space: 6 }) {
                Button() {
                  SymbolGlyph($r('sys.symbol.play_fill'))
                    .fontSize(28)
                    .fontColor(['#FFFFFF'])
                }
                .type(ButtonType.Circle)
                .width(74)
                .height(74)
                .transition(reveal())
                .backgroundColor('#08775B')
                .accessibilityText('继续跑步')
                .onClick(() => {
                  this.holdHint = '';
                  this.snapshot = this.recorder.resume();
                })
                Text('继续')
                  .fontSize(13)
                  .fontColor($r('app.color.text_primary'))
              }

              Column({ space: 6 }) {
                Stack() {
                  Progress({
                    value: Math.round(this.holdProgress * 100),
                    total: 100,
                    type: ProgressType.Ring
                  })
                    .width(82)
                    .height(82)
                    .color(RUN_RED)
                    .style({ strokeWidth: 5 })

                  Stack() {
                    Row().width(22).height(22).borderRadius(4).backgroundColor('#FFFFFF')
                  }
                  .width(68)
                  .height(68)
                  .borderRadius(34)
                  .backgroundColor(RUN_RED)
                }
                .width(82)
                .height(82)
                .accessibilityText('长按结束跑步')
                .onTouch((event: TouchEvent) => {
                  this.handleHoldTouch(event);
                })

                Text('长按结束')
                  .fontSize(13)
                  .fontColor($r('app.color.text_primary'))
              }
            }
          }
          .padding({ top: 6 })
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 18, bottom: 24 })
        .borderRadius({ topLeft: 28, topRight: 28 })
        .backgroundColor($r('app.color.card_surface'))
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      .height('100%')

      // 3-2-1 倒计时遮罩
      if (this.snapshot.stage === LiveRunStage.COUNTDOWN) {
        Column({ space: 18 }) {
          Text('交我办 · 校园自由跑')
            .fontSize(18)
            .fontWeight(FontWeight.Medium)
            .fontColor('#D9FFFFFF')
          Stack() {
            ForEach([this.countdown], (tick: number) => {
              Text(tick.toString())
                .fontSize(104)
                .fontWeight(FontWeight.Bold)
                .fontColor('#FFFFFF')
                .transition(TransitionEffect.asymmetric(
                  TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.78, y: 0.78 }))
                    .animation({ duration: 220, curve: Curve.EaseOut }),
                  TransitionEffect.OPACITY.animation({ duration: 90 })
                ))
            }, (tick: number) => tick.toString())
          }
          Text(`正在同步卫星定位 · ${gpsSignalLabel(this.snapshot.signalLevel)}`)
            .fontSize(14)
            .fontColor('#CCFFFFFF')

          Row({ space: 14 }) {
            Button('取消')
              .height(42)
              .padding({ left: 22, right: 22 })
              .borderRadius(21)
              .backgroundColor('#33FFFFFF')
              .fontColor('#FFFFFF')
              .onClick(() => {
                this.navStack.pop();
              })

            Button('立即开始')
              .height(42)
              .padding({ left: 22, right: 22 })
              .borderRadius(21)
              .backgroundColor('#FFFFFF')
              .fontColor(RUN_BLUE)
              .onClick(() => {
                this.beginRunning();
              })
          }
          .margin({ top: 12 })
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .linearGradient({
          direction: GradientDirection.Bottom,
          colors: [[RUN_DARK, 0.0], [RUN_BLUE, 1.0]]
        })
        .transition(TransitionEffect.OPACITY.animation({ duration: 180 }))
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_background'))
  }

  @Builder
  SummaryView(summary: RecordedRunSummary) {
    Scroll() {
      Column({ space: 14 }) {
        // 顶栏
        Row({ space: 8 }) {
          Button() {
            SymbolGlyph($r('sys.symbol.chevron_left'))
              .fontSize(22)
              .fontColor([$r('app.color.text_primary')])
          }
          .type(ButtonType.Circle)
          .width(40)
          .height(40)
          .backgroundColor(Color.Transparent)
          .onClick(() => {
            this.tryCloseSummary();
          })

          Text('跑步结算')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        // 轨迹全览卡片
        Column({ space: 12 }) {
          RoutePreviewCanvas({
            samples: summary.toTrackSamples(),
            canvasHeight: 210
          })

          Row() {
            Text(`${(summary.distanceM / 1000.0).toFixed(2)} km`)
              .fontSize(26)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.text_primary'))
            Blank()
            Text(`${summary.points.length} 个 GPS 点`)
              .fontSize(12)
              .fontColor($r('app.color.text_secondary'))
          }
          .width('100%')
          .alignItems(VerticalAlign.Bottom)

          Row() {
            this.MetricColumn('用时', formatElapsedClock(summary.durationSec * 1000))
            this.MetricColumn(
              '平均配速',
              summary.avgPaceSecPerKm > 0 ? formatPaceSec(summary.avgPaceSecPerKm) : '--\'--"'
            )
            this.MetricColumn('步数', `${summary.steps}`)
            this.MetricColumn('热量', `${summary.caloriesKcal} kcal`)
          }
          .width('100%')
        }
        .width('100%')
        .padding(14)
        .borderRadius(20)
        .backgroundColor($r('app.color.card_surface'))
        .border({ width: 1, color: $r('app.color.outline_variant') })

        // 规则达标提示
        Column({ space: 4 }) {
          Text(summary.isRuleCompliant
            ? '符合学校校园跑规则，可上传本次记录'
            : '未完全满足学校规则（仍可自行决定是否上传）')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .width('100%')

          ForEach(summary.ruleIssues, (issue: string) => {
            Text(`• ${issue}`)
              .fontSize(12)
              .fontColor($r('app.color.text_secondary'))
              .width('100%')
          }, (issue: string) => issue)
        }
        .width('100%')
        .padding(14)
        .borderRadius(16)
        .backgroundColor(summary.isRuleCompliant ? $r('app.color.success_container') : $r('app.color.warning_container'))

        // 选项 1：保存固定路线
        Column({ space: 10 }) {
          Row() {
            Column({ space: 2 }) {
              Text('保存这次的路线为固定路线')
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.text_primary'))
              Text('转换为 BD09 坐标存入「跑步路线」，后续可直接复用')
                .fontSize(12)
                .fontColor($r('app.color.text_secondary'))
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Toggle({ type: ToggleType.Switch, isOn: this.wantSaveRoute })
              .selectedColor($r('app.color.brand_primary'))
              .enabled(this.viewModel.recordedSavedRouteName === undefined && summary.canSaveRoute)
              .onChange((isOn: boolean) => {
                this.wantSaveRoute = isOn;
              })
          }
          .width('100%')

          if (this.viewModel.recordedSavedRouteName !== undefined) {
            Text(`已保存为固定路线「${this.viewModel.recordedSavedRouteName}」`)
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.success_color'))
              .width('100%')
          } else if (!summary.canSaveRoute) {
            Text('有效轨迹点不足 2 个，无法保存为固定路线')
              .fontSize(12)
              .fontColor($r('app.color.text_secondary'))
              .width('100%')
          } else if (this.wantSaveRoute) {
            TextInput({ text: this.routeNameInput, placeholder: '固定路线名称' })
              .height(44)
              .borderRadius(12)
              .onChange((val: string) => {
                this.routeNameInput = val;
              })
            Button('保存为固定路线')
              .width('100%')
              .height(44)
              .borderRadius(14)
              .backgroundColor($r('app.color.brand_primary_container'))
              .fontColor($r('app.color.brand_on_primary_container'))
              .onClick(() => {
                this.viewModel.saveRecordedRoute(this.routeNameInput);
              })
          }
        }
        .width('100%')
        .padding(16)
        .borderRadius(20)
        .backgroundColor($r('app.color.card_surface'))
        .border({ width: 1, color: $r('app.color.outline_variant') })

        // 选项 2：上传跑步记录
        Column({ space: 10 }) {
          Text('上传这次跑步记录')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .width('100%')
          Text('使用本次实际采集的定位轨迹（GCJ02）上传至校园跑平台')
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')

          if (this.viewModel.recordedUploaded) {
            Text('本次跑步记录已上传成功')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.success_color'))
              .width('100%')
          } else if (!this.viewModel.loginState) {
            Button('登录 jAccount 并上传')
              .width('100%')
              .height(46)
              .borderRadius(14)
              .backgroundColor($r('app.color.brand_primary'))
              .fontColor($r('app.color.text_on_brand'))
              .enabled(summary.canUpload)
              .onClick(() => {
                this.navStack.pushPathByName('Login', null);
              })
          } else {
            Button(this.viewModel.recordedUploading ? '正在上传...' : '确认上传本次跑步记录')
              .width('100%')
              .height(46)
              .borderRadius(14)
              .backgroundColor($r('app.color.brand_primary'))
              .fontColor($r('app.color.text_on_brand'))
              .enabled(summary.canUpload && !this.viewModel.recordedUploading)
              .onClick(() => {
                if (summary.isRuleCompliant) {
                  this.viewModel.uploadRecordedRun();
                } else {
                  AlertDialog.show({
                    title: '确认仍要上传？',
                    message: summary.ruleIssues.join('\n') + '\n\n确定仍要将本次记录上传吗？',
                    autoCancel: true,
                    alignment: DialogAlignment.Center,
                    primaryButton: {
                      value: '取消',
                      action: () => {
                      }
                    },
                    secondaryButton: {
                      value: '仍要上传',
                      action: () => {
                        this.viewModel.uploadRecordedRun();
                      }
                    }
                  });
                }
              })
          }
        }
        .width('100%')
        .padding(16)
        .borderRadius(20)
        .backgroundColor($r('app.color.card_surface'))
        .border({ width: 1, color: $r('app.color.outline_variant') })

        Button(this.viewModel.recordedUploaded || this.viewModel.recordedSavedRouteName !== undefined
          ? '完成并返回工作台' : '不上传/不保存，直接返回')
          .width('100%')
          .height(46)
          .borderRadius(14)
          .backgroundColor($r('app.color.outline_variant'))
          .fontColor($r('app.color.text_primary'))
          .onClick(() => {
            this.tryCloseSummary();
          })
      }
      .width('100%')
      .constraintSize({ maxWidth: 720 })
      .padding(16)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_background'))
  }

  build() {
    NavDestination() {
      if (this.viewModel.recordedRun !== undefined) {
        this.SummaryView(this.viewModel.recordedRun)
      } else if (!this.permissionGranted) {
        this.PermissionView()
      } else {
        this.ActiveRunView()
      }
    }
    .expandSafeArea([], [])
    .hideTitleBar(true)
    .onBackPressed(() => this.handleBackPress())
  }
}
