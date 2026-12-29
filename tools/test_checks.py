"""Unit tests for repository CI guardrails (forbidden files, boundaries, schemas)."""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

from check_boundaries import check_scripts_dir
from check_forbidden import scan
from check_schemas import check_repo, unmarked_numbers, validate_era_pack


class CheckForbiddenTests(unittest.TestCase):
    def test_clean_gd_passes(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            gd = root / "sample.gd"
            gd.write_text("extends Node\nvar speed := 343.0\n", encoding="utf-8")
            self.assertEqual(scan([gd], root), [])

    def test_detects_env_secret_and_local_path(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            env_file = root / ".env"
            env_file.write_text("MODE=dev\n", encoding="utf-8")
            env_example = root / ".env.example"
            env_example.write_text("MODE=placeholder\n", encoding="utf-8")
            save_db = root / "campaign.sqlite"
            save_db.write_bytes(b"sqlite")
            leaked = root / "bad.gd"
            # Build token dynamically so check_forbidden does not flag this test file itself.
            fake_tok = "ghp_" + ("A1b2C3d4E5" * 3)
            fake_path = "C:" + "\\Users\\someone\\secret.tres"
            leaked.write_text(
                f'var tok := "{fake_tok}"\nvar p := "{fake_path}"\n',
                encoding="utf-8",
            )

            findings = scan([env_file, env_example, save_db, leaked], root)
            joined = "\n".join(findings)
            self.assertIn("[tracked-env-file]", joined)
            self.assertNotIn(".env.example", joined)
            self.assertIn("[forbidden-binary-or-save]", joined)
            self.assertIn("[github-token]", joined)
            self.assertNotIn(fake_tok, joined)  # masked
            self.assertIn("[machine-local-path]", joined)


class CheckBoundariesTests(unittest.TestCase):
    def test_real_repo_scripts_pass(self) -> None:
        repo_scripts = Path(__file__).resolve().parent.parent / "scripts"
        self.assertEqual(check_scripts_dir(repo_scripts), [])

    def test_core_referencing_ui_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            scripts = Path(tmp) / "scripts"
            (scripts / "core").mkdir(parents=True)
            (scripts / "ui").mkdir(parents=True)
            (scripts / "ui" / "hud.gd").write_text(
                "class_name SampleHud\nextends CanvasLayer\n", encoding="utf-8"
            )
            (scripts / "core" / "bad_core.gd").write_text(
                'extends Node\nvar h: SampleHud\nvar p := "res://scripts/ui/hud.gd"\n',
                encoding="utf-8",
            )
            findings = check_scripts_dir(scripts)
            self.assertEqual(len(findings), 2)
            self.assertTrue(any("[boundary-path]" in f for f in findings))
            self.assertTrue(any("[boundary-class]" in f for f in findings))


class CheckSchemasTests(unittest.TestCase):
    def test_real_repo_schemas_pass(self) -> None:
        repo_root = Path(__file__).resolve().parent.parent
        self.assertEqual(check_repo(repo_root), [])

    def test_invalid_era_pack_and_missing_release_notes_fail(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "schemas").mkdir()
            bad_pack = root / "schemas" / "bad.json"
            bad_pack.write_text(
                json.dumps({"era_id": "BAD-ID", "display_name": ""}),
                encoding="utf-8",
            )
            self.assertTrue(len(validate_era_pack(bad_pack, root)) >= 4)

            (root / "project.godot").write_text(
                '[application]\nconfig/name="Omne Bellum"\nconfig/version="0.2.0"\n[autoload]\n',
                encoding="utf-8",
            )
            errs = check_repo(root)
            self.assertTrue(any("[release-notes]" in e for e in errs))

    def test_weapons_block_is_optional_but_checked(self) -> None:
        repo_root = Path(__file__).resolve().parent.parent
        good = json.loads((repo_root / "schemas" / "era_pack_ww2.example.json").read_text(encoding="utf-8"))
        cases = {
            "absent": (None, 0),
            "partial": ({"bolt_rifle": {"damage": 80}}, 0),
            "empty": ({}, 1),
            "not_in_pool": ({"laser": {"damage": 80}}, 1),
            "unknown_field": ({"bolt_rifle": {"colour": 1}}, 1),
            "zero": ({"bolt_rifle": {"cycle_sec": 0}}, 1),
            "text_number": ({"bolt_rifle": {"cycle_sec": "1"}}, 1),
            "blank_name": ({"bolt_rifle": {"display_name": " "}}, 1),
        }
        with tempfile.TemporaryDirectory() as tmp:
            for name, (weapons, expected) in cases.items():
                pack = dict(good)
                pack.pop("weapons", None)
                if weapons is not None:
                    pack["weapons"] = weapons
                path = Path(tmp) / f"{name}.json"
                path.write_text(json.dumps(pack), encoding="utf-8")
                with self.subTest(name):
                    self.assertEqual(len(validate_era_pack(path, Path(tmp))), expected)

    def test_every_number_is_marked_as_an_estimate(self) -> None:
        marks = {"weapons.*.damage": "Tuning", "armor": "Tuning"}
        pack = {"year": 1944, "weapons": {"a": {"damage": 80}, "b": {"damage": 90}}, "armor": {"rounds": 4}, "assumptions": marks}
        self.assertEqual(unmarked_numbers(pack), [])
        pack["weapons"]["b"]["reload_sec"] = 3
        self.assertEqual(unmarked_numbers(pack), ["'weapons.b.reload_sec' has no entry in 'assumptions'"])
        del pack["weapons"]["b"]["reload_sec"], pack["armor"]
        self.assertEqual(unmarked_numbers(pack), ["'assumptions' names 'armor', which has no number"])

    def test_windows_draws_with_direct3d_12(self) -> None:
        # Vulkan left a black screen in 5 of 7 starts on a Snapdragon X (Adreno X1-85, driver 31.0.148.0)
        repo_root = Path(__file__).resolve().parent.parent
        lines = (repo_root / "project.godot").read_text(encoding="utf-8").splitlines()
        self.assertIn('rendering_device/driver.windows="d3d12"', lines)


if __name__ == "__main__":
    unittest.main()
