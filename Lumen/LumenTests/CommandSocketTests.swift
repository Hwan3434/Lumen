import Darwin
import XCTest
@testable import Lumen

/// 명령 소켓의 왕복, 다른 Lumen의 소켓을 빼앗지 않기, 남은 파일 치우기, 기능 명령 찾기.
/// 실제 경로(`Application Support/Lumen`)는 쓰지 않는다. 설치된 Lumen과 부딪히지 않게 짧은 임시 경로를 쓴다
/// (유닉스 소켓 경로는 104바이트를 넘지 못해 테스트의 긴 임시 폴더는 쓸 수 없다).
final class CommandSocketTests: XCTestCase {
    private var path = ""
    private var servers: [CommandSocketServer] = []

    override func setUp() {
        super.setUp()
        path = "/tmp/lumen-test-\(UUID().uuidString.prefix(8)).sock"
    }

    override func tearDown() {
        servers.forEach { $0.stop() }
        servers = []
        unlink(path)
        super.tearDown()
    }

    private func startServer(reply: String) -> CommandSocketServer.StartResult {
        let server = CommandSocketServer(path: path) { request in
            .success(CommandOutput(text: "\(reply):\(request.command)", result: .object(["arguments": .object(
                request.arguments.mapValues { .string($0) })])))
        }
        servers.append(server)
        return server.start()
    }

    private func send(_ command: String, arguments: [String: String] = [:]) throws -> CommandResponse {
        try CommandSocket.send(CommandRequest(command: command, arguments: arguments), to: path, timeout: 5)
    }

    func testRoundTrip() throws {
        XCTAssertEqual(startServer(reply: "first"), .listening)
        let response = try send("notes.read", arguments: ["id": "1700"])
        XCTAssertEqual(response.ok, true)
        XCTAssertEqual(response.text, "first:notes.read")
        XCTAssertEqual(response.result, .object(["arguments": .object(["id": .string("1700")])]))
    }

    func testSocketFileIsOwnerOnly() throws {
        XCTAssertEqual(startServer(reply: "first"), .listening)
        let attributes = try FileManager.default.attributesOfItem(atPath: path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)
    }

    func testSecondServerDoesNotStealTheSocket() throws {
        XCTAssertEqual(startServer(reply: "first"), .listening)
        XCTAssertEqual(startServer(reply: "second"), .taken)
        XCTAssertEqual(try send("x").text, "first:x", "먼저 뜬 쪽이 계속 답한다")
    }

    func testRemovesLeftoverFileWhenNobodyListens() throws {
        // 비정상 종료가 남긴 소켓 파일: 묶기만 하고 듣지 않은 채 닫는다.
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            _ = path.withCString { strncpy(buffer.baseAddress!.assumingMemoryBound(to: CChar.self), $0, buffer.count - 1) }
        }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        XCTAssertEqual(bound, 0)
        close(fd)
        XCTAssertTrue(FileManager.default.fileExists(atPath: path))

