/**
 * 任务状态卡
 * 迁移自 Android: com.sjtu.runner.ui.components.StatusCard
 *
 * ArkUI 差异说明：
 * 1. Android 用 rotate 动画画进度圈，这里用系统 LoadingProgress（原生等价物）；
 * 2. 进度比例在本组件内按 current/total 计算，不依赖 TaskProgress 上的访问器
 *    （属性深拷贝不会带上原型上的 getter）；
 */
import { TaskProgress, TaskStatus, taskStatusLabel } from '../viewmodel/TaskModels';

/** 状态卡底部统计项（等价 Android StatItem） */
export class StatItem {
  label: string;
  value: string;

  constructor(label: string, value: string) {
    this.label = label;
    this.value = value;
  }
}

@Component
export struct StatusCard {
  /** 任务进度（当前/总数/阶段） */
  @Prop progress: TaskProgress = new TaskProgress(0, 0, TaskStatus.IDLE);
  /** 主标题，如「1 次 · 3.0 km」 */
  @Prop headline: string = '';
  /** 底部统计项 */
  @Prop stats: StatItem[] = [];

  /** 完成比例（0-1），total<=0 时为 0 */
  private fraction(): number {
    if (this.progress.total <= 0) {
      return 0;
    }
    const value: number = this.progress.current / this.progress.total;
    if (value < 0) {
      return 0;
    }
    if (value > 1) {
      return 1;
    }
    return value;
  }

  /** 是否处于运行中的阶段（等价 Android 旋转圈显示条件） */
  private isBusy(): boolean {
    return this.progress.status !== TaskStatus.IDLE && this.progress.status !== TaskStatus.FINISHED;
  }

  build() {
    Column() {
      Row({ space: 12 }) {
        if (this.isBusy()) {
          Row() {
            LoadingProgress()
              .width(20)
              .height(20)
              .color($r('app.color.brand_primary'))
          }
          .width(28)
          .height(28)
          .borderRadius(14)
          .backgroundColor($r('app.color.brand_primary_container'))
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
        }

        Column({ space: 2 }) {
          Text(this.headline)
            .fontSize(26)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text(taskStatusLabel(this.progress.status))
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.progress.total > 0) {
          Text(`${this.progress.current}/${this.progress.total}`)
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.brand_primary'))
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.progress.total > 0) {
        Progress({ value: this.fraction() * 100, total: 100, type: ProgressType.Linear })
          .width('100%')
          .height(8)
          .style({ strokeWidth: 6, enableSmoothEffect: true })
          .color($r('app.color.brand_primary'))
          .backgroundColor($r('app.color.outline_variant'))
          .margin({ top: 12 })
      }

      Row({ space: 8 }) {
        ForEach(this.stats, (item: StatItem, index: number) => {
          Column({ space: 4 }) {
            Text(item.label)
              .fontSize(12)
              .fontColor($r('app.color.text_secondary'))
            Text(item.value)
              .maxFontSize(16)
              .minFontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(index === 2 ? 5 : (index === 1 ? 3 : 2))
        }, (item: StatItem) => item.label + item.value)
      }
      .width('100%')
      .margin({ top: 18 })
    }
    .width('100%')
    .padding(18)
    .borderRadius(20)
    .linearGradient({
      angle: 130,
      colors: [[$r('app.color.brand_primary_container'), 0], [$r('app.color.card_surface'), 1]]
    })
    .alignItems(HorizontalAlign.Start)
  }
}
