import Foundation

/// Reads tool calls out of Droid session transcript lines (`~/.factory/sessions/<folder>/<session>.jsonl`).
///
/// Privacy: the decoder below has fields only for the tool name, its id, the time and the path keys, plus
/// the shell command and Script body, which are read here and dropped. A command keeps only its program
/// name (and one known subcommand) after passing `isSafeWord`; a Script keeps only literal absolute paths
/// passed to nested tools. Message text, file contents and tool output are never decoded.
public enum TranscriptParser {
    /// Tool events in one transcript line. Lines without a tool call cost one byte search.
    /// - Parameter cwd: the session's working folder (from `sessionCwd(in:)`), which paths are shown relative to.
    public static func events(in line: Data, sessionId: String, relativizer: PathRelativizer, cwd: String? = nil) -> [ToolEvent] {
        guard line.range(of: toolUseMarker) != nil,
              let dto = try? JSONDecoder().decode(LineDTO.self, from: line),
              dto.type == "message", dto.message?.role == "assistant", let blocks = dto.message?.content else { return [] }
        let time = dto.timestamp.flatMap(parseDate) ?? Date()
        var out: [ToolEvent] = []
        for b in blocks where b.type == "tool_use" {
            guard let name = b.name, isSafeWord(name), let callId = b.id else { continue }
            let id = sessionId + ":" + callId
            let input = b.input
            var program: String?
            if let command = input?.command { program = Self.program(fromCommand: command) }
            let located = input?.anyPath.flatMap { relativizer.locate($0, cwd: cwd) }
            out.append(ToolEvent(id: id, sessionId: sessionId, time: time, tool: name,
                                 repo: located?.repo, path: located?.path, program: program))
            if name == "Script", let script = input?.script {
                for (i, call) in nestedCalls(inScript: script).enumerated() {
                    guard let loc = relativizer.locate(call.path, cwd: cwd) else { continue }
                    out.append(ToolEvent(id: "\(id)#\(i)", sessionId: sessionId, time: time, tool: call.tool,
                                         repo: loc.repo, path: loc.path))
                }
            }
        }
        return out
    }

    /// The working folder a transcript's `session_start` line records, if `line` is that line.
    public static func sessionCwd(in line: Data) -> String? {
        guard line.range(of: sessionStartMarker) != nil,
              let dto = try? JSONDecoder().decode(StartDTO.self, from: line), dto.type == "session_start",
              let cwd = dto.cwd, cwd.hasPrefix("/"), cwd.count <= 1_000 else { return nil }
        return cwd
    }

    // MARK: Commands

    /// Leading words that only set up the real command.
    private static let prefixWords: Set<String> = ["env", "sudo", "time", "exec", "nohup", "command", "builtin", "nice",
                                                   "until", "while", "if", "then", "else", "do", "!"]
    /// Words that start a setup step ending at `&&` or `;` (`cd dir && make`).
    private static let setupWords: Set<String> = ["cd", "export", "source", ".", "set", "trap", "pushd", "for", "done", "fi"]
    /// Programs whose first argument is a subcommand worth showing.
    private static let subcommandTools: Set<String> = [
        "git", "swift", "npm", "pnpm", "yarn", "bun", "cargo", "go", "gh", "docker", "kubectl", "terraform", "uv",
        "make", "xcodebuild", "brew", "droid", "pip", "pip3", "poetry", "deno", "mix", "dotnet", "gradle", "mvn",
    ]
    private static let operators: Set<String> = ["&&", "||", ";", "|", "&"]

    /// The program a shell command runs, and its subcommand for known tools, or nil when it can't be
    /// named safely. Arguments, assignments and anything after the program never come back.
    public static func program(fromCommand command: String) -> String? {
        let firstLine = command.split(whereSeparator: \.isNewline).first {
            let t = $0.trimmingCharacters(in: .whitespaces)
            return !t.isEmpty && !t.hasPrefix("#")
        } ?? ""
        let tokens = shellWords(String(firstLine.prefix(2_000)))
        var i = 0
        while i < tokens.count {
            let t = tokens[i]
            if operators.contains(t) || t == "(" || t == "{" { i += 1; continue }
            if isAssignment(t) || prefixWords.contains(t) { i += 1; continue }
            if setupWords.contains(t) {
                while i < tokens.count && !(tokens[i] == "&&" || tokens[i] == ";") { i += 1 }
                i += 1
                continue
            }
            break
        }
        guard i < tokens.count else { return nil }
        let name = (unquote(tokens[i]) as NSString).lastPathComponent
        guard name.first?.isLetter == true || name.first?.isNumber == true, isSafeWord(name) else { return nil }
        if subcommandTools.contains(name), i + 1 < tokens.count {
            let sub = tokens[i + 1]
            if sub.first?.isLetter == true, sub.allSatisfy({ $0.isLowercase || $0 == "-" }), sub.count <= 16, isSafeWord(sub) {
                return name + " " + sub
            }
        }
        return name
    }

