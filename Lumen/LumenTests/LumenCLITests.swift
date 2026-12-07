import XCTest
@testable import Lumen

/// 명령줄 도구의 시작점 가르기, 인자 풀기, 출력, 종료 코드. 소켓에 닿지 않고 보내기를 바꿔 끼운다.
final class LumenCLITests: XCTestCase {
    // 기능 명령이 아직 없어도 인자 풀기를 시험할 수 있게 모양만 같은 가짜 목록을 쓴다.
    private let specs: [CommandSpec] = [
        CommandSpec(name: "notes.list", summary: "목록", example: "lumen notes list"),
        CommandSpec(name: "notes.read", arguments: [.init(name: "id", label: "id")], summary: "읽기", example: ""),
        CommandSpec(name: "notes.new", arguments: [.init(name: "text", label: "글", isOptional: true, readsStdin: true, takesRest: true)],
                    summary: "만들기", example: ""),
        CommandSpec(name: "schedule.list", options: [.init(name: "from", label: "날짜", isDate: true),
                                                    .init(name: "to", label: "날짜", isDate: true)],
                    summary: "기간", example: ""),
        CommandSpec(name: "clipboard.search", arguments: [.init(name: "query", label: "검색어", takesRest: true)], summary: "찾기", example: ""),
        CommandSpec(name: "update", options: [.init(name: "check", label: "", isOptional: true, isFlag: true)], summary: "업데이트", example: ""),
    ]

    private func parse(_ words: [String], stdin: String? = nil) -> Result<CLIArguments.Action, CLIArguments.UsageError> {
        CLIArguments.parse(words, specs: specs, readStdin: { stdin })
    }

    private func request(_ words: [String], stdin: String? = nil) -> (CommandRequest, Bool)? {
        guard case .success(.send(let request, let json)) = parse(words, stdin: stdin) else { return nil }
        return (request, json)
    }

    private func isUsageError(_ words: [String], stdin: String? = nil) -> Bool {
        if case .failure = parse(words, stdin: stdin) { return true }
        return false
    }

    // MARK: - 시작점 가르기

    func testHandlesOnlyCommandInvocations() {
        let app = "/Users/me/Applications/Lumen.app/Contents/MacOS/Lumen"
        XCTAssertFalse(LumenCLI.handles([app]), "인자 없이 뜨면 앱이다(Finder, 로그인 항목, Sparkle 재시작)")
        XCTAssertFalse(LumenCLI.handles([app, "-NSDocumentRevisionsDebugMode", "YES"]), "-로 시작하는 인자는 macOS와 Xcode가 붙인다")
        XCTAssertFalse(LumenCLI.handles([app, "-psn_0_12345"]))
        XCTAssertTrue(LumenCLI.handles([app, "notes", "list"]))
        XCTAssertTrue(LumenCLI.handles([app, "help"]))
        XCTAssertTrue(LumenCLI.handles([app, "nonsense"]), "모르는 낱말도 CLI가 받아 쓰는 법 오류로 끝낸다. 두 번째 Lumen을 띄우지 않는다")
        XCTAssertTrue(LumenCLI.handles(["/Users/me/.local/bin/lumen"]), "lumen 링크로 불리면 인자가 없어도 CLI다")
        XCTAssertTrue(LumenCLI.handles(["lumen", "--json"]))
    }

    // MARK: - 인자 풀기

    func testParsesCommandsWithoutArguments() {
        XCTAssertEqual(request(["notes", "list"])?.0, CommandRequest(command: "notes.list", arguments: [:]))
        XCTAssertEqual(request(["notes", "list"])?.1, false)
        XCTAssertEqual(request(["notes", "list", "--json"])?.1, true)
        XCTAssertEqual(request(["--json", "notes", "list"])?.1, true)
    }

