import Foundation

/// 명령줄 도구가 소켓으로 보내는 요청. 한 줄짜리 JSON이고, 요청 하나에 답 하나다.
/// CLI와 앱의 소켓 큐가 함께 쓰므로 `nonisolated`다. 키 이름은 MCP 같은 다른 입구도 기댈 모양이라 바꾸지 않는다.
nonisolated struct CommandRequest: Codable, Equatable, Sendable {
    /// `notes.list`처럼 낱말을 점으로 이은 명령 이름(`CommandSpec.name`).
    let command: String
    /// 인자와 옵션 이름 → 값. 날짜도 글자(`2026-12-10`)로 담는다.
    let arguments: [String: String]
}

/// 앱이 돌려주는 답. 성공이면 `text`와 `result`, 실패면 `error`만 있다.
nonisolated struct CommandResponse: Codable, Equatable, Sendable {
    let ok: Bool
    /// 사람이 읽을 글. CLI가 기본으로 찍는다.
    let text: String?
    /// `--json`으로 내보낼 값.
    let result: JSONValue?
    /// 사용자에게 보일 실패 문구(해요체).
    let error: String?

    static func success(_ output: CommandOutput) -> CommandResponse {
        CommandResponse(ok: true, text: output.text, result: output.result, error: nil)
    }

    static func failure(_ message: String) -> CommandResponse {
        CommandResponse(ok: false, text: nil, result: nil, error: message)
    }
}
