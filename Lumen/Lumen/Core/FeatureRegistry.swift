import Foundation

final class FeatureRegistry {
    static let shared = FeatureRegistry()
    private var features: [BuiltInFeature] = []

    func register(_ feature: BuiltInFeature) {
        // 비활성 feature는 append·setup을 모두 스킵한다.
        // → 검색 목록·핫키 등록·리소스 할당이 일체 발생하지 않아 완전히 격리된다.
        guard feature.isEnabled else { return }
        features.append(feature)
        feature.setup()
    }

    // register() 단계에서 isEnabled 기준으로 이미 걸러지므로 여기선 재필터 불필요.
    var enabledFeatures: [BuiltInFeature] { features }

    func search(query: String) -> [BuiltInFeature] {
        guard !query.isEmpty else { return enabledFeatures }
        let q = query.lowercased()
        return enabledFeatures.filter { feature in
            feature.name.lowercased().contains(q) ||
            feature.searchKeywords.contains(where: { $0.lowercased().contains(q) })
        }
    }

    /// 어느 기능에도 속하지 않는 명령(`lumen update`). `AppDelegate`가 넣는다.
    var appCommands: [FeatureCommand] = []

    /// 소켓으로 들어온 요청을 이름이 같은 명령에 넘긴다.
    func run(_ request: CommandRequest) async -> CommandResponse {
        let command = (enabledFeatures.flatMap(\.commands) + appCommands).first { $0.spec.name == request.command }
        guard let command else {
            // CLI는 디스크의 새 실행 파일이고 앱은 업데이트 전부터 떠 있던 것일 수 있다.
            return .failure("켜져 있는 Lumen이 \(request.command) 명령을 몰라요. Lumen을 업데이트했다면 다시 켜 주세요")
        }
        do {
            return .success(try await command.run(request.arguments))
        } catch let failure as CommandFailure {
            return .failure(failure.message)
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    func teardownAll() {
        features.forEach { $0.teardown() }
    }
}
