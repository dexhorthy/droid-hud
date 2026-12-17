import Foundation

public struct ContentBlock: Codable, Hashable, Sendable {
    public var type: String
    public var text: String?
    public var name: String?
    public var id: String?
    public init(type: String, text: String? = nil, name: String? = nil, id: String? = nil) {
        self.type = type; self.text = text; self.name = name; self.id = id
    }
}

public struct SessionMessage: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var role: String
    public var content: [ContentBlock]
    public var createdAt: EpochMillis
    public var updatedAt: EpochMillis?
    public var parentId: String?
    public var seq: Int?
    public var modelId: String?
    public var reasoningEffort: String?
    public var userMessageSource: String?

    public init(id: String, role: String, content: [ContentBlock], createdAt: EpochMillis, modelId: String? = nil, seq: Int? = nil) {
        self.id = id; self.role = role; self.content = content; self.createdAt = createdAt; self.modelId = modelId; self.seq = seq
    }

    /// Plain text of the message, joining its text blocks and naming tool calls.
    public var plainText: String {
        content.compactMap { block -> String? in
            switch block.type {
            case "text": return block.text
            case "tool_use": return block.name.map { "⚙︎ \($0)" }
            case "tool_result": return nil
            default: return block.text
            }
        }
        .filter { !$0.isEmpty }
        .joined(separator: "\n")
    }

    public var isToolResultOnly: Bool { !content.isEmpty && content.allSatisfy { $0.type == "tool_result" } }
}

public struct MessageList: Codable, Sendable {
    public var messages: [SessionMessage]
    public var pagination: Pagination?
}

public struct PostMessageRequest: Codable, Sendable {
    public var text: String
    public init(text: String) { self.text = text }
}

public struct PostMessageResponse: Codable, Sendable {
    public var messageId: String
    public var status: SessionStatus
}

public struct InterruptResponse: Codable, Sendable {
    public var status: SessionStatus
}

public struct SearchRequest: Codable, Sendable {
    public var query: String
    public var limit: Int?
    public var updatedAfter: EpochMillis?
    public init(query: String, limit: Int? = nil, updatedAfter: EpochMillis? = nil) {
        self.query = query; self.limit = limit; self.updatedAfter = updatedAfter
    }
}

public struct SearchHit: Codable, Hashable, Sendable {
    public var messageId: String
    public var snippet: String
}

public struct SearchSessionResult: Codable, Hashable, Sendable, Identifiable {
    public var sessionId: String
    public var updatedAt: EpochMillis
    public var hits: [SearchHit]
    public var id: String { sessionId }
}

public struct SearchResponse: Codable, Sendable {
    public var sessions: [SearchSessionResult]
}
