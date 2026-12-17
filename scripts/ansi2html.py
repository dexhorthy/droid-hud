#!/usr/bin/env python3
"""Turns a `tmux capture-pane -e -p` dump (text with ANSI SGR colors) into a standalone HTML page
that looks like a terminal window, for screenshots of `droidhud top`. Standard library only.

    python3 scripts/ansi2html.py capture.ans --cols 160 --rows 45 --title "droidhud top" > out.html
"""
import argparse
import html
import re
import sys

BASIC = ["#000000", "#cd3131", "#0dbc79", "#e5e510", "#2472c8", "#bc3fbc", "#11a8cd", "#e5e5e5",
         "#666666", "#f14c4c", "#23d18b", "#f5f543", "#3b8eea", "#d670d6", "#29b8db", "#ffffff"]


def xterm256(n):
    if n < 16:
        return BASIC[n]
    if n < 232:
        n -= 16
        levels = [0, 95, 135, 175, 215, 255]
        return "#%02x%02x%02x" % (levels[n // 36], levels[(n // 6) % 6], levels[n % 6])
    v = 8 + (n - 232) * 10
    return "#%02x%02x%02x" % (v, v, v)


def parse(text, rows):
    lines = []
    style = {}
    sgr = re.compile(r"\x1b\[([0-9;]*)m")
    for raw in text.split("\n")[:rows]:
        runs = []
        pos = 0
        for m in sgr.finditer(raw):
            if m.start() > pos:
                runs.append((dict(style), raw[pos:m.start()]))
            codes = [int(c) if c else 0 for c in m.group(1).split(";")]
            i = 0
            while i < len(codes):
                c = codes[i]
                if c == 0:
                    style = {}
                elif c == 1:
                    style["bold"] = True
                elif c == 2:
                    style["dim"] = True
                elif c == 3:
                    style["italic"] = True
                elif c == 4:
                    style["underline"] = True
                elif c == 7:
                    style["reverse"] = True
                elif c == 22:
                    style.pop("bold", None); style.pop("dim", None)
                elif c == 23:
                    style.pop("italic", None)
                elif c == 24:
                    style.pop("underline", None)
                elif c == 27:
                    style.pop("reverse", None)
                elif c in (38, 48) and i + 1 < len(codes):
                    key = "fg" if c == 38 else "bg"
                    if codes[i + 1] == 2 and i + 4 < len(codes):
                        style[key] = "#%02x%02x%02x" % tuple(codes[i + 2:i + 5]); i += 4
                    elif codes[i + 1] == 5 and i + 2 < len(codes):
                        style[key] = xterm256(codes[i + 2]); i += 2
                elif c == 39:
                    style.pop("fg", None)
                elif c == 49:
                    style.pop("bg", None)
                elif 30 <= c <= 37:
                    style["fg"] = BASIC[c - 30]
                elif 40 <= c <= 47:
                    style["bg"] = BASIC[c - 40]
                elif 90 <= c <= 97:
                    style["fg"] = BASIC[c - 90 + 8]
                elif 100 <= c <= 107:
                    style["bg"] = BASIC[c - 100 + 8]
                i += 1
            pos = m.end()
        if pos < len(raw):
            runs.append((dict(style), raw[pos:]))
        lines.append(runs)
    while len(lines) < rows:
        lines.append([])
    return lines


def css(s, fg, bg):
    f, b = s.get("fg", fg), s.get("bg", bg)
    if s.get("reverse"):
        f, b = b, f
    out = ["color:%s" % f, "background:%s" % b]
    if s.get("bold"):
        out.append("font-weight:700")
    if s.get("dim"):
        out.append("opacity:.6")
    if s.get("italic"):
        out.append("font-style:italic")
    if s.get("underline"):
        out.append("text-decoration:underline")
    return ";".join(out)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("capture")
    ap.add_argument("--cols", type=int, required=True)
    ap.add_argument("--rows", type=int, required=True)
    ap.add_argument("--title", default="droidhud top")
    ap.add_argument("--font-size", type=float, default=14)
    # DejaVu Sans Mono's block glyphs are 1.164em tall; matching it keeps charts and borders gapless.
    ap.add_argument("--line-height", type=float, default=16.3)
    ap.add_argument("--fg", default="#e5e5e5")
    ap.add_argument("--bg", default="auto")
    a = ap.parse_args()
    text = open(a.capture, encoding="utf-8", errors="replace").read()
    lines = parse(text, a.rows)
    if a.bg == "auto":
        # The most common background is the theme's; use it for the window so the edges match.
        counts = {}
        for runs in lines:
            for s, t in runs:
                if "bg" in s:
                    counts[s["bg"]] = counts.get(s["bg"], 0) + len(t)
        a.bg = max(counts, key=counts.get) if counts else "#0b0d14"
    body = []
    for runs in lines:
        parts = "".join('<span style="%s">%s</span>' % (css(s, a.fg, a.bg), html.escape(t)) for s, t in runs)
        body.append('<div class="l">%s</div>' % parts)
    cw = a.font_size * 0.6021
    width = int(round(a.cols * cw))
    height = int(round(a.rows * a.line_height))
    print("""<!doctype html><html><head><meta charset="utf-8"><style>
html{background:#151125}
body{margin:0;padding:36px 40px;min-height:100vh;box-sizing:border-box;background:linear-gradient(135deg,#3d2f7a 0%%,#1b1630 50%%,#0b0915 100%%)}
.win{display:inline-block;border-radius:12px;overflow:hidden;box-shadow:0 24px 60px rgba(0,0,0,.55),0 0 0 1px rgba(255,255,255,.08);background:%(bg)s}
.bar{height:34px;background:#1f1f24;display:flex;align-items:center;padding:0 14px;font:13px -apple-system,'Helvetica Neue',Arial,sans-serif;color:#a0a0a8;position:relative}
.dot{width:12px;height:12px;border-radius:50%%;margin-right:8px}
.t{position:absolute;left:0;right:0;text-align:center;pointer-events:none}
.term{padding:10px 12px;background:%(bg)s}
.screen{width:%(w)dpx;height:%(h)dpx;overflow:hidden;font-family:'DejaVu Sans Mono',monospace;font-size:%(fs)spx;line-height:%(lh)spx;color:%(fg)s;font-variant-ligatures:none}
.l{white-space:pre;height:%(lh)spx}
</style></head><body><div class="win"><div class="bar"><span class="dot" style="background:#ff5f57"></span><span class="dot" style="background:#febc2e"></span><span class="dot" style="background:#28c840"></span><span class="t">%(title)s</span></div>
<div class="term"><div class="screen">%(body)s</div></div></div></body></html>""" % dict(
        bg=a.bg, fg=a.fg, w=width, h=height, fs=a.font_size, lh=a.line_height, title=html.escape(a.title), body="\n".join(body)))
    # Size of the page area to crop to, for the caller.
    sys.stderr.write("%d %d\n" % (width + 24 + 80, height + 20 + 34 + 72))


if __name__ == "__main__":
    main()
