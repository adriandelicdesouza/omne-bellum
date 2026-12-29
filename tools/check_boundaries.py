"""Enforce subsystem dependency direction across ``scripts/<layer>/`` (D21).

Layers from lowest to highest:
- ``core``   -> may only depend on ``core``
- ``ai``     -> may depend on ``core``, ``ai``
- ``hq``     -> may depend on ``core``, ``ai``, ``hq``
- ``world``  -> may depend on ``core``, ``ai``, ``world``
- ``player`` -> may depend on ``core``, ``ai``, ``hq``, ``world``, ``player``
- ``ui``     -> may depend on all script layers

Checks both ``res://scripts/<layer>/`` path references and ``class_name``
identifiers declared in other layers. Stdlib only.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent

ALLOWED_DEPS: dict[str, set[str]] = {
    "core": {"core"},
    "ai": {"core", "ai"},
    "hq": {"core", "ai", "hq"},
    "world": {"core", "ai", "world"},
    "player": {"core", "ai", "hq", "world", "player"},
    "ui": {"core", "ai", "hq", "world", "player", "ui"},
}

CLASS_NAME_RE = re.compile(r"^\s*class_name\s+([A-Za-z_][A-Za-z0-9_]*)\b")
RES_SCRIPT_RE = re.compile(r"res://scripts/([a-z0-9_]+)/")
STRING_RE = re.compile(r'"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'')


def _strip_comment_and_strings(line: str, keep_strings: bool = False) -> str:
    # Strip # comments outside quotes; for identifier checks also blank string literals.
    no_strings = STRING_RE.sub('""', line)
    if "#" in no_strings:
        # Find first # outside string literals
        in_quote: str | None = None
        escaped = False
        for idx, ch in enumerate(line):
            if escaped:
                escaped = False
                continue
            if ch == "\\":
                escaped = True
                continue
            if in_quote:
                if ch == in_quote:
                    in_quote = None
            else:
                if ch in ('"', "'"):
                    in_quote = ch
                elif ch == "#":
                    line = line[:idx]
                    break
    return line if keep_strings else STRING_RE.sub('""', line)


def check_scripts_dir(scripts_dir: Path) -> list[str]:
    findings: list[str] = []
    if not scripts_dir.is_dir():
        return [f"{scripts_dir}: [missing-scripts-dir] directory not found"]

    gd_files: list[tuple[str, Path]] = []
    class_to_layer: dict[str, str] = {}

    for child in sorted(scripts_dir.iterdir()):
        if not child.is_dir():
            continue
        layer = child.name
        if layer not in ALLOWED_DEPS:
            findings.append(
                f"scripts/{layer}:1: [unknown-layer] add '{layer}' to ALLOWED_DEPS in tools/check_boundaries.py (D21)"
            )
            continue
        for gd in sorted(child.rglob("*.gd")):
            gd_files.append((layer, gd))
            for raw_line in gd.read_text(encoding="utf-8").splitlines():
                m = CLASS_NAME_RE.match(raw_line)
                if m:
                    class_to_layer[m.group(1)] = layer
                    break

    for layer, gd in gd_files:
        allowed = ALLOWED_DEPS[layer]
        rel = gd.relative_to(scripts_dir.parent).as_posix()
        forbidden_classes = {
            cls: target_layer
            for cls, target_layer in class_to_layer.items()
            if target_layer not in allowed
        }
        cls_patterns = {
            cls: (target_layer, re.compile(rf"\b{re.escape(cls)}\b"))
            for cls, target_layer in forbidden_classes.items()
        }

        for lineno, raw_line in enumerate(gd.read_text(encoding="utf-8").splitlines(), start=1):
            with_strings = _strip_comment_and_strings(raw_line, keep_strings=True)
            for pm in RES_SCRIPT_RE.finditer(with_strings):
                target_layer = pm.group(1)
                if target_layer not in allowed:
                    findings.append(
                        f"{rel}:{lineno}: [boundary-path] layer '{layer}' must not reference 'res://scripts/{target_layer}/' (D21)"
                    )

            code_only = _strip_comment_and_strings(raw_line, keep_strings=False)
            for cls, (target_layer, pat) in cls_patterns.items():
                if pat.search(code_only):
                    findings.append(
                        f"{rel}:{lineno}: [boundary-class] layer '{layer}' must not depend on '{cls}' from layer '{target_layer}' (D21)"
                    )

    return findings


def main(argv: list[str] | None = None) -> int:
    args = sys.argv[1:] if argv is None else argv
    scripts_dir = Path(args[0]).resolve() if args else (REPO_ROOT / "scripts")
    findings = check_scripts_dir(scripts_dir)
    for f in findings:
        print(f)
    if findings:
        print(f"check_boundaries: {len(findings)} violation(s)", file=sys.stderr)
        return 1
    print("check_boundaries: clean")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
