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

ERA_ID_RE = re.compile(r"^[a-z0-9_]+$")
DISPERSION_VALUES = {"low", "medium", "high"}
PROJECT_VERSION_RE = re.compile(r'^\s*config/version\s*=\s*"([^"]+)"\s*$')


def _is_num(val: Any) -> bool:
    return isinstance(val, (int, float)) and not isinstance(val, bool)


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

    errs: list[str] = []

    era_id = data.get("era_id")
    if not isinstance(era_id, str) or not ERA_ID_RE.match(era_id):
        errs.append(f"{shown}: [schema] 'era_id' must match ^[a-z0-9_]+$")

    for str_key in ("display_name", "hq_scene"):
        val = data.get(str_key)
        if not isinstance(val, str) or not val.strip():
            errs.append(f"{shown}: [schema] '{str_key}' must be a non-empty string")

    comms = data.get("comms")
    if not isinstance(comms, dict):
        errs.append(f"{shown}: [schema] 'comms' must be an object")
    else:
        lat = comms.get("base_latency_sec")
        if not _is_num(lat) or lat < 0:
            errs.append(f"{shown}: [schema] 'comms.base_latency_sec' must be a number >= 0")
        for bkey in (
            "supports_field_phone",
            "supports_runners",
            "supports_live_drone_feed",
            "supports_bft_pings",
        ):
            if not isinstance(comms.get(bkey), bool):
                errs.append(f"{shown}: [schema] 'comms.{bkey}' must be a boolean")
        jam = comms.get("jamming_susceptibility")
        if not _is_num(jam) or not (0.0 <= float(jam) <= 1.0):
            errs.append(f"{shown}: [schema] 'comms.jamming_susceptibility' must be in [0.0, 1.0]")

    logi = data.get("logistics")
    if not isinstance(logi, dict):
        errs.append(f"{shown}: [schema] 'logistics' must be an object")
    else:
        pt = logi.get("primary_transport")
        if not isinstance(pt, list) or not pt or not all(isinstance(x, str) and x for x in pt):
            errs.append(f"{shown}: [schema] 'logistics.primary_transport' must be a non-empty string list")
        if not isinstance(logi.get("interdiction_threat"), str) or not logi["interdiction_threat"]:
            errs.append(f"{shown}: [schema] 'logistics.interdiction_threat' must be a non-empty string")
        if logi.get("recommended_cache_dispersion") not in DISPERSION_VALUES:
            errs.append(
                f"{shown}: [schema] 'logistics.recommended_cache_dispersion' must be one of {sorted(DISPERSION_VALUES)}"
            )

    trench = data.get("trench_modifiers")
    if not isinstance(trench, dict):
        errs.append(f"{shown}: [schema] 'trench_modifiers' must be an object")
    else:
        for bkey in ("allows_timber_bunkers", "allows_overhead_netting"):
            if not isinstance(trench.get(bkey), bool):
                errs.append(f"{shown}: [schema] 'trench_modifiers.{bkey}' must be a boolean")
        therm = trench.get("thermal_signature_weight")
        if not _is_num(therm) or not (0.0 <= float(therm) <= 1.0):
            errs.append(f"{shown}: [schema] 'trench_modifiers.thermal_signature_weight' must be in [0.0, 1.0]")

    doc = data.get("doctrine_weights")
    if not isinstance(doc, dict):
        errs.append(f"{shown}: [schema] 'doctrine_weights' must be an object")
    else:
        for rkey in ("fireteam_dispersion", "massed_assault_preference"):
            rv = doc.get(rkey)
            if not _is_num(rv) or not (0.0 <= float(rv) <= 1.0):
                errs.append(f"{shown}: [schema] 'doctrine_weights.{rkey}' must be in [0.0, 1.0]")
        brack = doc.get("artillery_bracketing_speed")
        if not _is_num(brack) or float(brack) <= 0.0:
            errs.append(f"{shown}: [schema] 'doctrine_weights.artillery_bracketing_speed' must be > 0")

    for lkey in ("weapon_pool", "environment_tags"):
        lv = data.get(lkey)
        if not isinstance(lv, list) or not lv or not all(isinstance(x, str) and x for x in lv):
            errs.append(f"{shown}: [schema] '{lkey}' must be a non-empty string list")

    return errs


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

    json_files = sorted(schemas_dir.glob("*.json"))
    if not json_files:
        errs.append("schemas:1: [empty] expected at least one era pack JSON file")
    for jf in json_files:
        errs.extend(validate_era_pack(jf, repo_root))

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
