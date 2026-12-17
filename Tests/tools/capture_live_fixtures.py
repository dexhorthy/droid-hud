#!/usr/bin/env python3
"""Captures read-only responses from the live Factory API as scrubbed test fixtures.

    FACTORY_API_KEY=... python3 Tests/tools/capture_live_fixtures.py

Only GET requests are sent. Every response is scrubbed before it touches disk:
identifiers are replaced with stable fakes (the same real id always maps to the same
fake, so links between files survive), free text becomes `<field>-<n>`, URLs point at
example.com and network details are dropped. Only enum-like fields on an allowlist
keep their values. The key is read from the environment and never written anywhere.
Output: Tests/DroidHUDCoreTests/Fixtures/live/<name>.json (status code in `_status.json`).
"""
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request

BASE = os.environ.get("FACTORY_API_BASE_URL", "https://api.factory.ai").rstrip("/")
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "DroidHUDCoreTests", "Fixtures", "live")

# String values kept as captured: enums and structural markers, never user text.
KEEP = {
    "status", "type", "role", "kind", "triggerType", "schedule", "model", "modelId", "reasoningEffort",
    "interactionMode", "autonomyLevel", "autonomyMode", "access", "providerType", "providerStatus", "band",
    "scope", "outcome", "triggerSource", "executionLocation", "eventType", "overagePreference", "privacyLevel",
    "region", "date", "windowEnd", "timestamp", "confirmationType", "impactLevel", "value", "mediaType",
    "machineType", "trigger", "failureCategory", "failureReason", "lastRunStatus", "creationSource",
    "ownerPrincipalKind", "principalKind", "setupState", "runConfig", "templateId", "state", "action",
    "provider", "source", "preset", "cloudSync", "evidence", "userMessaging", "persona", "showsPosts",
    "startedFromModal", "defaultBranch", "apiProvider", "sessionPrivacy", "lastRunAt", "createdAt", "code", "title_status",
}
# Tag names such as "mission-v2" are structural.
KEEP_IN = {("tags", "name")}
UUID = re.compile(r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", re.I)
ID_KEYS = re.compile(r"(^id$|Id$|_id$|^sessionId$|Ids$)")


class Scrubber:
    def __init__(self):
        self.ids = {}
        self.text = {}

    def fake_id(self, real):
        if real not in self.ids:
            n = len(self.ids) + 1
            if real.startswith("sa_"):
                self.ids[real] = f"sa_fixture{n:04d}"
            elif UUID.match(real):
                self.ids[real] = f"00000000-0000-4000-8000-{n:012d}"
            else:
                self.ids[real] = f"id-fixture-{n:04d}"
        return self.ids[real]

    def fake_text(self, key, real):
        token = (key, real)
        if token not in self.text:
            self.text[token] = f"{key}-{sum(1 for k in self.text if k[0] == key) + 1}"
        return self.text[token]

    def scrub(self, value, key="", parent=""):
        if isinstance(value, dict):
            return {k: self.scrub(v, k, key) for k, v in value.items()}
        if isinstance(value, list):
            return [self.scrub(v, key, parent) for v in value]
        if not isinstance(value, str):
            return value
        if key in ("clientIp",):
            return None
        if key == "deploySha":
            return "0" * 40
        if key == "requestId":
            return "pdx1::fixture"
        if key in KEEP and not UUID.match(value) and not value.startswith("sa_"):
            return value
        if UUID.match(value) or value.startswith("sa_") or ID_KEYS.search(key) or key in ("orgId", "ownerId", "userId"):
            if value == "" or value in ("factory-default", "factory-managed"):
                return value
            return self.fake_id(value)
        if key in KEEP or (parent, key) in KEEP_IN:
            return value
        if value.startswith("http://") or value.startswith("https://"):
            return f"https://example.com/{key or 'link'}/{self.fake_text(key, value).split('-')[-1]}"
        if value == "":
            return value
        return self.fake_text(key, value)


def get(path, key):
    req = urllib.request.Request(BASE + path, headers={"Authorization": "Bearer " + key, "Accept": "application/json",
                                                         "User-Agent": "DroidHUD-fixture-capture"})
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status, json.load(r)
    except urllib.error.HTTPError as e:
        try:
            return e.code, json.load(e)
        except Exception:
            return e.code, {}


def main():
    key = os.environ.get("FACTORY_API_KEY", "").strip()
    if not key:
        sys.exit("FACTORY_API_KEY is not set")
    os.makedirs(OUT, exist_ok=True)
    s = Scrubber()
    raw = {}
    statuses = {}

    def cap(name, path):
        status, body = get(path, key)
        statuses[name] = status
        raw[name] = body
        return status, body

    cap("sessions", "/api/v0/sessions?limit=5&excludeSubagents=true")
    _, page1 = cap("sessions_page1", "/api/v0/sessions?limit=2")
    cursor = (page1.get("pagination") or {}).get("nextCursor")
    if cursor:
        cap("sessions_page2", "/api/v0/sessions?limit=2&cursor=" + urllib.parse.quote(cursor, safe=""))
    _, home = cap("workstreams_home", "/api/v0/sessions/workstreams/home?limit=10")
    cap("workstreams", "/api/v0/sessions/workstreams?limit=10")
    ws = (home.get("workstreams") or [{}])[0].get("sessionId")
    if ws:
        cap("session_detail", f"/api/v0/sessions/{ws}")
        cap("children", f"/api/v0/sessions/{ws}/children?includeAttention=true&includeUsage=true&includePresence=true")
        cap("messages", f"/api/v0/sessions/{ws}/messages?limit=3")
        cap("elicitations", f"/api/v0/sessions/{ws}/elicitations")
    _, autos = cap("automations", "/api/v0/automations")
    auto = (autos.get("automations") or [{}])[0].get("id")
    if auto:
        cap("automation_detail", f"/api/v0/automations/{auto}")
        cap("automation_runs", f"/api/v0/automations/{auto}/runs?limit=5")
        cap("automation_run_alerts", f"/api/v0/automations/{auto}/run-alerts?limit=5")
    cap("run_stats", "/api/v0/automations/run-stats?windowDays=7")
    cap("automation_default_target", "/api/v0/automations/org-default-target")
    cap("computers", "/api/v0/computers")
    cap("computer_providers", "/api/v0/computers/providers")
    cap("environments", "/api/v0/environments")
    cap("readiness_reports", "/api/v0/readiness-reports?limit=5")
    cap("wiki_runs", "/api/v0/wiki")
    cap("billing_limits", "/api/billing/limits")
    cap("whoami", "/api/cli/whoami")
    cap("health", "/api/health")
    cap("error_403_analytics", "/api/v1/analytics/tokens?startDate=2026-12-01&endDate=2026-12-07")
    cap("error_404_session", "/api/v0/sessions/00000000-0000-4000-8000-000000000000")

    for name, body in raw.items():
        if name.startswith("error_"):
            # Error bodies are the API's own wording; keep it so message extraction is tested.
            body = {k: (v if k in ("detail", "title", "code", "status") else s.scrub(v, k)) for k, v in body.items()}
        with open(os.path.join(OUT, name + ".json"), "w") as f:
            json.dump(body if name.startswith("error_") else s.scrub(body), f, indent=1, sort_keys=True, ensure_ascii=False)
            f.write("\n")
    with open(os.path.join(OUT, "_status.json"), "w") as f:
        json.dump(statuses, f, indent=1, sort_keys=True)
        f.write("\n")
    for name in sorted(statuses):
        print(f"{statuses[name]}  {name}")


if __name__ == "__main__":
    main()
