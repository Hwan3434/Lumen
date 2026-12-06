import Foundation

/// 일정 명령(`lumen schedule ...`, `lumen events add`). 화면과 같은 `ScheduleStore`를 읽고, 내 일정에만 쓴다.
///
/// 읽기 전에 일정 패널을 열 때와 같은 갱신(`refreshStale()`)을 기다린다. 실패했거나 준비가 안 된 출처가 있으면
/// 일부만 담아 성공으로 답하지 않고 오류로 끝낸다. 에이전트는 성공한 답을 「그날 일정이 이것뿐」으로 믿기 때문이다.
enum ScheduleCommands {
    /// Jira가 느린 날에도 명령이 끝없이 걸리지 않게 하는 상한.
    nonisolated static let refreshTimeout: Duration = .seconds(20)

    static func today(_ store: ScheduleStore, now: Date = Date(), timeout: Duration = refreshTimeout) async throws -> CommandOutput {
        let day = Calendar.current.startOfDay(for: now)
        return try await list(store, from: day, to: day, now: now, timeout: timeout)
    }

    static func list(_ store: ScheduleStore, from: String, to: String, now: Date = Date(),
                     timeout: Duration = refreshTimeout) async throws -> CommandOutput {
        try await list(store, from: day(from), to: day(to), now: now, timeout: timeout)
    }

    private static func list(_ store: ScheduleStore, from: Date, to: Date, now: Date,
                             timeout: Duration) async throws -> CommandOutput {
        try checkRange(from: from, to: to, now: now)
        guard await waitForRefresh(timeout: timeout, { await store.refreshStale() }) else {
            let names = store.refreshingPlugins.map(\.displayName).joined(separator: ", ")
            throw CommandFailure(message: "일정을 받는 데 \(timeout.components.seconds)초가 넘게 걸려 그만 기다렸어요: \(names)")
        }
        try checkSources(store)
        let items = store.visibleItems
            .filter { $0.kind != .span && Calendar.current.startOfDay(for: $0.start) <= to && $0.lastDay >= from }
            .sorted { ($0.start, $0.title) < ($1.start, $1.title) }
        let groupNames = groupNames(store)
        return render(items, from: from, to: to, groupNames: groupNames)
    }

    /// 내 일정에 하나 더한다. 저장과 일정 화면 갱신은 화면의 「추가」와 같은 길(`LocalPlugin.add`)이다.
    /// 날짜는 90일 안으로 막지 않는다. 화면에서도 아무 날에나 더할 수 있다.
    static func add(_ add: (LocalEvent) -> Void, title: String, on: String, until: String?, isVisible: Bool) throws -> CommandOutput {
        let event = try makeEvent(title: title, on: on, until: until)
        add(event)
        let item = LocalPlugin.makeItem(event)
        var text = "내 일정에 넣었어요: \(when(item))  \(item.title)\n"
        if !isVisible {
            text += "내 일정 묶음을 숨겨 두어 일정 화면과 lumen schedule에는 보이지 않아요\n"
        }
        var result = json(item, groupName: LocalPlugin.groupName)
        // 안내는 사람용 글에만 있으니, --json으로 부른 쪽도 숨겨진 것을 알 수 있게 담는다.
        result["visible"] = .bool(isVisible)
        return CommandOutput(text: text, result: .object(result))
    }

