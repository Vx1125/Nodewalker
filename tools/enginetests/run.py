#!/usr/bin/env python3
"""Planner property tests. Loads the real Professions/Engine.lua and recipe data into Lua 5.1
(lupa) against tools/enginetests/mock.lua and checks the properties in props.lua over every
crafting profession x several skills x several synthetic price sets.

  python3 tools/enginetests/run.py                 all properties
  python3 tools/enginetests/run.py --quick         fewer price sets
  python3 tools/enginetests/run.py --only buy,sim  some properties
  python3 tools/enginetests/run.py --src DIR       another checkout of the addon
  python3 tools/enginetests/run.py --json out.json machine-readable counts

Exit status is non-zero when any check fails ("(info)" checks excepted). Nothing here runs the game.
"""
import argparse, collections, json, os, sys, time
import lupa.lua51 as lupa

HERE = os.path.dirname(os.path.abspath(__file__))
PROFS = ["alchemy", "blacksmithing", "enchanting", "engineering", "leatherworking", "tailoring", "cooking", "firstaid"]
LEARNED = [(1, 300), (60, 300), (130, 300), (160, 225), (230, 300), (100, 150)]
UNLEARNED = [(1, 300), (1, 75), (1, 150), (1, 225)]
PRICESETS = [dict(seed=1), dict(seed=2), dict(seed=3), dict(seed=4, pm=0.4, pr=1.0, ps=0.0),
             dict(seed=5, mode="none"), dict(seed=6, mode="makecheap"), dict(seed=7, mode="buycheap")]


