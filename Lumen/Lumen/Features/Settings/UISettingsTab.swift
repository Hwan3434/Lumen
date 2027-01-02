import SwiftUI

/// Settings → "UI" 탭. 화면 밀도, 배경 글래스 투명도, 테마를 고른다. 모두 고르는 즉시 반영된다.
struct UISettingsTab: View {
    @Binding var searchEnabled: Bool
    @State private var density = LumenDensity.saved
    @State private var glassTransparency = LumenGlass.saved
    @State private var appearance = LumenAppearance.saved

    var body: some View {
        SettingsTabContent {
            SettingsSection(title: "앱 검색") {
                SwitchRow(on: $searchEnabled, title: "⌘Space로 앱 검색 열기",
                          description: "끄면 Lumen이 ⌘Space를 사용하지 않아요.")
                if !searchEnabled {
                    LumenHint("Spotlight가 꺼져 있다면 시스템 설정의 키보드 단축키에서 Spotlight 검색을 켜세요.")
                }
            }

            SettingsSection(title: "화면 밀도") {
                LumenRadioGroup(
                    options: LumenDensity.allCases.map { .init(value: $0, label: $0.label, detail: $0.detail) },
                    selection: $density
                )
            }

            SettingsSection(title: "배경 글래스") {
                HStack(spacing: LumenTokens.Space.s4) {
                    Slider(value: $glassTransparency, in: 0...LumenGlass.maxTransparency) {
                        Text("투명도")
                    } minimumValueLabel: {
                        Text("불투명").lumenText(.caption).foregroundStyle(LumenTokens.Palette.inkFaint)
                    } maximumValueLabel: {
                        Text("\(Int(LumenGlass.maxTransparency * 100))%").lumenText(.caption).foregroundStyle(LumenTokens.Palette.inkFaint)
                    }
                    .labelsHidden()
                    .tint(LumenTokens.Palette.brand)
                    Text(glassTransparency == 0 ? "끔" : "\(Int((glassTransparency * 100).rounded()))%")
                        .lumenText(.label)
                        .monospacedDigit()
                        .foregroundStyle(LumenTokens.Palette.ink)
                        .frame(minWidth: LumenTokens.Space.size(48), alignment: .trailing)
                }
                LumenHint("검색, 번역, 메모 같은 떠 있는 창의 배경이 뒤 화면을 얼마나 비칠지 정해요. 0%면 글래스를 꺼요.")
            }

            SettingsSection(title: "테마") {
                LumenRadioGroup(
                    options: LumenAppearance.allCases.map { .init(value: $0, label: $0.label) },
                    selection: $appearance
                )
            }
        }
        .onChange(of: density) { _, newValue in
            LumenDensity.saved = newValue
            PanelWindowController.applyDensityToPanels()
        }
        .onChange(of: glassTransparency) { _, newValue in LumenGlass.saved = newValue }
        .onChange(of: appearance) { _, newValue in LumenAppearance.saved = newValue }
    }
}
