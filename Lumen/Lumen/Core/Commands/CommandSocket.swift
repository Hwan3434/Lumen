import Foundation

/// 명령 소켓의 양쪽(CLI의 보내기, 앱의 듣기)이 함께 쓰는 유닉스 소켓 도우미와 보내기.
/// CLI 프로세스와 앱의 소켓 큐에서 불리므로 상태 없이 `nonisolated`다.
nonisolated enum CommandSocket {
    enum SendFailure: Error, Equatable {
        /// 소켓 파일이 없거나 아무도 듣지 않는다. Lumen이 꺼져 있다.
        case notRunning
        /// 붙었지만 시간 안에 답이 오지 않았다.
        case timedOut
        /// 그 밖의 실패. 사용자에게 보일 문구를 담는다.
        case broken(String)
    }

    /// 요청 한 줄의 상한. 넘으면 앱이 읽다 말고 끊는다.
    static let maxRequestBytes = 1 << 20

    /// 요청 하나를 보내고 답 하나를 받는다. 답을 받을 때까지 이 스레드를 막는다.
    static func send(_ request: CommandRequest, to path: String, timeout: TimeInterval) throws -> CommandResponse {
        throw SendFailure.broken("아직 없어요")
    }
}
