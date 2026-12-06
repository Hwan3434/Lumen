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

    /// 노트 명령은 패널과 같은 뷰 모델을 쓴다. 패널을 연 적이 없으면 이때 만든다.
    var commands: [FeatureCommand] {
        let controller = windowController
        return [
            FeatureCommand(spec: CommandCatalog.notesList) { _ in
                try NoteCommands.list(controller.notesViewModel)
            },
            FeatureCommand(spec: CommandCatalog.notesRead) { arguments in
                try NoteCommands.read(controller.notesViewModel, id: arguments["id"] ?? "")
            },
            FeatureCommand(spec: CommandCatalog.notesNew) { arguments in
                try NoteCommands.new(controller.notesViewModel, text: arguments["text"] ?? "")
            },
            FeatureCommand(spec: CommandCatalog.notesAppend) { arguments in
                try NoteCommands.append(controller.notesViewModel, id: arguments["id"] ?? "", text: arguments["text"] ?? "")
            },
        ]
    }

    func activate() {
        windowController.toggle()
    }

    /// 앱 종료 시 FeatureRegistry.teardownAll()이 부른다 — 디바운스 대기 중인 편집을 잃지 않도록.
    func teardown() {
        windowController.flushPendingWrites()
    }
}
