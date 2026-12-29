#!/usr/bin/env python3
"""维护者工具：校验并同步插件内置技能（vendor/skills）与上游仓库。

用法：
  python scripts/sync_skills.py --check   # 离线校验 manifest 与 vendor 副本
  python scripts/sync_skills.py --sync    # 按 manifest.ref 拉取上游并三方合并

运行时插件不联网、不自动更新；本脚本不写用户技能目录。
"""
from __future__ import annotations

import hashlib
import io
import json
import os
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
from pathlib import Path
from typing import Any

SCHEMA = 1
EXPECTED_SKILLS = 22
MANIFEST_REL = Path("vendor/upstreams.json")
SKILLS_REL = Path("vendor/skills")
HEX40 = re.compile(r"^[0-9a-fA-F]{40}$")
HEX64 = re.compile(r"^[0-9a-fA-F]{64}$")
TAG_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._+/-]*$")
SAFE_NAME_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]*$")
GITHUB_REPO_RE = re.compile(r"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$")

MARKER_PREFIXES = ("<<<<<<< ", "=======", ">>>>>>> ")


def is_safe_name(name: Any) -> bool:
    return (
        isinstance(name, str)
        and bool(SAFE_NAME_RE.match(name))
        and not name.endswith(".")
    )


def is_safe_rel_path(value: Any, allow_dot: bool = False) -> bool:
    if not isinstance(value, str) or value == "" or "\x00" in value:
        return False
    if allow_dot and value == ".":
        return True
    if value.startswith("/") or "\\" in value or ":" in value:
        return False
    parts = value.split("/")
    if any(part in ("", ".", "..") for part in parts):
        return False
    return True


def safe_write(base: Path, rel: str, data: bytes) -> None:
    if not is_safe_rel_path(rel):
        raise RuntimeError(f"unsafe path in archive: {rel!r}")
    dest = (base / rel)
    try:
        dest.resolve().relative_to(base.resolve())
    except ValueError as exc:
        raise RuntimeError(f"path escapes target: {rel!r}") from exc
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_bytes(data)


def repo_root_default() -> Path:
    return Path(__file__).resolve().parent.parent


def repo_url(repo: str) -> str:
    if "://" in repo or repo.startswith("/") or re.match(r"^[A-Za-z]:[\\/]", repo):
        return repo
    return f"https://github.com/{repo}.git"


def run_git(
    args: list[str],
    cwd: Path | None = None,
    check: bool = True,
    env: dict[str, str] | None = None,
) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["git", *args],
        cwd=str(cwd) if cwd else None,
        env=env,
        text=True,
        encoding="utf-8",
        errors="replace",
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=check,
    )


def is_sha40(value: Any) -> bool:
    return isinstance(value, str) and bool(HEX40.match(value))


def github_source(repo: str, base_commit: str, path: str) -> str | None:
    if not GITHUB_REPO_RE.match(repo):
        return None
    url = f"https://github.com/{repo}/tree/{base_commit}"
    if path and path != ".":
        url += f"/{path}"
    return url


def rebind_source(entry: dict[str, Any], old_base: str, new_base: str) -> None:
    canonical = github_source(entry["repo"], new_base, entry["path"])
    if canonical:
        entry["source"] = canonical
        return
    source = entry["source"]
    if old_base and old_base.lower() in source.lower():
        entry["source"] = re.sub(re.escape(old_base), new_base, source, flags=re.IGNORECASE)