def cases(prop, quick):
    ps = PRICESETS[:2] + PRICESETS[4:6] if quick else PRICESETS
    ps4 = PRICESETS[:2] if quick else PRICESETS[:4]
    out = []
    def add(key, rng, learned, price, **kw):
        c = dict(key=key, learned=learned, **price, **kw)
        c["from"], c["to"] = rng
        out.append(c)
    for key in PROFS:
        if prop in ("buy", "parts"):
            for p in ps:
                for r in LEARNED: add(key, r, True, p)
                for r in UNLEARNED: add(key, r, False, p)
        elif prop in ("aba", "idem"):
            for p in ps4:
                for r in LEARNED: add(key, r, True, p)
                for r in UNLEARNED: add(key, r, False, p)
        elif prop == "walk":
            for p in ps4:
                for r in [(1, 300), (130, 300), (160, 225)]: add(key, r, True, p)
                add(key, (1, 300), False, p)
        elif prop == "stable":
            for p in ps4:
                for r in [(1, 300), (130, 300), (230, 300), (160, 225)]: add(key, r, True, p)
                add(key, (1, 300), False, p)
        elif prop == "sim":
            for s in ([1, 2] if quick else [1, 2, 3]):
                add(key, (1, 300), True, dict(seed=s, pm=0.0, ps=0.0), runs=100 if quick else 300)
            if not quick:
                add(key, (1, 300), False, dict(seed=4, pm=0.0, ps=0.0), runs=300)
                add(key, (130, 300), True, dict(seed=1, pm=0.0, ps=0.0), runs=300)
        elif prop == "gate":
            for s in ([1] if quick else [1, 2]):
                for fac in ("Horde", "Alliance"):
                    for alt in (False, True):
                        for rep in (None, "all"):
                            for r, l in (((1, 300), False), ((1, 300), True), ((200, 300), True)):
                                add(key, r, l, dict(seed=s), faction=fac, altVendors=alt, repAll=rep == "all")
        elif prop in ("totals", "fees", "tools"):
            for p in ps4:
                for r, l in (((1, 300), True), ((130, 300), True), ((160, 225), True), ((1, 300), False)): add(key, r, l, p)
        elif prop in ("options", "lock", "migrate", "blocked"):
            for p in ps4[:2]:
                for r in [(1, 300), (130, 300)]: add(key, r, True, p)
                if prop != "options": add(key, (1, 300), False, p)
        elif prop == "perf":
            add(key, (1, 300), True, dict(seed=1))
            add(key, (130, 300), True, dict(seed=1))
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", default=os.path.normpath(os.path.join(HERE, "..", "..")))
    ap.add_argument("--quick", action="store_true")
    ap.add_argument("--only", default="")
    ap.add_argument("--json", default="")
    ap.add_argument("--examples", type=int, default=1)
    ap.add_argument("--spare-z", type=float, default=None, help="P-sim: try another cover (NW.SPARE_Z)")
    ap.add_argument("--spares", default=None, help='P-sim: settings.planSpares ("few")')
    a = ap.parse_args()
    lua = lupa.LuaRuntime(unpack_returned_tuples=True)
    g = lua.globals()
    g.SRC = a.src.rstrip("/") + "/"
    g.PLAN_MODE = os.environ.get("NW_PLAN_MODE") or None
    for f in ("mock.lua", "lib.lua", "props.lua"):
        lua.execute('dofile("%s")' % os.path.join(HERE, f).replace("\\", "/"))
    lua.execute("M.boot()")
    runner = lua.eval("""function(name, c, sink)
      local ok, err = xpcall(function() P[name](c, function(sub, pass, detail, metric) sink(sub, pass and true or false, detail and tostring(detail) or "", metric) end) end, debug.traceback)
      if not ok then sink("runs without a Lua error", false, tostring(err):sub(1, 600)) end
    end""")
    props = [p for p in ("buy", "stable", "walk", "sim", "gate", "aba", "parts", "totals", "fees", "tools", "options", "idem", "lock", "blocked", "migrate", "perf") if g.P[p]]
    if a.only:
        props = [p for p in props if p in a.only.split(",")]
    allres, failed = {}, 0
    t00 = time.time()
    for prop in props:
        res = collections.OrderedDict()
        metrics = collections.defaultdict(list)
        cs = cases(prop, a.quick)
        t0 = time.time()
        for c in cs:
            rep = {id_: 8 for id_ in (92, 93)} if c.get("repAll") else None
            if prop == "sim" and a.spare_z: c["spareZ"] = a.spare_z
            if prop == "sim" and a.spares: c["spares"] = a.spares
            lc = lua.table_from({k: v for k, v in c.items() if k != "repAll"})
            if rep is not None:
                lua.execute("REPALL = REPALL or (function() local t = { [92] = 8, [93] = 8 }; for _, n in pairs(NW.RECIPE_REP or {}) do t[n[1]] = 8 end; return t end)()")
                lc["rep"] = g.REPALL
            def sink(sub, ok, detail="", metric=None, c=c):
                e = res.setdefault(sub, dict(ok=0, fail=0, ex=[]))
                e["ok" if ok else "fail"] += 1
                if not ok and len(e["ex"]) < a.examples:
                    e["ex"].append("%s %d-%d %s seed %s%s%s: %s" % (c["key"], c["from"], c["to"], "learned" if c["learned"] else "not learned",
                        c.get("seed"), " " + c["mode"] if c.get("mode") else "", " " + c["faction"] if c.get("faction") else "", detail))
                if metric is not None:
                    metrics[c["key"]].append({k: metric[k] for k in metric})
            runner(prop, lc, sink)
        nok = sum(e["ok"] for e in res.values()); nfail = sum(e["fail"] for k, e in res.items() if not k.startswith("(info)"))
        failed += nfail
        print("P-%s: %d cases, %d checks passed, %d failed  (%.0fs)" % (prop, len(cs), nok, nfail, time.time() - t0))
        for sub, e in res.items():
            print("   %-4s %5d / %-5d %s" % ("ok" if e["fail"] == 0 else ("info" if sub.startswith("(info)") else "FAIL"), e["ok"], e["ok"] + e["fail"], sub))
            for ex in e["ex"]:
                print("          e.g. " + ex[:420])
        if metrics and prop == "sim":
            for key, ms in metrics.items():
                short = sum(m["short"] for m in ms); runs = sum(m["runs"] for m in ms)
                cost = sum(m.get("cost", 0) for m in ms); few = sum(m.get("costFew", 0) for m in ms)
                print("          %-15s short in %4d of %5d simulated levelings (%.2f%%); crafts %d of which spare %d; cost %.0fg (%+.1f%% over the old spares)" % (
                    key, short, runs, 100.0 * short / runs, sum(m["crafts"] for m in ms), sum(m["spare"] for m in ms), cost / 10000.0,
                    100.0 * (cost - few) / few if few else 0))
            tot = sum(m["short"] for ms in metrics.values() for m in ms); runs = sum(m["runs"] for ms in metrics.values() for m in ms)
            print("          overall short in %d of %d (%.2f%%)" % (tot, runs, 100.0 * tot / runs))
        if metrics and prop == "perf":
            for key, ms in metrics.items():
                print("          %-15s %s" % (key, "; ".join(", ".join("%s %s" % (k, ("%.1f" % v) if isinstance(v, float) else v) for k, v in m.items()) for m in ms)))
        allres[prop] = dict(cases=len(cs), checks={k: dict(ok=e["ok"], fail=e["fail"], ex=e["ex"]) for k, e in res.items()},
                            metrics={k: v for k, v in metrics.items()})
        sys.stdout.flush()
    print("TOTAL: %d failed checks in %.0fs%s" % (failed, time.time() - t00, "" if failed else "  (all passed)"))
    if a.json:
        json.dump(allres, open(a.json, "w"), indent=1)
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
