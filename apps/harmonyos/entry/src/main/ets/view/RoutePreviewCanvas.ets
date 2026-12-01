/**
 * 路线预览画布
 * 迁移自 Android: com.sjtu.runner.ui.components.RoutePreviewCanvas
 *
 * 使用 ArkWeb 加载 rawfile/route_preview.html（Leaflet + OpenStreetMap），
 * 将 GCJ02 采样点在页面内转为 WGS84 展示；离线或底图不可用时页面内自动回退轮廓绘制。
 */
import { webview } from '@kit.ArkWeb';
import { TrackSample } from '../viewmodel/TaskModels';

@Component
export struct RoutePreviewCanvas {
  /** 预览采样点（少于 2 个点且无实时定位时显示占位文案） */
  @Prop @Watch('onDataChanged') samples: TrackSample[] = [];
  /** 跳段数量（保留属性兼容调用方，页面内按采样点实时计算） */
  @Prop @Watch('onDataChanged') jumpCount: number = 0;
  /** 画布高度（vp；传 <=0 时自动填满父容器） */
  @Prop canvasHeight: number = 150;
  /** 实时跑步当前定位点（GCJ02） */
  @Prop @Watch('onDataChanged') currentPoint: TrackSample | undefined = undefined;
  /** 实时跑步是否自动跟随当前位置居中 */
  @Prop @Watch('onDataChanged') followCurrent: boolean = false;

  private controller: webview.WebviewController = new webview.WebviewController();
  private pageReady: boolean = false;

  onDataChanged(): void {
    this.pushRouteData();
  }

  private buildSamplesJson(): string {
    const items: string[] = [];
    for (let i = 0; i < this.samples.length; i++) {
      const sample: TrackSample = this.samples[i];
      if (!Number.isFinite(sample.longitude) || !Number.isFinite(sample.latitude)) {
        continue;
      }
      items.push(`{"lon":${sample.longitude},"lat":${sample.latitude}}`);
    }
    return `[${items.join(',')}]`;
  }

  private buildCurrentPointJson(): string {
    const pt = this.currentPoint;
    if (pt === undefined || !Number.isFinite(pt.longitude) || !Number.isFinite(pt.latitude)) {
      return 'null';
    }
    return `{"lon":${pt.longitude},"lat":${pt.latitude}}`;
  }

  private pushRouteData(): void {
    if (!this.pageReady || (this.samples.length < 2 && this.currentPoint === undefined)) {
      return;
    }
    try {
      const samplesJson = this.buildSamplesJson();
      if (this.currentPoint !== undefined) {
        this.controller.runJavaScript(
          `window.setLiveRunData(${samplesJson}, ${this.buildCurrentPointJson()}, ${this.followCurrent})`
        );
      } else {
        this.controller.runJavaScript(`window.setRouteData(${samplesJson})`);
      }
    } catch (e) {
      // Web 尚未就绪或已销毁时忽略
    }
  }

  build() {
    Column() {
      if (this.samples.length < 2 && this.currentPoint === undefined) {
        Text('暂无可预览路线')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_secondary'))
      } else {
        Web({ src: $rawfile('route_preview.html'), controller: this.controller })
          .javaScriptAccess(true)
          .domStorageAccess(true)
          .zoomAccess(true)
          .width('100%')
          .height('100%')
          .onPageEnd(() => {
            this.pageReady = true;
            this.pushRouteData();
          })
          .onDisAppear(() => {
            this.pageReady = false;
          })
      }
    }
    .width('100%')
    .height(this.canvasHeight > 0 ? this.canvasHeight : '100%')
    .borderRadius(this.canvasHeight > 0 ? 14 : 0)
    .backgroundColor($r('app.color.card_surface'))
    .border(this.canvasHeight > 0 ? { width: 1, color: $r('app.color.outline_variant') } : { width: 0 })
    .clip(true)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }
}
