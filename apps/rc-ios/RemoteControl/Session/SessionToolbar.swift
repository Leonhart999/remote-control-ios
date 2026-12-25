import SwiftUI
import UIKit

/// Screen bezel edge that the floating fullscreen capsule can snap to.
enum CapsuleSnapEdge: String {
    case top
    case bottom
    case left
    case right

    var isVertical: Bool {
        self == .left || self == .right
    }

    var bezelAnchor: UnitPoint {
        switch self {
        case .top: return .top
        case .bottom: return .bottom
        case .left: return .leading
        case .right: return .trailing
        }
    }

    func slideOffset(distance: CGFloat) -> CGSize {
        switch self {
        case .top: return CGSize(width: 0, height: -distance)
        case .bottom: return CGSize(width: 0, height: distance)
        case .left: return CGSize(width: -distance, height: 0)
        case .right: return CGSize(width: distance, height: 0)
        }
    }
}

private struct CapsuleMeasuredSizeKey: PreferenceKey {
    static let defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let next = nextValue()
        if next.width > 0 && next.height > 0 {
            value = next
        }
    }
}

/// Exact Android `FullscreenToolbar.kt` spring & timing constants (mass = 1, damping = 2 * ζ * sqrt(k)).
private enum CapsuleMotion {
    /// Release settle spring: `spring(dampingRatio = 1.0, stiffness = 200)` (`DampingRatioNoBouncy`, `StiffnessMediumLow`).
    static let settleSpring = Animation.interpolatingSpring(mass: 1, stiffness: 200, damping: 28.28)
    /// Capsule expand out of bezel: `spring(dampingRatio = 0.76, stiffness = 420)`.
    static let expandSpring = Animation.interpolatingSpring(mass: 1, stiffness: 420, damping: 31.15)
    /// Capsule collapse into bezel: `spring(dampingRatio = 0.92, stiffness = 460)`.
    static let collapseSpring = Animation.interpolatingSpring(mass: 1, stiffness: 460, damping: 39.46)
    /// Edge grabber tab slide: `spring(dampingRatio = 0.84, stiffness = 480)`.
    static let tabSpring = Animation.interpolatingSpring(mass: 1, stiffness: 480, damping: 36.81)
    /// Capsule size preset scale: `spring(dampingRatio = 0.82, stiffness = 420)`.
    static let sizeSpring = Animation.interpolatingSpring(mass: 1, stiffness: 420, damping: 33.61)
    /// Press-in compress (`tween(70)`) and release bounce (`spring(dampingRatio = 0.66, stiffness = 460)`).
    static let pressIn = Animation.easeOut(duration: 0.07)
    static let pressRelease = Animation.interpolatingSpring(mass: 1, stiffness: 460, damping: 28.31)
    /// Idle-dim opacity fade (`tween(220)`).
    static let dimFade = Animation.easeInOut(duration: 0.22)
    /// Specular rim & top sheen energy fade (`tween(280)`).
    static let rimFade = Animation.easeInOut(duration: 0.28)
    /// Active Liquid Lens fade (`tween(180)`).
    static let lensFade = Animation.easeInOut(duration: 0.18)
    /// Edge grabber secondary dim (`tween(420)` after `1.4s`).
    static let tabDimFade = Animation.easeInOut(duration: 0.42)
}

/// Directional bezel tuck-in / spring-out transition matching Android `FullscreenToolbar.kt`
/// (`fadeIn/Out + scaleIn/Out(anchor = capOrigin) + slideIn/Out`).
private struct BezelMorphModifier: ViewModifier {
    let active: Bool
    let scale: CGFloat
    let anchor: UnitPoint
    let offset: CGSize

    func body(content: Content) -> some View {
        content
            .scaleEffect(active ? scale : 1.0, anchor: anchor)
            .offset(x: active ? offset.width : 0, y: active ? offset.height : 0)
            .opacity(active ? 0 : 1)
    }
}

private extension AnyTransition {
    static func bezelDock(edge: CapsuleSnapEdge, scale: CGFloat, slideDistance: CGFloat) -> AnyTransition {
        .modifier(
            active: BezelMorphModifier(
                active: true,
                scale: scale,
                anchor: edge.bezelAnchor,
                offset: edge.slideOffset(distance: slideDistance)
            ),
            identity: BezelMorphModifier(
                active: false,
                scale: 1.0,
                anchor: edge.bezelAnchor,
                offset: .zero
            )
        )
    }
}

/// Rounded edge grabber shape compatible with iOS 16+ (only the two inner corners away from the bezel are rounded).
private struct EdgeGrabberShape: InsettableShape {
    let edge: CapsuleSnapEdge
    var cornerRadius: CGFloat = 6
    var insetAmount: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let insetRect = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let corners: UIRectCorner
        switch edge {
        case .top: corners = [.bottomLeft, .bottomRight]
        case .bottom: corners = [.topLeft, .topRight]
        case .left: corners = [.topRight, .bottomRight]
        case .right: corners = [.topLeft, .bottomLeft]
        }
        let bezier = UIBezierPath(
            roundedRect: insetRect,
            byRoundingCorners: corners,
            cornerRadii: CGSize(width: cornerRadius, height: cornerRadius)
        )
        return Path(bezier.cgPath)
    }

    func inset(by amount: CGFloat) -> EdgeGrabberShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }
}

