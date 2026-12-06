import Foundation

/// 클립보드 명령(`lumen clipboard search`). 빈 뼈대다.
enum ClipboardCommands {
    nonisolated static let maxItems = 20
    nonisolated static let maxCharacters = 4000

    static func search(_ history: [ClipboardItem], query: String, isAllowed: Bool) throws -> CommandOutput {
        throw CommandFailure(message: "구현 전")
    }
}
