import XCTest

/// 지침 문장 대신 레포 규칙을 테스트로 막는다. 실패 메시지에 무엇을 대신 할지 적는다.
final class RepoRulesTests: XCTestCase {
    private let projectRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private var pbxproj: String {
        get throws {
            try String(contentsOf: projectRoot.appendingPathComponent("Lumen.xcodeproj/project.pbxproj"), encoding: .utf8)
        }
    }

    private func swiftFiles(in folder: String) throws -> [(name: String, text: String)] {
        let base = projectRoot.appendingPathComponent(folder)
        let paths = FileManager.default.enumerator(atPath: base.path)?.compactMap { $0 as? String } ?? []
        return try paths.filter { $0.hasSuffix(".swift") }.map {
            ($0, try String(contentsOf: base.appendingPathComponent($0), encoding: .utf8))
        }
    }

    func testProjectFileHasNoSourceFileReferences() throws {
        let lines = try pbxproj.split(separator: "\n").filter {
            $0.contains("isa = PBXFileReference") && $0.contains(".swift")
        }
        XCTAssertEqual(lines, [], """
            project.pbxproj에 Swift 파일 참조가 생겼어요. 폴더 동기화 프로젝트라 파일은 폴더에 만들기만 하면 타겟에 들어가요. \
            project.pbxproj를 되돌리고 파일만 두세요.
            """)
    }

    // 서명이 바뀌면 macOS가 다른 앱으로 보고 손쉬운 사용 권한을 다시 묻는다(docs/decisions.md).
    func testEveryTargetConfigSignsWithPersonalTeam() throws {
        let text = try pbxproj
        let message = """
            앱·테스트 타겟의 Debug·Release 네 구성 모두 무료 개발자 팀 928X8H4B4T의 Apple Development 인증서로 서명해야 해요. \
            DEVELOPMENT_TEAM과 CODE_SIGN_IDENTITY를 되돌리세요.
            """
        XCTAssertEqual(text.components(separatedBy: "DEVELOPMENT_TEAM = 928X8H4B4T;").count - 1, 4, message)
        XCTAssertEqual(text.components(separatedBy: "\"CODE_SIGN_IDENTITY[sdk=macosx*]\" = \"Apple Development\";").count - 1, 4, message)
        XCTAssertFalse(text.contains("CODE_SIGN_IDENTITY = \"-\""), message)
        XCTAssertFalse(text.range(of: "DEVELOPMENT_TEAM = (?!928X8H4B4T;)", options: .regularExpression) != nil, message)
    }

    // 테스트 호스트가 실제 앱이라 공유 저장소에 쓰면 설치된 Lumen의 데이터가 바뀐다.
    func testTestsDoNotWriteSharedAppStorage() throws {
        let forbidden = [
            ("UserDefaults.standard", "UserDefaults(suiteName:)에 테스트 전용 이름을 주세요"),
            ("LumenStorage.baseURL = ", "저장 경로를 임시 폴더로 주입하세요"),
            (".saved = ", "LumenUIStore.shared의 메모리 값만 바꾸세요(SnapshotEnvironment)"),
        ]
        for file in try swiftFiles(in: "LumenTests") where file.name != "RepoRulesTests.swift" {
            for (pattern, fix) in forbidden {
                XCTAssertFalse(file.text.contains(pattern), "\(file.name)에서 \(pattern)를 써요. 테스트 호스트는 실제 앱이라 \(fix).")
            }
        }
    }

