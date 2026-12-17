#!/usr/bin/env python3
"""Mockups of Droid HUD's widgets and Control Center controls (HTML -> PNG via headless Chrome).

Uses the same demo snapshot, theme palette and helpers as build.py, and mirrors
WidgetSnapshot.make and WidgetDroid.timeLabel (Sources/DroidHUDCore/Integrations/WidgetSnapshot.swift)
for what each widget shows. Run: python3 design/mockups/widgets.py [widgets-desktop widgets-themes]
"""
import sys

import build as B

DAY_START = B.NOW - (B.NOW % 86400)  # UTC midnight, like the demo export
SMALL, MEDIUM_W, LARGE_H, H = 170, 364, 382, 170


def waited(s):
    since = (s.get("attention") or {}).get("since")
    return B.NOW - (since / 1000 if since else s["_updated"])


def widget_droids(limit=12):
    """WidgetSnapshot.make: waiting (longest first), then running/queued, then finished in the last hour."""
    vis = [s for s in B.SESSIONS if s["state"] != "archived" and s.get("role") != "orchestrator"]
    waiting = sorted([s for s in B.SESSIONS if s["state"] == "needsInput"], key=lambda s: -waited(s))
    rank = {"running": 0, "queued": 1}
    working = sorted([s for s in vis if s["state"] in rank], key=lambda s: (rank[s["state"]], s["_created"]))
    done = sorted([s for s in vis if s["state"] == "idle" and B.NOW - s["_updated"] < 3600], key=lambda s: -s["_updated"])
    out, seen = [], set()
    for s in waiting + working + done:
        if s["id"] not in seen and len(out) < limit:
            seen.add(s["id"])
            out.append(s)
    return out


DROIDS = widget_droids()
NEEDS, RUNNING, QUEUED = B.count("needsInput"), B.count("running"), B.count("queued")
FINISHED_HOUR = sum(1 for s in B.SESSIONS if s["state"] == "idle" and B.NOW - s["_updated"] < 3600)
CREDITS_TODAY = sum(s.get("credits") or 0 for s in B.SESSIONS if s["_updated"] >= DAY_START and s["_created"] >= DAY_START)
BUDGET = 5_000_000
HIST = B.history(24)
ACTIVE = [n + r + q for _, n, r, q in HIST]
NEEDS_LINE = [n for _, n, _, _ in HIST]
QUIET = sum(1 for s in B.SESSIONS if B.is_stalled(s))
STATE_LABEL = {"needsInput": "Needs input", "running": "Running", "queued": "Queued", "idle": "Idle", "archived": "Archived"}


def subtitle(s):
    """WidgetDroid.subtitle: "web · Needs permission"."""
    if s["state"] == "needsInput":
        kind = (s.get("attention") or {}).get("kind")
        detail = {"permission": "Needs permission", "ask-user": "Has a question"}.get(kind, "Needs you")
    elif B.is_stalled(s):
        detail = "Quiet"
    else:
        detail = None
    parts = [p for p in (s.get("repo"), detail) if p]
    return " · ".join(parts) if parts else STATE_LABEL[s["state"]]


def time_label(s):
    """WidgetDroid.timeLabel: "waiting 18m", "running 2h", "updated 5m ago"."""
    def age(sec):
        return "<1m" if sec < 60 else B.short_age(sec)
    if s["state"] == "needsInput":
        return "waiting " + age(waited(s))
    if s["state"] == "running":
        return "running " + age(B.NOW - s["_created"])
    if s["state"] == "queued":
        return "queued " + age(B.NOW - s["_created"])
    return "updated " + B.relative(s["_updated"])


