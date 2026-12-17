#!/usr/bin/env python3
"""Mockups of Droid HUD's widgets and Control Center control (HTML -> PNG via headless Chrome).

Uses the same demo snapshot, theme palette and helpers as build.py, and mirrors
WidgetSnapshot.make (Sources/DroidHUDCore/Integrations/WidgetSnapshot.swift) for what each
widget shows. Run: python3 design/mockups/widgets.py [widgets-desktop widgets-themes]
"""
import sys

import build as B

T0 = B.THEMES["midnight"]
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


def subtitle(s):
    if s["state"] == "needsInput":
        kind = (s.get("attention") or {}).get("kind")
        detail = {"permission": "Needs permission", "ask-user": "Has a question"}.get(kind, "Needs you")
    elif B.is_stalled(s):
        detail = "Quiet"
    else:
        detail = None
    parts = [p for p in (s.get("repo"), detail) if p]
    return " · ".join(parts) if parts else s["state"].capitalize()


def timer(s):
    if s["state"] == "needsInput":
        return B.clock(waited(s)), "needs"
    if s["state"] in ("running", "queued"):
        return B.clock(B.NOW - s["_created"]), "sec"
    return "", "sec"


CSS = """
.w{position:absolute;border-radius:22px;overflow:hidden;font-family:var(--font);color:var(--text);
  box-shadow:0 12px 34px rgba(0,0,0,.35),inset 0 0 0 .5px rgba(255,255,255,.14);padding:14px}
.w .bg{position:absolute;inset:0;background:var(--bg)}
.w .bg2{position:absolute;inset:0}
.w .in{position:relative;height:100%;display:flex;flex-direction:column}
.hd{display:flex;align-items:center;gap:4px;font-size:10px;font-weight:600;letter-spacing:.5px;text-transform:uppercase;color:var(--sec)}
.tag{margin-left:auto;font-size:9px;font-weight:500;text-transform:none;letter-spacing:0}
.big{font-size:44px;font-weight:800;font-variant-numeric:tabular-nums;line-height:1}
.lbl{font-size:11px;font-weight:600;color:var(--sec);line-height:1.15}
.tt{font-size:11px;font-weight:500;line-height:1.25;display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow:hidden}
.mini{font-size:10px}
.tile b{display:block;font-size:22px;font-weight:700;font-variant-numeric:tabular-nums;line-height:1.05}
.tile span{font-size:9px;font-weight:500;color:var(--sec);text-transform:uppercase}
.dr{display:flex;align-items:center;gap:6px}
.dr .d{width:7px;height:7px;border-radius:50%;flex:none}
.dr .tx{min-width:0;flex:1}
.dr .t1{font-size:12px;font-weight:500;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.dr .t2{font-size:10px;color:var(--sec);white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.dr .tm{font-size:10px;font-variant-numeric:tabular-nums;flex:none}
.bar{height:3px;border-radius:2px;background:var(--sec14);overflow:hidden;margin-top:3px}
.cap{position:absolute;font:600 12px/1.2 %UI%;color:#fff;text-shadow:0 1px 3px rgba(0,0,0,.6)}
.cc{position:absolute;border-radius:18px;background:rgba(40,40,52,.55);backdrop-filter:blur(30px) saturate(170%);
  box-shadow:0 18px 40px rgba(0,0,0,.4),inset 0 0 0 .5px rgba(255,255,255,.2);padding:12px;color:#fff;font-family:%UI%}
.ctl{border-radius:14px;background:rgba(255,255,255,.14);display:flex;align-items:center;gap:10px;padding:10px 12px;font-size:12px;font-weight:600}
.ctl .circ{width:30px;height:30px;border-radius:50%;display:flex;align-items:center;justify-content:center}
""".replace("%UI%", B.UI_FONT)


def spark(t, w, h):
    hi = max(max(ACTIVE), 1)
    def pts(vals):
        return [(i * w / (len(vals) - 1), h - v / hi * (h - 2) - 1) for i, v in enumerate(vals)]
    line = " ".join(f"{x:.1f},{y:.1f}" for x, y in pts(ACTIVE))
    need = " ".join(f"{x:.1f},{y:.1f}" for x, y in pts(NEEDS_LINE))
    gid = "wg" + t["id"] + str(w)
    return (f'<svg width="{w}" height="{h}" viewBox="0 0 {w} {h}" style="display:block;overflow:visible">'
            f'<defs><linearGradient id="{gid}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{t["running"]}" stop-opacity=".35"/>'
            f'<stop offset="1" stop-color="{t["running"]}" stop-opacity="0"/></linearGradient></defs>'
            f'<polygon points="0,{h} {line} {w},{h}" fill="url(#{gid})"/>'
            f'<polyline points="{line}" fill="none" stroke="{t["running"]}" stroke-width="1.5" stroke-linejoin="round"/>'
            f'<polyline points="{need}" fill="none" stroke="{t["needsInput"]}" stroke-width="1" stroke-dasharray="2 2"/></svg>')