/// Fullscreen floating capsule overlay with 4-edge long-press drag-to-reposition, persisted
/// portrait/landscape coordinates & orientation (`@AppStorage`), bezel dock preview hairline,
/// and edge auto-hide dark obsidian grabber tab.
struct FloatingCapsuleOverlay: View {
    static let edgeAutoHideStorageKey = "capsuleEdgeAutoHide"

    @ObservedObject var model: AppModel
    @ObservedObject var screen: ScreenController
    let keyBarOpen: Bool
    let controlCenterOpen: Bool
    let dimmed: Bool
    let isStreaming: Bool
    let onTouch: () -> Void
    let onUndim: () -> Void
    let onKeyboard: () -> Void
    let onRotate: () -> Void
    let onToggleControlCenter: () -> Void

    @AppStorage(Self.edgeAutoHideStorageKey) private var edgeAutoHide = false

    // Portrait persisted placement (default: bottom-center horizontal).
    @AppStorage("rc_capsule_port_nx") private var portNx: Double = 0.5
    @AppStorage("rc_capsule_port_ny") private var portNy: Double = 1.0
    @AppStorage("rc_capsule_port_vert") private var portVertical: Bool = false

    // Landscape persisted placement (default: left-center vertical).
    @AppStorage("rc_capsule_land_nx") private var landNx: Double = 0.0
    @AppStorage("rc_capsule_land_ny") private var landNy: Double = 0.5
    @AppStorage("rc_capsule_land_vert") private var landVertical: Bool = true

    @State private var measuredSize: CGSize = .zero
    @State private var isDragging = false
    @State private var dragStartTopLeft: CGPoint = .zero
    @State private var dragStartFinger: CGPoint = .zero
    @State private var dragCurrentTopLeft: CGPoint = .zero
    @State private var dragCurrentFinger: CGPoint = .zero
    @State private var previewSnapEdge: CapsuleSnapEdge?
    @State private var lastDockedEdge: CapsuleSnapEdge = .top
    @State private var tabDimmed = false
    @State private var tabDimWork: DispatchWorkItem?
    @GestureState private var dragGestureActive = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let screenW = max(geo.size.width, 1)
            let screenH = max(geo.size.height, 1)
            let isLandscape = screenW > screenH
            let safe = geo.safeAreaInsets
            let leftSafe = max(safe.leading, 4)
            let rightSafe = max(safe.trailing, 4)
            let topSafe = max(safe.top, 6)
            let bottomSafe = max(safe.bottom, 6)

            let nx = CGFloat(isLandscape ? landNx : portNx)
            let ny = CGFloat(isLandscape ? landNy : portNy)
            let isVertCap = isLandscape ? landVertical : portVertical

            let capW = max(measuredSize.width, 42)
            let capH = max(measuredSize.height, isLandscape ? 34 : 38)
            let maxCapX = max(leftSafe, screenW - capW - rightSafe)
            let maxCapY = max(topSafe, screenH - capH - bottomSafe)
            let baseX = min(max(nx * screenW - capW / 2, leftSafe), maxCapX)
            let baseY = min(max(ny * screenH - capH / 2, topSafe), maxCapY)
            let curPos = isDragging ? dragCurrentTopLeft : CGPoint(x: baseX, y: baseY)

            let dockedEdge = resolveDockedEdge(nx: nx, ny: ny, isVertical: isVertCap)
            let activeEdge = dockedEdge ?? lastDockedEdge
            let isCollapsedEdgePill = edgeAutoHide
                && dockedEdge != nil
                && dimmed
                && !isDragging
                && !controlCenterOpen
                && !keyBarOpen

