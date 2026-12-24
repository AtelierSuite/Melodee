import Foundation
import Network
import Observation

/// Lets agents on this Mac use Melodee over MCP, as set in Settings.
@MainActor
@Observable
final class MCPServerManager {

    static let shared = MCPServerManager()
    static let endpoint = "http://127.0.0.1:\(port)\(MCPService.path)"

    nonisolated private static let port: UInt16 = 1699

    var isEnabled = Preferences.isMCPServerEnabled {
        didSet {
            guard isEnabled != oldValue else { return }
            Preferences.isMCPServerEnabled = isEnabled
            update()
        }
    }

    var isReadOnly = Preferences.isMCPServerReadOnly {
        didSet { Preferences.isMCPServerReadOnly = isReadOnly }
    }

    private(set) var isRunning = false
    private(set) var lastError: String?

    @ObservationIgnored let toolHandler = MCPToolHandler()
    @ObservationIgnored private var token = ""
    @ObservationIgnored private var service: MCPService?
    @ObservationIgnored private var listener: MCPHTTPListener?
    /// Tells one run of the server from the next, so a late failure of an old one is ignored.
    @ObservationIgnored private var run: UUID?
    @ObservationIgnored private var transition: Task<Void, Never>?

    var clientConfiguration: String {
        """
        {
          "mcpServers": {
            "melodee": {
              "type": "http",
              "url": "\(Self.endpoint)",
              "headers": {
                "Authorization": "Bearer \(token)"
              }
            }
          }
        }
        """
    }

    // MARK: - Running

    func startIfEnabled() {
        if isEnabled {
            update()
        }
    }

    private func update() {
        enqueue { [self] in
            if isEnabled {
                await start()
            } else {
                await stop()
            }
        }
    }

    /// Makes one change after another, so turning the server off and on again finds the port free.
    private func enqueue(_ change: @escaping @MainActor () async -> Void) {
        let previous = transition
        transition = Task {
            await previous?.value
            await change()
        }
    }

    private func start() async {
        guard run == nil else { return }
        lastError = nil
        let run = UUID()
        self.run = run
        do {
            if token.isEmpty {
                token = try MCPToken.loadOrCreate()
            }
            let toolHandler = toolHandler
            let service = try await MCPService(
                port: Self.port,
                token: { [weak self] in await self?.token ?? "" },
                call: { await toolHandler.call($0.name, arguments: $0.arguments ?? [:]) }
            )
            self.service = service
            let listener = try MCPHTTPListener(port: Self.port, onFailure: { [weak self] error in
                Task { @MainActor in
                    self?.enqueue { await self?.fail(error, in: run) }
                }
            }, handler: { request in
                // Kept from napping, as Melodee is usually behind the agent's own app
                let activity = ProcessInfo.processInfo.beginActivity(
                    options: .userInitiatedAllowingIdleSystemSleep, reason: "Answering an MCP request"
                )
                defer { ProcessInfo.processInfo.endActivity(activity) }
                return await service.respond(to: request)
            })
            try await listener.start()
            self.listener = listener
            isRunning = true
        } catch {
            await fail(error, in: run)
        }
    }

    private func stop() async {
        lastError = nil
        await tearDown()
    }

    private func fail(_ error: any Error, in run: UUID) async {
        guard self.run == run else { return }
        await tearDown()
        if case .posix(.EADDRINUSE)? = error as? NWError {
            lastError = String(format: MacText.string("Settings.MCP.PortInUse"), String(Self.port))
        } else {
            lastError = error.localizedDescription
        }
    }

    private func tearDown() async {
        isRunning = false
        let (listener, service) = (listener, service)
        (self.listener, self.service, run) = (nil, nil, nil)
        await listener?.stop()
        await service?.stop()
    }

    func regenerateToken() {
        do {
            token = try MCPToken.regenerate()
            lastError = nil
            listener?.disconnectClients()
        } catch {
            lastError = error.localizedDescription
        }
    }
}
