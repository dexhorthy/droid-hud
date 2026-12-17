import Foundation

public struct PermissionOption: Codable, Hashable, Sendable {
    public var label: String
    public var value: String
    public init(label: String, value: String) { self.label = label; self.value = value }

    /// Options that grant access beyond this one request. The HUD asks for an extra
    /// confirmation before sending these.
    public var isBroadGrant: Bool {
        value.hasPrefix("proceed_always") || value.hasPrefix("proceed_auto_run")
    }
    public var isCancel: Bool { value == "cancel" }
}

public struct PermissionToolUse: Codable, Hashable, Sendable {
    public struct ToolUse: Codable, Hashable, Sendable {
        public var id: String
        public var name: String
        public var input: [String: JSONValue]?
        public init(id: String, name: String, input: [String: JSONValue]?) { self.id = id; self.name = name; self.input = input }
    }
    public var toolUse: ToolUse
    public var confirmationType: String?
    public var details: [String: JSONValue]?

    public init(toolUse: ToolUse, confirmationType: String?, details: [String: JSONValue]?) {
        self.toolUse = toolUse; self.confirmationType = confirmationType; self.details = details
    }

    /// A one-line description of what the droid wants to do.
    public var summary: String {
        if let cmd = details?["command"]?.stringValue ?? details?["fullCommand"]?.stringValue { return "$ " + cmd }
        if let file = details?["filePath"]?.stringValue {
            let verb = confirmationType.map { $0.replacingOccurrences(of: "_", with: " ") } ?? "edit"
            return "\(verb) \(file)"
        }
        if let tool = details?["toolName"]?.stringValue { return "MCP \(tool)" }
        if let cmd = toolUse.input?["command"]?.stringValue { return "$ " + cmd }
        return toolUse.name
    }

    public var impactLevel: String? { details?["impactLevel"]?.stringValue }
}

public struct PermissionRequest: Codable, Hashable, Sendable {
    public var requestId: String
    public var toolUses: [PermissionToolUse]
    public var options: [PermissionOption]
    public var associatedSessionIds: [String]?

    public init(requestId: String, toolUses: [PermissionToolUse], options: [PermissionOption], associatedSessionIds: [String]? = nil) {
        self.requestId = requestId; self.toolUses = toolUses; self.options = options; self.associatedSessionIds = associatedSessionIds
    }
}

public struct AskUserQuestion: Codable, Hashable, Sendable {
    public var index: Int
    public var topic: String
    public var question: String
    public var options: [String]
    public var optionDescriptions: [String]?
    public var multiSelect: Bool?
    public var context: String?
    public init(index: Int, topic: String, question: String, options: [String], multiSelect: Bool? = nil) {
        self.index = index; self.topic = topic; self.question = question; self.options = options; self.multiSelect = multiSelect
    }
}

public struct AskUserRequest: Codable, Hashable, Sendable {
    public var requestId: String
    public var toolCallId: String?
    public var questions: [AskUserQuestion]
    public var blocking: Bool?

    public init(requestId: String, toolCallId: String? = nil, questions: [AskUserQuestion], blocking: Bool? = nil) {
        self.requestId = requestId; self.toolCallId = toolCallId; self.questions = questions; self.blocking = blocking
    }
}

/// A pending prompt a droid is waiting on: a permission request or an AskUser questionnaire.
public enum Elicitation: Codable, Hashable, Sendable, Identifiable {
    case permission(PermissionRequest)
    case askUser(AskUserRequest)
    case unknown(type: String, requestId: String)

    private enum Keys: String, CodingKey { case type, requestId }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        let type = (try? c.decode(String.self, forKey: .type)) ?? ""
        switch type {
        case "permission": self = .permission(try PermissionRequest(from: decoder))
        case "ask-user": self = .askUser(try AskUserRequest(from: decoder))
        default: self = .unknown(type: type, requestId: (try? c.decode(String.self, forKey: .requestId)) ?? "")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        switch self {
        case .permission(let p):
            try p.encode(to: encoder); try c.encode("permission", forKey: .type)
        case .askUser(let a):
            try a.encode(to: encoder); try c.encode("ask-user", forKey: .type)
        case .unknown(let type, let id):
            try c.encode(type, forKey: .type); try c.encode(id, forKey: .requestId)
        }
    }

    public var id: String { requestId }
    public var requestId: String {
        switch self {
        case .permission(let p): return p.requestId
        case .askUser(let a): return a.requestId
        case .unknown(_, let id): return id
        }
    }

    public var kind: AttentionKind {
        switch self {
        case .permission: return .permission
        case .askUser: return .askUser
        case .unknown: return .unknown
        }
    }

    public var headline: String {
        switch self {
        case .permission(let p): return p.toolUses.first?.summary ?? "Permission requested"
        case .askUser(let a): return a.questions.first?.question ?? "Question"
        case .unknown(let t, _): return "Pending \(t)"
        }
    }
}

public struct ElicitationList: Codable, Sendable {
    public var elicitations: [Elicitation]
}

public struct ElicitationAnswerItem: Codable, Hashable, Sendable {
    public var index: Int
    public var question: String
    public var answer: String
    public init(index: Int, question: String, answer: String) { self.index = index; self.question = question; self.answer = answer }
}

/// The body for `POST /sessions/{id}/elicitations/{requestId}`.
public enum ElicitationAnswer: Encodable, Hashable, Sendable {
    case option(String, comment: String? = nil)
    case answers([ElicitationAnswerItem])
    case cancel

    private enum Keys: String, CodingKey { case selectedOption, comment, answers, cancelled }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        switch self {
        case .option(let value, let comment):
            try c.encode(value, forKey: .selectedOption)
            try c.encodeIfPresent(comment, forKey: .comment)
        case .answers(let items):
            try c.encode(items, forKey: .answers)
        case .cancel:
            try c.encode(true, forKey: .cancelled)
        }
    }
}

public struct ElicitationAnswerResponse: Codable, Sendable {
    public var requestId: String
    public var selectedOption: String?
}
