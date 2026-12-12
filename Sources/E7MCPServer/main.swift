import Foundation

/// Entry point for the Epic Seven stdio MCP server (`E7MCPServer`).
/// Strictly writes newline-delimited JSON-RPC 2.0 responses to stdout and logs diagnostics to stderr.
@main
struct E7MCPServerMain {
    static func main() async {
        let args = CommandLine.arguments
        let readOnly = args.contains("--read-only")
        var windowTitle = "Epic Seven"
        if let idx = args.firstIndex(of: "--window-title"), idx + 1 < args.count {
            windowTitle = args[idx + 1]
        }

        let handler = E7ToolHandler(windowTitleContains: windowTitle, readOnly: readOnly)
        logStderr("E7MCPServer started (windowTitle=\"\(windowTitle)\", readOnly=\(readOnly))")

        let decoder = JSONDecoder()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]

        while let line = readLine(strippingNewline: true) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }

            guard let data = trimmed.data(using: .utf8) else { continue }

            let request: JSONRPCRequest
            do {
                request = try decoder.decode(JSONRPCRequest.self, from: data)
            } catch {
                let err = JSONRPCResponse.failure(id: .null, code: -32700, message: "Parse error: \(error.localizedDescription)")
                writeJSONLine(err, encoder: encoder)
                continue
            }

            // Notifications (no `id`) receive no JSON-RPC response.
            guard let id = request.id else {
                continue
            }

            let response = await dispatch(request: request, id: id, handler: handler)
            writeJSONLine(response, encoder: encoder)
        }
    }

    private static func dispatch(
        request: JSONRPCRequest,
        id: JSONValue,
        handler: E7ToolHandler
    ) async -> JSONRPCResponse {
        switch request.method {
        case "initialize":
            let clientVersion = request.params?.objectValue?["protocolVersion"]?.stringValue ?? "2024-11-05"
            let result: JSONValue = .object([
                "protocolVersion": .string(clientVersion),
                "capabilities": .object([
                    "tools": .object(["listChanged": .bool(false)])
                ]),
                "serverInfo": .object([
                    "name": .string("e7-mcp-server"),
                    "version": .string("1.0.0"),
                ]),
            ])
            return .success(id: id, result: result)

        case "ping":
            return .success(id: id, result: .object([:]))

        case "tools/list":
            let tools = handler.toolDefinitions.map { $0.toJSON() }
            return .success(id: id, result: .object(["tools": .array(tools)]))

        case "tools/call":
            guard let params = request.params?.objectValue,
                  let name = params["name"]?.stringValue
            else {
                return .failure(id: id, code: -32602, message: "Invalid params: missing tool name")
            }
            let toolArgs = params["arguments"]?.objectValue ?? [:]
            let result = await handler.callTool(name: name, arguments: toolArgs)
            return .success(id: id, result: result.toJSON())

        default:
            return .failure(id: id, code: -32601, message: "Method not found: \(request.method)")
        }
    }

    private static func writeJSONLine<T: Encodable>(_ value: T, encoder: JSONEncoder) {
        do {
            var data = try encoder.encode(value)
            data.append(0x0A) // newline
            FileHandle.standardOutput.write(data)
        } catch {
            logStderr("Failed to encode response: \(error)")
        }
    }

    private static func logStderr(_ message: String) {
        if let data = "[E7MCPServer] \(message)\n".data(using: .utf8) {
            FileHandle.standardError.write(data)
        }
    }
}
