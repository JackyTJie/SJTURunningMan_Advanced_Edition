//
//  GoRunView.swift
//  SJTURunningMan
//
//  仿照交我办「去跑步」功能：按需申请前台定位、3-2-1 倒计时、实时地图与运动面板、
//  暂停/继续/长按结束，以及跑后结算页（自主选择是否上传本次记录与保存为固定路线）。
//

import CoreLocation
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

private let runGreen = Color(rgb: 0x10B981)
private let runBlue = Color(rgb: 0x0B6BA5)
private let runDark = Color(rgb: 0x0A2239)
private let runRed = Color(rgb: 0xBA1A1A)

private func formatElapsedClock(_ ms: Int64) -> String {
    let totalSec = max(0, Int(ms / 1000))
    let h = totalSec / 3600
    let m = (totalSec % 3600) / 60
    let s = totalSec % 60
    if h > 0 {
        return String(format: "%02d:%02d:%02d", h, m, s)
    }
    return String(format: "%02d:%02d", m, s)
}

@MainActor
@Observable
private final class LiveLocationBridge: NSObject, CLLocationManagerDelegate {
    var authorizationStatus: CLAuthorizationStatus
    var onLocationUpdate: ((Double, Double, Double?, Int64) -> Void)?

    private let manager = CLLocationManager()

    var isAuthorized: Bool {
        #if os(iOS) || os(visionOS)
        authorizationStatus == .authorizedWhenInUse || authorizationStatus == .authorizedAlways
        #else
        authorizationStatus == .authorized || authorizationStatus == .authorizedAlways
        #endif
    }

    var isDenied: Bool {
        authorizationStatus == .denied || authorizationStatus == .restricted
    }

    override init() {
        self.authorizationStatus = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = 1
        manager.activityType = .fitness
    }

    func requestWhenInUseAndStart() {
        authorizationStatus = manager.authorizationStatus
        if authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else if isAuthorized {
            manager.startUpdatingLocation()
        }
    }

    func stop() {
        manager.stopUpdatingLocation()
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorizationStatus = status
            if self.isAuthorized {
                manager.startUpdatingLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        let lon = loc.coordinate.longitude
        let lat = loc.coordinate.latitude
        let acc = loc.horizontalAccuracy >= 0 ? loc.horizontalAccuracy : nil
        let ts = Int64(loc.timestamp.timeIntervalSince1970 * 1000)
        Task { @MainActor in
            self.onLocationUpdate?(lon, lat, acc, ts)
        }
    }
}

struct GoRunView: View {
    @Bindable var viewModel: MainViewModel
    @State private var showLogin = false

    var body: some View {
        ZStack {
            if let summary = viewModel.recordedRun {
                GoRunSummaryScreen(
                    summary: summary,
                    loggedIn: viewModel.loggedIn,
                    uploading: viewModel.recordedUploading,
                    uploaded: viewModel.recordedUploaded,
                    savedRouteName: viewModel.recordedSavedRouteName,
                    onSaveRoute: { viewModel.saveRecordedRoute(name: $0) },
                    onUploadRun: { viewModel.uploadRecordedRun() },
                    onRequestLogin: { showLogin = true },
                    onExit: { viewModel.closeGoRun() }
                )
            } else {
                GoRunLiveCoordinator(
                    onFinishRun: { viewModel.setRecordedRun($0) },
                    onCancelRun: { viewModel.closeGoRun() }
                )
            }
        }
        .sheet(isPresented: $showLogin) {
            LoginView {
                showLogin = false
                viewModel.onLoginSucceeded()
            }
        }
    }
}

private struct GoRunLiveCoordinator: View {
    let onFinishRun: (RecordedRunSummary) -> Void
    let onCancelRun: () -> Void

    @State private var locationBridge = LiveLocationBridge()
    @State private var recorder = LiveRunRecorder()
    @State private var snapshot = LiveRunSnapshot()
    @State private var countdown = 3
    @State private var followCurrent = true
    @State private var showExitConfirm = false
    @State private var holdHint: String?

