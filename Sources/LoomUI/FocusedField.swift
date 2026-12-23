import AppKit
import LoomCore

extension LoomView {
    static let focusedFieldSlot = "$focusedField"

    func observeFocusedField(_ window: NSWindow?) {
        focusedFieldObservation = nil
        guard let window, runtime.document.slot(named: LoomView.focusedFieldSlot) != nil else { return }
        focusedFieldObservation = window.observe(\.firstResponder, options: []) { [weak self] _, _ in
            if Thread.isMainThread { self?.publishFocusedField() } else { DispatchQueue.main.async { self?.publishFocusedField() } }
        }
        publishFocusedField()
    }

    func publishFocusedField() {
        guard runtime.document.slot(named: LoomView.focusedFieldSlot) != nil else { return }
        let id = focusedInputElement.flatMap { fieldId($0) } ?? ""
        guard id != publishedFocusedField else { return }
        publishedFocusedField = id
        runtime.set(LoomView.focusedFieldSlot, .string(id))
    }

    var focusedInputElement: Element? {
        guard let window else {
            guard let e = focused, e.kind == .textField || e.kind.isFieldInput else { return nil }
            return e
        }
        guard let first = window.firstResponder else { return nil }
        if let field = (first as? LoomKeyFieldResponder)?.field, field.view === self, let e = field.owner { return e }
        let firstView = first as? NSView
        for (id, n) in natives {
            guard let input = n as? LoomNativeTextInput, let e = renderer.controls[id], e.kind == .textField || e.kind.isFieldInput else { continue }
            if input.responder === first || firstView?.isDescendant(of: input.view) == true { return e }
        }
        for (id, field) in fields where field === first || field.currentEditor() === first {
            if let e = renderer.controls[id] { return e }
        }
        return nil
    }

    var isPassivePreview: Bool {
        var parent = superview
        while let view = parent {
            if (view as? LoomNativeContainerView)?.surface?.passive == true { return true }
            parent = view.superview
        }
        return false
    }

    func holdsFirstResponder(for e: Element) -> Bool {
        e.kind == .textField || e.kind.isFieldInput ? focusedInputElement === e : window?.firstResponder === self
    }

    func takeFirstResponder(for e: Element) -> Bool {
        if e.kind == .textField || e.kind.isFieldInput, let responder = keyFieldResponder(e) ?? materializedInput(e)?.responder {
            window?.makeFirstResponder(responder)
            return false
        }
        if e.kind == .textField, let field = textField(for: e) {
            window?.makeFirstResponder(field)
        } else {
            window?.makeFirstResponder(self)
        }
        return true
    }

    func hideFocusRing(detach: Bool = false) {
        focusRing.isHidden = true
        if detach { focusRing.removeFromSuperlayer() }
    }

    func drawFocusRing(around e: Element) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        focusRing.borderColor = theme.color(nil, default: "accent").copy(alpha: 0.6)
        if focusRing.superlayer == nil { content.addSublayer(focusRing) }
        focusRing.zPosition = 1000
        placeFocusRing()
        CATransaction.commit()
    }

    func placeFocusRing() {
        guard focusRing.superlayer != nil, let e = focused else { return }
        let ring = LoomFocusTraversal.ring(around: e, in: runtime)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let ring {
            focusRing.frame = ring.frame
            focusRing.cornerRadius = ring.radius
        }
        focusRing.isHidden = ring == nil
        CATransaction.commit()
    }
}
