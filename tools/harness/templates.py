"""Read the Blizzard interface XML export into template skeletons for the mock.

Each named element (virtual template or named frame) becomes a plain dict:
widget type, inherits, mixins, size, anchors, key values, regions (layers),
child frames and scripts. wow.lua instantiates them. Only structure is read
here; behaviour comes from the Blizzard Lua the mock loads (see wow.lua,
BLIZZARD_LUA) or from the mock's own hand-written mixins.

Priority when two files define the same name: Camelot/ beats the shared
folder, which beats Mainline/ (the Forever client loads the Camelot game type).
"""
import os, re, sys
import xml.etree.ElementTree as ET

ROOT_DEFAULT = "/mnt/user-data/uploads/_forever_/BlizzardInterfaceCode/Interface/AddOns"
FRAME_TAGS = {"Frame", "Button", "CheckButton", "EditBox", "ScrollFrame", "Slider", "StatusBar",
              "DropdownButton", "EventFrame", "EventButton", "ItemButton", "Cooldown", "GameTooltip",
              "Model", "PlayerModel", "MessageFrame", "SimpleHTML", "ColorSelect", "DropDownToggleButton",
              "ScrollingMessageFrame", "ModelScene", "Minimap", "MovieFrame", "ContainedAlertFrame"}
REGION_TAGS = {"Texture", "FontString", "MaskTexture", "Line"}
SPECIAL_REGIONS = {"ButtonText", "NormalTexture", "PushedTexture", "HighlightTexture", "DisabledTexture",
                   "CheckedTexture", "DisabledCheckedTexture", "ThumbTexture", "BarTexture"}
FONT_SLOTS = {"NormalFont", "HighlightFont", "DisabledFont"}


def strip(tag):
    return tag.split("}", 1)[1] if "}" in tag else tag


def num(v):
    try:
        f = float(v)
        return int(f) if f == int(f) else f
    except (TypeError, ValueError):
        return None


def dims(el):
    """<Size x y/> or <Size><AbsDimension x y/></Size>"""
    x, y = el.get("x"), el.get("y")
    for c in el:
        if strip(c.tag) == "AbsDimension":
            x, y = c.get("x", x), c.get("y", y)
    return num(x), num(y)


def anchor(el):
    a = {"point": el.get("point")}
    for k in ("relativeTo", "relativeKey", "relativePoint"):
        if el.get(k) is not None:
            a[k] = el.get(k)
    a["x"], a["y"] = num(el.get("x")) or 0, num(el.get("y")) or 0
    for c in el:
        if strip(c.tag) == "Offset":
            x, y = dims(c)
            a["x"], a["y"] = x or 0, y or 0
    return a