def field_errors(entry: Any, index: int, manifest_path: str) -> list[str]:
    errors: list[str] = []
    if not isinstance(entry, dict):
        return [f"{manifest_path}: skills[{index}] must be an object"]
    name = entry.get("name")
    label = name if isinstance(name, str) and name else f"skills[{index}]"
    def err(reason: str) -> None:
        errors.append(f"{manifest_path}: {label}: {reason}")

    for key in ("name", "group", "repo", "path", "ref", "baseCommit", "license", "licensePath", "source"):
        value = entry.get(key)
        if not isinstance(value, str) or not value.strip():
            err(f"missing or empty {key}")
    if errors:
        return errors
    if not is_safe_name(entry["name"]):
        err(f"name must be a safe single path component, got {entry['name']!r}")
    if any(ord(ch) < 32 for ch in entry["repo"]) or entry["repo"].startswith("-"):
        err(f"repo must not contain control chars or start with '-', got {entry['repo']!r}")
    source = entry["source"]
    if any(ord(ch) < 32 for ch in source) or not (
        source.startswith("https://") or source.startswith("http://")
    ):
        err(f"source must be an http(s) URL, got {source!r}")
    if entry["group"] not in ("cursor", "oil"):
        err(f"unknown group {entry['group']!r}")
    if not is_safe_rel_path(entry["path"], allow_dot=True):
        err(f"path must be a safe relative path or '.', got {entry['path']!r}")
    if not is_safe_rel_path(entry["licensePath"]):
        err(f"licensePath must be a safe relative path, got {entry['licensePath']!r}")
    ref = entry["ref"]
    if not (is_sha40(ref) or (TAG_RE.match(ref) and ".." not in ref)):
        err(f"ref must be a 40-char SHA or tag, got {ref!r}")
    if not is_sha40(entry["baseCommit"]):
        err(f"baseCommit must be a 40-char hex SHA, got {entry['baseCommit']!r}")
    elif source.startswith(("https://", "http://")):
        expected = github_source(entry["repo"], entry["baseCommit"].lower(), entry["path"])
        if expected and source != expected:
            err(f"source must match repo/path/baseCommit: expected {expected!r}")
    if "pendingCommit" in entry:
        pending = entry.get("pendingCommit")
        if not is_sha40(pending):
            err(f"pendingCommit must be a 40-char hex SHA, got {pending!r}")
    if "pendingConflicts" in entry:
        if not is_sha40(entry.get("pendingCommit")):
            err("pendingConflicts requires pendingCommit")
        pending_conflicts = entry.get("pendingConflicts")
        if not isinstance(pending_conflicts, dict):
            err("pendingConflicts must be an object")
        else:
            for rel, digest in pending_conflicts.items():
                if not is_safe_rel_path(rel):
                    err(f"pendingConflicts path is unsafe: {rel!r}")
                if not isinstance(digest, str) or not HEX64.match(digest):
                    err(f"pendingConflicts digest for {rel!r} must be 64-char hex")
    return errors


