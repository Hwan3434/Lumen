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
    static func handles(_ arguments: [String]) -> Bool {
        false
    }

    static func run(
        _ arguments: [String],
        specs: [CommandSpec],
        io: IO,
        send: (CommandRequest) throws -> CommandResponse
    ) -> ExitCode {
        .success
    }
}
