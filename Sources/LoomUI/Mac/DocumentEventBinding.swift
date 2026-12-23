import AppKit
import LoomCore

extension LoomView {
    public func routeGameKey(_ event: NSEvent, down: Bool) {
        if down, event.keyCode == 53 { releasePointerLock() }
        if plugins.contains(where: { down ? $0.keyDown(self, event: event) : $0.keyUp(self, event: event) }) { return }
        let name = LoomPlugins.keyName(event)
        if down {
            if focusTakesKey(name) { keyDown(with: event) }
            else { _ = handle("key", [.string(name), LoomView.keyModifiers(event.modifierFlags)]) }
        } else {
            _ = handle("keyUp", [.string(name)])
        }
    }

    public override func keyUp(with event: NSEvent) {
        if !plugins.isEmpty, plugins.contains(where: { $0.keyUp(self, event: event) }) { return }
        super.keyUp(with: event)
    }

    public override func keyDown(with event: NSEvent) {
        if let documentTextInput {
            if !hasMarkedText(), documentTextInput.handleKey(event) { return }
            if inputContext?.handleEvent(event) != true { super.keyDown(with: event) }
            return
        }
        if event.keyCode == 53 { releasePointerLock() }
        if !plugins.isEmpty, plugins.contains(where: { $0.keyDown(self, event: event) }) { return }
        if routesKeys, let name = LoomView.keyName(event) ?? (routesShortcutKeys ? LoomView.shortcutKeyName(event) : nil), !focusTakesKey(name),
           handleTaking("key", [.string(name), LoomView.keyModifiers(event.modifierFlags), .bool(event.isARepeat)], directInput: routesShortcutKeys && !event.isARepeat) { return }
        if focused == nil, layerScrollMotion.keyDown(event) { return }
        switch event.keyCode {
        case 48:
            moveFocus(forward: !event.modifierFlags.contains(.shift))
        case 49, 36, 76:
            if let e = focused, e.kind == .toggle {
                activate(e, flipping: e, directInput: !event.isARepeat)
            } else if let e = focused { activate(e, directInput: !event.isARepeat) } else { super.keyDown(with: event) }
        case 123, 124:
            if let e = focused, isBusy(e) { return }
            let towardsMaximum = (event.keyCode == 124) != (focused?.style.flipsForRightToLeft == true)
            if let e = focused, e.kind == .slider {
                let step = sliderStep(e)
                setSlider(e, max(e.style.minValue, min(e.style.maxValue, e.style.value + (towardsMaximum ? step : -step))))
            } else if let e = focused, e.kind == .stepSlider {
                stepSlider(e, by: towardsMaximum ? 1 : -1)
            } else { super.keyDown(with: event) }
        case 125, 126:
            if let e = focused, e.kind == .slider, e.style.vertical {
                if isBusy(e) { return }
                let step = event.keyCode == 126 ? sliderStep(e) : -sliderStep(e)
                setSlider(e, max(e.style.minValue, min(e.style.maxValue, e.style.value + step)))
            } else { super.keyDown(with: event) }
        case 53:
            focus(nil)
        default:
            super.keyDown(with: event)
        }
    }
}

extension LoomView: DocumentEventHost {
    var documentEventTime: Double { CACurrentMediaTime() }

    func removeWindowInputMonitor() {
        if let monitor = windowInputMonitor { NSEvent.removeMonitor(monitor) }
        windowInputMonitor = nil
    }