    func testParsesPositionalArguments() {
        XCTAssertEqual(request(["notes", "read", "1700-ab"])?.0.arguments, ["id": "1700-ab"])
        XCTAssertEqual(request(["notes", "new", "장 볼 것"])?.0.arguments, ["text": "장 볼 것"])
        XCTAssertEqual(request(["clipboard", "search", "송장", "번호"])?.0.arguments, ["query": "송장 번호"],
                       "마지막 인자는 남은 낱말을 이어 받는다")
    }

    /// `--` 뒤의 낱말은 옵션으로 보지 않고 글로 받는다. 노트에 `--json`이 들어가도 지워지지 않는다.
    func testDoubleDashEndsOptions() {
        XCTAssertEqual(request(["notes", "new", "--", "--json", "--to", "x"])?.0.arguments, ["text": "--json --to x"])
        XCTAssertEqual(request(["notes", "new", "--", "--json"])?.1, false)
        XCTAssertEqual(request(["notes", "new", "--json", "--", "글"])?.1, true, "-- 앞의 --json은 옵션이에요")
        XCTAssertEqual(request(["notes", "new", "--"], stdin: "표준 입력")?.0.arguments, ["text": "표준 입력"])
    }

    func testReadsStdinWhenTextIsOmitted() {
        XCTAssertEqual(request(["notes", "new"], stdin: "첫 줄\n둘째 줄\n")?.0.arguments, ["text": "첫 줄\n둘째 줄\n"])
        XCTAssertTrue(isUsageError(["notes", "new"], stdin: nil), "터미널이 붙어 읽을 것이 없으면 기다리지 않고 쓰는 법 오류")
    }

    func testParsesDateOptions() {
        XCTAssertEqual(request(["schedule", "list", "--from", "2026-12-10", "--to=2026-12-11"])?.0.arguments,
                       ["from": "2026-12-10", "to": "2026-12-11"])
        XCTAssertTrue(isUsageError(["schedule", "list", "--from", "내일", "--to", "2026-12-11"]), "말로 쓴 날짜는 받지 않는다")
        XCTAssertTrue(isUsageError(["schedule", "list", "--from", "2026-13-40", "--to", "2026-12-11"]), "없는 날짜")
        XCTAssertTrue(isUsageError(["schedule", "list", "--from", "2026-12-10"]), "빠진 옵션")
        XCTAssertTrue(isUsageError(["schedule", "list", "--from", "2026-12-10", "--to", "2026-12-11", "--x", "1"]), "모르는 옵션")
        XCTAssertTrue(isUsageError(["schedule", "list", "--from"]), "값 없는 옵션")
    }

    func testParsesFlagOptions() {
        XCTAssertEqual(request(["update"])?.0, CommandRequest(command: "update", arguments: [:]))
        XCTAssertEqual(request(["update", "--check"])?.0.arguments, ["check": "true"])
        XCTAssertEqual(request(["update", "--check", "--json"])?.1, true)
        XCTAssertTrue(isUsageError(["update", "--check=yes"]), "켜고 끄는 옵션은 값을 받지 않는다")
        XCTAssertTrue(isUsageError(["update", "--check", "now"]), "뒤의 낱말을 값으로 삼키지 않고 남은 인자로 본다")
        XCTAssertEqual(specs.last?.usage, "lumen update [--check]")
    }

    func testRejectsWrongUsage() {
        XCTAssertTrue(isUsageError([]))
        XCTAssertTrue(isUsageError(["nonsense"]))
        XCTAssertTrue(isUsageError(["notes"]), "낱말이 모자란 명령")
        XCTAssertTrue(isUsageError(["notes", "read"]), "빠진 인자")
        XCTAssertTrue(isUsageError(["notes", "list", "extra"]), "남는 인자")
        XCTAssertTrue(isUsageError(["notes", "read", "17", "18"]), "이어 받지 않는 인자는 낱말 하나만 받는다")
        guard case .failure(let unknown) = parse(["notes", "list", "--jsn"]) else { return XCTFail("모르는 옵션") }
        XCTAssertTrue(unknown.message.hasPrefix("모르는 옵션이에요: --jsn"), unknown.message)
    }

