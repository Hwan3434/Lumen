import XCTest
@testable import Lumen

/// 일정 명령의 규칙(문서 7장): 답하기 전에 갱신을 기다리는지, 실패했거나 준비가 안 된 출처가 있으면 오류인지,
/// 90일 밖의 날짜가 오류인지. 가짜 출처를 넣은 `ScheduleStore`로 보고, `LocalPlugin.shared`의 저장은 부르지 않는다.
@MainActor
final class ScheduleCommandsTests: XCTestCase {
    private let cal = Calendar.current
    /// 2026-12-10 정오. 날짜 경계에서 흔들리지 않게 한낮으로 둔다.
    private lazy var now = cal.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 12))!

    private func day(_ text: String) -> Date { DateParsers.ymd.date(from: text)! }

    /// 그날 `hour`시를 지금 시간대의 오프셋을 붙여 쓴 문자열(`2026-12-10T14:00:00+09:00`).
    private func local(_ text: String, hour: Int) -> String {
        let date = day(text).addingTimeInterval(TimeInterval(hour * 3600))
        let seconds = TimeZone.current.secondsFromGMT(for: date)
        let offset = seconds == 0 ? "Z" : String(format: "%@%02d:%02d", seconds < 0 ? "-" : "+", abs(seconds) / 3600, abs(seconds) % 3600 / 60)
        return "\(text)T\(String(format: "%02d", hour)):00:00\(offset)"
    }

    private func allDay(_ id: String, _ plugin: FakeSchedulePlugin, group: String = "g", title: String,
                        start: String, end: String? = nil, kind: ScheduleItem.Kind = .event) -> ScheduleItem {
        ScheduleItem(id: id, plugin: plugin.id, group: group, title: title, start: day(start), end: end.map(day),
                     isAllDay: true, kind: kind)
    }

    private func timed(_ id: String, _ plugin: FakeSchedulePlugin, title: String, start: String, from: Int, to: Int) -> ScheduleItem {
        ScheduleItem(id: id, plugin: plugin.id, group: "g", title: title,
                     start: day(start).addingTimeInterval(TimeInterval(from * 3600)),
                     end: day(start).addingTimeInterval(TimeInterval(to * 3600)),
                     isAllDay: false, kind: .event)
    }

    // MARK: - 갱신

    func testWaitsForRefreshBeforeAnswering() async throws {
        let plugin = FakeSchedulePlugin(name: "캘린더", groups: [("g", true)])
        plugin.items = [allDay("a", plugin, title: "회의", start: "2026-12-10")]
        let store = ScheduleStore(plugins: [plugin])

        let output = try await ScheduleCommands.today(store, now: now)

        XCTAssertEqual(plugin.fetchCount, 1, "패널을 연 적이 없어도 답하기 전에 받는다")
        XCTAssertEqual(output.text, "2026-12-10  회의  (g)\n")
    }

    func testTimeoutNamesTheSourceStillLoading() async {
        let slow = FakeSchedulePlugin(name: "Jira", groups: [("g", true)])
        let gate = Gate()
        slow.beforeReturn = { await gate.wait() }
        let store = ScheduleStore(plugins: [slow])
        // 상한이 듣지 않는 회귀가 생겨도 테스트가 멈추지 않고 실패하게, 넉넉히 기다린 뒤 조회를 푼다.
        Task { try? await Task.sleep(for: .seconds(5)); gate.open() }

        await assertFailure(containing: "Jira") {
            try await ScheduleCommands.today(store, now: self.now, timeout: .milliseconds(100))
        }
        // 붙잡아 둔 조회를 풀어 테스트가 끝난 뒤에 남지 않게 한다.
        gate.open()
        await store.refreshStale()
    }

    func testFailedSourceIsAnError() async {
        let ok = FakeSchedulePlugin(name: "내 일정", groups: [("g", true)])
        ok.items = [allDay("a", ok, title: "회의", start: "2026-12-10")]
        let broken = FakeSchedulePlugin(name: "Jira", groups: [("g", true)])
        broken.error = URLError(.notConnectedToInternet)
        let store = ScheduleStore(plugins: [ok, broken])

        await assertFailure(containing: "Jira") { try await ScheduleCommands.today(store, now: self.now) }
    }

    func testEnabledButNotReadySourceIsAnError() async {
        let calendar = FakeSchedulePlugin(name: "캘린더", groups: [("g", true)])
        calendar.setupHint = "캘린더를 읽을 권한이 없어요."
        let store = ScheduleStore(plugins: [calendar])

        await assertFailure(containing: "권한이 없어요") { try await ScheduleCommands.today(store, now: self.now) }
    }

    func testDisabledSourceIsNotAnError() async throws {
        let off = FakeSchedulePlugin(name: "캘린더", groups: [("g", true)])
        off.isEnabled = false
        off.setupHint = "권한 없음"
        off.error = URLError(.badServerResponse)
        let store = ScheduleStore(plugins: [off])

        let output = try await ScheduleCommands.today(store, now: now)
        XCTAssertEqual(output.text, "일정이 없어요\n")
    }

    // MARK: - 기간

    func testOutsideNinetyDaysIsAnError() async {
        let store = ScheduleStore(plugins: [])
        // 2026-12-10 앞뒤 90일: 2026-09-11 ~ 2027-03-10
        await assertFailure(containing: "받아 두지 않아요") {
            try await ScheduleCommands.list(store, from: "2026-09-10", to: "2026-12-10", now: self.now)
        }
        await assertFailure(containing: "받아 두지 않아요") {
            try await ScheduleCommands.list(store, from: "2026-12-10", to: "2027-03-11", now: self.now)
        }
        do {
            _ = try await ScheduleCommands.list(store, from: "2026-09-11", to: "2027-03-10", now: now)
        } catch {
            XCTFail("끝 날짜까지는 받는다: \(error)")
        }
    }

    func testFromAfterToIsAnError() async {
        let store = ScheduleStore(plugins: [])
        await assertFailure(containing: "--from") {
            try await ScheduleCommands.list(store, from: "2026-12-11", to: "2026-12-10", now: self.now)
        }
    }

    // MARK: - 출력

    func testListShowsOverlappingVisibleItemsInOrder() async throws {
        let plugin = FakeSchedulePlugin(name: "캘린더", groups: [("g", true), ("hidden", false)])
        plugin.items = [
            allDay("trip", plugin, title: "출장", start: "2026-12-08", end: "2026-12-11"),
            timed("meet", plugin, title: "회의", start: "2026-12-12", from: 14, to: 15),
            allDay("edge", plugin, title: "어제부터", start: "2026-12-09", end: "2026-12-10"),
            allDay("before", plugin, title: "지난 일", start: "2026-12-09"),
            allDay("after", plugin, title: "나중 일", start: "2026-12-13"),
            allDay("secret", plugin, group: "hidden", title: "숨긴 묶음", start: "2026-12-12"),
            allDay("sprint", plugin, title: "스프린트", start: "2026-12-01", end: "2026-12-20", kind: .span),
        ]
        let store = ScheduleStore(plugins: [plugin])

        let output = try await ScheduleCommands.list(store, from: "2026-12-10", to: "2026-12-12", now: now)

        XCTAssertEqual(output.text, """
        2026-12-08~2026-12-11  출장  (g)
        2026-12-09~2026-12-10  어제부터  (g)
        2026-12-12 14:00~15:00  회의  (g)

        """, "걸친 항목만, 숨긴 묶음과 기간 항목은 빼고, 시작 순서로")
    }

    func testJSONShape() async throws {
        let plugin = FakeSchedulePlugin(name: "캘린더", groups: [("g", true)])
        plugin.items = [
            allDay("trip", plugin, title: "출장", start: "2026-12-10", end: "2026-12-11"),
            timed("meet", plugin, title: "회의", start: "2026-12-10", from: 14, to: 15),
            ScheduleItem(id: "PROJ-1", plugin: plugin.id, group: "g", title: "마감", start: day("2026-12-10").addingTimeInterval(16 * 3600),
                         end: nil, isAllDay: false, kind: .task, status: .inProgress, subtitle: "PROJ-1", location: "3층",
                         url: URL(string: "https://example.com/PROJ-1")),
        ]
        let store = ScheduleStore(plugins: [plugin])

        let output = try await ScheduleCommands.today(store, now: now)

        guard case .object(let root) = output.result, case .array(let items)? = root["items"] else {
            return XCTFail("\(output.result)")
        }
        XCTAssertEqual(root["from"], .string("2026-12-10"))
        XCTAssertEqual(root["to"], .string("2026-12-10"))
        XCTAssertEqual(items.count, 3)
        XCTAssertEqual(items[0], .object([
            "id": .string("trip"), "source": .string(plugin.id.rawValue), "group": .string("g"),
            "title": .string("출장"), "kind": .string("event"), "allDay": .bool(true),
            "start": .string("2026-12-10"), "end": .string("2026-12-11"),
        ]), "종일 항목은 날짜만, 끝은 포함하는 마지막 날")
        XCTAssertEqual(items[1], .object([
            "id": .string("meet"), "source": .string(plugin.id.rawValue), "group": .string("g"),
            "title": .string("회의"), "kind": .string("event"), "allDay": .bool(false),
            "start": .string(local("2026-12-10", hour: 14)), "end": .string(local("2026-12-10", hour: 15)),
        ]), "시간 일정은 지금 시간대가 붙은 ISO 8601")
        XCTAssertEqual(items[2], .object([
            "id": .string("PROJ-1"), "source": .string(plugin.id.rawValue), "group": .string("g"),
            "title": .string("마감"), "kind": .string("task"), "allDay": .bool(false),
            "start": .string(local("2026-12-10", hour: 16)), "end": .null,
            "status": .string("inProgress"), "subtitle": .string("PROJ-1"), "location": .string("3층"),
            "url": .string("https://example.com/PROJ-1"),
        ]), "끝이 없으면 null, 있는 선택 키는 담는다")
    }

    // MARK: - 내 일정 추가

    func testMakeEvent() throws {
        let one = try ScheduleCommands.makeEvent(title: "  치과  ", on: "2026-12-10", until: nil)
        XCTAssertEqual(one.title, "치과")
        XCTAssertEqual(one.start, day("2026-12-10"))
        XCTAssertNil(one.end)

        let span = try ScheduleCommands.makeEvent(title: "휴가", on: "2026-12-10", until: "2026-12-12")
        XCTAssertEqual(span.end, day("2026-12-12"))

        let sameDay = try ScheduleCommands.makeEvent(title: "휴가", on: "2026-12-10", until: "2026-12-10")
        XCTAssertNil(sameDay.end, "끝이 시작과 같으면 하루짜리")

        XCTAssertThrowsError(try ScheduleCommands.makeEvent(title: " ", on: "2026-12-10", until: nil))
        XCTAssertThrowsError(try ScheduleCommands.makeEvent(title: "휴가", on: "2026-12-10", until: "2026-12-09"))
        XCTAssertThrowsError(try ScheduleCommands.makeEvent(title: "휴가", on: "2026-13-40", until: nil))
    }

    func testAddPassesEventToLocalPluginPath() throws {
        var added: [LocalEvent] = []
        let output = try ScheduleCommands.add({ added.append($0) }, title: "휴가", on: "2026-12-10", until: "2026-12-12",
                                              isVisible: true)

        XCTAssertEqual(added.map(\.title), ["휴가"])
        XCTAssertEqual(output.text, "내 일정에 넣었어요: 2026-12-10~2026-12-12  휴가\n")
        XCTAssertEqual(output.result, .object([
            "id": .string("local.\(added[0].id.uuidString)"), "source": .string("local"), "group": .string("내 일정"),
            "title": .string("휴가"), "kind": .string("event"), "allDay": .bool(true),
            "start": .string("2026-12-10"), "end": .string("2026-12-12"), "subtitle": .string("내 일정"),
            "visible": .bool(true),
        ]))

        XCTAssertNil(try? ScheduleCommands.add({ added.append($0) }, title: "", on: "2026-12-10", until: nil, isVisible: true))
        XCTAssertEqual(added.count, 1, "틀린 요청은 더하지 않는다")
    }

    func testAddWarnsWhenMyScheduleIsHidden() throws {
        let output = try ScheduleCommands.add({ _ in }, title: "치과", on: "2026-12-10", until: nil, isVisible: false)
        XCTAssertEqual(output.text, "내 일정에 넣었어요: 2026-12-10  치과\n"
                       + "내 일정 묶음을 숨겨 두어 일정 화면과 lumen schedule에는 보이지 않아요\n")
        guard case .object(let json) = output.result else { return XCTFail("\(output.result)") }
        XCTAssertEqual(json["visible"], .bool(false), "--json으로 부른 에이전트도 숨겨진 것을 알 수 있다")
    }

    // MARK: - 명령 이름과 인자

    func testScheduleFeatureServesTheCatalogSpecs() {
        let specs = ScheduleFeature().commands.map(\.spec)
        XCTAssertEqual(specs, [CommandCatalog.scheduleToday, CommandCatalog.scheduleList, CommandCatalog.eventsAdd])
        XCTAssertTrue(specs.allSatisfy { CommandCatalog.all.contains($0) })
    }

    func testCLIParsesScheduleCommands() {
        func parse(_ words: [String]) -> CommandRequest? {
            guard case .success(.send(let request, _)) = CLIArguments.parse(words, specs: CommandCatalog.all, readStdin: { nil })
            else { return nil }
            return request
        }
        XCTAssertEqual(parse(["schedule", "today"]), CommandRequest(command: "schedule.today", arguments: [:]))
        XCTAssertNil(parse(["schedule", "today", "내일"]), "남는 인자는 쓰는 법 오류")
        XCTAssertEqual(parse(["schedule", "list", "--from", "2026-12-10", "--to", "2026-12-16"]),
                       CommandRequest(command: "schedule.list", arguments: ["from": "2026-12-10", "to": "2026-12-16"]))
        XCTAssertNil(parse(["schedule", "list", "--from", "내일", "--to", "2026-12-16"]))
        XCTAssertNil(parse(["schedule", "list", "--from", "2026-12-10"]))

        XCTAssertEqual(parse(["events", "add", "치과", "예약", "--on", "2026-12-10"]),
                       CommandRequest(command: "events.add", arguments: ["title": "치과 예약", "on": "2026-12-10"]),
                       "제목은 남은 낱말을 이어 받는다")
        XCTAssertEqual(parse(["events", "add", "--on", "2026-12-10", "휴가", "--until", "2026-12-12"]),
                       CommandRequest(command: "events.add", arguments: ["title": "휴가", "on": "2026-12-10", "until": "2026-12-12"]),
                       "옵션이 제목 앞이나 사이에 와도 된다")
        XCTAssertNil(parse(["events", "add", "치과"]), "--on이 빠지면 쓰는 법 오류")
        XCTAssertNil(parse(["events", "add", "--on", "2026-12-10"]), "제목이 빠지면 쓰는 법 오류")
        XCTAssertNil(parse(["events", "add", "치과", "--on", "12/10"]))
    }

    private func assertFailure(containing text: String, file: StaticString = #filePath, line: UInt = #line,
                               _ body: () async throws -> CommandOutput) async {
        do {
            let output = try await body()
            XCTFail("오류여야 한다: \(output.text)", file: file, line: line)
        } catch let failure as CommandFailure {
            XCTAssertTrue(failure.message.contains(text), failure.message, file: file, line: line)
        } catch {
            XCTFail("\(error)", file: file, line: line)
        }
    }
}

/// 가짜 출처의 조회를 테스트가 풀어 줄 때까지 붙잡아 둔다.
@MainActor
private final class Gate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        waiters.forEach { $0.resume() }
        waiters = []
    }
}
