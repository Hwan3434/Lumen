# 앱 구조

Lumen이 어떻게 짜여 있는지 적는다. 왜 그렇게 정했는지는 [decisions.md](decisions.md), 조심할 곳은 [pitfalls.md](pitfalls.md)에 있다. 경로는 모두 `Lumen/Lumen/` 기준이다.

## 의존 방향

`Features/`는 `Search/`, `Services/`, `Core/`, `DesignSystem/`, `Helpers/`를 쓸 수 있다. 반대로 `Features/` 밖의 폴더는 `Features/` 안의 타입 이름을 부르지 않는다. 예외는 조립하는 곳 두 군데뿐이다. `AppDelegate.swift`(기능 목록)와 `LumenApp.swift`(`SettingsView`).

`CLI/`는 명령줄 도구 쪽 코드다. `Core/Commands/`와 `Helpers/`의 상태 없는 타입, 소켓 경로를 받는 `LumenStorage.url(for:)`만 쓰고 앱 상태(UserDefaults, `AppDelegate`, `shared`)를 부르지 않는다(`RepoRulesTests`가 본다). 다른 폴더는 `CLI/`를 부르지 않는다. 예외는 시작점(`LumenApp.swift`의 `LumenEntry`)뿐이다.

검색 패널이 특정 기능을 알아야 할 것 같으면 프로토콜에 선택 멤버를 더한다. 클램쉘 모드의 끄기 시간 줄이 그 예다(`ToggleableFeature.detailAccessory`).

## 시작과 종료

