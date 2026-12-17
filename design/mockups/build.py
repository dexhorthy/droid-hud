#!/usr/bin/env python3
"""Generate Droid HUD design mockups (HTML -> PNG via headless Chrome).

Reads demo-snapshot.json (from `droidhud --demo export json`) and the theme palette in
Sources/DroidHUDCore/Domain/HUDTheme.swift, writes one HTML file per mockup into
design/mockups/html/, then renders each to a 2x PNG next to this script.
Stdlib only. Output is deterministic for a given snapshot.
"""
import html
import json
import math
import os
import re
import shutil
import subprocess
import sys
from datetime import datetime, timezone

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", ".."))
THEME_SWIFT = os.path.join(REPO, "Sources", "DroidHUDCore", "Domain", "HUDTheme.swift")
SNAPSHOT = os.path.join(HERE, "demo-snapshot.json")
HTML_DIR = os.path.join(HERE, "html")
CHROME = shutil.which("google-chrome") or "/usr/bin/google-chrome"
LABEL = "MOCKUP · rendered from demo data, not an app screenshot"

# Single quotes only: these stacks are embedded in style="..." attributes.
UI_FONT = "-apple-system, 'Geist', 'Noto Sans CJK SC', 'DejaVu Sans', sans-serif"
# SwiftUI's .rounded design has no Linux equivalent; Geist is the closest installed face.
ROUNDED_FONT = "'Geist', -apple-system, 'Noto Sans CJK SC', 'DejaVu Sans', sans-serif"
MONO_FONT = "'Geist Mono', 'DejaVu Sans Mono', 'Noto Sans CJK SC', monospace"


# ---------------------------------------------------------------- data

def load_themes():
    src = open(THEME_SWIFT, encoding="utf-8").read()
    themes = {}
    for m in re.finditer(r"static let (\w+) = HUDTheme\((.*?)\)\n", src, re.S):
        body = m.group(2)
        t = {}
        for k, v in re.findall(r'(\w+):\s*("[^"]*"|true|false|[\d.]+)', body):
            if v.startswith('"'):
                t[k] = v.strip('"')
            elif v in ("true", "false"):
                t[k] = v == "true"
            else:
                t[k] = float(v)
        themes[t["id"]] = t
    order = ["midnight", "phosphor", "amber", "synthwave", "factory", "paper"]
    missing = [o for o in order if o not in themes]
    if missing:
        sys.exit(f"could not parse themes {missing} from {THEME_SWIFT}")
    return themes, order


def parse_iso(s):
    return datetime.strptime(s, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc).timestamp()


SNAP = json.load(open(SNAPSHOT, encoding="utf-8"))
THEMES, THEME_ORDER = load_themes()
NOW = parse_iso(SNAP["fetchedAt"])
SESSIONS = SNAP["sessions"]
for _s in SESSIONS:
    _s["_created"] = parse_iso(_s["createdAt"])
    _s["_updated"] = parse_iso(_s["updatedAt"])
BY_TITLE = {s["title"]: s for s in SESSIONS}
WS_BY_ID = {w["id"]: w for w in SNAP["workstreams"]}
STALL_AFTER = 20 * 60  # WatchThresholds.stallAfter default


# ---------------------------------------------------------------- HUDFormat ports

def short_age(sec):
    s = max(0, int(sec))
    if s < 5: return "now"
    if s < 60: return f"{s}s"
    if s < 3600: return f"{s // 60}m"
    if s < 86400: return f"{s // 3600}h"
    if s < 7 * 86400: return f"{s // 86400}d"
    return f"{s // (7 * 86400)}w"


def relative(ts):
    d = NOW - ts
    if d < 0: return "in " + short_age(-d)
    a = short_age(d)
    return "just now" if a == "now" else f"{a} ago"


def clock(sec):
    s = max(0, int(sec))
    if s >= 3600: return f"{s // 3600}:{(s % 3600) // 60:02d}:{s % 60:02d}"
    return f"{s // 60:02d}:{s % 60:02d}"


def duration(sec):
    s = max(0, int(round(sec)))
    if s < 60: return f"{s}s"
    if s < 3600: return f"{s // 60}m {s % 60:02d}s"
    if s < 86400: return f"{s // 3600}h {(s % 3600) // 60:02d}m"
    return f"{s // 86400}d {(s % 86400) // 3600}h"


def compact(v):
    a = abs(v)
    sign = "-" if v < 0 else ""
    def trim(x):
        st = f"{x:.1f}" if x < 10 else f"{x:.0f}"
        return st[:-2] if st.endswith(".0") else st
    if a < 1000: return sign + str(int(round(a)))
    if a < 1e6: return sign + trim(a / 1000) + "k"
    if a < 1e9: return sign + trim(a / 1e6) + "M"
    return sign + trim(a / 1e9) + "B"


def credits(v):
    return "—" if v is None else compact(v) + " cr"


def model(mid):
    if not mid: return None
    m = re.sub(r"-\d{8}$", "", mid.lower())
    if m.startswith("claude-"):
        parts = m[len("claude-"):].split("-")
        return parts[0] if len(parts) == 1 else f"{parts[0]} {'.'.join(parts[1:])}"
    return m


def is_active(s):
    return s["state"] in ("running", "queued", "needsInput")


def elapsed_text(s):
    since = (s.get("attention") or {}).get("since")
    start = since / 1000 if since else s["_created"]
    return clock(NOW - start)


def is_stalled(s):
    return s["state"] == "running" and NOW - s["_updated"] >= STALL_AFTER


def count(state):
    return sum(1 for s in SESSIONS if s["state"] == state)


def hud_order():
    rank = {"needsInput": 0, "running": 1, "queued": 2, "idle": 3, "archived": 4}
    return sorted(SESSIONS, key=lambda s: (rank[s["state"]], -s["_updated"] if s["state"] == "idle" else s["_created"]))


def summary_line():
    n, r, q, i = count("needsInput"), count("running"), count("queued"), count("idle")
    parts = []
    if n: parts.append(f"{n} need{'s' if n == 1 else ''} you")
    if r: parts.append(f"{r} running")
    if q: parts.append(f"{q} queued")
    parts.append(f"{i} idle")
    return " · ".join(parts)


def tool_summary(t):
    d = t.get("details") or {}
    if d.get("command") or d.get("fullCommand"):
        return "$ " + (d.get("command") or d.get("fullCommand"))
    if d.get("filePath"):
        return d["filePath"]
    return (t.get("toolUse") or {}).get("name", "tool")


def history(n=30):
    """ActivityHistory is in-memory only, so synthesize a deterministic last-hour series
    that ends at the snapshot's real counts."""
    end = (count("needsInput"), count("running"), count("queued"))
    pts = []
    for i in range(n):
        f = i / (n - 1)
        run = end[1] - 3 + 3 * f + 1.6 * math.sin(i * 0.55) * (1 - f) + 0.8 * math.sin(i * 1.7)
        need = max(0, end[0] - 1 + round(0.5 + 0.9 * math.sin(i * 0.9 + 1)))
        que = max(0, end[2] + round(1.2 * math.sin(i * 0.4 + 2)))
        if i == n - 1:
            run, need, que = end[1], end[0], end[2]
        pts.append((NOW - (n - 1 - i) * 3600 / (n - 1), max(0, need), max(0, round(run)), que))
    return pts


# ---------------------------------------------------------------- HTML helpers

def esc(s):
    return html.escape(str(s), quote=True)


def rgba(hexs, a=1.0):
    h = hexs.lstrip("#")
    r, g, b = int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)
    return f"rgba({r},{g},{b},{a})"


def state_color(t, state):
    return {"needsInput": t["needsInput"], "running": t["running"], "queued": t["queued"]}.get(state, t["idle"])


