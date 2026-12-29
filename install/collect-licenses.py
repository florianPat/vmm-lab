#!/usr/bin/env python3
"""Usage: collect-licenses.py <build dir> <output dir>
Writes the licence texts of everything compiled into the bundle, one file per program."""
import json
import os
import subprocess
import sys

build, out = sys.argv[1:]
NAMES = ("LICEN", "COPYING", "NOTICE")


def texts(directory):
    for name in sorted(os.listdir(directory)):
        path = os.path.join(directory, name)
        if name.upper().startswith(NAMES) and os.path.isfile(path):
            with open(path, encoding="utf-8", errors="replace") as f:
                yield name, f.read()


def json_stream(text):
    decoder, i = json.JSONDecoder(), 0
    while i < len(text):
        value, end = decoder.raw_decode(text, i)
        yield value
        i = end
        while i < len(text) and text[i].isspace():
            i += 1


def run(directory, *cmd, **env):
    return subprocess.run(cmd, cwd=directory, env={**os.environ, **env}, check=True, stdout=subprocess.PIPE, text=True).stdout


def crates(directory, *args):
    meta = json.loads(run(directory, "cargo", "metadata", "--format-version", "1", "--filter-platform", "aarch64-apple-darwin", *args))
    for p in meta["packages"]:
        if p["source"]:
            yield f"{p['name']} {p['version']}", p["license"], p["repository"], os.path.dirname(p["manifest_path"])


def modules(directory, packages, goos="darwin"):
    seen = set()
    for p in json_stream(run(directory, "go", "list", "-deps", "-json=Module", *packages, GOOS=goos, GOARCH="arm64")):
        m = p.get("Module")
        if m and not m.get("Main") and m["Path"] not in seen:
            seen.add(m["Path"])
            m = m.get("Replace") or m
            yield f"{m['Path']} {m.get('Version', '')}", None, m["Path"], m["Dir"]


def write(name, own, deps):
    with open(os.path.join(out, name + ".txt"), "w") as f:
        for file, text in texts(own):
            f.write(f"{name}: {file}\n\n{text}\n")
        for title, license_, home, directory in deps:
            found = list(texts(directory))
            # Some crates of a workspace are published without the text.
            if not found and not license_:
                sys.exit(f"no licence found for {title}")
            f.write(f"\n{'=' * 80}\n{title}  {license_ or ''}  {home or ''}\n\n")
            for file, text in found:
                f.write(f"--- {file}\n{text}\n")


def main():
    src = lambda name: os.path.join(build, name)
    write("libkrun", src("libkrun"), crates(src("libkrun")))
    write("krunkit", src("krunkit"), crates(src("krunkit"), "--locked"))
    write("colima", src("colima"), modules(src("colima"), ["./cmd/colima"]))
    lima = {m[0]: m for m in modules(src("lima"), ["./cmd/limactl", "./cmd/lima-driver-krunkit"])}
    lima.update({m[0]: m for m in modules(src("lima"), ["./cmd/lima-guestagent"], "linux")})
    write("lima", src("lima"), lima.values())


if __name__ == "__main__":
    main()