    func testHelpAndVersionStayLocal() {
        XCTAssertEqual(try parse(["help"]).get(), .help)
        XCTAssertEqual(try parse(["--help"]).get(), .help)
        XCTAssertEqual(try parse(["version"]).get(), .version(json: false))
        XCTAssertEqual(try parse(["version", "--json"]).get(), .version(json: true))
    }

    // MARK: - 출력과 종료 코드

    private struct Captured {
        var out = ""
        var err = ""
    }

    private func run(_ words: [String], stdin: String? = nil,
                     send: (CommandRequest) throws -> CommandResponse) -> (LumenCLI.ExitCode, Captured) {
        var captured = Captured()
        let io = LumenCLI.IO(out: { captured.out += $0 }, err: { captured.err += $0 }, readStdin: { stdin })
        let code = LumenCLI.run(["lumen"] + words, specs: specs, io: io, send: send)
        return (code, captured)
    }

    private let sampleOutput = CommandOutput(
        text: "1700-ab  장 볼 것\n",
        result: .object(["notes": .array([.object(["id": .string("1700-ab"), "title": .string("장 볼 것")])])])
    )

    func testPrintsHumanTextByDefault() {
        let (code, io) = run(["notes", "list"]) { _ in .success(self.sampleOutput) }
        XCTAssertEqual(code, .success)
        XCTAssertEqual(io.out, "1700-ab  장 볼 것\n")
        XCTAssertEqual(io.err, "")
    }

    /// 줄바꿈은 명령이 정한다. 끝 줄바꿈 없는 본문을 `> 파일`로 받아도 같아야 한다.
    func testPrintsTextAsIs() {
        let body = CommandOutput(text: "끝 줄바꿈 없음", result: .null)
        XCTAssertEqual(run(["notes", "read", "1"]) { _ in .success(body) }.1.out, "끝 줄바꿈 없음")
    }

