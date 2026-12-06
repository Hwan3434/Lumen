import AppKit
import Carbon.HIToolbox

final class NoteFeature: BuiltInFeature {
    let name = "메모"
    let featureDescription = "메모를 빠르게 적어요"
    let iconName = "sticky-note"
    let searchKeywords = ["메모", "노트", "note", "memo"]

    let windowController = NoteWindowController()

    var hotkeys: [HotkeySpec] {
        [
            HotkeySpec(
                keyCode: UInt16(kVK_ANSI_X),
                modifiers: UInt32(NSEvent.ModifierFlags.command.rawValue | NSEvent.ModifierFlags.shift.rawValue),
                action: { [weak self] in
                    self?.activate()
                }
            )
        ]
    }

    var commands: [FeatureCommand] {
        []
    }

    func activate() {
        windowController.toggle()
    }

    /// 앱 종료 시 FeatureRegistry.teardownAll()이 부른다 — 디바운스 대기 중인 편집을 잃지 않도록.
    func teardown() {
        windowController.flushPendingWrites()
    }
}
