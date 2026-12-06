import AppKit
import SwiftUI
import Carbon.HIToolbox

final class NoteWindowController: PanelWindowController {
    /// Note는 단일 패널 정책 예외 — 다른 패널과 나란히 떠 있을 수 있고,
    /// 다른 패널이 떠도 자기는 안 닫는다.
    override var isExclusive: Bool { false }

    private static var panelSize: NSSize { Constants.noteWindowSize }
    override var densityContentSize: NSSize? { Self.panelSize }
    private var viewModel: NotesViewModel?

    /// 노트 패널과 `lumen notes` 명령이 함께 쓰는 뷰 모델. 패널을 처음 열 때나 명령이 처음 올 때 만들고 계속 쓴다.
    /// 둘이 따로 만들면 `NoteStore`의 직렬 큐가 둘이 되어 서로의 쓰기를 덮는다.
    var notesViewModel: NotesViewModel {
        if let viewModel { return viewModel }
        let created = NotesViewModel()
        viewModel = created
        return created
    }

    override func createPanel() -> KeyablePanel {
        let panel = makePanel(size: Self.panelSize, extraStyle: .resizable)
        // 사이드바 .draggable과 충돌해서 끔. 창 이동은 머리 줄의 `WindowDragArea`가 맡는다.
        panel.isMovableByWindowBackground = false
        panel.minSize = NSSize(width: 480, height: 320)

        let vm = notesViewModel

        panel.onKeyEvent = { [weak self] keyCode in
            if keyCode == KeyCode.escape { self?.hide(); return true }
            return false
        }

        // ⌘ 단축키는 sendEvent 단에서 가로채야 NSTextView로 새어 들어가 beep이 울리는 걸 막을 수 있다.
        panel.onCommandKey = { [weak self] event in
            self?.handleKey(event) == nil
        }

        panel.contentView = NSHostingView(rootView: NoteView(viewModel: vm))
        return panel
    }

    /// 단축키 매핑:
    /// ⌘W       = 패널 닫기
    /// ⌘N / ⌘T = 새 노트
    /// ⌘1..⌘9  = N번째 탭으로 이동
    /// ⌘⇧]/[   = 다음/이전 탭
    /// ⌘⇧E     = 편집/미리보기 토글
    /// ⌘⌫      = 현재 노트 삭제 (마지막 1개는 거부)
    private func handleKey(_ event: NSEvent) -> NSEvent? {
        guard let vm = viewModel else { return event }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let kc = event.keyCode

        if flags == [.command, .shift] && kc == UInt16(kVK_ANSI_E) {
            vm.togglePreview(); return nil
        }
        if flags == .command && kc == UInt16(kVK_ANSI_W) {
            hide(); return nil
        }
        if flags == .command && (kc == UInt16(kVK_ANSI_N) || kc == UInt16(kVK_ANSI_T)) {
            vm.createNewNote(activate: true); return nil
        }
        if flags == .command && kc == UInt16(kVK_Delete) {
            vm.requestDeleteCurrent(); return nil
        }
        if flags == [.command, .shift] && kc == UInt16(kVK_ANSI_RightBracket) {
            vm.selectNext(); return nil
        }
        if flags == [.command, .shift] && kc == UInt16(kVK_ANSI_LeftBracket) {
            vm.selectPrev(); return nil
        }

        // ⌘1 ~ ⌘9 — 텍스트 입력 영역 안에서도 노트 전환을 가로채야 한다.
        if flags == .command, let index = digitKeyIndex(kc) {
            vm.selectIndex(index)
            return nil
        }

        return event
    }

    /// kVK_ANSI_1 ~ kVK_ANSI_9 → 0~8 인덱스. 그 외는 nil.
    private func digitKeyIndex(_ keyCode: UInt16) -> Int? {
        switch Int(keyCode) {
        case kVK_ANSI_1: return 0
        case kVK_ANSI_2: return 1
        case kVK_ANSI_3: return 2
        case kVK_ANSI_4: return 3
        case kVK_ANSI_5: return 4
        case kVK_ANSI_6: return 5
        case kVK_ANSI_7: return 6
        case kVK_ANSI_8: return 7
        case kVK_ANSI_9: return 8
        default: return nil
        }
    }

    /// 패널을 내릴 때 대기 중인 편집을 확정한다 — 디바운스가 끝나기 전에 앱이 죽어도 남도록.
    override func willHide() {
        viewModel?.flushPendingWrites()
    }

    /// 앱 종료 경로 (NoteFeature.teardown). 패널도 명령도 한 번 안 왔으면 viewModel 자체가 없다.
    func flushPendingWrites() {
        viewModel?.flushPendingWrites()
    }

    override func didCreatePanel(_ panel: KeyablePanel) {
        centerUnderMouse(panel, size: Self.panelSize)
    }

    override func configureBeforeShow(_ panel: KeyablePanel) {
        viewModel?.reloadFromDisk()
    }
}
