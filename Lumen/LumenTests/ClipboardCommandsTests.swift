import XCTest
@testable import Lumen

/// 클립보드 명령(문서 2장, 4장): 스위치가 꺼져 있으면 오류, 검색 기준은 화면과 같고, 이미지는 내보내지 않고,
/// 개수와 글자 수에 상한이 있다. 기록 목록을 받아 답을 만드는 순수 함수로 보고, `ClipboardStore.shared`는 부르지 않는다.
@MainActor
final class ClipboardCommandsTests: XCTestCase {
    private let date = DateParsers.ymd.date(from: "2026-12-07")!.addingTimeInterval(8 * 3600 + 15 * 60)

    private func text(_ body: String, app: String? = "Safari") -> ClipboardItem {
        ClipboardItem(date: date, text: body, fileURLs: nil, sourceApp: app)
    }

    private func file(_ paths: [String]) -> ClipboardItem {
        ClipboardItem(date: date, text: nil, fileURLs: paths.map { URL(fileURLWithPath: $0) }, sourceApp: "Finder")
    }

    private func image() -> ClipboardItem {
        ClipboardItem(date: date, text: nil, fileURLs: nil, imagePath: "/tmp/송장.png")
    }

    private func failure(_ body: () throws -> CommandOutput) -> String? {
        do {
            _ = try body()
            return nil
        } catch let failure as CommandFailure {
            return failure.message
        } catch {
            return "\(error)"
        }
    }

    func testRefusesWhileTheSwitchIsOff() {
        XCTAssertEqual(failure { try ClipboardCommands.search([text("송장 번호 123")], query: "송장", isAllowed: false) },
                       "클립보드 검색이 꺼져 있어요. Lumen 설정 › 명령줄에서 켜 주세요")
    }

    func testEmptyQueryIsAnError() {
        XCTAssertEqual(failure { try ClipboardCommands.search([text("a")], query: "  ", isAllowed: true) }, "검색어가 비었어요")
    }

    func testFindsTextAndFileItemsButNotImages() throws {
        let history = [text("송장 번호 123\n둘째 줄"), file(["/Users/me/Desktop/송장.pdf", "/Users/me/Desktop/영수증.pdf"]),
                       image(), text("관계없는 글")]

        let output = try ClipboardCommands.search(history, query: "송장", isAllowed: true)

        XCTAssertEqual(output.text, """
        2026-12-07 08:15  텍스트  Safari
        송장 번호 123
        둘째 줄

        2026-12-07 08:15  파일  Finder
        /Users/me/Desktop/송장.pdf
        /Users/me/Desktop/영수증.pdf

        """, "글은 본문을, 파일은 경로를 한 줄에 하나씩. 이미지 항목은 빠진다")
    }

    func testCRLFBodyGetsNoExtraBlankLine() throws {
        let output = try ClipboardCommands.search([text("윈도 글\r\n"), text("윈도 둘째")], query: "윈도", isAllowed: true)
        XCTAssertEqual(output.text, "2026-12-07 08:15  텍스트  Safari\n윈도 글\r\n\n2026-12-07 08:15  텍스트  Safari\n윈도 둘째\n")
    }

    func testMatchesLikeTheClipboardPanel() throws {
        let late = text(String(repeating: "가", count: 300) + " 비밀")
        let output = try ClipboardCommands.search([text("Hello World"), late], query: "WORLD", isAllowed: true)
        guard case .object(let root) = output.result, case .array(let items)? = root["items"] else { return XCTFail() }
        XCTAssertEqual(items.count, 1, "대소문자를 가리지 않고, 앞 200자 밖의 글은 찾지 않는다(화면과 같음)")
        XCTAssertEqual(try ClipboardCommands.search([late], query: "비밀", isAllowed: true).text, "찾은 항목이 없어요\n")
    }

