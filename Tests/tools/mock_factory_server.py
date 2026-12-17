#!/usr/bin/env python3
"""A local mock of the Factory API over real HTTP, for end-to-end CLI tests.

    python3 Tests/tools/mock_factory_server.py [--port 0] [--port-file PATH] [--empty]

Routes every request by the documented operation it matches in
Fixtures/contract/operations.json. Replies with the scrubbed live capture for that
operation when there is one (Fixtures/live), otherwise with the synthetic body built
from the spec (Fixtures/contract/<operationId>.full.json). Requests that match no
documented operation, or send undocumented query parameters, get a 404/400 and are
listed at GET /__violations, so a test can fail on them.

`X-Mock-Fault: 429` (or 500, 503) on a request makes the server answer with that
status, which lets a test check error handling without a real outage. A client that
can't add headers (the CLI) can arm faults instead: POST /__fault with
{"status": 503, "count": 2, "path": "/api/v0/sessions"} fails the next 2 requests whose
path starts with "path" (any path when omitted; count -1, the default, means until
cleared). A 429 carries "Retry-After: 7" unless the spec sets "retry_after".
POST /__fault with {} clears it. GET /__requests lists the requests seen so far.
"""
import argparse
import json
import os
import re
import sys
import threading
import urllib.parse
from email.utils import formatdate
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))
FIXTURES = os.path.join(HERE, "..", "DroidHUDCoreTests", "Fixtures")

LIVE = {
    "listSessions": "sessions", "listHomeWorkstreams": "workstreams_home", "listWorkstreams": "workstreams",
    "getSession": "session_detail", "listChildSessions": "children", "getMessages": "messages",
    "listSessionElicitations": "elicitations", "listAutomations": "automations", "getAutomation": "automation_detail",
    "listAutomationRuns": "automation_runs", "listAutomationRunAlerts": "automation_run_alerts",
    "getAutomationRunStats": "run_stats", "getAutomationOrgDefaultTarget": "automation_default_target",
    "listComputers": "computers", "listAvailableComputerProviders": "computer_providers",
    "listEnvironments": "environments", "listReadinessReports": "readiness_reports", "listWikiRuns": "wiki_runs",
    "getBillingTokenLimits": "billing_limits", "getWhoami": "whoami", "getHealth": "health",
}


def load(path):
    with open(path) as f:
        return json.load(f)


OPS = load(os.path.join(FIXTURES, "contract", "operations.json"))["operations"]
VIOLATIONS = []
REQUESTS = []
FAULT = {}
LOCK = threading.Lock()


def take_fault(path):
    with LOCK:
        if not FAULT or not path.startswith(FAULT.get("path", "")):
            return None
        status, retry_after = int(FAULT["status"]), FAULT.get("retry_after")
        count = int(FAULT.get("count", -1))
        if count > 0:
            FAULT["count"] = count - 1
            if count == 1:
                FAULT.clear()
        return status, retry_after


def match(method, raw_path):
    segs = [s for s in raw_path.split("/") if s]
    best = None
    for op in OPS:
        if op["method"] != method:
            continue
        tpl = [s for s in op["path"].split("/") if s]
        if len(tpl) != len(segs):
            continue
        literals, ok = 0, True
        for t, s in zip(tpl, segs):
            if t.startswith("{"):
                continue
            if t != s:
                ok = False
                break
            literals += 1
        if ok and (best is None or literals > best[1]):
            best = (op, literals)
    return best[0] if best else None


EMPTY = False


def emptied(body):
    """The same response with every top-level list emptied: an account with nothing in it yet."""
    if isinstance(body, list):
        return []
    if isinstance(body, dict):
        return {k: ([] if isinstance(v, list) else v) for k, v in body.items()}
    return body


def body_for(op_id):
    status, body = fixture_for(op_id)
    return (status, emptied(body)) if EMPTY and status == 200 else (status, body)


def fixture_for(op_id):
    if op_id in LIVE:
        p = os.path.join(FIXTURES, "live", LIVE[op_id] + ".json")
        if os.path.exists(p):
            return 200, load(p)
    for suffix in (".full.json", ".full.v1.json"):
        p = os.path.join(FIXTURES, "contract", op_id + suffix)
        if os.path.exists(p):
            return 200, load(p)
    return 404, {"detail": f"mock has no body for {op_id}"}


class Handler(BaseHTTPRequestHandler):
    server_version = "MockFactory/1.0"

    def log_message(self, fmt, *args):
        if os.environ.get("MOCK_VERBOSE"):
            sys.stderr.write("mock: " + fmt % args + "\n")

    def reply(self, status, obj, retry_after=None):
        data = json.dumps(obj).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Date", formatdate(usegmt=True))
        if status == 429:
            self.send_header("Retry-After", retry_after or "7")
        self.end_headers()
        self.wfile.write(data)

    def handle_any(self, method):
        parsed = urllib.parse.urlsplit(self.path)
        if parsed.path == "/__violations":
            with LOCK:
                return self.reply(200, {"violations": list(VIOLATIONS)})
        if parsed.path == "/__requests":
            with LOCK:
                return self.reply(200, {"requests": list(REQUESTS)})
        if parsed.path == "/__fault" and method == "POST":
            length = int(self.headers.get("Content-Length") or 0)
            spec = json.loads(self.rfile.read(length) or b"{}") if length else {}
            with LOCK:
                FAULT.clear()
                FAULT.update(spec)
            return self.reply(200, {"fault": spec})
        with LOCK:
            REQUESTS.append(f"{method} {self.path}")
        if not (self.headers.get("Authorization") or "").startswith("Bearer "):
            return self.reply(401, {"detail": "Missing bearer token"})
        op = match(method, parsed.path)
        if op is None:
            with LOCK:
                VIOLATIONS.append(f"{method} {parsed.path} is not documented")
            return self.reply(404, {"detail": "not documented"})
        documented = {p["name"] for p in op["parameters"] if p["in"] == "query"}
        for name in urllib.parse.parse_qs(parsed.query, keep_blank_values=True):
            if name not in documented:
                with LOCK:
                    VIOLATIONS.append(f"{op['operationId']}: undocumented query parameter {name}")
                return self.reply(400, {"detail": f"unknown query parameter {name}"})
        header = self.headers.get("X-Mock-Fault")
        fault = (int(header), None) if header else take_fault(parsed.path)
        if fault:
            return self.reply(fault[0], {"detail": f"injected {fault[0]}"}, retry_after=fault[1])
        length = int(self.headers.get("Content-Length") or 0)
        if length:
            self.rfile.read(length)
        status, body = body_for(op["operationId"])
        self.reply(status, body)

    def do_GET(self):
        self.handle_any("GET")

    def do_POST(self):
        self.handle_any("POST")

    def do_PATCH(self):
        self.handle_any("PATCH")

    def do_DELETE(self):
        self.handle_any("DELETE")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=0)
    ap.add_argument("--port-file")
    ap.add_argument("--empty", action="store_true", help="answer every list with no items (a brand-new account)")
    args = ap.parse_args()
    global EMPTY
    EMPTY = args.empty
    srv = ThreadingHTTPServer(("127.0.0.1", args.port), Handler)
    port = srv.server_address[1]
    if args.port_file:
        with open(args.port_file, "w") as f:
            f.write(str(port))
    print(f"mock Factory API on http://127.0.0.1:{port}", flush=True)
    srv.serve_forever()


if __name__ == "__main__":
    main()
