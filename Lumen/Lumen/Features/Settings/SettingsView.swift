import SwiftUI

private typealias P = LumenTokens.Palette

/// Cmd+, 로 열리는 macOS 기본 설정창의 루트 뷰.
/// 사이드바는 "일반"(UI, 숨긴 앱, 전원)과 "일정"(대시보드, 플러그인별 탭)으로 나뉜다.
/// 플러그인 탭은 `SchedulePlugins.all` 중 `hasSettingsTab`인 것만 등록 순서대로 나온다.
struct SettingsView: View {
    @Binding var searchEnabled: Bool

    enum Tab: Hashable {
        case ui, hiddenApps, power, commandLine
        case dashboard
        case plugin(SchedulePluginID)

        var label: String {
            switch self {
            case .ui:         return "UI"
            case .hiddenApps: return "숨긴 앱"
            case .power:      return "전원"
            case .commandLine: return "명령줄"
            case .dashboard:  return "대시보드"
            case .plugin(let id): return SchedulePlugins.plugin(id)?.displayName ?? id.rawValue
            }
        }

        var icon: String {
            switch self {
            case .ui:         return "palette"
            case .hiddenApps: return "eye-off"
            case .power:      return "flame"
            case .commandLine: return "link"
            case .dashboard:  return "layout-grid"
            case .plugin(let id): return SchedulePlugins.plugin(id)?.iconName ?? "circle-help"
            }
        }
    }

    /// 전원 탭은 클램쉘 모드 전용이라 덮개가 없는 Mac에서는 뺀다.
    /// 다만 예전에 설치한 sudoers 규칙이 남아 있으면 지울 수 있도록 보인다.
    static var generalTabs: [Tab] {
        generalTabs(showsPower: SleepPolicyService.hasLid()
            || FileManager.default.fileExists(atPath: SleepPolicyService.sudoersPath))
    }

    static func generalTabs(showsPower: Bool) -> [Tab] {
        showsPower ? [.ui, .hiddenApps, .power, .commandLine] : [.ui, .hiddenApps, .commandLine]
    }
    static var scheduleTabs: [Tab] {
        [.dashboard] + SchedulePlugins.all.filter(\.hasSettingsTab).map { .plugin($0.id) }
    }

    @State private var selection: Tab = .dashboard
    // 저장 버튼이 있는 탭만 ActionBar(저장 / 초기화 / 저장됨)에 자기 액션을 주입한다.
    @State private var actionVM = SettingsActionViewModel()

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            LumenHairline(.vertical)
            contentArea
        }
        .frame(width: Constants.settingsWindowSize.width, height: Constants.settingsWindowSize.height)
        // 창 배경 자체를 글래스로 — 떠 있는 패널과 같은 투명도를 쓴다.
        .containerBackground(for: .window) { LumenGlassFill() }
        // 기본 설정창은 Esc로 닫히지 않는다. 다른 Lumen 패널처럼 Esc로 닫히게 보이지 않는 버튼에 단축키를 건다.
        .background {
            Button("") { NSApp.keyWindow?.close() }
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            sidebarSection(title: "일반", tabs: Self.generalTabs)
            sidebarSection(title: "일정", tabs: Self.scheduleTabs)
                .padding(.top, LumenTokens.Space.s4)
            Spacer()
        }
        .frame(width: LumenTokens.Space.size(220))
        .background(P.panelSurface)
    }

    private func sidebarSection(title: String, tabs: [Tab]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            LumenSectionLabel(text: title)
                .padding(.horizontal, LumenTokens.Space.s5)
                .padding(.top, LumenTokens.Space.pad)
                .padding(.bottom, LumenTokens.Space.inline)

            ForEach(tabs, id: \.self) { tab in
                SidebarRow(tab: tab, isSelected: tab == selection) {
                    // 다른 탭으로 옮길 때 ActionBar를 숨긴다. 저장 버튼이 필요한 탭은 나타날 때 다시 켠다.
                    // 새 탭의 onAppear보다 먼저 돌아야 해서 onChange가 아니라 여기서 한다.
                    if tab != selection { actionVM.hideActionBar() }
                    selection = tab
                }
                .padding(.horizontal, LumenTokens.Space.inline)
            }
        }
    }

    // MARK: - Content area

    private var contentArea: some View {
        VStack(spacing: 0) {
            tabContent
            ActionBar(viewModel: actionVM)
        }
    }

    @ViewBuilder
    private var tabContent: some View {
        switch selection {
        case .ui:         UISettingsTab(searchEnabled: $searchEnabled)
        case .hiddenApps: HiddenAppsSettingsTab()
        case .power:      PowerSettingsTab()
        case .commandLine: CommandLineSettingsTab()
        case .dashboard:  DashboardSettingsTab()
        case .plugin(let id):
            if let plugin = SchedulePlugins.plugin(id) {
                plugin.makeSettingsTab(action: actionVM)
                    .id(id)
            }
        }
    }
}

