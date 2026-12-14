"""Runs tests/*.lua: every case in a fresh mock (its own character and addon load)."""
import json, os, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import run as R  # noqa: E402

REPORT_DIR = os.environ.get("NW_HARNESS_REPORTS", "/home/claude/reports")
ALLOWLIST = os.path.join(HERE, "allowlist.json")


def load_allowlist(path=ALLOWLIST):
    """Accepted layout findings: [{kind, path (regex), text (regex, optional), reason}]."""
    if not os.path.exists(path):
        return []
    import re
    out = []
    for e in json.load(open(path)):
        if not e.get("reason", "").strip():
            raise SystemExit("allowlist entry without a reason: %r" % e)
        out.append(dict(e, _path=re.compile(e["path"]), _text=re.compile(e["text"]) if e.get("text") else None, hits=0))
    return out


def allowed(allow, f):
    for e in allow:
        if e["kind"] == f["kind"] and e["_path"].search(f["path"]) and (e["_text"] is None or e["_text"].search(f["text"] or "")):
            e["hits"] += 1
            return e
    return None


def lua_bool(v):
    return "true" if v else "false"


def list_cases(path):
    lua = R.runtime()
    lua.execute('dofile(HARNESS_DIR .. "/t.lua")')
    lua.execute('dofile(%s)' % R.lua_str(path))
    out = []
    for c in lua.globals().T.cases.values():
        opts = dict(c.opts.items()) if c.opts else {}
        out.append((c.name, opts))
    return out


def run_case(path, name, opts, strict=False):
    lua = R.runtime(strict=strict or bool(opts.get("strict")), no_templates=(opts.get("templates") is False))
    for f in ("scenario.lua", "layout.lua", "t.lua"):
        lua.execute('dofile(HARNESS_DIR .. "/%s")' % f)
    lua.execute('dofile(%s)' % R.lua_str(path))
    t0 = time.time()
    lua.execute('T.run(%s)' % R.lua_str(name))
    g = lua.globals()
    W, T = g.WOW, g.T
    errs = [(e.origin, e.ctx, e.msg, str(e.trace)) for e in W.errors.values()]
    chat_err = [str(c.text) for c in W.chat.values() if "error in" in str(c.text)]
    res = {
        "file": os.path.basename(path), "name": name, "opts": opts, "time": time.time() - t0,
        "failures": list(T.failures.values()), "notes": list(T.notes.values()), "checks": T.checks,
        "layoutRuns": T.layoutRuns,
        "findings": [dict(step=f.step, kind=f.kind, path=f.path, detail=f.detail, text=f.text) for f in T.findings.values()],
        "errors": errs, "chatErrors": chat_err,
        "swallowed": [(s.site, s.msg) for s in W.swallowed.values() if not s.mock],
        "unmocked": [(e.kind, e.name, e.n, sorted(dict(e.sites.items()).items(), key=lambda x: -x[1])[:2]) for e in W.unmocked.values()],
    }
    if not opts.get("allowErrors") and (errs or chat_err):
        for o, ctx, msg, _ in errs:
            res["failures"].append("Lua error [%s] (%s): %s" % (o, ctx, msg))
        for c in chat_err:
            res["failures"].append("addon chat error: %s" % c)
    return res


def _job(j):
    path, name, opts, strict = j
    try:
        return run_case(path, name, opts, strict)
    except Exception as e:  # a harness crash is a failure, not a stop
        return {"file": os.path.basename(path), "name": name, "opts": opts, "time": 0, "failures": ["harness crashed: %s" % e],
                "notes": [], "checks": 0, "layoutRuns": 0, "findings": [], "errors": [], "chatErrors": [], "swallowed": [], "unmocked": []}


