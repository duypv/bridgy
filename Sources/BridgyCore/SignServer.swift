import Foundation
import Network

/// The local WebSocket endpoint the EasyInvoice page connects to. Listens on 127.0.0.1 only.
public final class SignServer {
    public enum State: Equatable {
        case stopped
        case listening
        case failed(String)
    }

    /// The EasyInvoice page has this port hard-coded.
    public static let defaultPort: UInt16 = 8139
    static let maxConnections = 16
    static let handshakeTimeout: TimeInterval = 10

    private let port: UInt16

    private let handler: MessageHandler
    private let policy: OriginPolicy
    private let askOrigin: (String) -> Bool
    private let network = DispatchQueue(label: "vn.hanphuc.bridgy.network")
    /// Requests are answered one at a time: the token and the dialogs are not concurrent.
    private let work = DispatchQueue(label: "vn.hanphuc.bridgy.requests")
    private var listener: NWListener?
    /// Origin questions are asked here, so a page waiting for an answer never stalls the others.
    private let questions = DispatchQueue(label: "vn.hanphuc.bridgy.questions")
    private var clients: [ObjectIdentifier: Client] = [:]
    private var questionPending = false
    private var requestInProgress = false

    /// `askOrigin` is called off the main thread for an origin that is neither trusted nor remembered.
    /// `port` 0 picks a free port (tests).
    public init(handler: MessageHandler, policy: OriginPolicy, askOrigin: @escaping (String) -> Bool,
                port: UInt16 = SignServer.defaultPort) {
        self.handler = handler
        self.policy = policy
        self.askOrigin = askOrigin
        self.port = port
    }

    /// The port actually bound, once listening.
    public var boundPort: UInt16? { listener?.port?.rawValue }