// MARK: - Action bar VM

@Observable
final class SettingsActionViewModel {
    /// 현재 탭이 ActionBar(저장됨/초기화) 액션을 처리할 수 있도록 위임받는 핸들러.
    var save: () -> Void = {}
    var reset: () -> Void = {}
    var dirty: Bool = false
    var saved: Bool = false
    /// 저장을 눌렀는데 쓰지 못했다 — "저장했어요" 자리에 대신 띄운다.
    var failed: Bool = false
    /// 토글 같이 명시적 저장이 없는 탭은 ActionBar 자체를 숨긴다. 기본은 숨김이고, 저장 버튼이 필요한 탭이 나타날 때 끈다.
    var hidden: Bool = true

    /// 탭을 옮길 때 부른다.
    func hideActionBar() {
        hidden = true
        dirty = false
        saved = false
        failed = false
    }
}

// MARK: - Sidebar row

private struct SidebarRow: View {
    let tab: SettingsView.Tab
    let isSelected: Bool
    var onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: LumenTokens.Space.s3) {
                LumenIcon(tab.icon)
                    .foregroundStyle(isSelected ? P.brand : P.inkMuted)
                Text(tab.label)
                    .lumenRowTitle(selected: isSelected)
                Spacer()
            }
            .padding(.vertical, LumenTokens.Space.s3)
            .padding(.horizontal, LumenTokens.Space.s4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(LumenListRowStyle(isSelected: isSelected))
    }
}

// MARK: - Action bar

private struct ActionBar: View {
    let viewModel: SettingsActionViewModel

    var body: some View {
        if viewModel.hidden {
            EmptyView()
        } else {
            VStack(spacing: 0) {
                LumenHairline()
                HStack(spacing: LumenTokens.Space.inline) {
                    Button(action: viewModel.reset) {
                        Label { Text("초기화") } icon: { LumenIcon("rotate-ccw") }
                    }
                    .buttonStyle(LumenButtonStyle(variant: .secondary))
                    Spacer()
                    if viewModel.saved {
                        HStack(spacing: LumenTokens.Space.s1) {
                            LumenIcon("circle-check", size: .small)
                                .foregroundStyle(P.success)
                            Text("저장했어요")
                                .lumenText(.label, weight: .regular)
                                .foregroundStyle(P.inkMuted)
                        }
                        .transition(.opacity)
                    }
                    if viewModel.failed {
                        HStack(spacing: LumenTokens.Space.s1) {
                            LumenIcon("triangle-alert", size: .small)
                                .foregroundStyle(P.danger)
                            Text("저장하지 못했어요")
                                .lumenText(.label, weight: .regular)
                                .foregroundStyle(P.danger)
                        }
                        .transition(.opacity)
                    }
                    Button("저장", action: viewModel.save)
                        .buttonStyle(LumenButtonStyle(variant: .primary))
                        .keyboardShortcut(.defaultAction)
                }
                .padding(.horizontal, LumenTokens.Space.pad)
                .padding(.vertical, LumenTokens.Space.s4)
            }
            .background(P.panelSurface)
        }
    }
}
