import Foundation

/// 앱 쪽에서 명령 소켓을 듣는다. 요청 한 줄을 읽어 `handler`에 넘기고 답 한 줄을 쓴 뒤 연결을 닫는다.
nonisolated final class CommandSocketServer: @unchecked Sendable {
    enum StartResult: Equatable {
        case listening
        /// 다른 Lumen이 이미 같은 소켓에서 듣고 있다. 파일을 건드리지 않고 포기했다.
        case taken
        case failed(String)
    }

    typealias Handler = @Sendable (CommandRequest) async -> CommandResponse

    let path: String
    private let handler: Handler

    init(path: String, handler: @escaping Handler) {
        self.path = path
        self.handler = handler
    }

    func start() -> StartResult {
        .failed("아직 없어요")
    }

    func stop() {}
}
