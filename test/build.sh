#!/usr/bin/env bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
luau="${1:-luau}"
python "$repo/test/check_presets.py"
python "$repo/test/test_skills.py"
mods_file="$repo/test/modules.txt"
out="${TMPDIR:-/tmp}/tern-workbench-tests.luau"
python - "$repo" "$mods_file" "$out" <<'PY'
import io, os, posixpath, re, sys
repo, mods_file, out_path = sys.argv[1:4]
mods = [line.strip() for line in io.open(mods_file, encoding='utf-8') if line.strip()]
runner = io.open(os.path.join(repo, 'test', 'run_tests.luau'), encoding='utf-8').read()
marker = '-- ==== MODULES ===='
head, tail = runner.split(marker, 1)
REQ = re.compile(r'require\("([^"]+)"\)')
parts = [head, 'local __mods = {}\n']
for rel in mods:
    path = os.path.join(repo, 'src', 'lib', rel + '.luau')
    text = io.open(path, encoding='utf-8').read()
    if text.startswith('--!strict\n'):
        text = text[len('--!strict\n'):]
    def resolve(match):
        target = match.group(1)
        if not target.startswith('.'):
            return match.group(0)
        resolved = posixpath.normpath(posixpath.join(posixpath.dirname(rel), target))
        return '__mods[%r]' % resolved
    text = REQ.sub(resolve, text)
    parts.append('__mods[%r] = (function()\n%s\nend)()\n' % (rel, text))
seen = set()
for rel in mods:
    name = os.path.basename(rel)
    if name in seen:
        continue
    seen.add(name)
    parts.append('local %s = __mods[%r]\n' % (name, rel))
parts.append(tail)
io.open(out_path, 'w', encoding='utf-8', newline='\n').write(''.join(parts))
print(out_path)
PY
"$luau" "$out"
