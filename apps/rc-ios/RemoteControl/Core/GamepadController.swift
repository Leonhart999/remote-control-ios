import GameController
import UIKit
import Combine

/// One owner across fullscreen transitions. Device presence stays visible in the options sheet,
/// but only a live, foreground session can own the event handlers or receive rumble.
@MainActor
final class GamepadController: NSObject, ObservableObject {
    private struct PadState: Equatable {
        var buttons: UInt16 = 0
        var lt: UInt8 = 0, rt: UInt8 = 0
        var lx: Int16 = 0, ly: Int16 = 0, rx: Int16 = 0, ry: Int16 = 0

        func needsImmediateSend(after previous: Self) -> Bool {
            buttons != previous.buttons || (lt == 0 && previous.lt != 0) || (rt == 0 && previous.rt != 0) ||
                (lx == 0 && previous.lx != 0) || (ly == 0 && previous.ly != 0) ||
                (rx == 0 && previous.rx != 0) || (ry == 0 && previous.ry != 0)
        }
    }

    @Published private(set) var names: [String] = []
    private weak var model: AppModel?
    private var owner: UUID?
    private var token: UInt64?
    private var assignedSlots: [ObjectIdentifier: UInt8] = [:]
    private var devices: [UInt8: GCController] = [:]
    private var motors: [UInt8: GamepadRumble] = [:]
    private var last: [UInt8: PadState] = [:]
    private var pending: [UInt8: PadState] = [:]
    private var flush: DispatchWorkItem?
    private var generation: UInt64 = 0

    private var activeMask: UInt8 { assignedSlots.values.reduce(0) { $0 | (1 << $1) } }

    override init() {
        super.init()
        let center = NotificationCenter.default
        for name in [Notification.Name.GCControllerDidConnect, .GCControllerDidDisconnect, UIApplication.didBecomeActiveNotification] {
            center.addObserver(self, selector: #selector(refresh), name: name, object: nil)
        }
        center.addObserver(self, selector: #selector(suspendInput), name: UIApplication.willResignActiveNotification, object: nil)
    }

    func attach(_ model: AppModel, owner: UUID) {
        self.owner = owner
        self.model = model
        refresh()
    }

    func detach(owner: UUID) {
        // A fading SessionView can disappear after its replacement already attached.
        guard owner == self.owner else { return }
        suspendInput()
        self.owner = nil
        model = nil
    }

    @objc func refresh() {
        guard let model else { return }
        let connected = GCController.controllers().filter { $0.extendedGamepad != nil }
        let ids = connected.map { ObjectIdentifier($0) }
        assignedSlots = assignedSlots.filter { ids.contains($0.key) }
        for id in ids where assignedSlots[id] == nil {
            guard let slot = (UInt8(0)..<4).first(where: { !assignedSlots.values.contains($0) }) else { break }
            assignedSlots[id] = slot
        }
        var next: [UInt8: GCController] = [:]
        for pad in connected {
            if let slot = assignedSlots[ObjectIdentifier(pad)] { next[slot] = pad }
        }
        let labels = next.keys.sorted().map { slot in "P\(slot + 1) · \(next[slot]?.vendorName ?? "Gamepad")" }
        if labels != names { names = labels }
        guard let current = model.gamepadSessionToken, UIApplication.shared.applicationState == .active else {
            suspendInput()
            return
        }
        if token != current { suspendInput() }
        guard token == nil || devices.count != next.count || next.contains(where: { devices[$0.key] !== $0.value }) else { return }
        // Only detach changed slots. A disconnect must not renumber the remaining players.
        clearPending()
        for (slot, old) in devices where next[slot] !== old {
            old.extendedGamepad?.valueChangedHandler = nil
            motors.removeValue(forKey: slot)?.stop()
        }
        let previous = devices
        devices = next
        token = current
        last.removeAll()
        if next.isEmpty && !previous.isEmpty { unplug(current) }
        let epoch = generation
        for (slot, controller) in next {
            guard let pad = controller.extendedGamepad else { continue }
            controller.handlerQueue = .main
            pad.valueChangedHandler = { [weak self] pad, _ in
                guard let self, self.generation == epoch, self.devices[slot]?.extendedGamepad === pad else { return }
                self.changed(Self.snapshot(pad), slot: slot)
            }
            send(Self.snapshot(pad), slot: slot)
        }
    }

    private var accepting: Bool {
        guard let token else { return false }
        return model?.gamepadSessionToken == token && UIApplication.shared.applicationState == .active
    }

    private func changed(_ state: PadState, slot: UInt8) {
        guard accepting else { return }
        let old = last[slot] ?? PadState()
        if state == old { pending[slot] = nil; return }
        if state.needsImmediateSend(after: old) {
            pending[slot] = nil
            send(state, slot: slot)
            return
        }
        // Coalesce analog motion only. Button edges and returns to neutral are never deferred.
        pending[slot] = state
        guard flush == nil else { return }
        let epoch = generation
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.generation == epoch else { return }
            self.flush = nil
            let batch = self.pending
            self.pending.removeAll(keepingCapacity: true)
            for (slot, value) in batch { self.send(value, slot: slot) }
        }
        flush = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(8), execute: work)
    }