    public func start(onState: @escaping (State) -> Void) {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: port) ?? .any)
        parameters.allowLocalEndpointReuse = false
        do {
            let listener = try NWListener(using: parameters)
            listener.stateUpdateHandler = { [self] state in
                switch state {
                case .ready: onState(.listening)
                case .failed(let error), .waiting(let error): onState(.failed(self.describe(error)))
                case .cancelled: onState(.stopped)
                default: break
                }
            }
            listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
            listener.start(queue: network)
            self.listener = listener
        } catch {
            onState(.failed("Khong mo duoc cong \(port): \(error.localizedDescription)"))
        }
    }

    public func stop() {
        listener?.cancel()
        listener = nil
    }

    private func describe(_ error: NWError) -> String {
        if case .posix(let code) = error, code == .EADDRINUSE {
            return "Cong \(port) dang duoc chuong trinh khac su dung."
        }
        return "Khong mo duoc cong \(port): \(error.localizedDescription)"
    }

    // MARK: - Connections (all on `network`)

    private final class Client {
        let connection: NWConnection
        var pending = Data()
        var decoder = WebSocketDecoder()
        var origin: String?
        /// Parked while the user is asked about its origin.
        var waitingForAnswer = false
        private let lock = NSLock()
        private var closed = false

        init(_ connection: NWConnection) { self.connection = connection }

        /// Read from the request queue, written from the network queue.
        var isClosed: Bool {
            get { lock.lock(); defer { lock.unlock() }; return closed }
            set { lock.lock(); closed = newValue; lock.unlock() }
        }
    }

    private func accept(_ connection: NWConnection) {
        guard clients.count < Self.maxConnections else {
            connection.cancel()
            return
        }
        let client = Client(connection)
        clients[ObjectIdentifier(client)] = client
        connection.stateUpdateHandler = { [weak self, weak client] state in
            guard let self, let client else { return }
            switch state {
            case .failed, .cancelled:
                client.isClosed = true
                self.clients[ObjectIdentifier(client)] = nil
            default: break
            }
        }
        connection.start(queue: network)
        network.asyncAfter(deadline: .now() + Self.handshakeTimeout) { [weak client] in
            guard let client, client.origin == nil, !client.waitingForAnswer else { return }
            client.connection.cancel()
        }
        receive(client)
    }

    private func receive(_ client: Client) {
        client.connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                if client.origin == nil {
                    client.pending.append(data)
                    // A page parked behind the origin question must not grow this buffer without bound.
                    guard client.pending.count <= WebSocketCodec.maxRequestSize + WebSocketCodec.maxMessageSize else {
                        client.isClosed = true
                        client.connection.cancel()
                        return
                    }
                    guard !client.waitingForAnswer else { return self.receive(client) }
                    guard self.handshake(client) else { return }
                } else {
                    client.decoder.append(data)
                }
                guard self.drain(client) else { return }
            }
            if isComplete || error != nil {
                client.isClosed = true
                client.connection.cancel()
                return
            }
            self.receive(client)
        }
    }

    /// Returns false when the connection was closed.
    private func handshake(_ client: Client) -> Bool {
        switch WebSocketCodec.parseRequest(client.pending) {
        case .incomplete:
            return true
        case .invalid:
            reject(client)
            return false
        case .request(let origin, let key, let consumed):
            // The normalized form is what the user sees in dialogs and in the history.
            guard let origin = OriginPolicy.normalizedOrigin(origin) else {
                reject(client)
                return false
            }
            switch policy.decision(for: origin) {
            case .allow:
                admit(client, origin: origin, key: key, consumed: consumed)
                return true
            case .deny:
                reject(client)
                return false
            case .ask:
                // One question at a time: a page cannot bury the user in dialogs.
                guard !questionPending else {
                    reject(client)
                    return false
                }
                questionPending = true
                client.waitingForAnswer = true
                questions.async { [self] in
                    let answer = askOrigin(origin)
                    policy.remember(origin: origin, allowed: answer)
                    network.async { [self] in
                        questionPending = false
                        client.waitingForAnswer = false
                        guard !client.isClosed else { return }
                        if answer {
                            admit(client, origin: origin, key: key, consumed: consumed)
                            _ = drain(client)
                        } else {
                            reject(client)
                        }
                    }
                }
                return true
            }
        }
    }

    private func admit(_ client: Client, origin: String, key: String, consumed: Int) {
        client.origin = origin
        client.decoder.append(client.pending.dropFirst(consumed))
        client.pending = Data()
        client.connection.send(content: WebSocketCodec.acceptResponse(key: key), completion: .contentProcessed { _ in })
    }

    private func send(_ text: String, to client: Client) {
        client.connection.send(content: WebSocketCodec.encode(.text(text)), completion: .contentProcessed { _ in })
    }

    private func reject(_ client: Client) {
        client.connection.send(content: WebSocketCodec.rejectResponse(), completion: .contentProcessed { _ in
            client.connection.cancel()
        })
    }

    /// Returns false when the connection was closed.
    private func drain(_ client: Client) -> Bool {
        guard let origin = client.origin else { return true }
        do {
            while let frame = try client.decoder.next() {
                switch frame {
                case .text(let message):
                    // One request at a time. Queued confirmations would let a page line up
                    // dialogs faster than the user can read them.
                    guard !requestInProgress else {
                        if let busy = MessageHandler.busyReply(to: message) { send(busy, to: client) }
                        continue
                    }
                    requestInProgress = true
                    work.async { [self] in
                        let reply = handler.handle(message, origin: origin, isConnected: { !client.isClosed })
                        network.async { [self] in
                            requestInProgress = false
                            if let reply, !client.isClosed { send(reply, to: client) }
                        }
                    }
                case .ping(let payload):
                    client.connection.send(content: WebSocketCodec.encode(.pong(payload)), completion: .contentProcessed { _ in })
                case .pong:
                    break
                case .close:
                    client.connection.send(content: WebSocketCodec.encode(.close), completion: .contentProcessed { _ in
                        client.connection.cancel()
                    })
                    return false
                }
            }
            return true
        } catch {
            client.connection.cancel()
            return false
        }
    }
}
