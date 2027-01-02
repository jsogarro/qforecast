"""Tests for F2/D8 fixture lockfile, tooling, and CI workflows."""
from __future__ import annotations

import base64
import hashlib
import io
import json
import math
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import types
import unittest
import zipfile
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from unittest import mock

import yaml

REPO_ROOT = Path(__file__).resolve().parents[2]
REF_DIR = Path(__file__).resolve().parent
LOCK_FILE = REF_DIR / "requirements.lock"
SETUP_SCRIPT = REPO_ROOT / "scripts" / "setup_fixture_env.sh"
CHECK_SCRIPT = REF_DIR / "check_fixtures.py"
CI_WORKFLOW = REPO_ROOT / ".github" / "workflows" / "ci.yml"
SLOW_WORKFLOW = REPO_ROOT / ".github" / "workflows" / "fixtures-slow.yml"

_HASH_RE = re.compile(r"^--hash=sha256:[0-9a-f]{64}$")
_PIN_RE = re.compile(r"^([A-Za-z0-9_.-]+)==([^\s\\]+)$")
_SHA_USES_RE = re.compile(r"^[^@]+@[0-9a-f]{40}$")


def _build_dummy_wheel(
    wheelhouse: Path,
    dist_name: str,
    version: str,
    init_source: str,
) -> tuple[Path, str]:
    """Build a minimal pure-Python wheel in wheelhouse and return (path, sha256)."""
    pkg = dist_name.replace("-", "_")
    dist_info = f"{pkg}-{version}.dist-info"
    wheel_path = wheelhouse / f"{pkg}-{version}-py3-none-any.whl"
    files = {
        f"{pkg}/__init__.py": init_source.encode("utf-8"),
        f"{dist_info}/METADATA": (
            f"Metadata-Version: 2.1\nName: {dist_name}\nVersion: {version}\n"
        ).encode(),
        f"{dist_info}/WHEEL": (
            b"Wheel-Version: 1.0\nGenerator: test\nRoot-Is-Purelib: true\nTag: py3-none-any\n"
        ),
    }
    record_lines: list[str] = []
    with zipfile.ZipFile(wheel_path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for rel, data in files.items():
            zf.writestr(rel, data)
            digest = base64.urlsafe_b64encode(hashlib.sha256(data).digest()).rstrip(b"=").decode("ascii")
            record_lines.append(f"{rel},sha256={digest},{len(data)}")
        record_path = f"{dist_info}/RECORD"
        record_lines.append(f"{record_path},,")
        zf.writestr(record_path, ("\n".join(record_lines) + "\n").encode("utf-8"))
    return wheel_path, hashlib.sha256(wheel_path.read_bytes()).hexdigest()


def _offline_pip_env(wheelhouse: Path, extra: dict[str, str] | None = None) -> dict[str, str]:
    env = {k: v for k, v in os.environ.items() if k != "PYTHONOPTIMIZE"}
    env.update(
        {
            "PIP_NO_INDEX": "1",
            "PIP_FIND_LINKS": str(wheelhouse),
            "PIP_DISABLE_PIP_VERSION_CHECK": "1",
            "PIP_NO_CACHE_DIR": "1",
        }
    )
    if extra:
        env.update(extra)
    return env


def _load_check_fixtures():
    if str(REF_DIR) not in sys.path:
        sys.path.insert(0, str(REF_DIR))
    import check_fixtures

    return check_fixtures


def _parse_lock_entries(text: str) -> dict[str, tuple[str, list[str]]]:
    entries: dict[str, tuple[str, list[str]]] = {}
    logical_lines: list[str] = []
    buf = ""
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if line.endswith("\\"):
            buf += f"{line[:-1].strip()} "
            continue
        logical_lines.append((buf + line).strip())
        buf = ""
    if buf:
        logical_lines.append(buf.strip())

    for entry in logical_lines:
        parts = entry.split()
        match = _PIN_RE.match(parts[0])
        if not match:
            raise AssertionError(f"Unpinned requirement line: {entry!r}")
        name = match.group(1).lower().replace("_", "-")
        version = match.group(2)
        if name in entries:
            raise AssertionError(f"Duplicate package in lockfile: {name}")
        hashes = parts[1:]
        entries[name] = (version, hashes)
    return entries


def _all_steps_text(job: dict[str, object]) -> str:
    steps = job.get("steps") or []
    return "\n".join(str(step.get("run", "")) for step in steps if isinstance(step, dict))


def _assert_workflow_security(workflow: dict[str, object], name: str) -> None:
    if workflow.get("permissions") != {"contents": "read"}:
        raise AssertionError(f"{name} must set permissions: contents: read")
    jobs = workflow.get("jobs") or {}
    if not isinstance(jobs, dict) or not jobs:
        raise AssertionError(f"{name} has no jobs")
    for job_name, job in jobs.items():
        if not isinstance(job, dict):
            continue
        for step in job.get("steps") or []:
            if not isinstance(step, dict) or "uses" not in step:
                continue
            uses = str(step["uses"])
            if not _SHA_USES_RE.match(uses):
                raise AssertionError(f"{name}:{job_name} action not SHA-pinned: {uses}")
            if uses.startswith("actions/checkout@"):
                with_cfg = step.get("with") or {}
                if not isinstance(with_cfg, dict) or with_cfg.get("persist-credentials") is not False:
                    raise AssertionError(f"{name}:{job_name} checkout must set persist-credentials: false")


class FixtureToolingTests(unittest.TestCase):
    def test_requirements_lock_hashed_and_pinned(self) -> None:
        entries = _parse_lock_entries(LOCK_FILE.read_text(encoding="utf-8"))
        self.assertGreaterEqual(len(entries), 50)
        for pkg, (_ver, hashes) in entries.items():
            self.assertTrue(hashes, f"{pkg} missing --hash entries in requirements.lock")
            for h in hashes:
                self.assertRegex(h, _HASH_RE, f"invalid hash for {pkg}: {h}")
        expected_pins = {
            "statsmodels": "0.14.6",
            "pmdarima": "2.1.1",
            "statsforecast": "2.1.1",
            "prophet": "1.6.0",
            "hierarchicalforecast": "1.5.3",
            "mlforecast": "1.1.0",
            "utilsforecast": "0.2.17",
        }
        for pkg, ver in expected_pins.items():
            self.assertIn(pkg, entries)
            self.assertEqual(entries[pkg][0], ver)

    def test_setup_fixture_env_avoids_clear_and_preserves_existing_paths(self) -> None:
        self.assertTrue(SETUP_SCRIPT.is_file(), f"missing {SETUP_SCRIPT}")
        self.assertNotIn("--clear", SETUP_SCRIPT.read_text(encoding="utf-8"))

        with tempfile.TemporaryDirectory(prefix="qfc-env-") as tmp:
            root = Path(tmp)
            wheelhouse = root / "wheels"
            wheelhouse.mkdir()
            _, sm_sha = _build_dummy_wheel(
                wheelhouse, "statsmodels", "0.14.6", '__version__ = "0.14.6"\n'
            )
            lock = root / "valid.lock"
            lock.write_text(f"statsmodels==0.14.6 --hash=sha256:{sm_sha}\n", encoding="utf-8")
            env = _offline_pip_env(wheelhouse)

            def run_setup(dest: str) -> subprocess.CompletedProcess[str]:
                return subprocess.run(
                    ["sh", str(SETUP_SCRIPT), "--lock", str(lock), "--python", sys.executable, dest],
                    env=env,
                    capture_output=True,
                    text=True,
                    check=False,
                )

            nonempty = root / "nonempty"
            nonempty.mkdir()
            sentinel = nonempty / "keep.txt"
            sentinel.write_text("preserve-me\n", encoding="utf-8")
            for target in (str(nonempty), f"{nonempty}/"):
                res = run_setup(target)
                self.assertNotEqual(res.returncode, 0, f"expected refusal for {target}")
                self.assertTrue(sentinel.is_file())
                self.assertEqual(sentinel.read_text(encoding="utf-8"), "preserve-me\n")

            empty_dir = root / "empty"
            empty_dir.mkdir()
            res = run_setup(str(empty_dir))
            self.assertNotEqual(res.returncode, 0, "expected refusal for existing empty dir")
            self.assertTrue(empty_dir.is_dir())

            reg_file = root / "existing-file"
            reg_file.write_text("file-sentinel\n", encoding="utf-8")
            res = run_setup(str(reg_file))
            self.assertNotEqual(res.returncode, 0, "expected refusal for existing file")
            self.assertEqual(reg_file.read_text(encoding="utf-8"), "file-sentinel\n")

            live_link = root / "link-to-dir"
            live_link.symlink_to(nonempty)
            for target in (str(live_link), f"{live_link}/"):
                res = run_setup(target)
                self.assertNotEqual(res.returncode, 0, f"expected refusal for symlink {target}")
                self.assertTrue(live_link.is_symlink())
                self.assertEqual(live_link.readlink(), nonempty)
                self.assertEqual(sentinel.read_text(encoding="utf-8"), "preserve-me\n")

            dangling_target = root / "does-not-exist"
            dangling_link = root / "dangling-link"
            dangling_link.symlink_to(dangling_target)
            res = run_setup(str(dangling_link))
            self.assertNotEqual(res.returncode, 0, "expected refusal for dangling symlink")
            self.assertTrue(dangling_link.is_symlink())
            self.assertEqual(dangling_link.readlink(), dangling_target)
            self.assertFalse(dangling_target.exists())

    def test_setup_fixture_env_hermetic_offline_install_and_hash_errors(self) -> None:
        self.assertTrue(SETUP_SCRIPT.is_file(), f"missing {SETUP_SCRIPT}")
        with tempfile.TemporaryDirectory(prefix="qfc-env-") as tmp:
            root = Path(tmp)
            wheelhouse = root / "wheels"
            wheelhouse.mkdir()
            _, probe_sha = _build_dummy_wheel(
                wheelhouse, "fixture-probe", "1.0.0", "VALUE = 1\n"
            )
            _, sm_sha = _build_dummy_wheel(
                wheelhouse, "statsmodels", "0.14.6", '__version__ = "0.14.6"\n'
            )
            env = _offline_pip_env(wheelhouse)

            good_lock = root / "good.lock"
            good_lock.write_text(f"statsmodels==0.14.6 --hash=sha256:{sm_sha}\n", encoding="utf-8")
            fresh_venv = root / "fresh-venv"
            ok = subprocess.run(
                ["sh", str(SETUP_SCRIPT), "--lock", str(good_lock), "--python", sys.executable, str(fresh_venv)],
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(ok.returncode, 0, ok.stdout + ok.stderr)
            ver = subprocess.run(
                [str(fresh_venv / "bin" / "python"), "-c", "import statsmodels; print(statsmodels.__version__)"],
                capture_output=True,
                text=True,
                check=True,
            )
            self.assertEqual(ver.stdout.strip(), "0.14.6")

            bad_digest = "0" * 64
            bad_lock = root / "corrupt.lock"
            bad_lock.write_text(f"fixture-probe==1.0.0 --hash=sha256:{bad_digest}\n", encoding="utf-8")
            bad_res = subprocess.run(
                ["sh", str(SETUP_SCRIPT), "--lock", str(bad_lock), "--python", sys.executable, str(root / "bad-venv")],
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertNotEqual(bad_res.returncode, 0, "corrupt hash install unexpectedly succeeded")
            bad_out = (bad_res.stdout + bad_res.stderr).lower()
            self.assertIn("do not match the hashes from the requirements file", bad_out)
            self.assertIn(f"expected sha256 {bad_digest}", bad_out)
            self.assertRegex(bad_out, rf"got\s+{probe_sha}")

            missing_lock = root / "missing.lock"
            missing_lock.write_text("fixture-probe==1.0.0\n", encoding="utf-8")
            miss_res = subprocess.run(
                [
                    "sh",
                    str(SETUP_SCRIPT),
                    "--lock",
                    str(missing_lock),
                    "--python",
                    sys.executable,
                    str(root / "missing-venv"),
                ],
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertNotEqual(miss_res.returncode, 0, "unhashed lockfile unexpectedly succeeded")
            miss_out = (miss_res.stdout + miss_res.stderr).lower()
            self.assertIn("hashes are required in --require-hashes mode", miss_out)
            self.assertIn("fixture-probe==1.0.0", miss_out)

    def test_setup_fixture_env_rejects_wrong_versions_under_pythonoptimize(self) -> None:
        self.assertTrue(SETUP_SCRIPT.is_file(), f"missing {SETUP_SCRIPT}")
        with tempfile.TemporaryDirectory(prefix="qfc-env-") as tmp:
            root = Path(tmp)
            wheelhouse = root / "wheels"
            wheelhouse.mkdir()
            _, wrong_sm_sha = _build_dummy_wheel(
                wheelhouse, "statsmodels", "0.14.5", '__version__ = "0.14.5"\n'
            )
            wrong_sm_lock = root / "wrong-sm.lock"
            wrong_sm_lock.write_text(
                f"statsmodels==0.14.5 --hash=sha256:{wrong_sm_sha}\n", encoding="utf-8"
            )

            fake_py = root / "fake-python"
            fake_py.write_text(
                f"#!{sys.executable}\n"
                "import sys\n"
                "sys.version_info = (3, 11, 0, 'final', 0)\n"
                "sys.version = '3.11.0 (fake)'\n"
                "if len(sys.argv) >= 3 and sys.argv[1] == '-c':\n"
                "    exec(compile(sys.argv[2], '<cmd>', 'exec'), {'__name__': '__main__'})\n",
                encoding="utf-8",
            )
            fake_py.chmod(fake_py.stat().st_mode | stat.S_IXUSR)

            for opt_level in ("1", "2"):
                env = _offline_pip_env(wheelhouse, {"PYTHONOPTIMIZE": opt_level})
                bad_py_venv = root / f"bad-py-{opt_level}"
                py_res = subprocess.run(
                    [
                        "sh",
                        str(SETUP_SCRIPT),
                        "--lock",
                        str(wrong_sm_lock),
                        "--python",
                        str(fake_py),
                        str(bad_py_venv),
                    ],
                    env=env,
                    capture_output=True,
                    text=True,
                    check=False,
                )
                self.assertNotEqual(
                    py_res.returncode, 0, f"wrong Python passed under PYTHONOPTIMIZE={opt_level}"
                )
                self.assertIn("expected Python 3.12", py_res.stdout + py_res.stderr)
                self.assertFalse(bad_py_venv.exists())

                sm_venv = root / f"bad-sm-{opt_level}"
                sm_res = subprocess.run(
                    [
                        "sh",
                        str(SETUP_SCRIPT),
                        "--lock",
                        str(wrong_sm_lock),
                        "--python",
                        sys.executable,
                        str(sm_venv),
                    ],
                    env=env,
                    capture_output=True,
                    text=True,
                    check=False,
                )
                self.assertNotEqual(
                    sm_res.returncode, 0, f"wrong statsmodels passed under PYTHONOPTIMIZE={opt_level}"
                )
                self.assertIn("expected statsmodels 0.14.6, got 0.14.5", sm_res.stdout + sm_res.stderr)

    def test_fixture_inventory_disjoint_and_complete(self) -> None:
        check_fixtures = _load_check_fixtures()

        fast_files = {name for spec in check_fixtures.FAST_SPECS for name in spec.outputs}
        slow_files = {name for spec in check_fixtures.SLOW_SPECS for name in spec.outputs}
        self.assertFalse(fast_files & slow_files, f"overlap: {fast_files & slow_files}")

        committed = {p.name for p in REF_DIR.glob("*.json")}
        self.assertEqual(fast_files | slow_files, committed)

        for spec in (*check_fixtures.FAST_SPECS, *check_fixtures.SLOW_SPECS):
            self.assertTrue((REF_DIR / spec.script).is_file(), f"missing {spec.script}")

        # Auto-selection (AutoETS) and Prophet fixtures belong in the slow set.
        for slow_name in (
            "hts_single.json",
            "hts_mintrace.json",
            "prophet_trend.json",
            "prophet_features.json",
            "prophet_logpost.json",
            "prophet_fit.json",
            "prophet_util.json",
        ):
            self.assertIn(slow_name, slow_files)
            self.assertNotIn(slow_name, fast_files)

        for fast_name in (
            "panel.json",
            "sf_baseline.json",
            "mlf_lagtfm.json",
            "hts_aggregate.json",
            "hts_temporal.json",
        ):
            self.assertIn(fast_name, fast_files)

    def test_environment_pin_d8(self) -> None:
        check_fixtures = _load_check_fixtures()

        info = check_fixtures.check_environment()
        self.assertEqual(info["python"], "3.12")
        self.assertEqual(info["statsmodels"], "0.14.6")
        self.assertEqual(info["pmdarima"], "2.1.1")
        self.assertEqual(info["statsforecast"], "2.1.1")
        self.assertEqual(info["prophet"], "1.6.0")

    def test_check_environment_rejects_incorrect_pins(self) -> None:
        check_fixtures = _load_check_fixtures()

        fake_vi = types.SimpleNamespace(major=3, minor=11)
        with (
            mock.patch.object(check_fixtures.sys, "version_info", fake_vi),
            self.assertRaisesRegex(RuntimeError, r"Expected Python 3\.12"),
        ):
            check_fixtures.check_environment()

        import prophet
        import statsmodels

        with (
            mock.patch.object(statsmodels, "__version__", "0.15.0"),
            self.assertRaisesRegex(RuntimeError, r"Expected statsmodels==0\.14\.6, got 0\.15\.0"),
        ):
            check_fixtures.check_environment()

        with (
            mock.patch.object(prophet, "__version__", "1.5.0"),
            self.assertRaisesRegex(RuntimeError, r"Expected prophet==1\.6\.0, got 1\.5\.0"),
        ):
            check_fixtures.check_environment()

    def test_check_inventory_rejects_missing_unregistered_and_overlap(self) -> None:
        check_fixtures = _load_check_fixtures()
        self.assertTrue(CHECK_SCRIPT.is_file(), f"missing {CHECK_SCRIPT}")

        with tempfile.TemporaryDirectory(prefix="qfc-inv-") as tmp:
            tmp_ref = Path(tmp)
            for path in REF_DIR.glob("*.json"):
                shutil.copy2(path, tmp_ref / path.name)

            (tmp_ref / "hts_temporal.json").unlink()
            with self.assertRaisesRegex(ValueError, r"missing committed fixtures:.*hts_temporal\.json"):
                check_fixtures.check_inventory(tmp_ref)
            miss_cli = subprocess.run(
                [sys.executable, str(CHECK_SCRIPT), "--set", "fast", "--ref-dir", str(tmp_ref)],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertNotEqual(miss_cli.returncode, 0)
            self.assertIn("missing committed fixtures", miss_cli.stdout + miss_cli.stderr)
            self.assertIn("hts_temporal.json", miss_cli.stdout + miss_cli.stderr)

            shutil.copy2(REF_DIR / "hts_temporal.json", tmp_ref / "hts_temporal.json")
            (tmp_ref / "orphan.json").write_text("{}\n", encoding="utf-8")
            with self.assertRaisesRegex(ValueError, r"unregistered fixtures:.*orphan\.json"):
                check_fixtures.check_inventory(tmp_ref)
            orphan_cli = subprocess.run(
                [sys.executable, str(CHECK_SCRIPT), "--set", "fast", "--ref-dir", str(tmp_ref)],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertNotEqual(orphan_cli.returncode, 0)
            self.assertIn("unregistered fixtures", orphan_cli.stdout + orphan_cli.stderr)
            self.assertIn("orphan.json", orphan_cli.stdout + orphan_cli.stderr)

        overlap_spec = check_fixtures.FixtureSpec(
            script="gen_hts.py", args=(), outputs=("hts_temporal.json",)
        )
        with (
            mock.patch.object(check_fixtures, "SLOW_SPECS", (*check_fixtures.SLOW_SPECS, overlap_spec)),
            self.assertRaisesRegex(ValueError, r"both fast and slow.*hts_temporal\.json"),
        ):
            check_fixtures.check_inventory(REF_DIR)

    def test_gen_hts_only_selects_requested_outputs(self) -> None:
        with tempfile.TemporaryDirectory(prefix="qfc-hts-only-") as tmp:
            out_dir = Path(tmp)
            env = dict(os.environ, QFORECAST_FIXTURE_OUT_DIR=str(out_dir))
            res = subprocess.run(
                [sys.executable, str(REF_DIR / "gen_hts.py"), "--only", "temporal"],
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(res.returncode, 0, res.stderr)
            produced = sorted(p.name for p in out_dir.glob("*.json"))
            self.assertEqual(produced, ["hts_temporal.json"])
            self.assertEqual(
                (out_dir / "hts_temporal.json").read_bytes(),
                (REF_DIR / "hts_temporal.json").read_bytes(),
            )

    def test_verify_fixtures_passes_detects_diff_and_wrong_outputs_without_full_regen(self) -> None:
        check_fixtures = _load_check_fixtures()
        with tempfile.TemporaryDirectory(prefix="qfc-verify-") as tmp:
            root = Path(tmp)
            tmp_ref = root / "ref"
            tmp_scripts = root / "scripts"
            tmp_ref.mkdir()
            tmp_scripts.mkdir()
            for path in REF_DIR.glob("*.json"):
                shutil.copy2(path, tmp_ref / path.name)

            for spec in check_fixtures.FAST_SPECS:
                (tmp_scripts / spec.script).write_text(
                    "import os, shutil\n"
                    "from pathlib import Path\n"
                    f"src = Path({str(REF_DIR)!r})\n"
                    "dst = Path(os.environ['QFORECAST_FIXTURE_OUT_DIR'])\n"
                    f"for name in {spec.outputs!r}:\n"
                    "    shutil.copy2(src / name, dst / name)\n",
                    encoding="utf-8",
                )

            hts_ref = tmp_ref / "hts_aggregate.json"
            hts_doc = json.loads(hts_ref.read_text(encoding="utf-8"))
            hts_doc["cases"][0]["linop"]["sum_up_vec"][0] += 5e-13
            hts_ref.write_text(json.dumps(hts_doc), encoding="utf-8")
            out_buf = io.StringIO()
            err_buf = io.StringIO()
            with redirect_stdout(out_buf), redirect_stderr(err_buf):
                rc = check_fixtures.verify_fixtures(
                    "fast", ref_dir=tmp_ref, script_dir=tmp_scripts
                )
            self.assertEqual(rc, 0, out_buf.getvalue() + err_buf.getvalue())
            self.assertIn("FIXTURES OK (fast: 15 files)", out_buf.getvalue())

            target = tmp_ref / "hts_temporal.json"
            target.write_text(target.read_text(encoding="utf-8") + " ", encoding="utf-8")
            out_buf = io.StringIO()
            err_buf = io.StringIO()
            with redirect_stdout(out_buf), redirect_stderr(err_buf):
                rc_diff = check_fixtures.verify_fixtures(
                    "fast", ref_dir=tmp_ref, script_dir=tmp_scripts
                )
            self.assertEqual(rc_diff, 1)
            self.assertIn("DIFF hts_temporal.json", err_buf.getvalue())

            shutil.copy2(REF_DIR / "hts_temporal.json", target)
            (tmp_scripts / "gen_mlf.py").write_text(
                "import os\n"
                "from pathlib import Path\n"
                "dst = Path(os.environ['QFORECAST_FIXTURE_OUT_DIR'])\n"
                "(dst / 'mlf_lagtfm.json').write_text('{}\\n', encoding='utf-8')\n"
                "(dst / 'unexpected.json').write_text('{}\\n', encoding='utf-8')\n",
                encoding="utf-8",
            )
            out_buf = io.StringIO()
            err_buf = io.StringIO()
            with redirect_stdout(out_buf), redirect_stderr(err_buf):
                rc_wrong = check_fixtures.verify_fixtures(
                    "fast", ref_dir=tmp_ref, script_dir=tmp_scripts
                )
            self.assertEqual(rc_wrong, 1)
            self.assertIn("gen_mlf.py", err_buf.getvalue())
            self.assertIn("unexpected.json", err_buf.getvalue())

    def _assert_setup_python_step(self, job: dict[str, object], label: str) -> None:
        steps = job.get("steps") or []
        matches = [
            step
            for step in steps
            if isinstance(step, dict) and str(step.get("uses", "")).startswith("actions/setup-python@")
        ]
        self.assertEqual(len(matches), 1, f"{label} must have one actions/setup-python step")
        with_cfg = matches[0].get("with") or {}
        self.assertIsInstance(with_cfg, dict, f"{label} actions/setup-python missing with config")
        self.assertEqual(str(with_cfg.get("python-version")), "3.12", label)
        self.assertEqual(with_cfg.get("cache"), "pip", label)
        self.assertEqual(with_cfg.get("cache-dependency-path"), "test/reference/requirements.lock", label)

    def _assert_standard_runners(
        self, workflow: dict[str, object], expected_runs_on: dict[str, str], name: str
    ) -> None:
        allowed = {"ubuntu-latest", "macos-26"}
        jobs = workflow.get("jobs") or {}
        self.assertIsInstance(jobs, dict, f"{name} has no jobs")
        self.assertEqual(set(jobs), set(expected_runs_on), name)
        for job_name, want_runner in expected_runs_on.items():
            job = jobs[job_name]
            self.assertIsInstance(job, dict, f"{name}:{job_name}")
            runner = job.get("runs-on")
            self.assertIn(runner, allowed, f"{name}:{job_name} disallowed runner {runner!r}")
            self.assertEqual(runner, want_runner, f"{name}:{job_name}")

    def _assert_numerical_env(self, job: dict[str, object], label: str) -> None:
        env_cfg = job.get("env") or {}
        self.assertIsInstance(env_cfg, dict, f"{label} missing env mapping")
        for key in ("VECLIB_MAXIMUM_THREADS", "OMP_NUM_THREADS", "OPENBLAS_NUM_THREADS"):
            self.assertEqual(str(env_cfg.get(key)), "1", f"{label} must pin {key}=1")

    def test_ci_workflows_wire_hashed_install_fast_slow_and_prophet_scoring(self) -> None:
        ci = yaml.safe_load(CI_WORKFLOW.read_text(encoding="utf-8"))
        _assert_workflow_security(ci, "ci.yml")
        self._assert_standard_runners(
            ci,
            {
                "test-peachq": "ubuntu-latest",
                "test-peachq-use": "ubuntu-latest",
                "fixtures": "macos-26",
                "lint": "ubuntu-latest",
            },
            "ci.yml",
        )
        ci_on = ci.get("on") or ci.get(True)
        self.assertIn("push", ci_on)
        self.assertIn("pull_request", ci_on)
        self.assertEqual(ci_on["push"]["branches"], ["main"])

        self._assert_setup_python_step(ci["jobs"]["test-peachq"], "ci.yml:test-peachq")
        peachq_run = _all_steps_text(ci["jobs"]["test-peachq"])
        self.assertIn("scripts/setup_fixture_env.sh", peachq_run)
        self.assertIn("test/reference/check_prophet_json.py", peachq_run)
        self.assertNotIn("pip install -c", peachq_run)

        self._assert_setup_python_step(ci["jobs"]["fixtures"], "ci.yml:fixtures")
        self._assert_numerical_env(ci["jobs"]["fixtures"], "ci.yml:fixtures")
        fast_run = _all_steps_text(ci["jobs"]["fixtures"])
        self.assertIn("scripts/setup_fixture_env.sh", fast_run)
        self.assertIn("test/reference/test_fixtures.py", fast_run)
        self.assertIn("test/reference/check_fixtures.py --set fast", fast_run)

        self.assertTrue(SLOW_WORKFLOW.is_file(), f"missing {SLOW_WORKFLOW}")
        slow = yaml.safe_load(SLOW_WORKFLOW.read_text(encoding="utf-8"))
        _assert_workflow_security(slow, "fixtures-slow.yml")
        self._assert_standard_runners(slow, {"fixtures-slow": "macos-26"}, "fixtures-slow.yml")
        self._assert_numerical_env(slow["jobs"]["fixtures-slow"], "fixtures-slow.yml:fixtures-slow")
        slow_on = slow.get("on") or slow.get(True)
        self.assertIn("schedule", slow_on)
        self.assertIn("workflow_dispatch", slow_on)
        self._assert_setup_python_step(slow["jobs"]["fixtures-slow"], "fixtures-slow.yml:fixtures-slow")
        slow_run = _all_steps_text(slow["jobs"]["fixtures-slow"])
        self.assertIn("scripts/setup_fixture_env.sh", slow_run)
        self.assertIn("test/reference/check_fixtures.py --set slow", slow_run)

    def test_tolerated_fixture_comparison_allows_hosted_deltas_and_rejects_drift(self) -> None:
        cf = _load_check_fixtures()
        hts_f, garch_f = "hts_aggregate.json", "sf_garch.json"
        with mock.patch.object(cf.json, "loads", side_effect=AssertionError("fast path")):
            self.assertIsNone(cf.compare_fixture_files(hts_f, REF_DIR / hts_f, REF_DIR / hts_f))
        bases: dict[str, object] = {
            hts_f: {"hierarchicalforecast_version": "1.5.3", "cases": [{"is_strictly_hierarchical": True, "linop": {
                "x_bot_vec": [1.0], "x_bot_mat": [[1.0]], "sum_up_vec": [181.5476], "sum_up_mat": [[2.0]],
                "sum_down_t_vec": [3.0], "sum_down_t_mat": [[4.0]]}}]},
            garch_f: {"statsforecast_version": "2.1.1", "levels": [80, 95], "series_cases": [{
                "p": 1, "y": [1.0], "draws": {"fitted": [1.0]}, "coeff": [0.1, 0.2, 0.6027116922375785], "objective": 192.06586938,
                "sigma2": [0.0, 100.0], "insample": {"fitted": [None, 1.0]}, "prediction": {"mean": [0.0], "hi-95": [100.0]}}]},
        }
        u, c0, s0, lin = math.nextafter(1.0, math.inf), ("cases", 0), ("series_cases", 0), ("cases", 0, "linop")
        with tempfile.TemporaryDirectory(prefix="qfc-tol-") as tmp:
            root, act = Path(tmp), Path(tmp) / "a.json"
            for name, doc in bases.items():
                (root / name).write_text(json.dumps(doc), encoding="utf-8")
            def run(name: str, updates: list[tuple[tuple[str | int, ...], object]]) -> str | None:
                out = json.loads(json.dumps(bases[name]))
                for path, val in updates:
                    cur = out
                    for seg in path[:-1]:
                        cur = cur[seg]
                    cur[path[-1]] = val
                act.write_text(json.dumps(out), encoding="utf-8")
                return cf.compare_fixture_files(name, root / name, act)
            self.assertIsNone(run(hts_f, [((*lin, "sum_up_vec", 0), 181.54760000000005), ((*lin, "sum_up_mat", 0, 0), 2.0 + 5e-13),
                                          ((*lin, "sum_down_t_vec", 0), 3.0 - 5e-13), ((*lin, "sum_down_t_mat", 0, 0), 4.0 + 5e-13)]))
            self.assertIsNone(run(garch_f, [((*s0, "coeff", 2), 0.6027113855125075), ((*s0, "objective"), 192.06586938 + 5e-9),
                                            ((*s0, "sigma2", 0), 5e-10), ((*s0, "sigma2", 1), 100.0 * (1.0 + 5e-6)), ((*s0, "insample", "fitted", 1), 1.0 + 5e-10),
                                            ((*s0, "prediction", "mean", 0), 5e-10), ((*s0, "prediction", "hi-95", 0), 100.0 * (1.0 + 5e-6))]))
            for name, path, val, needle in (
                (hts_f, (*lin, "sum_up_vec", 0), 181.5476 + 2e-12, "sum_up_vec[0]"), (hts_f, (*lin, "sum_up_mat", 0, 0), 2.0 + 2e-12, "delta="),
                (hts_f, (*lin, "x_bot_vec", 0), u, "exact"), (hts_f, (*lin, "x_bot_mat", 0, 0), u, "exact"),
                (hts_f, (*c0, "is_strictly_hierarchical"), 1, "type mismatch"),
                (hts_f, (*lin, "sum_up_vec", 0), 0, "type mismatch"), (hts_f, (*lin, "sum_up_vec"), [], "length mismatch"),
                (hts_f, ("hierarchicalforecast_version",), "9.9.9", "version"), (garch_f, (*s0, "coeff", 2), 0.6027116922375785 + 2e-6, "coeff[2]"),
                (garch_f, (*s0, "objective"), 192.06586938 + 2e-8, "delta="), (garch_f, (*s0, "sigma2", 0), 2e-9, "sigma2[0]"),
                (garch_f, (*s0, "sigma2", 1), 100.002, "delta="), (garch_f, (*s0, "insample", "fitted", 1), 1.01, "insample.fitted[1]"),
                (garch_f, (*s0, "prediction", "mean", 0), 1e-3, "prediction.mean[0]"), (garch_f, (*s0, "y", 0), u, "exact"),
                (garch_f, (*s0, "draws", "fitted", 0), u, "exact"), (garch_f, (*s0, "p"), 1.0, "type mismatch"),
                (garch_f, (*s0, "insample", "fitted", 0), 0.0, "type mismatch"), (garch_f, (*s0, "extra"), 1, "key mismatch"),
            ):
                self.assertIn(needle, run(name, [(path, val)]) or "")
            for raw, needle in (('{"a":1,"a":1}', "duplicate JSON key"), ('{"a":NaN}', "non-finite"), ('{"a":1e999}', "non-finite")):
                act.write_text(raw, encoding="utf-8")
                self.assertIn(needle, cf.compare_fixture_files(hts_f, root / hts_f, act) or "")
            (ref_t := root / "t.json").write_text('{"v":1.0}', encoding="utf-8")
            act.write_text(json.dumps({"v": 1.0}), encoding="utf-8")
            self.assertIn("DIFF hts_temporal.json:", cf.compare_fixture_files("hts_temporal.json", ref_t, act) or "")


if __name__ == "__main__":
    unittest.main()
