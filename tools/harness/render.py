"""Render a dump (dump.lua) to a PNG: a wireframe of the mocked UI styled to read like the game,
for people who don't read code. It is still not game art (stamped so).

The look:
- the window near-black, panels (list, details, insets) dark brown, 1 px outlines in muted bronze;
- list headers as slightly lighter bars, the selected row with a soft gold highlight;
- push buttons as rounded boxes: dark red when enabled, grey when disabled, with their text;
  dropdowns as dark boxes with a small arrow, check boxes as small squares (gold tick when on),
  the bottom tabs as dark tabs (the selected one lighter);
- text in its real colour, icons as small neutral squares;
- layout-check offenders outlined in bright red with a caption saying what is wrong;
- atlas and file names only with labels=True (run.py --shots DIR --labels).
"""
import json, os
from PIL import Image, ImageDraw, ImageFont

FONT_FILES = ["/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", "/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf"]
BOLD_FILES = ["/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"]
_fonts = {}

WINDOW = (14, 12, 10)          # near-black
PANEL = (36, 28, 21)           # dark brown
PANEL_LIGHT = (52, 41, 31)     # list header bars
BRONZE = (122, 98, 64)         # 1 px outlines
BRONZE_DIM = (84, 68, 46)
GOLD = (255, 209, 0)
SEL_FILL = (255, 209, 0, 46)   # the selected row
SEL_EDGE = (214, 176, 60, 200)
RED_BTN = (112, 22, 14)
RED_EDGE = (176, 70, 44)
GREY_BTN = (52, 50, 48)
GREY_EDGE = (92, 88, 84)
ICON = (78, 78, 78)
ICON_EDGE = (128, 128, 128)
OFFENDER = (255, 36, 36)


def font(px, bold=False):
    px = max(6, int(round(px)))
    key = (px, bold)
    if key not in _fonts:
        for f in (BOLD_FILES if bold else []) + FONT_FILES:
            if os.path.exists(f):
                _fonts[key] = ImageFont.truetype(f, px)
                break
        else:
            _fonts[key] = ImageFont.load_default()
    return _fonts[key]


def rgb(c, a=1.0):
    return tuple(int(max(0, min(1, x)) * 255) for x in c[:3]) + (int(255 * a),)


def hexcol(s):
    try:
        return (int(s[2:4], 16), int(s[4:6], 16), int(s[6:8], 16), 255)
    except Exception:
        return None


def short(name, n=26):
    name = str(name).replace("\\", "/").split("/")[-1]
    return name if len(name) <= n else name[: n - 1] + "~"


def A(c, a):
    return tuple(c[:3]) + (int(a),)


def texture_kind(e, root_area):
    """What a texture stands for in the picture."""
    name = (e.get("atlas") or e.get("file") or "")
    low = name.lower().replace("\\", "/")
    x, y, w, h = e["rect"]
    area = w * h
    if "tab" in low and "table" not in low:
        return "sidetab" if low == "common-sidetab" else "skip"   # (tabs are drawn by their button)
    if "recipe_active" in low or low.endswith("-selected") or "selection" in low:
        return "selection"
    if "recipe_hover" in low or "highlight" in low or "mask" in low and "skillbar" not in low:
        return "skip"
    if "professions-icon-skill-" in low:
        return "skillup"
    if "skillbar-mask" in low:
        return "barfill"
    if "skillbar" in low or "flipbook" in low or "flare" in low:
        return "skip" if "frame" not in low else "edge"
    if "checkmark" in low or "check-check" in low or "ui-checkbox-check" in low:
        return "tick"
    if "collapseexpand" in low or "listheader" in low:
        return "header"
    if "list-minus" in low or "list-plus" in low:
        return "foldmark"
    if "background" in low and area < 2000:
        return "skip"   # (a background drawn at a guessed atlas size: no picture)
    if "icons/" in low or name.isdigit() or "portrait" in low or low.endswith("/icon"):
        return "icon"
    if "border" in low and area < 12000 or "streaks" in low:
        return "skip"
    if "slot" in low and area < 6000:
        return "slot"
    if any(k in low for k in ("edge", "border", "nineslice", "metal", "insideframe", "inset", "frame-", "-frame", "corner", "divider")):
        return "edge"
    if "button" in low or "dropdown" in low or "arrow" in low or "scrollbar" in low or "minimal" in low:
        return "control"
    if area >= 0.45 * root_area:
        return "window"
    if area > 15000:
        return "panel"
    if name and w <= 64 and h <= 64 and "interface/" in low:
        return "icon"
    return "other"