            ZStack(alignment: .topLeading) {
                if isDragging, let snap = previewSnapEdge {
                    bezelDockGuide(
                        edge: snap,
                        dragPos: dragCurrentTopLeft,
                        capW: capW,
                        capH: capH,
                        screenW: screenW,
                        screenH: screenH,
                        leftSafe: leftSafe,
                        rightSafe: rightSafe,
                        topSafe: topSafe,
                        bottomSafe: bottomSafe
                    )
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }

                if isCollapsedEdgePill {
                    edgeGrabberTab(
                        edge: activeEdge,
                        nx: nx,
                        ny: ny,
                        screenW: screenW,
                        screenH: screenH,
                        leftSafe: leftSafe,
                        rightSafe: rightSafe,
                        topSafe: topSafe,
                        bottomSafe: bottomSafe
                    )
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .asymmetric(
                                insertion: .bezelDock(edge: activeEdge, scale: 0.65, slideDistance: 16)
                                    .animation(CapsuleMotion.tabSpring.delay(0.09)),
                                removal: .bezelDock(edge: activeEdge, scale: 0.65, slideDistance: 16)
                                    .animation(.easeOut(duration: 0.12))
                            )
                    )
                } else {
                    SessionToolbar(
                        model: model,
                        screen: screen,
                        keyBarOpen: keyBarOpen,
                        controlCenterOpen: controlCenterOpen,
                        dimmed: dimmed,
                        isStreaming: isStreaming,
                        isVertical: isVertCap,
                        isDragging: isDragging,
                        onTouch: onTouch,
                        onKeyboard: onKeyboard,
                        onRotate: onRotate,
                        onToggleControlCenter: onToggleControlCenter
                    )
                    .background {
                        GeometryReader { proxy in
                            Color.clear.preference(key: CapsuleMeasuredSizeKey.self, value: proxy.size)
                        }
                    }
                    .scaleEffect(isDragging ? 1.05 : 1.0)
                    .animation(reduceMotion ? CapsuleMotion.dimFade : CapsuleMotion.expandSpring, value: isDragging)
                    .simultaneousGesture(
                        capsuleLongPressDragGesture(
                            basePos: CGPoint(x: baseX, y: baseY),
                            capW: capW,
                            capH: capH,
                            screenW: screenW,
                            screenH: screenH,
                            leftSafe: leftSafe,
                            rightSafe: rightSafe,
                            topSafe: topSafe,
                            bottomSafe: bottomSafe,
                            isLandscape: isLandscape
                        )
                    )
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .asymmetric(
                                insertion: .bezelDock(edge: activeEdge, scale: 0.72, slideDistance: 28),
                                removal: .bezelDock(edge: activeEdge, scale: 0.72, slideDistance: 28)
                            )
                    )
                    .offset(x: curPos.x, y: curPos.y)
                    .animation(isDragging ? nil : (reduceMotion ? CapsuleMotion.dimFade : CapsuleMotion.settleSpring), value: baseX)
                    .animation(isDragging ? nil : (reduceMotion ? CapsuleMotion.dimFade : CapsuleMotion.settleSpring), value: baseY)
                    .animation(isDragging ? nil : (reduceMotion ? CapsuleMotion.dimFade : CapsuleMotion.settleSpring), value: isVertCap)
                }
            }
            .frame(width: screenW, height: screenH, alignment: .topLeading)
            .animation(
                reduceMotion
                    ? CapsuleMotion.dimFade
                    : (isCollapsedEdgePill ? CapsuleMotion.collapseSpring : CapsuleMotion.expandSpring),
                value: isCollapsedEdgePill
            )
            .onPreferenceChange(CapsuleMeasuredSizeKey.self) { measuredSize = $0 }
            .onChange(of: dockedEdge) { next in
                if let next { lastDockedEdge = next }
            }
            .onChange(of: isCollapsedEdgePill) { collapsed in
                tabDimWork?.cancel()
                tabDimWork = nil
                if collapsed {
                    tabDimmed = false
                    let work = DispatchWorkItem { tabDimmed = true }
                    tabDimWork = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: work)
                } else {
                    tabDimmed = false
                }
            }
            .onChange(of: dragGestureActive) { active in
                if !active && isDragging {
                    endDrag(
                        capW: capW,
                        capH: capH,
                        screenW: screenW,
                        screenH: screenH,
                        leftSafe: leftSafe,
                        rightSafe: rightSafe,
                        topSafe: topSafe,
                        bottomSafe: bottomSafe,
                        isLandscape: isLandscape
                    )
                }
            }
            .onDisappear {
                tabDimWork?.cancel()
                tabDimWork = nil
            }
        }
        .ignoresSafeArea()
    }

    // MARK: - Edge Snapping & Drag

    private func resolveDockedEdge(nx: CGFloat, ny: CGFloat, isVertical: Bool) -> CapsuleSnapEdge? {
        // endDrag writes exact 0/1 on the snapped axis, never for a free center.
        if isVertical { return nx == 0 ? .left : (nx == 1 ? .right : nil) }
        return ny == 0 ? .top : (ny == 1 ? .bottom : nil)
    }

    private func detectSnapEdge(
        fingerX: CGFloat,
        fingerY: CGFloat,
        capX: CGFloat,
        capY: CGFloat,
        capW: CGFloat,
        capH: CGFloat,
        screenW: CGFloat,
        screenH: CGFloat,
        leftSafe: CGFloat,
        rightSafe: CGFloat,
        topSafe: CGFloat,
        bottomSafe: CGFloat
    ) -> CapsuleSnapEdge? {
        let topBottomBand: CGFloat = 22
        let topBottomCapProximity: CGFloat = 10
        let sideVerticalGuard: CGFloat = 36
        let sideFingerThreshold: CGFloat = 48
        let sideCapProximity: CGFloat = 14

        if fingerY <= topSafe + topBottomBand || capY <= topSafe + topBottomCapProximity {
            return .top
        }
        if fingerY >= screenH - bottomSafe - topBottomBand || (capY + capH) >= screenH - bottomSafe - topBottomCapProximity {
            return .bottom
        }
        if fingerY > topSafe + sideVerticalGuard && fingerY < screenH - bottomSafe - sideVerticalGuard {
            if capX <= leftSafe + sideCapProximity || fingerX <= leftSafe + sideFingerThreshold {
                return .left
            }
            if (capX + capW) >= screenW - rightSafe - sideCapProximity || fingerX >= screenW - rightSafe - sideFingerThreshold {
                return .right
            }
        }
        return nil
    }

    private func capsuleLongPressDragGesture(
        basePos: CGPoint,
        capW: CGFloat,
        capH: CGFloat,
        screenW: CGFloat,
        screenH: CGFloat,
        leftSafe: CGFloat,
        rightSafe: CGFloat,
        topSafe: CGFloat,
        bottomSafe: CGFloat,
        isLandscape: Bool
    ) -> some Gesture {
        LongPressGesture(minimumDuration: 0.35)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
            .updating($dragGestureActive) { _, state, _ in state = true }
            .onChanged { value in
                switch value {
                case .first(true):
                    break
                case .second(true, let drag):
                    guard let drag else { return }
                    let maxCapX = max(leftSafe, screenW - capW - rightSafe)
                    let maxCapY = max(topSafe, screenH - capH - bottomSafe)
                    if !isDragging {
                        onTouch()
                        let clampedStart = CGPoint(
                            x: min(max(basePos.x, leftSafe), maxCapX),
                            y: min(max(basePos.y, topSafe), maxCapY)
                        )
                        dragStartTopLeft = clampedStart
                        dragStartFinger = drag.startLocation
                        dragCurrentTopLeft = clampedStart
                        dragCurrentFinger = drag.location
                        isDragging = true
                        previewSnapEdge = nil
                        playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .medium)
                    }
                    dragCurrentFinger = drag.location
                    let nextX = min(max(dragStartTopLeft.x + (drag.location.x - dragStartFinger.x), leftSafe), maxCapX)
                    let nextY = min(max(dragStartTopLeft.y + (drag.location.y - dragStartFinger.y), topSafe), maxCapY)
                    dragCurrentTopLeft = CGPoint(x: nextX, y: nextY)
                    previewSnapEdge = detectSnapEdge(
                        fingerX: drag.location.x,
                        fingerY: drag.location.y,
                        capX: nextX,
                        capY: nextY,
                        capW: capW,
                        capH: capH,
                        screenW: screenW,
                        screenH: screenH,
                        leftSafe: leftSafe,
                        rightSafe: rightSafe,
                        topSafe: topSafe,
                        bottomSafe: bottomSafe
                    )
                default:
                    break
                }
            }
            .onEnded { _ in
                endDrag(
                    capW: capW,
                    capH: capH,
                    screenW: screenW,
                    screenH: screenH,
                    leftSafe: leftSafe,
                    rightSafe: rightSafe,
                    topSafe: topSafe,
                    bottomSafe: bottomSafe,
                    isLandscape: isLandscape
                )
            }
    }

    private func endDrag(
        capW: CGFloat,
        capH: CGFloat,
        screenW: CGFloat,
        screenH: CGFloat,
        leftSafe: CGFloat,
        rightSafe: CGFloat,
        topSafe: CGFloat,
        bottomSafe: CGFloat,
        isLandscape: Bool
    ) {
        guard isDragging else { return }
        let maxCapX = max(leftSafe, screenW - capW - rightSafe)
        let maxCapY = max(topSafe, screenH - capH - bottomSafe)
        let finalX = min(max(dragCurrentTopLeft.x, leftSafe), maxCapX)
        let finalY = min(max(dragCurrentTopLeft.y, topSafe), maxCapY)
        let edge = detectSnapEdge(
            fingerX: dragCurrentFinger.x,
            fingerY: dragCurrentFinger.y,
            capX: finalX,
            capY: finalY,
            capW: capW,
            capH: capH,
            screenW: screenW,
            screenH: screenH,
            leftSafe: leftSafe,
            rightSafe: rightSafe,
            topSafe: topSafe,
            bottomSafe: bottomSafe
        )

        var nextNx = Double(min(max((finalX + capW / 2) / screenW, 0), 1))
        var nextNy = Double(min(max((finalY + capH / 2) / screenH, 0), 1))
        var nextVert = isLandscape ? landVertical : portVertical

        switch edge {
        case .left:
            nextNx = 0.0
            nextVert = true
        case .right:
            nextNx = 1.0
            nextVert = true
        case .top:
            nextNy = 0.0
            nextVert = false
        case .bottom:
            nextNy = 1.0
            nextVert = false
        case nil:
            break
        }

        if isLandscape {
            landNx = nextNx
            landNy = nextNy
            landVertical = nextVert
        } else {
            portNx = nextNx
            portNy = nextNy
            portVertical = nextVert
        }

        isDragging = false
        previewSnapEdge = nil
    }

    // MARK: - Bezel Dock Preview & Edge Auto-Hide Grabber

    @ViewBuilder
    private func bezelDockGuide(
        edge: CapsuleSnapEdge,
        dragPos: CGPoint,
        capW: CGFloat,
        capH: CGFloat,
        screenW: CGFloat,
        screenH: CGFloat,
        leftSafe: CGFloat,
        rightSafe: CGFloat,
        topSafe: CGFloat,
        bottomSafe: CGFloat
    ) -> some View {
        let guideLen: CGFloat = 128
        let guideThick: CGFloat = 3.5
        let guidePad: CGFloat = 3
        let isVert = edge.isVertical
        let gx = min(max(dragPos.x + capW / 2 - guideLen / 2, leftSafe), max(leftSafe, screenW - guideLen - rightSafe))
        let gy = min(max(dragPos.y + capH / 2 - guideLen / 2, topSafe), max(topSafe, screenH - guideLen - bottomSafe))

        let pos: CGPoint = {
            switch edge {
            case .left: return CGPoint(x: guidePad, y: gy)
            case .right: return CGPoint(x: screenW - guideThick - guidePad, y: gy)
            case .top: return CGPoint(x: gx, y: guidePad)
            case .bottom: return CGPoint(x: gx, y: screenH - guideThick - guidePad)
            }
        }()

        Capsule()
            .fill(Color(red: 28.0 / 255.0, green: 28.0 / 255.0, blue: 30.0 / 255.0).opacity(61.0 / 255.0))
            .overlay {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(40.0 / 255.0),
                                Color.white.opacity(112.0 / 255.0),
                                Color.white.opacity(40.0 / 255.0),
                            ],
                            startPoint: isVert ? .top : .leading,
                            endPoint: isVert ? .bottom : .trailing
                        )
                    )
            }
            .overlay {
                Capsule()
                    .strokeBorder(Color.white.opacity(128.0 / 255.0), lineWidth: 0.5)
            }
            .frame(width: isVert ? guideThick : guideLen, height: isVert ? guideLen : guideThick)
            .offset(x: pos.x, y: pos.y)
    }

    @ViewBuilder
    private func edgeGrabberTab(
        edge: CapsuleSnapEdge,
        nx: CGFloat,
        ny: CGFloat,
        screenW: CGFloat,
        screenH: CGFloat,
        leftSafe: CGFloat,
        rightSafe: CGFloat,
        topSafe: CGFloat,
        bottomSafe: CGFloat
    ) -> some View {
        let sz = model.feedbackPrefs.capsuleSize.scale
        let isVert = edge.isVertical
        let hitLen = max(104 * sz, 84)
        let hitW: CGFloat = isVert ? 36 : hitLen
        let hitH: CGFloat = isVert ? hitLen : 36
        let tabThick: CGFloat = 6 * sz
        let tabLen: CGFloat = 64 * sz
        let coreThick: CGFloat = 2.5 * sz
        let coreLen: CGFloat = 44 * sz

        let pillX: CGFloat = {
            switch edge {
            case .left: return 0
            case .right: return max(0, screenW - hitW)
            case .top, .bottom:
                return min(max(nx * screenW - hitW / 2, leftSafe), max(leftSafe, screenW - hitW - rightSafe))
            }
        }()
        let pillY: CGFloat = {
            switch edge {
            case .top: return 0
            case .bottom: return max(0, screenH - hitH)
            case .left, .right:
                return min(max(ny * screenH - hitH / 2, topSafe), max(topSafe, screenH - hitH - bottomSafe))
            }
        }()
        let alignment: Alignment = {
            switch edge {
            case .left: return .leading
            case .right: return .trailing
            case .top: return .top
            case .bottom: return .bottom
            }
        }()

        let shape = EdgeGrabberShape(edge: edge, cornerRadius: 6)

        Button {
            playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
            onUndim()
        } label: {
            ZStack(alignment: alignment) {
                Color.clear
                    .frame(width: hitW, height: hitH)
                ZStack {
                    shape
                        .fill(Color(red: 22.0 / 255.0, green: 25.0 / 255.0, blue: 34.0 / 255.0).opacity(153.0 / 255.0))
                    shape
                        .strokeBorder(Color.white.opacity(56.0 / 255.0), lineWidth: 0.5)
                    Capsule()
                        .fill(Color(red: 242.0 / 255.0, green: 242.0 / 255.0, blue: 247.0 / 255.0).opacity(217.0 / 255.0))
                        .frame(width: isVert ? coreThick : coreLen, height: isVert ? coreLen : coreThick)
                }
                .frame(width: isVert ? tabThick : tabLen, height: isVert ? tabLen : tabThick)
                .opacity(tabDimmed ? 0.72 : 0.94)
                .animation(CapsuleMotion.tabDimFade, value: tabDimmed)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .offset(x: pillX, y: pillY)
        .accessibilityLabel(model.tr("展开工具栏", "Expand toolbar"))
    }
}

/// Tactile press-in scale bounce (`0.90x`) matching Android `Modifier.liquidPress(pressedScale = 0.9f)`.
private struct CapsuleLiquidPressStyle: ButtonStyle {
    let disabled: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed && !disabled && !reduceMotion
        configuration.label
            .scaleEffect(pressed ? 0.90 : 1.0)
            .animation(pressed ? CapsuleMotion.pressIn : CapsuleMotion.pressRelease, value: pressed)
    }
}

