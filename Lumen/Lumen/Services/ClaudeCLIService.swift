import Foundation

/// 이 Mac에 설치된 Claude Code CLI(`claude`)를 부른다. 번역과 검색창의 계정 줄이 쓴다.
///
/// - 요청은 사용자가 직접 로그인한 `claude`가 보낸다. Lumen은 키체인이나 토큰을 읽지 않는다.
/// - `--safe-mode`: 사용자의 CLAUDE.md·스킬·훅·플러그인을 싣지 않는다. 기본 설정 그대로 부르면
///   한 번에 약 5.7만 토큰이 실리고 6초 넘게 걸렸다. 로그인과 모델 선택은 그대로 된다.
/// - `--tools ""`: 파일·명령 도구를 모두 뺀다. 번역할 글에 지시문이 섞여 있어도 아무것도 실행되지 않는다.
/// - `--no-session-persistence`: 보낸 글이 `~/.claude/projects`에 세션 기록으로 남지 않는다.
/// - `--bare`는 쓰지 않는다. API 키만 읽어서 구독 로그인을 쓸 수 없다.
/// - 글은 인자가 아니라 표준 입력으로 넘긴다. `-`로 시작하는 글이 옵션으로 읽히지 않는다.
///
/// 백그라운드에서 파이프를 읽으므로 상태 없는 `nonisolated` 타입이다.
nonisolated enum ClaudeCLIService {

    /// 번역에 쓰는 모델. 별칭이라 새 Sonnet이 나오면 CLI가 그 모델로 바꿔 부른다(주인이 정함).
    /// Haiku는 짧은 구절을 자주 번역하지 않고 원문 그대로 돌려줘서 바꿨다(docs/decisions.md 번역).
    static let translationModel = "sonnet"
    /// 한글 발음에 쓰는 모델. 발음은 Haiku로도 잘 나와 빠르고 가벼운 쪽을 쓴다.
    static let pronunciationModel = "haiku"

    enum Status: Equatable {
        case notInstalled
        case loggedOut
        case loggedIn(email: String?, plan: String?, loginExpiresAt: Date?)
    }

    enum CLIError: LocalizedError, Equatable {
        case notInstalled
        case notLoggedIn
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .notInstalled:
                return "Claude Code(claude)를 찾지 못했어요. 설치하고 로그인한 뒤 다시 시도해 주세요."
            case .notLoggedIn:
                return "Claude Code에 로그인돼 있지 않아요. 터미널에서 claude를 열고 /login 해 주세요."
            case .failed(let message):
                return message
            }
        }
    }

    // MARK: - 실행 파일 찾기

    /// Finder에서 뜬 앱의 PATH(`/usr/bin:/bin:…`)에는 설치 위치가 없어서 흔한 위치를 먼저 본다.
    static func findExecutable(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        path: String? = ProcessInfo.processInfo.environment["PATH"],
        isExecutable: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }
    ) -> URL? {
        let known = [
            home.appendingPathComponent(".local/bin/claude").path,   // 공식 설치 스크립트
            "/opt/homebrew/bin/claude",                              // Homebrew (Apple 실리콘)
            "/usr/local/bin/claude",                                 // Homebrew (Intel), npm 전역
            home.appendingPathComponent(".npm-global/bin/claude").path,
        ]
        let fromPath = (path ?? "").split(separator: ":").map { "\($0)/claude" }
        return (known + fromPath).first(where: isExecutable).map { URL(fileURLWithPath: $0) }
    }

    // MARK: - 로그인 상태

    /// `claude auth status`를 읽는다. 네트워크를 쓰지 않고 금방 끝난다.
    static func status() async -> Status {
        guard let executable = findExecutable() else { return .notInstalled }
        guard let data = await runToEnd(executable, arguments: ["auth", "status"]) else { return .loggedOut }
        return parseStatus(data)
    }

    static func parseStatus(_ data: Data) -> Status {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["loggedIn"] as? Bool == true else { return .loggedOut }
        let expires = (json["loginExpiresAt"] as? String).flatMap { DateParsers.parseISO8601($0) }
        return .loggedIn(
            email: json["email"] as? String,
            plan: planLabel(subscriptionType: json["subscriptionType"] as? String,
                            planTier: json["planTier"] as? String),
            loginExpiresAt: expires
        )
    }

    /// `max_5x` → "Max 5x", `pro` → "Pro".
    static func planLabel(subscriptionType: String?, planTier: String?) -> String? {
        guard let raw = planTier ?? subscriptionType, !raw.isEmpty else { return nil }
        return raw.split(separator: "_").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    // MARK: - 한 번 묻고 답 받기

    /// `systemPrompt`와 표준 입력의 글로 한 번 묻고, 답을 받는 대로 조각으로 흘려보낸다.
    /// 스트림을 끝까지 읽지 않고 그만두면(작업 취소) 프로세스도 끝낸다.
    static func ask(_ input: String, systemPrompt: String, model: String,
                    effort: String = "low") -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            guard let executable = findExecutable() else {
                continuation.finish(throwing: CLIError.notInstalled)
                return
            }
            let process = Process()
            process.executableURL = executable
            process.arguments = [
                "-p", "--model", model, "--effort", effort,
                "--safe-mode", "--tools", "", "--no-session-persistence",
                "--system-prompt", systemPrompt,
                "--output-format", "stream-json", "--verbose", "--include-partial-messages",
            ]
            // 작업 폴더의 CLAUDE.md를 읽지 않도록 임시 폴더에서 돈다.
            process.currentDirectoryURL = FileManager.default.temporaryDirectory
            let stdin = Pipe(), stdout = Pipe()
            process.standardInput = stdin
            process.standardOutput = stdout
            // 오류 출력은 버린다. 읽지 않는 파이프가 차면 프로세스가 멈춘다. 실패 이유는 result 줄에 온다.
            process.standardError = FileHandle.nullDevice

            let reader = Task.detached {
                do {
                    try process.run()
                    stdin.fileHandleForWriting.write(Data(input.utf8))
                    try? stdin.fileHandleForWriting.close()

                    var gotResult = false
                    for try await line in stdout.fileHandleForReading.bytes.lines {
                        switch parse(line: line) {
                        case .text(let delta):
                            continuation.yield(delta)
                        case .finished:
                            gotResult = true
                        case .failed(let message):
                            gotResult = true
                            continuation.finish(throwing: error(fromResult: message))
                        case .other:
                            break
                        }
                    }
                    process.waitUntilExit()
                    if !gotResult && !Task.isCancelled {
                        throw CLIError.failed("Claude Code가 답 없이 끝났어요(종료 코드 \(process.terminationStatus)).")
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                reader.cancel()
                if process.isRunning { process.terminate() }
            }
        }
    }

    enum StreamLine: Equatable {
        case text(String)
        case finished
        case failed(String)
        case other
    }

    /// `--output-format stream-json` 한 줄을 읽는다. 글 조각은 `stream_event`의 `text_delta`에만 온다.
    static func parse(line: String) -> StreamLine {
        guard let json = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
              let type = json["type"] as? String else { return .other }
        switch type {
        case "stream_event":
            guard let event = json["event"] as? [String: Any],
                  event["type"] as? String == "content_block_delta",
                  let delta = event["delta"] as? [String: Any],
                  delta["type"] as? String == "text_delta",
                  let text = delta["text"] as? String else { return .other }
            return .text(text)
        case "result":
            if json["is_error"] as? Bool == true {
                return .failed(json["result"] as? String ?? "알 수 없는 오류")
            }
            return .finished
        default:
            return .other
        }
    }

    /// 로그인이 풀렸을 때 CLI는 "Not logged in · Please run /login"을 결과로 돌려준다.
    static func error(fromResult message: String) -> CLIError {
        message.localizedCaseInsensitiveContains("not logged in") ? .notLoggedIn : .failed(message)
    }

    // MARK: - 내부

    private static func runToEnd(_ executable: URL, arguments: [String]) async -> Data? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = executable
                process.arguments = arguments
                process.currentDirectoryURL = FileManager.default.temporaryDirectory
                let stdout = Pipe()
                process.standardOutput = stdout
                process.standardError = FileHandle.nullDevice
                do {
                    try process.run()
                } catch {
                    continuation.resume(returning: nil)
                    return
                }
                let data = stdout.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                continuation.resume(returning: data)
            }
        }
    }
}