    static func makeEvent(title: String, on: String, until: String?) throws -> LocalEvent {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw CommandFailure(message: "일정 제목이 비었어요") }
        let start = try day(on)
        let end = try until.map { try day($0) }
        if let end, end < start {
            throw CommandFailure(message: "--until이 --on보다 앞이에요")
        }
        return LocalEvent(title: title, start: start, end: end)
    }

    // MARK: - 규칙

    /// 갱신을 기다리되 상한을 넘으면 그만 기다린다(갱신은 뒤에서 마저 돈다). 끝났으면 true.
    static func waitForRefresh(timeout: Duration, _ refresh: @escaping @MainActor () async -> Void) async -> Bool {
        await withCheckedContinuation { continuation in
            let once = Once()
            let timer = Task {
                try? await Task.sleep(for: timeout)
                once.finish(continuation, false)
            }
            Task {
                await refresh()
                timer.cancel()
                once.finish(continuation, true)
            }
        }
    }

    /// 두 길(갱신 끝, 상한) 중 먼저 온 것만 답한다.
    private final class Once {
        private var done = false
        func finish(_ continuation: CheckedContinuation<Bool, Never>, _ value: Bool) {
            guard !done else { return }
            done = true
            continuation.resume(returning: value)
        }
    }

    /// Lumen이 받아 두는 기간(오늘 앞뒤 90일) 밖이면 빈 결과가 아니라 오류다. 출처마다 볼 수 있는 기간이 달라지지 않게 한다.
    static func checkRange(from: Date, to: Date, now: Date) throws {
        guard from <= to else { throw CommandFailure(message: "--from이 --to보다 뒤예요") }
        let window = ScheduleStore.window(around: now)
        guard from >= window.start, to < window.end else {
            let last = Calendar.current.date(byAdding: .day, value: -1, to: window.end) ?? window.end
            throw CommandFailure(message: "그 기간은 Lumen이 받아 두지 않아요. \(ymd(window.start))부터 \(ymd(last))까지만 볼 수 있어요")
        }
    }

    /// 조회가 실패한 출처와, 켜져 있는데 준비가 안 된 출처(캘린더 권한 없음처럼 빈 목록으로 끝나는 것)를 모두 오류로 본다.
    static func checkSources(_ store: ScheduleStore) throws {
        var problems = store.failures.map { "\($0.plugin.displayName): \($0.message)" }
        for plugin in store.enabledPlugins {
            if let hint = plugin.setupHint { problems.append("\(plugin.displayName): \(hint)") }
        }
        guard problems.isEmpty else {
            throw CommandFailure(message: "일정을 다 받지 못했어요\n" + problems.joined(separator: "\n"))
        }
    }

    // MARK: - 출력

    private static func groupNames(_ store: ScheduleStore) -> [ScheduleGroupKey: String] {
        var names: [ScheduleGroupKey: String] = [:]
        for plugin in store.enabledPlugins {
            for group in plugin.groups {
                names[ScheduleGroupKey(plugin: plugin.id, group: group.id)] = group.name
            }
        }
        return names
    }

    static func render(_ items: [ScheduleItem], from: Date, to: Date, groupNames: [ScheduleGroupKey: String]) -> CommandOutput {
        let text = items.map { item in
            let group = groupNames[item.groupKey] ?? item.group
            return "\(when(item))  \(item.title)  (\(group))\n"
        }.joined()
        let result = JSONValue.object([
            "from": .string(ymd(from)),
            "to": .string(ymd(to)),
            "items": .array(items.map { .object(json($0, groupName: groupNames[$0.groupKey] ?? $0.group)) }),
        ])
        return CommandOutput(text: text.isEmpty ? "일정이 없어요\n" : text, result: result)
    }

    /// 종일은 `2026-12-10`이나 `2026-12-10~2026-12-12`, 시간 일정은 `2026-12-10 14:00~15:00`.
    private static func when(_ item: ScheduleItem) -> String {
        let startDay = ymd(item.start)
        if item.isAllDay {
            let last = ymd(item.lastDay)
            return last == startDay ? startDay : "\(startDay)~\(last)"
        }
        guard let end = item.end else { return "\(startDay) \(hm(item.start))" }
        let endText = ymd(end) == startDay ? hm(end) : "\(ymd(end)) \(hm(end))"
        return "\(startDay) \(hm(item.start))~\(endText)"
    }

    /// 종일 항목은 날짜만, 끝은 포함하는 마지막 날(`lastDay`)이다. 시간 일정은 시간대가 붙은 ISO 8601이다.
    private static func json(_ item: ScheduleItem, groupName: String) -> [String: JSONValue] {
        var object: [String: JSONValue] = [
            "id": .string(item.id),
            "source": .string(item.plugin.rawValue),
            "group": .string(groupName),
            "title": .string(item.title),
            "kind": .string(item.kind.rawValue),
            "allDay": .bool(item.isAllDay),
        ]
        if item.isAllDay {
            object["start"] = .string(ymd(item.start))
            object["end"] = .string(ymd(item.lastDay))
        } else {
            object["start"] = .string(iso(item.start))
            object["end"] = item.end.map { .string(iso($0)) } ?? .null
        }
        if let status = item.status { object["status"] = .string(status.rawValue) }
        if let subtitle = item.subtitle { object["subtitle"] = .string(subtitle) }
        if let location = item.location { object["location"] = .string(location) }
        if let url = item.url { object["url"] = .string(url.absoluteString) }
        return object
    }

    // MARK: - 날짜

    /// CLI가 모양을 이미 봤지만, 앱에 바로 온 요청도 같은 규칙으로 본다.
    private static func day(_ text: String) throws -> Date {
        guard let date = DateParsers.day(text) else {
            throw CommandFailure(message: "날짜는 2026-12-10 모양으로 써 주세요: \(text)")
        }
        return date
    }

    private static func ymd(_ date: Date) -> String { DateParsers.ymd.string(from: date) }

    private static func hm(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }

    private static func iso(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.timeZone = .current
        return f.string(from: date)
    }
}