    // 명령줄 도구(`lumen`)는 앱 실행 파일을 같이 쓴다. CLI로 갈린 길이 LumenApp이나 AppDelegate에 닿으면
    // 설치된 Lumen의 단축키, 클램쉘 모드, 설정을 건드린다(docs/pitfalls.md).
    func testCommandLineBranchComesBeforeTheApp() throws {
        let entry = try String(contentsOf: projectRoot.appendingPathComponent("Lumen/LumenApp.swift"), encoding: .utf8)
        // 주석이 아닌 코드 줄만 본다.
        let branch = entry.range(of: #"(?m)^\s*if LumenCLI\.handles\(CommandLine\.arguments\)"#, options: .regularExpression)
        let app = entry.range(of: #"(?m)^\s*LumenApp\.main\(\)"#, options: .regularExpression)
        XCTAssertNotNil(branch, "LumenApp.swift의 시작점이 LumenCLI.handles로 CLI인지 먼저 가려야 해요.")
        XCTAssertNotNil(app, "LumenApp.swift의 시작점이 CLI가 아닐 때 LumenApp.main()을 불러야 해요.")
        if let branch, let app {
            XCTAssertLessThan(branch.lowerBound, app.lowerBound, "CLI를 가르는 줄을 LumenApp.main()보다 앞에 두세요.")
        }
        XCTAssertNotNil(entry.range(of: #"if LumenCLI\.handles\(CommandLine\.arguments\) \{\s*exit\(LumenCLI\.run\(CommandLine\.arguments\)"#,
                                    options: .regularExpression),
                        "CLI로 갈린 길은 그 자리에서 exit로 끝내야 해요. 끝내지 않으면 LumenApp.main()으로 넘어가 두 번째 Lumen이 떠요.")
        let mains = try swiftFiles(in: "Lumen").filter { $0.text.contains("@main") }.map(\.name)
        XCTAssertEqual(mains, ["LumenApp.swift"], "@main은 LumenApp.swift의 시작점 하나에만 두세요.")
        XCTAssertNotNil(entry.range(of: #"@main\s+enum LumenEntry"#, options: .regularExpression),
                        "@main은 CLI를 먼저 가르는 LumenEntry에 두고, LumenApp에서는 떼세요.")
    }

    func testCommandLineCodeStaysAwayFromAppState() throws {
        let forbidden = ["UserDefaults", "AppDelegate", "NSApplication", "NSApp", ".shared", "LumenStorage.baseURL"]
        let files = try swiftFiles(in: "Lumen/CLI")
        XCTAssertFalse(files.isEmpty, "Lumen/CLI 폴더를 찾지 못했어요. CLI 파일을 옮겼다면 이 검사의 폴더도 고치세요.")
        for file in files {
            for pattern in forbidden {
                XCTAssertFalse(file.text.contains(pattern), """
                    CLI/\(file.name)에서 \(pattern)를 써요. CLI는 인자를 풀고 소켓으로 보내고 답을 찍기만 해요. \
                    앱 상태는 실행 중인 Lumen이 소켓 너머에서 다뤄요.
                    """)
            }
        }
    }

    func testAppCodeUsesDesignTokensForColorAndFont() throws {
        let forbidden = ["Color(red:", "Color(.sRGB", "NSColor(red:", ".font(.system(size:", "NSFont.systemFont(ofSize:"]
        for file in try swiftFiles(in: "Lumen") where !file.name.hasPrefix("DesignSystem/") {
            for pattern in forbidden {
                XCTAssertFalse(file.text.contains(pattern), "\(file.name)에서 \(pattern)를 써요. DESIGN.md의 색·글꼴 토큰을 쓰고, 없으면 DesignSystem/에 토큰을 더하세요.")
            }
        }
    }

    // 0은 간격이 없다는 뜻이라 허용한다. 고정 숫자가 필요하면 이름 붙은 상수로 둔다(DESIGN.md 3절).
    func testAppCodeUsesSpacingTokens() throws {
        let literal = #"(padding\((\.[a-zA-Z]+, *)?|spacing: *|cornerRadius: *|frame\((width|height): *)[1-9][0-9.]*"#
        for file in try swiftFiles(in: "Lumen") where !file.name.hasPrefix("DesignSystem/") {
            let hit = file.text.range(of: literal, options: .regularExpression).map { String(file.text[$0]) }
            XCTAssertNil(hit, "\(file.name)에서 숫자 값 \(hit ?? "")을 바로 써요. LumenTokens.Space 같은 간격 토큰을 쓰고, 밀도와 상관없는 고정 숫자면 이름 붙은 상수로 두세요.")
        }
    }

    // 밀도 토큰은 계산 프로퍼티라 매번 현재 밀도를 읽는다. 저장하면 밀도를 바꿔도 처음 값에 묶인다.
    func testDensityTokensAreNotStored() throws {
        let stored = #"(?m)^    (@[A-Za-z]+ )*((private|fileprivate) )?(static )?(let|var) [A-Za-z_]+( *: *[A-Za-z]+)? *= *(LumenTokens\.Space|LumenDensity\.current|LumenTextStyle\.|LumenIcon\.Size)"#
        for file in try swiftFiles(in: "Lumen") where !file.name.hasPrefix("DesignSystem/") {
            let hit = file.text.range(of: stored, options: .regularExpression).map { String(file.text[$0]) }
            XCTAssertNil(hit, "\(file.name)에서 밀도에 따라 바뀌는 값을 저장해요: \(hit ?? ""). `static var x: CGFloat { LumenTokens.Space.s2 }`처럼 계산 프로퍼티로 바꾸세요.")
        }
    }
}