def node(el, src):
    tag = strip(el.tag)
    n = {"tag": tag, "src": src}
    attrs = {}
    for k, v in el.attrib.items():
        k = strip(k)
        if k in ("name", "parentKey", "parentArray", "inherits", "mixin", "secureMixin"):
            n[k] = v
        elif k == "virtual":
            n["virtual"] = v == "true"
        elif k == "intrinsic":
            n["intrinsic"] = v == "true"
        else:
            attrs[k] = v
    if attrs:
        n["attrs"] = attrs
    for c in el:
        ct = strip(c.tag)
        if ct == "Size":
            n["size"] = dims(c)
        elif ct == "Anchors":
            n["anchors"] = [anchor(a) for a in c if strip(a.tag) == "Anchor"]
        elif ct == "KeyValues":
            n["keyvalues"] = [{"key": kv.get("key"), "value": kv.get("value"), "type": kv.get("type", "string")}
                              for kv in c if strip(kv.tag) == "KeyValue"]
        elif ct == "Layers":
            layers = []
            for layer in c:
                if strip(layer.tag) != "Layer":
                    continue
                items = [node(r, src) for r in layer if strip(r.tag) in REGION_TAGS]
                layers.append({"level": layer.get("level", "ARTWORK"),
                               "sub": num(layer.get("textureSubLevel")) or 0, "items": items})
            n["layers"] = layers
        elif ct == "Frames":
            n["frames"] = [node(f, src) for f in c if strip(f.tag) in FRAME_TAGS]
        elif ct == "Scripts":
            scripts = []
            for s in c:
                d = {"name": strip(s.tag)}
                for k in ("method", "function", "inherit", "intrinsicOrder"):
                    if s.get(k):
                        d[k] = s.get(k)
                body = (s.text or "").strip()
                if body:
                    d["body"] = body
                scripts.append(d)
            n["scripts"] = scripts
        elif ct in SPECIAL_REGIONS:
            n.setdefault("special", {})[ct] = node(c, src)
        elif ct in FONT_SLOTS:
            n.setdefault("fonts", {})[ct] = c.get("style")
        elif ct == "ScrollChild":
            kids = [node(f, src) for f in c if strip(f.tag) in FRAME_TAGS]
            if kids:
                n["scrollChild"] = kids[0]
        elif ct == "Animations":
            groups = []
            for g in c:
                if strip(g.tag) != "AnimationGroup":
                    continue
                anims = [{"tag": strip(a.tag), "parentKey": a.get("parentKey"), "childKey": a.get("childKey")} for a in g]
                groups.append({"parentKey": g.get("parentKey"), "looping": g.get("looping"), "inherits": g.get("inherits"), "anims": anims})
            n["anims"] = groups
        elif ct == "Color":
            n["color"] = [num(c.get(k)) if c.get(k) else (1 if k == "a" else 0) for k in ("r", "g", "b", "a")]
        elif ct == "TextInsets":
            n["textInsets"] = [num(c.get(k)) or 0 for k in ("left", "right", "top", "bottom")]
        elif ct == "FontString" and tag in ("EditBox", "Button"):
            n.setdefault("special", {})["FontString"] = node(c, src)
    return n


def priority(path):
    p = path.replace("\\", "/")
    if "/Camelot/" in p:
        return 3
    if "/Mainline/" in p:
        return 1
    return 2


def collect(root=ROOT_DEFAULT):
    out, prio = {}, {}
    for dirpath, _, files in os.walk(root):
        for fn in sorted(files):
            if not fn.endswith(".xml"):
                continue
            path = os.path.join(dirpath, fn)
            rel = os.path.relpath(path, root)
            try:
                tree = ET.parse(path)
            except ET.ParseError as e:
                print("templates.py: cannot parse %s: %s" % (rel, e), file=sys.stderr)
                continue
            def walk(el):
                for c in el:
                    t = strip(c.tag)
                    if t in FRAME_TAGS or t in REGION_TAGS or t == "Font":
                        name = c.get("name")
                        if name and "$" not in name:
                            n = node(c, rel)
                            pr = priority(rel)
                            if name not in out or pr >= prio[name]:
                                out[name], prio[name] = n, pr
                    elif t in ("Include", "Script"):
                        pass
            walk(tree.getroot())
    return out


def lua_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\r", "") + '"'


def to_lua(v):
    if v is None:
        return "nil"
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return repr(v)
    if isinstance(v, str):
        return lua_str(v)
    if isinstance(v, (list, tuple)):
        # keep positions (nil holes in size become false so # stays right)
        return "{" + ",".join("false" if x is None else to_lua(x) for x in v) + "}"
    if isinstance(v, dict):
        parts = []
        for k, x in v.items():
            if x is None:
                continue
            key = k if re.match(r"^[A-Za-z_][A-Za-z0-9_]*$", k) and k not in ("end", "function", "local", "nil", "true", "false") else "[" + lua_str(k) + "]"
            parts.append(key + "=" + to_lua(x))
        return "{" + ",".join(parts) + "}"
    raise TypeError(type(v))


def lua_source(root=ROOT_DEFAULT):
    t = collect(root)
    return "return " + to_lua(t), len(t)


if __name__ == "__main__":
    src, n = lua_source(sys.argv[1] if len(sys.argv) > 1 else ROOT_DEFAULT)
    print("-- %d templates" % n)
    for name in sys.argv[2:]:
        pass
    print(src[:2000])
