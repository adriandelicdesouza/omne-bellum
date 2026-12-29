"""Unit tests for repository CI guardrails (forbidden files, boundaries, schemas)."""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

from check_boundaries import check_scripts_dir
from check_forbidden import scan
from check_schemas import check_repo, validate_era_pack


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


if __name__ == "__main__":
    unittest.main()
