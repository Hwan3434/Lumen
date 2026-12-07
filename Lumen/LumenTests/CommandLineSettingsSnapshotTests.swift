import XCTest
import SwiftUI
@testable import Lumen

/// 설정 › 명령줄 탭을 그려 PNG로 남긴다. `TEST_RUNNER_LUMEN_SNAPSHOT_DIR`를 주면 그 폴더에, 아니면 임시 폴더에 쓴다.
/// 링크는 임시 폴더에 두어 실제 `~/.local/bin`을 읽지도 쓰지도 않는다. 설치 전, 설치 뒤, 다른 곳을 가리킬 때, 링크가 아닌 파일일 때를 한 장씩 그린다.
@MainActor
final class CommandLineSettingsSnapshotTests: XCTestCase {
    func testRenderCommandLineTab() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("CommandLineSnapshot-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let link = root.appendingPathComponent(".local/bin/lumen")
        let target = root.appendingPathComponent("Lumen.app/Contents/MacOS/Lumen")

        try render(link: link, target: target, name: "settings-command-line.png")
        try CommandLineLink.install(link, target: target)
        try render(link: link, target: target, name: "settings-command-line-installed.png")
        // 앱을 옮긴 뒤: 링크가 옛 자리(상대 경로)를 가리킨다.
        try FileManager.default.removeItem(at: link)
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "../../Old/Lumen.app/Contents/MacOS/Lumen")
        try render(link: link, target: target, name: "settings-command-line-stale.png")
        // 링크가 아닌 파일: 버튼 없이 알리기만 한다.
        try FileManager.default.removeItem(at: link)
        try Data("#!/bin/sh\n".utf8).write(to: link)
        try render(link: link, target: target, name: "settings-command-line-occupied.png")
    }

    private func render(link: URL, target: URL, name: String) throws {
        SnapshotEnvironment.applyUIOverrides()
        defer { SnapshotEnvironment.restoreUI() }

        let view = CommandLineSettingsTab(action: SettingsActionViewModel(), link: link, target: target)
            .frame(width: 560, height: 520)
            .background(LumenTokens.Palette.surface)
            .environment(\.colorScheme, SnapshotEnvironment.colorScheme)
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(x: 0, y: 0, width: 560, height: 520)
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
        let out = dir.appendingPathComponent(name)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: out)
        print("[snapshot] \(out.path)")
    }
}
