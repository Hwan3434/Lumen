import XCTest
@testable import Lumen

/// `lumen notes list`, `lumen notes read`. 화면과 같은 뷰 모델을 읽는다.
/// 모든 테스트는 임시 폴더의 `NotesViewModel(notesDir:)`로 돈다. 사용자의 실제 노트를 건드리지 않는다.
final class NoteCommandsTests: XCTestCase {
    private var notesDir: URL!

    override func setUpWithError() throws {
        notesDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("LumenNoteCommandTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: notesDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: notesDir)
    }

    private func writeNote(_ id: String, _ text: String) throws {
        try text.write(to: notesDir.appendingPathComponent("\(id).md"), atomically: true, encoding: .utf8)
    }

    private func diskText(_ id: String) -> String? {
        try? String(contentsOf: notesDir.appendingPathComponent("\(id).md"), encoding: .utf8)
    }

    private func json(_ value: JSONValue) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    private func failure(_ body: () throws -> CommandOutput) -> String? {
        do {
            _ = try body()
            return nil
        } catch let error as CommandFailure {
            return error.message
        } catch {
            XCTFail("CommandFailure가 아닌 오류예요: \(error)")
            return nil
        }
    }

    // MARK: - list

    func testListShowsEveryNoteInOrderWithTitleAndPreview() throws {
        try writeNote("1000-aaaa", "# 장 볼 것\n우유\n계란\n빵")
        try writeNote("2000-bbbb", "회의 메모")
        let vm = NotesViewModel(notesDir: notesDir)

        let output = try NoteCommands.list(vm)
        XCTAssertEqual(output.text, "1000-aaaa  장 볼 것  우유 계란\n2000-bbbb  회의 메모\n")
        XCTAssertEqual(try json(output.result), #"{"notes":[{"id":"1000-aaaa","preview":"우유 계란","title":"장 볼 것"},{"id":"2000-bbbb","preview":"","title":"회의 메모"}]}"#)
    }

    /// 순서는 id가 아니라 사이드바 순서(`.order.json`)다.
    func testListFollowsTheSidebarOrder() throws {
        try writeNote("1000-aaaa", "첫째로 만든 노트")
        try writeNote("2000-bbbb", "둘째로 만든 노트")
        try Data(#"["2000-bbbb","1000-aaaa"]"#.utf8).write(to: notesDir.appendingPathComponent(".order.json"))
        let vm = NotesViewModel(notesDir: notesDir)

        XCTAssertEqual(try NoteCommands.list(vm).text, "2000-bbbb  둘째로 만든 노트\n1000-aaaa  첫째로 만든 노트\n")
    }

    /// 패널을 연 적 없이 빈 폴더에 명령이 먼저 와도 패널을 처음 열 때처럼 빈 노트 하나가 생긴다.
    func testListOnAnEmptyFolderShowsOneNewNote() throws {
        let vm = NotesViewModel(notesDir: notesDir)

        let id = try XCTUnwrap(vm.notes.first?.id)
        XCTAssertEqual(try NoteCommands.list(vm).text, "\(id)  새 노트\n")
        XCTAssertEqual(diskText(id), "")
    }

    /// 저장이 실패한 실행에서는 디스크를 다시 읽지 않으므로, 옛 목록을 성공으로 내지 않는다.
    func testCommandsFailAfterAWriteFailure() throws {
        try writeNote("1000-aaaa", "옛 글")
        let vm = NotesViewModel(notesDir: notesDir)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: notesDir.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: notesDir.path) }
        vm.draftDidChange("저장되지 못할 글")

        XCTAssertEqual(failure { try NoteCommands.list(vm) },
                       "이번 실행에서 노트 저장이 실패해 노트 폴더를 다시 읽지 않았어요. 노트 패널에서 저장 실패를 확인해 주세요")
        XCTAssertNotNil(failure { try NoteCommands.read(vm, id: "1000") })
    }

    func testListPicksUpNotesAddedOutsideLumen() throws {
        try writeNote("1000-aaaa", "처음 노트")
        let vm = NotesViewModel(notesDir: notesDir)
        try writeNote("2000-bbbb", "밖에서 만든 노트")

        XCTAssertEqual(try NoteCommands.list(vm).text, "1000-aaaa  처음 노트\n2000-bbbb  밖에서 만든 노트\n")
    }

    /// 읽기 명령이 파일을 쓰는 경우 하나: 노트가 모두 사라졌으면 패널을 열 때처럼 빈 노트 하나를 만든다.
    func testListOnEmptiedFolderCreatesOneEmptyNote() throws {
        try writeNote("1000-aaaa", "곧 지워질 노트")
        let vm = NotesViewModel(notesDir: notesDir)
        try FileManager.default.removeItem(at: notesDir.appendingPathComponent("1000-aaaa.md"))

        let notes = try NoteCommands.list(vm)
        guard case .object(let object) = notes.result, case .array(let items) = object["notes"] else {
            return XCTFail("notes 배열이 있어야 해요: \(notes.result)")
        }
        XCTAssertEqual(items.count, 1)
        let id = try XCTUnwrap(vm.notes.first?.id)
        XCTAssertNotEqual(id, "1000-aaaa")
        XCTAssertEqual(diskText(id), "", "빈 노트가 디스크에 생겨요")
    }

    // MARK: - read

    func testReadPrintsTheBodyOnly() throws {
        try writeNote("1000-aaaa", "# 장 볼 것\n우유\n")
        let vm = NotesViewModel(notesDir: notesDir)

        let output = try NoteCommands.read(vm, id: "1000-aaaa")
        XCTAssertEqual(output.text, "# 장 볼 것\n우유\n")
        XCTAssertEqual(try json(output.result), ##"{"id":"1000-aaaa","text":"# 장 볼 것\n우유\n","title":"장 볼 것"}"##)
    }

    func testReadAcceptsAUniquePrefix() throws {
        try writeNote("1000-aaaa", "첫째")
        try writeNote("2000-bbbb", "둘째")
        let vm = NotesViewModel(notesDir: notesDir)

        XCTAssertEqual(try NoteCommands.read(vm, id: "2000").text, "둘째")
        XCTAssertEqual(try NoteCommands.read(vm, id: "1").text, "첫째")
    }

    func testExactIdWinsOverLongerIdsWithTheSamePrefix() throws {
        try writeNote("1000", "짧은 id")
        try writeNote("1000-bbbb", "긴 id")
        let vm = NotesViewModel(notesDir: notesDir)

        XCTAssertEqual(try NoteCommands.read(vm, id: "1000").text, "짧은 id")
    }

    func testAmbiguousPrefixFailsWithCandidates() throws {
        try writeNote("1000-aaaa", "첫째")
        try writeNote("1000-bbbb", "둘째")
        try writeNote("2000-cccc", "셋째")
        let vm = NotesViewModel(notesDir: notesDir)

        XCTAssertEqual(failure { try NoteCommands.read(vm, id: "1000") },
                       "1000(으)로 시작하는 노트가 여럿이에요. 더 길게 쳐 주세요:\n1000-aaaa  첫째\n1000-bbbb  둘째")
    }

    func testUnknownIdFails() throws {
        try writeNote("1000-aaaa", "첫째")
        let vm = NotesViewModel(notesDir: notesDir)

        XCTAssertEqual(failure { try NoteCommands.read(vm, id: "9") },
                       "9(으)로 시작하는 노트가 없어요. id는 lumen notes list로 볼 수 있어요")
        XCTAssertEqual(failure { try NoteCommands.read(vm, id: "") }, "노트 id가 비었어요", "빈 id는 모든 노트와 겹치므로 받지 않아요")
        XCTAssertEqual(failure { try NoteCommands.read(vm, id: "  ") }, "노트 id가 비었어요")
        XCTAssertEqual(vm.notes.map(\.id), ["1000-aaaa"], "없는 id로 노트를 만들지 않아요")
    }

    /// 읽기 명령이 파일을 쓰는 경우 둘: 치던 글은 먼저 디스크에 내리고, 화면에 보이는 글을 답한다.
    func testReadReturnsTheTypedDraftAndWritesItFirst() throws {
        try writeNote("1000-aaaa", "옛 글")
        let vm = NotesViewModel(notesDir: notesDir)
        vm.draftDidChange("치던 글")

        XCTAssertEqual(try NoteCommands.read(vm, id: "1000-aaaa").text, "치던 글")
        XCTAssertEqual(diskText("1000-aaaa"), "치던 글")
    }

    func testReadPicksUpAnEditMadeOutsideLumen() throws {
        try writeNote("1000-aaaa", "옛 글")
        let vm = NotesViewModel(notesDir: notesDir)
        try writeNote("1000-aaaa", "밖에서 고친 글")

        XCTAssertEqual(try NoteCommands.read(vm, id: "1000-aaaa").text, "밖에서 고친 글")
    }

    // MARK: - 명령 이름과 인자

    func testNoteFeatureServesTheCatalogSpecs() {
        let specs = NoteFeature().commands.map(\.spec)
        XCTAssertEqual(specs, [CommandCatalog.notesList, CommandCatalog.notesRead])
        XCTAssertTrue(specs.allSatisfy { CommandCatalog.all.contains($0) })
    }

    func testCLIParsesNoteReadingCommands() {
        func request(_ words: [String]) -> (CommandRequest, Bool)? {
            guard case .success(.send(let request, let json)) = CLIArguments.parse(words, specs: CommandCatalog.all, readStdin: { nil })
            else { return nil }
            return (request, json)
        }
        XCTAssertEqual(request(["notes", "list"])?.0, CommandRequest(command: "notes.list", arguments: [:]))
        XCTAssertEqual(request(["notes", "read", "1700", "--json"])?.0, CommandRequest(command: "notes.read", arguments: ["id": "1700"]))
        XCTAssertEqual(request(["notes", "read", "1700", "--json"])?.1, true)
        XCTAssertNil(request(["notes", "read"]), "id 없는 notes read는 쓰는 법 오류예요")
    }
}