/// Minimalist rounded 90-degree left chevron matching Android `BackArrowIcon` (`DesignSystem.kt`).
private struct CapsuleBackChevronIcon: View {
    let size: CGFloat
    let strokeWidth: CGFloat

    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: size * 0.64, y: size * 0.19))
            path.addLine(to: CGPoint(x: size * 0.33, y: size * 0.50))
            path.addLine(to: CGPoint(x: size * 0.64, y: size * 0.81))
        }
        .stroke(style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round, lineJoin: .round))
        .frame(width: size, height: size)
    }
}

/// Exact Android `FullscreenToolbar.kt` dark obsidian glass & Liquid Lens gradients.
private enum CapsuleSurfaceTokens {
    /// Inner meniscus rim (`capsuleInnerMeniscus`: 1pt inset, awake only).
    static let innerMeniscus = LinearGradient(
        stops: [
            .init(color: Color.white.opacity(51.0 / 255.0), location: 0.00),
            .init(color: Color.clear, location: 0.22),
            .init(color: Color.clear, location: 0.78),
            .init(color: Color.white.opacity(20.0 / 255.0), location: 1.00),
        ],
        startPoint: .top,
        endPoint: .bottom
    )

    /// Elevated specular rim while dragging (`dragGlassRim`).
    static let dragRim = LinearGradient(
        colors: [
            Color.white.opacity(122.0 / 255.0),
            Color.white.opacity(46.0 / 255.0),
        ],
        startPoint: .top,
        endPoint: .bottom
    )

