#!/usr/bin/env python3
"""Verify SourceData.lua and every rejection against the pinned upstream inputs."""

import argparse
import hashlib
import json
import subprocess
import sys
import tempfile
from pathlib import Path

TOOLS = Path(__file__).resolve().parent
ROOT = TOOLS.parent
REPORTS = TOOLS / "reports"


def verify_input(path, expected):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    if digest.hexdigest() != expected:
        raise ValueError(f"Input hash differs from the pinned manifest: {path}")


def verify_commit(root, expected):
    head = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=root, text=True).strip()
    if head != expected:
        raise ValueError(f"{root} is on {head}, expected {expected}")


def read_report(root, name):
    return json.loads((root / name).read_text(encoding="utf-8"))


def verify(cmangos, pfquest):
    manifest = read_report(REPORTS, "build_manifest.json")
    cm = manifest["cmangos"]
    pf = manifest["pfquest"]
    verify_commit(cmangos, cm["commit"])
    verify_commit(pfquest, pf["commit"])
    verify_input(cmangos / cm["path"], cm["sha256"])
    for path, digest in pf["files"].items():
        verify_input(pfquest / "db" / path, digest)

    with tempfile.TemporaryDirectory(prefix="nodewalker-sources-") as scratch:
        out = Path(scratch)
        config = out / "sources_config.json"
        config.write_bytes((TOOLS / config.name).read_bytes().replace(b"\r\n", b"\n"))
        verify_input(config, manifest["config_sha256"])
        data = out / "SourceData.lua"
        subprocess.run([
            sys.executable, str(TOOLS / "build_sources.py"),
            "--cmangos", str(cmangos), "--pfquest", str(pfquest),
            "--config", str(config), "--out", str(data), "--reports", str(out),
        ], check=True)
        expected = (ROOT / "Materials" / data.name).read_bytes().replace(b"\r\n", b"\n")
        if data.read_bytes().replace(b"\r\n", b"\n") != expected:
            raise ValueError("Rebuilt SourceData.lua differs from the shipped file")
        rebuilt = read_report(out, "build_manifest.json")
        for record in (manifest, rebuilt):
            record.pop("generated", None)
        if rebuilt != manifest:
            raise ValueError("Rebuilt manifest differs from the tracked manifest")
        if read_report(out, "coverage.json") != read_report(REPORTS, "coverage.json"):
            raise ValueError("Rebuilt coverage differs from the tracked report")
        subprocess.run([
            sys.executable, str(TOOLS / "test_sources.py"),
            "--data", str(data), "--config", str(config), "--reports", str(out),
            "--require-rejections",
        ], check=True)
    print("Reproduced the shipped source database and passed the strict rejection audit.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cmangos", type=Path, required=True)
    parser.add_argument("--pfquest", type=Path, required=True)
    args = parser.parse_args()
    try:
        verify(args.cmangos.resolve(), args.pfquest.resolve())
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"Source verification failed: {error}\n")
