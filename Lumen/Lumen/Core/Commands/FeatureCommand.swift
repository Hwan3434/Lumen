import Foundation

/// 기능이 내놓는 명령 하나. 소켓으로 들어온 요청을 `FeatureRegistry.run`이 이름으로 찾아 부른다.
/// 메인 액터에서 돈다. 화면이 보는 것과 같은 메모리(뷰 모델, `shared` 저장소)를 읽고 쓴다.
struct FeatureCommand {
    let spec: CommandSpec
    /// 요청의 `arguments`를 받아 결과를 만든다. 사용자에게 보일 실패는 `CommandFailure`로 던진다.
    let run: ([String: String]) async throws -> CommandOutput
}
