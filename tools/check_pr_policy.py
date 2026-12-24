#!/usr/bin/env python3
"""PR policy + repo invariant guards (agent-board #424, adopting #418/#419).

One CI step, fail closed. Always runs:
  - test discovery: every tests/*.spec.luau is required by tests/run.luau
    (a forgotten require would silently skip a spec);
  - invariants: no tracked .rbxl/.rbxlx place files, no --!nocheck,
    every .luau under src/ and tests/ starts with --!strict,
    no TODO without a board issue number.

On pull requests (BASE_SHA/HEAD_SHA set by CI) also runs the guards
ported from Arbor, where they caught silent stale-snapshot reverts:
  - context rule: a non-Markdown change must touch a context file
    (NOTES.md / README.md / AGENTS.md / CLAUDE.md / docs/**);
    bypass with [context-ok] in the PR title/body;
  - size: >300 changed lines emits a Tier B second-review warning;
  - stale snapshot: fail if a touched file is byte-identical to an
    older version on the base branch while differing from current
    base (the classic stale-copy revert); bypass intentional reverts
    with [stale-snapshot-ok] in the PR title/body. Files changed on
    both sides since the merge-base emit a warning to re-check the
    diff for out-of-scope reverts before merge.
"""

import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CONTEXT_FILES = {"NOTES.md", "README.md", "AGENTS.md", "CLAUDE.md"}
errors: list[str] = []


def git(*args: str) -> str:
    return subprocess.run(
        ["git", *args], cwd=ROOT, capture_output=True, text=True, check=False
    ).stdout


def fail(msg: str) -> None:
    errors.append(msg)
    print(f"::error::{msg}")


def warn(msg: str) -> None:
    print(f"::warning::{msg}")


def check_test_discovery() -> None:
    runner = (ROOT / "tests" / "run.luau").read_text()
    for spec in sorted((ROOT / "tests").glob("*.spec.luau")):
        stem = spec.name[: -len(".luau")]
        if stem not in runner:
            fail(
                f"tests/{spec.name} is not required by tests/run.luau; "
                "wire it in or the spec silently never runs"
            )


def check_invariants() -> None:
    for path in git("ls-files").splitlines():
        if path.endswith((".rbxl", ".rbxlx")):
            fail(f"{path}: binary place files are never committed")
    for base in ("src", "tests"):
        for path in sorted((ROOT / base).rglob("*.luau")):
            text = path.read_text()
            rel = path.relative_to(ROOT)
            if not text.startswith("--!strict"):
                fail(f"{rel}: every .luau file starts with --!strict")
            if "--!nocheck" in text:
                fail(f"{rel}: --!nocheck is not allowed")
            for lineno, line in enumerate(text.splitlines(), 1):
                if "TODO" in line and not re.search(r"#\d+", line):
                    fail(f"{rel}:{lineno}: TODO needs a board issue number")


def blob(ref: str, path: str) -> str | None:
    out = subprocess.run(
        ["git", "rev-parse", f"{ref}:{path}"],
        cwd=ROOT,
        capture_output=True,
        text=True,
        check=False,
    )
    return out.stdout.strip() if out.returncode == 0 else None


def check_pr() -> None:
    base = os.environ.get("BASE_SHA", "")
    head = os.environ.get("HEAD_SHA", "")
    if not base or not head:
        print("pr-policy: no BASE_SHA/HEAD_SHA (not a PR); PR checks skipped")
        return
    pr_text = os.environ.get("PR_TITLE", "") + "\n" + os.environ.get("PR_BODY", "")
    merge_base = git("merge-base", base, head).strip() or base
    changed = [
        p for p in git("diff", "--name-only", f"{merge_base}..{head}").splitlines() if p
    ]
    print(f"pr-policy: {len(changed)} changed files vs merge-base {merge_base[:7]}")

    # Context rule.
    non_md = [p for p in changed if not p.endswith(".md")]
    touches_context = any(
        p in CONTEXT_FILES or p.startswith("docs/") for p in changed
    )
    if non_md and not touches_context and "[context-ok]" not in pr_text:
        fail(
            "non-Markdown change without a context update: touch NOTES.md "
            "(Recent work + reference), README.md, AGENTS.md, or docs/ in "
            "the same PR, or put [context-ok] in the PR title/body"
        )

    # Size / Tier B warning.
    total = 0
    for line in git("diff", "--numstat", f"{merge_base}..{head}").splitlines():
        parts = line.split("\t")
        if len(parts) >= 2:
            total += sum(int(n) for n in parts[:2] if n.isdigit())
    print(f"pr-policy: {total} changed lines")
    if total > 300:
        warn(
            f"{total} changed lines (>300): Tier B, needs a second review; "
            "consider splitting (target <200, split >400)"
        )

    # Stale-snapshot guard.
    if "[stale-snapshot-ok]" not in pr_text:
        for path in changed:
            head_blob = blob(head, path)
            base_blob = blob(base, path)
            if head_blob is None or base_blob is None or head_blob == base_blob:
                continue
            history = git("log", "--format=%H", "-n", "50", base, "--", path).split()
            for older in history[1:]:
                if blob(older, path) == head_blob:
                    fail(
                        f"{path}: byte-identical to an older base version "
                        f"({older[:7]}) while differing from current base — "
                        "stale snapshot revert? Rebase onto current main, "
                        "or put [stale-snapshot-ok] in the PR title/body "
                        "for an intentional revert"
                    )
                    break

    # Diverged-overlap warning (context appends are expected; warn only).
    base_changed = set(
        git("diff", "--name-only", f"{merge_base}..{base}").splitlines()
    )
    overlap = [p for p in changed if p in base_changed and p not in CONTEXT_FILES]
    if overlap:
        warn(
            "branch and base both changed: "
            + ", ".join(sorted(overlap))
            + " — check the PR diff for out-of-scope reverts before merge"
        )


def main() -> int:
    check_test_discovery()
    check_invariants()
    check_pr()
    if errors:
        print(f"pr-policy: {len(errors)} failure(s)")
        return 1
    print("pr-policy: ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