실행 파일의 시작점은 `LumenApp.swift`의 `@main enum LumenEntry`다. 명령줄 도구(`lumen`)도 같은 실행 파일이라, `LumenCLI.handles`가 CLI로 판정하면 `LumenApp`도 `AppDelegate`도 만들지 않고 끝낸다(아래 [명령줄 도구](#명령줄-도구-lumen)). 그 줄이 `LumenApp.main()`보다 앞에 있는지는 `RepoRulesTests`가 본다.

`AppDelegate.applicationDidFinishLaunching` 순서:

1. 글꼴 등록(`LumenFont.register()`)과 테마 적용. 스냅샷 테스트도 쓰므로 테스트 가드보다 앞에 있다.
2. XCTest 아래면 여기서 멈춘다(`isRunningTests`). 아래 작업은 설치된 Lumen의 상태를 건드리기 때문이다.
3. 제거된 기능이 남긴 파일 정리(`LumenStorage.purgeRetiredFilesIfNeeded`).
4. 기능 배열을 순서대로 `FeatureRegistry.shared.register`. 등록하면서 각 기능의 `setup()`이 불린다. 배열 순서가 검색 기본 목록과 메뉴바 메뉴의 순서다.
5. 단축키 등록. 앱 전역 두 개(검색 ⌘Space, 포커스 복귀 ⌘⇧L)는 `Core/Hotkeys/HotkeyDefinitions.swift`, 나머지는 각 기능의 `hotkeys`. 설정의 UI 탭에서 앱 검색을 끄면 검색창을 닫고 ⌘Space만 해제한다. `search.panelEnabled`의 기본값은 켬이다. 등록에 실패한 조합은 토스트로 한 번 알린다.
6. 명령 소켓 듣기(`startCommandServer`). 다른 Lumen이 이미 듣고 있거나 열지 못하면 토스트로 한 번 알리고 다시 시도하지 않는다.
7. 환율 캐시 갱신, `AppStatusBar` 생성, 각 기능의 `attachStatusBar`.
8. 창 옵저버 두 개. 패널이 아닌 창(설정 창 등)이 키 창이 되면 떠 있는 패널을 모두 내린다. Sparkle 창(클래스 이름이 `SP`/`SU`로 시작), alert, popover, 패널의 자식 창은 예외다.

종료(`applicationWillTerminate`)는 명령 소켓 닫기(파일도 지운다), 단축키 해제, `FeatureRegistry.teardownAll()`, 메뉴바 정리 순서다. `teardown()`은 동기로 끝나야 한다. 프로세스가 곧 사라지므로 `Task`로 넘긴 일은 끝나지 않는다(노트 저장, 클램쉘 모드 끄기).

## 기능 (`BuiltInFeature`)

`Core/BuiltInFeature.swift`의 프로토콜 하나가 기능의 전부다.

- `name`, `featureDescription`, `searchKeywords`, `iconName`(Lucide 이름): 검색 목록과 메뉴바 메뉴에 쓰인다.
- `activate()`: 검색에서 고르거나 메뉴에서 눌렀을 때. 보통 패널 `toggle()`.
- `setup()`: 등록 때 한 번. 기능 고유의 시작 작업(클립보드 감시 시작, 손쉬운 사용 권한 요청, 클램쉘 복구)은 `AppDelegate`가 아니라 여기에 둔다.
- `hotkeys`: 등록 때 한 번 읽는다. `kVK_*`를 그 자리에 적는다.
- `attachStatusBar(_:)`: 메뉴바 아이콘이 필요하면 `StatusBarCoordinator.addItem`으로 받는다. `NSStatusBar.system`을 직접 만지지 않는다.
- `teardown()`: 종료 때.
- `commands`: `lumen` 명령의 처리 코드(`FeatureCommand`). 기본은 빈 배열이다. 노트, 일정, 클립보드 기능이 내놓는다.

창을 여는 대신 켜고 끄는 기능(카페인, 클램쉘 모드)은 `ToggleableFeature`다. `@Observable`이어야 검색 상세 칸의 스위치가 상태를 따라간다.

`isEnabled`가 false인 기능은 등록하지 않는다(검색, 메뉴바, 단축키, `setup()` 모두 빠진다). 지금은 클램쉘 모드만 덮개가 없는 Mac에서 false다.

## 패널 (`PanelWindowController`, `KeyablePanel`)

떠 있는 창은 모두 `Core/Window/PanelWindowController.swift`를 상속한 컨트롤러가 만든다.

- **처음 열 때 한 번 만들고 계속 살려 둔다**(`isReleasedWhenClosed = false`). 노트 뷰 모델만은 `lumen notes` 명령이 먼저 오면 그때 만든다(`NoteWindowController.notesViewModel`). 뷰 모델도 살아 있으므로, 열 때마다 초기화할 상태는 `configureBeforeShow`에서, 닫을 때 치울 것은 `willHide()`에서 다룬다.
- 훅 순서: 처음 열 때 `createPanel()`과 `didCreatePanel`이 한 번 불린다. 열 때마다 `configureBeforeShow`, 화면에 뜬 뒤 `didShow`가 불린다. 닫힐 때는 `willHide()`.
- `willHide()`는 `KeyablePanel.orderOut`에서 불린다. 컨트롤러의 `hide()`를 거치지 않고 닫히는 경로(설정 창이 떠서 내려가는 경우)도 있기 때문이다. 직접 부르지 않는다.
- 패널은 `.nonactivatingPanel`이다. 키 입력은 `KeyablePanel.onKeyEvent`(키 코드만)와 `onCommandKey`(⌘ 조합)가 첫 응답자보다 먼저 받는다. true를 돌려주면 그 키는 텍스트 칸에 가지 않는다. 창 끌기는 `WindowDragArea`나 `LumenPanelHeader`가 맡는다.
- 한 번에 하나만 뜬다(`isExclusive`). 노트만 false라서 다른 패널 옆에 같이 뜬다.
- 크기는 `Helpers/WindowMetrics.swift`의 `Constants.<이름>WindowSize`이고 밀도마다 다르다. 밀도가 바뀌면 `densityContentSize`를 준 패널만 `applyDensityToPanels()`가 다시 맞춘다. `makePanel`과 `centerUnderMouse`도 이 크기를 쓴다.
- 위치는 `centerUnderMouse`. 열 때마다 가운데로 오는 패널은 `configureBeforeShow`에서, 사용자가 옮긴 자리를 기억하는 패널(노트, 일정)은 `didCreatePanel`에서 부른다.
- 패널 뷰의 루트는 `.lumenPanel()`로 끝난다([DESIGN.md](../DESIGN.md)).

설정 창은 패널이 아니다. SwiftUI `Settings` 장면(`LumenApp.swift`)이고, 탭은 `Features/Settings/SettingsView.swift`의 `Tab`에 있다. 일정 플러그인 탭은 `SchedulePlugins.all`에서 자동으로 나온다.

## 메뉴바

- `Core/AppStatusBar.swift`: Lumen 아이콘과 메뉴(기능 목록, 로그인 시 시작, 업데이트 확인, 종료). 로그인 항목 체크는 열 때마다 `SMAppService.mainApp.status`를 읽는다.
- `Core/StatusBarCoordinator.swift`: 기능이 요청한 추가 아이콘(카페인, 클램쉘 모드, 일정 라벨)을 만들고 종료 때 지운다. 아이콘은 밀도와 상관없이 16pt다.

## 저장

모든 파일은 `~/Library/Application Support/Lumen/` 아래에 있고, 경로는 `Core/LumenStorage.swift`만 만든다.

| 무엇 | 어디 |
|---|---|
| JSON 파일 | `LumenStorage.Slot`의 이름. 읽기·쓰기는 `LumenStorage.read`/`write`(쓰기는 atomic). 슬롯 폴더 안의 파일은 URL을 받는 판을 쓴다 |
| 노트 | `notes/<id>.md`와 `notes/.order.json`. 입출력은 `Features/Note/NoteStore.swift`의 직렬 큐 하나로만 한다 |
| 클립보드 | `clipboard_history.json`(0600)과 `images/`의 PNG. 항목은 이미지 경로만 갖는다 |
| 자격증명 | `secrets.dat`. `Core/SecretStore.swift`만 읽고 쓴다. 일정 플러그인은 `PluginSecrets`를 거친다 |
| 명령 소켓 | `lumen.sock`(0600). 켤 때 만들고 정상 종료 때 지운다. 강제로 끝나 남은 파일은 다음 시작 때 붙어 보고 치운다 |
| 진단 로그 | `~/Library/Logs/Lumen/memory_trace.log`(`MemoryTrace`, 리소스 모니터에서 켬) |
| 설정 값 | `UserDefaults` |

새로 만드는 UserDefaults 키는 `"<기능>.<이름>"`(lower camel case)로 짓고, 값을 가진 타입 안에 `private static let …Key`로 둔다. 키를 모아 둔 파일은 없다. 지금 있는 키 중 이 규칙과 다른 것(`Lumen.appUsageCounts`, `memory_trace_enabled`, `didPurgeRetiredFilesV1`)은 이름을 바꾸지 않는다.

기능을 없애서 남는 파일은 `LumenStorage.retiredFiles`에 이름을 적어 지운다. 폴더를 훑어 모르는 파일을 지우는 방식은 쓰지 않는다. 다음에 새로 생긴 파일까지 지울 수 있다.

## 명령줄 도구 (`lumen`)

터미널과 AI 에이전트가 노트와 일정을 읽고 쓰고 클립보드 기록을 찾는 명령이다. 앱 실행 파일이 CLI를 겸하고, 모든 명령을 실행 중인 Lumen에 유닉스 소켓으로 넘긴다. 왜 이렇게 정했는지는 [decisions.md](decisions.md#명령줄-도구-lumen-2026-12-07).

- **시작점 가르기**(`CLI/LumenCLI.handles`): `lumen` 링크로 불리면 늘 CLI다. 앱 실행 파일 이름으로 불리면 첫 인자가 있고 `-`로 시작하지 않을 때 CLI다. macOS와 Xcode가 붙이는 인자(`-NSDocumentRevisionsDebugMode` 등)는 `-`로 시작하고 Finder, 로그인 항목, Sparkle은 인자 없이 띄우므로 앱으로 간다. 모르는 낱말도 CLI가 받아 쓰는 법 오류(2)로 끝낸다. 앱으로 보내면 터미널에서 두 번째 Lumen이 뜬다.
- **CLI 쪽**(`CLI/`): 인자를 풀고(`CLIArguments`), 요청을 소켓으로 보내고, 답을 찍는다. 저장 파일도 UserDefaults도 건드리지 않는다. 소켓 경로를 받을 때 `LumenStorage`가 데이터 폴더가 없으면 만드는 것뿐이다. `help`와 `version`만 앱에 묻지 않고 답한다. 종료 코드는 성공 0, 실행 오류 1, 쓰는 법 오류 2, Lumen 꺼짐 3이다. 결과는 표준 출력, 오류와 안내는 표준 오류이고 `--json`이면 표준 출력에 JSON 하나만 나온다.
- **명령 목록**(`Core/Commands/CommandCatalog`): 이름, 인자, 도움말만 있다. 순서가 `lumen help`의 순서다. 앱이 꺼져 있어도 CLI가 인자를 풀고 도움말을 보여야 해서 처리 코드와 떼어 두었다.
- **요청과 답**(`CommandRequest`, `CommandResponse`): 각각 JSON 한 줄이고 요청 하나에 답 하나다. 요청은 1MB까지다. 키 이름은 MCP 같은 다른 입구도 기댈 모양이라 저장 형식처럼 다룬다.
- **앱 쪽**(`Core/Commands/CommandSocketServer`): `LumenStorage`가 준 경로에서 듣는다. 받기와 읽기는 소켓 큐(`nonisolated`)에서 하고, 붙은 쪽의 사용자 id를 `getpeereid`로 한 번 더 본다. 명령 실행은 `FeatureRegistry.run`이 메인 액터에서 이름으로 기능의 `commands`와 `appCommands`를 찾아 부른다. `appCommands`는 어느 기능에도 속하지 않는 명령이고, 지금은 `AppDelegate`가 넣는 `lumen update`(`Core/UpdateCommands`)뿐이다. 소켓 큐는 메인을 기다리지 않는다.
- **소켓을 빼앗지 않는다**: 시작할 때 소켓 파일이 있으면 지우기 전에 붙어 본다. 붙으면 다른 Lumen이 듣는 것이라 파일을 건드리지 않고 포기한다. 붙지 못할 때만 비정상 종료가 남긴 파일로 보고 지운다.
- **명령이 데이터를 만지는 길**: 화면과 같은 메모리를 쓴다. 노트는 `NotesViewModel`(패널과 같은 인스턴스, 같은 `NoteStore` 큐), 일정 읽기는 `ScheduleStore.shared`(답하기 전에 `refreshStale()`을 기다림), 내 일정 더하기는 `LocalPlugin.shared.add`, 클립보드는 `ClipboardStore.shared.history`를 읽기만 한다.
- **설정**(설정 › 명령줄 탭): 클립보드 검색 스위치(`CommandSettings`, 키 `cli.clipboardSearch`, 기본 꺼짐)와 설치 버튼(`CommandLineLink`). 버튼은 `~/.local/bin/lumen`을 앱 실행 파일로 가리키는 심볼릭 링크를 만들고, 탭을 열 때마다 링크가 이 앱을 가리키는지 본다.

## 단축키

`Core/HotkeyRegistry.swift`가 Carbon `RegisterEventHotKey`로 등록한다. 입력 모니터링 권한이 필요 없다. 다른 앱이 이미 잡은 조합은 등록이 실패하고 `failedRegistrations`에 남는다. 사람이 읽는 라벨("⌘⇧V")은 `HotkeyRegistry.describe`가 만든다.

패널 안 단축키(노트의 ⌘N, 일정의 ⌘1 등)는 전역 단축키가 아니다. 각 윈도우 컨트롤러의 `onKeyEvent`/`onCommandKey`가 처리한다.

## 토스트

`LumenToast.show(text:)`는 마우스가 있는 화면 아래쪽에 잠깐 뜨는 알림이다. 눈에 보이는 결과가 없는 동작(색 복사, 번역 결과 복사, 백그라운드 켜기·끄기, 실패 안내)에 쓴다. macOS 알림 센터는 쓰지 않는다.

## 일정 대시보드

`Features/Schedule/`은 기능 하나지만 안에 플러그인 구조가 있다.

- `Core/SchedulePlugin.swift`: 일정 출처 프로토콜. 캘린더(EventKit), Jira, 내 일정 셋이 `Plugins/` 아래에 있다.
- `Core/SchedulePlugins.swift`: 등록 목록. 순서가 칩 순서이자 색 순서다.
- `Core/ScheduleStore.swift`: 플러그인 결과를 합치고, 묶음 색, 갱신(같은 플러그인의 중복 조회를 막음), 디스크 캐시(`ScheduleCache`), 시계(`now`, `today`)를 맡는다. 자는 동안 날짜가 바뀌어도 깨어날 때 시계가 맞춰진다.
- 화면: 왼쪽 목록(`Agenda/`), 오른쪽 월간·주간(`Calendar/`), 메뉴바 라벨과 오늘 일정 팝오버(`MenuBar/`).

새 출처를 붙이는 법과 지켜야 할 약속(잘린 결과를 성공으로 돌려주지 않기, 항목 id, `end`의 뜻)은 [schedule-plugins.md](schedule-plugins.md)에 있다.

## 클램쉘 모드

`Features/Power/`에 카페인과 함께 있다. 코드 이름은 LidAwake다. 설치(sudoers 규칙), 소유 표시, 크래시 뒤 복구, 자동 끄기의 이유는 `SleepPolicyService.swift`와 `LidAwakeFeature.swift` 맨 위 주석에 있다. 바꾸기 전에 그 주석과 [pitfalls.md](pitfalls.md)의 클램쉘 항목을 읽는다.

덮개가 없는 Mac(`IOPMrootDomain`에 `AppleClamshellState`가 없음)에서는 등록하지 않고(`isEnabled`) 설정의 전원 탭도 뺀다. 예외로 Lumen이 켜 둔 표시가 남아 있으면 복구하도록 등록하고, sudoers 규칙 파일이 남아 있으면 지울 수 있게 전원 탭을 보인다.