CSS = """
.w{position:absolute;border-radius:20px;overflow:hidden;font-family:var(--font);color:var(--text);
  background:var(--bg);border:1px solid var(--border);padding:14px}
.w .in{position:relative;height:100%;display:flex;flex-direction:column}
.hd{display:flex;align-items:center;gap:5px;font:400 10px/1 var(--mono);letter-spacing:.6px;text-transform:uppercase;color:var(--sec)}
.tag{margin-left:auto;font:400 9px/1 var(--mono);letter-spacing:.6px;text-transform:uppercase}
.big{font-size:44px;font-weight:300;letter-spacing:-.02em;font-variant-numeric:tabular-nums;line-height:1}
.lbl{font:400 9px/1.25 var(--mono);letter-spacing:.6px;text-transform:uppercase;color:var(--sec)}
.tt{font-size:11px;font-weight:500;line-height:1.25;display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow:hidden}
.mini{font-size:10px}
.tile b{display:block;font-size:22px;font-weight:400;letter-spacing:-.01em;font-variant-numeric:tabular-nums;line-height:1.05}
.tile span{font:400 9px/1.4 var(--mono);letter-spacing:.6px;color:var(--sec);text-transform:uppercase}
.dr{display:flex;align-items:center;gap:6px}
.dr .d{width:7px;height:7px;border-radius:50%;flex:none}
.dr .tx{min-width:0;flex:1}
.dr .t1{font-size:12px;font-weight:500;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.dr .t2{font-size:10px;color:var(--sec);white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.dr .tm{font-size:10px;font-variant-numeric:tabular-nums;flex:none;white-space:nowrap}
.bar{height:3px;border-radius:1px;overflow:hidden;margin-top:4px}
.cc{position:absolute;border-radius:18px;background:#101010;border:1px solid #2E2C2B;padding:12px;color:#F4F1EF;font-family:%UI%}
.ctl{border-radius:12px;background:#1A1918;border:1px solid #2E2C2B;display:flex;align-items:center;gap:10px;padding:10px 12px;font-size:12px;font-weight:500}
.ctl .circ{width:30px;height:30px;border-radius:50%;display:flex;align-items:center;justify-content:center;flex:none}
""".replace("%UI%", B.UI_FONT)


def spark(t, w, h):
    """ActivitySparkline drawn flat: the active line, and needs-you dashed on the same scale."""
    hi = max(max(ACTIVE), 1)
    def pts(vals):
        return " ".join(f"{i * w / (len(vals) - 1):.1f},{h - v / hi * (h - 2) - 1:.1f}" for i, v in enumerate(vals))
    return (f'<svg width="{w}" height="{h}" viewBox="0 0 {w} {h}" style="display:block;overflow:visible">'
            f'<polyline points="{pts(ACTIVE)}" fill="none" stroke="{t["running"]}" stroke-width="1.5" stroke-linejoin="round" stroke-linecap="round"/>'
            f'<polyline points="{pts(NEEDS_LINE)}" fill="none" stroke="{t["needsInput"]}" stroke-width="1" stroke-dasharray="2 2"/></svg>')


def shell(t, x, y, w, h, inner):
    return (f'<div class="w" style="{B.theme_vars(t)}left:{x}px;top:{y}px;width:{w}px;height:{h}px">'
            f'<div class="in">{inner}</div></div>')


def head(t, title, tag="Demo"):
    tag_html = f'<span class="tag" style="color:{t["accent"]}">{B.esc(tag)}</span>' if tag else ""
    return f'<div class="hd">{B.icon("radiowaves", 11, t["accent"], 1.5)}<span>{B.esc(title)}</span>{tag_html}</div>'


def small(t, x, y):
    first = DROIDS[0]
    c = t["needsInput"]
    inner = (head(t, "Droid HUD") + '<div style="flex:1"></div>'
             f'<div style="display:flex;align-items:baseline;gap:6px"><span class="big" style="color:{c}">{NEEDS}</span>'
             f'<span class="lbl">need<br>you</span></div>'
             f'<div class="tt" style="margin-top:6px">{B.esc(first["title"])}</div>'
             f'<div class="mini" style="color:{c};margin-top:3px">{time_label(first)}</div>')
    return shell(t, x, y, SMALL, H, inner)


def row(t, s, sub=True):
    needs = s["state"] == "needsInput"
    if s["state"] in ("needsInput", "running", "queued"):
        right = (f'<span class="tm" style="color:{t["needsInput"] if needs else t["secondaryText"]};'
                 f'font-weight:{600 if needs else 400}">{time_label(s)}</span>')
    elif s.get("pullRequests"):
        right = f'<span class="tm" style="color:{t["secondaryText"]}">{B.icon("pr", 10, t["secondaryText"])} {len(s["pullRequests"])}</span>'
    else:
        right = ""
    dot = B.state_color(t, s["state"])
    sub_html = f'<div class="t2">{B.esc(subtitle(s))}</div>' if sub else ""
    return (f'<div class="dr"><span class="d" style="background:{dot}"></span><div class="tx">'
            f'<div class="t1">{B.esc(s["title"])}</div>{sub_html}</div>{right}</div>')


def tile(t, n, label, color):
    return f'<div class="tile"><b style="color:{color if n else t["secondaryText"]}">{n}</b><span>{label}</span></div>'


