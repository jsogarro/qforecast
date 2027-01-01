"""Tests for F2/D8 fixture lockfile, tooling, and CI workflows."""
from __future__ import annotations

import base64
import hashlib
import io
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

if __name__ == "__main__":
    unittest.main()