def load_manifest(root: Path, require_count: bool = True) -> tuple[dict[str, Any] | None, list[str]]:
    manifest_path = root / MANIFEST_REL
    rel = MANIFEST_REL.as_posix()
    if not manifest_path.is_file():
        return None, [f"{rel}: file not found"]
    try:
        data = json.loads(manifest_path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        return None, [f"{rel}: invalid JSON: {exc}"]
    if not isinstance(data, dict):
        return None, [f"{rel}: manifest must be an object"]
    errors: list[str] = []
    if data.get("schema") != SCHEMA:
        errors.append(f"{rel}: schema must be {SCHEMA}")
    skills = data.get("skills")
    if not isinstance(skills, list):
        errors.append(f"{rel}: skills must be an array")
        return None, errors
    if require_count and len(skills) != EXPECTED_SKILLS:
        errors.append(f"{rel}: expected {EXPECTED_SKILLS} skills, got {len(skills)}")
    seen: set[str] = set()
    for i, entry in enumerate(skills):
        entry_errors = field_errors(entry, i, rel)
        errors.extend(entry_errors)
        if isinstance(entry, dict):
            name = entry.get("name")
            if isinstance(name, str) and name:
                if name in seen:
                    errors.append(f"{rel}: duplicate skill name {name}")
                seen.add(name)
    return data, errors


def parse_frontmatter_name(text: str) -> str | None:
    if not text.startswith("---"):
        return None
    m = re.match(r"^---\s*\r?\n(.*?)\r?\n---(?:\r?\n|$)", text, re.S)
    if not m:
        return None
    for line in m.group(1).splitlines():
        nm = re.match(r"^name\s*:\s*(.*)$", line)
        if nm:
            value = nm.group(1).strip()
            if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
                value = value[1:-1]
            return value
    return None


def file_digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def conflict_markers(path: Path) -> list[str]:
    try:
        raw = path.read_bytes()
    except OSError:
        return []
    if b"\x00" in raw:
        return []
    try:
        text = raw.decode("utf-8")
    except UnicodeDecodeError:
        return []
    out: list[str] = []
    for lineno, line in enumerate(text.splitlines(), 1):
        if line.startswith(MARKER_PREFIXES):
            out.append(f"{path.as_posix()}:{lineno}: conflict marker")
    return out


def check_repo(root: Path) -> list[str]:
    data, errors = load_manifest(root)
    if data is None:
        return errors
    manifest_rel = MANIFEST_REL.as_posix()
    skills_dir = root / SKILLS_REL
    skills = data.get("skills") if isinstance(data, dict) else []
    if not isinstance(skills, list):
        return errors
    expected: set[str] = set()
    for entry in skills:
        if not isinstance(entry, dict):
            continue
        name = entry.get("name")
        if not isinstance(name, str) or not name:
            continue
        expected.add(name)
        if entry.get("pendingCommit"):
            errors.append(f"{manifest_rel}: {name}: unresolved pendingCommit {entry.get('pendingCommit')}")
        skill_dir = skills_dir / name
        if not skill_dir.is_dir():
            errors.append(f"{(SKILLS_REL / name).as_posix()}: directory not found")
            continue
        skill_md = skill_dir / "SKILL.md"
        if not skill_md.is_file():
            errors.append(f"{(SKILLS_REL / name / 'SKILL.md').as_posix()}: file not found")
        else:
            try:
                text = skill_md.read_text(encoding="utf-8")
            except OSError as exc:
                errors.append(f"{(SKILLS_REL / name / 'SKILL.md').as_posix()}: unreadable: {exc}")
            else:
                fm_name = parse_frontmatter_name(text)
                if fm_name != name:
                    errors.append(f"{(SKILLS_REL / name / 'SKILL.md').as_posix()}: frontmatter name {fm_name!r} != {name!r}")
        if not (skill_dir / "LICENSE").is_file():
            errors.append(f"{(SKILLS_REL / name / 'LICENSE').as_posix()}: file not found")
    if skills_dir.is_dir():
        actual = {p.name for p in skills_dir.iterdir()}
        for name in sorted(actual - expected):
            errors.append(f"{(SKILLS_REL / name).as_posix()}: not in manifest")
    else:
        errors.append(f"{SKILLS_REL.as_posix()}: directory not found")

    if skills_dir.is_dir():
        for path in sorted(skills_dir.rglob("*")):
            rel = path.relative_to(skills_dir)
            if not rel.parts:
                continue
            if rel.parts[0] in (".git", ".github", ".gitignore") or ".git" in rel.parts:
                errors.append(f"{(SKILLS_REL / rel).as_posix()}: excluded path present")
            if path.is_file():
                errors.extend(conflict_markers(path))
    return errors


def check(root: Path) -> int:
    errors = check_repo(root)
    if errors:
        for item in errors:
            print(item)
        return 1
    print(f"{EXPECTED_SKILLS} skills OK")
    return 0


def resolve_ref(repo: str, ref: str) -> str:
    if is_sha40(ref):
        return ref.lower()
    url = repo_url(repo)
    for query in (f"refs/tags/{ref}^{{}}", f"refs/tags/{ref}"):
        res = run_git(["ls-remote", url, query], check=False)
        if res.returncode == 0:
            for line in res.stdout.splitlines():
                parts = line.split()
                if len(parts) >= 2 and parts[1] == query:
                    return parts[0].lower()
    raise RuntimeError(f"cannot resolve ref {ref} in {repo}")


def fetch_commits(
    repo: str, commits: list[str], work: Path, env: dict[str, str] | None = None
) -> None:
    url = repo_url(repo)
    fetched: set[str] = set()
    for commit in commits:
        if commit in fetched:
            continue
        run_git(["fetch", "--quiet", "--depth", "1", url, commit], cwd=work, env=env)
        fetched.add(commit)


def archive_tree(commit: str, path: str, work: Path) -> dict[str, bytes]:
    spec = commit if path == "." else f"{commit}:{path}"
    res = subprocess.run(
        ["git", "archive", "--format=tar", spec],
        cwd=str(work),
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=True,
    )
    files: dict[str, bytes] = {}
    with tarfile.open(fileobj=io.BytesIO(res.stdout), mode="r:") as tar:
        for member in tar.getmembers():
            if not member.isfile():
                continue
            name = member.name
            while name.startswith("./"):
                name = name[2:]
            if not is_safe_rel_path(name):
                raise RuntimeError(f"unsafe path in upstream archive: {member.name!r}")
            first = name.split("/", 1)[0]
            if first in (".github", ".git") or name == ".gitignore":
                continue
            f = tar.extractfile(member)
            if f is None:
                continue
            files[name] = f.read()
    return files


def upstream_tree(work: Path, commit: str, path: str, license_path: str) -> dict[str, bytes]:
    files = archive_tree(commit, path, work)
    res = subprocess.run(
        ["git", "show", f"{commit}:{license_path}"],
        cwd=str(work),
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=True,
    )
    files["LICENSE"] = res.stdout
    return files


def read_tree(root: Path) -> dict[str, bytes]:
    files: dict[str, bytes] = {}
    if not root.is_dir():
        return files
    for path in sorted(root.rglob("*")):
        if not path.is_file():
            continue
        rel = path.relative_to(root)
        if ".git" in rel.parts:
            continue
        files[rel.as_posix()] = path.read_bytes()
    return files


def clear_worktree(work: Path) -> None:
    for child in work.iterdir():
        if child.name == ".git":
            continue
        if child.is_dir():
            shutil.rmtree(child)
        else:
            child.unlink()


def write_tree(work: Path, files: dict[str, bytes]) -> None:
    clear_worktree(work)
    for rel, data in files.items():
        safe_write(work, rel, data)


def commit_tree(
    work: Path, files: dict[str, bytes], message: str, env: dict[str, str] | None = None
) -> None:
    write_tree(work, files)
    run_git(["add", "-A"], cwd=work, env=env)
    run_git(["commit", "-q", "--allow-empty", "-m", message], cwd=work, env=env)


def merge_skill(entry: dict[str, Any], target: str, vendor_dir: Path) -> tuple[dict[str, bytes], list[str]]:
    repo = entry["repo"]
    base = entry["baseCommit"].lower()
    path = entry["path"]
    license_path = entry["licensePath"]
    with tempfile.TemporaryDirectory(prefix="sync-skills-") as tmp:
        tmp_path = Path(tmp)
        work = tmp_path / "repo"
        work.mkdir()
        empty_cfg = tmp_path / "gitconfig-empty"
        empty_cfg.write_text("", encoding="utf-8")
        empty_tpl = tmp_path / "template-empty"
        empty_tpl.mkdir()
        env = os.environ.copy()
        env["GIT_CONFIG_GLOBAL"] = str(empty_cfg)
        env["GIT_CONFIG_SYSTEM"] = str(empty_cfg)
        env["GIT_CONFIG_NOSYSTEM"] = "1"
        run_git(["init", "-q", f"--template={empty_tpl}"], cwd=work, env=env)
        run_git(["config", "core.autocrlf", "false"], cwd=work, env=env)
        run_git(["config", "core.eol", "lf"], cwd=work, env=env)
        run_git(["config", "user.email", "sync-skills@example.invalid"], cwd=work, env=env)
        run_git(["config", "user.name", "sync-skills"], cwd=work, env=env)
        fetch_commits(repo, [base, target], work, env=env)
        base_tree = upstream_tree(work, base, path, license_path)
        target_tree = upstream_tree(work, target, path, license_path)
        ours_tree = read_tree(vendor_dir)

        run_git(["checkout", "-q", "-b", "base"], cwd=work, env=env)
        commit_tree(work, base_tree, "base", env=env)
        run_git(["checkout", "-q", "-b", "ours"], cwd=work, env=env)
        commit_tree(work, ours_tree, "ours", env=env)
        run_git(["checkout", "-q", "-b", "theirs", "base"], cwd=work, env=env)
        commit_tree(work, target_tree, "theirs", env=env)
        run_git(["checkout", "-q", "ours"], cwd=work, env=env)
        res = run_git(["merge", "--no-edit", "-m", "merge", "theirs"], cwd=work, check=False, env=env)
        conflicts_res = run_git(
            ["diff", "--name-only", "--diff-filter=U"], cwd=work, check=False, env=env
        )
        conflicts = [line.strip() for line in conflicts_res.stdout.splitlines() if line.strip()]
        if res.returncode != 0 and not conflicts:
            detail = (res.stderr or res.stdout).strip()
            raise RuntimeError(f"git merge failed: {detail}")
        merged = read_tree(work)
        return merged, sorted(conflicts)


def sync_skill(root: Path, entry: dict[str, Any]) -> dict[str, Any]:
    name = entry["name"]
    skills_root = (root / SKILLS_REL).resolve()
    vendor_dir = root / SKILLS_REL / name
    try:
        vendor_dir.resolve().relative_to(skills_root)
    except ValueError as exc:
        raise RuntimeError(f"skill dir escapes vendor/skills: {name!r}") from exc
    if vendor_dir.resolve() == skills_root:
        raise RuntimeError(f"invalid skill dir: {name!r}")
    old_base = entry["baseCommit"].lower()
    result: dict[str, Any] = {
        "name": name,
        "status": "unchanged",
        "baseBefore": old_base,
        "baseAfter": old_base,
        "conflicts": [],
        "markers": [],
    }
    # pendingCommit：先检查冲突标记与未替换的二进制冲突，干净时提升为 baseCommit。
    pending = entry.get("pendingCommit")
    if pending:
        markers: list[str] = []
        if vendor_dir.is_dir():
            for path in sorted(vendor_dir.rglob("*")):
                if path.is_file():
                    markers.extend(conflict_markers(path))
        if markers:
            result["status"] = "unresolved"
            result["markers"] = markers
            return result
        pending_conflicts = entry.get("pendingConflicts")
        unresolved_files: list[str] = []
        if isinstance(pending_conflicts, dict):
            for rel, digest in pending_conflicts.items():
                if not isinstance(rel, str) or not is_safe_rel_path(rel):
                    continue
                path = vendor_dir / rel
                if path.is_file() and file_digest(path) == str(digest).lower():
                    unresolved_files.append(rel)
        if unresolved_files:
            result["status"] = "unresolved"
            result["pendingFiles"] = sorted(unresolved_files)
            return result
        entry["baseCommit"] = pending.lower()
        rebind_source(entry, old_base, entry["baseCommit"])
        entry.pop("pendingCommit", None)
        entry.pop("pendingConflicts", None)
        result["baseAfter"] = entry["baseCommit"]
        result["status"] = "promoted"

    target = resolve_ref(entry["repo"], entry["ref"])
    current_base = entry["baseCommit"].lower()
    if target == current_base:
        if result["status"] == "promoted":
            result["status"] = "updated"
        return result

    merged, conflicts = merge_skill(entry, target, vendor_dir)
    # 完整写回 vendor 目录（删除上游删掉且我们未改的文件）。
    if vendor_dir.exists():
        shutil.rmtree(vendor_dir)
    vendor_dir.mkdir(parents=True, exist_ok=True)
    for rel, data in merged.items():
        safe_write(vendor_dir, rel, data)

    if conflicts:
        entry["baseCommit"] = current_base
        entry["pendingCommit"] = target
        pending_conflicts: dict[str, str] = {}
        for rel in conflicts:
            path = vendor_dir / rel
            if is_safe_rel_path(rel) and path.is_file() and not conflict_markers(path):
                pending_conflicts[rel] = file_digest(path)
        if pending_conflicts:
            entry["pendingConflicts"] = pending_conflicts
        else:
            entry.pop("pendingConflicts", None)
        result["status"] = "conflict"
        result["conflicts"] = conflicts
        result["baseAfter"] = current_base
        return result
    entry["baseCommit"] = target
    rebind_source(entry, current_base, target)
    entry.pop("pendingCommit", None)
    entry.pop("pendingConflicts", None)
    result["status"] = "updated"
    result["baseAfter"] = target
    return result


def write_manifest(root: Path, data: dict[str, Any]) -> None:
    path = root / MANIFEST_REL
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8", newline="\n")


def sync(root: Path) -> int:
    data, errors = load_manifest(root, require_count=False)
    if data is None or errors:
        for item in errors:
            print(item)
        return 1
    skills = data.get("skills")
    failed = False
    for entry in skills:
        if not isinstance(entry, dict):
            continue
        try:
            result = sync_skill(root, entry)
        except Exception as exc:  # noqa: BLE001
            name = entry.get("name", "?")
            print(f"{name}: error: {exc}")
            failed = True
            continue
        name = result["name"]
        if result["status"] == "unchanged":
            print(f"{name}: unchanged")
        elif result["status"] in ("updated", "promoted"):
            print(f"{name}: {result['baseBefore']} → {result['baseAfter']}")
        elif result["status"] == "unresolved":
            if result.get("markers"):
                print(f"{name}: unresolved conflict markers (pendingCommit {entry.get('pendingCommit')})")
                for marker in result["markers"]:
                    print(f"  {marker}")
            else:
                print(f"{name}: unresolved pending conflicts (pendingCommit {entry.get('pendingCommit')})")
                for rel in result.get("pendingFiles", []):
                    print(f"  {rel}")
            failed = True
        elif result["status"] == "conflict":
            print(f"{name}: conflict (base stays {result['baseBefore']}, pendingCommit {entry.get('pendingCommit')})")
            for conflict in result["conflicts"]:
                print(f"  {conflict}")
            failed = True

    write_manifest(root, data)
    return 2 if failed else 0


def main(argv: list[str]) -> int:
    if len(argv) != 2 or argv[1] not in ("--check", "--sync"):
        print("usage: sync_skills.py --check|--sync", file=sys.stderr)
        return 2
    root = repo_root_default()
    if argv[1] == "--check":
        return check(root)
    return sync(root)


if __name__ == "__main__":
    sys.exit(main(sys.argv))