def shell(t, x, y, w, h, inner):
    bg2 = f"linear-gradient(135deg,{B.rgba(t['accent'], .18)},transparent 50%)"
    scan = ('<div style="position:absolute;inset:0;background:repeating-linear-gradient(to bottom,rgba(0,0,0,.25) 0 1px,transparent 1px 3px)"></div>'
            if t["scanlines"] else "")
    return (f'<div class="w" style="{B.theme_vars(t)}left:{x}px;top:{y}px;width:{w}px;height:{h}px">'
            f'<div class="bg"></div><div class="bg2" style="background:{bg2}"></div>{scan}<div class="in">{inner}</div></div>')


def head(t, title, tag="Demo"):
    return (f'<div class="hd">{B.icon("radiowaves", 11, t["accent"], 1.5)}<span>{B.esc(title)}</span>'
            f'<span class="tag" style="color:{t["accent"]}">{B.esc(tag)}</span></div>')


def glowc(t, c):
    return f"text-shadow:0 0 8px {B.rgba(c, .7)};" if t["glow"] else ""


def small(t, x, y):
    first = DROIDS[0]
    c = t["needsInput"]
    inner = (head(t, "Droid HUD") + '<div style="flex:1"></div>'
             f'<div style="display:flex;align-items:baseline;gap:5px"><span class="big" style="color:{c};{glowc(t, c)}">{NEEDS}</span>'
             f'<span class="lbl">need<br>you</span></div>'
             f'<div class="tt" style="margin-top:4px">{B.esc(first["title"])}</div>'
             f'<div class="mini" style="color:{c};margin-top:2px">waiting {B.short_age(waited(first))}</div>')
    return shell(t, x, y, SMALL, H, inner)


def row(t, s, sub=True):
    tm, kind = timer(s)
    color = t["needsInput"] if kind == "needs" else t["secondaryText"]
    dot = B.state_color(t, s["state"])
    sh = f"box-shadow:0 0 5px {B.rgba(dot, .8)};" if t["glow"] else ""
    sub_html = f'<div class="t2">{B.esc(subtitle(s))}</div>' if sub else ""
    return (f'<div class="dr"><span class="d" style="background:{dot};{sh}"></span><div class="tx">'
            f'<div class="t1">{B.esc(s["title"])}</div>{sub_html}</div>'
            f'<span class="tm" style="color:{color};font-weight:{600 if kind == "needs" else 400}">{tm}</span></div>')


def tile(t, n, label, color):
    return f'<div class="tile"><b style="color:{color if n else t["secondaryText"]};{glowc(t, color) if n else ""}">{n}</b><span>{label}</span></div>'


def credits_line(t, w):
    frac = min(1, CREDITS_TODAY / BUDGET)
    return (f'<div class="mini" style="display:flex;gap:4px;align-items:center;white-space:nowrap">{B.icon("bolt-circle", 11, t["accent"], 1.3)}'
            f'<span>{B.credits(CREDITS_TODAY)}</span><span style="color:var(--sec)">today</span></div>'
            f'<div class="bar" style="width:{w}px"><div style="width:{frac * 100:.0f}%;height:100%;background:{t["accent"]}"></div></div>')


def medium(t, x, y):
    left = (head(t, "Droids") + '<div style="display:flex;gap:14px;margin-top:8px">'
            + tile(t, NEEDS, "need you", t["needsInput"]) + tile(t, RUNNING, "running", t["running"]) + '</div>'
            f'<div style="margin:8px 0 6px">{spark(t, 128, 22)}</div>' + credits_line(t, 128))
    rows = "".join(row(t, s, sub=False) for s in DROIDS[:4])
    inner = (f'<div style="display:flex;gap:12px;height:100%"><div style="width:128px;flex:none">{left}</div>'
             f'<div style="flex:1;min-width:0;display:flex;flex-direction:column;gap:9px;padding-top:2px">{rows}</div></div>')
    return shell(t, x, y, MEDIUM_W, H, inner)


def large(t, x, y):
    tiles = (tile(t, NEEDS, "need you", t["needsInput"]) + tile(t, RUNNING, "running", t["running"])
             + tile(t, QUEUED, "queued", t["queued"]) + tile(t, FINISHED_HOUR, "done 1h", t["text"])
             + (tile(t, QUIET, "quiet", t["danger"]) if QUIET else ""))
    rows = "".join(row(t, s) for s in DROIDS[:7])
    ws = sum(1 for w in B.SNAP["workstreams"] if w.get("status") == "running" or w.get("needsActionCount"))
    inner = (head(t, "Droid HUD · Demo", "") + f'<div style="display:flex;gap:16px;margin-top:8px">{tiles}</div>'
             f'<div style="margin:8px 0">{spark(t, MEDIUM_W - 28, 34)}</div>'
             f'<div style="height:1px;background:var(--sec14);margin-bottom:8px"></div>'
             f'<div style="display:flex;flex-direction:column;gap:6px;flex:1;overflow:hidden">{rows}</div>'
             f'<div style="display:flex;align-items:flex-end;margin-top:6px"><div>{credits_line(t, 200)}</div>'
             f'<span class="mini" style="margin-left:auto;color:var(--sec);display:flex;gap:4px;align-items:center">'
             f'{B.icon("stack", 11, t["secondaryText"], 1.2)}{ws} workstreams</span></div>')
    return shell(t, x, y, MEDIUM_W, LARGE_H, inner)


