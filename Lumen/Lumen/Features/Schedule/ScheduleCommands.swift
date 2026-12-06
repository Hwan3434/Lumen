import Foundation

/// 일정 명령(`lumen schedule ...`, `lumen events add`). 빈 뼈대다.
enum ScheduleCommands {
    nonisolated static let refreshTimeout: Duration = .seconds(20)

    static func today(_ store: ScheduleStore, now: Date = Date(), timeout: Duration = refreshTimeout) async throws -> CommandOutput {
        throw CommandFailure(message: "구현 전")
    }

    static func list(_ store: ScheduleStore, from: String, to: String, now: Date = Date(),
                     timeout: Duration = refreshTimeout) async throws -> CommandOutput {
        throw CommandFailure(message: "구현 전")
    }

    static func add(_ add: (LocalEvent) -> Void, title: String, on: String, until: String?, isVisible: Bool) throws -> CommandOutput {
        throw CommandFailure(message: "구현 전")
    }

    static func makeEvent(title: String, on: String, until: String?) throws -> LocalEvent {
        throw CommandFailure(message: "구현 전")
    }
}
