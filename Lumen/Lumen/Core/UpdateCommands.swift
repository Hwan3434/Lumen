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
        /// 새 버전이 있지만 이 Mac에는 설치할 수 없다(macOS 버전, Intel Mac).
        case unsupported(latest: String?, reason: String)
        case upToDate
    }

    /// appcast에서 가장 최근 항목. 새 버전이 없다고 답할 때 Sparkle이 오류에 실어 준다.
    struct LatestItem: Equatable {
        let version: String
        /// 지금 앱보다 새 빌드인지.
        let isNewer: Bool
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
            // 확인 창이 떠 있는 동안에는 세션 중이어도 canCheckForUpdates가 참이라 그 창을 앞으로 가져온다.
            guard updater.canCheckForUpdates else { throw busyOrStopped(updater) }
            // 메뉴바 앱이라 먼저 앞으로 오지 않으면 Sparkle 창이 다른 앱 뒤에 깔린다(AppStatusBar와 같다).
            NSApp.activate(ignoringOtherApps: true)
            updater.checkForUpdates()
            return CommandOutput(text: "업데이트 확인 창을 띄웠어요(지금 \(current)). 새 버전이 있으면 그 창에서 설치해요\n",
                                 result: .object(["current": .string(current), "started": .bool(true)]))
        }]
    }

    private func probe(_ updater: SPUUpdater) async throws -> Outcome {
        // 시작하지 않은 업데이터는 확인을 불러도 대리자를 부르지 않을 수 있어, 기다리기 전에 걸러 낸다.
        guard pending == nil, !updater.sessionInProgress, updater.canCheckForUpdates else { throw busyOrStopped(updater) }
        return try await withCheckedThrowingContinuation { continuation in
            pending = continuation
            found = nil
            updater.checkForUpdateInformation()
        }
    }

    /// 확인을 시작할 수 없는 이유. 기다리면 풀리는 것(다른 확인, 내려받기)과 다시 켜야 풀리는 것(업데이터가 시작되지 않음)을 가른다.
    private func busyOrStopped(_ updater: SPUUpdater) -> CommandFailure {
        if pending != nil || updater.sessionInProgress {
            return CommandFailure(message: "이미 업데이트를 확인하거나 받고 있어요. 잠시 뒤 다시 해 주세요")
        }
        return CommandFailure(message: "업데이터가 켜지지 않았어요. Lumen을 다시 켜 주세요")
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
        let latest = ((error as NSError?)?.userInfo[SPULatestAppcastItemFoundKey] as? SUAppcastItem).map { item in
            let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
            return LatestItem(version: item.displayVersionString,
                              isNewer: SUStandardVersionComparator.default.compareVersion(item.versionString, toVersion: build) == .orderedDescending)
        }
        continuation.resume(with: Result { try Self.outcome(found: found, error: error, latest: latest) })
    }

    // MARK: - 판정과 출력

    /// 확인이 끝났을 때의 결과. 새 버전이 없으면 Sparkle은 `SUNoUpdateError`로 알리고, 이유와 최근 항목을 `userInfo`에 싣는다.
    /// 이 확인은 사용자가 「이 버전 건너뛰기」로 넘긴 버전을 찾지 않는다(SPUUpdater.h). 그래서 최근 항목이 지금보다 새것이면
    /// 「새 버전 없음」을 믿지 않고 있다고 답한다. `lumen update`는 건너뛴 버전도 보여 준다.
    static func outcome(found: String?, error: Error?, latest: LatestItem?) throws -> Outcome {
        if let found { return .available(found) }
        guard let error else { return .upToDate }
        let nsError = error as NSError
        guard nsError.domain == SUSparkleErrorDomain, nsError.code == Int(SUError.noUpdateError.rawValue) else {
            throw CommandFailure(message: "업데이트를 확인하지 못했어요: \(nsError.localizedDescription)")
        }
        let reason = (nsError.userInfo[SPUNoUpdateFoundReasonKey] as? NSNumber).flatMap { SPUNoUpdateFoundReason(rawValue: $0.int32Value) }
        switch reason {
        case .systemIsTooOld:
            return .unsupported(latest: latest?.version, reason: "macOS가 너무 오래됐어요")
        case .systemIsTooNew:
            return .unsupported(latest: latest?.version, reason: "macOS가 너무 새것이에요")
        case .hardwareDoesNotSupportARM64:
            return .unsupported(latest: latest?.version, reason: "Intel Mac은 지원하지 않아요")
        default:
            if let latest, latest.isNewer { return .available(latest.version) }
            return .upToDate
        }
    }

    static func checkOutput(_ outcome: Outcome, current: String) -> CommandOutput {
        switch outcome {
        case .available(let latest):
            return CommandOutput(
                text: "새 버전이 있어요: \(latest)(지금 \(current)). lumen update로 설치할 수 있어요\n",
                result: .object(["current": .string(current), "latest": .string(latest), "available": .bool(true)])
            )
        case .unsupported(let latest, let reason):
            return CommandOutput(
                text: "새 버전\(latest.map { "(\($0))" } ?? "")은 이 Mac에 설치할 수 없어요: \(reason)(지금 \(current))\n",
                result: .object(["current": .string(current), "latest": latest.map(JSONValue.string) ?? .null,
                                 "available": .bool(false), "reason": .string(reason)])
            )
        case .upToDate:
            return CommandOutput(
                text: "최신 버전이에요(\(current))\n",
                result: .object(["current": .string(current), "latest": .string(current), "available": .bool(false)])
            )
        }
    }
}