def watch(t, x, y):
    s = next(d for d in DROIDS if d["state"] == "running")
    c = t["running"]
    inner = (head(t, "Watching", "") + '<div style="flex:1"></div>'
             f'<div style="display:flex;gap:6px;align-items:center;font-size:12px;font-weight:700;color:{c};{glowc(t, c)}">'
             f'{B.icon("bolt", 13, c, 1.2)}Running</div>'
             f'<div class="tt" style="font-size:13px;font-weight:600;margin-top:4px;-webkit-line-clamp:3">{B.esc(s["title"])}</div>'
             f'<div class="mini" style="color:var(--sec);margin-top:3px">running {B.short_age(B.NOW - s["_created"])}</div>')
    return shell(t, x, y, SMALL, H, inner)


def control_center(x, y):
    t = T0
    return (f'<div class="cc" style="left:{x}px;top:{y}px;width:300px">'
            f'<div style="font-size:11px;font-weight:600;opacity:.7;margin:0 2px 8px">Control Center (macOS 26)</div>'
            f'<div style="display:flex;flex-direction:column;gap:8px">'
            f'<div class="ctl"><span class="circ" style="background:{t["needsInput"]}">{B.icon("excl-bubble", 16, "#1a1a1a", 1.2)}</span>'
            f'<div><div>{NEEDS} need you</div><div style="font-size:10px;font-weight:400;opacity:.7">Next Droid</div></div></div>'
            f'<div class="ctl"><span class="circ" style="background:rgba(255,255,255,.22)">{B.icon("rect2", 15, "#fff", 1.3)}</span>'
            f'<div><div>Droid HUD</div><div style="font-size:10px;font-weight:400;opacity:.7">Toggle the HUD</div></div></div></div></div>')


def build_desktop():
    W, Hh = 1240, 760
    t = T0
    x0, y0, gap = 40, 70, 20
    parts = [
        small(t, x0, y0), watch(t, x0 + SMALL + gap + 4, y0),
        medium(t, x0, y0 + H + gap),
        large(t, x0 + MEDIUM_W + 40, y0),
        control_center(x0 + 2 * MEDIUM_W + 90, y0 + 20),
    ]
    caps = [
        f'<div class="cap" style="left:{x0}px;top:{y0 - 22}px">Needs You · Watch a Droid (small)</div>',
        f'<div class="cap" style="left:{x0}px;top:{y0 + 2 * H + gap + 10}px">Droid Fleet (medium)</div>',
        f'<div class="cap" style="left:{x0 + MEDIUM_W + 40}px;top:{y0 - 22}px">Droid Board (large)</div>',
    ]
    desk = B.fake_windows([(820, 360, 380, 330, True), (520, 480, 300, 240, False)])
    body = f'<div class="desktop">{desk}</div>{B.mac_menubar(W)}{"".join(parts)}{"".join(caps)}'
    return B.page(W, Hh, body, css=CSS, label_pos="bottom:12px;left:12px"), (W, Hh)


def build_themes():
    ids = ["phosphor", "synthwave", "factory", "paper"]
    W, Hh = 2 * (SMALL + MEDIUM_W + 60) + 40, 2 * (H + 60) + 70
    cells = []
    for i, tid in enumerate(ids):
        t = B.THEMES[tid]
        col, rw = i % 2, i // 2
        x, y = 30 + col * (SMALL + MEDIUM_W + 70), 60 + rw * (H + 60)
        cells.append(small(t, x, y) + medium(t, x + SMALL + 16, y)
                     + f'<div class="cap" style="left:{x}px;top:{y + H + 8}px">{B.esc(t["name"])}</div>')
    title = f'<div class="cap" style="left:30px;top:22px;font-size:16px">Widgets follow the HUD theme</div>'
    body = f'<div class="desktop"></div>{title}{"".join(cells)}'
    return B.page(W, Hh, body, css=CSS, label_pos="top:16px;right:16px"), (W, Hh)


BUILDERS = {"widgets-desktop": build_desktop, "widgets-themes": build_themes}


def main(argv):
    for n in argv[1:] or list(BUILDERS):
        html_text, size = BUILDERS[n]()
        B.render(n, html_text, size)


if __name__ == "__main__":
    main(sys.argv)
