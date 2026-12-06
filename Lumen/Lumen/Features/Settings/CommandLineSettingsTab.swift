import SwiftUI

/// Settings → "명령줄" 탭. 터미널과 AI 에이전트가 쓰는 `lumen` 명령 중 클립보드 검색을 켜고 끈다. 켜는 즉시 반영된다.
struct CommandLineSettingsTab: View {
    let action: SettingsActionViewModel

    @State private var allowsClipboardSearch = CommandSettings.allowsClipboardSearch()

    var body: some View {
        SettingsTabContent {
            SettingsSection(title: "클립보드 검색") {
                SwitchRow(
                    on: $allowsClipboardSearch,
                    title: "lumen clipboard search 허용",
                    description: "터미널과 AI 에이전트가 클립보드 기록에서 글과 파일 항목을 찾을 수 있어요"
                )
                LumenHint("""
                클립보드 기록에는 지나간 모든 복사가 남아요. 켜면 에이전트가 찾은 내용이 그 에이전트의 서버로 넘어가요. \
                예전에 복사한 비밀번호가 기록에 남아 있을 수 있어요. 걱정되면 클립보드 패널의 「모두 삭제」로 기록을 먼저 비워 주세요. \
                노트와 일정 명령은 이 스위치와 상관없이 늘 써요.
                """)
            }
        }
        .onAppear { action.hideActionBar() }
        .onChange(of: allowsClipboardSearch) { _, newValue in CommandSettings.setAllowsClipboardSearch(newValue) }
    }
}