    func updateWindowInputMonitor() {
        let needed = window != nil && runtime.trust == .app && runtime.hasHandler(Self.windowInputHandler)
        if needed, windowInputMonitor == nil {
            windowInputMonitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .leftMouseDown, .rightMouseDown]) { [weak self] event in
                guard let self, let window = self.window, event.window === window, self.runtime.trust == .app else { return event }
                self.reportWindowInput(event, in: window)
                return event
            }
        } else if !needed {
            removeWindowInputMonitor()
        }
    }

    func reportWindowInput(_ event: NSEvent, in window: NSWindow) {
        let input: DocumentWindowInput
        switch event.type {
        case .scrollWheel:
            let phase: DocumentWindowInput.Phase = event.phase.contains(.began) ? .began : event.phase.contains(.ended) ? .ended
                : event.phase.contains(.cancelled) ? .cancelled : event.phase.isEmpty ? .none : .changed
            input = .scroll(dx: Double(event.scrollingDeltaX), dy: Double(event.scrollingDeltaY), phase: phase,
                            precise: event.hasPreciseScrollingDeltas, momentum: !event.momentumPhase.isEmpty)
        case .leftMouseDown: input = .primary(control: event.modifierFlags.contains(.control))
        default: input = .context
        }
        reportWindowInput(input, over: windowInputIsOver(event, in: window))
    }

    private func windowInputIsOver(_ event: NSEvent, in window: NSWindow) -> Bool {
        guard bounds.contains(convert(event.locationInWindow, from: nil)), let content = window.contentView,
              let hit = content.hitTest(content.convert(event.locationInWindow, from: nil)) else { return false }
        return hit.isDescendant(of: self)
    }
}

extension LoomEventPhase {
    init(_ phase: NSEvent.Phase) {
        self.init(rawValue: phase.rawValue)
    }
}

extension LoomModifierFlags {
    init(_ flags: NSEvent.ModifierFlags) {
        self.init(rawValue: flags.rawValue)
    }
}

final class LoomLocalEventMonitor: LoomEventMonitor {
    private var token: Any?

    init(matching mask: NSEvent.EventTypeMask, handler: @escaping (NSEvent) -> NSEvent?) {
        token = NSEvent.addLocalMonitorForEvents(matching: mask, handler: handler)
    }

    deinit {
        cancel()
    }

    func cancel() {
        guard let token else { return }
        self.token = nil
        NSEvent.removeMonitor(token)
    }
}

extension LoomView: LoomGestureHost {
    public var pointerGestureActive: Bool { gestures.isActive }
    package var heldModifiers: LoomModifierFlags { LoomModifierFlags(NSEvent.modifierFlags) }
    package var isInWindow: Bool { window != nil }
    package var tracksPointer: Bool {
        get { renderer.tracking }
        set { renderer.tracking = newValue }
    }

    public func beginDragGesture(at p: CGPoint) {
        gestureMouseDown(p)
    }

    package func dragDidEnd() {
        if !isLiveResizing { settleOffscreenRows() }
    }

    package func monitorPinches(_ handle: @escaping (LoomPinchEvent) -> Bool) -> LoomEventMonitor {
        LoomLocalEventMonitor(matching: [.magnify, .rotate]) { [weak self] event in
            guard let self, let window = self.window, event.window === window else { return event }
            let magnifies = event.type == .magnify
            let pinch = LoomPinchEvent(kind: magnifies ? .magnify : .rotate, location: self.convert(event.locationInWindow, from: nil),
                                       phase: LoomEventPhase(event.phase), amount: magnifies ? event.magnification : CGFloat(event.rotation))
            return handle(pinch) ? nil : event
        }
    }

    func gestureMagnify(_ event: NSEvent, at p: CGPoint) -> Bool {
        gestureMagnify(at: p, phase: LoomEventPhase(event.phase), magnification: event.magnification)
    }

    func gestureRotate(_ event: NSEvent, at p: CGPoint) -> Bool {
        gestureRotate(at: p, phase: LoomEventPhase(event.phase), degrees: CGFloat(event.rotation))
    }

    func gestureScroll(_ event: NSEvent, at p: CGPoint) -> Bool {
        gestureScroll(at: p, phase: LoomEventPhase(event.phase), momentum: LoomEventPhase(event.momentumPhase), dx: event.scrollingDeltaX, dy: event.scrollingDeltaY,
                      timestamp: event.timestamp, precise: event.hasPreciseScrollingDeltas, modifiers: LoomModifierFlags(event.modifierFlags), inverted: event.isDirectionInvertedFromDevice)
    }
}
