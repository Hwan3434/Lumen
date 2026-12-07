import XCTest
@testable import Lumen

/// 설치 버튼의 링크 판정과 만들기·지우기. 실제 `~/.local/bin`은 쓰지 않고 임시 폴더만 쓴다.
@MainActor
final class CommandLineLinkTests: XCTestCase {
    private var root: URL!
    private var target: URL!
    private var link: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("CommandLineLinkTests-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        target = root.appendingPathComponent("Lumen.app/Contents/MacOS/Lumen")
        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("app".utf8).write(to: target)
        // 링크 폴더는 없는 채로 시작한다. 처음 설치할 때 `~/.local/bin`이 없을 수 있다.
        link = root.appendingPathComponent("home/.local/bin/lumen")
    }

    override func tearDownWithError() throws {
        try? fm.removeItem(at: root)
    }

    func testDefaultURLIsLocalBinInHome() {
        XCTAssertEqual(CommandLineLink.defaultURL.path, NSHomeDirectory() + "/.local/bin/lumen")
    }

    func testMissingThenInstallCreatesFolderAndLink() throws {
        XCTAssertEqual(CommandLineLink.state(of: link, target: target), .missing)

        try CommandLineLink.install(link, target: target)

        XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: link.path), target.path)
        XCTAssertEqual(CommandLineLink.state(of: link, target: target), .installed)
    }

    func testInstallTwiceKeepsTheLink() throws {
        try CommandLineLink.install(link, target: target)
        try CommandLineLink.install(link, target: target)
        XCTAssertEqual(CommandLineLink.state(of: link, target: target), .installed)
    }

    func testRelativeLinkToTargetCountsAsInstalled() throws {
        try fm.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: link.path, withDestinationPath: "../../../Lumen.app/Contents/MacOS/Lumen")
        XCTAssertEqual(CommandLineLink.state(of: link, target: target), .installed)
    }

    func testLinkToElsewhereIsStaleAndInstallReplacesIt() throws {
        let old = root.appendingPathComponent("Old/Lumen.app/Contents/MacOS/Lumen").path
        try fm.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: link.path, withDestinationPath: old)

        // 가리키는 앱이 지워져 끊긴 링크도 다른 곳을 가리키는 링크다.
        XCTAssertEqual(CommandLineLink.state(of: link, target: target), .stale(old))

        try CommandLineLink.install(link, target: target)
        XCTAssertEqual(CommandLineLink.state(of: link, target: target), .installed)
    }

    func testRegularFileIsOccupiedAndNeverTouched() throws {
        try fm.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/sh\n".utf8).write(to: link)

        XCTAssertEqual(CommandLineLink.state(of: link, target: target), .occupied)
        XCTAssertThrowsError(try CommandLineLink.install(link, target: target))
        XCTAssertThrowsError(try CommandLineLink.remove(link))
        XCTAssertEqual(try Data(contentsOf: link), Data("#!/bin/sh\n".utf8))
    }

    func testRemoveDeletesOnlyTheLink() throws {
        try CommandLineLink.install(link, target: target)

        try CommandLineLink.remove(link)

        XCTAssertEqual(CommandLineLink.state(of: link, target: target), .missing)
        XCTAssertTrue(fm.fileExists(atPath: target.path), "링크를 지워도 앱은 남아야 해요")
    }

    func testRemoveWhenMissingIsFine() throws {
        XCTAssertNoThrow(try CommandLineLink.remove(link))
    }
}
