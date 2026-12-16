#!/usr/bin/env python3
"""Tern UI probe: read the rendered tree, find text, click it, scan plugin errors."""
import argparse
import json
import os
import subprocess
import sys
import time
from collections import Counter
from pathlib import Path

PLUGIN = "tern-workbench-panel"


def run_ctl(args, control, tern):
    p = subprocess.run(
        [tern, "ctl", "--control", str(control), *args],
        capture_output=True, text=True, encoding="utf-8", errors="replace",
    )
    if p.returncode != 0:
        raise SystemExit(p.stderr.strip() or p.stdout.strip() or "ctl failed")
    return p.stdout


def tree(control, tern):
    out = run_ctl(["tree"], control, tern)
    data = json.loads(out)
    return data.get("tree", data)


def classes(node):
    return (node.get("class") or "").split()


def walk(node, parent_rect=None, in_scope=None, scope=None):
    if in_scope is None:
        in_scope = scope is None
    if isinstance(node, list):
        for child in node:
            yield from walk(child, parent_rect, in_scope, scope)
        return
    if not isinstance(node, dict):
        return
    rect = node.get("rect") or parent_rect
    node_scope = in_scope or (scope is not None and scope in classes(node))
    yield node, rect, node_scope
    for child in node.get("children") or []:
        yield from walk(child, rect, node_scope, scope)


def matches_text(text, needle, exact):
    stripped = text.strip()
    if exact:
        return text == needle or stripped == needle
    return needle in text


def text_rects(root, needle=None, exact=False, scope=None):
    for node, rect, in_scope in walk(root, scope=scope):
        text = node.get("text")
        if not isinstance(text, str):
            continue
        if not in_scope:
            continue
        if needle is None or matches_text(text, needle, exact):
            if rect:
                yield text, rect


def click_rect(rect, control, tern):
    x = int(rect[0] + rect[2] / 2)
    y = int(rect[1] + rect[3] / 2)
    run_ctl(["click", str(x), str(y)], control, tern)
    return x, y


def click_text(root, needle, exact, control, tern, scope=None, last=False):
    matches = list(text_rects(root, needle, exact, scope))
    if not matches:
        print(f"not found: {needle}", file=sys.stderr)
        return 1
    text, rect = matches[-1] if last else matches[0]
    x, y = click_rect(rect, control, tern)
    print(f"clicked {text!r} at {x},{y}")
    return 0


def compact_text(node):
    parts = []

    def visit(value):
        if isinstance(value, dict):
            text = (value.get("text") or "").strip()
            if text:
                parts.append(text)
            for child in value.get("children") or []:
                visit(child)
        elif isinstance(value, list):
            for child in value:
                visit(child)

    visit(node)
    return " ".join(parts)


def daemon_path():
    if os.environ.get("TERN_DAEMON_LOG"):
        return Path(os.environ["TERN_DAEMON_LOG"])
    base = os.environ.get("LOCALAPPDATA") or str(Path.home() / "AppData" / "Local")
    return Path(base) / "Tern" / "Logs" / "tern-daemon.log"


def log_errors(since):
    path = daemon_path()
    if not path.exists():
        print(f"no log: {path}", file=sys.stderr)
        return 0
    with path.open("rb") as f:
        if since:
            f.seek(since)
        tail = f.read().decode("utf-8", "replace")
    hits = [line for line in tail.splitlines()
            if (f'plugin="{PLUGIN}"' in line or f"plugin:local:{PLUGIN}" in line)
            and any(s in line for s in ("plugin handler failed", "plugin style sheet has errors", "runtime error"))]
    if hits:
        print("\n".join(hits))
        return 1
    return 0


def add_scope(parser):
    parser.add_argument("--in", dest="scope", help="只匹配带该类名的节点子树")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--control", type=int, default=int(os.environ.get("TERN_CONTROL", "17311")))
    ap.add_argument("--tern", default=os.environ.get("TERN_BIN", "tern"))
    sub = ap.add_subparsers(dest="cmd", required=True)

    p = sub.add_parser("text")
    p.add_argument("--grep")
    add_scope(p)

    p = sub.add_parser("find")
    p.add_argument("needle")
    p.add_argument("--exact", action="store_true")
    p.add_argument("--last", action="store_true")
    add_scope(p)

    p = sub.add_parser("click")
    p.add_argument("needle")
    p.add_argument("--exact", action="store_true")
    p.add_argument("--last", action="store_true")
    add_scope(p)

    p = sub.add_parser("wait")
    p.add_argument("needle")
    p.add_argument("--exact", action="store_true")
    p.add_argument("--gone", action="store_true")
    p.add_argument("--timeout", type=float, default=10.0)
    add_scope(p)

    p = sub.add_parser("rows")
    p.add_argument("--class", dest="cls", default="sf-item")
    p.add_argument("--in", dest="scope")
    p.add_argument("--list", action="store_true")

    p = sub.add_parser("errors")
    p.add_argument("--since", type=int, default=0)

    args = ap.parse_args()
    if args.cmd == "errors":
        return log_errors(args.since)
    root = tree(args.control, args.tern)
    if args.cmd == "text":
        for text, rect in text_rects(root, args.grep, scope=args.scope):
            print(f"{text}\t{rect[0]:.1f},{rect[1]:.1f},{rect[2]:.1f},{rect[3]:.1f}")
        return 0
    if args.cmd == "find":
        matches = list(text_rects(root, args.needle, args.exact, args.scope))
        if not matches:
            print(f"not found: {args.needle}", file=sys.stderr)
            return 1
        text, rect = matches[-1] if args.last else matches[0]
        print(json.dumps({"text": text, "rect": rect}, ensure_ascii=False))
        return 0
    if args.cmd == "click":
        return click_text(root, args.needle, args.exact, args.control, args.tern,
                          scope=args.scope, last=args.last)
    if args.cmd == "wait":
        deadline = time.monotonic() + args.timeout
        while time.monotonic() < deadline:
            root = tree(args.control, args.tern)
            found = any(text_rects(root, args.needle, args.exact, args.scope))
            if found != args.gone:
                print(f"{'gone' if args.gone else 'found'}: {args.needle}")
                return 0
            time.sleep(0.25)
        print(f"timeout: {args.needle}", file=sys.stderr)
        return 1
    if args.cmd == "rows":
        rows = []
        for node, _rect, in_scope in walk(root, scope=args.scope):
            if not in_scope:
                continue
            if args.cls in classes(node):
                rows.append(compact_text(node))
        counts = Counter(rows)
        duplicates = [(text, count) for text, count in counts.items() if count > 1]
        print(f"rows: {len(rows)} unique: {len(counts)} duplicates: {len(duplicates)}")
        for text, count in duplicates[:20]:
            print(f"DUPLICATE x{count}: {text[:120]}")
        if args.list:
            for text in rows:
                print(text[:160])
        return 1 if duplicates else 0
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
