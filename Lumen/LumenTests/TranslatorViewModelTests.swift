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

    /// `claude -p`가 끼워 넣는 안내문과 갈리도록, 보낸 글은 줄을 바꿔 태그로 감싼다.
    /// 글의 줄바꿈과 앞뒤 모양은 그대로 둔다.
    func testInputIsWrappedInTag() {
        XCTAssertEqual(TranslatorViewModel.tagged("- 첫 줄\n둘째 줄"), "<lumen-text>\n- 첫 줄\n둘째 줄\n</lumen-text>")
    }

    // MARK: - 발음 (가짜 요청)

    private func makeVM(_ request: @escaping TranslationRequest,
                        pronounce: @escaping PronunciationRequest) -> TranslatorViewModel {
        TranslatorViewModel(savePath: file, request: request, pronounce: pronounce)
    }

    private func finish(_ vm: TranslatorViewModel) async {
        await vm.translationTask?.value
        await vm.pronunciationTask?.value
    }

    /// 외국어 원문이면 원문의 발음을 받는다. 번역보다 발음이 늦게 끝나도 기록에 붙는다.
    func testForeignInputPronouncesOriginalAndAttachesToHistory() async {
        var pronounced: String?
        let (late, lateDone) = AsyncThrowingStream<String, Error>.makeStream()
        let vm = makeVM({ _, _ in Self.stream(["역은 어디예요?"]) },
                        pronounce: { text in pronounced = text; return late })
        vm.inputText = "Where is the station?"
        vm.translate()
        await vm.translationTask?.value
        XCTAssertTrue(vm.isPronouncing)
        XCTAssertNil(vm.history.first?.koreanPronunciation)

        lateDone.yield("웨어 이즈 ")
        lateDone.yield("더 스테이션?")
        lateDone.finish()
        await vm.pronunciationTask?.value
        XCTAssertEqual(pronounced, "Where is the station?")
        XCTAssertEqual(vm.pronunciation, "웨어 이즈 더 스테이션?")
        XCTAssertFalse(vm.isPronouncing)
        XCTAssertEqual(vm.history.first?.koreanPronunciation, "웨어 이즈 더 스테이션?")
        XCTAssertEqual(TranslatorViewModel(savePath: file).history.first?.koreanPronunciation, "웨어 이즈 더 스테이션?")
    }

    /// 발음이 번역보다 먼저 끝나면 번역이 기록에 들어갈 때 함께 넣는다.
    func testPronunciationFinishedBeforeTranslationIsKept() async {
        let (slow, slowDone) = AsyncThrowingStream<String, Error>.makeStream()
        let vm = makeVM({ _, _ in slow }, pronounce: { _ in Self.stream(["봉주르"]) })
        vm.inputText = "Bonjour tout le monde, comment allez-vous?"
        vm.translate()
        await vm.pronunciationTask?.value
        XCTAssertEqual(vm.pronunciation, "봉주르")

        slowDone.yield("안녕하세요")
        slowDone.finish()
        await vm.translationTask?.value
        XCTAssertEqual(vm.history.first?.koreanPronunciation, "봉주르")
    }

    /// 한국어 원문이면 번역이 끝난 뒤 영어 번역문의 발음을 받는다.
    func testKoreanInputPronouncesTranslation() async {
        var pronounced: String?
        let vm = makeVM({ _, _ in Self.stream(["The meeting is at three.\n"]) },
                        pronounce: { text in pronounced = text; return Self.stream(["더 미팅 이즈 앳 쓰리."]) })
        vm.inputText = "회의는 세 시에 시작해요"
        vm.translate()
        await finish(vm)
        XCTAssertEqual(pronounced, "The meeting is at three.")
        XCTAssertEqual(vm.history.first?.koreanPronunciation, "더 미팅 이즈 앳 쓰리.")
    }

    /// 발음만 실패하면 번역과 기록은 그대로 두고 발음 칸에만 알린다.
    func testPronunciationFailureKeepsTranslation() async {
        let vm = makeVM({ _, _ in Self.stream(["좋은 아침"]) },
                        pronounce: { _ in Self.stream([], error: ClaudeCLIService.CLIError.notLoggedIn) })
        vm.inputText = "Good morning to everyone here"
        vm.translate()
        await finish(vm)
        XCTAssertTrue(vm.pronunciationFailed)
        XCTAssertNil(vm.errorMessage)
        XCTAssertEqual(vm.translatedText, "좋은 아침")
        XCTAssertNil(vm.history.first?.koreanPronunciation)
    }

    /// 발음을 기다리는 사이 다른 기록을 골랐으면 그 기록의 발음이 보이고, 늦게 온 발음은 버린다.
    func testLatePronunciationDoesNotOverwriteSelectedHistory() async {
        let (late, lateDone) = AsyncThrowingStream<String, Error>.makeStream()
        let vm = makeVM({ _, _ in Self.stream(["안녕"]) }, pronounce: { _ in late })
        vm.inputText = "Hello there, how are you doing?"
        vm.translate()
        await vm.translationTask?.value
        vm.selectHistory(at: 1)
        lateDone.yield("헬로")
        lateDone.finish()
        await vm.pronunciationTask?.value
        XCTAssertEqual(vm.pronunciation, "")
        XCTAssertFalse(vm.isPronouncing)
        XCTAssertEqual(vm.translatedText, "first")
        XCTAssertNil(vm.history.first?.koreanPronunciation)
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
