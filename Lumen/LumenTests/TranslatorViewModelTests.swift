import XCTest
@testable import Lumen

/// 번역 화면의 판단 로직. 기록 파일은 임시 경로를 쓴다.
@MainActor
final class TranslatorViewModelTests: XCTestCase {
    private var file: URL!
    private var vm: TranslatorViewModel!

    override func setUp() async throws {
        file = FileManager.default.temporaryDirectory
            .appendingPathComponent("LumenTranslatorVM-\(UUID().uuidString).json")
        vm = TranslatorViewModel(savePath: file)
        vm.handleTranslationResult(original: "두 번째", translated: "second")
        vm.handleTranslationResult(original: "첫 번째", translated: "first")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: file)
    }

    /// 기록의 원문은 번역을 보낼 때의 글이다. 결과가 올 때 입력 칸에 있는 글이 아니다.
    func testHistoryKeepsTheTextThatWasTranslated() {
        vm.inputText = "기다리는 동안 고친 글"
        vm.handleTranslationResult(original: "보낸 글", translated: "sent")
        XCTAssertEqual(vm.history.first?.original, "보낸 글")
        XCTAssertEqual(vm.history.first?.translated, "sent")
    }

    /// 쓰고 있는 글이 있으면 화살표는 입력 칸의 것이다. ↓ 한 번에 쓰던 글이 기록으로 바뀌면 안 된다.
    func testArrowsDoNotReplaceADraft() {
        vm.inputText = "쓰고 있는\n여러 줄 글"
        XCTAssertFalse(vm.moveDown())
        XCTAssertFalse(vm.moveUp())
        XCTAssertEqual(vm.inputText, "쓰고 있는\n여러 줄 글")
    }

    func testArrowsNavigateHistoryWhenInputIsEmptyOrASelectedItem() {
        vm.inputText = ""
        vm.selectedHistoryIndex = -1
        XCTAssertTrue(vm.moveDown())
        XCTAssertEqual(vm.inputText, "첫 번째")
        // 끝에 줄바꿈이 붙어도 고른 기록 그대로로 본다(기록은 앞뒤 공백을 뗀 원문을 담는다).
        vm.inputText = "첫 번째\n"
        XCTAssertTrue(vm.moveDown())
        XCTAssertEqual(vm.inputText, "두 번째")
        XCTAssertEqual(vm.translatedText, "second")
    }

    // MARK: - Claude 번역 흐름 (가짜 요청)

    private func makeVM(_ request: @escaping TranslationRequest) -> TranslatorViewModel {
        TranslatorViewModel(savePath: file, request: request)
    }

    private static func stream(_ pieces: [String], error: Error? = nil) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            pieces.forEach { continuation.yield($0) }
            continuation.finish(throwing: error)
        }
    }

    /// 조각을 이어 붙여 보여 주고, 끝나면 앞뒤 공백을 뗀 결과를 기록에 남긴다. 한국어면 영어로 보낸다.
    func testStreamsPiecesAndRecordsResult() async {
        var target: String?
        let vm = makeVM { _, language in target = language; return Self.stream(["The meet", "ing\n"]) }
        vm.isLoading = true
        await vm.runTranslation(text: "회의", targetLanguage: "영어")
        XCTAssertEqual(vm.translatedText, "The meeting")
        XCTAssertFalse(vm.isLoading)
        XCTAssertEqual(vm.history.first?.original, "회의")
        XCTAssertEqual(vm.history.first?.translated, "The meeting")
        XCTAssertEqual(target, "영어")
    }

    func testFailureShowsMessageAndKeepsHistory() async {
        let vm = makeVM { _, _ in Self.stream(["부분"], error: ClaudeCLIService.CLIError.notLoggedIn) }
        let before = vm.history.count
        vm.isLoading = true
        await vm.runTranslation(text: "hello", targetLanguage: "한국어")
        XCTAssertEqual(vm.errorMessage, ClaudeCLIService.CLIError.notLoggedIn.errorDescription)
        XCTAssertEqual(vm.translatedText, "")
        XCTAssertFalse(vm.isLoading)
        XCTAssertEqual(vm.history.count, before)
    }

    /// 기다리는 사이 기록에서 다른 항목을 골랐으면(isLoading이 꺼짐) 늦게 온 결과가 화면을 덮지 않는다.
    func testLateResultDoesNotOverwriteSelectedHistory() async {
        let vm = makeVM { _, _ in Self.stream(["late"]) }
        vm.isLoading = true
        vm.selectHistory(at: 1)
        await vm.runTranslation(text: "늦은 글", targetLanguage: "영어")
        XCTAssertEqual(vm.translatedText, "second")
        XCTAssertNotEqual(vm.history.first?.original, "늦은 글")
    }

    /// 번역에 실패한 뒤 기록을 고르면 오류 띠가 아니라 그 기록이 보인다.
    func testSelectingHistoryClearsErrorAndLoading() {
        vm.errorMessage = "실패"
        vm.isLoading = true
        vm.selectHistory(at: 1)
        XCTAssertNil(vm.errorMessage)
        XCTAssertFalse(vm.isLoading)
        XCTAssertEqual(vm.translatedText, "second")
    }
}
