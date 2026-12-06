import Foundation

/// 노트 명령(`lumen notes ...`). 화면과 같은 뷰 모델을 읽는다.
///
/// 답하기 전에 패널을 열 때와 같은 `reloadFromDisk()`를 부른다. 그래서 읽기 명령도 파일을 쓰는 때가 둘 있다.
/// 치던 글을 먼저 디스크에 내리고(패널을 닫을 때와 같은 저장), 노트가 모두 사라졌으면 빈 노트 하나를 만든다.
enum NoteCommands {
    static func list(_ viewModel: NotesViewModel) throws -> CommandOutput {
        try reload(viewModel)
        let notes = viewModel.notes
        let text = notes.map { line($0) + "\n" }.joined()
        let result = JSONValue.object(["notes": .array(notes.map { note in
            .object(["id": .string(note.id), "title": .string(note.displayTitle), "preview": .string(note.preview)])
        })])
        return CommandOutput(text: text, result: result)
    }

    /// 사람용 출력은 본문만, 끝 줄바꿈도 파일 그대로 찍는다. 꾸밈을 붙이지 않아 파이프로 넘기기 좋다.
    static func read(_ viewModel: NotesViewModel, id: String) throws -> CommandOutput {
        try reload(viewModel)
        let note = try resolve(id, in: viewModel.notes)
        return CommandOutput(
            text: note.text,
            result: .object(["id": .string(note.id), "title": .string(note.displayTitle), "text": .string(note.text)])
        )
    }

    /// 새 노트를 맨 끝에 만들고 id를 찍는다. 제목 인자는 없다(첫 줄이 제목이다).
    static func new(_ viewModel: NotesViewModel, text: String) throws -> CommandOutput {
        try requireText(text)
        try reload(viewModel)
        let note = viewModel.addNote(text: text)
        try requireSaved(viewModel)
        return CommandOutput(text: "\(note.id)\n", result: summary(note))
    }

    /// 노트 끝에 덧붙인다. 밖에서 고친 글을 먼저 읽고(`reloadFromDisk`), 그 위에 붙인다.
    static func append(_ viewModel: NotesViewModel, id: String, text: String) throws -> CommandOutput {
        try requireText(text)
        try reload(viewModel)
        let target = try resolve(id, in: viewModel.notes)
        guard let note = viewModel.append(text, toNoteID: target.id) else {
            throw CommandFailure(message: "\(target.id) 노트를 찾지 못했어요")
        }
        try requireSaved(viewModel)
        return CommandOutput(text: "\(note.id)에 덧붙였어요\n", result: summary(note))
    }

    private static func requireText(_ text: String) throws {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CommandFailure(message: "노트에 쓸 글이 비었어요")
        }
    }

    private static func requireSaved(_ viewModel: NotesViewModel) throws {
        guard !viewModel.hadWriteFailure else {
            throw CommandFailure(message: "노트를 저장하지 못했어요. 노트 패널에서 저장 실패를 확인해 주세요")
        }
    }

    private static func summary(_ note: NoteItem) -> JSONValue {
        .object(["id": .string(note.id), "title": .string(note.displayTitle)])
    }

    /// 이번 실행에서 저장이 한 번이라도 실패했으면 뷰 모델은 디스크를 다시 읽지 않는다(메모리가 더 새로울 수 있다).
    /// 그때 옛 목록을 성공으로 답하면 에이전트가 디스크의 내용으로 믿으므로 오류로 끝낸다.
    private static func reload(_ viewModel: NotesViewModel) throws {
        viewModel.reloadFromDisk()
        guard !viewModel.hadWriteFailure else {
            throw CommandFailure(message: "이번 실행에서 노트 저장이 실패해 노트 폴더를 다시 읽지 않았어요. 노트 패널에서 저장 실패를 확인해 주세요")
        }
    }

    /// id는 `<밀리초>-<UUID>`로 길어서, 다른 노트와 겹치지 않는 앞부분만 쳐도 받는다. 똑같은 id가 있으면 그것이 이긴다.
    static func resolve(_ id: String, in notes: [NoteItem]) throws -> NoteItem {
        let key = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw CommandFailure(message: "노트 id가 비었어요") }
        if let exact = notes.first(where: { $0.id == key }) { return exact }
        let matches = notes.filter { $0.id.hasPrefix(key) }
        switch matches.count {
        case 1:
            return matches[0]
        case 0:
            throw CommandFailure(message: "\(key)(으)로 시작하는 노트가 없어요. id는 lumen notes list로 볼 수 있어요")
        default:
            throw CommandFailure(message: "\(key)(으)로 시작하는 노트가 여럿이에요. 더 길게 쳐 주세요:\n"
                + matches.map { line($0) }.joined(separator: "\n"))
        }
    }

    /// `<id>  <제목>  <미리보기>`. 미리보기가 없으면 뺀다.
    private static func line(_ note: NoteItem) -> String {
        note.preview.isEmpty ? "\(note.id)  \(note.displayTitle)" : "\(note.id)  \(note.displayTitle)  \(note.preview)"
    }
}
