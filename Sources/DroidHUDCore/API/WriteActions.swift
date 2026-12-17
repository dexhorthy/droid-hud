import Foundation

/// The Factory API calls that change something. Each maps to a documented endpoint in the
/// public OpenAPI spec; nothing else in the app writes to Factory.
public enum WriteAction: String, CaseIterable, Sendable {
    case answerPrompt
    case sendMessage
    case interrupt

    public var endpoint: String {
        switch self {
        case .answerPrompt: return "POST /api/v0/sessions/{sessionId}/elicitations/{requestId}"
        case .sendMessage: return "POST /api/v0/sessions/{sessionId}/messages"
        case .interrupt: return "POST /api/v0/sessions/{sessionId}/interrupt"
        }
    }

    public var label: String {
        switch self {
        case .answerPrompt: return "Answering prompts"
        case .sendMessage: return "Sending messages"
        case .interrupt: return "Interrupting droids"
        }
    }

    /// The spec marks these as enabled for selected organizations only.
    public var isOrgGated: Bool { self == .sendMessage || self == .interrupt }
}

/// Why a write failed, phrased so the UI can fall back honestly instead of pretending.
public enum WriteFailure: Equatable, Sendable {
    /// 403: the key or org can't do this through the API. Do it in Factory instead.
    case notAllowed(String)
    /// 404: the session or prompt no longer exists.
    case gone
    /// 409: the prompt was already answered, or the session can't take input right now.
    case conflict
    /// Anything else: network, rate limit, server error.
    case other(String)

    public init(_ error: APIError) {
        switch error {
        case .forbidden(let m): self = .notAllowed(m)
        case .notFound: self = .gone
        case .server(let status, _) where status == 409: self = .conflict
        default: self = .other(error.description)
        }
    }

    /// Whether the right next step is to open the session in Factory.
    public var shouldOpenInFactory: Bool {
        switch self {
        case .notAllowed, .conflict: return true
        case .gone, .other: return false
        }
    }

    public func message(for action: WriteAction) -> String {
        switch self {
        case .notAllowed:
            return action.isOrgGated
                ? "\(action.label) through the API isn't enabled for this account. Opening it in Factory instead."
                : "This key can't do that. Opening it in Factory instead."
        case .gone:
            return action == .answerPrompt ? "That prompt is no longer pending." : "That session no longer exists."
        case .conflict:
            return action == .answerPrompt
                ? "That prompt was already answered or changed. Opening it in Factory."
                : "The droid can't take that right now. Opening it in Factory."
        case .other(let m):
            return m
        }
    }
}

extension PermissionOption {
    /// Options the answer endpoint refuses: persistent "always" grants, edit, and new-session
    /// variants. The API should never list them, but older servers might.
    public var isAcceptedByAPI: Bool {
        let refused = ["proceed_always", "proceed_always_file", "proceed_always_tools", "proceed_always_server", "proceed_edit"]
        return !refused.contains(value) && !value.hasPrefix("proceed_new_session")
    }
}

extension PermissionRequest {
    /// The options the HUD offers as buttons. Everything else is left to Factory.
    public var answerableOptions: [PermissionOption] { options.filter(\.isAcceptedByAPI) }
    /// True when some listed option can only be chosen in Factory.
    public var hasOptionsOnlyInFactory: Bool { answerableOptions.count < options.count }
}

extension AskUserRequest {
    /// Splits one line of CLI input into one answer per question. A single question takes the
    /// whole text; several questions need answers separated by "|". A number picks that option.
    public func answers(fromLine text: String) -> [ElicitationAnswerItem]? {
        let parts = questions.count == 1 ? [text] : text.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == questions.count, parts.allSatisfy({ !$0.isEmpty }) else { return nil }
        return zip(questions, parts).map { q, part in
            let picked = Int(part).flatMap { n in q.options.indices.contains(n - 1) ? q.options[n - 1] : nil } ?? part
            return ElicitationAnswerItem(index: q.index, question: q.question, answer: picked)
        }
    }
}