ICON_PATHS = {
    "sliders": '<path d="M2 4h7M12 4h2M2 8h2M7 8h7M2 12h9M14 12h0"/><circle cx="10.5" cy="4" r="1.5"/><circle cx="5.5" cy="8" r="1.5"/><circle cx="12.5" cy="12" r="1.5"/>',
    "xmark": '<path d="M4 4l8 8M12 4l-8 8"/>',
    "masks": '<path d="M2.5 3.5c2-1 4.5-1 6 0v4a3 3 0 01-6 0z"/><path d="M7.5 6.5c2-1 4.5-1 6 0v4a3 3 0 01-6 0z" fill="currentColor" fill-opacity=".35"/>',
    "radiowaves": '<circle cx="8" cy="8" r="1.3" fill="currentColor"/><path d="M5.2 5.2a4 4 0 000 5.6M10.8 5.2a4 4 0 010 5.6M3.2 3.2a6.8 6.8 0 000 9.6M12.8 3.2a6.8 6.8 0 010 9.6"/>',
    "terminal": '<rect x="1.5" y="2.5" width="13" height="11" rx="2"/><path d="M4.5 6l2 2-2 2M8 10.5h3.5"/>',
    "bell": '<path d="M4 11V7a4 4 0 018 0v4l1.2 1.5H2.8zM6.5 13.5a1.5 1.5 0 003 0"/>',
    "pr": '<circle cx="4" cy="3.5" r="1.6"/><circle cx="4" cy="12.5" r="1.6"/><circle cx="12" cy="12.5" r="1.6"/><path d="M4 5.1v5.8M12 10.9V6.5a2 2 0 00-2-2H7.5M9 3l-1.5 1.5L9 6"/>',
    "bubbles": '<path d="M2 3.5h8v5H5.5L3 10.5V8.5H2z"/><path d="M11.5 6H14v5h-1v1.8L10.8 11H7.5V10"/>',
    "hourglass": '<path d="M4 2h8M4 14h8M5 2c0 3 3 4 3 6s-3 3-3 6M11 2c0 3-3 4-3 6s3 3 3 6"/>',
    "stack": '<path d="M8 2l6 3-6 3-6-3z" fill="currentColor" fill-opacity=".9"/><path d="M2 8l6 3 6-3M2 11l6 3 6-3"/>',
    "hand": '<path d="M5 8V3.5a1 1 0 012 0V7M7 7V2.5a1 1 0 012 0V7M9 7V3.5a1 1 0 012 0v5M11 8.5V6a1 1 0 012 0v3.5c0 3-2 5-4.5 5S4.5 13 3.6 11.4L2.4 9.2a1 1 0 011.7-1L5 9.5" fill="currentColor" fill-opacity=".9"/>',
    "check-circle": '<circle cx="8" cy="8" r="6.5" fill="currentColor"/><path d="M5 8.2l2 2 4-4.2" stroke="#000" stroke-opacity=".75"/>',
    "play-circle": '<circle cx="8" cy="8" r="6.5" fill="currentColor"/><path d="M6.6 5.4v5.2L10.6 8z" fill="#000" fill-opacity=".7" stroke="none"/>',
    "thumbsup": '<path d="M2 7h2.5v7H2zM4.5 7.5L7 2.5c1.2 0 1.8.8 1.6 2L8.2 6.5H13a1 1 0 011 1.2l-1.2 5.2a1.5 1.5 0 01-1.5 1.1H4.5" fill="currentColor" fill-opacity=".9"/>',
    "sparkles": '<path d="M7 1.5l1.3 3.7L12 6.5 8.3 7.8 7 11.5 5.7 7.8 2 6.5l3.7-1.3z" fill="currentColor"/><path d="M12.5 10l.6 1.4 1.4.6-1.4.6-.6 1.4-.6-1.4-1.4-.6 1.4-.6z" fill="currentColor"/>',
    "clock-check": '<circle cx="7" cy="7" r="5.5"/><path d="M7 4v3l2 1.2"/><circle cx="12" cy="12" r="3.2" fill="currentColor" stroke="none"/><path d="M10.6 12l1 1 1.8-1.9" stroke="#000" stroke-opacity=".7" stroke-width="1.2"/>',
    "clock-excl": '<circle cx="7" cy="7" r="5.5"/><path d="M7 4v3l2 1.2"/><circle cx="12" cy="12" r="3.2" fill="currentColor" stroke="none"/><path d="M12 10.4v2M12 13.6v.1" stroke="#000" stroke-opacity=".7" stroke-width="1.3"/>',
    "desktop": '<rect x="1.5" y="2.5" width="13" height="8.5" rx="1.3"/><path d="M6 14h4M8 11v3"/>',
    "desktop-x": '<rect x="1.5" y="2.5" width="13" height="8.5" rx="1.3"/><path d="M6 14h4M8 11v3M6 5l4 3.5M10 5L6 8.5"/>',
    "wifi": '<path d="M1.5 6a9.5 9.5 0 0113 0M3.8 8.4a6.2 6.2 0 018.4 0M6 10.8a3 3 0 014 0"/><circle cx="8" cy="13" r=".9" fill="currentColor"/>',
    "wifi-slash": '<path d="M1.5 6a9.5 9.5 0 0113 0M3.8 8.4a6.2 6.2 0 018.4 0M6 10.8a3 3 0 014 0M2 2l12 12"/>',
    "paperplane": '<path d="M1.8 7.6L14.2 2 10 14l-2.3-4.8z" fill="currentColor"/><path d="M7.7 9.2L14.2 2" stroke="#000" stroke-opacity=".35"/>',
    "safari": '<circle cx="8" cy="8" r="6.5"/><path d="M10.8 5.2L9 9 5.2 10.8 7 7z" fill="currentColor"/>',
    "pin": '<path d="M6 2h4l-.6 4 2.3 2.2H4.3L6.6 6z" fill="currentColor"/><path d="M8 8.2V14"/>',
    "reply": '<path d="M6.5 3L2 7.3l4.5 4.2V9c3.5 0 5.6.8 7.5 3.8-.5-4.3-2.8-7-7.5-7.3z" fill="currentColor"/>',
    "rect2": '<rect x="1.5" y="4.5" width="9" height="8" rx="1.3"/><path d="M5 4.5V3a1.3 1.3 0 011.3-1.3h7A1.3 1.3 0 0114.5 3v6.3A1.3 1.3 0 0113.2 10.5H10.5"/>',
    "gauge": '<path d="M2.3 11.5a6 6 0 1111.4 0"/><path d="M8 10l3-4"/><circle cx="8" cy="10" r="1.1" fill="currentColor"/><path d="M4 8.2h.1M5.2 5.4h.1M8 4.2h.1M12 8.2h.1"/>',
    "refresh": '<path d="M13 8a5 5 0 11-1.5-3.6M13 2.5v3h-3"/>',
    "gear": '<circle cx="8" cy="8" r="2.2"/><path d="M8 1.5v2M8 12.5v2M1.5 8h2M12.5 8h2M3.4 3.4l1.4 1.4M11.2 11.2l1.4 1.4M3.4 12.6l1.4-1.4M11.2 4.8l1.4-1.4"/><circle cx="8" cy="8" r="4.3"/>',
    "cpu": '<rect x="4" y="4" width="8" height="8" rx="1.2"/><rect x="6.3" y="6.3" width="3.4" height="3.4" fill="currentColor" stroke="none"/><path d="M6 2v2M10 2v2M6 12v2M10 12v2M2 6h2M2 10h2M12 6h2M12 10h2"/>',
    "cycle": '<path d="M13.5 7a5.5 5.5 0 00-10-2.5M2.5 9a5.5 5.5 0 0010 2.5M3.5 2v2.5H6M12.5 14v-2.5H10"/><path d="M8 5.5V8l1.6 1"/>',
    "waveform": '<path d="M1 8h3l1.5-4 3 8L10 6l1 2h4"/>',
    "magnifier": '<circle cx="7" cy="7" r="4.5"/><path d="M10.4 10.4L14 14"/>',
    "filter-circle": '<circle cx="8" cy="8" r="6.5"/><path d="M5 6h6M6 8.2h4M7 10.4h2"/>',
    "filter": '<path d="M2.5 4h11M4.5 8h7M6.5 12h3"/>',
    "bolt": '<path d="M9 1.5L3.5 9H8l-1 5.5L12.5 7H8z" fill="currentColor"/>',
    "bolt-circle": '<circle cx="8" cy="8" r="6.5"/><path d="M8.7 3.6L5.4 8.6h2.8l-.8 3.8 3.3-5h-2.8z" fill="currentColor" stroke="none"/>',
    "calendar": '<rect x="2" y="3" width="12" height="11" rx="1.5"/><path d="M2 6.5h12M5 1.5V4M11 1.5V4"/>',
    "number": '<path d="M6 2l-1.5 12M11.5 2L10 14M2.5 5.5h11M2 10.5h11"/>',
    "seal": '<path d="M8 1.5l1.6 1.2 2-.1.6 1.9 1.6 1.2-.6 1.9.6 1.9-1.6 1.2-.6 1.9-2-.1L8 14.5l-1.6-1.2-2 .1-.6-1.9L2.2 10.3l.6-1.9-.6-1.9 1.6-1.2.6-1.9 2 .1z"/><path d="M5.6 8.2l1.6 1.6 3.2-3.4"/>',
    "excl-bubble": '<path d="M2 3.6A1.6 1.6 0 013.6 2h8.8A1.6 1.6 0 0114 3.6v6A1.6 1.6 0 0112.4 11.2H7L3.6 14v-2.8A1.6 1.6 0 012 9.6z" fill="currentColor"/><path d="M8 4.2v3.4M8 9.1v.1" stroke="#000" stroke-opacity=".7" stroke-width="1.6"/>',
    "lock-shield": '<path d="M8 1.5l5.5 2v4c0 3.4-2.4 6-5.5 7-3.1-1-5.5-3.6-5.5-7v-4z"/>',
    "pencil": '<path d="M3 13l.6-2.8L11 2.8l2.2 2.2-7.4 7.4z"/>',
    "chevron-down": '<path d="M4 6l4 4 4-4"/>',
    "chevron-right": '<path d="M6 4l4 4-4 4"/>',
    "sidebar": '<rect x="1.5" y="2.5" width="13" height="11" rx="2"/><path d="M6 2.5v11"/>',
    "share": '<path d="M8 1.8v8.4M5 4.6L8 1.8l3 2.8M4.5 7H3.5v7h9V7h-1"/>',
    "battery": '<rect x="1" y="4.5" width="12.5" height="7" rx="2"/><rect x="2.4" y="5.9" width="8" height="4.2" rx="1" fill="currentColor" stroke="none"/><path d="M14.8 7v2"/>',
    "toggles": '<rect x="1.5" y="2.5" width="13" height="4.5" rx="2.25"/><circle cx="12.2" cy="4.75" r="1.4" fill="currentColor"/><rect x="1.5" y="9" width="13" height="4.5" rx="2.25"/><circle cx="3.8" cy="11.25" r="1.4" fill="currentColor"/>',
    "card-excl": '<rect x="1.5" y="3.5" width="13" height="9" rx="1.5"/><path d="M1.5 6.5h13"/>',
}


def icon(name, size=12, color="currentColor", stroke=1.4, extra=""):
    return (f'<svg class="ic" width="{size}" height="{size}" viewBox="0 0 16 16" fill="none" stroke="{color}" '
            f'stroke-width="{stroke}" stroke-linecap="round" stroke-linejoin="round" style="color:{color};{extra}">'
            f'{ICON_PATHS[name]}</svg>')


def theme_vars(t):
    font = MONO_FONT if t["monospaced"] else ROUNDED_FONT
    return (f'--bg:{t["background"]};--panel:{t["panel"]};--text:{t["text"]};--sec:{t["secondaryText"]};'
            f'--accent:{t["accent"]};--danger:{t["danger"]};--running:{t["running"]};--queued:{t["queued"]};'
            f'--needs:{t["needsInput"]};--idle:{t["idle"]};--r:{int(t["cornerRadius"])}px;--font:{font};'
            f'--sec12:{rgba(t["secondaryText"], .12)};--sec14:{rgba(t["secondaryText"], .14)};')


def glow(t, color, radius=6):
    return f"text-shadow:0 0 {radius}px {rgba(color, .75)};" if t["glow"] else ""


