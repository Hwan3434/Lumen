import Foundation

/// PATH에 `lumen`을 놓는 심볼릭 링크(`~/.local/bin/lumen` → 앱 실행 파일). 설정 › 명령줄 탭의 설치 버튼이 쓴다.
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

    static var defaultURL: URL {
        URL(fileURLWithPath: "/")
    }

    static func state(of link: URL, target: URL, fileManager: FileManager = .default) -> State {
        .missing
    }

    static func install(_ link: URL, target: URL, fileManager: FileManager = .default) throws {}

    static func remove(_ link: URL, fileManager: FileManager = .default) throws {}
}
