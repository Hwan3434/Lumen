import XCTest
@testable import Lumen

/// 로컬 Claude Code CLI를 부르는 쪽의 순수 로직. 실제 `claude`는 띄우지 않는다.
final class ClaudeCLIServiceTests: XCTestCase {

    // MARK: - 실행 파일 찾기

    func testFindsOfficialInstallBeforePath() {
        let home = URL(fileURLWithPath: "/Users/someone")
        let found = ClaudeCLIService.findExecutable(
            home: home, path: "/usr/bin:/custom/bin",
            isExecutable: { ["/Users/someone/.local/bin/claude", "/custom/bin/claude"].contains($0) })
        XCTAssertEqual(found?.path, "/Users/someone/.local/bin/claude")
    }

    /// Finder에서 뜬 앱의 PATH에는 설치 위치가 없어도, PATH에만 있으면 거기서 찾는다.
    func testFallsBackToPath() {
        let found = ClaudeCLIService.findExecutable(
            home: URL(fileURLWithPath: "/Users/someone"), path: "/usr/bin:/custom/bin",
            isExecutable: { $0 == "/custom/bin/claude" })
        XCTAssertEqual(found?.path, "/custom/bin/claude")
    }

    func testReturnsNilWhenNotInstalled() {
        XCTAssertNil(ClaudeCLIService.findExecutable(
            home: URL(fileURLWithPath: "/Users/someone"), path: nil, isExecutable: { _ in false }))
    }

    // MARK: - 로그인 상태

    func testParsesLoggedInStatus() {
        let json = """
        {"loggedIn": true, "authMethod": "claude.ai", "email": "me@example.com",
         "subscriptionType": "max", "planTier": "max_5x", "loginExpiresAt": "2026-12-24T09:42:19.062Z"}
        """
        guard case .loggedIn(let email, let plan, let expires) = ClaudeCLIService.parseStatus(Data(json.utf8)) else {
            return XCTFail("로그인 상태로 읽어야 한다")
        }
        XCTAssertEqual(email, "me@example.com")
        XCTAssertEqual(plan, "Max 5x")
        XCTAssertEqual(expires, DateParsers.parseISO8601("2026-12-24T09:42:19.062Z"))
    }

    func testParsesLoggedOutAndGarbage() {
        XCTAssertEqual(ClaudeCLIService.parseStatus(Data(#"{"loggedIn": false}"#.utf8)), .loggedOut)
        XCTAssertEqual(ClaudeCLIService.parseStatus(Data("Not logged in".utf8)), .loggedOut)
    }

    func testPlanLabel() {
        XCTAssertEqual(ClaudeCLIService.planLabel(subscriptionType: "pro", planTier: nil), "Pro")
        XCTAssertEqual(ClaudeCLIService.planLabel(subscriptionType: "max", planTier: "max_20x"), "Max 20x")
        XCTAssertNil(ClaudeCLIService.planLabel(subscriptionType: nil, planTier: nil))
    }

    // MARK: - stream-json 줄

    func testParsesTextDelta() {
        let line = #"{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"The meet"}}}"#
        XCTAssertEqual(ClaudeCLIService.parse(line: line), .text("The meet"))
    }

    /// 생각(thinking) 조각이나 다른 이벤트는 글로 보이지 않는다.
    func testIgnoresNonTextEvents() {
        let thinking = #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"thinking_delta","thinking":"hmm"}}}"#
        XCTAssertEqual(ClaudeCLIService.parse(line: thinking), .other)
        XCTAssertEqual(ClaudeCLIService.parse(line: #"{"type":"system","subtype":"init"}"#), .other)
        XCTAssertEqual(ClaudeCLIService.parse(line: "not json"), .other)
    }

    func testParsesResult() {
        XCTAssertEqual(ClaudeCLIService.parse(line: #"{"type":"result","is_error":false,"result":"ok"}"#), .finished)
        XCTAssertEqual(ClaudeCLIService.parse(line: #"{"type":"result","is_error":true,"result":"boom"}"#), .failed("boom"))
    }

    func testNotLoggedInResultBecomesItsOwnError() {
        XCTAssertEqual(ClaudeCLIService.error(fromResult: "Not logged in · Please run /login"), .notLoggedIn)
        XCTAssertEqual(ClaudeCLIService.error(fromResult: "rate limited"), .failed("rate limited"))
    }

    // MARK: - 실제 claude 호출

    /// 실제 `claude`를 띄워 번역 한 번을 받는다. 구독 사용량을 쓰므로
    /// `TEST_RUNNER_LUMEN_CLAUDE_LIVE=1`을 줄 때만 돈다.
    func testLiveTranslationThroughInstalledClaude() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LUMEN_CLAUDE_LIVE"] == "1",
                          "TEST_RUNNER_LUMEN_CLAUDE_LIVE=1 일 때만 실제 claude를 부른다")
        var pieces: [String] = []
        for try await delta in TranslatorViewModel.askClaude("-- 안녕하세요", targetLanguage: "영어") {
            pieces.append(delta)
        }
        XCTAssertFalse(pieces.isEmpty)
        XCTAssertTrue(pieces.joined().localizedCaseInsensitiveContains("hello"), pieces.joined())
        XCTAssertFalse(pieces.joined().contains(TranslatorViewModel.inputTag), "감싼 태그는 출력하지 않아야 한다")
        let status = await ClaudeCLIService.status()
        guard case .loggedIn = status else { return XCTFail("로그인 상태로 읽어야 한다: \(status)") }
    }

    /// 메뉴 이름 같은 짧은 영어 구절도 원문 그대로가 아니라 한국어로 와야 한다.
    /// Haiku는 이런 구절을 자주 그대로 돌려줘서 번역 모델을 바꿨다. 같은 일이 다시 나면 여기서 걸린다.
    func testLiveShortPhrasesAreTranslatedToKorean() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LUMEN_CLAUDE_LIVE"] == "1",
                          "TEST_RUNNER_LUMEN_CLAUDE_LIVE=1 일 때만 실제 claude를 부른다")
        for phrase in ["Agent Behavior", "Permission Mode", "Talk with Claude out loud"] {
            var pieces: [String] = []
            for try await delta in TranslatorViewModel.askClaude(phrase, targetLanguage: "한국어") {
                pieces.append(delta)
            }
            let result = pieces.joined()
            XCTAssertNotNil(result.range(of: "[가-힣]", options: .regularExpression), "\(phrase) -> \(result)")
        }
    }

    // MARK: - 검색 홈의 계정 줄

    @MainActor
    func testAccountLabel() {
        XCTAssertNil(SearchViewModel.accountLabel(for: nil))
        XCTAssertEqual(SearchViewModel.accountLabel(for: .notInstalled), "Claude Code가 설치돼 있지 않아요")
        XCTAssertEqual(SearchViewModel.accountLabel(for: .loggedOut), "Claude Code에 로그인돼 있지 않아요")
        let expires = DateParsers.parseISO8601("2026-12-24T09:42:19.062Z")
        XCTAssertEqual(
            SearchViewModel.accountLabel(for: .loggedIn(email: "me@example.com", plan: "Max 5x", loginExpiresAt: expires)),
            "Claude · Max 5x · me@example.com · 12월 24일까지")
        XCTAssertEqual(
            SearchViewModel.accountLabel(for: .loggedIn(email: nil, plan: nil, loginExpiresAt: nil)), "Claude")
    }
}
