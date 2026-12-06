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