    /// A word may be shown only if it looks like a program name and nothing like a credential.
    public static func isSafeWord(_ w: String) -> Bool {
        guard (1...24).contains(w.count),
              w.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return false }
        let lower = w.lowercased()
        if suspicious.contains(where: lower.contains) { return false }
        return w.filter(\.isNumber).count <= 3
    }

    private static let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._+-")
    private static let suspicious = ["key", "token", "secret", "passw", "auth", "bearer", "cred", "sk-", "ghp_", "gho_", "xox", "session"]

    private static func isAssignment(_ t: String) -> Bool {
        guard let eq = t.firstIndex(of: "="), eq != t.startIndex else { return false }
        return t[..<eq].allSatisfy { $0 == "_" || $0.isLetter || $0.isNumber }
    }

    private static func unquote(_ t: String) -> String {
        t.trimmingCharacters(in: CharacterSet(charactersIn: "'\"`"))
    }

    /// Splits on spaces outside quotes and separates `&&`, `||`, `;`, `|`, `&`, `(`.
    private static func shellWords(_ s: String) -> [String] {
        var words: [String] = []
        var cur = ""
        var quote: Character?
        func flush() { if !cur.isEmpty { words.append(cur); cur = "" } }
        var chars = Array(s)[...]
        while let c = chars.popFirst() {
            if let q = quote {
                cur.append(c)
                if c == q { quote = nil }
                continue
            }
            switch c {
            case "'", "\"", "`": quote = c; cur.append(c)
            case " ", "\t": flush()
            case "&", "|":
                flush()
                if chars.first == c { chars.removeFirst(); words.append(String([c, c])) } else { words.append(String(c)) }
            case ";", "(", ")": flush(); words.append(String(c))
            default: cur.append(c)
            }
        }
        flush()
        return words
    }

    // MARK: Scripts

    private static let nestedPattern: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"tools\.([A-Za-z]+)\(\s*\{[^{}]{0,300}?\b(?:file_path|path|folder|directory_path)\s*:\s*(['"`])(/[^'"`$\n]{1,300})\2"#)

    /// Nested tool calls in a Script body that name a literal absolute path, each path once.
    static func nestedCalls(inScript script: String) -> [(tool: String, path: String)] {
        guard let re = nestedPattern else { return [] }
        let text = String(script.prefix(64 * 1024))
        let ns = text as NSString
        var seen = Set<String>()
        var out: [(String, String)] = []
        for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let tool = ns.substring(with: m.range(at: 1)), path = ns.substring(with: m.range(at: 3))
            guard isSafeWord(tool), seen.insert(path).inserted else { continue }
            out.append((tool, path))
            if out.count >= 20 { break }
        }
        return out
    }

    // MARK: Decoding

    private static let toolUseMarker = Data(#""tool_use""#.utf8)
    private static let sessionStartMarker = Data(#""session_start""#.utf8)

    private struct StartDTO: Decodable {
        let type: String?
        let cwd: String?
    }

    private static let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let whole = ISO8601DateFormatter()

    private static func parseDate(_ s: String) -> Date? {
        fractional.date(from: s) ?? whole.date(from: s)
    }

    private struct LineDTO: Decodable {
        let type: String?
        let timestamp: String?
        let message: MessageDTO?
    }

    private struct MessageDTO: Decodable {
        let role: String?
        let content: [BlockDTO]?
        enum CodingKeys: String, CodingKey { case role, content }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            role = try? c.decode(String.self, forKey: .role)
            content = try? c.decode([BlockDTO].self, forKey: .content)
        }
    }

    private struct BlockDTO: Decodable {
        let type: String?
        let id: String?
        let name: String?
        let input: InputDTO?
        enum CodingKeys: String, CodingKey { case type, id, name, input }
        init(from decoder: Decoder) throws {
            let c = try? decoder.container(keyedBy: CodingKeys.self)
            type = try? c?.decode(String.self, forKey: .type)
            id = try? c?.decode(String.self, forKey: .id)
            name = try? c?.decode(String.self, forKey: .name)
            input = try? c?.decode(InputDTO.self, forKey: .input)
        }
    }

    /// Only these input keys are ever decoded.
    private struct InputDTO: Decodable {
        let file_path: String?
        let path: String?
        let folder: String?
        let directory_path: String?
        let command: String?
        let script: String?
        enum CodingKeys: String, CodingKey { case file_path, path, folder, directory_path, command, script }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            func s(_ k: CodingKeys) -> String? { (try? c.decode(String.self, forKey: k)).flatMap { $0.isEmpty ? nil : $0 } }
            file_path = s(.file_path); path = s(.path); folder = s(.folder); directory_path = s(.directory_path)
            command = s(.command); script = s(.script)
        }
        var anyPath: String? {
            guard let p = file_path ?? path ?? folder ?? directory_path, p.count <= 1_000, !p.contains("\n") else { return nil }
            return p
        }
    }
}
