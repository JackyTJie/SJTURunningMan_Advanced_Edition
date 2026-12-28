/**
 * 学期日历页（二级页，挂载于 Index 的 Navigation 导航栈）
 * 迁移自 Android: com.sjtu.runner.ui.MainScreen 的 tab 2（SemesterCalendar + SkipExisting + LogCard）
 *
 * 鸿蒙端把「运行日志」留在主页面上（与任务同屏更好用），本页承载学期日历与「跳过已有记录的日期」开关；
 * 「本学期进度」卡片在主页状态卡下方。数据都来自 MainViewModel.refreshSemesterStats()。
 */
import { SemesterCalendarCard } from '../view/SemesterViews';
import { MainViewModel } from '../viewmodel/MainViewModel';

@Component
export struct SemesterPage {
  private viewModel: MainViewModel = MainViewModel.getInstance();
  @State private skipExisting: boolean = true;

  aboutToAppear(): void {
    this.skipExisting = this.viewModel.skipExisting;
    // 每次进页面刷新一次：日历是只读展示，登录后应尽量看到最新打卡状态
    this.viewModel.refreshLoginState();
    if (this.viewModel.loginState) {
      this.viewModel.refreshSemesterStats();
    }
  }

  build() {
    NavDestination() {
      Scroll() {
        Column({ space: 14 }) {
          SemesterCalendarCard({
            loggedIn: this.viewModel.loginState,
            weeks: this.viewModel.semesterWeeks
          })

          Row({ space: 8 }) {
            Checkbox()
              .accessibilityText('跳过已有记录的日期')
              .select(this.skipExisting)
              .selectedColor($r('app.color.brand_primary'))
              .enabled(!this.viewModel.running)
              .onChange((value: boolean): void => {
                this.skipExisting = value;
                this.viewModel.setSkipExisting(value);
              })
            Column({ space: 2 }) {
              Text('跳过已有记录的日期')
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.text_primary'))
              Text('已有记录的那几天挪到更早日期，默认开启。')
                .fontSize(12)
                .fontColor($r('app.color.text_secondary'))
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .padding({ left: 10, right: 14, top: 10, bottom: 10 })
          .borderRadius(16)
          .backgroundColor($r('app.color.card_surface'))
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .constraintSize({ maxWidth: 720 })
        .padding({ left: 16, right: 16, top: 16, bottom: 32 })
      }
      .scrollable(ScrollDirection.Vertical)
      .scrollBar(BarState.Auto)
      .width('100%')
      .height('100%')
      .align(Alignment.Top)
    }
    .expandSafeArea([], [])
    .title('学期日历')
    .backgroundColor($r('app.color.page_background'))
  }
}
