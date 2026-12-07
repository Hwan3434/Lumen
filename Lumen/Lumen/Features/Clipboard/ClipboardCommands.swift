import Foundation

/// 클립보드 명령(`lumen clipboard search`). 화면과 같은 `ClipboardStore.shared.history`를 읽기만 한다.
///
/// 기본으로 꺼져 있다(`CommandSettings.allowsClipboardSearch()`). 기록은 사용자가 고른 글이 아니라 지나간 모든 복사라서다.
/// 비밀번호 관리자 항목은 기록할 때 이미 걸러지므로 여기서 따로 거르지 않는다(같은 규칙이 두 곳에 있으면 한쪽만 바뀐다).
enum ClipboardCommands {
    /// 한 번에 주는 항목 수와 항목당 글자 수. 에이전트의 대화에 기록이 통째로 들어가지 않게 한다.
    nonisolated static let maxItems = 20
    nonisolated static let maxCharacters = 4000

    static func search(_ history: [ClipboardItem], query: String, isAllowed: Bool) throws -> CommandOutput {
        guard isAllowed else {
            throw CommandFailure(message: "클립보드 검색이 꺼져 있어요. Lumen 설정 › 명령줄에서 켜 주세요")
        }
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { throw CommandFailure(message: "검색어가 비었어요") }

        // 검색 기준은 화면과 같다(글 항목은 앞 200자, 파일 항목은 파일 이름). 이미지 항목은 내보내지 않는다.
        let matches = history.filter { $0.kind != .image && $0.searchKey.contains(key) }
        let shown = Array(matches.prefix(maxItems))
        let more = matches.count > shown.count

        var blocks = shown.map { block($0) }
        if more {
            blocks.append("\(matches.count)개 중 앞의 \(maxItems)개만 보여요. 검색어를 더 좁혀 주세요\n")
        }
        let text = shown.isEmpty ? "찾은 항목이 없어요\n" : blocks.joined(separator: "\n")
        let result = JSONValue.object([
            "query": .string(query),
            "items": .array(shown.map { json($0) }),
            "more": .bool(more),
        ])
        return CommandOutput(text: text, result: result)
    }

    /// 머리 줄(`2026-12-07 08:15  텍스트  Safari`) 뒤에 본문이나 경로를 한 줄에 하나씩.
    private static func block(_ item: ClipboardItem) -> String {
        var head = "\(stamp(item.date))  \(item.kind.label)"
        if let app = item.sourceApp { head += "  \(app)" }
        let (body, truncated) = content(item)
        var lines = head + "\n" + body
        // "\r\n"은 글자 하나라 hasSuffix("\n")로는 못 잡는다. 끝 글자가 줄바꿈인지로 본다.
        if lines.last?.isNewline != true { lines += "\n" }
        if truncated { lines += "…(\(maxCharacters)자에서 잘랐어요)\n" }
        return lines
    }

    private static func json(_ item: ClipboardItem) -> JSONValue {
        let (body, truncated) = content(item)
        var object: [String: JSONValue] = [
            "id": .string(item.id.uuidString),
            "date": .string(iso(item.date)),
            "kind": .string(item.kind == .file ? "file" : "text"),
            "truncated": .bool(truncated),
        ]
        if item.kind == .file {
            object["paths"] = .array((item.fileURLs ?? []).map { .string($0.path) })
        } else {
            object["text"] = .string(body)
        }
        if let app = item.sourceApp { object["sourceApp"] = .string(app) }
        return .object(object)
    }

    /// 글 항목은 본문을 앞 4000자까지, 파일 항목은 경로를 한 줄에 하나씩.
    private static func content(_ item: ClipboardItem) -> (String, Bool) {
        if item.kind == .file {
            return ((item.fileURLs ?? []).map(\.path).joined(separator: "\n"), false)
        }
        let text = item.text ?? ""
        guard text.count > maxCharacters else { return (text, false) }
        return (String(text.prefix(maxCharacters)), true)
    }

    /// 일정 명령과 같이 지금 시간대가 붙은 ISO 8601.
    private static func iso(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.timeZone = .current
        return f.string(from: date)
    }

    private static func stamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.string(from: date)
    }
}
