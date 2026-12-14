"""Render a dump (dump.lua) to a PNG: a labelled wireframe of the mocked UI, not game art.

Frames and textures are outlined or tinted boxes (atlas names as short labels where there is
no art), text is drawn glyph by glyph where the mock's metric put it, in its |c colours, |T
icons are small boxes, disabled buttons are grey, truncated text is clipped with a red
underline, and layout-check offenders are outlined in red.
"""
import hashlib, json, os
from PIL import Image, ImageDraw, ImageFont

FONT_FILES = ["/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", "/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf"]
_fonts = {}


def font(px):
    px = max(6, int(round(px)))
    if px not in _fonts:
        for f in FONT_FILES:
            if os.path.exists(f):
                _fonts[px] = ImageFont.truetype(f, px)
                break
        else:
            _fonts[px] = ImageFont.load_default()
    return _fonts[px]


def tint(name):
    h = hashlib.md5(name.encode()).digest()
    return (60 + h[0] % 80, 60 + h[1] % 80, 60 + h[2] % 80)


def rgb(c, a=1.0):
    return tuple(int(max(0, min(1, x)) * 255) for x in c[:3]) + (int(255 * a),)


def hexcol(s):
    try:
        return (int(s[2:4], 16), int(s[4:6], 16), int(s[6:8], 16), 255)
    except Exception:
        return None


def short(name, n=22):
    name = str(name).replace("\\", "/").split("/")[-1]
    return name if len(name) <= n else name[: n - 1] + "~"


def render(scene, out_png, title=None, crop=True, margin=24):
    W, H = int(scene["width"]), int(scene["height"])
    img = Image.new("RGBA", (W, H), (18, 18, 22, 255))
    d = ImageDraw.Draw(img, "RGBA")
    regs = scene["regions"]
    regs.sort(key=lambda e: (e["strata"], e["level"], e["layer"], e["sub"], e["id"]))
    bbox = None
    offenders = []
    for e in regs:
        if e.get("blizz") and e["kind"] in ("frame",) and not e.get("flags"):
            pass
        x, y, w, h = e["rect"]
        if w <= 0 or h <= 0:
            continue
        a = max(0.15, e.get("alpha") or 1)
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
        if k == "texture":
            if e.get("highlight"):
                continue
            if e.get("color"):
                c = e["color"]
                d.rectangle(box, fill=rgb(c, (c[3] if len(c) > 3 and c[3] is not None else 1) * a))
            elif e.get("atlas") or e.get("file"):
                name = e.get("atlas") or e.get("file")
                t = tint(name)
                big = (box[2] - box[0]) * (box[3] - box[1]) > 20000
                d.rectangle(box, fill=t + (int((25 if big else 70) * a),), outline=t + (int((90 if big else 200) * a),))
                if w > 40 and h > 12:
                    d.text((box[0] + 2, box[1] + 1), short(name), fill=(150, 150, 150, int(200 * a)), font=font(9))
        elif k in ("frame", "scroll"):
            bd = e.get("backdrop")
            if bd:
                d.rectangle(box, fill=rgb(bd.get("bg") or [0.05, 0.05, 0.05, 0.9], a * 0.9), outline=rgb(bd.get("border") or [0.3, 0.25, 0.2], a))
            elif not e.get("blizz"):
                d.rectangle(box, outline=(70, 70, 80, int(90 * a)))
        elif k in ("button", "editbox"):
            col = (150, 150, 160, 200) if e.get("enabled") is not False else (90, 90, 90, 160)
            d.rectangle(box, outline=col)
            if k == "editbox":
                d.rectangle(box, fill=(10, 10, 10, 160), outline=(120, 120, 140, 220))
                if e.get("text"):
                    d.text((box[0] + 4, box[1] + 2), e["text"], fill=(230, 230, 230, 255), font=font(12 * scene["scale"]))
        elif k == "text":
            size = e["size"]
            f = font(size * 0.92)
            base = rgb(e["color"])
            enabled = True
            for line in e["lines"]:
                ly = line["y"]
                for ch, gx, gw, col, icon in [(g + [None, None])[:5] for g in line["glyphs"]]:
                    if clip and (gx + gw < clip[0] or gx > clip[0] + clip[2]):
                        continue
                    if e.get("truncated") and not e.get("wrap") and gx + gw > x + w + 0.5:
                        continue
                    if icon:
                        d.rectangle([gx + 1, ly + 1, gx + gw - 1, ly + size - 1], outline=(200, 180, 90, 230), fill=(80, 70, 40, 160))
                        continue
                    c = hexcol(col) if col else base
                    d.text((gx, ly), ch, fill=c or base, font=f)
            if e.get("truncated"):
                d.line([x, y + h + 1, x + w, y + h + 1], fill=(255, 40, 40, 255), width=2)
        if e.get("flags"):
            offenders.append((box, e["flags"]))
    # disabled buttons: grey their area
    for e in regs:
        if e["kind"] == "button" and e.get("enabled") is False and e["rect"][2] > 0:
            x, y, w, h = e["rect"]
            d.rectangle([x, y, x + w, y + h], fill=(40, 40, 40, 110))
    for box, flags in offenders:
        d.rectangle(box, outline=(255, 40, 40, 255), width=2)
        d.text((box[0], max(0, box[1] - 11)), ",".join(sorted(set(flags))), fill=(255, 80, 80, 255), font=font(10))
    stamp = "Harness wireframe (not game art)"
    if title:
        stamp += "  |  " + title
    if crop and bbox:
        l = max(0, int(bbox[0] - margin)); t = max(0, int(bbox[1] - margin - 16))
        r = min(W, int(bbox[2] + margin)); b = min(H, int(bbox[3] + margin))
        img = img.crop((l, t, r, b))
        d = ImageDraw.Draw(img, "RGBA")
    d.rectangle([0, 0, len(stamp) * 7 + 10, 15], fill=(0, 0, 0, 200))
    d.text((4, 1), stamp, fill=(255, 210, 0, 255), font=font(11))
    img.convert("RGB").save(out_png)
    return out_png


if __name__ == "__main__":
    import sys
    scene = json.load(open(sys.argv[1]))
    render(scene, sys.argv[2])
