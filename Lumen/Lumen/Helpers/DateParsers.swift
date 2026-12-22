import Foundation

nonisolated enum DateParsers {
    static let iso8601Full: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    static let iso8601Basic: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static let ymd: DateFormatter = {
        let f = DateFormatter()
        // 고정 형식은 POSIX 로케일로 읽는다. 시스템 달력이 그레고리력이 아니면 연도가 틀어진다.
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    // 아래는 명령 출력용이다. 시간대가 바뀌어도 부를 때마다 만들던 때처럼 지금 시간대를 따르게 autoupdatingCurrent로 둔다.

    /// `14:00`.
    static let hm = posix("HH:mm")

    /// `2026-12-07 08:15`.
    static let ymdHm = posix("yyyy-MM-dd HH:mm")

    /// 지금 시간대가 붙은 ISO 8601(`2026-12-10T14:00:00+09:00`). 일정과 클립보드 명령이 같은 모양으로 쓴다.
    static let iso8601Local: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.timeZone = .autoupdatingCurrent
        return f
    }()

    private static func posix(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .autoupdatingCurrent
        f.dateFormat = format
        return f
    }

    /// `2026-12-10` 모양이고 달력에 있는 날이면 그날 0시. 명령의 날짜 인자를 CLI와 앱이 같은 규칙으로 읽는다.
    static func day(_ text: String) -> Date? {
        guard text.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil,
              let date = ymd.date(from: text),
              // DateFormatter는 2026-13-40 같은 날을 넘겨 읽는다. 다시 써서 같아야 있는 날이다.
              ymd.string(from: date) == text
        else { return nil }
        return Calendar.current.startOfDay(for: date)
    }

    static func parseISO8601(_ ts: String) -> Date? {
        iso8601Full.date(from: ts) ?? iso8601Basic.date(from: ts)
    }
}
