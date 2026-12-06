import Foundation

/// 앱에 넘기는 명령의 목록. 순서가 `lumen help`의 순서다.
/// 처리 코드는 각 기능의 `commands`에 있고, 여기에는 이름과 도움말만 둔다. 앱이 꺼져 있어도 CLI가 도움말을 보이고 인자를 풀 수 있어야 해서다.
nonisolated enum CommandCatalog {
    static let all: [CommandSpec] = [notesList, notesRead, notesNew, notesAppend]

    static let notesList = CommandSpec(
        name: "notes.list",
        summary: "노트의 id, 제목(첫 줄), 미리보기를 순서대로 보여요",
        example: "lumen notes list"
    )
    static let notesRead = CommandSpec(
        name: "notes.read",
        arguments: [.init(name: "id", label: "id")],
        summary: "노트 하나의 본문을 그대로 찍어요. id는 다른 노트와 겹치지 않는 앞부분만 쳐도 돼요",
        example: "lumen notes read 1733"
    )
    static let notesNew = CommandSpec(
        name: "notes.new",
        arguments: [.init(name: "text", label: "글", readsStdin: true, takesRest: true)],
        summary: "새 노트를 맨 끝에 만들고 id를 찍어요. 첫 줄이 제목이에요. 글을 빼면 표준 입력에서 읽어요",
        example: "echo '# 장 볼 것' | lumen notes new"
    )
    static let notesAppend = CommandSpec(
        name: "notes.append",
        arguments: [.init(name: "id", label: "id"), .init(name: "text", label: "글", readsStdin: true, takesRest: true)],
        summary: "노트 끝에 글을 덧붙여요. 글을 빼면 표준 입력에서 읽어요. -- 뒤의 낱말은 옵션이 아니라 글로 받아요",
        example: "lumen notes append 1733 -- 우유 두 개"
    )
}