BASE_CSS = """
*{box-sizing:border-box;margin:0;padding:0}
html,body{width:100%;height:100%;overflow:hidden}
body{font-family:%UI%;-webkit-font-smoothing:antialiased;color:#fff}
.ic{display:inline-block;vertical-align:middle;flex:none}
.mock-label{position:fixed;z-index:999;padding:5px 10px;border-radius:7px;background:rgba(10,10,14,.82);
  color:#fff;font:600 11px/1.2 %UI%;letter-spacing:.2px;border:1px solid rgba(255,214,102,.9);
  box-shadow:0 2px 10px rgba(0,0,0,.35)}
.desktop{position:absolute;inset:0;overflow:hidden;
  background:
   radial-gradient(1200px 700px at 12% 18%, rgba(124,92,255,.85), transparent 60%),
   radial-gradient(900px 700px at 88% 22%, rgba(30,160,190,.75), transparent 60%),
   radial-gradient(1000px 800px at 60% 105%, rgba(235,96,140,.7), transparent 60%),
   radial-gradient(700px 500px at 30% 85%, rgba(255,170,80,.45), transparent 60%),
   linear-gradient(140deg,#1b1840,#122238 50%,#2a1531)}
.fakewin{position:absolute;border-radius:12px;background:rgba(245,246,250,.92);box-shadow:0 20px 50px rgba(0,0,0,.35)}
.fakewin.dark{background:rgba(32,33,40,.95)}
.fakewin .tb{height:28px;border-bottom:1px solid rgba(0,0,0,.08);display:flex;gap:7px;align-items:center;padding-left:11px}
.fakewin .tb i{width:11px;height:11px;border-radius:50%;background:#d9d9de}
.fakewin .ln{height:7px;border-radius:4px;background:rgba(60,60,80,.18);margin:12px 16px}
.fakewin.dark .ln{background:rgba(255,255,255,.12)}
.fakewin .blk{border-radius:8px;margin:12px 16px}

/* ---- HUD (theme driven) ---- */
.hud{font-family:var(--font);color:var(--text);position:relative;overflow:hidden;border-radius:calc(var(--r) + 4px)}
.hud .glass{position:absolute;inset:0;backdrop-filter:blur(28px) saturate(170%);-webkit-backdrop-filter:blur(28px) saturate(170%)}
.hud .tintbg{position:absolute;inset:0}
.hud .scan{position:absolute;inset:0;pointer-events:none;
  background:repeating-linear-gradient(to bottom, rgba(0,0,0,.32) 0 1px, transparent 1px 3px)}
.hud .scanbar{position:absolute;left:0;right:0;height:60px;pointer-events:none}
.hud .content{position:relative}
.hud .stroke{position:absolute;inset:0;border-radius:inherit;pointer-events:none}
.hdr{padding:10px 12px 8px}
.row{display:flex;align-items:center}
.spacer{flex:1}
.brand{font-size:12px;font-weight:800}
.conn{display:flex;align-items:center;gap:4px;font-size:10px;font-weight:500;white-space:nowrap}
.counters{display:flex;align-items:baseline;gap:12px;margin-top:6px}
.counter{display:flex;align-items:baseline;gap:3px}
.counter b{font-size:15px;font-weight:700;font-variant-numeric:tabular-nums}
.counter span{font-size:10px;color:var(--sec)}
.mix{display:flex;gap:1px;height:4px;border-radius:2px;overflow:hidden;margin-top:6px}
.list{padding:0 10px 10px;display:flex;flex-direction:column;gap:6px}
.card{position:relative;padding:10px;border-radius:var(--r);display:flex;flex-direction:column;gap:6px}
.card .title{font-size:13px;font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.card .sub{font-size:10px;color:var(--sec);white-space:pre;overflow:hidden;text-overflow:ellipsis;margin-top:1px}
.card .trail{display:flex;flex-direction:column;align-items:flex-end;gap:2px;flex:none;margin-left:4px}
.card .time{font-size:11px;font-weight:500;font-variant-numeric:tabular-nums}
.card .cr{font-size:10px;color:var(--sec)}
.dot{position:relative;flex:none;border-radius:50%}
.dot .ring{position:absolute;inset:-3px;border-radius:50%;border:1.5px solid}
.chips{display:flex;gap:4px;flex-wrap:nowrap;overflow:hidden}
.chip{display:inline-flex;align-items:center;gap:3px;font-size:10px;font-weight:500;padding:2px 6px;border-radius:5px;white-space:nowrap}
.elic{padding:8px;display:flex;flex-direction:column;gap:6px}
.q{font-size:11px;font-weight:600}
.btn{display:inline-flex;align-items:center;justify-content:center;gap:4px;height:20px;padding:0 9px;border-radius:5px;
  font:500 11px/1 %UI%;white-space:nowrap}
.btn.prom{color:#fff;box-shadow:inset 0 .5px 0 rgba(255,255,255,.25),0 .5px 1.5px rgba(0,0,0,.35)}
.btn.bord{background:rgba(255,255,255,.10);color:var(--text);box-shadow:inset 0 0 0 .5px rgba(255,255,255,.12),0 .5px 1px rgba(0,0,0,.3)}
.tf{height:21px;border-radius:5px;padding:0 7px;display:flex;align-items:center;font:400 11px/1 %UI%;
  background:rgba(0,0,0,.28);box-shadow:inset 0 0 0 .5px rgba(255,255,255,.16);color:var(--sec)}
.tf.focus{box-shadow:0 0 0 3px rgba(124,92,255,.45),inset 0 0 0 .5px rgba(255,255,255,.3);color:var(--text)}
.caret{display:inline-block;width:1px;height:13px;background:var(--text);margin-left:1px}
.quick{display:flex;gap:4px;overflow:hidden}
.quick span{font-size:10px;color:var(--sec);background:var(--sec12);border-radius:99px;padding:2px 5px;white-space:nowrap;
  overflow:hidden;text-overflow:ellipsis;min-width:0;flex:0 1 auto}
.crow{display:flex;align-items:center;gap:6px;padding:3px 8px;border-radius:5px}
.crow .t{font-size:11px;font-weight:500;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.crow .r{font-size:10px;white-space:nowrap;font-variant-numeric:tabular-nums}
"""


def page(width, height, body, css="", label_pos="bottom:12px;left:12px"):
    full_css = BASE_CSS.replace("%UI%", UI_FONT) + css
    return (f'<!doctype html><html><head><meta charset="utf-8"><title>Droid HUD mockup</title>'
            f'<style>{full_css}\nhtml,body{{width:{width}px;height:{height}px}}</style></head>'
            f'<body>{body}<div class="mock-label" style="{label_pos}">{esc(LABEL)}</div></body></html>')


def fake_windows(specs):
    out = []
    for (x, y, w, h, dark) in specs:
        lines = "".join(f'<div class="ln" style="width:{40 + (i * 37) % 50}%"></div>' for i in range(max(1, int(h / 30) - 2)))
        out.append(f'<div class="fakewin{" dark" if dark else ""}" style="left:{x}px;top:{y}px;width:{w}px;height:{h}px">'
                   f'<div class="tb"><i style="background:#ff5f57"></i><i style="background:#febc2e"></i><i style="background:#28c840"></i></div>'
                   f'<div class="blk" style="height:{int(h * .22)}px;background:linear-gradient(120deg,#5b8def,#9b6bff)"></div>{lines}</div>')
    return "".join(out)


# ---------------------------------------------------------------- HUD components

def pulsing_dot(t, state, size=9):
    c = state_color(t, state)
    ring = ""
    if state in ("running", "needsInput"):
        ring = f'<span class="ring" style="border-color:{rgba(c, .35)}"></span>'
    sh = f"box-shadow:0 0 4px {rgba(c, .75)};" if t["glow"] else ""
    return f'<span class="dot" style="width:{size}px;height:{size}px;background:{c};{sh}">{ring}</span>'


def chip(t, text, ic=None, tint=None):
    c = tint or t["secondaryText"]
    i = icon(ic, 10, c, 1.4) if ic else ""
    return f'<span class="chip" style="background:{rgba(c, .14)};color:{c}">{i}{esc(text)}</span>'


def sparkline(t, values, w=70, h=18, color=None):
    color = color or t["running"]
    lo, hi = min(values), max(values)
    span = (hi - lo) or 1
    pts = [(i * w / (len(values) - 1), h - ((v - lo) / span) * (h - 2) - 1) for i, v in enumerate(values)]
    line = " ".join(f"{x:.1f},{y:.1f}" for x, y in pts)
    area = f"0,{h} " + line + f" {w},{h}"
    gid = "sg" + t["id"] + str(w)
    return (f'<svg width="{w}" height="{h}" viewBox="0 0 {w} {h}" style="flex:none;overflow:visible">'
            f'<defs><linearGradient id="{gid}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{color}" stop-opacity=".35"/>'
            f'<stop offset="1" stop-color="{color}" stop-opacity="0"/></linearGradient></defs>'
            f'<polygon points="{area}" fill="url(#{gid})"/><polyline points="{line}" fill="none" stroke="{color}" stroke-width="1.5" '
            f'stroke-linecap="round" stroke-linejoin="round"/></svg>')


def mix_bar(t):
    segs = []
    total = max(1, sum(count(s) for s in ("needsInput", "running", "queued", "idle")))
    for s in ("needsInput", "running", "queued", "idle"):
        n = count(s)
        if n:
            segs.append(f'<span style="flex:{n / total:.4f} 0 2px;background:{state_color(t, s)}"></span>')
    return f'<div class="mix">{"".join(segs)}</div>'


def header(t, connection_text="Live · just now"):
    mono = t["monospaced"]
    brand = "◢◤ DROID HUD" if mono else "Droid HUD"
    brand_style = f'color:{t["accent"]};letter-spacing:{2 if mono else .5}px;{glow(t, t["accent"])}'
    counters = []
    for n, label, st in ((count("needsInput"), "need you", "needsInput"), (count("running"), "running", "running"),
                         (count("queued"), "queued", "queued"), (count("idle"), "idle", "idle")):
        c = state_color(t, st) if n else t["secondaryText"]
        g = glow(t, state_color(t, st)) if n else ""
        counters.append(f'<span class="counter"><b style="color:{c};{g}">{n}</b><span>{label}</span></span>')
    spark = sparkline(t, [h[2] + h[1] + h[3] for h in history()], color=t["running"])
    sec = t["secondaryText"]
    return (f'<div class="hdr"><div class="row" style="gap:8px"><span class="brand" style="{brand_style}">{brand}</span>'
            f'<span class="spacer"></span>'
            f'<span class="conn" style="color:{t["accent"]}">{icon("masks", 11, t["accent"])}{esc(connection_text)}</span>'
            f'{icon("sliders", 13, sec)}{icon("xmark", 11, sec, 1.6)}</div>'
            f'<div class="counters" style="align-items:center">{"".join(counters)}<span class="spacer"></span>{spark}</div>'
            f'{mix_bar(t)}</div>')