    var body: some View {
        Group {
            if !locationBridge.isAuthorized {
                permissionView
            } else {
                activeRunView
            }
        }
        .onAppear {
            locationBridge.onLocationUpdate = { lon, lat, acc, ts in
                snapshot = recorder.onLocation(lonWgs84: lon, latWgs84: lat, accuracyM: acc, timestampMs: ts)
            }
            locationBridge.requestWhenInUseAndStart()
            setIdleTimerDisabled(true)
        }
        .onDisappear {
            locationBridge.stop()
            setIdleTimerDisabled(false)
        }
    }

    private func setIdleTimerDisabled(_ disabled: Bool) {
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = disabled
        #endif
    }

    private var permissionView: some View {
        ZStack {
            AppTheme.background.ignoresSafeArea()
            SectionCard(elevated: true) {
                VStack(spacing: 16) {
                    ZStack {
                        Circle()
                            .fill(runBlue.opacity(0.14))
                            .frame(width: 68, height: 68)
                        Image(systemName: "location.fill")
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(runBlue)
                    }
                    Text("需要定位权限才能开始去跑步")
                        .font(.headline)
                        .foregroundStyle(AppTheme.onSurface)
                    Text("遵循最小权限原则，应用仅在你主动使用「去跑步」功能时申请前台定位，用于实时记录里程、配速并绘制运动轨迹，不会在后台收集位置。")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.onSurfaceVariant)
                        .multilineTextAlignment(.center)
                    HStack(spacing: 10) {
                        Button("暂不使用", action: onCancelRun)
                            .buttonStyle(.glass)
                            .frame(maxWidth: .infinity)
                        if locationBridge.isDenied {
                            Button("前往设置") {
                                #if os(iOS)
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                                #endif
                            }
                            .buttonStyle(.glassProminent)
                            .frame(maxWidth: .infinity)
                        } else {
                            Button("授权定位") {
                                locationBridge.requestWhenInUseAndStart()
                            }
                            .buttonStyle(.glassProminent)
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .padding(24)
        }
    }

    private var activeRunView: some View {
        ZStack {
            VStack(spacing: 0) {
                ZStack(alignment: .top) {
                    RoutePreviewCanvas(
                        samples: snapshot.pathSamples,
                        currentPoint: snapshot.currentPoint,
                        followCurrent: followCurrent
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    HStack(spacing: 8) {
                        Button {
                            showExitConfirm = true
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(AppTheme.onSurface)
                                .frame(width: 38, height: 38)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                        .buttonStyle(.plain)

                        gpsStatusPill

                        Spacer(minLength: 0)

                        Text(String(format: "校园跑 ≥%.2fkm", AppConfig.minDistanceKm))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.primary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(.ultraThinMaterial, in: Capsule())

                        Button {
                            followCurrent.toggle()
                        } label: {
                            Image(systemName: "location.fill")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(followCurrent ? .white : AppTheme.onSurface)
                                .frame(width: 38, height: 38)
                                .background(followCurrent ? AnyShapeStyle(runBlue) : AnyShapeStyle(.ultraThinMaterial), in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 10)
                }

                sportDashboard
            }
            .background(AppTheme.background)

            if snapshot.stage == .countdown {
                countdownOverlay
            }
        }
        .task(id: snapshot.stage) {
            if snapshot.stage == .countdown {
                for tick in stride(from: 3, through: 1, by: -1) {
                    countdown = tick
                    try? await Task.sleep(for: .seconds(1))
                    if Task.isCancelled || snapshot.stage != .countdown { return }
                }
                snapshot = recorder.beginRunning()
            } else if snapshot.stage == .running {
                while !Task.isCancelled && snapshot.stage == .running {
                    try? await Task.sleep(for: .seconds(1))
                    if !Task.isCancelled && snapshot.stage == .running {
                        snapshot = recorder.snapshot()
                    }
                }
            }
        }
        .alert("结束或放弃本次跑步？", isPresented: $showExitConfirm) {
            Button("结束并结算") {
                onFinishRun(recorder.finish())
            }
            Button("放弃返回", role: .destructive) {
                onCancelRun()
            }
            Button("继续跑", role: .cancel) {}
        } message: {
            Text("可以直接进入结算页选择是否上传或保存路线，也可以直接放弃本次记录。")
        }
    }

    private var gpsStatusPill: some View {
        let dotColor: Color = switch snapshot.signalLevel {
        case .strong: runGreen
        case .medium: AppTheme.warning
        case .weak: runRed
        case .searching: AppTheme.onSurfaceVariant
        }
        let accText = snapshot.accuracyM.map { " ±\(Int($0))m" } ?? ""
        return HStack(spacing: 6) {
            Circle().fill(dotColor).frame(width: 8, height: 8)
            Text("\(snapshot.signalLevel.label)\(accText)")
                .font(.caption.weight(.medium))
                .foregroundStyle(AppTheme.onSurface)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(.ultraThinMaterial, in: Capsule())
    }

    private var sportDashboard: some View {
        let km = snapshot.distanceM / 1000.0
        let ratio = min(max(km / AppConfig.minDistanceKm, 0), 1)
        let goalReached = km >= AppConfig.minDistanceKm

        return VStack(spacing: 14) {
            HStack(alignment: .lastTextBaseline, spacing: 6) {
                Text(String(format: "%.2f", km))
                    .font(.system(size: 52, weight: .bold, design: .monospaced))
                    .foregroundStyle(AppTheme.onSurface)
                Text("公里")
                    .font(.headline)
                    .foregroundStyle(AppTheme.onSurfaceVariant)
            }

            VStack(spacing: 6) {
                ProgressView(value: ratio)
                    .tint(goalReached ? runGreen : AppTheme.primary)
                    .frame(maxWidth: 260)
                Text(goalReached
                     ? String(format: "已达到 %.2f km 达标距离", AppConfig.minDistanceKm)
                     : String(format: "距离 %.2f km 达标还差 %.2f km", AppConfig.minDistanceKm, max(0, AppConfig.minDistanceKm - km)))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(goalReached ? runGreen : AppTheme.onSurfaceVariant)
            }

            HStack {
                SportMetricView(
                    label: "实时配速",
                    value: snapshot.currentPaceSecPerKm.map { formatPaceSec($0) } ?? "--'--\""
                )
                SportMetricView(
                    label: "运动用时",
                    value: formatElapsedClock(snapshot.activeElapsedMs)
                )
                SportMetricView(
                    label: "步数 / 热量",
                    value: "\(snapshot.steps) 步",
                    subValue: "\(snapshot.caloriesKcal) kcal"
                )
            }
            .padding(.top, 4)

            if let holdHint {
                Text(holdHint)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(runRed)
            }

            HStack(spacing: 36) {
                if snapshot.stage == .running {
                    circleButton(label: "暂停", systemImage: "pause.fill", color: runBlue) {
                        holdHint = nil
                        snapshot = recorder.pause()
                    }
                } else if snapshot.stage == .paused {
                    circleButton(label: "继续", systemImage: "play.fill", color: runGreen) {
                        holdHint = nil
                        snapshot = recorder.resume()
                    }
                    HoldToFinishCircle(
                        onShortPress: { holdHint = "请长按 1.2 秒结束跑步" },
                        onFinished: {
                            holdHint = nil
                            onFinishRun(recorder.finish())
                        }
                    )
                }
            }
            .padding(.top, 6)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity)
        .background(AppTheme.card, in: UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28))
        .shadow(color: .black.opacity(0.1), radius: 12, y: -3)
    }

    private func circleButton(label: String, systemImage: String, color: Color, action: @escaping () -> Void) -> some View {
        VStack(spacing: 6) {
            Button(action: action) {
                Image(systemName: systemImage)
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 74, height: 74)
                    .background(color, in: Circle())
                    .shadow(color: color.opacity(0.35), radius: 8, y: 4)
            }
            .buttonStyle(.plain)
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(AppTheme.onSurface)
        }
    }

    private var countdownOverlay: some View {
        ZStack {
            LinearGradient(colors: [runDark, runBlue], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 18) {
                Text("交我办 · 校园自由跑")
                    .font(.headline)
                    .foregroundStyle(.white.opacity(0.85))
                Text("\(countdown)")
                    .font(.system(size: 104, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                Text("正在同步卫星定位 · \(snapshot.signalLevel.label)")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.8))
                HStack(spacing: 14) {
                    Button("取消", action: onCancelRun)
                        .buttonStyle(.glass)
                        .foregroundStyle(.white)
                    Button("立即开始") {
                        snapshot = recorder.beginRunning()
                    }
                    .buttonStyle(.glassProminent)
                }
                .padding(.top, 12)
            }
        }
    }
}

private struct HoldToFinishCircle: View {
    let onShortPress: () -> Void
    let onFinished: () -> Void

    @State private var progress: Double = 0
    @State private var holdTask: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .stroke(runRed.opacity(0.22), lineWidth: 5)
                    .frame(width: 82, height: 82)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(runRed, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: 82, height: 82)
                Circle()
                    .fill(runRed)
                    .frame(width: 68, height: 68)
                Image(systemName: "stop.fill")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(.white)
            }
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard holdTask == nil else { return }
                        let start = Date()
                        holdTask = Task {
                            while !Task.isCancelled {
                                let ratio = min(max(Date().timeIntervalSince(start) / 1.2, 0), 1)
                                await MainActor.run { progress = ratio }
                                if ratio >= 1 {
                                    await MainActor.run { onFinished() }
                                    return
                                }
                                try? await Task.sleep(for: .milliseconds(20))
                            }
                        }
                    }
                    .onEnded { _ in
                        if progress < 1 {
                            holdTask?.cancel()
                            holdTask = nil
                            progress = 0
                            onShortPress()
                        }
                    }
            )
            Text("长按结束")
                .font(.caption.weight(.medium))
                .foregroundStyle(AppTheme.onSurface)
        }
    }
}

private struct SportMetricView: View {
    let label: String
    let value: String
    var subValue: String? = nil

