import CoreSpotlight
import SwiftUI
import UIKit

@main
struct RemoteControlApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()
    @StateObject private var shortcutInbox = ShortcutInbox.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootLayerView(model: model)
                .overlay {
                    ReleaseNotesOverlay(
                        payload: model.layer == .devices ? model.postUpdateReleaseNotes : nil,
                        isEnglish: model.isEnglish,
                        onDismiss: model.dismissPostUpdateReleaseNotes
                    )
                }
                .modifier(AppAppearanceModifier())
                .sheet(isPresented: Binding(
                    get: { model.createVirtualDisplayOpen },
                    set: { if !$0 { model.dismissCreateVirtualDisplay() } }
                )) {
                    CreateVirtualDisplaySheet(model: model)
                }
                .onAppear {
                    model.start()
                    model.setShortcutForeground(scenePhase == .active)
                    consumeShortcut()
                }
                .onContinueUserActivity(CSSearchableItemActionType) { activity in
                    guard let id = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
                          let request = ShortcutLaunchRequest(identifier: id) else { return }
                    model.enqueueShortcutLaunch(request)
                }
                .onChange(of: shortcutInbox.request) { _ in consumeShortcut() }
                .onChange(of: model.layer) { layer in
                    if layer == .devices { model.unlockOrientation() }
                    // The layers swap in place, without navigation: tell VoiceOver the screen changed.
                    UIAccessibility.post(notification: .screenChanged, argument: nil)
                }
        }
        .onChange(of: scenePhase) { phase in
            // Only .background pauses the picture: .inactive is also Split View, Slide Over and
            // Control Center, where the desktop is still on screen.
            switch phase {
            case .active: model.didBecomeActive()
            case .background: model.didEnterBackground()
            default: break
            }
            model.setShortcutForeground(phase == .active)
        }
    }

    private func consumeShortcut() {
        guard let request = shortcutInbox.request else { return }
        shortcutInbox.request = nil
        model.enqueueShortcutLaunch(request)
    }
}

/// Root navigation switcher matching Android's `MainActivity.kt` `IosNavEasing` transitions:
/// - `Devices <-> Hub`: asymmetric `0.97` scale + opacity with forward/back delay and z-ordering.
/// - `Hub <-> Fullscreen`: smooth `IosNavEasing` scale + opacity over a dark backdrop to eliminate flash.
private struct RootLayerView: View {
    @ObservedObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var previousLayer: AppLayer = .devices

    private func ordinal(of layer: AppLayer) -> Int {
        switch layer {
        case .devices: return 0
        case .hub: return 1
        case .fullscreen: return 2
        }
    }

    private var isForward: Bool {
        ordinal(of: model.layer) >= ordinal(of: previousLayer)
    }

    private var involvesFullscreen: Bool {
        model.layer == .fullscreen || previousLayer == .fullscreen
    }

    private var layerAnimation: Animation {
        if reduceMotion { return Theme.Motion.fade }
        if involvesFullscreen {
            return model.layer == .fullscreen ? Theme.Motion.fullscreenEnter : Theme.Motion.fullscreenExit
        }
        return isForward ? Theme.Motion.navForwardEnter : Theme.Motion.navBackEnter
    }

    private var devicesHubTransition: AnyTransition {
        if reduceMotion { return .opacity }
        let enterAnim = isForward ? Theme.Motion.navForwardEnter : Theme.Motion.navBackEnter
        return .asymmetric(
            insertion: .scale(scale: 0.97).combined(with: .opacity).animation(enterAnim),
            removal: .scale(scale: 0.97).combined(with: .opacity).animation(Theme.Motion.navExit)
        )
    }

    private var hubTransition: AnyTransition {
        if reduceMotion { return .opacity }
        if involvesFullscreen {
            return .asymmetric(
                insertion: .opacity.animation(Theme.Motion.fullscreenEnter),
                removal: .opacity.animation(Theme.Motion.fullscreenExit)
            )
        }
        return devicesHubTransition
    }

    private var fullscreenTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .scale(scale: 0.96).combined(with: .opacity).animation(Theme.Motion.fullscreenEnter),
            removal: .scale(scale: 0.97).combined(with: .opacity).animation(Theme.Motion.fullscreenExit)
        )
    }

    var body: some View {
        ZStack {
            Theme.Colors.canvas
                .ignoresSafeArea()

            Color.black
                .ignoresSafeArea()
                .opacity(model.layer == .fullscreen ? 1 : 0)
                .animation(
                    reduceMotion
                        ? Theme.Motion.fade
                        : (model.layer == .fullscreen ? Theme.Motion.fullscreenEnter : Theme.Motion.fullscreenExit),
                    value: model.layer
                )

            switch model.layer {
            case .devices:
                DevicesView(model: model)
                    .transition(devicesHubTransition)
                    .zIndex(isForward ? 0 : 1)
            case .hub:
                HubView(model: model)
                    .transition(hubTransition)
                    .zIndex(involvesFullscreen ? 1 : (isForward ? 1 : 0))
            case .fullscreen:
                SessionView(model: model)
                    .transition(fullscreenTransition)
                    .zIndex(2)
            }
        }
        .animation(layerAnimation, value: model.layer)
        .onAppear {
            previousLayer = model.layer
        }
        .onChange(of: model.layer) { newLayer in
            previousLayer = newLayer
        }
    }
}
