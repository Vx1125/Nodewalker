#!/usr/bin/env python3
"""python3 tools/harness/shots_ledger.py DIR [--labels]: wireframes of the disenchanting ledger
(Enchanting > Profit) in each state: empty, one lot at each stage (bought, disenchanted,
posted, sold), the summary, untracked materials, a long name, many materials, many lots with
History open; game templates and the flat look. Uses tools/harness/tests/ledger_states.lua."""
import os, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import run as R  # noqa: E402
import shots  # noqa: E402


def main(outdir, labels=False):
    shots.LABELS = labels
    os.makedirs(outdir, exist_ok=True)
    t0 = time.time()
    for flat in (False, True):
        mode = "flat" if flat else "game"
        lua = shots.fresh(no_templates=flat)
        lua.execute('dofile(HARNESS_DIR .. "/wow_ledger.lua")')
        lua.execute('dofile(HARNESS_DIR .. "/ledger_states.lua")')
        states = [s for s in lua.eval("LEDGER_STATES").values()]
        for st in states:
            name = str(st.name)
            lua.execute('LEDGER_STATE(%s)' % R.lua_str(name))
            shots.shoot(lua, outdir, "%s-ledger-%s" % (mode, name))
    print("shots: %s (%.1fs)" % (outdir, time.time() - t0))
    return 0


if __name__ == "__main__":
    a = [x for x in sys.argv[1:] if not x.startswith("--")]
    sys.exit(main(a[0] if a else "/home/claude/reports/shots-ledger", labels="--labels" in sys.argv))
