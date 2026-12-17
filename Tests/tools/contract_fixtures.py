#!/usr/bin/env python3
"""Regenerates the OpenAPI contract fixtures the Swift tests decode.

    python3 Tests/tools/contract_fixtures.py [path-or-url-to-openapi.json]

For each response the HUD reads it writes two synthetic bodies built from the
published schema: `<operationId>.min.json` (required fields only, nullable required
fields set to null, the first enum value) and `<operationId>.full.json` (every
documented field, the last enum value). Unions get one file per object variant
(`.v1.json`, ...), and a list of a union holds one item per variant. It also writes `operations.json`, the method, path and
parameters of every documented operation, so request-shape tests run offline.
Run it whenever the spec changes and commit the result.
"""
import json
import os
import sys
import urllib.request

SPEC_URL = "https://docs.factory.com/openapi.json"
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "DroidHUDCoreTests", "Fixtures", "contract")

# operationId -> response status to synthesize. Keep in sync with ContractTests.swift.
OPERATIONS = [
    "listSessions", "getSession", "listChildSessions", "getMessages", "searchSessions",
    "listSessionElicitations", "answerSessionElicitation", "postMessage", "interruptSession",
    "listWorkstreams", "listHomeWorkstreams",
    "listComputers", "getComputer", "getComputerByName", "getComputerMetrics", "listAvailableComputerProviders",
    "listAutomations", "getAutomation", "listAutomationRuns", "getAutomationRunStats",
    "listAutomationRunAlerts", "getAutomationOrgDefaultTarget",
    "listReadinessReports", "getReadinessReport",
    "listWikiRuns", "getWikiRun", "listWikiRunHistory",
    "listEnvironments", "getAnalyticsTokens",
    "getWhoami", "getHealth", "getBillingTokenLimits",
]

EPOCH_MS = 1797477576337


def load_spec(src):
    if src and os.path.exists(src):
        with open(src) as f:
            return json.load(f)
    with urllib.request.urlopen(src or SPEC_URL, timeout=60) as r:
        return json.load(r)


class Synth:
    def __init__(self, spec, full):
        self.schemas = spec.get("components", {}).get("schemas", {})
        self.full = full

    def resolve(self, s):
        while isinstance(s, dict) and "$ref" in s:
            s = self.schemas[s["$ref"].split("/")[-1]]
        return s

    def value(self, s, name="", depth=0):
        s = self.resolve(s)
        if depth > 10:
            return None
        if "allOf" in s:
            merged = {"type": "object", "properties": {}, "required": []}
            for part in s["allOf"]:
                p = self.resolve(part)
                merged["properties"].update(p.get("properties", {}))
                merged["required"] += p.get("required", [])
            return self.value(merged, name, depth)
        for key in ("anyOf", "oneOf"):
            if key in s:
                variants = [self.resolve(v) for v in s[key]]
                non_null = [v for v in variants if v.get("type") != "null"] or variants
                return self.value(non_null[0], name, depth)
        if "const" in s:
            return s["const"]
        if "enum" in s:
            vals = [v for v in s["enum"] if v is not None] or [None]
            return vals[-1] if self.full else vals[0]
        t = s.get("type")
        if isinstance(t, list):
            t = next((x for x in t if x != "null"), None)
        if t == "object" or "properties" in s:
            out = {}
            required = set(s.get("required", []))
            for k, v in s.get("properties", {}).items():
                v = self.resolve(v)
                if "not" in v:
                    continue
                if k in required or self.full:
                    if k in required and not self.full and v.get("nullable"):
                        out[k] = None
                    else:
                        out[k] = self.value(v, k, depth + 1)
            return out
        if t == "array":
            if depth > 6:
                return []  # recursive schemas such as wiki page trees
            # A list of a union holds one item per variant, so every variant is decoded.
            return [self.value(v, name, depth + 1) for v in self.variants(s.get("items", {}))]
        if t == "string":
            fmt = s.get("format")
            if fmt == "date-time":
                return "2026-12-17T05:10:32.427Z"
            if fmt == "date" or (s.get("pattern") or "").startswith("^\\d{4}"):
                return "2026-12-17"
            if fmt == "uri" or name.lower().endswith("url"):
                return "https://example.com/" + (name or "x")
            minimum = s.get("minLength", 1)
            base = (name or "value") + "-1"
            return base if len(base) >= minimum else base.ljust(minimum, "x")
        if t == "integer":
            return EPOCH_MS if name.endswith("At") else 3
        if t == "number":
            return EPOCH_MS if name.endswith("At") else 3
        if t == "boolean":
            return True
        return None

    def variants(self, s):
        s = self.resolve(s)
        for key in ("anyOf", "oneOf"):
            if key in s:
                vs = [self.resolve(v) for v in s[key] if self.resolve(v).get("type") != "null"]
                if len(vs) > 1:
                    return vs
        return [s]


def response_schema(op):
    for status in ("200", "201", "202"):
        r = op.get("responses", {}).get(status)
        if r:
            return r.get("content", {}).get("application/json", {}).get("schema")
    return None


def main():
    spec = load_spec(sys.argv[1] if len(sys.argv) > 1 else None)
    os.makedirs(OUT, exist_ok=True)
    for name in os.listdir(OUT):
        if name.endswith(".json"):
            os.remove(os.path.join(OUT, name))
    ops = {}
    index = []
    for path, methods in spec["paths"].items():
        for method, op in methods.items():
            if not isinstance(op, dict) or "operationId" not in op:
                continue
            ops[op["operationId"]] = op
            params = []
            for p in op.get("parameters", []):
                p = Synth(spec, True).resolve(p)
                sch = Synth(spec, True).resolve(p.get("schema", {}))
                entry = {"name": p["name"], "in": p["in"], "required": bool(p.get("required"))}
                for k in ("type", "format", "enum", "pattern"):
                    if k in sch:
                        entry[k] = sch[k]
                params.append(entry)
            index.append({"operationId": op["operationId"], "method": method.upper(), "path": path, "parameters": params})
    index.sort(key=lambda o: (o["path"], o["method"]))
    with open(os.path.join(OUT, "operations.json"), "w") as f:
        json.dump({"info": spec.get("info", {}).get("version"), "operations": index}, f, indent=1, sort_keys=True)
        f.write("\n")
    written = 0
    for op_id in OPERATIONS:
        op = ops.get(op_id)
        if op is None:
            print("missing from spec:", op_id, file=sys.stderr)
            sys.exit(1)
        schema = response_schema(op)
        if schema is None:
            continue
        variants = Synth(spec, True).variants(schema)
        for full in (False, True):
            synth = Synth(spec, full)
            for i, v in enumerate(variants):
                suffix = ("full" if full else "min") + (f".v{i + 1}" if len(variants) > 1 else "")
                with open(os.path.join(OUT, f"{op_id}.{suffix}.json"), "w") as f:
                    json.dump(synth.value(v), f, indent=1, sort_keys=True)
                    f.write("\n")
                written += 1
    print(f"wrote {written} bodies and operations.json ({len(index)} operations) to {os.path.relpath(OUT)}")


if __name__ == "__main__":
    main()