COINS = {"goldicon": (232, 186, 40), "silvericon": (190, 196, 204), "coppericon": (184, 110, 60)}
SKILLUP = {"high": (255, 128, 64), "medium": (255, 255, 0), "low": (64, 191, 64), "easy": (64, 191, 64), "optimal": (255, 128, 64)}


def render(scene, out_png, title=None, crop=True, margin=24, labels=False):
    W, H = int(scene["width"]), int(scene["height"])
    img = Image.new("RGB", (W, H), (8, 7, 6))  # (RGB: the RGBA draw blends onto it)
    d = ImageDraw.Draw(img, "RGBA")
    regs = scene["regions"]
    root = regs[0] if regs else None
    rx, ry, rw, rh = root["rect"] if root else (0, 0, W, H)
    root_area = max(1, rw * rh)
    regs.sort(key=lambda e: (e["strata"], e["level"], e["layer"], e["sub"], e["id"]))
    byid = {e["id"]: e for e in regs}
    bbox = None
    offenders = []
    deferred_text = []

    # the window: near-black with a bronze edge
    if root:
        d.rectangle([rx, ry, rx + rw, ry + rh], fill=A(WINDOW, 255), outline=A(BRONZE, 255))

    for e in regs:
        x, y, w, h = e["rect"]
        if w <= 0 or h <= 0:
            continue
        a = max(0.2, e.get("alpha") or 1)
        clip = e.get("clip")
        box = [x, y, x + w, y + h]
        if clip:
            cx, cy, cw, ch = clip
            box = [max(box[0], cx), max(box[1], cy), min(box[2], cx + cw), min(box[3], cy + ch)]
            if box[2] <= box[0] or box[3] <= box[1]:
                continue
        if not e.get("blizz") or e["kind"] == "text":
            bbox = box[:] if bbox is None else [min(bbox[0], box[0]), min(bbox[1], box[1]), max(bbox[2], box[2]), max(bbox[3], box[3])]
        k = e["kind"]
        role = e.get("role")
        if k == "texture":
            if e.get("highlight"):
                continue
            tk = texture_kind(e, root_area)
            name = e.get("atlas") or e.get("file")
            if e.get("color") and not name:
                c = e["color"]
                ca = (c[3] if len(c) > 3 and c[3] is not None else 1) * a
                # a flat colour fill (the flat look): drawn as it is, but never brighter than a panel
                if (box[2] - box[0]) * (box[3] - box[1]) > 0.45 * root_area:
                    d.rectangle(box, fill=A(WINDOW, 255))
                else:
                    d.rectangle(box, fill=rgb(c, ca))
            elif tk == "window":
                d.rectangle(box, fill=A(WINDOW, 255 * a))
            elif tk == "panel":
                d.rectangle(box, fill=A(PANEL, 255 * a), outline=A(BRONZE, 220 * a))
            elif tk == "edge":
                if w <= 6 or h <= 6:
                    d.rectangle(box, fill=A(BRONZE_DIM, 200 * a))
                else:
                    d.rectangle(box, outline=A(BRONZE, 200 * a))
            elif tk == "header":
                d.rectangle(box, fill=A(PANEL_LIGHT, 255 * a), outline=A(BRONZE_DIM, 255 * a))
            elif tk == "selection":
                d.rounded_rectangle(box, radius=3, fill=SEL_FILL, outline=SEL_EDGE)
            elif tk == "sidetab":
                d.rounded_rectangle([box[0] + 4, box[1] + 4, box[2] - 4, box[3] - 4], radius=5, fill=A((26, 21, 16), 255 * a), outline=A(BRONZE, 220 * a))
            elif tk == "barfill":
                d.rectangle(box, fill=A((46, 92, 150), 230 * a))
            elif tk == "skillup":
                lvl = (name or "").lower().rsplit("-", 1)[-1]
                col = SKILLUP.get(lvl, (200, 200, 200))
                cx, cy, r = (box[0] + box[2]) / 2, (box[1] + box[3]) / 2, min(w, h, 14) / 2.6
                d.polygon([(cx, cy - r), (cx + r, cy), (cx, cy + r), (cx - r, cy)], fill=A(col, 255 * a))
            elif tk == "foldmark":
                cx, cy, r = (box[0] + box[2]) / 2, (box[1] + box[3]) / 2, min(w, h) / 4
                d.line([(cx - r, cy), (cx + r, cy)], fill=A(GOLD, 230 * a), width=2)
                if "plus" in (name or "").lower():
                    d.line([(cx, cy - r), (cx, cy + r)], fill=A(GOLD, 230 * a), width=2)
            elif tk == "tick":
                cx, cy = (box[0] + box[2]) / 2, (box[1] + box[3]) / 2
                s = min(w, h) * 0.3
                d.line([(cx - s, cy), (cx - s * 0.2, cy + s * 0.8), (cx + s, cy - s)], fill=A(GOLD, 255 * a), width=2)
            elif tk in ("icon", "slot"):
                if w <= 80 and h <= 80:
                    d.rectangle(box, fill=A(ICON, 255 * a), outline=A(ICON_EDGE, 255 * a))
            else:
                pass  # controls' own art (drawn by their button), other art: left out (labels=True names it)
            if labels and name and w > 40 and h > 10:
                d.text((box[0] + 2, box[1] + 1), short(name), fill=(150, 140, 120, 200), font=font(9))
        elif k in ("frame", "scroll"):
            bd = e.get("backdrop")
            if bd:
                bg = bd.get("bg")
                fill = rgb(bg, a * 0.95) if bg else A(PANEL, 240 * a)
                d.rectangle(box, fill=fill, outline=A(BRONZE, 220 * a))
        elif k in ("button", "editbox"):
            enabled = e.get("enabled") is not False
            if k == "editbox":
                d.rounded_rectangle(box, radius=3, fill=(10, 9, 8, 255), outline=A(BRONZE, 255))
                if e.get("text"):
                    d.text((box[0] + 5, box[1] + 3), e["text"], fill=(235, 235, 235, 255), font=font(12 * scene["scale"]))
            elif role == "button":
                d.rounded_rectangle(box, radius=4, fill=A(RED_BTN if enabled else GREY_BTN, 255), outline=A(RED_EDGE if enabled else GREY_EDGE, 255))
            elif role == "dropdown":
                d.rounded_rectangle(box, radius=3, fill=(24, 20, 16, 255), outline=A(BRONZE, 255))
                ax, ay = box[2] - 10, (box[1] + box[3]) / 2
                d.polygon([(ax - 4, ay - 2), (ax + 4, ay - 2), (ax, ay + 3)], fill=A(GOLD, 220))
            elif role == "check":
                s = min(w, h, 18)
                cx, cy = (box[0] + box[2]) / 2, (box[1] + box[3]) / 2
                sq = [cx - s / 2, cy - s / 2, cx + s / 2, cy + s / 2]
                d.rectangle(sq, fill=(16, 14, 12, 255), outline=A(BRONZE, 255))
                if e.get("checked"):
                    d.line([(sq[0] + 3, cy), (cx - 1, sq[3] - 3), (sq[2] - 2, sq[1] + 2)], fill=A(GOLD, 255), width=2)
            elif role == "tab":
                fill = PANEL_LIGHT if e.get("selected") else (26, 21, 16)
                d.rounded_rectangle([box[0], box[1], box[2], box[3]], radius=4, fill=A(fill, 255), outline=A(BRONZE, 255))
            elif role == "header":
                d.rectangle(box, fill=A(PANEL_LIGHT, 255), outline=A(BRONZE_DIM, 255))
            elif role == "row":
                if e.get("selected"):
                    d.rounded_rectangle(box, radius=3, fill=SEL_FILL, outline=SEL_EDGE)
            elif role == "icon":
                if w <= 80 and h <= 80:
                    d.rectangle(box, fill=A(ICON, 255), outline=A(ICON_EDGE, 255))
            if not enabled and role in ("button", "dropdown"):  # (the selected tab is disabled in the game too: its text stays bright)
                e["_disabled"] = True
        elif k == "text":
            deferred_text.append((e, box))
            continue
        if e.get("flags"):
            offenders.append((box, e["flags"], e))

    # text last, so it reads on top of every box: its real colour, grey on a disabled button
    for e, box in deferred_text:
        x, y, w, h = e["rect"]
        clip = e.get("clip")
        size = e["size"]
        f = font(size * 0.9)
        base = rgb(e["color"])
        parent = byid.get(e.get("parent"))
        disabled = parent is not None and parent.get("_disabled")
        cut = e.get("truncated") and not e.get("wrap")
        for line in e["lines"]:
            ly = line["y"]
            glyphs = [(g + [None, None])[:5] for g in line["glyphs"]]
            if cut:
                # as the game draws a cut line: what fits, then "..."
                ell = d.textlength("...", font=f)
                keep = [g for g in glyphs if g[1] + g[2] <= x + w - ell + 0.5]
                lastx = (keep[-1][1] + keep[-1][2]) if keep else x
                glyphs = keep + [("...", lastx, ell, None, None)]
            for ch, gx, gw, col, icon in glyphs:
                if clip and (gx + gw < clip[0] or gx > clip[0] + clip[2] or ly < clip[1] - 1 or ly + size * 0.8 > clip[1] + clip[3] + 1):
                    continue
                if icon:
                    s = min(gw, size) - 2
                    il = str(icon).lower()
                    coin = COINS.get(next((k for k in COINS if k in il), None))
                    if coin:
                        # a coin: a small disc in its metal's colour, on the text's line
                        d.ellipse([gx + 1, ly + 2, gx + 1 + s - 1, ly + 1 + s], fill=A(coin, 255), outline=A((40, 30, 10), 255))
                    else:
                        d.rectangle([gx + 1, ly + 1, gx + 1 + s, ly + 1 + s], fill=A(ICON, 255), outline=A(ICON_EDGE, 255))
                    continue
                c = (hexcol(col) if col else None) or base
                if disabled:
                    c = (128, 128, 128, 255)
                d.text((gx, ly), ch, fill=c, font=f)
        if e.get("truncated"):
            d.line([x, y + h + 1, x + w, y + h + 1], fill=A(OFFENDER, 200), width=1)
        if e.get("flags"):
            offenders.append((box, e["flags"], e))

    # layout offenders: bright red with what's wrong; accepted ones (allowlist) amber, "(allowed)"
    for box, flags, e in offenders:
        bad = sorted(set(f for f in flags if not f.startswith("~")))
        ok = sorted(set(f[1:] for f in flags if f.startswith("~")) - set(bad))
        edge, back, fg = (OFFENDER, (60, 0, 0, 230), (255, 120, 120, 255)) if bad else ((210, 150, 40), (50, 34, 0, 220), (240, 190, 90, 255))
        d.rectangle([box[0] - 1, box[1] - 1, box[2] + 1, box[3] + 1], outline=A(edge, 255), width=2 if bad else 1)
        cap = ", ".join(bad) if bad else ", ".join(ok) + " (allowed)"
        fw = font(10, bold=True)
        tw = d.textlength(cap, font=fw)
        ty = max(0, box[1] - 14)
        d.rectangle([box[0] - 1, ty, box[0] + tw + 5, ty + 13], fill=back)
        d.text((box[0] + 2, ty), cap, fill=fg, font=fw)

    stamp = "Harness wireframe (not game art)"
    if title:
        stamp += "  |  " + title
    if crop and bbox:
        l = max(0, int(bbox[0] - margin)); t = max(0, int(bbox[1] - margin - 18))
        r = min(W, int(bbox[2] + margin)); b = min(H, int(bbox[3] + margin))
        img = img.crop((l, t, r, b))
        d = ImageDraw.Draw(img, "RGBA")
    fs = font(11, bold=True)
    d.rectangle([0, 0, d.textlength(stamp, font=fs) + 10, 16], fill=(0, 0, 0, 230))
    d.text((5, 1), stamp, fill=A(GOLD, 255), font=fs)
    img.save(out_png)
    return out_png


if __name__ == "__main__":
    import sys
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    scene = json.load(open(args[0]))
    render(scene, args[1], labels="--labels" in sys.argv)
