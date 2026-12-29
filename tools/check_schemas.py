"""Validate ``schemas/*.json`` era packs (D8) and ``project.godot`` release parity (D22).

Stdlib only. Exits 0 when valid, 1 on any schema or release-note violation.
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parent.parent

SCHEMA_NAME = "era_pack.schema.json"
PROJECT_VERSION_RE = re.compile(r'^\s*config/version\s*=\s*"([^"]+)"\s*$')


def _is_num(val: Any) -> bool:
    return isinstance(val, (int, float)) and not isinstance(val, bool)


def _check(val: Any, rule: dict[str, Any], where: str) -> list[str]:
    """The part of JSON Schema that era_pack.schema.json uses. scripts/core/pack_check.gd is its twin."""
    kind = rule.get("type")
    if kind == "object":
        if not isinstance(val, dict):
            return [f"'{where}' must be an object"]
        errs = [f"'{where + '.' if where else ''}{k}' is missing" for k in rule.get("required", []) if k not in val]
        if len(val) < rule.get("minProperties", 0):
            errs.append(f"'{where}' must not be empty")
        known = rule.get("properties", {})
        extra = rule.get("additionalProperties", True)
        for key, item in val.items():
            here = f"{where}.{key}" if where else key
            if key in known:
                errs.extend(_check(item, known[key], here))
            elif isinstance(extra, dict):
                errs.extend(_check(item, extra, here))
            elif extra is False:
                errs.append(f"'{here}' is not a known field")
        return errs
    if kind == "array":
        if not isinstance(val, list):
            return [f"'{where}' must be a list"]
        errs = []
        if len(val) < rule.get("minItems", 0) or len(val) > rule.get("maxItems", len(val)):
            errs.append(f"'{where}' has the wrong number of entries")
        for i, item in enumerate(val):
            errs.extend(_check(item, rule.get("items", {}), f"{where}[{i}]"))
        return errs
    if kind == "string":
        if not isinstance(val, str) or len(val.strip()) < rule.get("minLength", 0):
            return [f"'{where}' must be a non-empty string"]
        if "enum" in rule and val not in rule["enum"]:
            return [f"'{where}' must be one of {', '.join(rule['enum'])}"]
        if "pattern" in rule and not re.search(rule["pattern"], val):
            return [f"'{where}' must match {rule['pattern']}"]
    elif kind == "boolean":
        if not isinstance(val, bool):
            return [f"'{where}' must be true or false"]
    elif kind == "number":
        if not _is_num(val):
            return [f"'{where}' must be a number"]
        if val < rule.get("minimum", val) or val > rule.get("maximum", val):
            return [f"'{where}' is out of range"]
        if "exclusiveMinimum" in rule and val <= rule["exclusiveMinimum"]:
            return [f"'{where}' must be above {rule['exclusiveMinimum']}"]
    return []


def _check_weapon_names(data: dict[str, Any]) -> list[str]:
    """What a schema can't say: every weapon that is described or carried is in the pool."""
    pool = data.get("weapon_pool")
    pool = pool if isinstance(pool, list) else []
    errs: list[str] = []
    weapons = data.get("weapons", {})
    if isinstance(weapons, dict):
        errs += [f"'weapons.{w}' is not listed in 'weapon_pool'" for w in weapons if w not in pool]
    loadout = data.get("loadout", {})
    if isinstance(loadout, dict):
        for side, kit in loadout.items():
            if isinstance(kit, dict):
                errs += [f"'loadout.{side}.{k}' is not listed in 'weapon_pool'" for k, w in kit.items() if w not in pool]
    return errs


def _number_paths(val: Any, path: tuple[str, ...] = ()) -> set[tuple[str, ...]]:
    if isinstance(val, dict):
        return {p for key, item in val.items() for p in _number_paths(item, (*path, key))}
    if isinstance(val, list):
        return {p for item in val for p in _number_paths(item, path)}
    return {path} if _is_num(val) else set()