def run(files, strict=False):
    global files_run, all_files
    import glob
    files_run = files
    all_files = glob.glob(os.path.join(HERE, "tests", "*.lua"))
    t0 = time.time()
    results = []
    jobs = []
    for path in files:
        path = os.path.abspath(path)
        for name, opts in list_cases(path):
            jobs.append((path, name, opts, strict))
    workers = int(os.environ.get("NW_HARNESS_JOBS", os.cpu_count() or 1))
    if workers > 1 and len(jobs) > 1:
        import multiprocessing as mp
        with mp.get_context("fork").Pool(workers) as pool:
            it = pool.imap(_job, jobs)
            done = list(it)
    else:
        done = [_job(j) for j in jobs]
    for r in done:
            results.append(r)
            status = "FAIL" if r["failures"] else ("pass, %d layout findings" % len(r["findings"]) if r["findings"] else "pass")
            print("%-5s %-28s %-58s %s  (%.1fs)" % ("ok" if not r["failures"] else "FAIL", r["file"], r["name"], status, r["time"]))
            for f in r["failures"][:8]:
                print("        - " + f)
            if len(r["failures"]) > 8:
                print("        - ... %d more" % (len(r["failures"]) - 8))
    # summary
    npass = sum(1 for r in results if not r["failures"])
    nfail = len(results) - npass
    findings = {}
    for r in results:
        for f in r["findings"]:
            k = (f["kind"], f["path"].split(" > ")[-1] if False else f["path"], f["text"] or "")
            findings.setdefault((f["kind"], f["text"] or "", f["detail"] or ""), []).append("%s / %s" % (r["name"], f["step"]))
    um = {}
    for r in results:
        for kind, name, n, sites in r["unmocked"]:
            e = um.setdefault((kind, name), [0, sites])
            e[0] += n
    print()
    print("== Summary: %d cases, %d passed, %d failed; %d checks; %d layout runs; %.1fs" % (
        len(results), npass, nfail, sum(r["checks"] for r in results), sum(r["layoutRuns"] for r in results), time.time() - t0))
    byk = {}
    for (k, _, _) in findings:
        byk[k] = byk.get(k, 0) + 1
    print("distinct layout findings: %d %s" % (len(findings), ", ".join("%s %d" % kv for kv in sorted(byk.items()))))
    # findings not on the allowlist fail the run (tools/harness/allowlist.json, each with its reason)
    allow = load_allowlist()
    unlisted = {}
    for r in results:
        for f in r["findings"]:
            e = allowed(allow, f)
            f["allowed"] = e["reason"] if e else None
            if not e:
                unlisted.setdefault((f["kind"], f["text"] or "", f["detail"] or ""), []).append("%s / %s  @ %s" % (r["name"], f["step"], f["path"]))
    nallowed = len(findings) - len(unlisted)
    print("allowlisted: %d distinct (%d allowlist entries used of %d); UNLISTED: %d" % (
        nallowed, sum(1 for e in allow if e["hits"]), len(allow), len(unlisted)))
    for (k, text, detail), where in sorted(unlisted.items())[:40]:
        print("  %-10s %-50s %s  [%s%s]" % (k, ('"%s"' % text[:48]) if text else "", detail[:70], where[0], (" +%d" % (len(where) - 1)) if len(where) > 1 else ""))
    unused = [e for e in allow if not e["hits"]]
    if unused and len(files_run) == len(all_files):
        print("allowlist entries that matched nothing (stale?): %s" % ", ".join(e.get("id", e["path"]) for e in unused))
    top = sorted(um.items(), key=lambda x: -x[1][0])
    nonkey = [x for x in top if x[0][0] not in ("key",)]
    print("top unmocked APIs hit (not counting optional-field reads):")
    for (kind, name), (n, sites) in nonkey[:15]:
        print("  %7d  %-14s %-44s %s" % (n, kind, name[:44], "; ".join("%s x%d" % s for s in sites)))
    os.makedirs(REPORT_DIR, exist_ok=True)
    out = os.path.join(REPORT_DIR, "harness-last-run.json")
    with open(out, "w") as fh:
        json.dump({"results": results, "findings": [{"kind": k, "text": t, "detail": d, "where": w} for (k, t, d), w in sorted(findings.items())],
                   "unlisted": [{"kind": k, "text": t, "detail": d, "where": w} for (k, t, d), w in sorted(unlisted.items())]}, fh, indent=1, default=str)
    print("full results: %s" % out)
    if unlisted:
        print("FAILED: %d layout finding(s) not on the allowlist" % len(unlisted))
    return 1 if (nfail or unlisted) else 0
