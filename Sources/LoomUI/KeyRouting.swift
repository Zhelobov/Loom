import AppKit
import LoomCore

extension LoomView {
    public static func keyName(_ event: NSEvent) -> String? {
        switch event.keyCode {
        case 123: return "left"
        case 124: return "right"
        case 125: return "down"
        case 126: return "up"
        case 53: return "escape"
        case 116: return "pageUp"
        case 121: return "pageDown"
        case 115: return "home"
        case 119: return "end"
        case 36, 76: return "return"
        case 51: return "delete"
        case 117: return "forwardDelete"
        case 49: return "space"
        default: return nil
        }
    }

    public static func keyModifiers(_ flags: NSEvent.ModifierFlags) -> Value {
        LoomModifierFlags(flags).names
    }

    public static func shortcutKeyName(_ event: NSEvent) -> String? {
        if event.keyCode == 48 { return "tab" }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard !flags.isDisjoint(with: [.control, .command]), let characters = event.charactersIgnoringModifiers?.lowercased(),
              characters.count == 1, let scalar = characters.unicodeScalars.first,
              ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) else { return nil }
        return characters
    }

    static func fieldKeyName(_ selector: Selector, event: NSEvent?) -> String? {
        switch selector {
        case #selector(NSResponder.moveUp(_:)): return "up"
        case #selector(NSResponder.moveDown(_:)): return "down"
        case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)): return "tab"
        case #selector(NSResponder.scrollPageUp(_:)), #selector(NSResponder.pageUp(_:)): return "pageUp"
        case #selector(NSResponder.scrollPageDown(_:)), #selector(NSResponder.pageDown(_:)): return "pageDown"
        case #selector(NSResponder.cancelOperation(_:)): return "escape"
        default: break
        }
        guard let event else { return nil }
        return event.keyCode == 53 ? "escape" : shortcutKeyName(event)
    }

    func ownKeyEvent(_ event: NSEvent?) -> NSEvent? {
        guard let event, event.type == .keyDown, let window, event.window === window else { return nil }
        return event
    }

    func focusTakesKey(_ name: String) -> Bool {
        guard let e = focused else { return false }
        switch name {
        case "space", "return", "escape": return true
        case "left", "right": return e.kind == .slider || e.kind == .stepSlider
        case "up", "down": return e.kind == .slider && e.style.vertical
        default: return false
        }
    }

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