        XCTAssertThrowsError(try send("x")) { XCTAssertEqual($0 as? CommandSocket.SendFailure, .notRunning) }
        XCTAssertEqual(startServer(reply: "fresh"), .listening)
        XCTAssertEqual(try send("x").text, "fresh:x")
    }

    /// 붙기를 거부당해도 곧바로 「꺼져 있음」으로 끝내지 않고 잠깐 다시 붙어 본다.
    /// 써 보기에서 연결이 몰리면 대기열이 차 일부가 거부됐다. 그때 꺼져 있다고 답하면 에이전트가 잘못 안다.
    /// 여기서는 남은 파일에 거부당하는 사이 서버가 뜨는 것으로 같은 상황을 만든다.
    func testRefusedConnectionIsRetriedBeforeGivingUp() throws {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        var address = try XCTUnwrap(CommandSocket.address(for: path))
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        XCTAssertEqual(bound, 0)
        close(fd)

        // 보내기가 먼저 시작해 거부당한 뒤에 서버가 떠야 다시 붙어 보는 길을 지난다.
        var text: String?
        var sendStarted = Date.distantFuture
        let sent = expectation(description: "보냄")
        DispatchQueue.global().async {
            sendStarted = Date()
            text = try? self.send("x").text
            sent.fulfill()
        }
        let started = expectation(description: "서버가 뜸")
        var serverStarted = Date.distantPast
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            serverStarted = Date()
            XCTAssertEqual(self.startServer(reply: "late"), .listening)
            started.fulfill()
        }
        wait(for: [started, sent], timeout: 5)
        XCTAssertLessThan(sendStarted, serverStarted, "서버가 뜨기 전에 보내기 시작해야 다시 붙어 보는지 볼 수 있어요")
        XCTAssertEqual(text, "late:x")
    }

    func testSendWithoutServerIsNotRunning() {
        XCTAssertThrowsError(try send("x")) { XCTAssertEqual($0 as? CommandSocket.SendFailure, .notRunning) }
    }

    func testStopRemovesTheSocketFile() {
        XCTAssertEqual(startServer(reply: "first"), .listening)
        servers.forEach { $0.stop() }
        servers = []
        XCTAssertFalse(FileManager.default.fileExists(atPath: path))
    }

    func testOversizedRequestIsRefusedBeforeSending() {
        XCTAssertEqual(startServer(reply: "first"), .listening)
        let huge = String(repeating: "a", count: CommandSocket.maxRequestBytes + 10)
        XCTAssertThrowsError(try send("x", arguments: ["text": huge])) {
            XCTAssertEqual($0 as? CommandSocket.SendFailure, .broken("보낼 글이 너무 길어요(1024KB까지)"))
        }
    }

    /// 상한을 넘는 줄은 앱이 읽다 말고 끊고, 그 뒤에도 계속 듣는다.
    func testServerCutsOffAnOversizedLine() throws {
        XCTAssertEqual(startServer(reply: "first"), .listening)
        var address = try XCTUnwrap(CommandSocket.address(for: path))
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        defer { close(fd) }
        XCTAssertTrue(CommandSocket.connect(fd, to: &address))
        CommandSocket.prepare(fd, timeout: 5)
        _ = CommandSocket.writeAll(fd, Data(repeating: UInt8(ascii: "a"), count: CommandSocket.maxRequestBytes + 10))
        guard case .closed = CommandSocket.readLine(fd, limit: Int.max) else { return XCTFail("답 없이 끊겨야 해요") }
        XCTAssertEqual(try? send("x").text, "first:x", "끊은 뒤에도 계속 듣는다")
    }

    /// 요청을 보낸 쪽이 답을 받기 전에 끊어도(`lumen` 중 Ctrl+C) 앱이 SIGPIPE로 죽지 않는다.
    /// 써 보기에서 앱이 종료 상태 141로 죽었다. 여기서 죽으면 테스트 호스트째 끝난다.
    func testClientHangingUpBeforeTheReplyDoesNotKillTheApp() throws {
        let server = CommandSocketServer(path: path) { request in
            try? await Task.sleep(nanoseconds: 200_000_000)
            return .success(CommandOutput(text: "late:\(request.command)", result: .null))
        }
        servers.append(server)
        XCTAssertEqual(server.start(), .listening)

        for _ in 0..<3 {
            var address = try XCTUnwrap(CommandSocket.address(for: path))
            let fd = socket(AF_UNIX, SOCK_STREAM, 0)
            XCTAssertTrue(CommandSocket.connect(fd, to: &address))
            XCTAssertTrue(CommandSocket.writeAll(fd, Data(#"{"command":"x","arguments":{}}"#.utf8 + [UInt8(ascii: "\n")])))
            close(fd)
        }
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertEqual(try send("y").text, "late:y", "끊긴 연결에 답을 쓴 뒤에도 살아서 답한다")
    }

    func testTooLongPathFailsClearly() {
        path = "/tmp/" + String(repeating: "p", count: 120) + ".sock"
        guard case .failed = startServer(reply: "first") else { return XCTFail("긴 경로는 잘리지 않고 실패해야 해요") }
        XCTAssertThrowsError(try send("x")) {
            guard case .broken = $0 as? CommandSocket.SendFailure else { return XCTFail("\($0)") }
        }
    }

    // MARK: - 기능 명령 찾기

    private final class EchoFeature: BuiltInFeature {
        let name = "에코"
        let featureDescription = ""
        let searchKeywords: [String] = []
        let iconName = "x"
        func activate() {}

        var commands: [FeatureCommand] {
            [
                FeatureCommand(spec: CommandSpec(name: "echo.say", summary: "", example: "")) { arguments in
                    CommandOutput(text: arguments["text"] ?? "", result: .string(arguments["text"] ?? ""))
                },
                FeatureCommand(spec: CommandSpec(name: "echo.fail", summary: "", example: "")) { _ in
                    throw CommandFailure(message: "일부러 실패했어요")
                },
            ]
        }
    }

    func testRegistryRunsTheFeatureCommand() async {
        let registry = FeatureRegistry()
        registry.register(EchoFeature())

        let said = await registry.run(CommandRequest(command: "echo.say", arguments: ["text": "안녕"]))
        XCTAssertEqual(said, .success(CommandOutput(text: "안녕", result: .string("안녕"))))

        let failed = await registry.run(CommandRequest(command: "echo.fail", arguments: [:]))
        XCTAssertEqual(failed, .failure("일부러 실패했어요"))

        let unknown = await registry.run(CommandRequest(command: "echo.nope", arguments: [:]))
        XCTAssertEqual(unknown.ok, false)
        XCTAssertTrue(unknown.error?.contains("echo.nope") == true)
    }
}