def subtitle(s):
    parts = []
    if s.get("repo"): parts.append("⌂ " + s["repo"])
    if s.get("branch"): parts.append("⎇ " + s["branch"])
    m = model(s.get("model"))
    if m: parts.append(m)
    if s.get("computerName"): parts.append("⌘ " + s["computerName"])
    return "  ".join(parts)


def elicitation(t, s, e, compact=False):
    needs = t["needsInput"]
    rad = max(4, int(t["cornerRadius"]) - 4)
    inner = []
    if e["type"] == "permission":
        for tu in e["toolUses"][: 1 if compact else 3]:
            ct = tu.get("confirmationType")
            ic = {"exec": "terminal", "edit": "pencil", "apply_patch": "pencil"}.get(ct, "lock-shield")
            impact = (tu.get("details") or {}).get("impactLevel")
            ch = chip(t, impact, tint=t["danger"] if impact == "high" else needs) if impact else ""
            inner.append(f'<div class="row" style="gap:6px;align-items:flex-start">{icon(ic, 13, needs)}'
                         f'<span style="font:500 11px/1.35 {MONO_FONT};color:{t["text"]};flex:1">{esc(tool_summary(tu))}</span>{ch}</div>')
        btns = []
        for o in e["options"]:
            v = o["value"]
            tint = t["danger"] if v == "cancel" else (t["secondaryText"] if v.startswith(("proceed_always", "proceed_auto_run")) else t["running"])
            fg = "#0b0d14" if tint == t["running"] else "#fff"
            btns.append(f'<span class="btn prom" style="background:{tint};color:{fg}">{esc(o["label"])}</span>')
        inner.append(f'<div class="row" style="gap:6px">{"".join(btns)}</div>')
    else:
        for q in e["questions"]:
            opts = "".join(
                f'<span class="btn bord" style="{"background:" + rgba(t["accent"], .28) + ";color:#fff;" if i == 0 and False else ""}">{esc(o)}</span>'
                for i, o in enumerate(q["options"]))
            ctx = f'<div style="font-size:10px;color:{t["secondaryText"]}">{esc(q["context"])}</div>' if q.get("context") and not compact else ""
            inner.append(f'<div style="display:flex;flex-direction:column;gap:5px"><div class="q">{esc(q["question"])}</div>{ctx}'
                         f'<div class="row" style="gap:4px;flex-wrap:wrap">{opts}</div>'
                         f'<div class="tf">Or type an answer…</div></div>')
        inner.append(f'<div class="row" style="gap:8px"><span class="btn prom" style="background:{t["accent"]};opacity:.45">Send answer</span>'
                     f'<span class="btn bord">Dismiss</span></div>')
    return f'<div class="elic" style="background:{rgba(needs, .08)};border-radius:{rad}px">{"".join(inner)}</div>'


def session_card(t, s, hover=False, replying=False, reply_text="", selected=False, show_ws=True):
    st = s["state"]
    sc = state_color(t, st)
    needs = st == "needsInput"
    title_icons = ""
    if s.get("role") == "orchestrator":
        title_icons = icon("stack", 11, t["accent"])
    title = (f'<div class="row" style="gap:4px;min-width:0">{title_icons}<span class="title">{esc(s["title"])}</span></div>'
             f'<div class="sub">{esc(subtitle(s))}</div>')
    active = is_active(s)
    tm = elapsed_text(s) if active else relative(s["_updated"])
    tcolor = sc if active else t["secondaryText"]
    if hover:
        below = (f'<div class="row" style="gap:7px;margin-top:2px">{icon("reply", 12, t["accent"])}'
                 f'{icon("safari", 12, t["accent"])}{icon("pin", 12, t["accent"])}</div>')
    else:
        below = f'<span class="cr">{credits(s.get("credits"))}</span>' if s.get("credits") is not None else ""
    trail = f'<div class="trail"><span class="time" style="color:{tcolor}">{tm}</span>{below}</div>'
    top = (f'<div class="row" style="gap:8px;align-items:center">{pulsing_dot(t, st)}'
           f'<div style="flex:1;min-width:0;display:flex;flex-direction:column">{title}</div>{trail}</div>')
    parts = [top]
    if needs:
        if s.get("elicitations"):
            parts.append(elicitation(t, s, s["elicitations"][0]))
    chips = []
    since = (s.get("attention") or {}).get("since")
    waited = NOW - (since / 1000 if since else s["_updated"]) if needs else 0
    if waited >= 60:
        chips.append(chip(t, "waiting " + short_age(waited), "bell", t["needsInput"]))
    for pr in s.get("pullRequests", [])[:2]:
        chips.append(chip(t, "PR #" + pr.rstrip("/").split("/")[-1], "pr", t["accent"]))
    if s.get("messageCount", 0) > 0:
        chips.append(chip(t, f'{s["messageCount"]} msgs', "bubbles"))
    if s.get("computerOnline") is False:
        chips.append(chip(t, "computer offline", "wifi-slash", t["danger"]))
    if is_stalled(s):
        chips.append(chip(t, "quiet " + short_age(NOW - s["_updated"]), "hourglass", t["danger"]))
    if show_ws and s.get("role") in ("agent", "subagent") and s.get("workstreamId") in WS_BY_ID:
        chips.append(chip(t, WS_BY_ID[s["workstreamId"]]["title"], "stack"))
    if chips:
        parts.append(f'<div class="chips">{"".join(chips)}</div>')
    if replying:
        typed = (f'{esc(reply_text)}<span class="caret"></span>' if reply_text else
                 f'<span style="color:{t["secondaryText"]}">Message {esc(s["title"])}…</span>')
        quick = "".join(f"<span>{esc(q)}</span>" for q in
                        ["Looks good, continue.", "Please open a PR.", "Run the tests first.", "Stop and summarize where you are."])
        parts.append(f'<div style="display:flex;flex-direction:column;gap:4px"><div class="row" style="gap:6px">'
                     f'<div style="flex:1;padding:5px 6px;border-radius:6px;background:{rgba(t["background"], .6)};font-size:12px;'
                     f'color:{t["text"]};box-shadow:0 0 0 2.5px {rgba(t["accent"], .45)}">{typed}</div>'
                     f'<span class="btn prom" style="background:{t["accent"]};height:24px;padding:0 9px">{icon("paperplane", 12, "#fff")}</span></div>'
                     f'<div class="quick">{quick}</div></div>')
    bg_a = 1 if selected else (0.9 if hover else 0.7)
    if needs:
        border = f"box-shadow:inset 0 0 0 1.5px {rgba(sc, .8)}"
    elif selected:
        border = f"box-shadow:inset 0 0 0 1.5px {t['accent']}"
    else:
        border = f"box-shadow:inset 0 0 0 1px {rgba(sc, .18)}"
    if t["glow"] and needs:
        border += f",0 0 8px {rgba(sc, .75)}"
    return f'<div class="card" style="background:{rgba(t["panel"], bg_a)};{border}">{"".join(parts)}</div>'


def hud_shell(t, inner, width, height=None, extra_style=""):
    """HUDRootView chrome: material + tinted background + optional scanlines + 1px stroke."""
    tint_a = 0.92 if t["scanlines"] else 0.55
    scan = ""
    if t["scanlines"]:
        scan = (f'<div class="scan"></div><div class="scanbar" style="top:38%;background:linear-gradient(to bottom,transparent,'
                f'{rgba(t["accent"], .06)},transparent)"></div>')
    stroke = f'<div class="stroke" style="box-shadow:inset 0 0 0 1px {rgba(t["accent"], .6 if t["glow"] else .18)}"></div>'
    material = "rgba(30,32,40,.35)" if t["prefersDark"] else "rgba(246,246,248,.6)"
    h = f"height:{height}px;" if height else ""
    return (f'<div class="hud" style="{theme_vars(t)}width:{width}px;{h}box-shadow:0 22px 60px rgba(0,0,0,.45),0 0 0 .5px rgba(0,0,0,.5);{extra_style}">'
            f'<div class="glass" style="background:{material}"></div><div class="tintbg" style="background:{rgba(t["background"], tint_a)}"></div>'
            f'{scan}<div class="content">{inner}</div>{stroke}</div>')


def compact_list(t, max_rows=8):
    rows = []
    order = hud_order()
    for s in order[:max_rows]:
        st = s["state"]
        if st == "needsInput":
            kind = (s.get("attention") or {}).get("kind")
            r = f'<span class="r" style="font-size:9px;font-weight:800;color:{t["needsInput"]};{glow(t, t["needsInput"], 4)}">{"APPROVE" if kind == "permission" else "ANSWER"}</span>'
        elif is_active(s):
            r = f'<span class="r" style="color:{state_color(t, st)}">{elapsed_text(s)}</span>'
        else:
            r = f'<span class="r" style="color:{t["secondaryText"]}">{relative(s["_updated"])}</span>'
        sel = f'background:{rgba(t["accent"], .18)};' if s["title"] == "Investigate p99 latency spike on /search" else ""
        rows.append(f'<div class="crow" style="{sel}">{pulsing_dot(t, st, 7)}<span class="t">{esc(s["title"])}</span>'
                    f'<span class="spacer" style="min-width:4px"></span>{r}</div>')
    hidden = len(order) - max_rows
    more = f'<div style="text-align:center;font-size:10px;color:{t["secondaryText"]};margin-top:2px">+{hidden} more</div>' if hidden > 0 else ""
    return f'<div style="padding:0 6px 8px;display:flex;flex-direction:column;gap:2px">{"".join(rows)}{more}</div>'


