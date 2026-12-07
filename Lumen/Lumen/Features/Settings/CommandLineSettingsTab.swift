import SwiftUI

/// Settings → "명령줄" 탭. 터미널과 AI 에이전트가 쓰는 `lumen` 명령을 PATH에 놓고, 클립보드 검색을 켜고 끈다.
/// 버튼과 스위치가 곧 실행이라 저장 버튼 줄은 숨긴다.
struct CommandLineSettingsTab: View {
    let action: SettingsActionViewModel
    /// 링크 자리와 링크가 가리킬 실행 파일. 스냅샷 테스트는 임시 폴더를 넣는다.
    var link = CommandLineLink.defaultURL
    var target = Bundle.main.executableURL!

    @State private var linkState = CommandLineLink.State.missing
    @State private var allowsClipboardSearch = CommandSettings.allowsClipboardSearch()

    var body: some View {
        SettingsTabContent {
            SettingsSection(title: "명령줄 도구") {
                LumenSettingRow(title: "lumen 명령", description: linkDescription) {
                    linkButtons
                }
                .padding(LumenTokens.Space.pad)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lumenCard()

                LumenHint("""
                \(displayPath(link))에 앱을 가리키는 링크를 만들어요. 관리자 암호는 묻지 않아요. \
                터미널에서 lumen을 찾지 못하면 셸 설정 파일(~/.zshrc)에 export PATH="$HOME/.local/bin:$PATH"를 더해 주세요. \
                앱을 다른 폴더로 옮기면 링크가 끊기니 여기서 다시 만들어 주세요.
                """)
            }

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
        .onAppear {
            action.hideActionBar()
            // 탭을 열 때마다 본다. 앱을 옮겼거나 밖에서 링크를 지웠을 수 있다.
            refreshLink()
        }
        .onChange(of: allowsClipboardSearch) { _, newValue in CommandSettings.setAllowsClipboardSearch(newValue) }
    }

    private var linkDescription: String {
        switch linkState {
        case .missing: "설치하지 않았어요"
        case .installed: "설치됨: \(displayPath(link))"
        // 상대 경로 링크는 링크가 있는 폴더 기준으로 풀어 보인다(판정과 같은 기준).
        case .stale(let other): "다른 곳을 가리켜요: \(displayPath(URL(fileURLWithPath: other, relativeTo: link.deletingLastPathComponent()).standardizedFileURL))"
        case .occupied: "\(displayPath(link))에 링크가 아닌 파일이 있어 건드리지 않아요"
        }
    }

    @ViewBuilder
    private var linkButtons: some View {
        switch linkState {
        case .missing:
            Button("설치") { change { try CommandLineLink.install(link, target: target) } }
                .buttonStyle(LumenButtonStyle(variant: .primary))
        case .installed:
            removeButton
        case .stale:
            HStack(spacing: LumenTokens.Space.inline) {
                Button("다시 만들기") { change { try CommandLineLink.install(link, target: target) } }
                    .buttonStyle(LumenButtonStyle(variant: .primary))
                removeButton
            }
        case .occupied:
            EmptyView()
        }
    }

    private var removeButton: some View {
        Button {
            change { try CommandLineLink.remove(link) }
        } label: {
            Label { Text("지우기") } icon: { LumenIcon("trash-2") }
        }
        .buttonStyle(LumenButtonStyle(variant: .danger))
    }

    private func change(_ body: () throws -> Void) {
        do {
            try body()
        } catch let failure as CommandLineLink.Failure {
            LumenToast.show(text: failure.message, duration: 5)
        } catch {
            LumenToast.show(text: "링크를 바꾸지 못했어요: \(error.localizedDescription)", duration: 5)
        }
        refreshLink()
    }

    private func refreshLink() {
        linkState = CommandLineLink.state(of: link, target: target)
    }

    private func displayPath(_ url: URL) -> String {
        (url.path as NSString).abbreviatingWithTildeInPath
    }
}
