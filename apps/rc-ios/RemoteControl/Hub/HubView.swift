import SwiftUI
import UIKit

/// After connecting: a live preview of the desktop plus the computer's running windows, as on
/// Android (HubScreen.kt). Tap the preview for the whole desktop; tap a window to bring it to
/// the front in the preview, tap it again to go fullscreen.
struct HubView: View {
    @ObservedObject var model: AppModel
    @State private var pinnedApp: String?
    @State private var dockPulseToken = 0
    @State private var showingMonitorManagement = false
    @State private var createDisplayAfterDismiss = false
    @State private var pendingRemoval: MonitorInfo?
    @State private var showPrivacyDriverHint = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let padH: CGFloat = 14
    private static let tvRadius: CGFloat = HubLayout.tvRadius
    private static let topBarHeight: CGFloat = 48
    private static let compactTopBarHeight: CGFloat = 44
    private static let monitorRowHeight: CGFloat = 44

    var body: some View {
        GeometryReader { safeGeo in
            let safe = safeGeo.safeAreaInsets
            GeometryReader { fullGeo in
                let fullW = fullGeo.size.width
                let fullH = fullGeo.size.height
                let apps = DockApp.groups(model.hubWindows)
                let showDock = apps.count >= 2
                let ratio = mainRatio

                let leftEdge = max(safe.leading, Self.padH)
                let rightEdge = max(safe.trailing, Self.padH)
                let usableW = max(fullW - leftEdge - rightEdge, 1)
                let availH = max(fullH - safe.top, 1)

                let dockH: CGFloat = MobileUiTokens.dockTrayHeight
                let fullDockRoom: CGFloat = dockH + 14 + safe.bottom
                let dockRoom: CGFloat = (showDock ? (dockH + 14) : 0) + safe.bottom
                let stackedBottomClearance: CGFloat = (showDock ? (dockH + 14 + 24) : 20) + safe.bottom

                // First pass on the whole area decides stacked vs side-by-side; keep dockRoom fixed
                // to fullDockRoom so async window list updates crossing 1 <-> 2 apps never flip layout.
                let side = HubLayout.compute(
                    w: usableW,
                    h: max(availH - 58, 1),
                    pcRatio: ratio,
                    dockRoom: fullDockRoom
                ).sideBySide
                let compactBar = side && availH < 520
                let topBarH = compactBar ? Self.compactTopBarHeight : Self.topBarHeight
                let dockBottomPad: CGFloat = safe.bottom + (side ? 10 : 14)

                ZStack(alignment: .topLeading) {
                    if side {
                        landscapeLayout(
                            fullW: fullW,
                            fullH: fullH,
                            availH: availH,
                            safe: safe,
                            leftEdge: leftEdge,
                            usableW: usableW,
                            topBarH: topBarH,
                            compactBar: compactBar,
                            ratio: ratio,
                            apps: apps,
                            showDock: showDock,
                            fullDockRoom: fullDockRoom,
                            dockBottomPad: dockBottomPad
                        )
                    } else {
                        portraitLayout(
                            fullW: fullW,
                            fullH: fullH,
                            safe: safe,
                            leftEdge: leftEdge,
                            usableW: usableW,
                            topBarH: topBarH,
                            ratio: ratio,
                            apps: apps,
                            showDock: showDock,
                            dockRoom: dockRoom,
                            dockBottomPad: dockBottomPad,
                            stackedBottomClearance: stackedBottomClearance
                        )
                    }

                    if let req = model.incomingRememberRequest {
                        RememberRequestBanner(
                            device: req,
                            isChinese: !model.isEnglish,
                            onAgree: { model.agreeRemember(req) },
                            onRefuse: { model.refuseRemember(req) }
                        )
                        .padding(.horizontal, leftEdge)
                        .padding(.top, safe.top + topBarH + 8)
                        .frame(maxWidth: .infinity, alignment: .top)
                        .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                    }
                }
                .frame(width: fullW, height: fullH, alignment: .topLeading)
                .overlay {
                    SessionToast(message: model.toast, clearsWheel: showDock)
                        .padding(.bottom, safe.bottom)
                }
                .animation(reduceMotion ? nil : Theme.Motion.gentle, value: showDock)
                .animation(Theme.Motion.quick, value: model.incomingRememberRequest?.id)
            }
            .ignoresSafeArea()
        }
        .background(Theme.Colors.canvas.ignoresSafeArea())
        .sheet(isPresented: $showingMonitorManagement, onDismiss: managementDismissed) {
            NavigationStack {
                Form {
                    SessionMonitorSection(
                        model: model, onSelect: hideManagement, onCreate: createDisplay,
                        pendingRemoval: $pendingRemoval, showPrivacyDriverHint: $showPrivacyDriverHint
                    )
                    .disabled(model.phase != .connected)
                }
                .navigationTitle(model.tr("管理显示器", "Manage displays"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(model.tr("完成", "Done"), action: hideManagement)
                    }
                }
            }
            .alert(model.tr("物理熄屏需要虚拟显示驱动", "Physical Screen-Off Requires a Driver"), isPresented: $showPrivacyDriverHint) {
                Button(model.tr("好", "OK"), role: .cancel) {}
            } message: {
                Text(model.tr("请先在电脑上安装虚拟显示驱动，或继续使用黑屏遮罩。已保留自动隐私设置。",
                              "Install the virtual display driver on the computer or keep using Black Overlay. Auto-privacy has not changed."))
            }
            .confirmationDialog(model.tr("关闭虚拟屏", "Close Virtual Display"), isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }), titleVisibility: .visible, presenting: pendingRemoval) { monitor in
                Button(model.tr("关闭 \(monitor.title)", "Close \(monitor.title)"), role: .destructive) {
                    if let current = model.monitors.first(where: { $0.displayID == monitor.displayID && $0.kind == monitor.kind }) {
                        model.closeVirtualDisplay(current)
                    }
                }
                Button(model.tr("取消", "Cancel"), role: .cancel) {}
            } message: { _ in
                Text(model.tr("该虚拟屏将从电脑上移除。", "This virtual display will be removed from the computer."))
            }
            .modifier(AppAppearanceModifier())
        }
        .onChange(of: model.phase) { phase in
            if phase != .connected && !model.hasNoDisplay { hideManagement() }
        }
        .onChange(of: model.hubWindows) { list in
            if let p = pinnedApp, !list.contains(where: { $0.appKey == p }) { pinnedApp = nil }
        }
    }

    /// Portrait: matches Android `HubScreen.kt` lines 602-712. Top bar (48pt) + centered monitor
    /// row (44pt) + 4pt gap + TV preview; window grid bleeds smoothly beneath both TV and Dock.
    @ViewBuilder
    private func portraitLayout(
        fullW: CGFloat,
        fullH: CGFloat,
        safe: EdgeInsets,
        leftEdge: CGFloat,
        usableW: CGFloat,
        topBarH: CGFloat,
        ratio: CGFloat,
        apps: [DockApp],
        showDock: Bool,
        dockRoom: CGFloat,
        dockBottomPad: CGFloat,
        stackedBottomClearance: CGFloat
    ) -> some View {
        let topChromeH = safe.top + topBarH + Self.monitorRowHeight
        let contentH = max(fullH - topChromeH - 4, 1)
        let layout = HubLayout.compute(
            w: usableW,
            h: contentH,
            pcRatio: ratio,
            dockRoom: dockRoom,
            forceSide: false
        )
        let tvTopY = topChromeH + 4
        let tvBottomY = tvTopY + layout.tv.height
        let listStartY = max(tvBottomY - 12, 0)
        let listHeight = max(fullH - listStartY, 1)

        ZStack(alignment: .topLeading) {
            // Window cards sit behind the TV preview and Dock so cards glide smoothly under both.
            windowList(
                sideBySide: false,
                columns: layout.columns,
                topInset: 24,
                bottomInset: stackedBottomClearance,
                topFade: 18,
                bottomFade: showDock ? 32 : 16
            )
            .frame(width: usableW, height: listHeight)
            .offset(x: leftEdge, y: listStartY)

            // Solid canvas backdrop behind top chrome & TV so scrolled cards never bleed behind top bar.
            Theme.Colors.canvas
                .frame(width: fullW, height: tvBottomY)
                .allowsHitTesting(false)

            VStack(spacing: 0) {
                HubTopBar(
                    model: model,
                    wide: false,
                    compact: false,
                    safeLeading: safe.leading,
                    safeTrailing: safe.trailing,
                    onManageDisplays: showMonitorManagement
                )
                .frame(height: topBarH)

                ZStack {
                    if showMonitorControls {
                        MonitorPill(model: model, onManage: showMonitorManagement)
                            .disabled(model.phase != .connected)
                            .padding(.horizontal, leftEdge)
                            .transition(reduceMotion ? .opacity : .scale(scale: 0.96).combined(with: .opacity))
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: Self.monitorRowHeight)
                .animation(reduceMotion ? nil : Theme.Motion.fade, value: showMonitorControls)
            }
            .padding(.top, safe.top)
            .frame(width: fullW, alignment: .top)

            HubDesktopTile(model: model, radius: Self.tvRadius)
                .frame(width: layout.tv.width, height: layout.tv.height)
                .offset(x: leftEdge + layout.tv.minX, y: tvTopY)
        }
        .frame(width: fullW, height: fullH, alignment: .topLeading)
        .overlay(alignment: .bottom) {
            if showDock {
                HubDock(
                    apps: apps,
                    icons: model.dockIcons,
                    pinned: pinnedApp,
                    availWidth: max(fullW - 24, 1),
                    isEnglish: model.isEnglish,
                    hapticLevel: model.feedbackPrefs.uiHaptic,
                    onSelectAll: { pinnedApp = nil },
                    onTap: handleDockTap
                )
                .padding(.horizontal, 12)
                .padding(.bottom, dockBottomPad)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    /// Landscape: matches Android `HubScreen.kt` lines 531-600. Full-width `WideHubTopBar` spans
    /// edge-to-edge (MonitorPill inline, Rotate button pinned top-right); `HubLayout.compute` drives
    /// the TV rect directly with zero double-subtraction of dock clearance.
    @ViewBuilder
    private func landscapeLayout(
        fullW: CGFloat,
        fullH: CGFloat,
        availH: CGFloat,
        safe: EdgeInsets,
        leftEdge: CGFloat,
        usableW: CGFloat,
        topBarH: CGFloat,
        compactBar: Bool,
        ratio: CGFloat,
        apps: [DockApp],
        showDock: Bool,
        fullDockRoom: CGFloat,
        dockBottomPad: CGFloat
    ) -> some View {
        let contentTopOffset = topBarH + 4
        let layout = HubLayout.compute(
            w: usableW,
            h: max(availH - contentTopOffset, 1),
            pcRatio: ratio,
            dockRoom: fullDockRoom,
            forceSide: true
        )

        ZStack(alignment: .topLeading) {
            // Right-hand window card column spans full screen height and scrolls under the top bar.
            windowList(
                sideBySide: true,
                columns: layout.columns,
                topInset: safe.top + contentTopOffset,
                bottomInset: 24 + safe.bottom,
                topFade: 18,
                bottomFade: 22
            )
            .frame(width: layout.list.width, height: fullH)
            .offset(x: leftEdge + layout.list.minX, y: 0)

            // Left TV preview positioned directly from HubLayout.compute above the floating Dock.
            HubDesktopTile(model: model, radius: Self.tvRadius)
                .frame(width: layout.tv.width, height: layout.tv.height)
                .offset(x: leftEdge + layout.tv.minX, y: safe.top + contentTopOffset + layout.tv.minY)

            // Full-width top bar: Back | dot + PETER + status | inline MonitorPill | Rotate at top-right.
            HubTopBar(
                model: model,
                wide: true,
                compact: compactBar,
                safeLeading: safe.leading,
                safeTrailing: safe.trailing,
                onManageDisplays: showMonitorManagement
            )
            .frame(width: fullW, height: topBarH, alignment: .leading)
            .offset(x: 0, y: safe.top)

            // Floating Dock centered strictly under the left TV preview at the bottom of the screen.
            if showDock {
                HubDock(
                    apps: apps,
                    icons: model.dockIcons,
                    pinned: pinnedApp,
                    availWidth: layout.tv.width,
                    isEnglish: model.isEnglish,
                    hapticLevel: model.feedbackPrefs.uiHaptic,
                    onSelectAll: { pinnedApp = nil },
                    onTap: handleDockTap
                )
                .padding(.bottom, dockBottomPad)
                .frame(width: layout.tv.width, height: fullH, alignment: .bottom)
                .offset(x: leftEdge + layout.tv.minX, y: 0)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(width: fullW, height: fullH, alignment: .topLeading)
    }

    private func handleDockTap(_ key: String) {
        if pinnedApp == key {
            pinnedApp = nil
        } else {
            pinnedApp = key
            dockPulseToken += 1
        }
    }

    private var showMonitorControls: Bool {
        model.phase == .connected || !model.monitors.isEmpty
    }

    private func showMonitorManagement() {
        model.setSessionSheetPresented(true)
        showingMonitorManagement = true
    }

    private func hideManagement() { showingMonitorManagement = false }

    private func createDisplay() {
        createDisplayAfterDismiss = true
        hideManagement()
    }

    private func managementDismissed() {
        pendingRemoval = nil
        showPrivacyDriverHint = false
        model.setSessionSheetPresented(false)
        let create = createDisplayAfterDismiss
        createDisplayAfterDismiss = false
        if create && !model.createVirtualDisplayOpen { model.openCreateVirtualDisplay() }
    }

    /// Layout follows the PC's main monitor only, so switching monitors never moves anything.
    private var mainRatio: CGFloat {
        if let m = model.monitors.first(where: { $0.primary }) ?? model.monitors.first, m.width > 0, m.height > 0 {
            return CGFloat(m.width) / CGFloat(m.height)
        }
        let s = model.streamSize
        return s.width > 0 && s.height > 0 ? s.width / s.height : 16.0 / 9.0
    }

    private var orderedWindows: [RunningWindowItem] {
        guard let p = pinnedApp else { return model.hubWindows }
        let top = model.hubWindows.filter { $0.appKey == p }
        if top.isEmpty { return model.hubWindows }
        return top + model.hubWindows.filter { $0.appKey != p }
    }

    @ViewBuilder
    private func windowList(
        sideBySide: Bool,
        columns: Int,
        topInset: CGFloat,
        bottomInset: CGFloat,
        topFade: CGFloat,
        bottomFade: CGFloat
    ) -> some View {
        if model.hubWindows.isEmpty {
            Text(emptyWindowsText(sideBySide: sideBySide))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 16)
                .padding(.vertical, 22)
                .background(Theme.Colors.surface, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.top, topInset)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: gridColumns(columns), spacing: HubLayout.cardGap) {
                        ForEach(orderedWindows) { w in
                            let isPinned = pinnedApp != nil && w.appKey == pinnedApp
                            WindowCard(
                                window: w,
                                icon: model.appIcons[w.appKey],
                                thumb: model.windowThumbs[w.hwnd],
                                selected: model.activeWindow?.hwnd == w.hwnd,
                                pinned: isPinned,
                                pulseToken: isPinned ? dockPulseToken : 0,
                                isEnglish: model.isEnglish,
                                hapticLevel: model.feedbackPrefs.uiHaptic,
                                action: { model.focusWindow(w) }
                            )
                            .disabled(model.phase != .connected)
                            .id(w.hwnd)
                        }
                    }
                    // Extra horizontal room so the 3pt outer selection halo never clips.
                    .padding(.horizontal, 3)
                    .padding(.top, topInset)
                    .padding(.bottom, bottomInset)
                    .animation(reduceMotion ? nil : Theme.Motion.gentle, value: pinnedApp)
                }
                .scrollIndicators(.hidden)
                .mask {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                            .frame(height: topFade)
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                            .frame(height: bottomFade)
                    }
                }
                .onChange(of: pinnedApp) { _ in
                    if let first = orderedWindows.first {
                        withAnimation(reduceMotion ? nil : Theme.Motion.gentle) { proxy.scrollTo(first.hwnd, anchor: .top) }
                    }
                }
            }
        }
    }

    /// Only a live session can open the desktop by tapping the picture.
    private func emptyWindowsText(sideBySide: Bool) -> String {
        guard model.phase == .connected else {
            return model.tr("连接后显示电脑上运行的窗口", "Running windows appear here once connected")
        }
        return sideBySide
            ? model.tr("等待同步运行中的窗口（点左侧画面直接进入桌面）", "Syncing running windows (tap preview to open desktop)")
            : model.tr("等待同步运行中的窗口（点上方画面直接进入桌面）", "Syncing running windows (tap preview to open desktop)")
    }

    private func gridColumns(_ n: Int) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: HubLayout.cardGap), count: max(n, 1))
    }
}