# ---------------------------------------------------------------- 1. HUD panel

def build_hud_panel():
    t = THEMES["midnight"]
    W, H = 980, 1240
    pick = ["Migrate auth middleware to edge runtime", "Ledger migration", "Fix flaky checkout e2e test",
            "Bump Next.js to 16 and fix types", "Payments lead engineer", "Investigate p99 latency spike on /search",
            "Droid HUD", "Review PR #4821: rate limiter", "SLO dashboards", "QA: payment flows", "Docs & screenshots"]
    cards = []
    for title in pick:
        s = BY_TITLE[title]
        if title == "Fix flaky checkout e2e test":
            cards.append(session_card(t, s, hover=True, replying=True, reply_text="Also add a retry around the payment iframe", selected=True))
        else:
            cards.append(session_card(t, s))
    inner = header(t) + f'<div class="list">{"".join(cards)}</div>'
    panel = hud_shell(t, inner, 400, height=1150,
                      extra_style="position:absolute;right:36px;top:46px;")
    fade = (f'<div style="position:absolute;right:36px;top:{46 + 1150 - 50}px;width:400px;height:50px;border-radius:0 0 18px 18px;'
            f'background:linear-gradient(to bottom,transparent,{rgba(t["background"], .55)});pointer-events:none"></div>')
    desk = fake_windows([(40, 80, 520, 380, False), (120, 520, 470, 520, True), (420, 300, 300, 260, False)])
    menubar = mac_menubar(W, show_item=True, highlighted=False)
    body = f'<div class="desktop">{desk}</div>{menubar}{panel}{fade}'
    return page(W, H, body, label_pos="bottom:14px;left:14px"), (W, H)


# ---------------------------------------------------------------- 2. themes grid

def build_themes():
    W, H = 1300, 820
    cells = []
    for i, tid in enumerate(THEME_ORDER):
        t = THEMES[tid]
        col, row = i % 3, i // 3
        x, y = 30 + col * 420, 60 + row * 375
        panel = hud_shell(t, header(t) + compact_list(t), 380)
        cap = (f'<div style="display:inline-block;margin-top:10px;padding:5px 9px;border-radius:99px;background:rgba(0,0,0,.5);'
               f'font:600 12px/1 {UI_FONT};color:#fff">'
               f'{esc(t["name"])} <span style="font-weight:400;opacity:.75">· {tid}'
               f'{" · scanlines + glow" if t["scanlines"] else (" · glow" if t["glow"] else "")}</span></div>')
        cells.append(f'<div style="position:absolute;left:{x}px;top:{y}px;width:380px">{panel}{cap}</div>')
    title = (f'<div style="position:absolute;left:30px;top:20px;font:700 16px/1 {UI_FONT};color:#fff;text-shadow:0 1px 3px rgba(0,0,0,.5)">'
             f'Droid HUD · compact mode in all six themes</div>')
    desk = fake_windows([(60, 120, 520, 360, False), (700, 420, 520, 360, True), (300, 470, 360, 300, False)])
    body = f'<div class="desktop">{desk}</div>{title}{"".join(cells)}'
    return page(W, H, body, label_pos="top:16px;right:16px"), (W, H)


# ---------------------------------------------------------------- menu bar

def mac_menubar(width, show_item=True, highlighted=False, item_x_ref=None):
    t = THEMES["midnight"]
    needs = count("needsInput")
    ts = datetime.fromtimestamp(NOW, tz=timezone.utc)
    clock_s = ts.strftime("%a %b %-d  %-I:%M %p")
    item = ""
    if show_item:
        hl = "background:rgba(255,255,255,.22);" if highlighted else ""
        item = (f'<span id="dhud" style="display:inline-flex;align-items:center;gap:3px;padding:0 7px;height:22px;border-radius:5px;{hl}'
                f'color:{t["needsInput"]};font:600 12px/1 {UI_FONT};font-variant-numeric:tabular-nums">'
                f'{icon("excl-bubble", 15, t["needsInput"], 1.2)}<span style="color:#fff">{needs}</span></span>')
    left = "".join(f'<span style="padding:0 9px;{"font-weight:700" if i == 0 else ""}">{n}</span>'
                   for i, n in enumerate(["Code", "File", "Edit", "Selection", "View", "Go", "Window", "Help"]))
    return (f'<div style="position:absolute;left:0;top:0;width:{width}px;height:28px;display:flex;align-items:center;'
            f'background:rgba(20,18,40,.38);backdrop-filter:blur(30px) saturate(160%);color:#fff;font:500 13px/1 {UI_FONT};z-index:5;'
            f'text-shadow:0 0 1px rgba(0,0,0,.2)">'
            f'<span style="padding:0 10px 0 16px">{icon("seal", 14, "#fff", 1.3)}</span>{left}<span class="spacer"></span>'
            f'<span style="display:flex;align-items:center;gap:6px;padding-right:14px">{item}'
            f'<span style="padding:0 6px">{icon("battery", 18, "#fff", 1.2)}</span>{icon("wifi", 15, "#fff", 1.5)}'
            f'<span style="padding:0 6px">{icon("magnifier", 14, "#fff", 1.6)}</span>{icon("toggles", 15, "#fff", 1.2)}'
            f'<span style="padding-left:8px">{clock_s}</span></span></div>')


def activity_events():
    ev = []
    for s in SESSIONS:
        if s["state"] == "needsInput":
            e = (s.get("elicitations") or [None])[0]
            if e and e["type"] == "permission":
                detail = tool_summary(e["toolUses"][0])
            elif e:
                detail = e["questions"][0]["question"]
            else:
                detail = "Waiting for you"
            since = (s.get("attention") or {}).get("since")
            ev.append(("needsInput", min(NOW, since / 1000) if since else s["_updated"], s["title"], detail))
        if is_stalled(s):
            ev.append(("droidStalled", s["_updated"] + STALL_AFTER, s["title"], f'No activity for {int((NOW - s["_updated"]) / 60)} min'))
        if s["state"] == "idle" and NOW - s["_updated"] < 3600:
            ev.append(("sessionFinished", s["_updated"], s["title"], s.get("repo")))
        if NOW - s["_created"] < 15 * 60 and s.get("role") != "orchestrator":
            ev.append(("newSession", s["_created"], s["title"], s.get("repo")))
    for a in SNAP["automations"]:
        for r in a["recentRuns"][:2]:
            if r.get("outcome") and r.get("completedAt"):
                failed = r["outcome"] == "failure"
                ev.append(("automationFailed" if failed else "automationSucceeded", r["completedAt"] / 1000,
                           a["automation"]["name"], r.get("errorMessage") if failed else None))
    for c in SNAP["computers"]:
        if c.get("lastSeenAt") and NOW * 1000 - c["lastSeenAt"] >= 5 * 60 * 1000:
            ev.append(("computerOffline", c["lastSeenAt"] / 1000 + 300, c["name"], c.get("providerStatus")))
    ev.sort(key=lambda e: (-e[1], e[2]))
    return ev


EVENT_META = {
    "sessionStarted": ("Droid started", "play-circle", "accent"),
    "sessionFinished": ("Droid finished", "check-circle", "running"),
    "needsInput": ("Droid needs you", "hand", "needsInput"),
    "inputResolved": ("Prompt answered", "thumbsup", "running"),
    "newSession": ("New session", "sparkles", "accent"),
    "automationSucceeded": ("Automation run succeeded", "clock-check", "running"),
    "automationFailed": ("Automation run failed", "clock-excl", "danger"),
    "computerOffline": ("Computer offline", "desktop-x", "danger"),
    "droidStalled": ("Droid looks stuck", "hourglass", "danger"),
}


def feed_list(t, limit=11):
    rows = []
    for kind, ts, title, detail in activity_events()[:limit]:
        label, ic, ck = EVENT_META[kind]
        c = t[ck]
        d = f'<div style="font-size:10px;color:{t["secondaryText"]};white-space:nowrap;overflow:hidden;text-overflow:ellipsis">{esc(detail)}</div>' if detail else ""
        rows.append(f'<div class="row" style="gap:8px;align-items:flex-start"><span style="width:16px;display:flex;justify-content:center;padding-top:1px">{icon(ic, 13, c)}</span>'
                    f'<div style="flex:1;min-width:0;display:flex;flex-direction:column;gap:1px">'
                    f'<div style="font-size:10px;font-weight:600;color:{c}">{label}</div>'
                    f'<div style="font-size:11px;color:{t["text"]};white-space:nowrap;overflow:hidden;text-overflow:ellipsis">{esc(title)}</div>{d}</div>'
                    f'<span style="font-size:10px;color:{t["secondaryText"]};white-space:nowrap">{relative(ts)}</span></div>')
    return f'<div style="padding:10px;display:flex;flex-direction:column;gap:8px">{"".join(rows)}</div>'


def segmented(t, tabs, sel, width=None):
    w = f"width:{width}px;" if width else ""
    items = "".join(
        f'<span style="flex:1;text-align:center;padding:3px 0;border-radius:5px;{"background:rgba(255,255,255,.2);box-shadow:0 .5px 1.5px rgba(0,0,0,.4);" if i == sel else ""}">{esc(x)}</span>'
        for i, x in enumerate(tabs))
    return (f'<div style="{w}display:flex;gap:2px;padding:2px;border-radius:7px;background:rgba(255,255,255,.07);'
            f'box-shadow:inset 0 0 0 .5px rgba(255,255,255,.1);font:500 11px/1.2 {UI_FONT};color:{t["text"]}">{items}</div>')


