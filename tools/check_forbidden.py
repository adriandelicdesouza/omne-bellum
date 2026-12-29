"""Fail if tracked files contain secrets, forbidden binaries/saves, or oversized dumps.

Stdlib only. Scans ``git ls-files`` by default, or explicit paths when passed on
the command line (used by unit tests). Exits 0 when clean, 1 when any rule fires.
Matched secret values are masked before printing.
"""

from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent

MAX_FILE_BYTES = 10 * 1024 * 1024  # 10 MB ceiling (D15 asset standardization)

FORBIDDEN_SUFFIXES = {
    ".exe",
    ".dll",
    ".so",
    ".dylib",
    ".pck",
    ".zip",
    ".db",
    ".sqlite",
    ".sqlite3",
    ".blend1",
}

SECRET_PATTERNS: list[tuple[str, re.Pattern[str]]] = [
    ("private-key", re.compile(r"-----BEGIN (?:[A-Z0-9]+ )*PRIVATE KEY-----")),
    (
        "github-token",
        re.compile(r"\b(?:gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,})"),
    ),
    ("aws-access-key-id", re.compile(r"\b(?:AKIA|ASIA)[0-9A-Z]{16}\b")),
    ("anthropic-key", re.compile(r"sk-ant-[A-Za-z0-9_\-]{20,}")),
    ("openai-key", re.compile(r"sk-proj-[A-Za-z0-9_\-]{20,}")),
]

# Machine-local user paths must not leak into runtime scripts, scenes, or schemas.
RUNTIME_SUFFIXES = {".gd", ".tscn", ".tres", ".godot", ".json", ".gdshader"}
LOCAL_USER_PATH_RE = re.compile(r"(?:[A-Za-z]:[\\/]+Users[\\/]+[A-Za-z0-9_.-]+|/Users/[A-Za-z0-9_.-]+|/home/[A-Za-z0-9_.-]+)")


def _mask(value: str) -> str:
    keep = min(4, max(1, len(value) // 4))
    return value[:keep] + "***"


def _tracked_files(repo_root: Path = REPO_ROOT) -> list[Path]:
    out = subprocess.run(
        ["git", "ls-files", "-z"],
        cwd=repo_root,
        check=True,
        capture_output=True,
    ).stdout.decode("utf-8", errors="replace")
    return [repo_root / p for p in out.split("\0") if p]


def _display(path: Path, repo_root: Path = REPO_ROOT) -> str:
    try:
        return path.resolve().relative_to(repo_root.resolve()).as_posix()
    except ValueError:
        return path.as_posix()


def _forbidden_env_file(path: Path) -> bool:
    name = path.name
    is_env = name == ".env" or name.startswith(".env.")
    return is_env and not name.endswith(".example")


def scan(paths: list[Path], repo_root: Path = REPO_ROOT) -> list[str]:
    findings: list[str] = []

    for path in paths:
        if not path.exists():
            continue
        shown = _display(path, repo_root)

        if _forbidden_env_file(path):
            findings.append(f"{shown}:1: [tracked-env-file] environment file must not be tracked")

        suffix = path.suffix.lower()
        if suffix in FORBIDDEN_SUFFIXES:
            findings.append(
                f"{shown}:1: [forbidden-binary-or-save] '{suffix}' files must not be committed"
            )

        try:
            size = path.stat().st_size
        except OSError as exc:
            findings.append(f"{shown}:1: [stat-error] {exc}")
            continue

        if size >= MAX_FILE_BYTES:
            findings.append(
                f"{shown}:1: [oversized-file] {size} bytes exceeds {MAX_FILE_BYTES}-byte limit (D15)"
            )
            continue

        try:
            data = path.read_bytes()
        except OSError as exc:
            findings.append(f"{shown}:1: [read-error] {exc}")
            continue

        if b"\0" in data:
            continue

        text = data.decode("utf-8", errors="replace")
        check_local_paths = suffix in RUNTIME_SUFFIXES
        for lineno, line in enumerate(text.splitlines(), start=1):
            for rule, pattern in SECRET_PATTERNS:
                match = pattern.search(line)
                if match:
                    findings.append(
                        f"{shown}:{lineno}: [{rule}] matched {_mask(match.group(0))}"
                    )
            if check_local_paths:
                pm = LOCAL_USER_PATH_RE.search(line)
                if pm:
                    findings.append(
                        f"{shown}:{lineno}: [machine-local-path] hardcoded user path '{pm.group(0)}' in runtime file"
                    )

    return findings


def main(argv: list[str] | None = None) -> int:
    args = sys.argv[1:] if argv is None else argv
    paths = [Path(a).resolve() for a in args] if args else _tracked_files()
    findings = scan(paths)
    for finding in findings:
        print(finding)
    if findings:
        print(f"check_forbidden: {len(findings)} finding(s)", file=sys.stderr)
        return 1
    print(f"check_forbidden: clean ({len(paths)} file(s) scanned)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
