import Foundation
import Network

enum WorkStatus: String, Sendable, CaseIterable {
    case thinking, working, reading, drawing, waiting, success, error, idle
    var terminal: Bool { self == .success || self == .error }
    var pose: Pose? {
        switch self {
        case .thinking: .sit
        case .working: .laptop
        case .reading: .read
        case .drawing: .starchart
        case .waiting: .letter
        case .success: .heart
        case .error: .curious
        case .idle: nil
        }
    }
    var line: String? {
        switch self {
        case .waiting: "有件事，想请你确认一下。"
        case .error: "这一步卡住了，一起看看？"
        default: nil
        }
    }
}

/// 每个连接只处理一条短请求，拒绝分块、重复头和附加字段。
enum WorkRequest: Equatable {
    case incomplete, reject(Int), event(WorkStatus)

    static func parse(_ data: Data, token: String) -> Self {
        guard data.count <= 4096 else { return .reject(413) }
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else { return .incomplete }
        guard let header = String(data: data[..<end.lowerBound], encoding: .ascii) else { return .reject(400) }
        let lines = header.components(separatedBy: "\r\n")
        guard lines.first == "POST /notify HTTP/1.1" else { return .reject(404) }
        var fields = [String: String]()
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { return .reject(400) }
            let key = line[..<colon].lowercased()
            guard fields[key] == nil else { return .reject(400) }
            fields[key] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        guard fields["authorization"] == "Bearer " + token else { return .reject(401) }
        guard fields["transfer-encoding"] == nil,
              fields["content-type"]?.lowercased().split(separator: ";").first == "application/json",
              let raw = fields["content-length"], let length = Int(raw), length > 0 else { return .reject(400) }
        guard length <= 128 else { return .reject(413) }
        let body = data[end.upperBound...]
        guard body.count >= length else { return .incomplete }
        guard body.count == length, let string = String(data: body, encoding: .utf8),
              string.filter({ $0 == ":" }).count == 1,
              let object = try? JSONDecoder().decode([String: String].self, from: body),
              object.count == 1, let name = object["status"], let event = WorkStatus(rawValue: name)
        else { return .reject(400) }
        return .event(event)
    }
}

@MainActor
final class WorkServer {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "local.baili.notify", qos: .utility)
    private var clients: [ObjectIdentifier: NWConnection] = [:]
    private(set) var ready = false
    private let token: String
    private let file: URL
    private var stopped = false

    // 正式版与测试副本不共享配对码或端口。
    init() throws {
        let id = Bundle.main.bundleIdentifier ?? "local.baili.desktop-pet"
        let testing = id.hasSuffix(".tests")
        let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                     appropriateFor: nil, create: true).appendingPathComponent(id)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        file = directory.appendingPathComponent("pairing-token")
        token = (UUID().uuidString + UUID().uuidString).replacingOccurrences(of: "-", with: "")
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: testing ? 17342 : 17341)
        listener = try NWListener(using: parameters)
    }

    func start(state: @escaping @MainActor (Bool) -> Void,
               receive: @escaping @MainActor (WorkStatus) -> Bool) {
        listener.stateUpdateHandler = { [weak self] value in
            Task { @MainActor in
                guard let self, !self.stopped else { return }
                switch value {
                case .ready:
                    // 拿到端口后才公布本次凭据，启动失败不得覆盖正在使用的凭据。
                    do {
                        try Data(self.token.utf8).write(to: self.file, options: .atomic)
                        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: self.file.path)
                        self.ready = true
                        state(true)
                    } catch {
                        state(false)
                    }
                case .failed, .waiting:
                    self.ready = false
                    state(false)
                default: break
                }
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            Task { @MainActor [connection] in
                guard let self, self.ready, self.clients.count < 12 else {
                    connection.cancel()
                    return
                }
                let id = ObjectIdentifier(connection)
                self.clients[id] = connection
                connection.stateUpdateHandler = { [weak self] state in
                    switch state {
                    case .failed, .cancelled:
                        Task { @MainActor in _ = self?.clients.removeValue(forKey: id) }
                    default: break
                    }
                }
                connection.start(queue: self.queue)
                self.queue.asyncAfter(deadline: .now() + 2) { [weak connection] in connection?.cancel() }
                Self.read(connection, data: Data(), token: self.token, receive: receive)
            }
        }
        listener.start(queue: queue)
    }

    nonisolated private static func read(_ connection: NWConnection, data: Data, token: String,
                                        receive: @escaping @MainActor (WorkStatus) -> Bool) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4097 - data.count) { part, _, done, error in
            guard error == nil, let part, !part.isEmpty else { connection.cancel(); return }
            let input = data + part
            switch WorkRequest.parse(input, token: token) {
            case .incomplete:
                if done { respond(connection, 400) }
                else { read(connection, data: input, token: token, receive: receive) }
            case .reject(let code): respond(connection, code)
            case .event(let event):
                Task { @MainActor in respond(connection, receive(event) ? 200 : 202) }
            }
        }
    }

    nonisolated private static func respond(_ connection: NWConnection, _ code: Int) {
        let reason = code < 300 ? "OK" : "Rejected"
        let response = "HTTP/1.1 \(code) \(reason)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
    }

    func stop() {
        stopped = true
        ready = false
        if (try? String(contentsOf: file, encoding: .utf8)) == token {
            try? FileManager.default.removeItem(at: file)
        }
        listener.cancel()
        clients.values.forEach { $0.cancel() }
        clients.removeAll()
    }
}
