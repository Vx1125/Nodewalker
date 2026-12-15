#!/usr/bin/env python3
"""Run the Nodewalker mock suite from a checkout with Lua 5.1.

An optional filename substring selects matching suites. The runner uses lua5.1
when available and Lupa's Lua 5.1 runtime otherwise. Set NODEWALKER_LUA to
choose an executable or use "lupa" to select the embedded runtime explicitly.
NODEWALKER_BLIZZARD_ROOT and NODEWALKER_TEMPLATES_FILE optionally enable the
matching client export.
"""
import argparse
import os
import shutil
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
SETUP = r"""
assert(_VERSION == "Lua 5.1", "The harness requires Lua 5.1")
REPO_ROOT, HARNESS_DIR = ".", "tools/harness"
BLIZZARD_ROOT = os.getenv("NODEWALKER_BLIZZARD_ROOT")
TEMPLATES_FILE = os.getenv("NODEWALKER_TEMPLATES_FILE")
WOW = {templatesOff = arg[3] == "flat"}
for _, f in ipairs({"wow", "load", "scenario", "layout", "t"}) do
  dofile(HARNESS_DIR .. "/" .. f .. ".lua")
end
dofile(arg[1])
"""
DISCOVER = r"""
for _, c in ipairs(T.cases) do
  io.write(c.opts.templates == false and "flat" or "templates", "\t", c.name, "\n")
end
"""
RUN = r"""
local name = arg[2]
for _, c in ipairs(T.cases) do
  if c.name == name then WOW.strict = c.opts.strict or false end
end
T.run(name)
for _, msg in ipairs(T.failures) do io.stderr:write(name, ": ", msg, "\n") end
if #T.failures > 0 then
  for _, e in ipairs(WOW.errors) do io.stderr:write("  ", e.ctx, ": ", e.msg, "\n") end
end
os.exit(#T.failures > 0 and 1 or 0)
"""


# Keep each case in a fresh process on both backends. The harness writes to
# Lua streams and uses os.exit, so a child process preserves both behaviors.
LUPA_WORKER = r"""
import sys
from lupa.lua51 import LuaRuntime

lua = LuaRuntime()
lua.globals().arg = lua.table_from(dict(enumerate(sys.argv)))
lua.execute(sys.stdin.read(), name="<harness>")
"""


def lua_command():
    selected = os.environ.get("NODEWALKER_LUA")
    if selected != "lupa":
        executable = shutil.which(selected or "lua5.1")
        if executable:
            return [executable, "-"]
        if selected:
            raise ValueError(f"Lua 5.1 executable not found: {selected}")

    try:
        from lupa.lua51 import LuaRuntime
    except ImportError as error:
        raise ValueError(
            "Lua 5.1 is unavailable. Use an existing lua5.1 executable or "
            "install a prebuilt Lupa wheel with "
            "'python -m pip install --only-binary=:all: lupa' where permitted."
        ) from error
    if LuaRuntime().eval("_VERSION") != "Lua 5.1":
        raise ValueError("Lupa's lua51 module must provide Lua 5.1")
    return [sys.executable, "-c", LUPA_WORKER]


def run(lua, script, *args):
    return subprocess.run(
        [*lua, *args], cwd=ROOT, input=SETUP + script,
        text=True, capture_output=True, check=False,
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("filter", nargs="*", help="only run matching filenames")
    args = parser.parse_args()
    try:
        lua = lua_command()
    except ValueError as error:
        parser.error(str(error))
    cases, failures = 0, 0
    tests = sorted(ROOT.glob("tools/harness/tests/*.lua"))
    tests += [
        path for path in sorted(ROOT.glob("tools/test_*.lua"))
        if "T.case(" in path.read_text(encoding="utf-8")
    ]
    for path in tests:
        if args.filter and not any(pattern in path.name for pattern in args.filter):
            continue
        relative = path.relative_to(ROOT).as_posix()
        discovered = run(lua, DISCOVER, relative)
        if discovered.returncode:
            sys.stderr.write(f"{relative}: could not discover cases\n{discovered.stderr}")
            failures += 1
            continue
        for line in discovered.stdout.splitlines():
            mode, name = line.split("\t", 1)
            result = run(lua, RUN, relative, name, mode)
            cases += 1
            if result.returncode:
                failures += 1
                sys.stderr.write(result.stderr or f"{name}: Lua exited {result.returncode}\n")
    print(f"{cases} cases, {failures} failures")
    return int(failures > 0 or cases == 0)


if __name__ == "__main__":
    sys.exit(main())