def credits_line(t, w):
    frac = min(1, CREDITS_TODAY / BUDGET)
    return (f'<div class="mini" style="display:flex;gap:4px;align-items:center;white-space:nowrap;font-weight:500">'
            f'{B.icon("bolt-circle", 11, t["accent"], 1.3)}'
            f'<span style="font-variant-numeric:tabular-nums">{B.credits(CREDITS_TODAY)}</span><span style="color:var(--sec)">today</span></div>'
            f'<div class="bar" style="width:{w}px;background:{B.rgba(t["secondaryText"], .25)}">'
            f'<div style="width:{frac * 100:.0f}%;height:100%;background:{t["accent"]}"></div></div>')


def medium(t, x, y):
    left = (head(t, "Droids") + '<div style="display:flex;gap:14px;margin-top:10px">'
            + tile(t, NEEDS, "need you", t["needsInput"]) + tile(t, RUNNING, "running", t["running"]) + '</div>'
            f'<div style="margin:10px 0 8px">{spark(t, 128, 22)}</div>' + credits_line(t, 128))
    rows = DROIDS[:4]
    body = "".join(row(t, s, sub=len(rows) <= 3) for s in rows)
    inner = (f'<div style="display:flex;gap:12px;height:100%"><div style="width:128px;flex:none">{left}</div>'
             f'<div style="flex:1;min-width:0;display:flex;flex-direction:column;gap:10px;padding-top:1px">{body}</div></div>')
    return shell(t, x, y, MEDIUM_W, H, inner)


def large(t, x, y):
    tiles = (tile(t, NEEDS, "need you", t["needsInput"]) + tile(t, RUNNING, "running", t["running"])
             + tile(t, QUEUED, "queued", t["queued"]) + tile(t, FINISHED_HOUR, "done 1h", t["text"])
             + (tile(t, QUIET, "quiet", t["danger"]) if QUIET else ""))
    # DroidBoardView asks for 7 rows, but only 5 two-line rows fit in a systemLarge widget at these sizes.
    rows = "".join(row(t, s) for s in DROIDS[:5])
    ws = sum(1 for w in B.SNAP["workstreams"] if w.get("status") == "running" or w.get("needsActionCount"))
    inner = (head(t, "Droid HUD") + f'<div style="display:flex;gap:18px;margin-top:10px">{tiles}</div>'
             f'<div style="margin:10px 0">{spark(t, MEDIUM_W - 30, 34)}</div>'
             f'<div style="height:1px;background:var(--border);margin-bottom:9px"></div>'
             f'<div style="display:flex;flex-direction:column;gap:6px;flex:1;overflow:hidden">{rows}</div>'
             f'<div style="display:flex;align-items:flex-end;margin-top:6px"><div>{credits_line(t, 200)}</div>'
             f'<span class="mini" style="margin-left:auto;color:var(--sec);display:flex;gap:4px;align-items:center">'
             f'{B.icon("stack", 11, t["secondaryText"], 1.2)}{ws} workstreams</span></div>')
    return shell(t, x, y, MEDIUM_W, LARGE_H, inner)


def watch(t, x, y):
    s = next(d for d in DROIDS if d["state"] == "running")
    c = t["running"]
    inner = (head(t, "Watching") + '<div style="flex:1"></div>'
             f'<div style="display:flex;gap:6px;align-items:center;font-size:12px;font-weight:600;color:{c}">'
             f'{B.icon("bolt", 13, c, 1.2)}Running</div>'
             f'<div class="tt" style="font-size:13px;font-weight:600;margin-top:5px;-webkit-line-clamp:3">{B.esc(s["title"])}</div>'
             f'<div class="mini" style="color:var(--sec);margin-top:4px">{time_label(s)}</div>')
    return shell(t, x, y, SMALL, H, inner)


def control_center(x, y):
    t = B.DARK
    label = f"{NEEDS} need{'s' if NEEDS == 1 else ''} you" if NEEDS else "All quiet"
    return (f'<div class="cc" style="left:{x}px;top:{y}px;width:300px">'
            f'<div style="margin:2px 2px 10px">{B.mono_caption("Control Center · macOS 26", t["secondaryText"], 9)}</div>'
            f'<div style="display:flex;flex-direction:column;gap:8px">'
            f'<div class="ctl"><span class="circ" style="background:{t["needsInput"]}">{B.icon("excl-bubble", 16, "#111111", 1.2)}</span>'
            f'<div><div>{label}</div><div style="font-size:10px;font-weight:400;color:{t["secondaryText"]};margin-top:2px">Next Droid</div></div></div>'
            f'<div class="ctl"><span class="circ" style="background:#2E2C2B">{B.icon("rect2", 15, "#F4F1EF", 1.3)}</span>'
            f'<div><div>Droid HUD</div><div style="font-size:10px;font-weight:400;color:{t["secondaryText"]};margin-top:2px">Toggle Droid HUD</div></div></div></div></div>')