    var body: some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.headline.monospaced())
                .foregroundStyle(AppTheme.onSurface)
            if let subValue {
                Text(subValue)
                    .font(.caption2)
                    .foregroundStyle(AppTheme.primary)
            }
            Text(label)
                .font(.caption2)
                .foregroundStyle(AppTheme.onSurfaceVariant)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct GoRunSummaryScreen: View {
    let summary: RecordedRunSummary
    let loggedIn: Bool
    let uploading: Bool
    let uploaded: Bool
    let savedRouteName: String?
    let onSaveRoute: (String) -> Void
    let onUploadRun: () -> Void
    let onRequestLogin: () -> Void
    let onExit: () -> Void

    @State private var wantSaveRoute = true
    @State private var routeNameInput: String
    @State private var showDiscardConfirm = false
    @State private var showUncompliantConfirm = false

    init(
        summary: RecordedRunSummary,
        loggedIn: Bool,
        uploading: Bool,
        uploaded: Bool,
        savedRouteName: String?,
        onSaveRoute: @escaping (String) -> Void,
        onUploadRun: @escaping () -> Void,
        onRequestLogin: @escaping () -> Void,
        onExit: @escaping () -> Void
    ) {
        self.summary = summary
        self.loggedIn = loggedIn
        self.uploading = uploading
        self.uploaded = uploaded
        self.savedRouteName = savedRouteName
        self.onSaveRoute = onSaveRoute
        self.onUploadRun = onUploadRun
        self.onRequestLogin = onRequestLogin
        self.onExit = onExit
        _routeNameInput = State(initialValue: summary.defaultRouteName)
    }

    private func tryClose() {
        if !uploaded && savedRouteName == nil && summary.canSaveRoute {
            showDiscardConfirm = true
        } else {
            onExit()
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    SectionCard(elevated: true) {
                        VStack(spacing: 12) {
                            RoutePreviewCanvas(samples: summary.toTrackSamples())
                                .frame(maxWidth: .infinity)
                                .frame(height: 210)
                                .background(AppTheme.cardLow)
                                .clipShape(RoundedRectangle(cornerRadius: AppTheme.panelCornerRadius))

                            HStack(alignment: .firstTextBaseline) {
                                Text(String(format: "%.2f km", summary.distanceM / 1000.0))
                                    .font(.title.bold().monospaced())
                                    .foregroundStyle(AppTheme.onSurface)
                                Spacer(minLength: 0)
                                Text("\(summary.points.count) 个 GPS 点")
                                    .font(.caption)
                                    .foregroundStyle(AppTheme.onSurfaceVariant)
                            }

                            HStack {
                                SportMetricView(label: "用时", value: formatElapsedClock(Int64(summary.durationSec) * 1000))
                                SportMetricView(
                                    label: "平均配速",
                                    value: summary.avgPaceSecPerKm > 0 ? formatPaceSec(summary.avgPaceSecPerKm) : "--'--\""
                                )
                                SportMetricView(label: "步数", value: "\(summary.steps)")
                                SportMetricView(label: "热量", value: "\(summary.caloriesKcal) kcal")
                            }
                        }
                    }

                    // 规则校验提示
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: summary.isRuleCompliant ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(summary.isRuleCompliant ? runGreen : AppTheme.warning)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(summary.isRuleCompliant ? "符合学校校园跑规则，可上传本次记录" : "未完全满足学校规则（仍可自行决定是否上传）")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AppTheme.onSurface)
                            ForEach(summary.ruleIssues, id: \.self) { issue in
                                Text("• \(issue)")
                                    .font(.caption)
                                    .foregroundStyle(AppTheme.onSurfaceVariant)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(14)
                    .background((summary.isRuleCompliant ? runGreen : AppTheme.warning).opacity(0.14), in: RoundedRectangle(cornerRadius: 14))

                    // 保存固定路线
                    SectionCard(title: "保存这次的路线为固定路线", icon: "bookmark") {
                        VStack(alignment: .leading, spacing: 10) {
                            Toggle("转换为 BD09 坐标存入「路线」", isOn: $wantSaveRoute)
                                .disabled(savedRouteName != nil || !summary.canSaveRoute)
                            if let savedRouteName {
                                Text("已保存为固定路线「\(savedRouteName)」")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(runGreen)
                            } else if !summary.canSaveRoute {
                                Text("有效轨迹点不足 2 个，无法保存为固定路线")
                                    .font(.caption)
                                    .foregroundStyle(AppTheme.onSurfaceVariant)
                            } else if wantSaveRoute {
                                TextField("固定路线名称", text: $routeNameInput)
                                    .textFieldStyle(.roundedBorder)
                                Button {
                                    onSaveRoute(routeNameInput)
                                } label: {
                                    Text("保存为固定路线")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.glass)
                            }
                        }
                    }

                    // 上传本次跑步记录
                    SectionCard(title: "上传这次跑步记录", icon: "icloud.and.arrow.up") {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("使用本次实际采集的定位轨迹（GCJ02）上传至校园跑平台")
                                .font(.caption)
                                .foregroundStyle(AppTheme.onSurfaceVariant)
                            if uploaded {
                                Text("本次跑步记录已上传成功")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(runGreen)
                            } else if !loggedIn {
                                Button {
                                    onRequestLogin()
                                } label: {
                                    Text("登录 jAccount 并上传")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.glassProminent)
                                .disabled(!summary.canUpload)
                            } else {
                                Button {
                                    if summary.isRuleCompliant {
                                        onUploadRun()
                                    } else {
                                        showUncompliantConfirm = true
                                    }
                                } label: {
                                    HStack(spacing: 8) {
                                        if uploading {
                                            ProgressView().controlSize(.small)
                                            Text("正在上传...")
                                        } else {
                                            Text("确认上传本次跑步记录")
                                        }
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.glassProminent)
                                .disabled(!summary.canUpload || uploading)
                            }
                        }
                    }

                    Button {
                        tryClose()
                    } label: {
                        Text(uploaded || savedRouteName != nil ? "完成并返回工作台" : "不上传/不保存，直接返回")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                }
                .padding(16)
            }
            .background(AppTheme.background.ignoresSafeArea())
            .navigationTitle("跑步结算")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("返回") { tryClose() }
                }
            }
            .alert("确认仍要上传？", isPresented: $showUncompliantConfirm) {
                Button("仍要上传", role: .destructive) { onUploadRun() }
                Button("取消", role: .cancel) {}
            } message: {
                Text(summary.ruleIssues.map { "• \($0)" }.joined(separator: "\n") + "\n\n确定仍要将本次记录上传吗？")
            }
            .alert("确定离开结算页？", isPresented: $showDiscardConfirm) {
                Button("确认离开", role: .destructive) { onExit() }
                Button("留在本页", role: .cancel) {}
            } message: {
                Text("本次跑步记录尚未上传，也尚未保存为固定路线，离开后将清空本次临时记录。")
            }
        }
    }
}
