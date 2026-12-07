import Foundation

/// PATH에 `lumen`을 놓는 심볼릭 링크(`~/.local/bin/lumen` → 앱 실행 파일). 설정 › 명령줄 탭의 설치 버튼이 쓴다.
///
/// `~/.local/bin`은 관리자 암호 없이 쓸 수 있다. 링크는 앱이 있는 자리를 가리키므로 Sparkle이 그 자리에서 앱을 바꿔도
/// 유효하고, 앱을 다른 폴더로 옮기면 끊긴다(그때 탭이 다시 만들기를 권한다).
enum CommandLineLink {
    enum State: Equatable {
        /// 그 자리에 아무것도 없다.
        case missing
        /// 이 앱의 실행 파일을 가리키는 링크다.
        case installed
        /// 다른 곳을 가리키는 링크다(앱을 옮겼거나 다른 Lumen의 링크). 값은 링크가 가리키는 경로.
        case stale(String)
        /// 링크가 아닌 파일이나 폴더가 있다. 사용자의 것이라 건드리지 않는다.
        case occupied
    }

    struct Failure: Error, Equatable {
        let message: String
    }

    /// `CFFIXED_USER_HOME`을 따르는 홈 폴더 기준이다. 써 보기용 사본이 실제 `~/.local/bin`에 닿지 않게 한다.
    static var defaultURL: URL {
        URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".local/bin/lumen")
    }

    static func state(of link: URL, target: URL, fileManager: FileManager = .default) -> State {
        if let destination = try? fileManager.destinationOfSymbolicLink(atPath: link.path) {
            // 상대 경로 링크는 링크가 있는 폴더 기준이다. /tmp 같은 링크 폴더를 거쳐도 같은 파일이면 같다고 본다.
            let resolved = URL(fileURLWithPath: destination, relativeTo: link.deletingLastPathComponent())
            return real(resolved) == real(target) ? .installed : .stale(destination)
        }
        // 링크가 아닌 것은 attributesOfItem이 마지막 링크를 따라가지 않으므로 여기서 걸린다.
        return (try? fileManager.attributesOfItem(atPath: link.path)) == nil ? .missing : .occupied
    }

    /// 없으면 만들고, 다른 곳을 가리키면 바꾼다. 링크가 아닌 파일이 있으면 거절한다.
    static func install(_ link: URL, target: URL, fileManager: FileManager = .default) throws {
        switch state(of: link, target: target, fileManager: fileManager) {
        case .installed:
            return
        case .occupied:
            throw occupied(link)
        case .stale:
            try fileManager.removeItem(at: link)
        case .missing:
            break
        }
        try fileManager.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fileManager.createSymbolicLink(atPath: link.path, withDestinationPath: target.path)
    }

    /// 링크만 지운다. 없으면 할 일이 없고, 링크가 아닌 파일이면 거절한다.
    static func remove(_ link: URL, fileManager: FileManager = .default) throws {
        guard (try? fileManager.destinationOfSymbolicLink(atPath: link.path)) != nil else {
            if (try? fileManager.attributesOfItem(atPath: link.path)) != nil { throw occupied(link) }
            return
        }
        try fileManager.removeItem(at: link)
    }

    private static func occupied(_ link: URL) -> Failure {
        Failure(message: "\(link.path)에 링크가 아닌 파일이 있어요. 직접 옮기거나 지운 뒤 다시 눌러 주세요")
    }

    private static func real(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }
}
