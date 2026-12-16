#!/usr/bin/env python3
"""Cover host task-board cache and snapshot consistency with mocked gh/git processes.

Modules keep their own require lines; each module gets a local require shim so
a dropped require fails the test instead of being masked by a bundle top-level.
"""
import io
import os
import posixpath
import re
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LIB = os.path.join(ROOT, "src", "lib")
REQ = re.compile(r'require\("([^"]+)"\)')
STRICT = re.compile(r'^--!strict\r?\n')
MARKER = '-- ==== MODULES ===='


def modules():
    found = {}
    for dirpath, _, names in os.walk(LIB):
        for name in names:
            if not name.endswith(".luau"):
                continue
            path = os.path.join(dirpath, name)
            rel = os.path.relpath(path, ROOT).replace("\\", "/")[:-5]
            found[rel] = path
    return found


def read_text(path):
    text = io.open(path, encoding="utf-8").read()
    text = STRICT.sub("", text, count=1)
    return text


def resolve_rel(rel, target):
    base = "" if rel == "host" else posixpath.dirname(rel)
    return posixpath.normpath(posixpath.join(base, target))


def bundle_order(mods):
    host = os.path.join(ROOT, "host.luau")
    order = []
    done = set()
    active = set()

    def visit(rel):
        if rel in done or rel in active:
            return
        active.add(rel)
        text = read_text(host if rel == "host" else mods[rel])
        for match in REQ.finditer(text):
            target = match.group(1)
            if not target.startswith("."):
                continue
            dep = resolve_rel(rel, target)
            if dep in mods:
                visit(dep)
        active.discard(rel)
        done.add(rel)
        order.append(rel)

    visit("host")
    order.remove("host")
    return order


def module_body(rel, mods):
    text = read_text(mods[rel])

    def repl(match):
        target = match.group(1)
        if not target.startswith("."):
            return match.group(0)
        return "__mods[%r]" % resolve_rel(rel, target)

    return REQ.sub(repl, text)


def host_body():
    text = read_text(os.path.join(ROOT, "host.luau"))

    def repl(match):
        target = match.group(1)
        if not target.startswith("."):
            return match.group(0)
        return "__mods[%r]" % posixpath.normpath(posixpath.join("", target))

    return REQ.sub(repl, text)


def main():
    mods = modules()
    order = bundle_order(mods)
    fixture = io.open(os.path.join(ROOT, "test", "host_board.luau"), encoding="utf-8").read()
    head, tail = fixture.split(MARKER, 1)
    parts = [head, "local __mods = {}\n"]
    for rel in order:
        parts.append("__mods[%r] = (function()\n%s\nend)()\n" % (rel, module_body(rel, mods)))
    parts.append("local __host = (function()\n%s\nreturn BLOCK\nend)()\n" % host_body())
    parts.append(tail)
    out = tempfile.NamedTemporaryFile(prefix="tern-host-board-", suffix=".luau", delete=False, mode="w", encoding="utf-8", newline="\n")
    try:
        out.write("".join(parts))
        out.close()
        luau = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("LUAU", "luau")
        if re.match(r"^/[A-Za-z]/", luau):
            luau = luau[1].upper() + ":/" + luau[3:]
        proc = subprocess.run([luau, out.name], capture_output=True, text=True)
        sys.stdout.write(proc.stdout)
        sys.stderr.write(proc.stderr)
        sys.exit(proc.returncode)
    finally:
        os.unlink(out.name)


if __name__ == "__main__":
    main()