/// Crisp vector icon matching Android's Material `Icons.Rounded.ScreenRotation`:
/// a 45°-tilted rounded phone outline flanked by two curved clockwise rotation arrows.
struct ScreenRotationIcon: View {
    var size: CGFloat = 18

    var body: some View {
        ScreenRotationShape()
            .stroke(
                style: StrokeStyle(
                    lineWidth: size * (1.7 / 24.0),
                    lineCap: .round,
                    lineJoin: .round
                )
            )
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

private struct ScreenRotationShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height)
        let u = s / 24.0
        let cx = rect.midX
        let cy = rect.midY
        var path = Path()

        // 45°-tilted rounded phone outline centered in the 24x24 viewport.
        let phone = Path(
            roundedRect: CGRect(x: -4.1 * u, y: -7.0 * u, width: 8.2 * u, height: 14.0 * u),
            cornerRadius: 1.7 * u
        )
        let tilt = CGAffineTransform(translationX: cx, y: cy).rotated(by: -.pi / 4.0)
        path.addPath(phone.applying(tilt))

        // Top-right and bottom-left curved clockwise rotation arrows.
        addRotationArc(
            to: &path,
            cx: cx,
            cy: cy,
            radius: 9.5 * u,
            startDeg: -82.0,
            endDeg: -14.0,
            unit: u
        )
        addRotationArc(
            to: &path,
            cx: cx,
            cy: cy,
            radius: 9.5 * u,
            startDeg: 98.0,
            endDeg: 166.0,
            unit: u
        )