    /// Active Liquid Lens cool-white body (`CapsuleLensFill`).
    static let lensFill = LinearGradient(
        stops: [
            .init(color: Color.white.opacity(71.0 / 255.0), location: 0.00),
            .init(color: Color.white.opacity(38.0 / 255.0), location: 0.55),
            .init(color: Color.white.opacity(28.0 / 255.0), location: 1.00),
        ],
        startPoint: .top,
        endPoint: .bottom
    )

    /// Active Liquid Lens ice-blue accent glow (`CapsuleLensAccentGlow`).
    static let lensAccentGlow = LinearGradient(
        colors: [
            Color(red: 77.0 / 255.0, green: 163.0 / 255.0, blue: 255.0 / 255.0).opacity(56.0 / 255.0),
            Color(red: 10.0 / 255.0, green: 132.0 / 255.0, blue: 255.0 / 255.0).opacity(43.0 / 255.0),
        ],
        startPoint: .top,
        endPoint: .bottom
    )

    /// Active Liquid Lens specular rim (`CapsuleLensRim`, 0.9pt).
    static let lensRim = LinearGradient(
        stops: [
            .init(color: Color.white.opacity(194.0 / 255.0), location: 0.00),
            .init(color: Color(red: 120.0 / 255.0, green: 188.0 / 255.0, blue: 255.0 / 255.0).opacity(82.0 / 255.0), location: 0.42),
            .init(color: Color.white.opacity(59.0 / 255.0), location: 1.00),
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

/// Unified dark obsidian frosted-glass floating capsule over the remote screen — 1:1 port of
/// Android `FullscreenToolbar.kt` across all iOS versions (including iOS 26, never split into
/// separate circular balls). Controls: back to hub, touch mode, zoom reset (when zoomed),
/// keyboard, standalone rotate (`ScreenRotationIcon`), and the control center toggle.
struct SessionToolbar: View {
    @ObservedObject var model: AppModel
    @ObservedObject var screen: ScreenController
    let keyBarOpen: Bool
    let controlCenterOpen: Bool
    let dimmed: Bool
    let isStreaming: Bool
    var isVertical: Bool = false
    var isDragging: Bool = false
    let onTouch: () -> Void
    let onKeyboard: () -> Void
    let onRotate: () -> Void
    let onToggleControlCenter: () -> Void

    @Environment(\.accessibilityShowButtonShapes) private var showButtonShapes
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(GlassTranslucency.storageKey) private var glassTranslucency = GlassTranslucency.defaultValue
    @AppStorage(GlassBlur.storageKey) private var glassBlur = GlassBlur.defaultValue

    private var isIdleDimmed: Bool { dimmed && !isDragging && !keyBarOpen && !controlCenterOpen }
    private var isAwake: Bool { !isIdleDimmed }
    private var sz: CGFloat { model.feedbackPrefs.capsuleSize.scale }
    private var slotSize: CGFloat { 26 * sz }
    private var icon15Size: CGFloat { 15 * sz }
    private var icon16Size: CGFloat { 16 * sz }
    private var rotateIconFontSize: CGFloat { icon15Size }
    private var backStrokeWidth: CGFloat { 1.85 * sz }
    private var trackThickness: CGFloat { 34 * sz }
    private var trackPadding: CGFloat { 5 * sz }
    private var itemGap: CGFloat { 3 * sz }
    private var dividerLength: CGFloat { 15 * sz }

    var body: some View {
        orientedStack(spacing: itemGap) {
            backButton
            divider
            touchModeButton
            if screen.zoomed {
                resetZoomButton
            }
            divider
            keyboardButton
            rotateButton
            moreMenu
        }
        .foregroundStyle(Theme.AirGlass.capsuleIdleInk)
        .padding(isVertical ? .vertical : .horizontal, trackPadding)
        .frame(
            width: isVertical ? trackThickness : nil,
            height: isVertical ? nil : trackThickness
        )
        .background {
            ZStack {
                ContinuousGlassBlur(blur: glassBlur, style: .systemUltraThinMaterialDark)
                    .clipShape(Capsule())
                Capsule().fill(Theme.AirGlass.capsuleFill(translucency: glassTranslucency))
                Capsule().fill(Theme.AirGlass.capsuleTopSheen)
                    .opacity(isAwake ? 1 : 0)
            }
        }
        .overlay {
            Capsule()
                .inset(by: 1.0)
                .stroke(CapsuleSurfaceTokens.innerMeniscus, lineWidth: 1.0)
                .opacity(isAwake ? 1 : 0)
                .allowsHitTesting(false)
        }
        .overlay {
            Capsule()
                .strokeBorder(Theme.AirGlass.capsuleDimmedRim, lineWidth: 0.65)
                .opacity(isAwake ? 0 : 1)
                .allowsHitTesting(false)
        }
        .overlay {
            Capsule()
                .strokeBorder(
                    isDragging ? CapsuleSurfaceTokens.dragRim : Theme.AirGlass.capsuleAwakeRim,
                    lineWidth: 1.0
                )
                .opacity(isAwake ? 1 : 0)
                .allowsHitTesting(false)
        }
        .overlay {
            if showButtonShapes {
                Capsule()
                    .strokeBorder(Color.white.opacity(0.6), lineWidth: 1.0)
                    .allowsHitTesting(false)
            }
        }
        .clipShape(Capsule())
        .shadow(
            color: Color.black.opacity(isDragging ? 0.42 : (isIdleDimmed ? 0.24 : 0.36)),
            radius: isDragging ? 18 : 12,
            y: isDragging ? 8 : 5
        )
        // The controls have fixed scaled frames, so cap the glyph size at large text sizes.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .opacity(isIdleDimmed ? 0.78 : 1.0)
        .animation(CapsuleMotion.dimFade, value: isIdleDimmed)
        .animation(CapsuleMotion.rimFade, value: isAwake)
        .animation(reduceMotion ? CapsuleMotion.dimFade : CapsuleMotion.sizeSpring, value: sz)
        .environment(\.colorScheme, .dark)
    }

    // MARK: - Layout Helpers

    @ViewBuilder
    private func orientedStack<Content: View>(spacing: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        if isVertical {
            VStack(alignment: .center, spacing: spacing) { content() }
        } else {
            HStack(alignment: .center, spacing: spacing) { content() }
        }
    }

    @ViewBuilder
    private func activeLensCircle(active: Bool) -> some View {
        Circle()
            .fill(CapsuleSurfaceTokens.lensFill)
            .overlay {
                Circle().fill(CapsuleSurfaceTokens.lensAccentGlow)
            }
            .overlay {
                Circle().strokeBorder(CapsuleSurfaceTokens.lensRim, lineWidth: 0.9)
            }
            .opacity(active ? 1 : 0)
            .animation(CapsuleMotion.lensFade, value: active)
            .allowsHitTesting(false)
    }

    // MARK: - Controls

    private var backButton: some View {
        Button {
            guard !isDragging else { return }
            playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
            onTouch()
            model.returnToHub()
        } label: {
            CapsuleBackChevronIcon(size: icon15Size, strokeWidth: backStrokeWidth)
                .foregroundStyle(Theme.AirGlass.capsuleIdleInk)
                .frame(width: slotSize, height: slotSize)
                .contentShape(Circle())
        }
        .buttonStyle(CapsuleLiquidPressStyle(disabled: isDragging))
        .accessibilityLabel(model.canCancelDisplaySwitch ? model.tr("取消切换显示器", "Cancel Display Switch") : model.tr("返回桌面预览", "Back to Desktop Preview"))
        .accessibilityHint(model.canCancelDisplaySwitch ? model.tr("取消连接并返回电脑列表", "Cancel the connection and return to the computer list") : model.tr("保持连接，回到桌面预览和窗口列表", "Stay connected and return to the desktop preview and window list"))
    }

    private var touchModeButton: some View {
        Button(action: toggleTouchMode) {
            iconLabel(touchModeName, systemImage: touchModeSymbol, size: icon16Size)
                .foregroundStyle(Theme.AirGlass.capsuleIdleInk)
        }
        .buttonStyle(CapsuleLiquidPressStyle(disabled: isDragging))
        .accessibilityLabel(model.tr("触控模式", "Touch Mode"))
        .accessibilityValue(touchModeName)
        .accessibilityHint(touchModeHint)
    }

    private var resetZoomButton: some View {
        ZoomResetControl(
            badge: screen.zoomBadge,
            tr: model.tr,
            scale: sz,
            isVertical: isVertical,
            isDragging: isDragging,
            action: resetZoom
        )
        .disabled(!screen.zoomed)
    }

    private var keyboardButton: some View {
        Button {
            guard !isDragging else { return }
            playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
            onTouch()
            onKeyboard()
        } label: {
            iconLabel(
                MobileUiStrings.sessionFsKeyboard(isChinese: !model.isEnglish),
                systemImage: keyBarOpen ? "keyboard.chevron.compact.down" : "keyboard",
                size: icon15Size,
                active: keyBarOpen
            )
            .foregroundStyle(keyBarOpen ? Theme.AirGlass.capsuleActiveInk : Theme.AirGlass.capsuleIdleInk)
            .background { activeLensCircle(active: keyBarOpen) }
        }
        .buttonStyle(CapsuleLiquidPressStyle(disabled: isDragging || !isStreaming))
        .disabled(!isStreaming)
        .accessibilityAddTraits(keyBarOpen ? .isSelected : [])
        .accessibilityHint(keyBarOpen ? model.tr("收起键盘栏", "Close the keyboard bar") : model.tr("打开快捷键、文字输入和电脑键盘", "Open shortcuts, text input, and the PC keyboard"))
    }

    /// Standalone rotate button on the floating capsule (never hidden inside "...").
    private var rotateButton: some View {
        Button {
            guard !isDragging else { return }
            playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
            onTouch()
            onRotate()
        } label: {
            ScreenRotationIcon(size: rotateIconFontSize)
                .foregroundStyle(Theme.AirGlass.capsuleIdleInk)
                .frame(width: slotSize, height: slotSize)
                .contentShape(Circle())
        }
        .buttonStyle(CapsuleLiquidPressStyle(disabled: isDragging))
        .accessibilityLabel(model.tr("旋转画面", "Rotate Screen"))
        .accessibilityHint(model.tr("切换横屏或竖屏显示", "Switch between portrait and landscape"))
    }

    private var moreMenu: some View {
        Button {
            guard !isDragging else { return }
            playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
            onTouch()
            onToggleControlCenter()
        } label: {
            iconLabel(MobileUiStrings.sessionFsMenu(isChinese: !model.isEnglish), systemImage: "ellipsis", size: icon16Size, active: controlCenterOpen)
                .foregroundStyle(controlCenterOpen ? Theme.AirGlass.capsuleActiveInk : Theme.AirGlass.capsuleIdleInk)
                .background { activeLensCircle(active: controlCenterOpen) }
        }
        .buttonStyle(CapsuleLiquidPressStyle(disabled: isDragging))
        .accessibilityAddTraits(controlCenterOpen ? .isSelected : [])
        .accessibilityHint(model.tr("控制中心：显示器、声音、画质、文件传输和断开连接", "Control Center: displays, sound, picture quality, file transfers, and disconnect"))
    }

    /// An icon-only label in a scaled circular slot that preserves its title for VoiceOver.
    private func iconLabel(_ title: String, systemImage: String, size: CGFloat, active: Bool = false) -> some View {
        Label(title, systemImage: systemImage)
            .labelStyle(.iconOnly)
            .font(.system(size: size, weight: active ? .semibold : .medium))
            .frame(width: slotSize, height: slotSize)
            .contentShape(Circle())
    }

    private var divider: some View {
        Rectangle()
            .fill(Theme.AirGlass.capsuleSep)
            .frame(width: isVertical ? dividerLength : 0.5, height: isVertical ? 0.5 : dividerLength)
            .padding(isVertical ? .vertical : .horizontal, 1)
            .accessibilityHidden(true)
    }

    // MARK: - State

    private var touchModeName: String {
        switch model.touchMode {
        case .trackpad: return model.tr("触控板", "Trackpad")
        case .direct: return model.tr("直触", "Direct")
        case .native: return model.tr("多点触控", "Multi-Touch")
        }
    }

    private var touchModeSymbol: String {
        if model.touchMode == .native { return "hand.draw" }
        return model.touchMode == .trackpad ? "computermouse" : "hand.point.up.left"
    }

    private var touchModeHint: String {
        if model.touchMode == .native { return model.tr("退出原生多点触控", "Exit native multi-touch") }
        return model.touchMode == .trackpad ? model.tr("轻点切换为直触", "Switch to direct touch") : model.tr("轻点切换为触控板", "Switch to trackpad")
    }

    // MARK: - Actions

    private func toggleTouchMode() {
        guard !isDragging else { return }
        playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
        onTouch()
        let next: TouchMode
        if model.touchMode == .native {
            next = model.defaultTouchMode
        } else {
            next = model.touchMode == .trackpad ? .direct : .trackpad
        }
        model.setTouchMode(next)
        switch next {
        case .trackpad:
            model.showToast(model.tr(
                "触控板：单指移光标，双指缩放/滚动，也可按右下轮盘滚动",
                "Trackpad: 1-finger cursor, 2-finger zoom/scroll, or bottom-right wheel"
            ))
        case .direct:
            model.showToast(model.tr(
                "直触：点哪按哪，双指缩放/滚动，也可按右下轮盘滚动",
                "Touch: tap directly, 2-finger zoom/scroll, or bottom-right wheel"
            ))
        case .native:
            model.showToast(model.tr(
                "原生触控：多指直接操作电脑",
                "Native touch: fingers control the computer directly"
            ))
        }
    }

    private func resetZoom() {
        guard !isDragging else { return }
        playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
        onTouch()
        screen.resetZoom()
    }
}

private struct ZoomResetControl: View {
    @ObservedObject var badge: ZoomBadgeState
    let tr: (String, String) -> String
    let scale: CGFloat
    let isVertical: Bool
    let isDragging: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(String(format: "%.1f×", Double(badge.scale)))
                .font(.system(size: 10.5 * scale, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .foregroundStyle(Color.white)
                .padding(.horizontal, (isVertical ? 4 : 7) * scale)
                .frame(height: 24 * scale)
                .background(CapsuleSurfaceTokens.lensAccentGlow, in: Capsule())
                .background(CapsuleSurfaceTokens.lensFill, in: Capsule())
                .overlay {
                    Capsule()
                        .strokeBorder(CapsuleSurfaceTokens.lensRim, lineWidth: 0.9)
                        .allowsHitTesting(false)
                }
                .contentShape(Capsule())
        }
        .buttonStyle(CapsuleLiquidPressStyle(disabled: isDragging))
        .accessibilityLabel(tr("恢复原大小", "Reset Zoom"))
        .accessibilityValue(String(format: tr("%.1f 倍", "%.1f×"), Double(badge.scale)))
        .accessibilityHint(tr("把放大的画面还原为 1 倍", "Return the picture to its original size"))
    }
}
