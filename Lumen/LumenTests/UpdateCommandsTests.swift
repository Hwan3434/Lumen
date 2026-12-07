import Sparkle
import XCTest
@testable import Lumen

/// `lumen update`와 `lumen update --check`의 판정과 출력. Sparkle 업데이터는 띄우지 않는다.
final class UpdateCommandsTests: XCTestCase {
    func testCatalogHasUpdateWithCheckFlag() {
        let spec = CommandCatalog.update
        XCTAssertTrue(CommandCatalog.all.contains(spec))
        XCTAssertEqual(spec.usage, "lumen update [--check]")
        XCTAssertTrue(LumenCLI.helpText(specs: CommandCatalog.all).contains("lumen update [--check]"))
    }

    func testOutcomeFromProbe() throws {
        XCTAssertEqual(try UpdateCommands.outcome(found: "1.7.0", error: nil), .available("1.7.0"))
        XCTAssertEqual(try UpdateCommands.outcome(found: nil, error: nil), .upToDate)
        let noUpdate = NSError(domain: SUSparkleErrorDomain, code: Int(SUError.noUpdateError.rawValue))
        XCTAssertEqual(try UpdateCommands.outcome(found: nil, error: noUpdate), .upToDate,
                       "새 버전이 없을 때 Sparkle은 오류로 알린다")
        let offline = NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)
        XCTAssertThrowsError(try UpdateCommands.outcome(found: nil, error: offline)) { error in
            XCTAssertTrue((error as? CommandFailure)?.message.hasPrefix("업데이트를 확인하지 못했어요") ?? false)
        }
    }

    func testCheckOutput() {
        let available = UpdateCommands.checkOutput(.available("1.7.0"), current: "1.6.14")
        XCTAssertEqual(available.text, "새 버전이 있어요: 1.7.0(지금 1.6.14). lumen update로 설치할 수 있어요\n")
        XCTAssertEqual(available.result, .object(["current": .string("1.6.14"), "latest": .string("1.7.0"), "available": .bool(true)]))

        let upToDate = UpdateCommands.checkOutput(.upToDate, current: "1.6.14")
        XCTAssertEqual(upToDate.text, "최신 버전이에요(1.6.14)\n")
        XCTAssertEqual(upToDate.result, .object(["current": .string("1.6.14"), "latest": .string("1.6.14"), "available": .bool(false)]))
    }
}