        return path
    }

    private func addRotationArc(
        to path: inout Path,
        cx: CGFloat,
        cy: CGFloat,
        radius: CGFloat,
        startDeg: CGFloat,
        endDeg: CGFloat,
        unit u: CGFloat
    ) {
        let startRad = startDeg * .pi / 180.0
        let endRad = endDeg * .pi / 180.0
        let steps = 16
        for i in 0...steps {
            let t = CGFloat(i) / CGFloat(steps)
            let a = startRad + (endRad - startRad) * t
            let pt = CGPoint(x: cx + radius * cos(a), y: cy + radius * sin(a))
            if i == 0 {
                path.move(to: pt)
            } else {
                path.addLine(to: pt)
            }
        }

        // Crisp rounded chevron arrowhead at the clockwise end of the arc.
        let tip = CGPoint(x: cx + radius * cos(endRad), y: cy + radius * sin(endRad))
        let tx = -sin(endRad)
        let ty = cos(endRad)
        let nx = cos(endRad)
        let ny = sin(endRad)
        let back: CGFloat = 2.45 * u
        let spread: CGFloat = 1.65 * u
        let outerBarb = CGPoint(
            x: tip.x - tx * back + nx * spread,
            y: tip.y - ty * back + ny * spread
        )
        let innerBarb = CGPoint(
            x: tip.x - tx * back - nx * spread,
            y: tip.y - ty * back - ny * spread
        )
        path.move(to: outerBarb)
        path.addLine(to: tip)
        path.addLine(to: innerBarb)
    }
}

