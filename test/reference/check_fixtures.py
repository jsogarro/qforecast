#!/usr/bin/env python3
"""Regenerate reference fixtures in isolation and verify byte-for-byte parity."""
from __future__ import annotations

import argparse
import difflib
import os
import subprocess
import sys
import tempfile
from dataclasses import dataclass
from pathlib import Path

REF_DIR = Path(__file__).resolve().parent


@dataclass(frozen=True)
class FixtureSpec:
    script: str
    args: tuple[str, ...]
    outputs: tuple[str, ...]


FAST_SPECS: tuple[FixtureSpec, ...] = (
    FixtureSpec(
        script="gen_core.py",
        args=(),
        outputs=(
            "panel.json",
            "metrics.json",
            "driver.json",
            "cv.json",
            "conformal.json",
            "transform.json",
            "simulate.json",
        ),
    ),
    FixtureSpec(
        script="gen_sf.py",
        args=(),
        outputs=(
            "sf_baseline.json",
            "sf_ses.json",
            "sf_intermittent.json",
            "sf_garch.json",
        ),
    ),
    FixtureSpec(
        script="gen_mlf.py",
        args=(),
        outputs=("mlf_lagtfm.json", "mlf_preprocess.json"),
    ),
    FixtureSpec(
        script="gen_hts.py",
        args=("--only", "aggregate", "temporal"),
        outputs=("hts_aggregate.json", "hts_temporal.json"),
    ),
)

# Slow fixtures: auto-selection (AutoETS in hts_single/hts_mintrace) and Prophet/CmdStan.
SLOW_SPECS: tuple[FixtureSpec, ...] = (
    FixtureSpec(
        script="gen_hts.py",
        args=("--only", "single", "mintrace"),
        outputs=("hts_single.json", "hts_mintrace.json"),
    ),
    FixtureSpec(
        script="gen_prophet.py",
        args=(),
        outputs=(
            "prophet_trend.json",
            "prophet_features.json",
            "prophet_logpost.json",
            "prophet_fit.json",
            "prophet_util.json",
        ),
    ),
)

EXPECTED_PINS = {
    "statsmodels": "0.14.6",
    "pmdarima": "2.1.1",
    "statsforecast": "2.1.1",
    "prophet": "1.6.0",
}


def check_environment() -> dict[str, str]:
    py_ver = f"{sys.version_info.major}.{sys.version_info.minor}"
    if py_ver != "3.12":
        raise RuntimeError(f"Expected Python 3.12, got {sys.version}")
    import pmdarima
    import prophet
    import statsforecast
    import statsmodels

    actual = {
        "python": py_ver,
        "statsmodels": statsmodels.__version__,
        "pmdarima": pmdarima.__version__,
        "statsforecast": statsforecast.__version__,
        "prophet": prophet.__version__,
    }
    for pkg, want in EXPECTED_PINS.items():
        if actual[pkg] != want:
            raise RuntimeError(f"Expected {pkg}=={want}, got {actual[pkg]}")
    return actual


def check_inventory(ref_dir: Path) -> None:
    fast = {name for spec in FAST_SPECS for name in spec.outputs}
    slow = {name for spec in SLOW_SPECS for name in spec.outputs}
    overlap = sorted(fast & slow)
    if overlap:
        raise ValueError(f"Fixtures listed in both fast and slow sets: {', '.join(overlap)}")
    registered = fast | slow
    committed = {p.name for p in ref_dir.glob("*.json")}
    unregistered = sorted(committed - registered)
    missing = sorted(registered - committed)
    if unregistered or missing:
        parts: list[str] = []
        if unregistered:
            parts.append(f"unregistered fixtures: {', '.join(unregistered)}")
        if missing:
            parts.append(f"missing committed fixtures: {', '.join(missing)}")
        raise ValueError("; ".join(parts))


def _diff_preview(expected: Path, actual: Path) -> str:
    diff = list(
        difflib.unified_diff(
            expected.read_text(encoding="utf-8").splitlines(),
            actual.read_text(encoding="utf-8").splitlines(),
            fromfile=f"committed/{expected.name}",
            tofile=f"regenerated/{actual.name}",
            n=2,
            lineterm="",
        )
    )
    return "\n".join(diff[:20])


def _specs_for(fixture_set: str) -> tuple[FixtureSpec, ...]:
    if fixture_set == "fast":
        return FAST_SPECS
    if fixture_set == "slow":
        return SLOW_SPECS
    return FAST_SPECS + SLOW_SPECS


def _run_spec(spec: FixtureSpec, script_dir: Path, ref_dir: Path, python_exe: str) -> list[str]:
    errors: list[str] = []
    with tempfile.TemporaryDirectory(prefix="qfc-fix-") as tmp:
        out_dir = Path(tmp)
        env = dict(os.environ, QFORECAST_FIXTURE_OUT_DIR=str(out_dir))
        subprocess.run(
            [python_exe, str(script_dir / spec.script), *spec.args],
            env=env,
            check=True,
        )
        produced = {p.name for p in out_dir.glob("*.json")}
        expected_set = set(spec.outputs)
        if produced != expected_set:
            errors.append(
                f"{spec.script}: expected {sorted(expected_set)}, produced {sorted(produced)}"
            )
            return errors
        for name in spec.outputs:
            committed_path = ref_dir / name
            actual_path = out_dir / name
            if committed_path.read_bytes() != actual_path.read_bytes():
                errors.append(f"DIFF {name}:\n{_diff_preview(committed_path, actual_path)}")
    return errors


def verify_fixtures(
    fixture_set: str,
    ref_dir: Path = REF_DIR,
    script_dir: Path = REF_DIR,
    python_exe: str = sys.executable,
) -> int:
    check_environment()
    check_inventory(ref_dir)
    specs = _specs_for(fixture_set)
    errors: list[str] = []
    count = 0
    for spec in specs:
        count += len(spec.outputs)
        errors.extend(_run_spec(spec, script_dir, ref_dir, python_exe))
    if errors:
        sys.stderr.write("\n".join(errors) + "\n")
        return 1
    sys.stdout.write(f"FIXTURES OK ({fixture_set}: {count} files)\n")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Verify regenerated reference fixtures match committed JSON.")
    parser.add_argument("--set", dest="fixture_set", choices=("fast", "slow", "all"), required=True)
    parser.add_argument("--ref-dir", type=Path, default=REF_DIR)
    args = parser.parse_args()
    try:
        return verify_fixtures(args.fixture_set, ref_dir=args.ref_dir)
    except (RuntimeError, ValueError, subprocess.CalledProcessError) as exc:
        sys.stderr.write(f"FIXTURES FAIL: {exc}\n")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
