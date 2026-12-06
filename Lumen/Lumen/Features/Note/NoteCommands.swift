import Foundation

/// 노트 명령(`lumen notes ...`). 화면과 같은 뷰 모델을 읽는다.
enum NoteCommands {
    static func list(_ viewModel: NotesViewModel) -> CommandOutput {
        CommandOutput(text: "", result: .null)
    }

    static func read(_ viewModel: NotesViewModel, id: String) throws -> CommandOutput {
        CommandOutput(text: "", result: .null)
    }
}
