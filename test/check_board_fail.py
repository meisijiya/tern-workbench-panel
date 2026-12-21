#!/usr/bin/env python3
"""Cover board/ui failure branches without a real gh process.

Modules keep their own require lines; each module gets a local require shim.
Dropping a require from board/ui therefore fails with a nil global instead of
being masked by a top-level local in the bundle.
"""
import io
import os
import posixpath
import re
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MODULES = [
    "common/util",
    "common/overlay",
    "tracker/errors",
    "tracker/sections",
    "tracker/comments",
    "tracker/templates",
    "tracker/commands",
    "tracker/tracker",
    "tracker/timeline",
    "tracker/boardfilter",
    "tracker/backend",
    "board/autorefresh",
    "board/ui",
]
REQ = re.compile(r'require\("([^"]+)"\)')
STRICT = re.compile(r'^--!strict\r?\n')
MARKER = '-- ==== MODULES ===='


def resolve(rel, path):
    if not path.startswith("."):
        return path
    return posixpath.normpath(posixpath.join(posixpath.dirname(rel), path))


head = '''local __mods = {}
local tern = { ui = {}, process = { run = function(_argv)
	return { next = function(_self, cb)
		cb({ status = 1, stdout = "", stderr = "boom" })
		return { next = function() end }
	end }
end } }
'''
tail = io.open(os.path.join(ROOT, "test", "board_fail.luau"), encoding="utf-8").read().split(MARKER, 1)[1]
parts = [head]
for rel in MODULES:
    path = os.path.join(ROOT, "src", "lib", rel + ".luau")
    text = io.open(path, encoding="utf-8").read()
    text = STRICT.sub("", text)
    text = REQ.sub(lambda m: f'require("{resolve(rel, m.group(1))}")', text)
    parts.append(
        f'__mods["{rel}"] = (function()\n'
        'local require = function(p)\n'
        'local m = __mods[p]\n'
        'assert(m ~= nil, "missing module " .. tostring(p))\n'
        'return m\n'
        'end\n'
        f'{text}\n'
        'end)()\n'
    )
parts.append('local board = __mods["board/ui"]\n')
parts.append(tail)
out = tempfile.NamedTemporaryFile(prefix="tern-board-fail-", suffix=".luau", delete=False, mode="w", encoding="utf-8", newline="\n")
try:
    out.write("".join(parts))
    out.close()
    luau = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("LUAU", "luau")
    if re.match(r"^/[A-Za-z]/", luau):
        luau = luau[1].upper() + ":/" + luau[3:]
    p = subprocess.run([luau, out.name], capture_output=True, text=True)
    sys.stdout.write(p.stdout)
    sys.stderr.write(p.stderr)
    sys.exit(p.returncode)
finally:
    os.unlink(out.name)
