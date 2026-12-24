import Foundation
import MCP

/// Melodee's tools behind the MCP SDK, which speaks the protocol and checks each request.
struct MCPService: Sendable {

    static let path = "/mcp"

    private let server: Server
    private let transport: StatelessHTTPServerTransport

    init(
        port: UInt16, token: @escaping @Sendable () async -> String,
        call: @escaping @Sendable (CallTool.Parameters) async -> CallTool.Result
    ) async throws {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        server = Server(
            info: Implementation(name: "Melodee", version: version, title: "Melodee"),
            instructions: """
            Browse the user's music and video files in Melodee, control playback, and edit audio tags. \
            Items are identified by IDs from list_locations, list_folder and search_library. IDs contain the \
            item's path, so they change when it is renamed or moved. Tag edits are written to the files \
            immediately and can't be undone, so read the current tags first and confirm large changes with the user.
            """,
            capabilities: .init(tools: .init()),
            // Each keeps one of the listener's connections
            configuration: .init(maximumSubscriptionStreams: 8)
        )
        transport = StatelessHTTPServerTransport(validators: [
            OriginValidator.localhost(port: Int(port)),
            MCPTokenValidator(token: token),
            AcceptHeaderValidator(mode: .requiresJSON),
            ContentTypeValidator(),
            ProtocolVersionValidator()
        ])
        await server.setHandler(for: ListTools.self) { _, _ in
            ListTools.Result(tools: MCPToolHandler.tools)
        }
        await server.setHandler(for: CallTool.self) { parameters, _ in
            await call(parameters)
        }
        try await server.start(transport: transport)
    }

    func respond(to request: MCPHTTPRequest) async -> HTTPResponse {
        guard request.path == Self.path else {
            return .error(statusCode: 404, .invalidRequest("Not Found"))
        }
        return await transport.handleRequest(HTTPRequest(
            method: request.method, headerFields: request.headers, body: request.body, path: request.path
        ))
    }

    func stop() async {
        await server.stop()
    }
}

/// The SDK's own check is for OAuth, which needs a sign-in server.
private struct MCPTokenValidator: HTTPRequestValidator {

    let token: @Sendable () async -> String

    func validate(_ request: HTTPRequest, context: HTTPValidationContext) async -> HTTPResponse? {
        let parts = (request.value(forHeader: HTTPHeaderName.authorization) ?? "").split(separator: " ", maxSplits: 1)
        let given = parts.count == 2 && parts[0].lowercased() == "bearer" ? Array(parts[1].utf8) : []
        let expected = Array(await token().utf8)
        // Compared in constant time, so how long it takes says nothing about the token
        let isMatch = !expected.isEmpty && given.count == expected.count
            && zip(given, expected).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
        guard !isMatch else { return nil }
        return .error(
            statusCode: 401,
            .invalidRequest("Missing or invalid bearer token"),
            headers: [HTTPHeaderName.wwwAuthenticate: "Bearer"]
        )
    }
}
