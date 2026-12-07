import AppKit
import Sparkle

/// `lumen update`의 처리 코드. 어느 기능에도 속하지 않아 `AppDelegate`가 `FeatureRegistry.appCommands`에 넣는다.
///
/// - `lumen update`: 메뉴의 「업데이트 확인…」과 같다. Sparkle 창을 띄우고 바로 답한다. 설치는 사용자가 그 창에서 한다.
///   창 없이 설치까지 하지 않는 이유: 설치하면 앱이 꺼졌다 켜져 소켓이 끊기므로 결과를 돌려줄 수 없다.
/// - `lumen update --check`: 창 없이 새 버전이 있는지만 본다(`checkForUpdateInformation`). 설치하지 않는다.
final class UpdateCommands: NSObject, SPUUpdaterDelegate {
    enum Outcome: Equatable {
        case available(String)
        case upToDate
    }

    /// Sparkle은 업데이터를 만들 때 대리자를 받으므로 업데이터보다 먼저 만든다. `attach`로 업데이터를 나중에 받는다.
    private weak var updater: SPUUpdater?
    /// `--check` 하나가 기다리는 중이다. Sparkle은 한 번에 한 확인만 하므로 하나면 된다.
    private var pending: CheckedContinuation<Outcome, Error>?
    private var found: String?

    func attach(_ updater: SPUUpdater) {
        self.updater = updater
    }

    var commands: [FeatureCommand] {
        [FeatureCommand(spec: CommandCatalog.update) { [weak self] arguments in
            guard let self, let updater else { throw CommandFailure(message: "업데이터가 준비되지 않았어요") }
            let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
            if arguments["check"] == "true" {
                return Self.checkOutput(try await probe(updater), current: current)
            }
            guard updater.canCheckForUpdates else {
                throw CommandFailure(message: "업데이트를 받고 있어요. 잠시 뒤 다시 해 주세요")
            }
            // 메뉴바 앱이라 먼저 앞으로 오지 않으면 Sparkle 창이 다른 앱 뒤에 깔린다(AppStatusBar와 같다).
            NSApp.activate(ignoringOtherApps: true)
            updater.checkForUpdates()
            return CommandOutput(text: "업데이트 확인 창을 띄웠어요(지금 \(current)). 새 버전이 있으면 그 창에서 설치해요\n",
                                 result: .object(["current": .string(current), "started": .bool(true)]))
        }]
    }

    private func probe(_ updater: SPUUpdater) async throws -> Outcome {
        guard pending == nil, !updater.sessionInProgress else {
            throw CommandFailure(message: "이미 업데이트를 확인하고 있어요. 잠시 뒤 다시 해 주세요")
        }
        return try await withCheckedThrowingContinuation { continuation in
            pending = continuation
            found = nil
            updater.checkForUpdateInformation()
        }
    }

    // MARK: - SPUUpdaterDelegate

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        // 자동 확인이 찾은 것은 받지 않는다. 기다리는 `--check`가 있을 때만 적는다.
        guard pending != nil else { return }
        found = item.displayVersionString
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        guard updateCheck == .updateInformation, let continuation = pending else { return }
        pending = nil
        continuation.resume(with: Result { try Self.outcome(found: found, error: error) })
    }

    // MARK: - 판정과 출력

    /// 확인이 끝났을 때의 결과. 새 버전이 없으면 Sparkle은 `SUNoUpdateError`로 알린다.
    static func outcome(found: String?, error: Error?) throws -> Outcome {
        if let found { return .available(found) }
        guard let error else { return .upToDate }
        let nsError = error as NSError
        if nsError.domain == SUSparkleErrorDomain, nsError.code == Int(SUError.noUpdateError.rawValue) { return .upToDate }
        throw CommandFailure(message: "업데이트를 확인하지 못했어요: \(nsError.localizedDescription)")
    }

    static func checkOutput(_ outcome: Outcome, current: String) -> CommandOutput {
        switch outcome {
        case .available(let latest):
            return CommandOutput(
                text: "새 버전이 있어요: \(latest)(지금 \(current)). lumen update로 설치할 수 있어요\n",
                result: .object(["current": .string(current), "latest": .string(latest), "available": .bool(true)])
            )
        case .upToDate:
            return CommandOutput(
                text: "최신 버전이에요(\(current))\n",
                result: .object(["current": .string(current), "latest": .string(current), "available": .bool(false)])
            )
        }
    }
}
