import Sparkle
import XCTest
@testable import Lumen

/// `lumen update`와 `lumen update --check`의 판정과 출력. Sparkle 업데이터는 띄우지 않는다.
final class UpdateCommandsTests: XCTestCase {
    private func noUpdate(_ reason: SPUNoUpdateFoundReason) -> NSError {
        NSError(domain: SUSparkleErrorDomain, code: Int(SUError.noUpdateError.rawValue),
                userInfo: [SPUNoUpdateFoundReasonKey: NSNumber(value: reason.rawValue)])
    }

    func testCatalogHasUpdateWithCheckFlag() {
        let spec = CommandCatalog.update
        XCTAssertTrue(CommandCatalog.all.contains(spec))
        XCTAssertEqual(spec.usage, "lumen update [--check]")
        XCTAssertTrue(LumenCLI.helpText(specs: CommandCatalog.all).contains("lumen update [--check]"))
    }

    func testOutcomeFromProbe() throws {
        XCTAssertEqual(try UpdateCommands.outcome(found: "1.7.0", error: nil, latest: nil), .available("1.7.0"))
        XCTAssertEqual(try UpdateCommands.outcome(found: nil, error: nil, latest: nil), .upToDate)
        let current = UpdateCommands.LatestItem(version: "1.6.14", isNewer: false)
        XCTAssertEqual(try UpdateCommands.outcome(found: nil, error: noUpdate(.onLatestVersion), latest: current), .upToDate,
                       "새 버전이 없을 때 Sparkle은 오류로 알린다")
        let offline = NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)
        XCTAssertThrowsError(try UpdateCommands.outcome(found: nil, error: offline, latest: nil)) { error in
            XCTAssertTrue((error as? CommandFailure)?.message.hasPrefix("업데이트를 확인하지 못했어요") ?? false)
        }
    }

    /// 「이 버전 건너뛰기」로 넘긴 버전은 확인이 찾지 않는다. 최근 항목이 더 새것이면 있다고 답한다.
    func testSkippedVersionStillCountsAsAvailable() throws {
        let newer = UpdateCommands.LatestItem(version: "1.7.0", isNewer: true)
        XCTAssertEqual(try UpdateCommands.outcome(found: nil, error: noUpdate(.unknown), latest: newer), .available("1.7.0"))
    }

    func testUnsupportedSystemIsNotUpToDate() throws {
        let newer = UpdateCommands.LatestItem(version: "1.7.0", isNewer: true)
        XCTAssertEqual(try UpdateCommands.outcome(found: nil, error: noUpdate(.systemIsTooOld), latest: newer),
                       .unsupported(latest: "1.7.0", reason: "macOS가 너무 오래됐어요"))
        XCTAssertEqual(try UpdateCommands.outcome(found: nil, error: noUpdate(.hardwareDoesNotSupportARM64), latest: nil),
                       .unsupported(latest: nil, reason: "Intel Mac은 지원하지 않아요"))
    }

    func testCheckOutput() {
        let available = UpdateCommands.checkOutput(.available("1.7.0"), current: "1.6.14")
        XCTAssertEqual(available.text, "새 버전이 있어요: 1.7.0(지금 1.6.14). lumen update로 설치할 수 있어요\n")
        XCTAssertEqual(available.result, .object(["current": .string("1.6.14"), "latest": .string("1.7.0"), "available": .bool(true)]))

        let unsupported = UpdateCommands.checkOutput(.unsupported(latest: "1.7.0", reason: "macOS가 너무 오래됐어요"), current: "1.6.14")
        XCTAssertEqual(unsupported.text, "새 버전(1.7.0)은 이 Mac에 설치할 수 없어요: macOS가 너무 오래됐어요(지금 1.6.14)\n")
        XCTAssertEqual(unsupported.result, .object(["current": .string("1.6.14"), "latest": .string("1.7.0"),
                                                    "available": .bool(false), "reason": .string("macOS가 너무 오래됐어요")]))

        let upToDate = UpdateCommands.checkOutput(.upToDate, current: "1.6.14")
        XCTAssertEqual(upToDate.text, "최신 버전이에요(1.6.14)\n")
        XCTAssertEqual(upToDate.result, .object(["current": .string("1.6.14"), "latest": .string("1.6.14"), "available": .bool(false)]))
    }
}
