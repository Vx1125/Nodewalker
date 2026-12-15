#!/usr/bin/env python3
"""Build a deterministic, installable Nodewalker review ZIP from tracked files."""

import argparse
import re
import subprocess
from pathlib import Path, PurePosixPath
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parents[1]
VERSION_TOKEN = b"@project-version@"


def package_files(tracked):
    config = (ROOT / ".pkgmeta").read_text(encoding="utf-8")
    ignore = set(re.findall(r"^  - ([^\n]+)$", config, re.M))
    for name in sorted(set(tracked)):
        path = PurePosixPath(name)
        if not path.parts or path.is_absolute() or ".." in path.parts or "\\" in name:
            raise ValueError(f"Invalid repository path: {name!r}")
        if any(parent.as_posix() in ignore for parent in (path, *path.parents)):
            continue
        source = ROOT / path
        if source.is_symlink() or not source.is_file():
            raise ValueError(f"Missing or unsupported package file: {name}")
        yield path.as_posix(), source


def build(tracked, revision, output):
    if not re.fullmatch(r"[0-9a-f]{7,40}", revision):
        raise ValueError("Pass a Git commit hash as the revision")
    version = (ROOT / "VERSION").read_text(encoding="utf-8").strip()
    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        raise ValueError(f"Unexpected VERSION: {version!r}")
    package_version = f"{version}-review-{revision[:7]}"
    files = dict(package_files(tracked))
    missing = {"Nodewalker.toc", "LICENSE", "Bindings.xml", "Media/Icon.tga", "Media/EdgeMask.tga"} - files.keys()
    toc = files["Nodewalker.toc"].read_bytes() if not missing else b""
    for line in toc.decode("utf-8-sig").splitlines():
        name = line.strip().replace("\\", "/")
        if name and not name.startswith("#") and name not in files:
            missing.add(name)
    if missing:
        raise ValueError("Package is missing files: " + ", ".join(sorted(missing)))
    if not re.search(rb"^## Interface: 16001\r?$", toc, re.M):
        raise ValueError("Review build must target WoW Forever Interface 16001")
    if toc.count(VERSION_TOKEN) != 1:
        raise ValueError("Expected one TOC version token")

    output.mkdir(parents=True, exist_ok=True)
    archive = output / f"Nodewalker-{package_version}.zip"
    temp = archive.with_suffix(".tmp")
    try:
        with ZipFile(temp, "w", compression=ZIP_DEFLATED) as handle:
            for name, source in files.items():
                data = source.read_bytes()
                if name == "Nodewalker.toc":
                    data = toc.replace(VERSION_TOKEN, package_version.encode("ascii"))
                entry = ZipInfo(f"Nodewalker/{name}", (2020, 1, 1, 0, 0, 0))
                entry.compress_type = ZIP_DEFLATED
                entry.external_attr = 0o100644 << 16
                handle.writestr(entry, data)
        with ZipFile(temp) as handle:
            damaged = handle.testzip()
            if damaged:
                raise ValueError(f"ZIP integrity check failed on {damaged}")
        temp.replace(archive)
    finally:
        temp.unlink(missing_ok=True)
    print(f"{archive} ({len(files)} files, Interface 16001)")
    return archive


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--revision", help="Git commit hash, defaults to HEAD")
    parser.add_argument("--manifest", type=Path, help="Tracked-path list for a repository export")
    parser.add_argument("--output", type=Path, default=ROOT / "dist")
    args = parser.parse_args()
    if args.manifest:
        if not args.revision:
            parser.error("--manifest requires --revision")
        tracked = args.manifest.read_text(encoding="utf-8").splitlines()
    else:
        raw = subprocess.check_output(["git", "ls-files", "-z"], cwd=ROOT)
        tracked = raw.decode("utf-8").split("\0")[:-1]
    revision = args.revision or subprocess.check_output(
        ["git", "rev-parse", "HEAD"], cwd=ROOT, text=True
    ).strip()
    build(tracked, revision, args.output)


if __name__ == "__main__":
    main()