    private func send(_ state: PadState, slot: UInt8) {
        guard accepting, let token, devices[slot] != nil else { return }
        model?.bridge.gamepad(
            buttons: state.buttons, lt: state.lt, rt: state.rt,
            lx: state.lx, ly: state.ly, rx: state.rx, ry: state.ry,
            slot: slot, mask: activeMask, sessionToken: token
        )
        last[slot] = state
    }

    func rumble(_ session: UInt64, slot: Int, large: UInt8, small: UInt8) {
        guard accepting, token == session, model?.gamepadRumbleEnabled == true,
              let id = UInt8(exactly: slot), let haptics = devices[id]?.haptics else { return }
        if motors[id] == nil { motors[id] = GamepadRumble(haptics) }
        motors[id]?.play(large: large, small: small)
    }

    func stopRumble() {
        for motor in motors.values { motor.stop() }
        motors.removeAll()
    }

    private func clearPending() {
        generation &+= 1
        flush?.cancel()
        flush = nil
        pending.removeAll()
    }

    private func unplug(_ token: UInt64) {
        model?.bridge.gamepad(buttons: 0, lt: 0, rt: 0, lx: 0, ly: 0, rx: 0, ry: 0, slot: 0, mask: 0, sessionToken: token)
    }

    @objc func suspendInput() {
        clearPending()
        stopRumble()
        for pad in devices.values { pad.extendedGamepad?.valueChangedHandler = nil }
        if let token, !devices.isEmpty { unplug(token) }
        devices.removeAll()
        last.removeAll()
        token = nil
    }

    private static func axis(_ value: Float) -> Int16 {
        guard value.isFinite, abs(value) > 0.05 else { return 0 }
        let magnitude = (min(abs(value), 1) - 0.05) / 0.95
        return Int16((magnitude * (value < 0 ? -32768 : 32767)).rounded())
    }

    private static func trigger(_ value: Float) -> UInt8 {
        guard value.isFinite else { return 0 }
        return UInt8((min(max(value, 0), 1) * 255).rounded())
    }

    private static func snapshot(_ pad: GCExtendedGamepad) -> PadState {
        var b: UInt16 = 0
        if pad.dpad.up.isPressed { b |= 1 }
        if pad.dpad.down.isPressed { b |= 2 }
        if pad.dpad.left.isPressed { b |= 4 }
        if pad.dpad.right.isPressed { b |= 8 }
        if pad.buttonMenu.isPressed { b |= 16 }
        if pad.buttonOptions?.isPressed == true { b |= 32 }
        if pad.leftThumbstickButton?.isPressed == true { b |= 64 }
        if pad.rightThumbstickButton?.isPressed == true { b |= 128 }
        if pad.leftShoulder.isPressed { b |= 256 }
        if pad.rightShoulder.isPressed { b |= 512 }
        if pad.buttonHome?.isPressed == true { b |= 1024 }
        if pad.buttonA.isPressed { b |= 4096 }
        if pad.buttonB.isPressed { b |= 8192 }
        if pad.buttonX.isPressed { b |= 16384 }
        if pad.buttonY.isPressed { b |= 32768 }
        return PadState(
            buttons: b,
            lt: trigger(pad.leftTrigger.value),
            rt: trigger(pad.rightTrigger.value),
            lx: axis(pad.leftThumbstick.xAxis.value),
            ly: axis(pad.leftThumbstick.yAxis.value),
            rx: axis(pad.rightThumbstick.xAxis.value),
            ry: axis(pad.rightThumbstick.yAxis.value)
        )
    }
}
