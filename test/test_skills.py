#!/usr/bin/env python3
"""vendor 技能 manifest、校验与维护者同步脚本测试（不联网）。"""
from __future__ import annotations

import contextlib
import io
import json
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO / "scripts"))
import sync_skills as ss  # noqa: E402

SHA_A = "a" * 40
SHA_B = "b" * 40


def git(cwd: Path, *args: str) -> str:
    res = subprocess.run(
        ["git", *args],
        cwd=str(cwd),
        text=True,
        encoding="utf-8",
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=True,
    )
    return res.stdout.strip()


def write_files(root: Path, files: dict[str, bytes | str]) -> None:
    for rel, data in files.items():
        dest = root / rel
        dest.parent.mkdir(parents=True, exist_ok=True)
        if isinstance(data, str):
            dest.write_text(data, encoding="utf-8", newline="\n")
        else:
            dest.write_bytes(data)


def make_manifest_entry(name: str, **overrides: object) -> dict[str, object]:
    entry: dict[str, object] = {
        "name": name,
        "group": "cursor",
        "repo": "example/repo",
        "path": f"skills/{name}",
        "ref": SHA_A,
        "baseCommit": SHA_A,
        "license": "MIT",
        "licensePath": "LICENSE",
        "source": f"https://github.com/example/repo/tree/{SHA_A}/skills/{name}",
    }
    entry.update(overrides)
    return entry


