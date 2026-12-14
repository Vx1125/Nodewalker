"""python3 tools/harness/run.py --shots DIR [--labels]: one wireframe PNG per page.

Pages: every profession at skill 150 (crafting ones open, Mining and Herbalism browsed from the
overview, Fishing open), each tab with a representative row selected (and Tailoring's Shopping
list); the overview; the Nodewalker window's pages, Routes and the route editor. Game-template
mode, and the flat mode for Tailoring. Deterministic: the same character and clock every run.
--labels writes atlas and file names on the art.
"""
import json, os, re, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import run as R  # noqa: E402
import render  # noqa: E402


def slug(s):
    return re.sub(r"[^a-z0-9]+", "-", str(s).lower()).strip("-")


def fresh(no_templates=False):
    lua = R.runtime(no_templates=no_templates)
    for f in ("scenario.lua", "layout.lua", "dump.lua"):
        lua.execute('dofile(HARNESS_DIR .. "/%s")' % f)
    return lua


LABELS = False


def shoot(lua, outdir, name, root="SC.frame()"):
    import suite
    allow = suite.load_allowlist()
    lua.execute('SHOT_ROOT = %s; SHOT_FIND = LAYOUT.check(SHOT_ROOT)' % root)
    g = lua.globals()
    # findings on the allowlist are drawn as accepted (amber), the rest as offenders (red)
    for f in g.SHOT_FIND.values():
        if suite.allowed(allow, {"kind": f.kind, "path": f.path, "text": f.text or ""}):
            f.kind = "~" + f.kind
    lua.execute('SHOT_JSON = WOW.dumpJSON(SHOT_ROOT, SHOT_FIND)')
    scene = json.loads(g.SHOT_JSON)
    if not scene["regions"]:
        print("  %-60s nothing visible: no picture" % name)
        return None
    path = os.path.join(outdir, slug(name) + ".png")
    render.render(scene, path, title=name, labels=LABELS)
    kinds = [f.kind for f in g.SHOT_FIND.values()]
    nfind = sum(1 for k in kinds if not k.startswith("~"))
    print("  %-60s %3d layout findings (+%d allowlisted)  %s" % (name, nfind, len(kinds) - nfind, path))
    return path


CHAR = 'SC.character{ profs = { %s }, known = { alchemy = "trainer", blacksmithing = "trainer", enchanting = "trainer", engineering = "trainer", leatherworking = "trainer", tailoring = "trainer", cooking = "trainer", firstaid = "trainer" }, bags = { [2589] = 30, [2592] = 10, [2840] = 20, [2318] = 20 }, money = 123456 }'


def profession_pages(outdir, key, rank, no_templates=False):
    mode = "flat" if no_templates else "game"
    lua = fresh(no_templates)
    profs = "%s = %d" % (key, rank)
    if key == "fishing":
        profs += ", cooking = %d" % max(1, rank - 40)
    lua.execute(CHAR % profs)
    lua.execute("SC.load()")
    if key in ("mining", "herbalism", "skinning"):
        lua.execute('SC.overview(); SC.tab("Leveling"); SC.browse(%s)' % R.lua_str(key.capitalize()))
    else:
        lua.execute('SC.open(%s)' % R.lua_str(key))
    tabs = [t.text for t in lua.eval("SC.tabs()").values()]
    for tab in tabs:
        lua.execute('SC.tab(%s)' % R.lua_str(tab))
        # a representative row: the second one (the first is often the shopping list)
        lua.execute('local r = SC.rows(); local x = r[2] or r[1]; if x then x.button:Click(); SC.settle(0.1) end')
        shoot(lua, outdir, "%s-%s-%d-%s" % (mode, key, rank, tab))
        if tab == "Leveling" and lua.eval('(function() for i, r in ipairs(SC.rows()) do if r.text == "Shopping list" then SC.select(i) return true end end end)()'):
            shoot(lua, outdir, "%s-%s-%d-%s-shopping-list" % (mode, key, rank, tab))


def overview_pages(outdir):
    lua = fresh()
    lua.execute(CHAR % "tailoring = 120, herbalism = 100")
    lua.execute("SC.load(); SC.overview()")
    shoot(lua, outdir, "game-overview")
    lua.execute('SC.tab("Leveling")')
    shoot(lua, outdir, "game-overview-leveling")


def window_pages(outdir):
    lua = fresh()
    lua.execute(CHAR % "tailoring = 120, mining = 80, fishing = 60, cooking = 50")
    lua.execute("SC.load()")
    tabs = [(t.key, t.label) for t in lua.eval("WOW.windowTabs or {}").values()]
    for key, label in tabs:
        lua.execute('local w = rawget(_G, "NodewalkerWindow"); if not w:IsShown() then w:Show() end; SC.NW.ShowTab(%s); SC.settle(0.5)' % R.lua_str(key))
        shoot(lua, outdir, "game-window-%s" % key, root='rawget(_G, "NodewalkerWindow")')
    lua.execute('SC.NW.ShowRoutes(false); SC.settle(0.5)')
    shoot(lua, outdir, "game-window-routes", root='rawget(_G, "NodewalkerWindow")')
    lua.execute('SC.NW.OpenRouteEditor(1429); SC.settle(0.5)')
    shoot(lua, outdir, "game-route-editor", root='rawget(_G, "NodewalkerBigMap")')


PROFESSIONS = ["alchemy", "blacksmithing", "enchanting", "engineering", "leatherworking", "tailoring", "cooking", "firstaid",
               "fishing", "mining", "herbalism"]


def main(outdir, labels=False):
    global LABELS
    LABELS = labels
    t0 = time.time()
    os.makedirs(outdir, exist_ok=True)
    for key in PROFESSIONS:
        profession_pages(outdir, key, 150)
    overview_pages(outdir)
    window_pages(outdir)
    profession_pages(outdir, "tailoring", 150, no_templates=True)
    print("shots: %s (%.1fs)" % (outdir, time.time() - t0))
    return 0
