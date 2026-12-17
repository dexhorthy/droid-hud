import Foundation

/// The steps of the first-run window, in order.
public enum OnboardingStep: Int, CaseIterable, Codable, Sendable, Comparable {
    case welcome, apiKey, connection, theme, placement

    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    public var title: String {
        switch self {
        case .welcome: return "Welcome to Droid HUD"
        case .apiKey: return "Connect your Factory account"
        case .connection: return "Check the connection"
        case .theme: return "Pick a look"
        case .placement: return "Place the HUD"
        }
    }

    /// Short name for the step indicator.
    public var shortName: String {
        switch self {
        case .welcome: return "Welcome"
        case .apiKey: return "API key"
        case .connection: return "Connection"
        case .theme: return "Theme"
        case .placement: return "Position"
        }
    }

    /// "Step 2 of 5".
    public var progressLabel: String { "Step \(rawValue + 1) of \(Self.allCases.count)" }

    /// Accepts the names used by `--onboarding-step` and `droidhud://` style strings.
    public init?(name: String) {
        switch name.lowercased() {
        case "welcome": self = .welcome
        case "key", "apikey", "api-key": self = .apiKey
        case "connection", "test", "doctor": self = .connection
        case "theme", "look": self = .theme
        case "placement", "position", "hud", "hotkey": self = .placement
        default: return nil
        }
    }
}

/// Navigation rules for the first-run window. Holds no key material: the window keeps the
/// pasted key in its own text field and only tells the flow whether a usable key exists.
public struct OnboardingFlow: Equatable, Sendable {
    public private(set) var step: OnboardingStep
    /// A key is saved in the Keychain or found in the environment or config file.
    public var hasKey: Bool
    /// Result of the last connection test, if one ran for the current key.
    public var verdict: ConnectionVerdict?

    public init(step: OnboardingStep = .welcome, hasKey: Bool = false, verdict: ConnectionVerdict? = nil) {
        self.step = step
        self.hasKey = hasKey
        self.verdict = verdict
    }

    public var isFirst: Bool { step == .welcome }
    public var isLast: Bool { step == OnboardingStep.allCases.last }

    /// Whether the primary button may move on from the current step.
    public var canAdvance: Bool {
        switch step {
        case .welcome, .theme, .placement: return true
        case .apiKey: return hasKey
        case .connection: return verdict?.allowsContinue ?? false
        }
    }

    public var primaryLabel: String {
        switch step {
        case .welcome: return "Get started"
        case .apiKey: return "Continue"
        case .connection: return verdict?.status == .ok ? "Continue" : "Continue anyway"
        case .theme: return "Continue"
        case .placement: return "Finish"
        }
    }

    /// Moves forward one step. Returns false when the current step isn't satisfied or this is the last step.
    @discardableResult
    public mutating func advance() -> Bool {
        guard canAdvance, let next = OnboardingStep(rawValue: step.rawValue + 1) else { return false }
        step = next
        return true
    }

    @discardableResult
    public mutating func back() -> Bool {
        guard let prev = OnboardingStep(rawValue: step.rawValue - 1) else { return false }
        step = prev
        return true
    }

    /// Jumps to a step, but never past the key and connection steps while they're unsatisfied.
    public mutating func go(to target: OnboardingStep) {
        if target > .apiKey && !hasKey { step = .apiKey; return }
        if target > .connection && !(verdict?.allowsContinue ?? false) { step = .connection; return }
        step = target
    }

    /// Records a new key (or its removal); any earlier test result no longer applies.
    public mutating func keyChanged(hasKey: Bool) {
        self.hasKey = hasKey
        verdict = nil
    }
}

/// When the first-run window opens on its own.
public enum OnboardingPolicy {
    /// - Parameters:
    ///   - completed: the user finished or skipped onboarding before.
    ///   - isFirstLaunch: no settings were saved before this launch.
    ///   - hasKey: a key resolves from the Keychain, environment or config file.
    ///   - demoMode: the app is showing simulated droids.
    public static func shouldShow(completed: Bool, isFirstLaunch: Bool, hasKey: Bool, demoMode: Bool) -> Bool {
        if completed { return false }
        if isFirstLaunch { return true }
        // Someone upgrading from a build without onboarding who is already set up, or exploring
        // demo mode, doesn't need a welcome. Someone still without a key does.
        if demoMode { return false }
        return !hasKey
    }

    /// Whether a pasted key should be written to the Keychain after testing it. A key Factory
    /// rejected is not saved; a key that couldn't be checked (offline, Factory down) is.
    public static func shouldSave(after verdict: ConnectionVerdict) -> Bool {
        verdict.problem != .rejectedKey && verdict.problem != .missingKey
    }
}

