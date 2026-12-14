"""python3 tools/harness/run.py --shots DIR: one wireframe PNG per page.

Pages: a crafting profession (Tailoring), Fishing and Mining (browsed from the overview), each
tab with a representative row selected; the overview; the Nodewalker window's pages. Game-template
mode, and the flat mode for the crafting profession only (cheap). Deterministic: the same
character and clock every run.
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


def shoot(lua, outdir, name, root="SC.frame()"):
    lua.execute('SHOT_ROOT = %s; SHOT_FIND = LAYOUT.check(SHOT_ROOT); SHOT_JSON = WOW.dumpJSON(SHOT_ROOT, SHOT_FIND)' % root)
    g = lua.globals()
    scene = json.loads(g.SHOT_JSON)
    if not scene["regions"]:
        print("  %-60s nothing visible: no picture" % name)
        return None
    path = os.path.join(outdir, slug(name) + ".png")
    render.render(scene, path, title=name)
    nfind = len(list(g.SHOT_FIND.values()))
    print("  %-60s %3d layout findings  %s" % (name, nfind, path))
    return path


CHAR = 'SC.character{ profs = { %s }, known = { tailoring = "trainer", cooking = "trainer" }, bags = { [2589] = 30, [2592] = 10 }, money = 123456 }'


def profession_pages(outdir, key, rank, no_templates=False):
    mode = "flat" if no_templates else "game"
    lua = fresh(no_templates)
    profs = "%s = %d" % (key, rank)
    if key == "fishing":
        profs += ", cooking = %d" % max(1, rank - 40)
    lua.execute(CHAR % profs)
    lua.execute("SC.load()")
    if key == "mining":
        lua.execute('SC.overview(); SC.tab("Leveling"); SC.pick(SC.menu(SC.dropdowns()[1].button), "Mining")')
    else:
        lua.execute('SC.open(%s)' % R.lua_str(key))
    tabs = [t.text for t in lua.eval("SC.tabs()").values()]
    for tab in tabs:
        lua.execute('SC.tab(%s)' % R.lua_str(tab))
        # a representative row: the second one (the first is often the shopping list)
        lua.execute('local r = SC.rows(); local x = r[2] or r[1]; if x then x.button:Click(); SC.settle(0.1) end')
        shoot(lua, outdir, "%s-%s-%d-%s" % (mode, key, rank, tab))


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


def main(outdir):
    t0 = time.time()
    os.makedirs(outdir, exist_ok=True)
    profession_pages(outdir, "tailoring", 150)
    profession_pages(outdir, "fishing", 150)
    profession_pages(outdir, "mining", 150)
    overview_pages(outdir)
    window_pages(outdir)
    profession_pages(outdir, "tailoring", 150, no_templates=True)
    print("shots: %s (%.1fs)" % (outdir, time.time() - t0))
    return 0