    func testPrintsOneJSONValueWithJSONFlag() throws {
        let (code, io) = run(["notes", "list", "--json"]) { _ in .success(self.sampleOutput) }
        XCTAssertEqual(code, .success)
        XCTAssertEqual(io.out, #"{"notes":[{"id":"1700-ab","title":"장 볼 것"}]}"# + "\n")
    }

    func testSendsTheParsedRequest() {
        var sent: CommandRequest?
        _ = run(["notes", "read", "1700"]) { request in
            sent = request
            return .success(self.sampleOutput)
        }
        XCTAssertEqual(sent, CommandRequest(command: "notes.read", arguments: ["id": "1700"]))
    }

    func testExitCodes() {
        let failed = run(["notes", "read", "x"]) { _ in .failure("그런 노트가 없어요: x") }
        XCTAssertEqual(failed.0, .failed)
        XCTAssertEqual(failed.1.out, "", "실패는 표준 출력에 아무것도 내지 않는다")
        XCTAssertTrue(failed.1.err.contains("그런 노트가 없어요: x"))

        let usage = run(["nonsense"]) { _ in XCTFail("쓰는 법 오류는 앱에 보내지 않는다"); return .failure("") }
        XCTAssertEqual(usage.0, .usage)
        XCTAssertFalse(usage.1.err.isEmpty)

        let off = run(["notes", "list"]) { _ in throw CommandSocket.SendFailure.notRunning }
        XCTAssertEqual(off.0, .notRunning)
        XCTAssertTrue(off.1.err.contains("Lumen이 꺼져 있어요"))

        let slow = run(["notes", "list"]) { _ in throw CommandSocket.SendFailure.timedOut }
        XCTAssertEqual(slow.0, .failed)

        XCTAssertEqual(LumenCLI.ExitCode.success.rawValue, 0)
        XCTAssertEqual(LumenCLI.ExitCode.failed.rawValue, 1)
        XCTAssertEqual(LumenCLI.ExitCode.usage.rawValue, 2)
        XCTAssertEqual(LumenCLI.ExitCode.notRunning.rawValue, 3)
    }

    func testHelpAndVersionDoNotNeedTheApp() throws {
        let noApp: (CommandRequest) throws -> CommandResponse = { _ in throw CommandSocket.SendFailure.notRunning }

        let help = run(["help"], send: noApp)
        XCTAssertEqual(help.0, .success)
        XCTAssertTrue(help.1.out.contains("lumen notes read <id>"), "도움말은 명령 목록의 쓰는 법을 싣는다")
        XCTAssertTrue(help.1.out.contains("--json"))

        let version = run(["version"], send: noApp)
        XCTAssertEqual(version.0, .success)
        XCTAssertTrue(version.1.out.hasPrefix("Lumen "))

        let json = run(["version", "--json"], send: noApp)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.1.out.utf8)) as? [String: String])
        XCTAssertEqual(Set(object.keys), ["version", "build"])
    }

    /// `~/.local/bin/lumen` 링크로 불리면 `Bundle.main`이 링크가 있는 폴더를 번들로 알아 버전이 비었다(재 본 결과).
    /// 실행 파일을 띄우지 않고, 가짜 번들과 그 실행 파일을 가리키는 링크로 번들 찾기만 시험한다.
    func testFindsTheAppBundleThroughASymlink() throws {
        let root = URL(fileURLWithPath: "/tmp/lumen-link-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: root) }
        let app = root.appendingPathComponent("Fake.app")
        let macOS = app.appendingPathComponent("Contents/MacOS")
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        let executable = macOS.appendingPathComponent("Fake")
        try Data().write(to: executable)
        let plist: [String: Any] = ["CFBundleIdentifier": "com.example.fake", "CFBundleShortVersionString": "9.8.7"]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: app.appendingPathComponent("Contents/Info.plist"))
        let bin = root.appendingPathComponent("bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let link = bin.appendingPathComponent("lumen")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: executable)

        XCTAssertEqual(LumenCLI.appBundleURL(executable: link).resolvingSymlinksInPath().path, app.resolvingSymlinksInPath().path)
        XCTAssertEqual(LumenCLI.appBundleURL(executable: executable).resolvingSymlinksInPath().path, app.resolvingSymlinksInPath().path)
        XCTAssertEqual(Bundle(url: LumenCLI.appBundleURL(executable: link))?.infoDictionary?["CFBundleShortVersionString"] as? String,
                       "9.8.7")
    }

    func testNoArgumentsShowsUsage() {
        let (code, io) = run([]) { _ in .failure("") }
        XCTAssertEqual(code, .usage)
        XCTAssertTrue(io.err.contains("lumen help"))
    }

    // MARK: - 요청과 답의 JSON 모양

    /// 소켓의 요청과 답은 MCP 같은 다른 입구도 기댈 모양이다. 키 이름이 바뀌면 깨지게 한다.
    func testWireShapeIsFixed() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let request = try encoder.encode(CommandRequest(command: "notes.read", arguments: ["id": "1"]))
        XCTAssertEqual(String(decoding: request, as: UTF8.self), #"{"arguments":{"id":"1"},"command":"notes.read"}"#)

        let success = try encoder.encode(CommandResponse.success(CommandOutput(text: "t", result: .object(["n": .number(3)]))))
        XCTAssertEqual(String(decoding: success, as: UTF8.self), #"{"ok":true,"result":{"n":3},"text":"t"}"#)

        let failure = try encoder.encode(CommandResponse.failure("없어요"))
        XCTAssertEqual(String(decoding: failure, as: UTF8.self), #"{"error":"없어요","ok":false}"#)

        let roundTrip = try JSONDecoder().decode(CommandResponse.self, from: success)
        XCTAssertEqual(roundTrip.result, .object(["n": .number(3)]))
    }
}
