import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import DroidHUDCore

final class WriteActionTests: XCTestCase {
    func testEveryWriteActionMapsToADocumentedEndpoint() throws {
        // The spec copy lives outside the repo; check it when present, and always check the shape.
        for action in WriteAction.allCases {
            XCTAssertTrue(action.endpoint.hasPrefix("POST /api/v0/sessions/{sessionId}/"), action.endpoint)
        }
        let specURL = URL(fileURLWithPath: "/tmp/factory-openapi.json")
        guard let data = try? Data(contentsOf: specURL),
              let spec = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let paths = spec["paths"] as? [String: [String: Any]] else { return }
        for action in WriteAction.allCases {
            let parts = action.endpoint.split(separator: " ")
            XCTAssertNotNil(paths[String(parts[1])]?[parts[0].lowercased()], "\(action) is not in the spec")
        }
    }

    func testFailuresMapToHonestFallbacks() {
        XCTAssertEqual(WriteFailure(.forbidden("nope")), .notAllowed("nope"))
        XCTAssertTrue(WriteFailure(.forbidden("x")).shouldOpenInFactory)
        XCTAssertEqual(WriteFailure(.notFound("/x")), .gone)
        XCTAssertFalse(WriteFailure.gone.shouldOpenInFactory)
        XCTAssertEqual(WriteFailure(.server(status: 409, message: "busy")), .conflict)
        XCTAssertEqual(WriteFailure(.server(status: 500, message: "boom")), .other("Server error 500: boom"))
        XCTAssertTrue(WriteFailure.notAllowed("").message(for: .sendMessage).contains("isn't enabled for this account"))
        XCTAssertTrue(WriteFailure.conflict.message(for: .answerPrompt).contains("already answered"))
    }

    func testRefusedOptionsAreNotOfferedAsButtons() {
        let p = PermissionRequest(requestId: "r", toolUses: [], options: [
            PermissionOption(label: "Allow once", value: "proceed_once"),
            PermissionOption(label: "Always", value: "proceed_always"),
            PermissionOption(label: "New session", value: "proceed_new_session_low"),
            PermissionOption(label: "Auto-run low", value: "proceed_auto_run_low"),
            PermissionOption(label: "Deny", value: "cancel"),
        ], associatedSessionIds: nil)
        XCTAssertEqual(p.answerableOptions.map(\.value), ["proceed_once", "proceed_auto_run_low", "cancel"])
        XCTAssertTrue(p.hasOptionsOnlyInFactory)
        XCTAssertEqual(p.allowOnceOption?.value, "proceed_once")
        let noOnce = PermissionRequest(requestId: "r", toolUses: [], options: [
            PermissionOption(label: "Edit", value: "proceed_edit"),
            PermissionOption(label: "Auto-run", value: "proceed_auto_run_high"),
            PermissionOption(label: "Deny", value: "cancel"),
        ], associatedSessionIds: nil)
        XCTAssertNil(noOnce.allowOnceOption, "never pick a refused or broad option as the one-click yes")
    }

    func testAnswersFromOneLine() {
        let one = AskUserRequest(requestId: "a", questions: [AskUserQuestion(index: 0, topic: "t", question: "Which?", options: ["A", "B"])])
        XCTAssertEqual(one.answers(fromLine: "2")?.map(\.answer), ["B"])
        XCTAssertEqual(one.answers(fromLine: "staging | prod")?.map(\.answer), ["staging | prod"])
        let two = AskUserRequest(requestId: "a", questions: [AskUserQuestion(index: 0, topic: "t", question: "Q1", options: ["A", "B"]),
                                                             AskUserQuestion(index: 1, topic: "t", question: "Q2", options: [])])
        XCTAssertNil(two.answers(fromLine: "1"))
        XCTAssertEqual(two.answers(fromLine: "1 | ship it")?.map(\.answer), ["A", "ship it"])
        XCTAssertEqual(two.answers(fromLine: "1 | ship it")?.map(\.index), [0, 1])
    }

    func testInterruptSendsNoBody() async throws {
        final class Capture: HTTPTransport, @unchecked Sendable {
            var request: URLRequest?
            func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
                self.request = request
                return (Data(#"{"status":"idle"}"#.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
        }
        let capture = Capture()
        let client = FactoryClient(credentials: APICredentials(apiKey: "test-key"), transport: capture)
        _ = try await client.interrupt("s1")
        XCTAssertEqual(capture.request?.httpMethod, "POST")
        XCTAssertNil(capture.request?.httpBody)
        XCTAssertTrue(capture.request?.url?.path.hasSuffix("/api/v0/sessions/s1/interrupt") ?? false)
    }

    func testDemoRejectsWhatTheRealAPIRejects() async throws {
        let world = DemoWorld(seed: 3)
        let client = DemoTransport.client(world: world)
        let snap = try await SnapshotLoader(client: client).load(includeFleet: false, previous: nil)
        guard let s = snap.sessions.first(where: { $0.attention?.kind == .permission }),
              case .permission(let p)? = try await client.elicitations(of: s.id).first else { return XCTFail("no permission prompt") }
        XCTAssertFalse(p.hasOptionsOnlyInFactory, "demo should only list options the API accepts")
        do {
            _ = try await client.answer(session: s.id, requestId: p.requestId, with: .option("proceed_always"))
            XCTFail("expected 400")
        } catch let e as APIError {
            if case .server(400, _) = e {} else { XCTFail("\(e)") }
        }
        _ = try await client.answer(session: s.id, requestId: p.requestId, with: .option("proceed_once"))
    }
}
