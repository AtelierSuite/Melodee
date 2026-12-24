import Foundation
import MCP
import Network
import os

/// Takes HTTP requests from this Mac only, one per connection.
final class MCPHTTPListener: Sendable {

    typealias Handler = @Sendable (MCPHTTPRequest) async -> HTTPResponse

    private struct Client {
        let connection: NWConnection
        var work: Task<Void, Never>?
    }

    private struct State {
        var start: CheckedContinuation<Void, any Error>?
        var stops: [CheckedContinuation<Void, Never>] = []
        var isStopped = false
        var isClosed = false
        var clients: [ObjectIdentifier: Client] = [:]
    }

    static let connectionLimit = 32
    private static let pieceSize = 256 * 1024
    private static let drainLimit = 8 * 1024 * 1024

    private let listener: NWListener
    private let queue = DispatchQueue(label: "com.tsubuzaki.Melodee.mcp", qos: .userInitiated)
    private let handler: Handler
    private let onFailure: @Sendable (any Error) -> Void
    /// How long a request may take to arrive, and each piece of a response to be taken.
    private let patience: Duration
    private let state = OSAllocatedUnfairLock(initialState: State())

    init(
        port: UInt16, patience: Duration = .seconds(30),
        onFailure: @escaping @Sendable (any Error) -> Void, handler: @escaping Handler
    ) throws {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        // Passing `on:` as well fails with EINVAL
        parameters.requiredLocalEndpoint = .hostPort(
            host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: port) ?? .any
        )
        listener = try NWListener(using: parameters)
        self.patience = patience
        self.handler = handler
        self.onFailure = onFailure
    }

    /// Returns once connections are accepted, or throws, such as when another app has the port.
    func start() async throws {
        listener.stateUpdateHandler = { [weak self] in self?.follow($0) }
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return connection.cancel() }
            accept(connection)
        }
        try await withCheckedThrowingContinuation { continuation in
            state.withLock { $0.start = continuation }
            listener.start(queue: queue)
        }
    }

    /// Returns once the port is free again, with every request in progress cancelled.
    func stop() async {
        close()
        await withCheckedContinuation { continuation in
            let isClosed = state.withLock { state in
                if !state.isClosed {
                    state.stops.append(continuation)
                }
                return state.isClosed
            }
            if isClosed {
                continuation.resume()
            }
        }
    }

    func disconnectClients() {
        let clients = state.withLock { state in
            defer { state.clients = [:] }
            return Array(state.clients.values)
        }
        for client in clients {
            client.work?.cancel()
            client.connection.cancel()
        }
    }

    private func close() {
        state.withLock { $0.isStopped = true }
        listener.cancel()
        disconnectClients()
    }

    private func follow(_ change: NWListener.State) {
        let result: Result<Void, any Error>
        switch change {
        case .ready:
            result = .success(())
        case .waiting(let error), .failed(let error):
            result = .failure(error)
        case .cancelled:
            result = .failure(CancellationError())
            let stops = state.withLock { state in
                defer { state.stops = [] }
                state.isClosed = true
                return state.stops
            }
            stops.forEach { $0.resume() }
        default:
            return
        }
        let (start, wasStopped) = state.withLock { state in
            defer { state.start = nil }
            return (state.start, state.isStopped)
        }
        // Closing marks it stopped, so the cancellation that follows isn't reported as another failure
        if case .failure = result, !wasStopped {
            close()
        }
        if let start {
            start.resume(with: result)
        } else if case .failure(let error) = result, !wasStopped {
            onFailure(error)
        }
    }

    // MARK: - Connections

    private func accept(_ connection: NWConnection) {
        let id = ObjectIdentifier(connection)
        let isAccepted = state.withLock { state in
            guard !state.isStopped, state.clients.count < Self.connectionLimit else { return false }
            state.clients[id] = Client(connection: connection)
            return true
        }
        guard isAccepted else { return connection.cancel() }
        connection.stateUpdateHandler = { [weak self] change in
            switch change {
            case .failed:
                connection.cancel()
            case .cancelled:
                self?.state.withLock { $0.clients.removeValue(forKey: id) }?.work?.cancel()
                connection.stateUpdateHandler = nil
            default:
                break
            }
        }
        connection.start(queue: queue)
        let work = Task {
            try? await serve(connection)
            connection.cancel()
        }
        let isKept = state.withLock { state in
            state.clients[id]?.work = work
            return state.clients[id] != nil
        }
        if !isKept {
            work.cancel()
        }
    }

    private func serve(_ connection: NWConnection) async throws {
        let request: MCPHTTPRequest
        do {
            guard let received = try await limited(connection, to: patience, {
                try await Self.request(from: connection)
            }) else { return }
            request = received
        } catch let refusal as MCPHTTPReader.Refusal {
            try await send(HTTPResponse(statusCode: refusal.status), over: connection)
            try await drain(connection)
            return
        }
        Self.watch(connection)
        let response = await handler(request)
        try Task.checkCancellation()
        try await send(response, over: connection)
    }

    /// Closing with input unread resets the connection, and the client loses the answer.
    private func drain(_ connection: NWConnection) async throws {
        try await limited(connection, to: min(patience, .seconds(2))) {
            var drained = 0
            while drained < Self.drainLimit, let data = try await Self.receive(from: connection) {
                drained += data.count
            }
        }
    }

    private func send(_ response: HTTPResponse, over connection: NWConnection) async throws {
        try await send(Self.head(of: response) + (response.bodyData ?? Data()), over: connection)
        guard case .stream(let events) = response.body else { return }
        for try await event in events {
            try await send(event, over: connection)
        }
    }

    private func send(_ data: Data, over connection: NWConnection) async throws {
        var rest = data[...]
        while !rest.isEmpty {
            let piece = rest.prefix(Self.pieceSize)
            rest = rest.dropFirst(Self.pieceSize)
            try await limited(connection, to: patience) {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                    connection.send(content: piece, completion: .contentProcessed { error in
                        if let error {
                            continuation.resume(throwing: error)
                        } else {
                            continuation.resume()
                        }
                    })
                }
            }
        }
    }

    /// Cancels the connection, and so whatever waits on it, if `body` takes too long.
    private func limited<T: Sendable>(
        _ connection: NWConnection, to duration: Duration, _ body: () async throws -> T
    ) async throws -> T {
        let deadline = Task {
            guard (try? await Task.sleep(for: duration)) != nil else { return }
            connection.cancel()
        }
        defer { deadline.cancel() }
        return try await body()
    }

    /// The request, or nil if the connection ends before all of it arrives.
    private static func request(from connection: NWConnection) async throws -> MCPHTTPRequest? {
        var reader = MCPHTTPReader()
        while let data = try await receive(from: connection) {
            if let request = try reader.append(data) {
                return request
            }
        }
        return nil
    }

    /// Gives up on a client that leaves before it has its answer.
    private static func watch(_ connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, isComplete, error in
            if isComplete || error != nil || data == nil {
                connection.cancel()
            } else {
                watch(connection)
            }
        }
    }

    private static func receive(from connection: NWConnection) async throws -> Data? {
        try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: pieceSize) { data, _, _, error in
                if let data, !data.isEmpty {
                    continuation.resume(returning: data)
                } else if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private static func head(of response: HTTPResponse) -> Data {
        // The system's wording can be in the user's language, which a status line can't hold
        let reason = HTTPURLResponse.localizedString(forStatusCode: response.statusCode)
        var lines = ["HTTP/1.1 \(response.statusCode) \(reason.allSatisfy(\.isASCII) ? reason : "Status")"]
        for (name, value) in response.headers.sorted(by: { $0.key < $1.key })
        where !["connection", "content-length"].contains(name.lowercased()) {
            lines.append("\(name): \(value)")
        }
        // A stream has no length: it ends when the connection does
        if case .stream = response.body {} else {
            lines.append("Content-Length: \(response.bodyData?.count ?? 0)")
        }
        return Data((lines + ["Connection: close", "", ""]).joined(separator: "\r\n").utf8)
    }
}
