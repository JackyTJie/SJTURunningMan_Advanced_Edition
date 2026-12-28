/**
 * 学期相关卡片：「本学期进度」与「学期日历」
 * 迁移自 Android: com.sjtu.runner.ui.components.SemesterCard / SemesterCalendar
 *
 * 两处都与安卓版一致地保持只读：数据由 MainViewModel.refreshSemesterStats() 拉取，
 * 本文件只负责渲染，未登录时进度显示 `--`、日历显示占位月份。
 */
import { CalendarDay, CalendarWeek, DayState } from '../service/SemesterStats';

/** 周一为起点的星期表头 */
const WEEK_LABELS: string[] = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

/** 「本学期进度」卡片：达标公里与完成率两个只读指标 */
@Component
export struct SemesterProgressCard {
  /** 是否已登录（决定副标题文案） */
  @Prop loggedIn: boolean = false;
  /** 达标公里文本，如 `12.34 km`；缺失时 `--` */
  @Prop kmText: string = '--';
  /** 完成率文本，如 `45.6%`；缺失时 `--` */
  @Prop percentText: string = '--';

  private percent(): number {
    const value = Number.parseFloat(this.percentText);
    return Number.isFinite(value) ? Math.max(0, Math.min(value, 100)) : 0;
  }

  @Builder
  Metric(label: string, value: string) {
    Column({ space: 2 }) {
      Text(label)
        .fontSize(11)
        .fontColor($r('app.color.text_secondary'))
      Text(value)
        .maxFontSize(22)
        .minFontSize(14)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.brand_primary'))
        .maxLines(1)
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 10 }) {
        SymbolGlyph($r('sys.symbol.figure_run'))
          .fontSize(18)
          .fontColor([$r('app.color.brand_primary')])
        Text('本学期进度')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
        Text(this.loggedIn ? '自动同步' : '登录后自动同步')
          .fontSize(12)
          .fontColor($r('app.color.text_secondary'))
          .layoutWeight(1)
          .textAlign(TextAlign.End)
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(14)
          .fontColor([$r('app.color.text_secondary')])
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: 14 }) {
        this.Metric('达标公里', this.kmText)
        this.Metric('完成率', this.percentText)
        if (this.percentText !== '--') {
          Progress({ value: this.percent(), total: 100, type: ProgressType.Ring })
            .width(44)
            .height(44)
            .color($r('app.color.brand_primary'))
            .backgroundColor($r('app.color.brand_primary_container'))
            .style({ strokeWidth: 5, enableSmoothEffect: true })
            .accessibilityLevel('no')
        }
      }
      .width('100%')
    }
    .width('100%')
    .padding(16)
    .borderRadius(20)
    .backgroundColor($r('app.color.card_surface'))
    .alignItems(HorizontalAlign.Start)
  }
}

/**
 * 「学期日历」卡片：周一起始，逐月展开本学期每一天。
 * 实心绿 = 计入成绩，描边 = 有记录但未计入，灰 = 未跑，空白格 = 补齐或不在学期内。
 */
@Component
export struct SemesterCalendarCard {
  /** 是否已登录（决定副标题与空态文案） */
  @Prop loggedIn: boolean = false;
  /** 按周展开的日历行（每行 7 格） */
  @Prop weeks: CalendarWeek[] = [];

  private dayLabel(state: DayState): string {
    return state === DayState.VALID ? '已计入' : (state === DayState.INVALID ? '未计入' : '未跑');
  }

  @Builder
  Legend(state: DayState) {
    Row({ space: 5 }) {
      Row()
        .width(12)
        .height(12)
        .borderRadius(6)
        .backgroundColor(this.cellBackground(state))
        .border({ width: state === DayState.INVALID ? 1 : 0, color: $r('app.color.brand_primary') })
      Text(this.dayLabel(state))
        .fontSize(12)
        .fontColor($r('app.color.text_secondary'))
    }
  }

  @Builder
  DayCell(day: CalendarDay) {
    Column() {
      if (day.day > 0) {
        Text(`${day.day}`)
          .fontSize(13)
          .accessibilityText(day.day + '日，' + this.dayLabel(day.state))
          .fontWeight(day.state === DayState.VALID ? FontWeight.Medium : FontWeight.Normal)
          .fontColor($r('app.color.calendar_ink'))
          .textAlign(TextAlign.Center)
          .width(28)
          .height(28)
          .borderRadius(14)
          .backgroundColor(this.cellBackground(day.state))
          .border({
            width: day.state === DayState.INVALID ? 1 : 0,
            color: $r('app.color.brand_primary')
          })
      }
    }
    .layoutWeight(1)
    .height(32)
    .justifyContent(FlexAlign.Center)
  }

  private cellBackground(state: DayState): ResourceColor {
    if (state === DayState.VALID) {
      return $r('app.color.run_valid');
    }
    if (state === DayState.INVALID) {
      return $r('app.color.run_invalid');
    }
    return $r('app.color.calendar_empty');
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 10 }) {
        SymbolGlyph($r('sys.symbol.calendar'))
          .fontSize(18)
          .fontColor([$r('app.color.brand_primary')])
        Text('打卡记录')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
        if (!this.loggedIn) {
          Text('登录后同步本学期数据')
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
            .layoutWeight(1)
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Divider()
        .color($r('app.color.outline_variant'))
        .margin({ top: 2, bottom: 2 })

      if (this.loggedIn) {
        Row({ space: 16 }) {
          this.Legend(DayState.VALID)
          this.Legend(DayState.INVALID)
          this.Legend(DayState.NONE)
        }
        .width('100%')
      }

      // 星期表头
      Row() {
        ForEach(WEEK_LABELS, (label: string) => {
          Text(label)
            .fontSize(11)
            .fontColor($r('app.color.text_secondary'))
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
        }, (label: string) => label)
      }
      .width('100%')

      Column({ space: 2 }) {
        ForEach(this.weeks, (week: CalendarWeek, index: number) => {
          Column({ space: 2 }) {
            if (week.title.length > 0) {
              Text(week.title)
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.text_primary'))
                .width('100%')
                .padding({ top: 12, bottom: 6 })
            }
            Row() {
              ForEach(week.days, (day: CalendarDay) => {
                this.DayCell(day)
              }, (day: CalendarDay, i: number) => `${i}-${day.day}-${day.state}`)
            }
            .width('100%')
          }
          .width('100%')
        }, (week: CalendarWeek, index: number) => `${index}-${week.title}-${week.days.map((day: CalendarDay) => day.day * 10 + day.state).join(',')}`)
      }
      .width('100%')

      if (this.loggedIn && this.weeks.length === 0) {
        Text('服务器未返回本学期起止日期。')
          .fontSize(12)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
      }
    }
    .width('100%')
    .padding(16)
    .borderRadius(20)
    .backgroundColor($r('app.color.card_surface'))
    .alignItems(HorizontalAlign.Start)
  }
}
