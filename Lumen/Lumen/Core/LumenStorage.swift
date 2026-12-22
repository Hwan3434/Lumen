import Foundation

/// Application Support/Lumen 디렉터리에 대한 단일 진입점.
/// Feature가 직접 경로를 만들지 않고 이 namespace를 통과하게 해서
/// 마이그레이션·purge·로깅이 한 곳에 모이도록 한다.
/// 클립보드·리소스 기록 저장이 백그라운드 큐에서 부르므로 `nonisolated`다 — 상태를 두지 말 것.
nonisolated enum LumenStorage {
    /// `~/Library/Application Support/Lumen` — 첫 접근 시 디렉터리가 없으면 생성.
    static let baseURL: URL = {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("Lumen", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// `~/Library/Logs/Lumen` — 진단 로그 (메모리 trace 등).
    static let logsURL: URL = {
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first!
        let dir = library.appendingPathComponent("Logs/Lumen", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// 베이스 디렉터리 안의 하위 path 헬퍼. 디렉터리 component면 자동 mkdir.
    static func url(for relative: String, isDirectory: Bool = false) -> URL {
        let url = baseURL.appendingPathComponent(relative, isDirectory: isDirectory)
        if isDirectory {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        return url
    }

    // MARK: - Slot — 알려진 파일/디렉터리

    enum Slot {
        case translationHistory
        case legacyNote          // 0.x 단일 노트 — 첫 실행 시 notesDir 첫 항목으로 마이그레이션 후 삭제
        case notesDir
        case clipboardHistory
        case clipboardImagesDir
        case hiddenApps
        case resourceAnomalies
        case currencyRates
        case localEvents
        case scheduleCacheDir
        case secrets             // 자격증명 — `SecretStore`만 읽고 쓴다
        case commandSocket       // 명령줄 도구(`lumen`)가 실행 중인 앱에 붙는 유닉스 소켓

        var relativePath: String {
            switch self {
            case .translationHistory:  return "translation_history.json"
            case .legacyNote:          return "note.md"
            case .notesDir:            return "notes"
            case .clipboardHistory:    return "clipboard_history.json"
            case .clipboardImagesDir:  return "images"
            case .hiddenApps:          return "hidden_apps.json"
            case .resourceAnomalies:   return "resource_anomalies.json"
            case .currencyRates:       return "currency_rates.json"
            case .localEvents:         return "local_events.json"
            case .scheduleCacheDir:    return "schedule_cache"
            case .secrets:             return "secrets.dat"
            case .commandSocket:       return "lumen.sock"
            }
        }

        var isDirectory: Bool {
            switch self {
            case .clipboardImagesDir, .notesDir, .scheduleCacheDir: return true
            default: return false
            }
        }
    }

    static func url(for slot: Slot) -> URL {
        url(for: slot.relativePath, isDirectory: slot.isDirectory)
    }

    // MARK: - Codable convenience

    static func read<T: Decodable>(_ type: T.Type, from slot: Slot,
                                   decoder: JSONDecoder = JSONDecoder()) -> T? {
        read(type, from: url(for: slot), decoder: decoder)
    }

    /// 경로를 직접 받는 판 — 슬롯 디렉터리 안의 파일(노트 순서, 일정 캐시)과 테스트가 주입한 임시 경로에 쓴다.
    /// 파일이 없으면 nil. 있는데 풀지 못하면 `<이름>.bak-<초>`로 옮겨 두고 nil —
    /// 호출부는 nil을 빈 목록으로 받아 다음 저장 때 덮어쓰므로, 옮기지 않으면 원래 데이터가 사라진다.
    static func read<T: Decodable>(_ type: T.Type, from fileURL: URL,
                                   decoder: JSONDecoder = JSONDecoder()) -> T? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        if let data = try? Data(contentsOf: fileURL), let value = try? decoder.decode(T.self, from: data) {
            return value
        }
        let backup = fileURL.appendingPathExtension("bak-\(Int(Date().timeIntervalSince1970))")
        try? FileManager.default.moveItem(at: fileURL, to: backup)
        return nil
    }

    /// JSON 인코딩 후 atomic 쓰기. 실패 시 silently drop — 호출부가 critical하면 직접 try.
    static func write<T: Encodable>(_ value: T, to slot: Slot,
                                    encoder: JSONEncoder = JSONEncoder()) {
        write(value, to: url(for: slot), encoder: encoder)
    }

    static func write<T: Encodable>(_ value: T, to fileURL: URL,
                                    encoder: JSONEncoder = JSONEncoder()) {
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    // MARK: - 제거된 기능이 남긴 파일 정리

    /// 더 이상 쓰이지 않는 파일 목록. Slot에서 빠졌기 때문에 아무도 안 지우고 계속 남는다.
    /// 이름을 명시적으로 적는다 — 디렉터리를 훑어서 "모르는 파일"을 지우는 방식은
    /// 다음에 새 파일을 추가할 때 그걸 지워버릴 수 있어 위험하다.
    private static let retiredFiles = [
        "jsonl_cache.json",   // Antigravity 사용량 집계 (기능 제거됨, 수 MB까지 자람)
    ]

    private static let didPurgeKey = "didPurgeRetiredFilesV1"

    /// 앱 시작 시 1회 — 제거된 기능이 남긴 파일을 삭제한다. 플래그로 멱등.
    static func purgeRetiredFilesIfNeeded() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: didPurgeKey) else { return }
        for name in retiredFiles {
            try? FileManager.default.removeItem(at: baseURL.appendingPathComponent(name))
        }
        defaults.set(true, forKey: didPurgeKey)
    }
}