def make_check_fixture(root: Path, count: int = 22) -> list[dict[str, object]]:
    skills = []
    for i in range(count):
        name = f"skill-{i:02d}"
        rel = f"vendor/skills/{name}"
        write_files(
            root,
            {
                f"{rel}/SKILL.md": f"---\nname: {name}\ndescription: test\n---\nbody\n",
                f"{rel}/LICENSE": "MIT\n",
            },
        )
        group = "cursor" if i < 18 else "oil"
        skills.append(make_manifest_entry(name, group=group))
    manifest = {"schema": 1, "skills": skills}
    (root / "vendor").mkdir(parents=True, exist_ok=True)
    (root / "vendor/upstreams.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    return skills


def make_upstream(root: Path) -> tuple[Path, tuple[str, str]]:
    """创建含 base/target 两提交与 tag v1/v2 的上游仓库。"""
    up = root / "upstream"
    up.mkdir()
    git(up, "init", "-q")
    git(up, "config", "user.email", "test@example.invalid")
    git(up, "config", "user.name", "test")
    git(up, "config", "core.autocrlf", "false")
    return up, ("", "")


def commit_upstream(up: Path, files: dict[str, bytes | str], message: str, tag: str) -> str:
    # 清掉工作区旧文件（保留 .git）后提交给定文件全树
    for child in list(up.iterdir()):
        if child.name == ".git":
            continue
        if child.is_dir():
            shutil.rmtree(child)
        else:
            child.unlink()
    write_files(up, files)
    git(up, "add", "-A")
    git(up, "commit", "-q", "-m", message)
    git(up, "tag", tag)
    return git(up, "rev-parse", "HEAD")


def setup_sync_root(
    tmp: Path,
    upstream: Path,
    *,
    name: str,
    path: str,
    base_commit: str,
    ref: str,
    ours: dict[str, bytes | str],
    license_path: str = "LICENSE",
) -> tuple[Path, dict[str, object]]:
    root = tmp / "repo"
    root.mkdir()
    (root / "vendor").mkdir()
    write_files(root / f"vendor/skills/{name}", ours)
    entry = make_manifest_entry(
        name,
        repo=upstream.resolve().as_uri(),
        path=path,
        ref=ref,
        baseCommit=base_commit,
        licensePath=license_path,
        source=f"https://github.com/example/repo/tree/{base_commit}/skills/{name}",
    )
    manifest = {"schema": 1, "skills": [entry]}
    (root / "vendor/upstreams.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    return root, entry


def read_manifest(root: Path) -> dict[str, object]:
    return json.loads((root / "vendor/upstreams.json").read_text(encoding="utf-8"))


class ManifestCheckTests(unittest.TestCase):
    def test_real_vendor_check_passes(self) -> None:
        self.assertEqual(ss.check_repo(REPO), [])
        data = json.loads((REPO / "vendor/upstreams.json").read_text(encoding="utf-8"))
        self.assertEqual(data["schema"], 1)
        self.assertEqual(len(data["skills"]), 22)
        self.assertEqual(len({s["name"] for s in data["skills"]}), 22)
        cursor = [s for s in data["skills"] if s["group"] == "cursor"]
        oil = [s for s in data["skills"] if s["group"] == "oil"]
        self.assertEqual(len(cursor), 18)
        self.assertEqual(len(oil), 4)
        self.assertEqual([s["name"] for s in data["skills"][-4:]], [
            "oil-explore", "oil-refactor", "oil-govern", "oil-skill-creator"
        ])
        for entry in data["skills"]:
            skill_dir = REPO / "vendor/skills" / entry["name"]
            self.assertTrue((skill_dir / "SKILL.md").is_file())
            self.assertTrue((skill_dir / "LICENSE").is_file())
            self.assertTrue(entry["license"])
            self.assertTrue(entry["licensePath"])
            self.assertTrue(entry["source"].startswith("https://github.com/"))
            self.assertIn(entry["repo"], entry["source"])
        self.assertNotIn("pendingCommit", [k for s in data["skills"] for k in s])
        self.assertNotIn("pendingConflicts", [k for s in data["skills"] for k in s])

    def test_check_passes_on_fixture(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            make_check_fixture(root)
            self.assertEqual(ss.check_repo(root), [])

    def test_check_detects_missing_skill_md_and_license(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            make_check_fixture(root)
            (root / "vendor/skills/skill-00/SKILL.md").unlink()
            (root / "vendor/skills/skill-01/LICENSE").unlink()
            errors = "\n".join(ss.check_repo(root))
            self.assertIn("skill-00/SKILL.md", errors)
            self.assertIn("skill-01/LICENSE", errors)

    def test_check_detects_frontmatter_name_mismatch(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            make_check_fixture(root)
            (root / "vendor/skills/skill-00/SKILL.md").write_text(
                "---\nname: other\n---\n", encoding="utf-8"
            )
            errors = "\n".join(ss.check_repo(root))
            self.assertIn("frontmatter name", errors)

    def test_check_detects_extra_directory(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            make_check_fixture(root)
            extra = root / "vendor/skills/not-in-manifest"
            extra.mkdir()
            errors = "\n".join(ss.check_repo(root))
            self.assertIn("not-in-manifest", errors)
            self.assertIn("not in manifest", errors)

    def test_check_detects_bad_sha_and_missing_fields(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            skills = make_check_fixture(root)
            skills[0]["baseCommit"] = "xyz"
            skills[1]["license"] = ""
            skills[2]["licensePath"] = ""
            skills[3]["source"] = "ftp://bad"
            (root / "vendor/upstreams.json").write_text(
                json.dumps({"schema": 1, "skills": skills}), encoding="utf-8"
            )
            errors = "\n".join(ss.check_repo(root))
            self.assertIn("baseCommit", errors)
            self.assertIn("skill-01", errors)
            self.assertIn("licensePath", errors)
            self.assertIn("source must be", errors)

    def test_check_detects_source_not_pinned_to_base(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            skills = make_check_fixture(root)
            skills[0]["source"] = (
                f"https://github.com/example/repo/tree/{'0' * 40}/skills/{skills[0]['name']}"
            )
            (root / "vendor/upstreams.json").write_text(
                json.dumps({"schema": 1, "skills": skills}), encoding="utf-8"
            )
            errors = "\n".join(ss.check_repo(root))
            self.assertIn("source must match repo/path/baseCommit", errors)

    def test_check_detects_wrong_count_and_duplicates(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            skills = make_check_fixture(root)
            skills[1]["name"] = skills[0]["name"]
            (root / "vendor/upstreams.json").write_text(
                json.dumps({"schema": 1, "skills": skills}), encoding="utf-8"
            )
            errors = "\n".join(ss.check_repo(root))
            self.assertIn("duplicate skill name", errors)

            skills = skills[:21]
            (root / "vendor/upstreams.json").write_text(
                json.dumps({"schema": 1, "skills": skills}), encoding="utf-8"
            )
            errors = "\n".join(ss.check_repo(root))
            self.assertIn("expected 22 skills", errors)

    def test_check_detects_pending_and_conflict_markers(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            skills = make_check_fixture(root)
            skills[0]["pendingCommit"] = SHA_B
            (root / "vendor/upstreams.json").write_text(
                json.dumps({"schema": 1, "skills": skills}), encoding="utf-8"
            )
            errors = "\n".join(ss.check_repo(root))
            self.assertIn("pendingCommit", errors)

            skills[0].pop("pendingCommit")
            skills[0]["pendingConflicts"] = {"SKILL.md": "a" * 64}
            (root / "vendor/upstreams.json").write_text(
                json.dumps({"schema": 1, "skills": skills}), encoding="utf-8"
            )
            errors = "\n".join(ss.check_repo(root))
            self.assertIn("pendingConflicts requires pendingCommit", errors)
            skills[0].pop("pendingConflicts")
            (root / "vendor/upstreams.json").write_text(
                json.dumps({"schema": 1, "skills": skills}), encoding="utf-8"
            )
            (root / "vendor/skills/skill-00/SKILL.md").write_text(
                "---\nname: skill-00\n---\n<<<<<<< ours\nx\n=======\ny\n>>>>>>> theirs\n",
                encoding="utf-8",
            )
            errors = "\n".join(ss.check_repo(root))
            self.assertIn("conflict marker", errors)
            self.assertIn("SKILL.md:4", errors)

    def test_check_detects_bad_ref(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            skills = make_check_fixture(root)
            skills[0]["ref"] = "bad ref!"
            (root / "vendor/upstreams.json").write_text(
                json.dumps({"schema": 1, "skills": skills}), encoding="utf-8"
            )
            errors = "\n".join(ss.check_repo(root))
            self.assertIn("ref must be", errors)

    def test_check_detects_git_metadata_and_unsafe_manifest_fields(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            skills = make_check_fixture(root)
            write_files(root / "vendor/skills/skill-00", {".git/HEAD": "ref: refs/heads/main\n"})
            skills[1]["name"] = "../escape"
            skills[2]["path"] = "../outside"
            skills[3]["licensePath"] = "C:/abs/LICENSE"
            (root / "vendor/upstreams.json").write_text(
                json.dumps({"schema": 1, "skills": skills}), encoding="utf-8"
            )
            errors = "\n".join(ss.check_repo(root))
            self.assertIn("excluded path present", errors)
            self.assertIn("name must be a safe single path component", errors)
            self.assertIn("path must be a safe relative path", errors)
            self.assertIn("licensePath must be a safe relative path", errors)

    def test_safe_path_helpers(self) -> None:
        self.assertTrue(ss.is_safe_name("oil-explore"))
        self.assertFalse(ss.is_safe_name("../escape"))
        self.assertFalse(ss.is_safe_name("a/b"))
        self.assertTrue(ss.is_safe_rel_path(".") is False)
        self.assertTrue(ss.is_safe_rel_path(".", allow_dot=True))
        self.assertTrue(ss.is_safe_rel_path("skills/oil-explore"))
        for bad in ("../x", "/abs", "C:/x", "a\\b", "a/../b", "a//b", "a/", "a\x00b"):
            self.assertFalse(ss.is_safe_rel_path(bad), bad)


@unittest.skipUnless(shutil.which("git"), "git required")
class SyncTests(unittest.TestCase):
    def test_three_way_merge_keeps_local_adaptation_and_takes_upstream(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            up, _ = make_upstream(tmp_path)
            base = commit_upstream(
                up,
                {
                    "LICENSE": "MIT\n",
                    "skills/demo/SKILL.md": "base line one\nbase line two\nbase line three\nbase line four\nbase line five\n",
                },
                "base",
                "v1",
            )
            target = commit_upstream(
                up,
                {
                    "LICENSE": "MIT\n",
                    "skills/demo/SKILL.md": "base line one\nbase line two\nbase line three\nbase line four\nupstream changed line five\n",
                },
                "target",
                "v2",
            )
            root, _ = setup_sync_root(
                tmp_path,
                up,
                name="demo",
                path="skills/demo",
                base_commit=base,
                ref="v2",
                ours={
                    "SKILL.md": "local adaptation line one\nbase line two\nbase line three\nbase line four\nbase line five\n",
                    "LICENSE": "MIT\n",
                },
            )
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                code = ss.sync(root)
            self.assertEqual(code, 0)
            merged = (root / "vendor/skills/demo/SKILL.md").read_text(encoding="utf-8")
            self.assertEqual(
                merged,
                "local adaptation line one\nbase line two\nbase line three\nbase line four\nupstream changed line five\n",
            )
            self.assertEqual((root / "vendor/skills/demo/LICENSE").read_text(encoding="utf-8"), "MIT\n")
            self.assertFalse((root / "vendor/skills/demo/.git").exists())
            manifest = read_manifest(root)
            self.assertEqual(manifest["skills"][0]["baseCommit"], target)
            self.assertEqual(
                manifest["skills"][0]["source"],
                f"https://github.com/example/repo/tree/{target}/skills/demo",
            )
            self.assertNotIn("pendingCommit", manifest["skills"][0])
            self.assertIn(base, out.getvalue())
            self.assertIn(target, out.getvalue())

    def test_merge_handles_upstream_add_delete_rename_and_sha_ref(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            up, _ = make_upstream(tmp_path)
            base = commit_upstream(
                up,
                {
                    "LICENSE": "MIT\n",
                    "skills/demo/SKILL.md": "line one\nline two\nline three\nline four\n",
                    "skills/demo/old-name.txt": "renamed content\n",
                    "skills/demo/delete-me.txt": "to be deleted\n",
                },
                "base",
                "v1",
            )
            target = commit_upstream(
                up,
                {
                    "LICENSE": "MIT\n",
                    "skills/demo/SKILL.md": "line one\nline two\nline three\nline four upstream\n",
                    "skills/demo/new-name.txt": "renamed content\n",
                    "skills/demo/added.txt": "added upstream\n",
                },
                "target",
                "v2",
            )
            root, _ = setup_sync_root(
                tmp_path,
                up,
                name="demo",
                path="skills/demo",
                base_commit=base,
                ref=target,
                ours={
                    "SKILL.md": "local first line\nline two\nline three\nline four\n",
                    "old-name.txt": "renamed content\n",
                    "delete-me.txt": "to be deleted\n",
                    "LICENSE": "MIT\n",
                },
            )
            with contextlib.redirect_stdout(io.StringIO()):
                code = ss.sync(root)
            self.assertEqual(code, 0)
            skill_dir = root / "vendor/skills/demo"
            self.assertEqual((skill_dir / "added.txt").read_text(encoding="utf-8"), "added upstream\n")
            self.assertFalse((skill_dir / "delete-me.txt").exists())
            self.assertFalse((skill_dir / "old-name.txt").exists())
            self.assertEqual((skill_dir / "new-name.txt").read_text(encoding="utf-8"), "renamed content\n")
            self.assertIn("local first line", (skill_dir / "SKILL.md").read_text(encoding="utf-8"))
            self.assertIn("line four upstream", (skill_dir / "SKILL.md").read_text(encoding="utf-8"))
            self.assertFalse((skill_dir / ".git").exists())

    def test_unchanged_when_ref_matches_base(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            up, _ = make_upstream(tmp_path)
            base = commit_upstream(
                up,
                {"LICENSE": "MIT\n", "skills/demo/SKILL.md": "a\nb\nc\n"},
                "base",
                "v1",
            )
            root, _ = setup_sync_root(
                tmp_path,
                up,
                name="demo",
                path="skills/demo",
                base_commit=base,
                ref=base,
                ours={"SKILL.md": "local adaptation\nb\nc\n", "LICENSE": "MIT\n"},
            )
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                code = ss.sync(root)
            self.assertEqual(code, 0)
            self.assertIn("unchanged", out.getvalue())
            self.assertIn("local adaptation", (root / "vendor/skills/demo/SKILL.md").read_text(encoding="utf-8"))

    def test_sync_rejects_invalid_manifest_before_touching_files(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "repo"
            write_files(
                root,
                {
                    "vendor/upstreams.json": json.dumps(
                        {"schema": 1, "skills": [make_manifest_entry("../escape", ref=SHA_A)]}
                    ),
                    "vendor/escape/keep.txt": "do not delete\n",
                },
            )
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                code = ss.sync(root)
            self.assertEqual(code, 1)
            self.assertIn("name must be a safe single path component", out.getvalue())
            self.assertEqual((root / "vendor/escape/keep.txt").read_text(encoding="utf-8"), "do not delete\n")

    def test_text_conflict_pending_flow(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            up, _ = make_upstream(tmp_path)
            base = commit_upstream(
                up,
                {"LICENSE": "MIT\n", "skills/demo/SKILL.md": "alpha\nbeta\ngamma\n"},
                "base",
                "v1",
            )
            target = commit_upstream(
                up,
                {"LICENSE": "MIT\n", "skills/demo/SKILL.md": "theirs\ngamma\n"},
                "target",
                "v2",
            )
            root, _ = setup_sync_root(
                tmp_path,
                up,
                name="demo",
                path="skills/demo",
                base_commit=base,
                ref="v2",
                ours={"SKILL.md": "ours\nbeta\ngamma\n", "LICENSE": "MIT\n"},
            )
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                code = ss.sync(root)
            self.assertEqual(code, 2)
            manifest = read_manifest(root)
            entry = manifest["skills"][0]
            self.assertEqual(entry["baseCommit"], base)
            self.assertEqual(entry["pendingCommit"], target)
            self.assertIn("SKILL.md", out.getvalue())
            conflicted = (root / "vendor/skills/demo/SKILL.md").read_text(encoding="utf-8")
            self.assertIn("<<<<<<< ", conflicted)
            self.assertIn("=======", conflicted)
            self.assertIn(">>>>>>> ", conflicted)

            # 未解决再次 --sync：仍失败，base 与 pending 不变
            out2 = io.StringIO()
            with contextlib.redirect_stdout(out2):
                code2 = ss.sync(root)
            self.assertEqual(code2, 2)
            entry2 = read_manifest(root)["skills"][0]
            self.assertEqual(entry2["baseCommit"], base)
            self.assertEqual(entry2["pendingCommit"], target)
            self.assertIn("conflict marker", out2.getvalue())

            # 解决后再次 --sync：提升 pending 为 base
            (root / "vendor/skills/demo/SKILL.md").write_text(
                "resolved\ngamma\n", encoding="utf-8", newline="\n"
            )
            out3 = io.StringIO()
            with contextlib.redirect_stdout(out3):
                code3 = ss.sync(root)
            self.assertEqual(code3, 0)
            entry3 = read_manifest(root)["skills"][0]
            self.assertEqual(entry3["baseCommit"], target)
            self.assertEqual(
                entry3["source"],
                f"https://github.com/example/repo/tree/{target}/skills/demo",
            )
            self.assertNotIn("pendingCommit", entry3)
            self.assertEqual(
                (root / "vendor/skills/demo/SKILL.md").read_text(encoding="utf-8"),
                "resolved\ngamma\n",
            )
            self.assertIn(base, out3.getvalue())
            self.assertIn(target, out3.getvalue())

    def test_binary_conflict_is_listed_and_pending(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            up, _ = make_upstream(tmp_path)
            base = commit_upstream(
                up,
                {"LICENSE": "MIT\n", "skills/demo/SKILL.md": "x\n", "skills/demo/icon.bin": b"\x00\x01"},
                "base",
                "v1",
            )
            target = commit_upstream(
                up,
                {"LICENSE": "MIT\n", "skills/demo/SKILL.md": "x\n", "skills/demo/icon.bin": b"\x00\x03"},
                "target",
                "v2",
            )
            root, _ = setup_sync_root(
                tmp_path,
                up,
                name="demo",
                path="skills/demo",
                base_commit=base,
                ref="v2",
                ours={
                    "SKILL.md": "x\n",
                    "icon.bin": b"\x00\x02",
                    "LICENSE": "MIT\n",
                },
            )
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                code = ss.sync(root)
            self.assertEqual(code, 2)
            self.assertIn("icon.bin", out.getvalue())
            entry = read_manifest(root)["skills"][0]
            self.assertEqual(entry["baseCommit"], base)
            self.assertEqual(entry["pendingCommit"], target)
            self.assertEqual(list(entry["pendingConflicts"]), ["icon.bin"])
            self.assertEqual(len(entry["pendingConflicts"]["icon.bin"]), 64)
            # 二进制冲突不写文本标记，但保留 deep 现有字节供维护者手工选定
            self.assertEqual((root / "vendor/skills/demo/icon.bin").read_bytes(), b"\x00\x02")

            # 未手工选定前再次 --sync：pending 不提升
            out2 = io.StringIO()
            with contextlib.redirect_stdout(out2):
                code2 = ss.sync(root)
            self.assertEqual(code2, 2)
            entry2 = read_manifest(root)["skills"][0]
            self.assertEqual(entry2["baseCommit"], base)
            self.assertEqual(entry2["pendingCommit"], target)
            self.assertIn("icon.bin", out2.getvalue())

            # 手工选定最终文件后再次 --sync：提升 pending 为 base
            (root / "vendor/skills/demo/icon.bin").write_bytes(b"\x00\x03")
            out3 = io.StringIO()
            with contextlib.redirect_stdout(out3):
                code3 = ss.sync(root)
            self.assertEqual(code3, 0)
            entry3 = read_manifest(root)["skills"][0]
            self.assertEqual(entry3["baseCommit"], target)
            self.assertNotIn("pendingCommit", entry3)
            self.assertNotIn("pendingConflicts", entry3)
            self.assertEqual((root / "vendor/skills/demo/icon.bin").read_bytes(), b"\x00\x03")

    def test_sync_never_touches_user_skill_dirs(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            fake_home = tmp_path / "home"
            user_skill = fake_home / ".omp/agent/skills/demo"
            write_files(user_skill, {"SKILL.md": "user copy\n"})
            before = sorted(str(p.relative_to(fake_home)) for p in fake_home.rglob("*"))
            up, _ = make_upstream(tmp_path)
            base = commit_upstream(
                up,
                {"LICENSE": "MIT\n", "skills/demo/SKILL.md": "a\nb\nc\n"},
                "base",
                "v1",
            )
            root, _ = setup_sync_root(
                tmp_path,
                up,
                name="demo",
                path="skills/demo",
                base_commit=base,
                ref="v1",
                ours={"SKILL.md": "local\nb\nc\n", "LICENSE": "MIT\n"},
            )
            import os

            old = {k: os.environ.get(k) for k in ("HOME", "USERPROFILE")}
            try:
                os.environ["HOME"] = str(fake_home)
                os.environ["USERPROFILE"] = str(fake_home)
                with contextlib.redirect_stdout(io.StringIO()):
                    ss.sync(root)
            finally:
                for k, v in old.items():
                    if v is None:
                        os.environ.pop(k, None)
                    else:
                        os.environ[k] = v
            after = sorted(str(p.relative_to(fake_home)) for p in fake_home.rglob("*"))
            self.assertEqual(before, after)
            self.assertEqual((user_skill / "SKILL.md").read_text(encoding="utf-8"), "user copy\n")

    def test_cli_check_returns_zero(self) -> None:
        res = subprocess.run(
            [sys.executable, str(REPO / "scripts/sync_skills.py"), "--check"],
            text=True,
            encoding="utf-8",
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
        self.assertIn("22 skills OK", res.stdout)


class SkillAdaptationTests(unittest.TestCase):
    MATT_SKILLS = {
        "research",
        "grilling",
        "to-spec",
        "diagnosing-bugs",
        "code-review",
        "pr",
        "writing-for-agents",
        "codebase-design",
    }

    def _skills(self) -> dict[str, tuple[str, bool, str]]:
        out: dict[str, tuple[str, bool, str]] = {}
        for path in sorted((REPO / "vendor/skills").glob("*/SKILL.md")):
            text = path.read_text(encoding="utf-8")
            fm = text.split("---", 2)[1]
            desc = ""
            lines = fm.splitlines()
            for i, line in enumerate(lines):
                if line.startswith("description:"):
                    desc = line.split(":", 1)[1].strip()
                    if not desc:
                        extra: list[str] = []
                        for follow in lines[i + 1 :]:
                            if follow.startswith(" "):
                                extra.append(follow.strip())
                            else:
                                break
                        desc = " ".join(extra)
                    break
            if desc.startswith('"') and desc.endswith('"'):
                desc = desc[1:-1]
            user_invoked = "disable-model-invocation: true" in fm
            out[path.parent.name] = (desc, user_invoked, text)
        return out

    def test_user_invoked_descriptions_are_one_line_summaries(self) -> None:
        for name, (desc, user_invoked, _) in self._skills().items():
            if not user_invoked:
                continue
            self.assertLessEqual(len(desc), 160, f"{name}: description too long")
            self.assertNotIn("\n", desc, name)
            self.assertNotRegex(desc, r"\bUse (for|when)\b|当用户", name)

    def test_model_invoked_descriptions_have_trigger(self) -> None:
        for name, (desc, user_invoked, _) in self._skills().items():
            if user_invoked:
                continue
            self.assertTrue("Use" in desc or "使用" in desc, f"{name}: missing trigger")

    def test_skill_references_resolve_and_are_model_invoked(self) -> None:
        skills = self._skills()
        allow = {"data-diff"}
        patterns = [
            r"Apply the \*\*([a-z][a-z0-9-]+)\*\* skill",
            r"Write it through `([a-z][a-z0-9-]+)`",
            r"start with `([a-z][a-z0-9-]+)`",
            r"\buse `([a-z][a-z0-9-]+)`",
            r"\bUse ([a-z][a-z0-9-]+) for\b",
            r"(?:进入|先用|再用|转交|交给|调用|衔接|使用)\s*`([a-z][a-z0-9-]+)`",
        ]
        for name, (_, _, text) in skills.items():
            for pattern in patterns:
                for match in re.finditer(pattern, text):
                    ref = match.group(1)
                    if ref in allow or ref == name:
                        continue
                    if ref in skills:
                        self.assertFalse(
                            skills[ref][1],
                            f"{name} references user-invoked skill {ref}",
                        )
                    elif pattern.startswith("(?:进入"):
                        continue
                    else:
                        self.assertIn(
                            ref,
                            self.MATT_SKILLS,
                            f"{name} references unknown skill {ref}",
                        )

    def test_dev_profile_parser_copies_identical(self) -> None:
        files = [
            REPO / "vendor/skills/oil-explore/scripts/repo_map.py",
            REPO / "vendor/skills/oil-govern/scripts/audit_repo.py",
            REPO / "vendor/skills/oil-refactor/scripts/refactor_check.py",
        ]
        blocks: list[str] = []
        for path in files:
            text = path.read_text(encoding="utf-8")
            start = text.index("# ---- 项目开发约定（oil-dev）解析")
            self.assertIn("三个脚本", text[start : start + 80], str(path))
            anchor = text.index("def _load_dev_profile", start)
            match = re.search(r"\n(?=(?:def |class |# ---- ))", text[anchor:])
            assert match is not None
            blocks.append(text[start : anchor + match.start()])
        self.assertEqual(len(set(blocks)), 1)

    def test_preferences_docs_match_single_owner(self) -> None:
        text = (REPO / "vendor/skills/oil-explore/scripts/preferences.py").read_text(encoding="utf-8")
        self.assertIn("oil-explore 的个人偏好文件", text)
        self.assertIn("## oil-explore", text)
        self.assertNotIn("整个系列共用", text)
        self.assertNotIn("oil-delegate", text)

    def test_discovery_blocks_are_identical(self) -> None:
        def block(path: Path) -> str:
            text = path.read_text(encoding="utf-8").replace("\r\n", "\n")
            start = text.index("# ---- 测试与构建入口发现")
            end = text.index("# ---- 项目开发约定（oil-dev）解析", start)
            return text[start:end]

        self.assertEqual(
            block(REPO / "vendor/skills/oil-explore/scripts/repo_map.py"),
            block(REPO / "vendor/skills/oil-govern/scripts/audit_repo.py"),
        )


if __name__ == "__main__":
    unittest.main(verbosity=2)
