import AppKit

/// Borderless floating panel that can become key and gets first responder routed
/// to the first editable field on becomeKey. Each subclass-bound controller wires
/// its own `onKeyEvent` for hotkeys; the panel itself is feature-agnostic.
class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    /// 키 이벤트 가로채기 — true 반환 시 super.sendEvent를 건너뛴다.
    var onKeyEvent: ((Int) -> Bool)?

    /// modifier 포함 키 이벤트 가로채기 — true 반환 시 super.sendEvent를 건너뛴다.
    /// NSEvent local monitor가 nil 리턴해도 NSTextView가 first responder인 케이스에서
    /// 일부 ⌘ 키가 텍스트뷰로 직접 도달해 beep을 울리는 걸 막기 위해 sendEvent 단에서 한 번 더 가로챈다.
    var onCommandKey: ((NSEvent) -> Bool)?

    /// hide 후에 이전 앱으로 포커스 복귀시킬지 여부. PanelWindowController가
    /// space 전환을 감지해 false로 내릴 수 있다.
    var activatePreviousAppOnClose = true
    var previousApp: NSRunningApplication?

    /// becomeKey 시 첫 editable text field에 자동으로 makeFirstResponder 할지 여부.
    var autoFocusTextField = true

    /// 보이던 패널이 내려가기 직전에 불린다. `PanelWindowController`가 `willHide()`를 여기에 건다 —
    /// 컨트롤러의 `hide()`를 거치지 않고 `orderOut`을 직접 부르는 경로(설정 창이 뜰 때 등)에서도 정리가 돌도록.
    var onOrderOut: (() -> Void)?

    override func orderOut(_ sender: Any?) {
        let wasVisible = isVisible
        if wasVisible { onOrderOut?() }
        super.orderOut(sender)
        if wasVisible && activatePreviousAppOnClose, let app = previousApp {
            app.activate()
        }
    }

    override func becomeKey() {
        super.becomeKey()
        guard autoFocusTextField else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.isKeyWindow else { return }
            if let tf = self.contentView?.findFirstEditableField() {
                self.makeFirstResponder(tf)
            }
        }
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown {
            if event.modifierFlags.contains(.command),
               let cmdHandler = onCommandKey, cmdHandler(event) {
                return
            }
            if let handler = onKeyEvent, handler(Int(event.keyCode)) {
                return
            }
        }
        super.sendEvent(event)
    }
}

extension NSEvent {
    /// Caps Lock·숫자 패드 같은 장치 플래그를 뺀 modifier. 패널 단축키는 `== .command`처럼 이 값과 정확히 비교한다.
    var pressedModifiers: NSEvent.ModifierFlags {
        modifierFlags.intersection(.deviceIndependentFlagsMask)
    }
}

extension NSView {
    func findFirstEditableField() -> NSView? {
        for subview in subviews {
            if let tf = subview as? NSTextField, tf.isEditable { return tf }
            if let tv = subview as? NSTextView, tv.isEditable { return tv }
            if let found = subview.findFirstEditableField() { return found }
        }
        return nil
    }
}
