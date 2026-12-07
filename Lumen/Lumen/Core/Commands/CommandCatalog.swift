import Foundation

/// 앱에 넘기는 명령의 목록. 순서가 `lumen help`의 순서다.
/// 처리 코드는 각 기능의 `commands`에 있고, 여기에는 이름과 도움말만 둔다. 앱이 꺼져 있어도 CLI가 도움말을 보이고 인자를 풀 수 있어야 해서다.
nonisolated enum CommandCatalog {
    static let all: [CommandSpec] = [notesList, notesRead, notesNew, notesAppend, scheduleToday, scheduleList, eventsAdd, clipboardSearch, update]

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
    static let scheduleToday = CommandSpec(
        name: "schedule.today",
        summary: "오늘 일정을 보여요. 일정 화면에 보이게 켜 둔 묶음만 나와요",
        example: "lumen schedule today"
    )
    static let scheduleList = CommandSpec(
        name: "schedule.list",
        options: [.init(name: "from", label: "날짜", isDate: true), .init(name: "to", label: "날짜", isDate: true)],
        summary: "기간 안의 일정을 보여요. 날짜는 2026-12-10 모양이고, 오늘 앞뒤 90일까지만 볼 수 있어요",
        example: "lumen schedule list --from 2026-12-10 --to 2026-12-16"
    )
    static let eventsAdd = CommandSpec(
        name: "events.add",
        arguments: [.init(name: "title", label: "제목", takesRest: true)],
        options: [.init(name: "on", label: "날짜", isDate: true), .init(name: "until", label: "날짜", isOptional: true, isDate: true)],
        summary: "내 일정에 하나 더해요. --until을 주면 그날까지 이어지는 일정이에요",
        example: "lumen events add 치과 예약 --on 2026-12-10"
    )
    static let clipboardSearch = CommandSpec(
        name: "clipboard.search",
        arguments: [.init(name: "query", label: "검색어", takesRest: true)],
        summary: "클립보드 기록에서 글과 파일 항목을 찾아요. 글은 앞 200자, 파일은 이름으로 찾고 최근 것부터 20개까지 보여요. 설정 › 명령줄에서 켜야 돼요",
        example: "lumen clipboard search 송장 번호"
    )
    static let update = CommandSpec(
        name: "update",
        options: [.init(name: "check", label: "", isOptional: true, isFlag: true)],
        summary: "메뉴의 「업데이트 확인」처럼 Sparkle 창을 띄워요. 설치는 그 창에서 해요. --check를 주면 창 없이 새 버전이 있는지만 알려 줘요",
        example: "lumen update --check"
    )
}
