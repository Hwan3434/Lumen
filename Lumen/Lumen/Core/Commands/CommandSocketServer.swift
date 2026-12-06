import Darwin
import Foundation

/// 앱 쪽에서 명령 소켓을 듣는다. 요청 한 줄을 읽어 `handler`에 넘기고 답 한 줄을 쓴 뒤 연결을 닫는다.
///
/// 받기와 읽기는 소켓 큐에서 하고, 명령 실행은 `handler`가 메인 액터로 넘긴다. 소켓 큐는 메인을 기다리지 않는다.
/// `start()`와 `stop()`은 한 스레드(앱에서는 메인)에서만 부른다.
nonisolated final class CommandSocketServer: @unchecked Sendable {
    enum StartResult: Equatable {
        case listening
        /// 다른 Lumen이 이미 같은 소켓에서 듣고 있다. 파일을 건드리지 않고 포기했다.
        case taken
        case failed(String)
    }

    typealias Handler = @Sendable (CommandRequest) async -> CommandResponse

    let path: String
    private let handler: Handler
    private let queue = DispatchQueue(label: "lumen.command-socket")
    private var source: DispatchSourceRead?

    /// 붙은 쪽이 답을 받지 않고 멈춰 있어도 연결 하나가 소켓 큐를 오래 잡지 않게 한다.
    private static let connectionTimeout: TimeInterval = 5

    init(path: String, handler: @escaping Handler) {
        self.path = path
        self.handler = handler
    }

    func start() -> StartResult {
        guard source == nil else { return .listening }
        guard var address = CommandSocket.address(for: path) else {
            return .failed("소켓 경로가 너무 길어요: \(path)")
        }

        // 파일이 있으면 지우기 전에 먼저 붙어 본다. 붙으면 다른 Lumen이 듣고 있으니 빼앗지 않는다.
        // 빼앗으면 그 뒤의 쓰기 명령이 이 프로세스의 메모리에 들어가고, 먼저 뜬 쪽이 저장할 때 덮인다.
        if FileManager.default.fileExists(atPath: path) {
            if Self.someoneListens(at: &address) { return .taken }
            unlink(path)
        }

        CommandSocket.ignoreBrokenPipes()
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return .failed("소켓을 만들지 못했어요(errno \(errno))") }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0 else {
            let code = errno
            close(fd)
            return .failed("소켓을 열지 못했어요(errno \(code))")
        }
        // 같은 사용자만 붙게 한다. 받을 때 getpeereid로 한 번 더 본다.
        chmod(path, 0o600)
        // 대기열은 시스템 상한까지 둔다. 에이전트가 명령을 한꺼번에 부르면 16으로는 거부가 났다(써 본 결과).
        guard listen(fd, SOMAXCONN) == 0 else {
            let code = errno
            close(fd)
            unlink(path)
            return .failed("소켓을 듣지 못했어요(errno \(code))")
        }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)

        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.acceptPending(on: fd) }
        source.setCancelHandler { close(fd) }
        source.resume()
        self.source = source
        return .listening
    }

    /// 듣기를 멈추고 소켓 파일을 지운다. 듣고 있을 때만 지운다(다른 Lumen의 파일은 건드리지 않는다).
    func stop() {
        guard let source else { return }
        source.cancel()
        self.source = nil
        unlink(path)
    }

    private static func someoneListens(at address: inout sockaddr_un) -> Bool {
        let probe = socket(AF_UNIX, SOCK_STREAM, 0)
        guard probe >= 0 else { return false }
        defer { close(probe) }
        return CommandSocket.connect(probe, to: &address)
    }

    private func acceptPending(on listenFD: Int32) {
        while true {
            let connection = accept(listenFD, nil, nil)
            guard connection >= 0 else { return }
            // 받은 소켓은 듣는 소켓의 O_NONBLOCK을 물려받는다. 연결은 시간 제한을 둔 막는 읽기로 다룬다.
            _ = fcntl(connection, F_SETFL, fcntl(connection, F_GETFL) & ~O_NONBLOCK)
            CommandSocket.prepare(connection, timeout: Self.connectionTimeout)

            var uid: uid_t = 0
            var gid: gid_t = 0
            guard getpeereid(connection, &uid, &gid) == 0, uid == getuid() else {
                close(connection)
                continue
            }
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                self?.serve(connection)
            }
        }
    }

    private func serve(_ connection: Int32) {
        guard case .line(let data) = CommandSocket.readLine(connection, limit: CommandSocket.maxRequestBytes) else {
            close(connection)
            return
        }
        guard let request = try? JSONDecoder().decode(CommandRequest.self, from: data) else {
            reply(.failure("요청을 읽지 못했어요. lumen을 업데이트했다면 Lumen도 다시 켜 주세요"), on: connection)
            return
        }
        let handler = handler
        Task {
            let response = await handler(request)
            DispatchQueue.global(qos: .userInitiated).async {
                self.reply(response, on: connection)
            }
        }
    }

    private func reply(_ response: CommandResponse, on connection: Int32) {
        defer { close(connection) }
        guard var line = try? JSONEncoder().encode(response) else { return }
        line.append(UInt8(ascii: "\n"))
        _ = CommandSocket.writeAll(connection, line)
    }
}