/// Circular Liquid Glass chrome button matching Android's LiquidNavCircleButton (36pt / 34pt compact).
private struct HubNavCircleButton<IconContent: View>: View {
    let label: String
    let compact: Bool
    let hapticLevel: HapticLevel
    let hint: String
    let action: () -> Void
    @ViewBuilder let icon: () -> IconContent

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let size: CGFloat = compact ? 34 : 36
        let isDark = colorScheme == .dark
        Button {
            playFeedbackHaptic(level: hapticLevel, style: .light)
            action()
        } label: {
            icon()
                .foregroundStyle(.primary)
                .frame(width: size, height: size)
                .floatingGlass(in: Circle(), interactive: true)
                .overlay {
                    Circle()
                        .strokeBorder(
                            isDark ? Color.white.opacity(0.22) : Color.black.opacity(0.08),
                            lineWidth: 0.85
                        )
                }
                .shadow(
                    color: isDark ? Color.black.opacity(0.30) : Color.black.opacity(0.10),
                    radius: 6,
                    y: 2
                )
                .contentShape(Circle())
        }
        .buttonStyle(PressScaleStyle(pressedScale: 0.90))
        .accessibilityLabel(label)
        .accessibilityHint(hint)
    }
}

/// Back, computer name with anti-jitter connection status, inline monitor switch (landscape), and Rotate.
struct HubTopBar: View {
    @ObservedObject var model: AppModel
    let wide: Bool
    let compact: Bool
    var safeLeading: CGFloat = 0
    var safeTrailing: CGFloat = 0
    let onManageDisplays: () -> Void

    var body: some View {
        Group {
            if wide {
                wideBody
            } else {
                portraitBody
            }
        }
    }

