import Foundation

/// `lumen` 명령줄 도구. 앱 실행 파일이 인자를 보고 여기로 갈린다(`LumenEntry`).
/// 인자를 풀고, 실행 중인 Lumen에 소켓으로 보내고, 답을 찍기만 한다. 저장 파일과 설정 값을 건드리지 않는다.
nonisolated enum LumenCLI {
    enum ExitCode: Int32 {
        case success = 0
        /// 실행 중 오류(없는 id, 꺼진 명령 등).
        case failed = 1
        /// 쓰는 법이 틀렸다.
        case usage = 2
        /// Lumen이 꺼져 있다.
        case notRunning = 3
    }

    /// 출력과 입력. 테스트가 바꿔 끼운다.
    struct IO {
        var out: (String) -> Void
        var err: (String) -> Void
        var readStdin: () -> String?
    }

    /// 이 실행이 CLI인지. 앱 코드가 하나도 돌기 전에 부른다.
    /// - Parameter arguments: 프로그램 이름을 포함한 전체 인자(`CommandLine.arguments`).
    ///
    /// - `lumen` 링크로 불리면 인자가 없어도 CLI다.
    /// - 앱 실행 파일 이름으로 불리면 첫 인자가 `-`로 시작하지 않을 때만 CLI다. macOS와 Xcode가 앱을 띄울 때 붙이는
    ///   인자(`-NSDocumentRevisionsDebugMode` 등)는 모두 `-`로 시작하고, Finder·로그인 항목·Sparkle은 인자 없이 띄운다.
    ///   모르는 낱말도 CLI가 받아 쓰는 법 오류로 끝낸다. 앱으로 보내면 터미널에서 두 번째 Lumen이 뜬다.
    static func handles(_ arguments: [String]) -> Bool {
        // 디스크는 대소문자를 가리지 않지만 프로그램 이름은 부른 글자 그대로 온다.
        if let program = arguments.first, (program as NSString).lastPathComponent == "lumen" { return true }
        guard arguments.count > 1 else { return false }
        return !arguments[1].hasPrefix("-")
    }

    /// 실제 실행. 표준 입출력을 쓰고 `Application Support/Lumen`의 소켓으로 보낸다.
    static func run(_ arguments: [String]) -> ExitCode {
        let io = IO(
            out: { write($0, to: STDOUT_FILENO) },
            err: { write($0, to: STDERR_FILENO) },
            readStdin: {
                // 터미널이 붙어 있으면 사람이 칠 때까지 멈추므로 읽지 않는다.
                guard isatty(STDIN_FILENO) == 0 else { return nil }
                let text = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
                // 붙은 것이 /dev/null이면 빈 글이 된다. 빈 노트를 만들지 않게 읽을 것이 없던 것으로 본다.
                return text.isEmpty ? nil : text
            }
        )
        return run(arguments, specs: CommandCatalog.all, io: io) { request in
            // 경로는 보낼 때만 받는다. 받으면 데이터 폴더를 만들므로 help와 version에서는 부르지 않는다.
            try CommandSocket.send(request, to: LumenStorage.url(for: .commandSocket).path, timeout: replyTimeout)
        }
    }

    /// 표준 출력과 표준 오류에 쓴다. 보내기가 SIGPIPE를 무시하므로, 읽는 쪽이 먼저 끝난 파이프(`| head -1`)에
    /// `FileHandle.write`로 쓰면 예외로 죽는다. POSIX 쓰기로 쓰고 실패하면 조용히 그만둔다.
    private static func write(_ text: String, to fd: Int32) {
        _ = CommandSocket.writeAll(fd, Data(text.utf8))
    }

    /// 앱이 답을 기다리는 상한. 일정 명령은 Jira 갱신을 기다려 오래 걸릴 수 있어 넉넉히 둔다.
    static let replyTimeout: TimeInterval = 60

    static func run(
        _ arguments: [String],
        specs: [CommandSpec],
        io: IO,
        send: (CommandRequest) throws -> CommandResponse
    ) -> ExitCode {
        let action: CLIArguments.Action
        switch CLIArguments.parse(Array(arguments.dropFirst()), specs: specs, readStdin: io.readStdin) {
        case .success(let parsed):
            action = parsed
        case .failure(let error):
            io.err("lumen: \(error.message)\n")
            return .usage
        }

        switch action {
        case .help:
            io.out(helpText(specs: specs))
            return .success
        case .version(let json):
            let info = appInfo
            let version = info["CFBundleShortVersionString"] as? String ?? "?"
            let build = info["CFBundleVersion"] as? String ?? "?"
            if json {
                io.out(encodeLine(.object(["version": .string(version), "build": .string(build)])))
            } else {
                io.out("Lumen \(version) (\(build))\n")
            }
            return .success
        case .send(let request, let json):
            let response: CommandResponse
            do {
                response = try send(request)
            } catch CommandSocket.SendFailure.notRunning {
                io.err("lumen: Lumen이 꺼져 있어요. 켠 뒤 다시 실행해 주세요(open -a Lumen)\n")
                return .notRunning
            } catch CommandSocket.SendFailure.timedOut {
                io.err("lumen: Lumen이 \(Int(replyTimeout))초 안에 답하지 않았어요\n")
                return .failed
            } catch CommandSocket.SendFailure.broken(let reason) {
                io.err("lumen: Lumen과 주고받지 못했어요: \(reason)\n")
                return .failed
            } catch {
                io.err("lumen: \(error)\n")
                return .failed
            }
            guard response.ok else {
                io.err("lumen: \(response.error ?? "Lumen이 실패했어요")\n")
                return .failed
            }
            if json {
                io.out(encodeLine(response.result ?? .null))
            } else if let text = response.text {
                // 줄바꿈은 명령이 정한다. notes read는 본문을 바이트 그대로 내야 `> 파일`로 받아도 같다.
                io.out(text)
            }
            return .success
        }
    }

    /// 실행 파일의 진짜 경로(`Lumen.app/Contents/MacOS/Lumen`)에서 `Lumen.app`을 찾는다.
    static func appBundleURL(executable: URL) -> URL {
        executable.resolvingSymlinksInPath()
            .deletingLastPathComponent()   // MacOS
            .deletingLastPathComponent()   // Contents
            .deletingLastPathComponent()   // Lumen.app
    }

    /// `Lumen.app`의 Info.plist 값. `~/.local/bin/lumen` 링크로 불리면 `Bundle.main`이 링크가 있는 폴더를 번들로 알아
    /// 비어 있으므로(재 본 결과) 실행 파일에서 번들을 찾는다.
    private static var appInfo: [String: Any] {
        guard let executable = Bundle.main.executableURL else { return [:] }
        return Bundle(url: appBundleURL(executable: executable))?.infoDictionary ?? [:]
    }

    /// `--json` 출력. 키를 정렬한 한 줄이다.
    private static func encodeLine(_ value: JSONValue) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(value) else { return "null\n" }
        return String(decoding: data, as: UTF8.self) + "\n"
    }

    /// `lumen help`. 에이전트가 읽는 설명서라 명령마다 한 줄 설명과 예시를 싣는다.
    static func helpText(specs: [CommandSpec]) -> String {
        var lines = [
            "lumen: Lumen의 노트, 일정, 클립보드를 터미널에서 읽고 쓰고, 업데이트를 확인해요.",
            "help와 version 말고는 Lumen이 켜져 있어야 해요.",
            "",
            "명령:",
        ]
        for spec in specs {
            lines.append("  \(spec.usage)")
            lines.append("      \(spec.summary)")
            if !spec.example.isEmpty { lines.append("      예: \(spec.example)") }
        }
        lines += [
            "  lumen help",
            "      이 도움말을 보여요",
            "  lumen version",
            "      Lumen 버전을 보여요",
            "",
            "옵션:",
            "  --json  결과를 JSON 하나로 표준 출력에 내요. 오류와 안내는 표준 오류로 나가요.",
            "",
            "종료 코드: 0 성공, 1 실행 중 오류, 2 쓰는 법 오류, 3 Lumen이 꺼져 있음",
        ]
        return lines.joined(separator: "\n") + "\n"
    }
}
