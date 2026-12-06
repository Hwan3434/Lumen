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
            return "\(error)"
        }
    }

    // MARK: - list

    func testListShowsEveryNoteInOrderWithTitleAndPreview() throws {
        try writeNote("1000-aaaa", "# 장 볼 것\n우유\n계란\n빵")
        try writeNote("2000-bbbb", "회의 메모")
        let vm = NotesViewModel(notesDir: notesDir)

        let output = NoteCommands.list(vm)
        XCTAssertEqual(output.text, "1000-aaaa  장 볼 것  우유 계란\n2000-bbbb  회의 메모")
        XCTAssertEqual(try json(output.result), #"{"notes":[{"id":"1000-aaaa","preview":"우유 계란","title":"장 볼 것"},{"id":"2000-bbbb","preview":"","title":"회의 메모"}]}"#)
    }

    func testListPicksUpNotesAddedOutsideLumen() throws {
        try writeNote("1000-aaaa", "처음 노트")
        let vm = NotesViewModel(notesDir: notesDir)
        try writeNote("2000-bbbb", "밖에서 만든 노트")

        XCTAssertEqual(NoteCommands.list(vm).text, "1000-aaaa  처음 노트\n2000-bbbb  밖에서 만든 노트")
    }

    /// 읽기 명령이 파일을 쓰는 경우 하나: 노트가 모두 사라졌으면 패널을 열 때처럼 빈 노트 하나를 만든다.
    func testListOnEmptiedFolderCreatesOneEmptyNote() throws {
        try writeNote("1000-aaaa", "곧 지워질 노트")
        let vm = NotesViewModel(notesDir: notesDir)
        try FileManager.default.removeItem(at: notesDir.appendingPathComponent("1000-aaaa.md"))

        let notes = NoteCommands.list(vm)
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

        let message = try XCTUnwrap(failure { try NoteCommands.read(vm, id: "1000") })
        XCTAssertTrue(message.contains("1000-aaaa  첫째"), message)
        XCTAssertTrue(message.contains("1000-bbbb  둘째"), message)
        XCTAssertFalse(message.contains("2000-cccc"), message)
    }

    func testUnknownIdFails() throws {
        try writeNote("1000-aaaa", "첫째")
        let vm = NotesViewModel(notesDir: notesDir)

        let message = try XCTUnwrap(failure { try NoteCommands.read(vm, id: "9") })
        XCTAssertTrue(message.contains("9"), message)
        XCTAssertNotNil(failure { try NoteCommands.read(vm, id: "") }, "빈 id는 모든 노트와 겹치므로 받지 않아요")
        XCTAssertNotNil(failure { try NoteCommands.read(vm, id: "  ") })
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
