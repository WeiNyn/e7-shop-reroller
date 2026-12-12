import Foundation

/// Dynamic JSON representation for JSON-RPC 2.0 payloads and MCP tool schemas.
enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let b = try? container.decode(Bool.self) {
            self = .bool(b)
        } else if let i = try? container.decode(Int.self) {
            self = .int(i)
        } else if let d = try? container.decode(Double.self) {
            self = .double(d)
        } else if let s = try? container.decode(String.self) {
            self = .string(s)
        } else if let arr = try? container.decode([JSONValue].self) {
            self = .array(arr)
        } else if let obj = try? container.decode([String: JSONValue].self) {
            self = .object(obj)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null:
            try container.encodeNil()
        case .bool(let b):
            try container.encode(b)
        case .int(let i):
            try container.encode(i)
        case .double(let d):
            try container.encode(d)
        case .string(let s):
            try container.encode(s)
        case .array(let arr):
            try container.encode(arr)
        case .object(let obj):
            try container.encode(obj)
        }
    }

    var objectValue: [String: JSONValue]? {
        if case .object(let obj) = self { return obj }
        return nil
    }

    var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    var boolValue: Bool? {
        if case .bool(let b) = self { return b }
        return nil
    }

    var intValue: Int? {
        switch self {
        case .int(let i): return i
        case .double(let d): return Int(d)
        default: return nil
        }
    }

    var doubleValue: Double? {
        switch self {
        case .double(let d): return d
        case .int(let i): return Double(i)
        default: return nil
        }
    }
}

struct JSONRPCRequest: Decodable, Sendable {
    let jsonrpc: String?
    let id: JSONValue?
    let method: String
    let params: JSONValue?
}

struct JSONRPCErrorObject: Encodable, Sendable {
    let code: Int
    let message: String
}

struct JSONRPCResponse: Encodable, Sendable {
    let jsonrpc: String = "2.0"
    let id: JSONValue
    let result: JSONValue?
    let error: JSONRPCErrorObject?

    static func success(id: JSONValue, result: JSONValue) -> JSONRPCResponse {
        JSONRPCResponse(id: id, result: result, error: nil)
    }

    static func failure(id: JSONValue, code: Int, message: String) -> JSONRPCResponse {
        JSONRPCResponse(id: id, result: nil, error: JSONRPCErrorObject(code: code, message: message))
    }
}

enum MCPContent: Sendable {
    case text(String)
    case image(base64Data: String, mimeType: String)

    func toJSON() -> JSONValue {
        switch self {
        case .text(let text):
            return .object([
                "type": .string("text"),
                "text": .string(text),
            ])
        case .image(let base64Data, let mimeType):
            return .object([
                "type": .string("image"),
                "data": .string(base64Data),
                "mimeType": .string(mimeType),
            ])
        }
    }
}

struct MCPToolResult: Sendable {
    let content: [MCPContent]
    let isError: Bool

    init(content: [MCPContent], isError: Bool = false) {
        self.content = content
        self.isError = isError
    }

    static func text(_ text: String, isError: Bool = false) -> MCPToolResult {
        MCPToolResult(content: [.text(text)], isError: isError)
    }

    func toJSON() -> JSONValue {
        .object([
            "content": .array(content.map { $0.toJSON() }),
            "isError": .bool(isError),
        ])
    }
}

struct MCPToolDefinition: Sendable {
    let name: String
    let description: String
    let inputSchema: JSONValue

    func toJSON() -> JSONValue {
        .object([
            "name": .string(name),
            "description": .string(description),
            "inputSchema": inputSchema,
        ])
    }
}

/// Shared schema builder helpers to keep MCP tool definitions concise.
enum MCPSchema {
    static func object(
        properties: [String: JSONValue] = [:],
        required: [String] = []
    ) -> JSONValue {
        var dict: [String: JSONValue] = [
            "type": .string("object"),
            "properties": .object(properties),
        ]
        if !required.isEmpty {
            dict["required"] = .array(required.map(JSONValue.string))
        }
        return .object(dict)
    }

    static func string(_ description: String, enumValues: [String]? = nil) -> JSONValue {
        var dict: [String: JSONValue] = [
            "type": .string("string"),
            "description": .string(description),
        ]
        if let enumValues {
            dict["enum"] = .array(enumValues.map(JSONValue.string))
        }
        return .object(dict)
    }

    static func number(_ description: String) -> JSONValue {
        .object([
            "type": .string("number"),
            "description": .string(description),
        ])
    }

    static func integer(_ description: String) -> JSONValue {
        .object([
            "type": .string("integer"),
            "description": .string(description),
        ])
    }

    static func boolean(_ description: String) -> JSONValue {
        .object([
            "type": .string("boolean"),
            "description": .string(description),
        ])
    }

    static func cropRect(_ description: String = "Optional normalized top-left crop rectangle {x, y, width, height} in [0, 1].") -> JSONValue {
        .object([
            "type": .string("object"),
            "description": .string(description),
            "properties": .object([
                "x": number("Left edge [0, 1]"),
                "y": number("Top edge [0, 1]"),
                "width": number("Width [0, 1]"),
                "height": number("Height [0, 1]"),
            ]),
            "required": .array([.string("x"), .string("y"), .string("width"), .string("height")]),
        ])
    }
}