def popover(t, tab, x, y, arrow_x=None):
    W, H = 400, 560
    hdr = header(t)
    seg = f'<div style="padding:0 10px 6px">{segmented(t, ["Droids", "Workstreams", "Activity"], tab)}</div>'
    if tab == 0:
        filt = f'<div style="padding:0 10px 6px"><div class="tf">Filter (is:running repo:web model:opus …)</div></div>'
        cards = "".join(session_card(t, BY_TITLE[n]) for n in [
            "Ledger migration", "Migrate auth middleware to edge runtime", "Fix flaky checkout e2e test", "Bump Next.js to 16 and fix types"])
        body = filt + f'<div class="list" style="padding-bottom:0">{cards}</div>'
    else:
        body = feed_list(t)
    footer = (f'<div style="position:absolute;left:0;right:0;bottom:0;height:40px;border-top:1px solid rgba(255,255,255,.1);'
              f'display:flex;align-items:center;gap:14px;padding:0 12px;font:400 11px/1 {t["monospaced"] and MONO_FONT or ROUNDED_FONT};'
              f'color:{t["accent"]};background:{rgba("#1c1d26", .96)}">'
              f'<span class="row" style="gap:4px">{icon("rect2", 13, t["accent"])}Hide HUD</span>'
              f'<span class="row" style="gap:4px">{icon("gauge", 13, t["accent"])}Dashboard</span><span class="spacer"></span>'
              f'{icon("refresh", 13, t["accent"], 1.6)}{icon("gear", 13, t["accent"], 1.3)}</div>')
    arrow = ""
    if arrow_x is not None:
        arrow = (f'<div style="position:absolute;left:{arrow_x - 11}px;top:-10px;width:22px;height:11px;overflow:hidden">'
                 f'<div style="width:16px;height:16px;margin:4px auto 0;transform:rotate(45deg);background:#262838;'
                 f'box-shadow:0 0 0 .5px rgba(255,255,255,.18)"></div></div>')
    return (f'<div style="position:absolute;left:{x}px;top:{y}px;width:{W}px;height:{H}px;{theme_vars(t)}">{arrow}'
            f'<div class="hud" style="width:{W}px;height:{H}px;border-radius:12px;box-shadow:0 24px 60px rgba(0,0,0,.5),0 0 0 .5px rgba(255,255,255,.18)">'
            f'<div class="glass" style="background:rgba(38,40,56,.72)"></div><div class="tintbg" style="background:{rgba(t["background"], .4)}"></div>'
            f'<div class="content" style="height:{H - 40}px;overflow:hidden">{hdr}{seg}{body}</div>'
            f'<div style="position:absolute;left:0;right:0;bottom:40px;height:36px;background:linear-gradient(to bottom,transparent,rgba(20,22,32,.85))"></div>'
            f'{footer}</div></div>')


def context_menu(x, y):
    t = THEMES["midnight"]
    items = [("hdr", summary_line(), "")] + [("sep", "", "")]
    for s in [s for s in SESSIONS if s["state"] == "needsInput"][:5]:
        title = s["title"] if len(s["title"]) <= 40 else s["title"][:39] + "…"
        items.append(("item", "◆ " + title, ""))
    items += [("sep", "", ""), ("item", "Hide HUD", "⌘D"), ("item", "Open Dashboard", "⌘1"), ("item", "Command Palette…", "⌘K"),
              ("item", "Refresh Now", "⌘R"), ("item", "Copy Today's Digest", ""), ("sub", "Snooze Notifications", ""), ("sep", "", ""),
              ("check", "Demo Mode", ""), ("sub", "Export Snapshot", ""), ("sep", "", ""), ("item", "Settings…", "⌘,"), ("item", "Quit Droid HUD", "⌘Q")]
    rows = []
    for i, (k, label, key) in enumerate(items):
        if k == "sep":
            rows.append('<div style="height:1px;background:rgba(255,255,255,.12);margin:5px 10px"></div>')
            continue
        hl = "background:#3d6fe0;" if label == "Open Dashboard" else ""
        color = "rgba(255,255,255,.45)" if k == "hdr" else "#fff"
        check = "✓" if k == "check" else ""
        right = "›" if k == "sub" else key
        rows.append(f'<div style="display:flex;align-items:center;height:22px;padding:0 10px 0 6px;margin:0 5px;border-radius:4px;{hl}color:{color}">'
                    f'<span style="width:16px;flex:none;font-size:11px">{check}</span><span style="flex:1;white-space:nowrap">{esc(label)}</span>'
                    f'<span style="color:rgba(255,255,255,.5);padding-left:24px">{esc(right)}</span></div>')
    return (f'<div style="position:absolute;left:{x}px;top:{y}px;width:330px;padding:5px 0;border-radius:9px;'
            f'background:rgba(42,42,50,.78);backdrop-filter:blur(30px) saturate(170%);'
            f'box-shadow:0 18px 50px rgba(0,0,0,.5),0 0 0 .5px rgba(255,255,255,.2);font:400 13px/1 {UI_FONT}">{"".join(rows)}</div>')


def caption(x, y, text_):
    return (f'<div style="position:absolute;left:{x}px;top:{y}px;font:600 12px/1 {UI_FONT};color:#fff;padding:5px 9px;border-radius:99px;'
            f'background:rgba(0,0,0,.45);backdrop-filter:blur(10px)">{esc(text_)}</div>')


def build_menubar():
    t = THEMES["midnight"]
    W, H = 1480, 690
    # Status item sits left of battery/wifi/search/control-centre/clock; its centre lands near x=1188.
    item_cx = 1206
    pop_x = item_cx - 200
    desk = fake_windows([(60, 90, 560, 420, False), (300, 260, 500, 380, True)])
    body = (f'<div class="desktop">{desk}</div>{mac_menubar(W, highlighted=True)}'
            f'{popover(t, 0, pop_x, 40, arrow_x=200)}'
            f'{popover(t, 2, pop_x - 420, 70)}{caption(pop_x - 420, 44, "Same popover, Activity tab")}'
            f'{context_menu(110, 70)}{caption(110, 44, "Right-click menu on the status item")}')
    return page(W, H, body, label_pos="bottom:14px;left:14px"), (W, H)


# ---------------------------------------------------------------- 4. dashboard

def metric_tile(t, title, value, ic, tint, foot):
    return (f'<div style="padding:12px;border-radius:var(--r);background:{t["panel"]};box-shadow:inset 0 0 0 1px {rgba(tint, .25)};'
            f'display:flex;flex-direction:column;gap:6px;min-width:0">'
            f'<div class="row" style="gap:5px;font-size:11px;font-weight:500;color:{t["secondaryText"]}">{icon(ic, 12, t["secondaryText"])}{esc(title)}</div>'
            f'<div style="font-size:26px;font-weight:700;color:{tint};line-height:1;font-variant-numeric:tabular-nums">{esc(value)}</div>'
            f'<div style="font-size:10px;color:{t["secondaryText"]};white-space:nowrap;overflow:hidden;text-overflow:ellipsis">{esc(foot or "")}</div></div>')


def dash_card(t, title, inner, extra=""):
    return (f'<div style="padding:14px;border-radius:var(--r);background:{t["panel"]};display:flex;flex-direction:column;gap:10px;min-width:0;{extra}">'
            f'<div style="font-size:13px;font-weight:600;color:{t["text"]}">{esc(title)}</div>{inner}</div>')


def bar_rows(t, rows, tint, name_w, value_w, fmt):
    top = max([r[1] for r in rows] + [1])
    out = []
    for name, v in rows:
        out.append(f'<div class="row" style="gap:8px"><span style="width:{name_w}px;font-size:11px;color:{t["text"]};white-space:nowrap;overflow:hidden;text-overflow:ellipsis">{esc(name)}</span>'
                   f'<span style="flex:1;height:6px"><span style="display:block;height:6px;border-radius:3px;background:{rgba(tint, .8)};width:{max(1.5, 100 * v / top):.1f}%"></span></span>'
                   f'<span style="width:{value_w}px;text-align:right;font-size:10px;color:{t["secondaryText"]}">{esc(fmt(v))}</span></div>')
    return f'<div style="display:flex;flex-direction:column;gap:7px">{"".join(out)}</div>'


def top_counts(names, limit=5):
    c = {}
    for n in names:
        c[n] = c.get(n, 0) + 1
    return sorted(c.items(), key=lambda kv: (-kv[1], kv[0]))[:limit]


def smooth_path(pts):
    if not pts:
        return ""
    d = f"M{pts[0][0]:.1f},{pts[0][1]:.1f}"
    for i in range(1, len(pts)):
        x0, y0 = pts[i - 1]
        x1, y1 = pts[i]
        mx = (x0 + x1) / 2
        d += f" C{mx:.1f},{y0:.1f} {mx:.1f},{y1:.1f} {x1:.1f},{y1:.1f}"
    return d


def activity_chart(t, w, h):
    hist = history(30)
    pad_r, pad_b = 30, 22
    cw, ch = w - pad_r, h - pad_b
    ymax = 15
    t0, t1 = NOW - 3600, NOW
    def X(ts): return (ts - t0) / (t1 - t0) * cw
    def Y(v): return ch - v / ymax * ch
    layers = [("Needs you", t["needsInput"], 1), ("Running", t["running"], 2), ("Queued", t["queued"], 3)]
    base = [0] * len(hist)
    svg = []
    for g in range(0, ymax + 1, 5):
        y = Y(g)
        svg.append(f'<line x1="0" x2="{cw}" y1="{y:.1f}" y2="{y:.1f}" stroke="{rgba(t["secondaryText"], .25)}" stroke-dasharray="2 3"/>'
                   f'<text x="{cw + 6}" y="{y + 3:.1f}" font-size="10" fill="{t["secondaryText"]}">{g}</text>')
    for name, color, idx in layers:
        top = [base[i] + hist[i][idx] for i in range(len(hist))]
        up = [(X(hist[i][0]), Y(top[i])) for i in range(len(hist))]
        down = [(X(hist[i][0]), Y(base[i])) for i in reversed(range(len(hist)))]
        d = smooth_path(up) + " L" + smooth_path(down)[1:] + " Z"
        svg.append(f'<path d="{d}" fill="{color}" fill-opacity=".85"/>')
        base = top
    for k in range(0, 61, 10):
        ts = t0 + k * 60
        x = X(ts)
        lab = datetime.fromtimestamp(ts, tz=timezone.utc).strftime("%-I:%M")
        svg.append(f'<line x1="{x:.1f}" x2="{x:.1f}" y1="{ch}" y2="{ch + 4}" stroke="{t["secondaryText"]}"/>'
                   f'<text x="{x + 2:.1f}" y="{ch + 15}" font-size="10" fill="{t["secondaryText"]}">{lab}</text>')
    legend = "".join(f'<span class="row" style="gap:4px"><span style="width:7px;height:7px;border-radius:50%;background:{c}"></span>{n}</span>'
                     for n, c, _ in layers)
    return (f'<svg width="{w}" height="{h}" style="overflow:visible;font-family:{ROUNDED_FONT}">{"".join(svg)}</svg>'
            f'<div class="row" style="gap:14px;font-size:10px;color:{t["secondaryText"]}">{legend}</div>')


