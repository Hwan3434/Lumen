import Darwin
import Foundation

/// 명령 소켓의 양쪽(CLI의 보내기, 앱의 듣기)이 함께 쓰는 유닉스 소켓 도우미와 보내기.
/// CLI 프로세스와 앱의 소켓 큐에서 불리므로 상태 없이 `nonisolated`다.
nonisolated enum CommandSocket {
    enum SendFailure: Error, Equatable {
        /// 소켓 파일이 없거나 아무도 듣지 않는다. Lumen이 꺼져 있다.
        case notRunning
        /// 붙었지만 시간 안에 답이 오지 않았다.
        case timedOut
        /// 그 밖의 실패. 사용자에게 보일 문구를 담는다.
        case broken(String)
    }

    /// 요청 한 줄의 상한. 넘으면 앱이 읽다 말고 끊는다.
    static let maxRequestBytes = 1 << 20

    /// 요청 하나를 보내고 답 하나를 받는다. 답을 받을 때까지 이 스레드를 막는다.
    static func send(_ request: CommandRequest, to path: String, timeout: TimeInterval) throws -> CommandResponse {
        guard var address = address(for: path) else {
            throw SendFailure.broken("소켓 경로가 너무 길어요: \(path)")
        }
        ignoreBrokenPipes()
        let fd = try connected(to: &address)
        defer { close(fd) }
        prepare(fd, timeout: timeout)

        var line = try JSONEncoder().encode(request)
        // 앱은 상한을 넘는 요청을 읽다 말고 끊는다. 그 전에 이유를 알린다(긴 글을 표준 입력으로 넘길 때).
        guard line.count <= maxRequestBytes else {
            throw SendFailure.broken("보낼 글이 너무 길어요(\(maxRequestBytes / 1024)KB까지)")
        }
        line.append(UInt8(ascii: "\n"))
        guard writeAll(fd, line) else {
            throw SendFailure.broken("요청을 보내지 못했어요(errno \(errno))")
        }

        switch readLine(fd, limit: Int.max) {
        case .line(let data):
            guard let response = try? JSONDecoder().decode(CommandResponse.self, from: data) else {
                throw SendFailure.broken("Lumen의 답을 읽지 못했어요")
            }
            return response
        case .timedOut:
            throw SendFailure.timedOut
        case .closed, .tooLong, .failed:
            throw SendFailure.broken("Lumen이 답 없이 연결을 끊었어요")
        }
    }

    /// 붙은 소켓을 돌려준다. 거부(ECONNREFUSED)는 비정상 종료가 남긴 파일일 수도, 연결이 몰려 앱의 대기열이 찬 것일
    /// 수도 있다(써 본 결과). 대기열이 찼을 때 꺼져 있다고 답하지 않게 잠깐(0.5초) 다시 붙어 본다.
    /// 거부당한 뒤의 ENOENT는 뜨는 앱이 남은 파일을 지우고 새로 묶는 사이이므로 마찬가지로 다시 붙어 본다.
    private static func connected(to address: inout sockaddr_un) throws -> Int32 {
        let deadline = Date().addingTimeInterval(0.5)
        var refused = false
        while true {
            let fd = socket(AF_UNIX, SOCK_STREAM, 0)
            guard fd >= 0 else { throw SendFailure.broken("소켓을 만들지 못했어요(errno \(errno))") }
            if connect(fd, to: &address) { return fd }
            let code = errno
            close(fd)
            if code == ECONNREFUSED { refused = true }
            if refused, code == ECONNREFUSED || code == ENOENT, Date() < deadline {
                usleep(50_000)
                continue
            }
            // 파일이 없거나(ENOENT) 다시 붙어 봐도 아무도 받지 않는다(ECONNREFUSED).
            if code == ENOENT || code == ECONNREFUSED { throw SendFailure.notRunning }
            throw SendFailure.broken("Lumen에 붙지 못했어요(errno \(code))")
        }
    }

    // MARK: - 양쪽이 함께 쓰는 도우미

    /// `sun_path`(104바이트)에 들어가지 않는 경로는 nil. 잘라 넣으면 엉뚱한 파일에 붙는다.
    static func address(for path: String) -> sockaddr_un? {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard !bytes.isEmpty, bytes.count < capacity else { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            buffer.copyBytes(from: bytes)
            buffer[bytes.count] = 0
        }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        return address
    }

    static func connect(_ fd: Int32, to address: inout sockaddr_un) -> Bool {
        withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) == 0
            }
        }
    }

    /// 상대가 먼저 끊은 소켓에 쓰면 SIGPIPE로 프로세스가 조용히 죽는다(종료 상태 141). 소켓마다 거는
    /// `SO_NOSIGPIPE`로는 막히지 않아(써 본 결과) 프로세스 전체에서 무시한다. 그러면 쓰기가 EPIPE로 실패할 뿐이다.
    /// 앱은 듣기를 시작할 때, CLI는 보내기 전에 부른다.
    static func ignoreBrokenPipes() {
        signal(SIGPIPE, SIG_IGN)
    }

    /// 읽기와 쓰기에 시간 제한을 둔다.
    static func prepare(_ fd: Int32, timeout: TimeInterval) {
        let seconds = Int(timeout)
        var interval = timeval(tv_sec: seconds, tv_usec: Int32((timeout - Double(seconds)) * 1_000_000))
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &interval, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &interval, socklen_t(MemoryLayout<timeval>.size))
    }

    static func writeAll(_ fd: Int32, _ data: Data) -> Bool {
        data.withUnsafeBytes { buffer in
            var offset = 0
            while offset < buffer.count {
                let written = write(fd, buffer.baseAddress! + offset, buffer.count - offset)
                if written < 0 {
                    if errno == EINTR { continue }
                    return false
                }
                offset += written
            }
            return true
        }
    }

    enum ReadResult {
        /// 줄바꿈을 뺀 한 줄.
        case line(Data)
        case closed
        case timedOut
        case tooLong
        case failed
    }

    /// 줄바꿈까지 읽는다. 줄바꿈 없이 닫혀도 읽은 것이 있으면 한 줄로 본다.
    static func readLine(_ fd: Int32, limit: Int) -> ReadResult {
        var data = Data()
        var chunk = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let count = read(fd, &chunk, chunk.count)
            if count < 0 {
                if errno == EINTR { continue }
                return errno == EAGAIN || errno == EWOULDBLOCK ? .timedOut : .failed
            }
            if count == 0 { return data.isEmpty ? .closed : .line(data) }
            if let newline = chunk[0..<count].firstIndex(of: UInt8(ascii: "\n")) {
                data.append(contentsOf: chunk[0..<newline])
                return data.count > limit ? .tooLong : .line(data)
            }
            data.append(contentsOf: chunk[0..<count])
            if data.count > limit { return .tooLong }
        }
    }
}
