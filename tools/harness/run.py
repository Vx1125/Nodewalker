#!/usr/bin/env python3
"""Headless Nodewalker harness.

  python3 tools/harness/run.py                 load the whole addon, report errors and unmocked APIs
  python3 tools/harness/run.py --no-templates  the same with every game template and atlas missing
  python3 tools/harness/run.py --strict        unmocked methods and unknown globals are errors
  python3 tools/harness/run.py --all           run the test suite (tools/harness/tests/*.lua)
  python3 tools/harness/run.py tests/x.lua     run some test files
  python3 tools/harness/run.py --shots DIR     render every page to PNG wireframes (--labels: atlas names)

Exit status: non-zero on any Lua error (or a failed test).
"""
import argparse, glob, json, os, re, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, HERE)
import templates  # noqa: E402

BLIZZ = os.environ.get("NW_BLIZZARD_ROOT", templates.ROOT_DEFAULT)
CACHE = os.environ.get("NW_HARNESS_CACHE") or os.path.join("/tmp", "nw_harness_cache")


def prepare():
    """Template skeletons and the export's atlas names, cached by the export's mtime."""
    os.makedirs(CACHE, exist_ok=True)
    stamp = str(max((os.path.getmtime(p) for p in glob.glob(BLIZZ + "/**/*", recursive=True)), default=0))
    stamp += str(os.path.getmtime(os.path.join(HERE, "templates.py")))
    tfile = os.path.join(CACHE, "templates.lua")
    afile = os.path.join(CACHE, "atlases.lua")
    sfile = os.path.join(CACHE, "stamp")
    if not (os.path.exists(sfile) and open(sfile).read() == stamp and os.path.exists(tfile) and os.path.exists(afile)):
        src, _ = templates.lua_source(BLIZZ)
        open(tfile, "w").write(src)
        names = set()
        for p in glob.glob(BLIZZ + "/**/*", recursive=True):
            if not os.path.isfile(p) or not p.endswith((".xml", ".lua")):
                continue
            text = open(p, encoding="utf-8", errors="replace").read()
            names.update(re.findall(r'atlas="([^"]+)"', text))
            names.update(re.findall(r'SetAtlas\(\s*"([^"]+)"', text))
            names.update(re.findall(r'"([A-Za-z_][\w-]*-[\w-]+)"', text))  # atlas-like strings in tables
        body = ",".join('["%s"]=true' % n.replace("\\", "\\\\").replace('"', '\\"') for n in sorted(names))
        open(afile, "w").write("return {" + body + "}")
        open(sfile, "w").write(stamp)
    return tfile, afile


def runtime(strict=False, no_templates=False, track_sites=False):
    import lupa.lua51 as lupa
    lua = lupa.LuaRuntime(unpack_returned_tuples=True)
    tfile, afile = prepare()
    g = lua.globals()
    g.HARNESS_DIR = HERE
    g.TEMPLATES_FILE = tfile
    g.BLIZZARD_ROOT = BLIZZ
    g.REPO_ROOT = REPO
    lua.execute('KNOWN_ATLASES = dofile(%s)' % lua_str(afile))
    lua.execute('WOW = { strict = %s, templatesOff = %s, trackSites = %s }' % (
        "true" if strict else "false", "true" if no_templates else "false", "true" if track_sites else "false"))
    lua.execute('dofile(HARNESS_DIR .. "/wow.lua")')
    lua.execute('dofile(HARNESS_DIR .. "/load.lua")')
    return lua


def lua_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def report(lua, title, top=25, quiet=False):
    """Print errors, swallowed errors and unmocked APIs; return the number of Lua errors."""
    W = lua.globals().WOW
    errs = list(W.errors.values())
    print("== %s" % title)
    files = dict(W.loadedFiles.items()) if W.loadedFiles else {}
    bad = [f for f, st in files.items() if st != "ok" and not st.startswith("skipped")]
    print("files loaded: %d, failed: %d %s" % (len(files), len(bad), bad if bad else ""))
    blz = dict(W.blizzardFiles.items())
    nb = [f for f, st in blz.items() if st != "ok"]
    if nb:
        print("Blizzard Lua not loaded cleanly: %s" % nb)
    print("Lua errors: %d" % len(errs))
    for e in errs[:40]:
        print("  [%s] (%s) %s" % (e.origin, e.ctx, e.msg))
        if not quiet:
            tr = str(e.trace).split("\n")
            for line in tr[1:7]:
                print("        " + line.strip())
    sw = list(W.swallowed.values())
    real = [s for s in sw if not s.mock]
    print("errors the addon caught with pcall: %d (+%d expected: templates/atlases missing in this mode)" % (len(real), len(sw) - len(real)))
    seen = {}
    for s in real:
        k = (s.site, s.msg)
        seen[k] = seen.get(k, 0) + 1
    for (site, msg), n in sorted(seen.items(), key=lambda x: -x[1])[:15]:
        print("  %4dx  %s  %s" % (n, site, msg[:160]))
    chat_err = [c for c in W.chat.values() if "error in" in str(c.text)]
    if chat_err:
        print("addon reported errors in chat: %d" % len(chat_err))
        for c in chat_err[:10]:
            print("  " + str(c.text)[:200])
    um = [(e.kind, e.name, e.n, dict(e.sites.items())) for e in W.unmocked.values()]
    um.sort(key=lambda x: -x[2])
    kinds = {}
    for k, _, n, _ in um:
        kinds[k] = kinds.get(k, 0) + 1
    print("unmocked (distinct names by kind): %s" % ", ".join("%s %d" % kv for kv in sorted(kinds.items())))
    main_ = [x for x in um if x[0] != "key"]
    keys = [x for x in um if x[0] == "key"]
    for k, name, n, sites in main_[:top]:
        s = sorted(sites.items(), key=lambda x: -x[1])[:2]
        print("  %6d  %-14s %-48s %s" % (n, k, name[:48], "; ".join("%s x%d" % x for x in s)))
    if keys:
        print("  (+%d reads of capitalised fields that weren't there, e.g. %s: optional template parts, mostly)" % (
            sum(x[2] for x in keys), ", ".join(x[1] for x in keys[:4])))
    return len(errs) + len(chat_err)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--strict", action="store_true")
    ap.add_argument("--no-templates", action="store_true")
    ap.add_argument("--all", action="store_true", help="run every test in tests/")
    ap.add_argument("--shots", metavar="DIR")
    ap.add_argument("--labels", action="store_true", help="--shots: write atlas and file names on the art")
    ap.add_argument("--top", type=int, default=25)
    ap.add_argument("--json", metavar="FILE", help="write the load report as JSON")
    ap.add_argument("tests", nargs="*")
    a = ap.parse_args()
    if a.shots:
        import shots
        sys.exit(shots.main(a.shots, labels=a.labels))
    if a.all or a.tests:
        import suite
        files = a.tests or sorted(glob.glob(os.path.join(HERE, "tests", "*.lua")))
        sys.exit(suite.run(files, strict=a.strict))
    t0 = time.time()
    lua = runtime(strict=a.strict, no_templates=a.no_templates)
    lua.execute('NW = WOW.loadAddon(REPO_ROOT)')
    n = report(lua, "Nodewalker load (%s%s)" % ("no game templates" if a.no_templates else "game templates",
                                               ", strict" if a.strict else ""), top=a.top)
    print("time: %.1fs" % (time.time() - t0))
    sys.exit(1 if n else 0)


if __name__ == "__main__":
    main()