def run_chart(t, w, h):
    daily = SNAP["runStats"]["daily"]
    pad_r, pad_b = 30, 20
    cw, ch = w - pad_r, h - pad_b
    ymax = 60
    def Y(v): return ch - v / ymax * ch
    svg = []
    for g in range(0, ymax + 1, 20):
        svg.append(f'<line x1="0" x2="{cw}" y1="{Y(g):.1f}" y2="{Y(g):.1f}" stroke="{rgba(t["secondaryText"], .25)}" stroke-dasharray="2 3"/>'
                   f'<text x="{cw + 6}" y="{Y(g) + 3:.1f}" font-size="10" fill="{t["secondaryText"]}">{g}</text>')
    slot = cw / len(daily)
    bw = slot * 0.62
    for i, d in enumerate(daily):
        x = i * slot + (slot - bw) / 2
        ok = d["total"] - (d.get("failed") or 0)
        f = d.get("failed") or 0
        svg.append(f'<rect x="{x:.1f}" y="{Y(ok):.1f}" width="{bw:.1f}" height="{ch - Y(ok):.1f}" fill="{t["running"]}"/>')
        if f:
            svg.append(f'<rect x="{x:.1f}" y="{Y(ok + f):.1f}" width="{bw:.1f}" height="{Y(ok) - Y(ok + f):.1f}" fill="{t["danger"]}"/>')
        svg.append(f'<text x="{x + bw / 2:.1f}" y="{ch + 14}" font-size="10" text-anchor="middle" fill="{t["secondaryText"]}">{d["date"][-5:]}</text>')
    return f'<svg width="{w}" height="{h}" style="overflow:visible;font-family:{ROUNDED_FONT}">{"".join(svg)}</svg>'


def build_dashboard():
    t = THEMES["midnight"]
    WW, WH = 1280, 1800
    M = 40
    W, H = WW + 2 * M, WH + 2 * M + 20
    side_w = 220
    # Stats, mirroring HUDStats.init
    start_of_day = NOW - (NOW % 86400)
    running = [s for s in SESSIONS if s["state"] == "running"]
    longest = max(running, key=lambda s: NOW - s["_created"]) if running else None
    finished_1h = sum(1 for s in SESSIONS if s["state"] == "idle" and s["_updated"] > NOW - 3600)
    today = [s for s in SESSIONS if s["_updated"] >= start_of_day]
    total_credits = sum(s.get("credits") or 0 for s in SESSIONS)
    credits_today = sum(s.get("credits") or 0 for s in today if s["_created"] >= start_of_day)
    rs = SNAP["runStats"]
    failed = sum(d.get("failed") or 0 for d in rs["daily"])
    success = max(0, rs["completedRuns"] - failed) / rs["totalRuns"]
    comp_online = sum(1 for c in SNAP["computers"] if c.get("lastSeenAt") and NOW * 1000 - c["lastSeenAt"] < 300000)
    comp_total = len(SNAP["computers"])
    prs = len({p for s in SESSIONS for p in s.get("pullRequests", [])})
    msgs = sum(s.get("messageCount", 0) for s in SESSIONS)
    ws_active = sum(1 for w in SNAP["workstreams"] if w["status"] == "running" or w.get("needsActionCount", 0) > 0)
    autos_active = sum(1 for a in SNAP["automations"] if a["automation"].get("status") == "active")
    needs_list = [s for s in SESSIONS if s["state"] == "needsInput"]

    tiles = [
        ("Need you", str(count("needsInput")), "hand", t["needsInput"], needs_list[0]["title"] if needs_list else None),
        ("Running", str(count("running")), "bolt", t["running"], f"Longest: {duration(NOW - longest['_created'])}" if longest else None),
        ("Finished (1h)", str(finished_1h), "check-circle", t["accent"], f"{len(today)} active today"),
        ("Credits", compact(total_credits), "bolt-circle", t["text"], f"{compact(credits_today)} today"),
        ("Workstreams", str(len(SNAP["workstreams"])), "stack", t["accent"], f"{ws_active} active"),
        ("Automations", str(autos_active), "cycle", t["queued"], f"{round(success * 100)}% success (7d)"),
        ("Computers", f"{comp_online}/{comp_total}", "desktop", t["needsInput"] if comp_online < comp_total else t["running"], "online"),
        ("Linked PRs", str(prs), "pr", t["accent"], f"{msgs} messages"),
    ]
    tiles_html = f'<div style="display:grid;grid-template-columns:repeat(5,1fr);gap:12px">{"".join(metric_tile(t, *x) for x in tiles)}</div>'

    detail_w = WW - side_w
    inner_w = detail_w - 40
    chart = dash_card(t, "Fleet activity",
                      f'<div>{segmented(t, ["15m", "1h", "6h"], 1, width=180)}</div>{activity_chart(t, inner_w - 28, 180)}')
    half = (inner_w - 16) // 2 - 28
    models = top_counts([model(s.get("model")) for s in SESSIONS if s.get("model")])
    repos = top_counts([s["repo"] for s in SESSIONS if s.get("repo")])
    spenders = [(s["title"], s["credits"]) for s in sorted([s for s in SESSIONS if (s.get("credits") or 0) > 0], key=lambda s: -s["credits"])[:5]]
    by_repo = {}
    for s in SESSIONS:
        if s.get("repo") and s.get("credits") is not None:
            by_repo[s["repo"]] = by_repo.get(s["repo"], 0) + s["credits"]
    by_repo = sorted(by_repo.items(), key=lambda kv: (-kv[1], kv[0]))[:5]
    row1 = (f'<div style="display:flex;gap:16px;align-items:flex-start">'
            f'{dash_card(t, "Top models", bar_rows(t, models, t["accent"], 130, 28, str), "flex:1")}'
            f'{dash_card(t, "Top repos", bar_rows(t, repos, t["running"], 130, 28, str), "flex:1")}</div>')
    row2 = (f'<div style="display:flex;gap:16px;align-items:flex-start">'
            f'{dash_card(t, "Top spenders", bar_rows(t, spenders, t["needsInput"], 160, 64, credits), "flex:1")}'
            f'{dash_card(t, "Credits by repo", bar_rows(t, by_repo, t["accent"], 160, 64, credits), "flex:1")}</div>')
    # Mirrors HUDSnapshot.pullRequestLinks: newest session first, each PR once.
    seen, pr_rows = set(), []
    for s in sorted(SESSIONS, key=lambda s: -s["_updated"]):
        for url in s.get("pullRequests", []):
            if url in seen:
                continue
            seen.add(url)
            p = url.rstrip("/").split("/")
            label = f"{p[-4]}/{p[-3]}#{p[-1]}" if len(p) >= 4 and p[-2] == "pull" else "PR #" + p[-1]
            pr_rows.append(
                f'<div class="row" style="gap:8px;align-items:center;font-size:11px">'
                f'<span style="width:6px;height:6px;border-radius:3px;background:{state_color(t, s["state"])}"></span>'
                f'<span style="width:180px;color:{t["accent"]};white-space:nowrap;overflow:hidden">{esc(label)}</span>'
                f'<span style="flex:1;color:{t["text"]};white-space:nowrap;overflow:hidden;text-overflow:ellipsis">{esc(s["title"])}</span>'
                f'<span style="font-size:10px;color:{t["secondaryText"]}">{relative(s["_updated"])}</span></div>')
    prs_card = dash_card(t, "Pull requests", f'<div style="display:flex;flex-direction:column;gap:6px">{"".join(pr_rows[:8])}</div>')
    runs = dash_card(t, f'Automation runs, last {rs["windowDays"]} days', run_chart(t, inner_w - 28, 140))
    waiting = dash_card(t, "Waiting on you",
                        f'<div style="display:flex;flex-direction:column;gap:8px">{"".join(session_card(t, s) for s in needs_list)}</div>')
    detail = (f'<div style="padding:20px;display:flex;flex-direction:column;gap:16px;font-family:{ROUNDED_FONT};color:{t["text"]}">'
              f'{tiles_html}{chart}{row1}{row2}{prs_card}{runs}{waiting}</div>')

    # Sidebar
    badges = {"Needs You": count("needsInput"), "All Droids": count("running"),
              "Workstreams": sum(1 for w in SNAP["workstreams"] if w.get("needsActionCount", 0) > 0),
              "Automations": sum(1 for a in SNAP["automations"] if a["recentRuns"] and a["recentRuns"][0].get("outcome") == "failure")}
    items = [("Overview", "gauge"), ("Needs You", "hand"), ("All Droids", "cpu"), ("Workstreams", "stack"),
             ("Automations", "cycle"), ("Computers", "desktop"), ("Activity", "waveform"), ("Search", "magnifier")]
    side_rows = []
    for name, ic in items:
        sel = name == "Overview"
        bg = f"background:{rgba(t['accent'], .85)};" if sel else ""
        icol = "#fff" if sel else t["accent"]
        b = badges.get(name, 0)
        badge = f'<span style="font-size:11px;color:{"#fff" if sel else "rgba(255,255,255,.55)"};font-variant-numeric:tabular-nums">{b}</span>' if b else ""
        side_rows.append(f'<div class="row" style="gap:8px;height:28px;padding:0 9px;margin:0 10px;border-radius:6px;{bg}">'
                         f'{icon(ic, 14, icol)}<span style="flex:1;font-size:13px;color:#fff">{name}</span>{badge}</div>')
    side_rows.append('<div style="font:700 11px/1 ' + UI_FONT + ';color:rgba(255,255,255,.45);padding:16px 20px 6px">Saved filters</div>')
    for f in ["Needs me", "Running", "Pinned", "Has PR"]:
        side_rows.append(f'<div class="row" style="gap:8px;height:28px;padding:0 9px;margin:0 10px">{icon("filter-circle", 14, t["accent"])}'
                         f'<span style="font-size:13px;color:#fff">{f}</span></div>')
    sidebar = (f'<div style="position:absolute;left:0;top:0;bottom:0;width:{side_w}px;background:rgba(34,34,44,.82);'
               f'backdrop-filter:blur(40px) saturate(170%);border-right:1px solid rgba(0,0,0,.5);font-family:{UI_FONT}">'
               f'<div class="row" style="height:52px;gap:8px;padding-left:18px"><i style="width:12px;height:12px;border-radius:50%;background:#ff5f57"></i>'
               f'<i style="width:12px;height:12px;border-radius:50%;background:#febc2e"></i><i style="width:12px;height:12px;border-radius:50%;background:#28c840"></i>'
               f'<span class="spacer"></span><span style="padding-right:14px">{icon("sidebar", 16, "rgba(255,255,255,.6)", 1.3)}</span></div>'
               f'<div style="display:flex;flex-direction:column;gap:2px;margin-top:6px">{"".join(side_rows)}</div>'
               f'<div style="position:absolute;left:14px;bottom:14px;display:flex;flex-direction:column;gap:4px;{theme_vars(t)}">'
               f'<span class="conn" style="color:{t["accent"]};font-family:{ROUNDED_FONT}">{icon("masks", 11, t["accent"])}Live · just now</span>'
               f'<span style="font-size:10px;color:rgba(255,255,255,.5)">Demo account</span></div></div>')
    toolbar = (f'<div class="row" style="position:absolute;left:{side_w}px;right:0;top:0;height:52px;padding:0 16px 0 20px;gap:12px;'
               f'background:rgba(24,25,34,.97);border-bottom:1px solid rgba(0,0,0,.6);font-family:{UI_FONT}">'
               f'<span style="font-size:15px;font-weight:700;color:#fff">Overview</span><span class="spacer"></span>'
               f'<span class="row" style="gap:6px;height:24px;padding:0 8px;border-radius:6px;background:rgba(255,255,255,.08);font-size:12px;color:#fff">'
               f'Needs attention first {icon("chevron-down", 10, "rgba(255,255,255,.7)", 1.8)}</span>'
               f'{icon("share", 16, "rgba(255,255,255,.75)", 1.4)}{icon("refresh", 16, "rgba(255,255,255,.75)", 1.5)}</div>')
    detail_box = (f'<div style="position:absolute;left:{side_w}px;right:0;top:52px;bottom:0;background:{t["background"]};{theme_vars(t)}">'
                  f'{detail}</div>')
    window = (f'<div style="position:absolute;left:{M}px;top:{M}px;width:{WW}px;height:{WH}px;border-radius:12px;overflow:hidden;'
              f'box-shadow:0 30px 80px rgba(0,0,0,.55),0 0 0 .5px rgba(255,255,255,.22)">{detail_box}{sidebar}{toolbar}</div>')
    body = f'<div class="desktop"></div>{window}'
    return page(W, H, body, label_pos=f"bottom:14px;left:{M}px"), (W, H)


