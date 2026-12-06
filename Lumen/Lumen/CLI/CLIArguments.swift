import Foundation

/// `lumen` 뒤의 낱말을 풀어 할 일로 바꾼다. 앱에 닿지 않는 순수 함수다.
nonisolated enum CLIArguments {
    enum Action: Equatable {
        case help
        case version(json: Bool)
        case send(CommandRequest, json: Bool)
    }

    /// 쓰는 법이 틀렸다. 종료 코드 2로 끝난다.
    struct UsageError: Error, Equatable {
        let message: String
    }

    /// - Parameters:
    ///   - words: 프로그램 이름을 뺀 인자.
    ///   - readStdin: 표준 입력 전체. 터미널이 붙어 있어 읽을 것이 없으면 nil.
    static func parse(_ words: [String], specs: [CommandSpec], readStdin: () -> String?) -> Result<Action, UsageError> {
        .failure(UsageError(message: "아직 없어요"))
    }
}