/// The outcome of the doctor checks, boiled down to one sentence and one next step.
public struct ConnectionVerdict: Equatable, Sendable {
    public enum Problem: String, Equatable, Sendable {
        case missingKey, rejectedKey, rateLimited, offline, serverTrouble, limitedAccess, slow, unexpected
    }

    public enum NextAction: String, Equatable, Sendable {
        /// Paste a key into the field.
        case pasteKey
        /// Open Factory's API keys page to create a new key.
        case createKey
        /// Run the checks again.
        case retry
        /// Nothing to fix; move on.
        case `continue`
    }

    public var status: DiagnosticCheck.Status
    public var problem: Problem?
    public var headline: String
    public var detail: String
    public var action: NextAction
    /// The user can move past the connection step. False only when the key itself is the problem.
    public var allowsContinue: Bool
    public var passed: Int
    public var total: Int

    public var actionLabel: String {
        switch action {
        case .pasteKey: return "Paste a key"
        case .createKey: return "Create a key in Factory"
        case .retry: return "Test again"
        case .continue: return "Continue"
        }
    }

    /// Summarises `Diagnostics.run` results. Errors are classified by the API error each check
    /// carries, most fundamental first: no key, rejected key, offline, rate limit, server, access.
    public static func from(_ checks: [DiagnosticCheck], now: Date = Date()) -> ConnectionVerdict {
        let total = checks.count
        let passed = checks.filter { $0.status == .ok }.count
        let errors = checks.compactMap(\.error)
        func v(_ status: DiagnosticCheck.Status, _ problem: Problem?, _ headline: String, _ detail: String,
               _ action: NextAction, continues: Bool) -> ConnectionVerdict {
            ConnectionVerdict(status: status, problem: problem, headline: headline, detail: detail, action: action,
                              allowsContinue: continues, passed: passed, total: total)
        }

        if checks.isEmpty || errors.contains(.missingAPIKey) {
            return v(.fail, .missingKey, "There's no API key to test yet.",
                     "Paste a Factory API key on the previous step.", .pasteKey, continues: false)
        }
        if errors.contains(.unauthorized) {
            return v(.fail, .rejectedKey, "Factory didn't accept this key (401).",
                     "It may be mistyped, revoked or from another org. Copy it again or create a new one. It wasn't saved.",
                     .createKey, continues: false)
        }
        if errors.contains(where: { if case .transport = $0 { return true }; return false }) {
            return v(.fail, .offline, "Droid HUD can't reach Factory.",
                     "Check your internet connection or VPN, then test again. The key is saved, and the HUD keeps retrying on its own.",
                     .retry, continues: true)
        }
        if let wait = errors.lazy.compactMap({ e -> TimeInterval?? in
            if case .rateLimited(let r) = e { return .some(r) }
            return nil
        }).first {
            let when = wait.map { "in about \(HUDFormat.shortAge($0))" } ?? "in a minute"
            return v(.warn, .rateLimited, "The key works, but Factory is rate-limiting it right now.",
                     "Some checks were turned away. Test again \(when), or continue; the HUD backs off and catches up.",
                     .retry, continues: true)
        }
        if let status = errors.lazy.compactMap({ e -> Int? in
            if case .server(let s, _) = e { return s }
            return nil
        }).first {
            return v(.fail, .serverTrouble, "Factory answered with an error (\(status)).",
                     "This is usually brief. Test again in a minute, or continue and the HUD will retry.",
                     .retry, continues: true)
        }
        let forbidden = checks.filter { if case .forbidden? = $0.error { return true }; return false }.map(\.name)
        if !forbidden.isEmpty {
            return v(.warn, .limitedAccess, "Connected, with limited access.",
                     "This key can't read \(joined(forbidden.map { $0.lowercased() })). Those parts of the HUD stay empty.",
                     .continue, continues: true)
        }
        if checks.contains(where: { $0.status == .fail }) {
            let names = checks.filter { $0.status == .fail }.map(\.name)
            return v(.warn, .unexpected, "Connected, but some checks failed.",
                     "\(joined(names)) didn't come back as expected. Test again, or continue.",
                     .retry, continues: true)
        }
        if checks.contains(where: { $0.status == .warn }) {
            return v(.warn, .slow, "Connected, but Factory is answering slowly.",
                     "Everything works; updates may lag a little.", .continue, continues: true)
        }
        return v(.ok, nil, "Connected to Factory.", "All \(total) checks passed.", .continue, continues: true)
    }

    /// "a", "a and b", "a, b and c".
    static func joined(_ items: [String]) -> String {
        guard items.count > 1 else { return items.first ?? "" }
        return items.dropLast().joined(separator: ", ") + " and " + items.last!
    }
}