    private var portraitBody: some View {
        ZStack {
            HStack(spacing: 0) {
                backButton
                Spacer(minLength: 0)
                rotateButton(iconSize: 18)
            }

            statusCluster(nameFontSize: 16, fixedName: false)
                .padding(.horizontal, 52)
        }
        .padding(.leading, max(safeLeading, 10))
        .padding(.trailing, max(safeTrailing, 10))
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, minHeight: 48)
    }

    private var wideBody: some View {
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                backButton
                statusCluster(nameFontSize: 15, fixedName: true)
            }

            // Inline compact full-pill monitor switcher in the flexible middle area (never wraps).
            ZStack(alignment: .leading) {
                if model.phase == .connected || !model.monitors.isEmpty {
                    MonitorPill(model: model, onManage: onManageDisplays)
                        .disabled(model.phase != .connected)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            rotateButton(iconSize: 17)
        }
        .padding(.leading, max(safeLeading, compact ? 14 : 16))
        .padding(.trailing, max(safeTrailing, compact ? 14 : 16))
        .padding(.top, 4)
        .padding(.bottom, 2)
        .frame(maxWidth: .infinity, minHeight: compact ? 44 : 48)
    }

    private var backButton: some View {
        HubNavCircleButton(
            label: model.tr("断开并返回", "Disconnect and go back"),
            compact: compact,
            hapticLevel: model.feedbackPrefs.uiHaptic,
            hint: model.tr("断开连接，回到电脑列表", "Disconnect and return to devices"),
            action: model.disconnect
        ) {
            Image(systemName: "chevron.left")
                .font(.system(size: compact ? 14 : 15, weight: .semibold))
        }
    }

    private func rotateButton(iconSize: CGFloat) -> some View {
        HubNavCircleButton(
            label: model.tr("切换横竖屏", "Rotate screen"),
            compact: compact,
            hapticLevel: model.feedbackPrefs.uiHaptic,
            hint: model.tr("转到另一方向并锁定，断开后恢复自动旋转", "Toggle orientation lock; restores auto-rotate on disconnect"),
            action: rotate
        ) {
            ScreenRotationIcon(size: iconSize)
        }
    }

    private func statusCluster(nameFontSize: CGFloat, fixedName: Bool) -> some View {
        HStack(spacing: 6) {
            // Permanent 6x6 dot slot so the computer name never shifts horizontally when isLive flips.
            ZStack {
                if model.phase == .connected {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 6, height: 6)
                }
            }
            .frame(width: 6, height: 6)
            .accessibilityHidden(true)

            nameText(fontSize: nameFontSize, fixed: fixedName)

            HubConnectionStatus(
                phase: model.phase,
                telemetry: model.telemetry,
                isEnglish: model.isEnglish
            )

            if model.privacyScreen {
                HStack(spacing: 3) {
                    Image(systemName: model.privacyPhysical ? "power" : "eye.slash.fill")
                        .font(.caption2.weight(.semibold))
                    Text(model.privacyPhysical ? model.tr("物理熄屏", "Physical") : model.tr("黑屏遮罩", "Overlay"))
                        .font(.caption2.weight(.semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.accentColor, in: Capsule())
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func nameText(fontSize: CGFloat, fixed: Bool) -> some View {
        let base = Text(model.activeDevice?.displayName ?? (model.hostMac ? "Mac" : "Windows"))
            .font(.system(size: fontSize, weight: .semibold))
            .foregroundStyle(.primary)
            .lineLimit(1)
            .layoutPriority(1)
        if fixed {
            base.fixedSize(horizontal: true, vertical: false)
        } else {
            base
        }
    }

    private func rotate() {
        let scene = UIApplication.shared.connectedScenes.first { $0.activationState == .foregroundActive } as? UIWindowScene
        model.toggleOrientation(in: scene)
    }
}

/// Fixed-width anti-jitter connection status matching Android's `HubConnectionStatusText`
/// (`12.5pt` medium monospaced digits, `96pt` zh / `112pt` en, leading aligned).
private struct HubConnectionStatus: View {
    let phase: SessionPhase
    @ObservedObject var telemetry: SessionTelemetry
    var isEnglish: Bool = false

    var body: some View {
        let text = statusString
        Group {
            if !text.isEmpty {
                Text(text)
                    .font(.system(size: 12.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(width: isEnglish ? 112 : 96, alignment: .leading)
    }

    private var statusString: String {
        switch phase {
        case .connected:
            let path = telemetry.stats.pathLabel(isEnglish: isEnglish)
            let rtt = telemetry.stats.rttMs
            if !path.isEmpty && rtt > 0 {
                return "\(path) · \(rtt) ms"
            } else if !path.isEmpty {
                return path
            } else if rtt > 0 {
                return "\(rtt) ms"
            } else {
                return isEnglish ? "Connected" : "已连接"
            }
        case .waitingConsent:
            return isEnglish ? "Waiting for approval…" : "等待电脑允许…"
        case .connecting:
            return isEnglish ? "Connecting…" : "连接中…"
        case .paused:
            return isEnglish ? "Reconnecting…" : "等待直连恢复…"
        case .disconnected:
            return isEnglish ? "Disconnected" : "已断开"
        case .error:
            return isEnglish ? "Connection failed" : "连接失败"
        case .idle:
            return ""
        }
    }
}

/// Clean full-rounded Liquid Glass monitor switcher matching Android's `MonitorSpacesPill`:
/// displays each screen with optional virtual badge + resolution, inline close for virtual
/// displays, inline '+' to create a virtual display, and context-menu access to display settings.
struct MonitorPill: View {
    @ObservedObject var model: AppModel
    let onManage: () -> Void

    @Namespace private var tabNamespace
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isDark = colorScheme == .dark
        let showCreate = !model.hostMac || model.vdriverStatus == .installed
        if !model.monitors.isEmpty || showCreate {
            let tabs = HStack(spacing: 2) {
                ForEach(model.monitors) { m in
                    monitorTab(m, isDark: isDark)
                }
                if showCreate {
                    let canCreate = model.canOpenVirtualDisplay
                    Button {
                        playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                        model.openCreateVirtualDisplay()
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 30, height: 30)
                            .contentShape(Circle())
                    }
                    .buttonStyle(PressScaleStyle(pressedScale: 0.90))
                    .disabled(!canCreate)
                    .opacity(canCreate ? 1.0 : 0.35)
                    .accessibilityLabel(model.tr("新建虚拟显示器", "Create virtual display"))
                }
            }
            .padding(3)

            ViewThatFits(in: .horizontal) {
                tabs.fixedSize(horizontal: true, vertical: false)
                ScrollView(.horizontal) { tabs }
                    .scrollIndicators(.hidden)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .floatingGlass(in: Capsule())
            .overlay {
                Capsule().strokeBorder(
                    isDark ? Color.white.opacity(0.18) : Color.black.opacity(0.07),
                    lineWidth: 0.75
                )
            }
            .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.84), value: model.currentMonitor)
            .contextMenu {
                Button {
                    onManage()
                } label: {
                    Label(model.tr("管理显示器", "Manage displays"), systemImage: "display")
                }
            }
        }
    }

    private func monitorTab(_ m: MonitorInfo, isDark: Bool) -> some View {
        let selected = m.index == model.currentMonitor
        let canClose = m.isVirtual && m.kind != .persistent
        return HStack(spacing: 5) {
            Button {
                playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .selection)
                model.selectMonitor(m.index)
            } label: {
                HStack(spacing: 5) {
                    Text(m.title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(selected ? .primary : .secondary)
                        .lineLimit(1)
                    if m.isVirtual, let kindTitle = m.kind.title {
                        Text(kindTitle)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(
                                isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.06),
                                in: Capsule()
                            )
                    }
                    if !m.shortRes.isEmpty {
                        Text(m.shortRes)
                            .font(.system(size: 11, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle((selected ? Color.primary : Color.secondary).opacity(0.58))
                            .lineLimit(1)
                    }
                }
                .padding(.leading, 12)
                .padding(.trailing, canClose ? 2 : 12)
                .frame(height: 30)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)

            if canClose {
                Button {
                    playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                    model.closeVirtualDisplay(m)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 17, height: 17)
                        .background(
                            isDark ? Color.white.opacity(0.11) : Color.black.opacity(0.08),
                            in: Circle()
                        )
                        .contentShape(Circle())
                }
                .buttonStyle(PressScaleStyle(pressedScale: 0.86))
                .padding(.trailing, 8)
                .accessibilityLabel(model.tr("关闭虚拟显示器", "Close virtual display"))
            }
        }
        .background {
            if selected {
                Capsule()
                    .fill(isDark ? Color.white.opacity(0.18) : Color.white.opacity(0.92))
                    .overlay {
                        Capsule().strokeBorder(
                            isDark ? Color.white.opacity(0.18) : Color.white.opacity(0.35),
                            lineWidth: 0.5
                        )
                    }
                    .shadow(color: Color.black.opacity(isDark ? 0.0 : 0.14), radius: 3, y: 1)
                    .matchedGeometryEffect(id: "monitorTabThumb", in: tabNamespace)
            }
        }
    }
}

/// The desktop preview with its Liquid Glass stage, continuously rotating prismatic ambient halo,
/// status overlay, bottom-right fullscreen pill, and reconnect action.
struct HubDesktopTile: View {
    @ObservedObject var model: AppModel
    let radius: CGFloat

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let haloPeriodSeconds: Double = 7.0
    private static let ambientHaloColors: [Color] = [
        Color(red: 0.353, green: 0.784, blue: 0.980), // #5AC8FA
        Color(red: 0.039, green: 0.518, blue: 1.000), // #0A84FF
        Color(red: 0.749, green: 0.353, blue: 0.949), // #BF5AF2
        Color(red: 1.000, green: 0.216, blue: 0.373), // #FF375F
        Color(red: 1.000, green: 0.624, blue: 0.039), // #FF9F0A
        Color(red: 0.353, green: 0.784, blue: 0.980), // #5AC8FA
    ]

    var body: some View {
        let showHalo = isLive && model.hasFirstFrame
        let animateHalo = showHalo && !reduceMotion
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !animateHalo)) { context in
            let angle: Double = if animateHalo {
                (context.date.timeIntervalSinceReferenceDate
                    .truncatingRemainder(dividingBy: Self.haloPeriodSeconds) / Self.haloPeriodSeconds) * 360.0
            } else {
                0
            }
            tileBody(haloAngle: angle, showHalo: showHalo)
        }
    }

    private func tileBody(haloAngle: Double, showHalo: Bool) -> some View {
        let isDark = colorScheme == .dark
        let outerShape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let plainBg = isDark
            ? Color(red: 16.0 / 255.0, green: 17.0 / 255.0, blue: 22.0 / 255.0)
            : Color(red: 223.0 / 255.0, green: 228.0 / 255.0, blue: 238.0 / 255.0)

        // The overlay has its own buttons (Cancel, Reconnect), so the picture is not a Button itself.
        return GeometryReader { geo in
            let fit = HubStageFit.compute(
                fw: geo.size.width,
                fh: geo.size.height,
                pw: Int(model.streamSize.width),
                ph: Int(model.streamSize.height),
                outerR: radius
            )
            let isTray = showHalo && fit.hasStage

            ZStack {
                plainBg

                // Universal Liquid Glass Stage tray when the remote display aspect differs >4%.
                if isTray {
                    liquidGlassStageBackdrop(isDark: isDark, haloAngle: haloAngle)
                        .transition(.opacity)
                }

                HubPreview(model: model, streamSize: model.streamSize, active: model.layer == .hub, outerRadius: radius)
                    .accessibilityHidden(true)

                // VoiceOver's element for the picture; taps are handled on the whole tile below.
                Color.clear
                    .contentShape(Rectangle())
                    .accessibilityElement()
                    .accessibilityLabel(model.tr("电脑桌面预览", "Desktop preview"))
                    .accessibilityHint(model.tr("进入全屏控制整个桌面", "Enter fullscreen to control desktop"))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHidden(!isLive)
                    .accessibilityAction { if isLive { model.enterFullscreen() } }

                if showOverlay {
                    overlay
                        .transition(.opacity)
                }
            }
            .animation(Theme.Motion.fade, value: isTray)
        }
        .clipShape(outerShape)
        .background {
            if showHalo {
                let sweep = AngularGradient(
                    colors: Self.ambientHaloColors,
                    center: .center,
                    angle: .degrees(haloAngle)
                )
                ZStack {
                    outerShape
                        .stroke(sweep, lineWidth: 38)
                        .blur(radius: 62)
                        .opacity(isDark ? 0.36 : 0.28)
                    outerShape
                        .stroke(sweep, lineWidth: 24)
                        .blur(radius: 36)
                        .opacity(isDark ? 0.52 : 0.40)
                    outerShape
                        .stroke(sweep, lineWidth: 12)
                        .blur(radius: 18)
                        .opacity(isDark ? 0.66 : 0.52)
                    outerShape
                        .stroke(sweep, lineWidth: 5)
                        .blur(radius: 8)
                        .opacity(isDark ? 0.72 : 0.58)
                }
                .allowsHitTesting(false)
            }
        }
        .overlay {
            if showHalo {
                outerShape
                    .strokeBorder(
                        AngularGradient(
                            colors: Self.ambientHaloColors,
                            center: .center,
                            angle: .degrees(haloAngle)
                        ),
                        lineWidth: 1.5
                    )
                    .opacity(isDark ? 0.68 : 0.52)
                    .allowsHitTesting(false)
            } else {
                outerShape
                    .strokeBorder(
                        isDark ? Color.white.opacity(0.12) : Color(red: 15.0 / 255.0, green: 23.0 / 255.0, blue: 42.0 / 255.0).opacity(0.10),
                        lineWidth: isDark ? 0.75 : 0.5
                    )
                    .allowsHitTesting(false)
            }
        }
        .shadow(
            color: isDark ? Color.black.opacity(0.58) : Color(red: 20.0 / 255.0, green: 32.0 / 255.0, blue: 60.0 / 255.0).opacity(0.24),
            radius: isDark ? 16 : 14,
            y: 6
        )
        // On the whole tile, so the status overlay does not swallow the tap (its own buttons
        // still win); as on Android, a live session opens fullscreen while the picture loads.
        .contentShape(Rectangle())
        .onTapGesture {
            if isLive {
                playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                model.enterFullscreen()
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if isLive && model.hasFirstFrame {
                Button {
                    playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                    model.enterFullscreen()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 11, weight: .semibold))
                        Text(model.tr("进入全屏", "Fullscreen"))
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.white)
                    .padding(.leading, 10)
                    .padding(.trailing, 11)
                    .frame(height: 28)
                    .background(Color(red: 20.0 / 255.0, green: 22.0 / 255.0, blue: 28.0 / 255.0).opacity(0.64), in: Capsule())
                    .overlay { Capsule().strokeBorder(Color.white.opacity(0.24), lineWidth: 0.75) }
                    .shadow(color: .black.opacity(0.30), radius: 8, y: 2)
                    .padding(10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressScaleStyle(pressedScale: 0.92))
                // Same action as the preview itself, which VoiceOver already offers.
                .accessibilityHidden(true)
            }
        }
        .overlay(alignment: .bottom) {
            if isLive && model.hasFirstFrame && !showOverlay,
               model.hintCode == AppModel.lockedHintCode
                || (model.hintCode == AppModel.elevatedHintCode && !model.hintMessage.isEmpty)
            {
                Group {
                    if model.hintCode == AppModel.lockedHintCode {
                        HStack(spacing: 5) {
                            Image(systemName: "lock.fill")
                                .foregroundStyle(.orange)
                            Text(model.tr("已锁屏或正在屏保", "Locked or screensaver"))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }
                    } else {
                        Text(model.hintMessage)
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                    }
                }
                .font(.caption2.weight(.medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .floatingGlass(in: Capsule())
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .animation(Theme.Motion.fade, value: showOverlay)
        .animation(Theme.Motion.fade, value: model.hintCode)
    }

    private func liquidGlassStageBackdrop(isDark: Bool, haloAngle: Double) -> some View {
        let trayFill = isDark
            ? LinearGradient(
                colors: [
                    Color(red: 28.0 / 255.0, green: 30.0 / 255.0, blue: 42.0 / 255.0).opacity(0.72),
                    Color(red: 12.0 / 255.0, green: 13.0 / 255.0, blue: 20.0 / 255.0).opacity(0.84),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            : LinearGradient(
                colors: [
                    Color(red: 226.0 / 255.0, green: 233.0 / 255.0, blue: 245.0 / 255.0).opacity(0.78),
                    Color(red: 235.0 / 255.0, green: 240.0 / 255.0, blue: 248.0 / 255.0).opacity(0.68),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        let topSheen = LinearGradient(
            stops: [
                .init(color: Color.white.opacity(isDark ? 0.11 : 0.34), location: 0.0),
                .init(color: .clear, location: 0.16),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        return ZStack {
            Rectangle().fill(.ultraThinMaterial)
            trayFill
            topSheen
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(
                    AngularGradient(
                        colors: Self.ambientHaloColors,
                        center: .center,
                        angle: .degrees(haloAngle)
                    ),
                    lineWidth: 8
                )
                .blur(radius: 12)
                .opacity(isDark ? 0.17 : 0.13)
        }
        .allowsHitTesting(false)
    }

    private var isLive: Bool { model.phase == .connected && !model.hasNoDisplay }

    private var showOverlay: Bool {
        !isLive || !model.hasFirstFrame || model.hasBlockingHint
    }

    private var overlay: some View {
        ZStack {
            Color(red: 0.05, green: 0.05, blue: 0.063).opacity(0.78)
            VStack(spacing: 10) {
                if model.hasNoDisplay {
                    ViewThatFits(in: .vertical) {
                        noDisplayOverlayContent.fixedSize(horizontal: false, vertical: true)
                        ScrollView { noDisplayOverlayContent }
                    }
                } else {
                    connectionOverlayContent
                }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
            .environment(\.colorScheme, .dark)
        }
    }

    private var noDisplayOverlayContent: some View {
        VStack(spacing: 10) {
            NoDisplayHintContent(model: model)
            Button(action: model.reconnect) {
                Label(model.tr("重新连接", "Reconnect"), systemImage: "arrow.clockwise")
            }
            .glassButtonStyle()
        }
    }

    @ViewBuilder
    private var connectionOverlayContent: some View {
        switch model.phase {
        case .connecting, .waitingConsent:
            ProgressView().tint(.white)
            Text(model.sessionMessage.isEmpty ? model.tr("正在连接…", "Connecting…") : model.sessionMessage)
                .font(.footnote)
                .foregroundStyle(.white)
            Button(model.tr("取消", "Cancel"), action: model.disconnect)
                .glassButtonStyle()
        case .connected:
            if model.hasBlockingHint {
                Text(model.hintMessage)
                    .font(.footnote)
                    .foregroundStyle(.orange)
            } else {
                ProgressView().tint(.white)
                Text(model.tr("正在加载画面…", "Loading video…"))
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
            }
            if model.canCancelDisplaySwitch {
                Button(model.tr("取消切屏", "Cancel display switch"), action: model.disconnect)
                    .glassButtonStyle()
            }
        case .paused:
            Text(model.sessionMessage.isEmpty ? model.tr("等待直连恢复…", "Waiting for direct connection…") : model.sessionMessage)
                .font(.footnote)
                .foregroundStyle(.orange)
            if model.canCancelDisplaySwitch {
                Button(model.tr("取消切屏", "Cancel display switch"), action: model.disconnect)
                    .glassButtonStyle()
            }
        case .disconnected, .error:
            Text(model.sessionMessage.isEmpty ? model.tr("连接已断开", "Disconnected") : model.sessionMessage)
                .font(.footnote)
                .foregroundStyle(model.phase == .error ? Color.red : Color.white.opacity(0.9))
            Button(action: model.reconnect) {
                Label(model.tr("重新连接", "Reconnect"), systemImage: "arrow.clockwise")
            }
            .glassButtonStyle(prominent: true)
            if model.canRetryPrivacyWithOverlay {
                Button(action: model.retryPrivacyWithOverlay) {
                    Label(model.tr("改用黑屏遮罩并重试", "Retry with Black Overlay"), systemImage: "eye.slash")
                }
                .glassButtonStyle()
                .accessibilityHint(model.tr("保留自动隐私，改用黑屏遮罩代替物理熄屏。", "Keep auto-privacy enabled and use an overlay instead of turning off the displays."))
            }
        case .idle:
            EmptyView()
        }
    }
}

/// Floating top banner shown on the hub or fullscreen session when a computer asks to remember this device.
struct RememberRequestBanner: View {
    let device: DeviceItem
    let isChinese: Bool
    let onAgree: () -> Void
    let onRefuse: () -> Void

    private var message: String { MobileUiStrings.devicesIncomingAskTitle(isChinese: isChinese, name: device.displayName) }
    private var subtitle: String {
        isChinese
            ? "同意后双方会保存设备信息，以后可从本设备发起连接（是否免确认由电脑端设置决定）"
            : "Both devices will save each other so you can connect later (confirmation depends on host settings)"
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(message)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: onRefuse) {
                Text(MobileUiStrings.devicesRememberDecline(isChinese: isChinese)).frame(minHeight: Theme.Size.hit)
            }
            .font(.subheadline.weight(.medium))
            .buttonStyle(.bordered)

            Button(action: onAgree) {
                Text(MobileUiStrings.devicesRememberAccept(isChinese: isChinese)).frame(minHeight: Theme.Size.hit)
            }
            .font(.subheadline.weight(.medium))
            .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: 520)
        .floatingGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .contain)
        .onAppear {
            UIAccessibility.post(notification: .announcement, argument: "\(message)。\(subtitle)")
        }
    }
}