    func testLimitsItemsAndCharacters() throws {
        let many = (0..<25).map { text("메모 \($0)", app: nil) }
        let output = try ClipboardCommands.search(many, query: "메모", isAllowed: true)
        guard case .object(let root) = output.result, case .array(let items)? = root["items"] else { return XCTFail() }
        XCTAssertEqual(items.count, 20)
        XCTAssertEqual(root["more"], .bool(true))
        XCTAssertTrue(output.text.hasPrefix("2026-12-07 08:15  텍스트\n메모 0\n"), "최근 것(기록의 앞)부터")
        XCTAssertTrue(output.text.hasSuffix("25개 중 앞의 20개만 보여요. 검색어를 더 좁혀 주세요\n"), output.text)

        let long = text("긴글" + String(repeating: "x", count: 5000))
        let cut = try ClipboardCommands.search([long], query: "긴글", isAllowed: true)
        guard case .object(let cutRoot) = cut.result, case .array(let cutItems)? = cutRoot["items"],
              case .object(let item) = cutItems.first, case .string(let body)? = item["text"] else { return XCTFail() }
        XCTAssertEqual(body.count, 4000)
        XCTAssertEqual(item["truncated"], .bool(true))
        XCTAssertTrue(cut.text.hasSuffix("…(4000자에서 잘랐어요)\n"))
    }

    func testJSONShape() throws {
        let note = text("송장 번호 123")
        let pdf = file(["/Users/me/송장.pdf"])
        let output = try ClipboardCommands.search([note, pdf], query: "송장", isAllowed: true)

        // 08:15에 지금 시간대의 오프셋을 붙인 모양(`2026-12-07T08:15:00+09:00`). 구현과 다른 길로 만든다.
        let seconds = TimeZone.current.secondsFromGMT(for: date)
        let offset = seconds == 0 ? "Z"
            : String(format: "%@%02d:%02d", seconds < 0 ? "-" : "+", abs(seconds) / 3600, abs(seconds) % 3600 / 60)
        let stamp = "2026-12-07T08:15:00\(offset)"
        XCTAssertEqual(output.result, .object([
            "query": .string("송장"),
            "more": .bool(false),
            "items": .array([
                .object(["id": .string(note.id.uuidString), "date": .string(stamp), "kind": .string("text"),
                         "text": .string("송장 번호 123"), "truncated": .bool(false), "sourceApp": .string("Safari")]),
                .object(["id": .string(pdf.id.uuidString), "date": .string(stamp), "kind": .string("file"),
                         "paths": .array([.string("/Users/me/송장.pdf")]), "truncated": .bool(false), "sourceApp": .string("Finder")]),
            ]),
        ]))
    }

    // MARK: - 명령 이름과 인자, 스위치

    func testClipboardFeatureServesTheCatalogSpec() {
        XCTAssertEqual(ClipboardFeature().commands.map(\.spec), [CommandCatalog.clipboardSearch])
        XCTAssertTrue(CommandCatalog.all.contains(CommandCatalog.clipboardSearch))
    }

    func testCLIParsesClipboardSearch() {
        guard case .success(.send(let request, _)) = CLIArguments.parse(["clipboard", "search", "송장", "번호"],
                                                                        specs: CommandCatalog.all, readStdin: { nil })
        else { return XCTFail() }
        XCTAssertEqual(request, CommandRequest(command: "clipboard.search", arguments: ["query": "송장 번호"]))
        guard case .failure = CLIArguments.parse(["clipboard", "search"], specs: CommandCatalog.all, readStdin: { "표준 입력" })
        else { return XCTFail("검색어가 빠지면 쓰는 법 오류. 표준 입력은 읽지 않는다") }
    }

    func testSwitchIsOffByDefault() throws {
        let suite = "ClipboardCommandsTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertFalse(CommandSettings.allowsClipboardSearch(in: defaults), "켠 적이 없으면 꺼져 있다")
        CommandSettings.setAllowsClipboardSearch(true, in: defaults)
        XCTAssertTrue(defaults.bool(forKey: "cli.clipboardSearch"), "키 이름은 StorageShapeTests가 고정한다")
        XCTAssertTrue(CommandSettings.allowsClipboardSearch(in: defaults))
    }
}
