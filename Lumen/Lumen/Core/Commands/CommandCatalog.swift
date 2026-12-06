import Foundation

/// 앱에 넘기는 명령의 목록. 순서가 `lumen help`의 순서다.
/// 처리 코드는 각 기능의 `commands`에 있고, 여기에는 이름과 도움말만 둔다. 앱이 꺼져 있어도 CLI가 도움말을 보이고 인자를 풀 수 있어야 해서다.
nonisolated enum CommandCatalog {
    static let all: [CommandSpec] = []
}