def build_desktop():
    W, Hh = 1240, 580
    t = B.DARK
    x0, y0, gap = 40, 84, 20
    parts = [
        small(t, x0, y0), watch(t, x0 + SMALL + gap + 4, y0),
        medium(t, x0, y0 + H + gap + 26),
        large(t, x0 + MEDIUM_W + 40, y0),
        control_center(x0 + 2 * MEDIUM_W + 90, y0),
    ]
    caps = [
        B.caption(x0, y0 - 22, "Needs You · Watch a Droid (small)"),
        B.caption(x0, y0 + H + gap + 4, "Droid Fleet (medium)"),
        B.caption(x0 + MEDIUM_W + 40, y0 - 22, "Droid Board (large)"),
        B.caption(x0 + 2 * MEDIUM_W + 90, y0 - 22, "Controls"),
        B.caption(x0, y0 + LARGE_H + 30, "Widgets · Factory Dark theme (default)"),
    ]
    body = f'<div class="desktop"></div>{B.mac_menubar(W, app="Finder")}{"".join(parts)}{"".join(caps)}'
    return B.page(W, Hh, body, css=CSS, label_pos="bottom:20px;left:40px"), (W, Hh)


def theme_column(t, x, y, w, tagline):
    pad = (w - (SMALL + 16 + MEDIUM_W)) // 2
    stage = (f'<div style="position:relative;height:{H + 80}px;background:{B.SUNKEN};border:1px solid {B.HAIR};border-radius:4px">'
             f'<div style="position:absolute;left:14px;top:14px">{B.mono_caption("Small · Medium", B.MUTED)}</div>'
             f'{small(t, pad, 48)}{medium(t, pad + SMALL + 16, 48)}</div>')
    head_ = (f'<div class="row" style="margin-top:22px;align-items:baseline;gap:12px">'
             f'<span style="font:400 24px/1 {B.UI_FONT};letter-spacing:-.02em;color:{B.INK}">{B.esc(t["name"])}</span>'
             f'{B.mono_caption(t["id"] + tagline, B.MUTED)}</div>')
    return f'<div style="position:absolute;left:{x}px;top:{y}px;width:{w}px">{stage}{head_}</div>'


def build_themes():
    W, Hh = 1300, 560
    col_w = 590
    title = (f'<div style="position:absolute;left:40px;top:40px;width:900px">{B.mono_caption("Droid HUD · Widgets", B.MUTED)}'
             f'<div style="margin-top:14px;font:300 40px/1.05 {B.UI_FONT};letter-spacing:-.02em;color:{B.INK}">Widgets follow the HUD theme</div>'
             f'<div style="margin-top:12px;font:400 14px/1.45 {B.UI_FONT};color:{B.MUTED2}">'
             f'Same palette, type and hairlines as the HUD. Orange only for droids waiting on you.</div></div>')
    cols = theme_column(B.DARK, 40, 170, col_w, " · default") + theme_column(B.LIGHT, 40 + col_w + 40, 170, col_w, "")
    others = [B.THEMES[i]["name"] for i in B.THEME_ORDER if i not in ("factory", "factory-light")]
    foot = (f'<div style="position:absolute;left:40px;right:40px;top:{Hh - 58}px;padding-top:14px;border-top:1px dashed {B.HAIR2}">'
            f'{B.mono_caption("Also in the theme menu: " + " · ".join(others), B.MUTED2, wrap=True)}</div>')
    body = f'<div style="position:absolute;inset:0;background:{B.PAGE}"></div>{title}{cols}{foot}'
    return B.page(W, Hh, body, css=CSS, label_pos="top:40px;right:40px"), (W, Hh)


BUILDERS = {"widgets-desktop": build_desktop, "widgets-themes": build_themes}


def main(argv):
    for n in argv[1:] or list(BUILDERS):
        html_text, size = BUILDERS[n]()
        B.render(n, html_text, size)


if __name__ == "__main__":
    main(sys.argv)
