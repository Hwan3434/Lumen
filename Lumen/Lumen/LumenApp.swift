import SwiftUI

/// 실행 파일의 시작점. 앱과 명령줄 도구(`lumen`)가 같은 실행 파일을 쓴다.
@main
enum LumenEntry {
    static func main() {
        // CLI로 갈리면 LumenApp도 AppDelegate도 만들지 않고 끝낸다. 앱 시작 코드가 돌면 설치된 Lumen의
        // 단축키, 클램쉘 모드, 설정을 건드린다(docs/pitfalls.md). 이 줄은 LumenApp.main()보다 앞에 둔다.
        if LumenCLI.handles(CommandLine.arguments) {
            exit(LumenCLI.run(CommandLine.arguments).rawValue)
        }
        LumenApp.main()
    }
}

struct LumenApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        // Cmd+, 로 열리는 기본 설정창.
        Settings {
            SettingsView(searchEnabled: Binding(
                get: { appDelegate.searchSettings.isEnabled },
                set: { appDelegate.searchSettings.isEnabled = $0 }
            ))
        }
    }
}
