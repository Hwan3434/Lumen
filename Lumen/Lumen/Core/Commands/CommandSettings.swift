import Foundation

/// `lumen` 명령의 설정. 설정 › 명령줄 탭이 바꾸고, 명령이 읽는다.
enum CommandSettings {
    private static let clipboardSearchKey = "cli.clipboardSearch"

    /// `lumen clipboard search`를 받을지. 기본은 꺼짐이다. 클립보드 기록은 사용자가 고른 글이 아니라 지나간 모든 복사라서다.
    /// 셸을 쓰는 에이전트는 기록 파일을 직접 읽을 수도 있으니 보안 장벽은 아니고, 쉬운 길을 주인이 켤 때만 여는 스위치다.
    static func allowsClipboardSearch(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: clipboardSearchKey)
    }

    static func setAllowsClipboardSearch(_ allowed: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(allowed, forKey: clipboardSearchKey)
    }
}
