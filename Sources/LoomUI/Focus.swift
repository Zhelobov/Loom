import Foundation
import LoomCore

extension LoomView {
    func focusables(keeping kept: Element? = nil) -> [Element] {
        LoomFocusTraversal.order(in: runtime, keeping: kept, isInteractive: isInteractive)
    }

    func clearFocusOutsideSelection() {
        if let focused, !LoomFocusTraversal.isSelected(focused) { focus(nil) }
    }

    public func absoluteFrame(_ e: Element) -> CGRect {
        LoomFocusTraversal.absoluteFrame(e)
    }

    public func moveFocus(forward: Bool) {
        let items = focusables(keeping: focused)
        if let next = LoomFocusTraversal.next(in: items, after: focused, forward: forward) { focus(next) }
    }

    public func focus(_ e: Element?) {
        if e != nil, isPassivePreview { return }
        if let e, e.style.disabled, e.kind == .textField || e.kind.isFieldInput { return }
        focused = e
        defer { publishFocusedField() }
        guard let e = e else {
            hideFocusRing()
            return
        }
        guard takeFirstResponder(for: e) else {
            hideFocusRing(detach: true)
            return
        }
        revealFocused()
    }

    func revealFocused() {
        guard let e = focused else { return }
        LoomFocusTraversal.reveal(e) { ancestor, delta in
            if ancestor.kind == .hscroll { scroll(ancestor, byX: delta) }
            else { scroll(ancestor, by: delta) }
        }
        drawFocusRing(around: e)
    }
}
