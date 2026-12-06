import Foundation

/// 명령 하나가 만든 결과. 같은 답을 사람용 글과 JSON 두 모양으로 들고 있다.
nonisolated struct CommandOutput: Equatable, Sendable {
    let text: String
    let result: JSONValue
}

/// 명령이 사용자에게 보일 문구로 실패할 때 던진다. 종료 코드는 1이 된다.
nonisolated struct CommandFailure: Error, Equatable, Sendable {
    let message: String
}