def unmarked_numbers(data: dict[str, Any]) -> list[str]:
    """D8: a shipped pack says of every number that it is an estimate, until a source for it is cited.

    When a number gets a source, name the source in its entry instead."""
    numbers = _number_paths(data) - {("year",)}
    marks = data.get("assumptions", {})
    marks = [tuple(key.split(".")) for key in marks] if isinstance(marks, dict) else []

    def covers(mark: tuple[str, ...], path: tuple[str, ...]) -> bool:
        return len(mark) <= len(path) and all(m in ("*", p) for m, p in zip(mark, path))

    errs = [f"'{'.'.join(p)}' has no entry in 'assumptions'" for p in sorted(numbers) if not any(covers(m, p) for m in marks)]
    errs += [f"'assumptions' names '{'.'.join(m)}', which has no number" for m in marks if not any(covers(m, p) for p in numbers)]
    return errs


def validate_era_pack(path: Path, repo_root: Path = REPO_ROOT) -> list[str]:
    try:
        shown = path.resolve().relative_to(repo_root.resolve()).as_posix()
    except ValueError:
        shown = path.as_posix()

    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except Exception as exc:
        return [f"{shown}:1: [invalid-json] {exc}"]

    if not isinstance(data, dict):
        return [f"{shown}:1: [schema] root must be a JSON object"]

    schema = json.loads((REPO_ROOT / "schemas" / SCHEMA_NAME).read_text(encoding="utf-8"))
    return [f"{shown}: [schema] {e}" for e in _check(data, schema, "") + _check_weapon_names(data)]


def validate_project_release_notes(repo_root: Path = REPO_ROOT) -> list[str]:
    proj = repo_root / "project.godot"
    if not proj.is_file():
        return ["project.godot:1: [missing] project.godot not found"]

    text = proj.read_text(encoding="utf-8")
    errs: list[str] = []
    if "[application]" not in text:
        errs.append("project.godot:1: [project] missing [application] section")
    if "[autoload]" not in text:
        errs.append("project.godot:1: [project] missing [autoload] section")

    for lineno, line in enumerate(text.splitlines(), start=1):
        m = PROJECT_VERSION_RE.match(line)
        if m:
            ver = m.group(1).strip()
            if ver and not ver.endswith("-dev") and ver != "0.0.0":
                notes = repo_root / "docs" / "releases" / f"v{ver}.md"
                if not notes.is_file() or not notes.read_text(encoding="utf-8").strip():
                    errs.append(
                        f"project.godot:{lineno}: [release-notes] version '{ver}' requires non-empty docs/releases/v{ver}.md (D22)"
                    )
    return errs


def check_repo(repo_root: Path = REPO_ROOT) -> list[str]:
    errs: list[str] = []
    schemas_dir = repo_root / "schemas"
    if not schemas_dir.is_dir():
        return ["schemas:1: [missing] schemas/ directory not found"]

    json_files = sorted(p for p in schemas_dir.glob("*.json") if not p.name.endswith(".schema.json"))
    if not json_files:
        errs.append("schemas:1: [empty] expected at least one era pack JSON file")
    for jf in json_files:
        found = validate_era_pack(jf, repo_root)
        errs.extend(found)
        if not found:
            shown = jf.relative_to(repo_root).as_posix()
            errs.extend(f"{shown}: [assumption] {e}" for e in unmarked_numbers(json.loads(jf.read_text(encoding="utf-8"))))

    errs.extend(validate_project_release_notes(repo_root))
    return errs


def main(argv: list[str] | None = None) -> int:
    args = sys.argv[1:] if argv is None else argv
    root = Path(args[0]).resolve() if args else REPO_ROOT
    findings = check_repo(root)
    for f in findings:
        print(f)
    if findings:
        print(f"check_schemas: {len(findings)} issue(s)", file=sys.stderr)
        return 1
    print("check_schemas: clean")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