# ---------------------------------------------------------------- 5. notification

def app_icon(size=38):
    t = THEMES["midnight"]
    return (f'<div style="width:{size}px;height:{size}px;border-radius:{size * .23:.1f}px;flex:none;position:relative;'
            f'background:linear-gradient(155deg,#2b2f4a,#0b0d14);box-shadow:inset 0 0 0 .5px rgba(255,255,255,.25),0 1px 3px rgba(0,0,0,.4);'
            f'display:flex;align-items:center;justify-content:center">'
            f'<svg width="{size * .56:.0f}" height="{size * .3:.0f}" viewBox="0 0 20 10" style="filter:drop-shadow(0 0 3px {rgba(t["accent"], .9)})">'
            f'<polygon points="0,10 9,10 9,1" fill="{t["accent"]}"/><polygon points="11,0 20,0 11,9" fill="{t["accent"]}"/></svg>'
            f'<span style="position:absolute;right:{size * .14:.1f}px;top:{size * .14:.1f}px;width:{size * .2:.1f}px;height:{size * .2:.1f}px;'
            f'border-radius:50%;background:{t["needsInput"]};box-shadow:0 0 5px {t["needsInput"]}"></span></div>')


def build_notification():
    W, H = 900, 330
    s = next(s for s in SESSIONS if s["state"] == "needsInput" and s["elicitations"] and s["elicitations"][0]["type"] == "permission")
    detail = tool_summary(s["elicitations"][0]["toolUses"][0])
    banner_w = 372
    x = W - banner_w - 14
    btn = ('display:flex;align-items:center;justify-content:center;flex:1;font:500 12px/1 ' + UI_FONT +
           ';color:#fff;padding:0 14px')
    banner = (f'<div style="position:absolute;left:{x}px;top:44px;width:{banner_w}px;border-radius:16px;overflow:hidden;'
              f'background:rgba(48,48,56,.62);backdrop-filter:blur(36px) saturate(180%);'
              f'box-shadow:0 14px 40px rgba(0,0,0,.4),0 0 0 .5px rgba(255,255,255,.22);display:flex;font-family:{UI_FONT};color:#fff">'
              f'<div style="flex:1;display:flex;gap:10px;padding:11px 10px 12px 12px;min-width:0">{app_icon()}'
              f'<div style="flex:1;min-width:0;display:flex;flex-direction:column;gap:2px">'
              f'<div class="row" style="gap:6px;font-size:10px;font-weight:600;letter-spacing:.3px;color:rgba(255,255,255,.55)">'
              f'<span>TIME SENSITIVE</span><span class="spacer"></span><span style="font-weight:400;letter-spacing:0">now</span></div>'
              f'<div style="font-size:13px;font-weight:700">Droid needs you</div>'
              f'<div style="font-size:13px;font-weight:500;white-space:nowrap;overflow:hidden;text-overflow:ellipsis">{esc(s["title"])}</div>'
              f'<div style="font-size:12px;color:rgba(255,255,255,.75);white-space:nowrap;overflow:hidden;text-overflow:ellipsis">{esc(detail)}</div>'
              f'</div></div>'
              f'<div style="width:96px;flex:none;display:flex;flex-direction:column;border-left:.5px solid rgba(255,255,255,.18)">'
              f'<div style="{btn};border-bottom:.5px solid rgba(255,255,255,.18)">Allow once</div><div style="{btn}">Reply</div></div>'
              f'<div style="position:absolute;left:-6px;top:-6px;width:18px;height:18px;border-radius:50%;background:rgba(80,80,90,.9);'
              f'box-shadow:0 0 0 .5px rgba(255,255,255,.3);display:flex;align-items:center;justify-content:center">{icon("xmark", 8, "#fff", 2)}</div>'
              f'</div>')
    # Close button sits on the banner corner like macOS; nudge it inside the visible area.
    banner = banner.replace("left:-6px;top:-6px", "left:4px;top:4px")
    reply_banner = (f'<div style="position:absolute;left:{x}px;top:186px;width:{banner_w}px;border-radius:16px;overflow:hidden;'
                    f'background:rgba(48,48,56,.62);backdrop-filter:blur(36px) saturate(180%);'
                    f'box-shadow:0 14px 40px rgba(0,0,0,.4),0 0 0 .5px rgba(255,255,255,.22);font-family:{UI_FONT};color:#fff;padding:11px 12px 12px">'
                    f'<div style="display:flex;gap:10px">{app_icon()}<div style="flex:1;min-width:0">'
                    f'<div style="font-size:13px;font-weight:700">Droid needs you</div>'
                    f'<div style="font-size:13px;font-weight:500">{esc(s["title"])}</div></div></div>'
                    f'<div class="row" style="gap:8px;margin-top:10px"><div style="flex:1;height:26px;border-radius:7px;background:rgba(0,0,0,.25);'
                    f'box-shadow:inset 0 0 0 .5px rgba(255,255,255,.2);font-size:12px;display:flex;align-items:center;padding:0 9px">'
                    f'Push to release/2026-12-rc instead<span class="caret" style="background:#fff"></span></div>'
                    f'<div style="height:26px;padding:0 14px;border-radius:7px;background:#0a84ff;font-size:12px;font-weight:500;display:flex;align-items:center">Send</div></div></div>')
    cap1 = caption(x - 128, 80, "Banner, hovered")
    cap2 = caption(x - 168, 222, "After clicking “Reply”")
    desk = fake_windows([(40, 70, 300, 200, False)])
    body = f'<div class="desktop">{desk}</div>{mac_menubar(W, highlighted=False)}{banner}{reply_banner}{cap1}{cap2}'
    return page(W, H, body, label_pos="bottom:12px;left:12px"), (W, H)


# ---------------------------------------------------------------- render

def render(name, html_text, size):
    os.makedirs(HTML_DIR, exist_ok=True)
    hp = os.path.join(HTML_DIR, name + ".html")
    with open(hp, "w", encoding="utf-8") as f:
        f.write(html_text)
    out = os.path.join(HERE, name + ".png")
    w, h = size
    cmd = [CHROME, "--headless=new", "--no-sandbox", "--disable-gpu", "--hide-scrollbars", "--force-device-scale-factor=2",
           "--force-color-profile=srgb", "--font-render-hinting=none", f"--window-size={w},{h}", f"--screenshot={out}",
           "--virtual-time-budget=1500", "file://" + hp]
    r = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=120)
    if r.returncode != 0 or not os.path.exists(out):
        sys.exit(f"chrome failed for {name}:\n{r.stdout[-2000:]}")
    print(f"{out}  {os.path.getsize(out) / 1024:.0f} KB")


BUILDERS = {
    "hud-panel-midnight": build_hud_panel,
    "hud-themes": build_themes,
    "menubar-popover": build_menubar,
    "dashboard": build_dashboard,
    "notification": build_notification,
}


def main(argv):
    names = argv[1:] or list(BUILDERS)
    for n in names:
        html_text, size = BUILDERS[n]()
        render(n, html_text, size)


if __name__ == "__main__":
    main(sys.argv)
