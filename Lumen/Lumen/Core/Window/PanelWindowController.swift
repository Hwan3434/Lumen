import AppKit
import SwiftUI

/// KeyablePanel 기반 floating window controller의 공통 base class.
/// 생명주기(show/hide), 스페이스 전환 감지, 이전 앱 복귀 제어를 담당한다.
/// Subclass는 `createPanel()`을 override하고 필요 시 hook을 구현한다.
class PanelWindowController: NSObject {
    /// 모든 인스턴스가 init 시 자동 등록된다. focusTopVisible()이 이 목록을 순회한다.
    private static let registry = NSHashTable<PanelWindowController>.weakObjects()

    /// 모든 인스턴스가 공유하는 단일 "앱 활성화" 옵저버.
    /// 패널이 열려 있는 동안 사용자가 다른 앱으로 전환하면 그 앱을 새 복귀 대상으로 갱신.
    /// Lumen 자신은 제외해야 패널 활성화가 자기 자신을 previousApp으로 덮어쓰지 않는다.
    private static let appActivateObserver: Any = {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app != NSRunningApplication.current else { return }
            for controller in registry.allObjects where controller.isVisible {
                controller.panel?.previousApp = app
            }
        }
    }()

    var panel: KeyablePanel?

    /// 단일 패널 정책: true면 show 시 다른 exclusive 패널을 모두 닫고,
    /// 다른 exclusive 패널이 show 될 때 자기도 닫힘. Note처럼 "옆에 그냥 떠 있어도
    /// 좋은" 패널만 false로 설정해 정책 밖에 둔다.
    var isExclusive: Bool { true }

    private var spaceObserver: Any?
    /// 패널이 열린 뒤 스페이스가 바뀌었으면 hide 시 이전 앱 activate 금지
    /// (그렇지 않으면 다른 스페이스에서 닫을 때 이전 스페이스로 딸려감).
    private var spaceChangedSinceShow = false

    override init() {
        super.init()
        Self.registry.add(self)
        _ = Self.appActivateObserver
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, self.panel?.isVisible == true else { return }
            self.spaceChangedSinceShow = true
            self.panel?.activatePreviousAppOnClose = false
        }
    }

    deinit {
        if let obs = spaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
        }
    }

    /// 현재 visible한 패널 중 z-order 기준 최상단으로 키보드 포커스 복귀. 없으면 no-op.
    static func focusTopVisible() {
        let controllers = registry.allObjects
        for window in NSApp.orderedWindows where window is KeyablePanel && window.isVisible {
            if let controller = controllers.first(where: { $0.panel === window }) {
                NSApp.activate()
                controller.panel?.makeKeyAndOrderFront(nil)
                return
            }
        }
    }

    var isVisible: Bool { panel?.isVisible ?? false }

    func toggle() {
        if isVisible { hide() } else { show() }
    }

    func show() {
        let isFirstShow = panel == nil
        if isFirstShow {
            let p = createPanel()
            p.onOrderOut = { [weak self] in self?.willHide() }
            self.panel = p
            didCreatePanel(p)
        }
        guard let panel else { return }

        if isExclusive { Self.hideOtherExclusivePanels(except: self) }

        spaceChangedSinceShow = false
        panel.activatePreviousAppOnClose = true
        panel.previousApp = NSWorkspace.shared.frontmostApplication

        configureBeforeShow(panel)
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate()
        didShow(panel)
    }

    /// `caller`를 제외한 모든 visible exclusive 패널을 닫는다.
    /// 이전 앱 복귀를 막아 — 우리 앱 안에서의 패널 전환은 외부 앱에 포커스를 보내지 않는다.
    private static func hideOtherExclusivePanels(except caller: PanelWindowController) {
        for controller in registry.allObjects where controller !== caller {
            guard controller.isExclusive, controller.isVisible else { continue }
            controller.hide(activatePreviousApp: false)
        }
    }

    func hide(activatePreviousApp: Bool = true) {
        let shouldActivate = activatePreviousApp && !spaceChangedSinceShow
        panel?.activatePreviousAppOnClose = shouldActivate
        panel?.orderOut(nil)
        panel?.activatePreviousAppOnClose = true
    }

    // MARK: - Subclass interface

    /// 최초 show 시 1회 호출 — panel 생성 및 설정을 구현한다.
    func createPanel() -> KeyablePanel {
        fatalError("Subclass must override createPanel()")
    }

    /// 모든 패널이 공유하는 기본 설정으로 KeyablePanel을 만든다. Subclass의 `createPanel()`에서 쓴다.
    /// borderless·fullSizeContentView·nonactivatingPanel에 `extraStyle`을 더하고,
    /// floating·모든 스페이스·투명 배경·그림자·닫아도 해제 안 함으로 설정한다. 크기는 `densityContentSize`다.
    func makePanel(extraStyle: NSWindow.StyleMask = []) -> KeyablePanel {
        let panel = KeyablePanel(
            contentRect: NSRect(origin: .zero, size: panelSize),
            styleMask: [.borderless, .fullSizeContentView, .nonactivatingPanel, extraStyle],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = .canJoinAllSpaces
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isOpaque = false
        panel.isReleasedWhenClosed = false
        return panel
    }

    /// 마우스가 있는 화면 한가운데에 패널을 놓는다. 매번 가운데로 되돌릴 패널은 `configureBeforeShow`에서,
    /// 사용자가 옮긴 자리를 기억할 패널(노트, 일정)은 `didCreatePanel`에서 부른다.
    func centerUnderMouse(_ panel: KeyablePanel) {
        let size = panelSize
        let frame = NSScreen.underMouse.visibleFrame
        panel.setFrame(
            NSRect(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2,
                   width: size.width, height: size.height),
            display: true
        )
    }

    /// panel 생성 직후 1회 호출 — 초기 위치 지정 등 1회성 설정.
    func didCreatePanel(_ panel: KeyablePanel) {}

    /// 매 show마다 makeKeyAndOrderFront 직전에 호출 — 매번 재설정이 필요한 상태.
    func configureBeforeShow(_ panel: KeyablePanel) {}

    /// 매 show마다 activate 직후에 호출 — event monitor 등록 등.
    func didShow(_ panel: KeyablePanel) {}

    /// 보이던 패널이 내려갈 때마다 호출 — event monitor 해제 등.
    /// `hide()`뿐 아니라 패널에 `orderOut`을 직접 부르는 경로에서도 불린다(`KeyablePanel.onOrderOut`).
    func willHide() {}

    /// 화면 밀도에 따른 패널 크기. nil이면 밀도가 바뀌어도 크기를 건드리지 않는다.
    var densityContentSize: NSSize? { nil }

    /// `makePanel`·`centerUnderMouse`가 쓰는 크기. 이 둘을 쓰는 패널은 `densityContentSize`를 준다.
    private var panelSize: NSSize {
        guard let size = densityContentSize else {
            fatalError("makePanel·centerUnderMouse를 쓰는 subclass는 densityContentSize를 override해야 한다")
        }
        return size
    }

    /// 밀도가 바뀌면 이미 만들어진 패널을 새 크기로 맞춘다. 가운데 위치는 유지한다.
    /// 내용(SwiftUI)은 토큰을 읽고 있어 스스로 다시 그려진다.
    static func applyDensityToPanels() {
        for controller in registry.allObjects {
            guard let panel = controller.panel, let size = controller.densityContentSize else { continue }
            let old = panel.frame
            let frame = NSRect(x: old.midX - size.width / 2, y: old.midY - size.height / 2,
                               width: size.width, height: size.height)
            panel.setFrame(frame, display: panel.isVisible, animate: false)
        }
    }
}
