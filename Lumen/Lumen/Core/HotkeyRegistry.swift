import AppKit
import Carbon.HIToolbox

@MainActor
final class HotkeyRegistry {
    private var hotkeyRefs: [UInt32: EventHotKeyRef] = [:]
    private var eventHandlerRef: EventHandlerRef?
    private var nextID: UInt32 = 1

    /// 등록에 실패한 핫키들 — 다른 앱이 이미 선점한 경우(⌘Space는 Spotlight 기본값이다).
    /// 시작할 때는 모아서 알리고, 설정에서 다시 등록할 때는 바로 알린다.
    private var failedRegistrations: [String] = []

    @discardableResult
    func register(keyCode: UInt16, modifiers: UInt32, action: @escaping () -> Void) -> UInt32? {
        let id = nextID
        nextID += 1
        // Carbon 콜백은 box에서 동작을 찾는다. start() 이후에 등록되는 핫키도 바로 동작하게 여기서 넣는다.
        HotkeyRegistryBox.shared.bindings[id] = action

        var hotKeyID = EventHotKeyID()
        hotKeyID.signature = OSType(0x434C5350) // "CLSP"
        hotKeyID.id = id

        var carbonModifiers: UInt32 = 0
        if modifiers & UInt32(NSEvent.ModifierFlags.command.rawValue) != 0 { carbonModifiers |= UInt32(cmdKey) }
        if modifiers & UInt32(NSEvent.ModifierFlags.shift.rawValue) != 0 { carbonModifiers |= UInt32(shiftKey) }
        if modifiers & UInt32(NSEvent.ModifierFlags.option.rawValue) != 0 { carbonModifiers |= UInt32(optionKey) }
        if modifiers & UInt32(NSEvent.ModifierFlags.control.rawValue) != 0 { carbonModifiers |= UInt32(controlKey) }

        var hotKeyRef: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(keyCode),
            carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )

        if status == noErr, let hotKeyRef {
            hotkeyRefs[id] = hotKeyRef
            return id
        } else {
            // 실패해도 예외가 없어 그동안 완전히 조용했다 — 사용자는 "핫키가 안 먹는다"만 겪는다.
            // 가장 흔한 원인은 다른 앱과의 충돌(⌘Space = Spotlight).
            let label = Self.describe(keyCode: keyCode, modifiers: modifiers)
            failedRegistrations.append(label)
            if eventHandlerRef != nil { reportFailures() }
            HotkeyRegistryBox.shared.bindings.removeValue(forKey: id)
            NSLog("[Lumen] 핫키 등록 실패: %@ (OSStatus=%d) — 다른 앱이 이미 쓰고 있는지 확인하세요.",
                  label, status)
            return nil
        }
    }

    private func reportFailures() {
        guard !failedRegistrations.isEmpty else { return }
        let labels = failedRegistrations.joined(separator: ", ")
        failedRegistrations.removeAll()
        LumenToast.show(text: "\(labels) 단축키를 등록하지 못했어요. 다른 앱과 겹치는지 확인해 주세요", duration: 5)
    }

    func unregister(_ id: UInt32) {
        HotkeyRegistryBox.shared.bindings.removeValue(forKey: id)
        if let ref = hotkeyRefs.removeValue(forKey: id) {
            UnregisterEventHotKey(ref)
        }
    }

    /// "⇧⌘X" 형태의 사람이 읽는 라벨. 로그, 실패 안내 토스트, 패널 머리의 단축키 표시에 쓴다.
    static func describe(keyCode: UInt16, modifiers: UInt32) -> String {
        var label = ""
        if modifiers & UInt32(NSEvent.ModifierFlags.control.rawValue) != 0 { label += "⌃" }
        if modifiers & UInt32(NSEvent.ModifierFlags.option.rawValue)  != 0 { label += "⌥" }
        if modifiers & UInt32(NSEvent.ModifierFlags.shift.rawValue)   != 0 { label += "⇧" }
        if modifiers & UInt32(NSEvent.ModifierFlags.command.rawValue) != 0 { label += "⌘" }
        return label + keyName(keyCode)
    }

    private static func keyName(_ keyCode: UInt16) -> String {
        switch Int(keyCode) {
        case kVK_Space:          return "Space"
        case kVK_LeftArrow:      return "←"
        case kVK_RightArrow:     return "→"
        case kVK_UpArrow:        return "↑"
        case kVK_DownArrow:      return "↓"
        default:
            // 문자 키는 현재 키보드 레이아웃과 무관하게 US 기준 이름으로 충분하다.
            let letters: [Int: String] = [
                kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D",
                kVK_ANSI_E: "E", kVK_ANSI_F: "F", kVK_ANSI_G: "G", kVK_ANSI_H: "H",
                kVK_ANSI_I: "I", kVK_ANSI_J: "J", kVK_ANSI_K: "K", kVK_ANSI_L: "L",
                kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O", kVK_ANSI_P: "P",
                kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T",
                kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X",
                kVK_ANSI_Y: "Y", kVK_ANSI_Z: "Z",
            ]
            return letters[Int(keyCode)] ?? "key\(keyCode)"
        }
    }

    func start() {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))

        let handler: EventHandlerUPP = { _, event, userData -> OSStatus in
            guard let userData = userData else { return OSStatus(eventNotHandledErr) }
            let box = Unmanaged<HotkeyRegistryBox>.fromOpaque(userData).takeUnretainedValue()

            var hotKeyID = EventHotKeyID()
            GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )

            // 실행 대기 중 해제된 단축키는 무시한다.
            let id = hotKeyID.id
            DispatchQueue.main.async {
                box.bindings[id]?()
            }

            return noErr
        }

        // bindings는 register()에서 이미 box에 반영돼 있다 — 여기선 핸들러만 건다.
        let box = HotkeyRegistryBox.shared

        InstallEventHandler(
            GetApplicationEventTarget(),
            handler,
            1,
            &eventType,
            Unmanaged.passUnretained(box).toOpaque(),
            &eventHandlerRef
        )
        reportFailures()
    }

    func stop() {
        for ref in hotkeyRefs.values {
            UnregisterEventHotKey(ref)
        }
        hotkeyRefs.removeAll()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
        HotkeyRegistryBox.shared.bindings.removeAll()
    }
}

private class HotkeyRegistryBox {
    static let shared = HotkeyRegistryBox()
    var bindings: [UInt32: () -> Void] = [:]
}
