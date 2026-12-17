import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import DroidHUDCore

func fixtureData(_ name: String, in folder: String) throws -> Data {
    guard let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures/\(folder)") else {
        throw NSError(domain: "fixture", code: 1, userInfo: [NSLocalizedDescriptionKey: "missing fixture \(folder)/\(name)"])
    }
    return try Data(contentsOf: url)
}

func fixtureNames(in folder: String) -> [String] {
    guard let dir = Bundle.module.url(forResource: "Fixtures/\(folder)", withExtension: nil),
          let files = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return [] }
    return files.filter { $0.hasSuffix(".json") }.map { String($0.dropLast(5)) }.sorted()
}

/// The method, path and parameters of every operation in Factory's OpenAPI spec, read from
/// `Fixtures/contract/operations.json` (regenerate with `Tests/tools/contract_fixtures.py`).
struct OpenAPIIndex: Sendable {
    struct Parameter: Decodable, Sendable {
        var name: String
        var `in`: String
        var required: Bool
        var type: String?
        var format: String?
        var `enum`: [JSONValue]?
        var pattern: String?
    }

    struct Operation: Decodable, Sendable {
        var operationId: String
        var method: String
        var path: String
        var parameters: [Parameter]

        var templateSegments: [Substring] { path.split(separator: "/") }
    }

    let operations: [Operation]

    static let shared: OpenAPIIndex = {
        struct File: Decodable { var operations: [Operation] }
        let data = try! fixtureData("operations", in: "contract")
        return OpenAPIIndex(operations: try! JSONDecoder().decode(File.self, from: data).operations)
    }()

    /// The documented operation a request hits. Literal segments win over `{params}`, as
    /// routers resolve `/computers/providers` before `/computers/{computerId}`.
    func match(method: String, percentEncodedPath: String) -> (Operation, [String: String])? {
        let segments = percentEncodedPath.split(separator: "/")
        var best: (op: Operation, params: [String: String], literals: Int)?
        for op in operations where op.method == method.uppercased() {
            let tpl = op.templateSegments
            guard tpl.count == segments.count else { continue }
            var params: [String: String] = [:]
            var literals = 0
            var ok = true
            for (t, s) in zip(tpl, segments) {
                if t.hasPrefix("{") && t.hasSuffix("}") {
                    params[String(t.dropFirst().dropLast())] = String(s).removingPercentEncoding ?? String(s)
                } else if t == s {
                    literals += 1
                } else { ok = false; break }
            }
            if ok && literals > (best?.literals ?? -1) { best = (op, params, literals) }
        }
        return best.map { ($0.op, $0.params) }
    }

    /// Problems with a request against the spec; empty when it is a documented call.
    func violations(of request: URLRequest) -> [String] {
        guard let url = request.url, let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return ["no URL"] }
        let method = request.httpMethod ?? "GET"
        guard let (op, pathParams) = match(method: method, percentEncodedPath: comps.percentEncodedPath) else {
            return ["\(method) \(comps.percentEncodedPath) is not a documented operation"]
        }
        var out: [String] = []
        let where_ = "\(op.operationId)"
        for (name, value) in pathParams where value.isEmpty || value.contains("/") && name != "repoUrl" {
            out.append("\(where_): path parameter \(name) is \"\(value)\"")
        }
        let query = comps.queryItems ?? []
        let documented = Dictionary(op.parameters.filter { $0.in == "query" }.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        for item in query {
            guard let p = documented[item.name] else { out.append("\(where_): undocumented query parameter \(item.name)"); continue }
            out.append(contentsOf: check(item.value ?? "", against: p).map { "\(where_): \(item.name) \($0)" })
        }
        for p in documented.values where p.required && !query.contains(where: { $0.name == p.name }) {
            out.append("\(where_): missing required query parameter \(p.name)")
        }
        for p in op.parameters where p.in == "header" && p.required && request.value(forHTTPHeaderField: p.name) == nil {
            out.append("\(where_): missing required header \(p.name)")
        }
        return out
    }

    private func check(_ value: String, against p: Parameter) -> [String] {
        var out: [String] = []
        if let allowed = p.enum?.compactMap(\.stringValue), !allowed.isEmpty, !allowed.contains(value) {
            out.append("value \(value) is not one of \(allowed)")
        }
        switch p.type {
        case "integer"? where Int(value) == nil: out.append("value \(value) is not an integer")
        case "number"? where Double(value) == nil: out.append("value \(value) is not a number")
        case "boolean"? where !["true", "false"].contains(value): out.append("value \(value) is not a boolean")
        default: break
        }
        if p.format == "date-time" {
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let g = ISO8601DateFormatter()
            if f.date(from: value) == nil && g.date(from: value) == nil { out.append("value \(value) is not an ISO 8601 date-time") }
        }
        if let pattern = p.pattern, value.range(of: pattern, options: .regularExpression) == nil {
            out.append("value \(value) does not match \(pattern)")
        }
        return out
    }
}
