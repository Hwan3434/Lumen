import XCTest
import SwiftUI
@testable import Lumen

/// 설정 › 명령줄 탭을 그려 PNG로 남긴다. `TEST_RUNNER_LUMEN_SNAPSHOT_DIR`를 주면 그 폴더에, 아니면 임시 폴더에 쓴다.
@MainActor
final class CommandLineSettingsSnapshotTests: XCTestCase {
    func testRenderCommandLineTab() throws {
        SnapshotEnvironment.applyUIOverrides()
        defer { SnapshotEnvironment.restoreUI() }

        let view = CommandLineSettingsTab(action: SettingsActionViewModel())
            .frame(width: 560, height: 360)
            .background(LumenTokens.Palette.surface)
            .environment(\.colorScheme, SnapshotEnvironment.colorScheme)
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(x: 0, y: 0, width: 560, height: 360)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = SnapshotEnvironment.appearance
        window.contentView = hosting
        window.setIsVisible(true)
        defer { window.setIsVisible(false) }
        hosting.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))

        let rep = try XCTUnwrap(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds), "캡처 실패")
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        let dir = ProcessInfo.processInfo.environment["LUMEN_SNAPSHOT_DIR"]
            .map { URL(fileURLWithPath: $0) } ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let out = dir.appendingPathComponent("settings-command-line.png")
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: out)
        print("[snapshot] \(out.path)")
    }
}
