#!/usr/bin/env python3
"""Regenerate reference fixtures in isolation and verify byte-for-byte parity."""
from __future__ import annotations

import argparse
import difflib
import json
import math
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
    if overlap := sorted(fast & slow):
        raise ValueError(f"Fixtures listed in both fast and slow sets: {', '.join(overlap)}")
    registered = fast | slow
    committed = {p.name for p in ref_dir.glob("*.json")}
    parts = [
        f"{label}: {', '.join(items)}"
        for label, items in (
            ("unregistered fixtures", sorted(committed - registered)),
            ("missing committed fixtures", sorted(registered - committed)),
        )
        if items
    ]
    if parts:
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


def _fmt_path(path: tuple[str | int, ...]) -> str:
    return "$" if not path else "".join(f"[{s}]" if isinstance(s, int) else (f".{s}" if i else s) for i, s in enumerate(path))


def _tolerance_for(name: str, path: tuple[str | int, ...]) -> tuple[float, float] | None:
    match (name, *path):
        case ("hts_aggregate.json", "cases", int(), "linop", "sum_up_vec" | "sum_down_t_vec", int()) | (
            "hts_aggregate.json", "cases", int(), "linop", "sum_up_mat" | "sum_down_t_mat", int(), int()
        ):
            return (1e-12, 0.0)
        case ("sf_garch.json", "series_cases", int(), "coeff", int()):
            return (1e-6, 0.0)
        case ("sf_garch.json", "series_cases", int(), "objective"):
            return (1e-8, 0.0)
        case (
            ("sf_garch.json", "series_cases", int(), "sigma2", int())
            | ("sf_garch.json", "series_cases", int(), "insample", "fitted", int())
            | ("sf_garch.json", "series_cases", int(), "prediction", "mean" | "sigma2", int())
        ):
            return (1e-9, 1e-5)
        case ("sf_garch.json", "series_cases", int(), "insample" | "prediction" as sec, str(k), int()) if k.startswith(
            {"insample": ("fitted-lo-", "fitted-hi-"), "prediction": ("lo-", "hi-")}[sec]
        ):
            return (1e-6, 1e-5)
    return None


def _compare_float(name: str, exp: float, act: float, path: tuple[str | int, ...]) -> str | None:
    p = _fmt_path(path)
    if not (math.isfinite(exp) and math.isfinite(act)):
        return f"{p}: non-finite float ({exp!r} vs {act!r})"
    tol = _tolerance_for(name, path)
    if exp == act if tol is None else math.isclose(exp, act, rel_tol=tol[1], abs_tol=tol[0]):
        return None
    spec = "exact" if tol is None else f"abs={tol[0]:.0e}, rel={tol[1]:.0e}"
    return f"{p}: {exp!r} != {act!r} (delta={abs(exp - act):.3e}, {spec})"


def _compare_values(name: str, exp: object, act: object, path: tuple[str | int, ...]) -> str | None:
    if type(exp) is not type(act):
        return f"{_fmt_path(path)}: type mismatch ({type(exp).__name__} != {type(act).__name__})"
    match (exp, act):
        case (dict(), dict()):
            return f"{_fmt_path(path)}: key mismatch ({sorted(exp.keys() ^ act.keys())})" if exp.keys() != act.keys() else next(
                (e for k in exp if (e := _compare_values(name, exp[k], act[k], (*path, k)))), None)
        case (list(), list()):
            return f"{_fmt_path(path)}: length mismatch ({len(exp)} != {len(act)})" if len(exp) != len(act) else next(
                (e for i, (a, b) in enumerate(zip(exp, act, strict=True)) if (e := _compare_values(name, a, b, (*path, i)))), None)
        case (float(), float()):
            return _compare_float(name, exp, act, path)
    return None if exp == act else f"{_fmt_path(path)}: {exp!r} != {act!r}"


def compare_fixture_files(name: str, expected_path: Path, actual_path: Path) -> str | None:
    if expected_path.read_bytes() == actual_path.read_bytes():
        return None
    if name not in {"hts_aggregate.json", "sf_garch.json"}:
        return f"DIFF {name}:\n{_diff_preview(expected_path, actual_path)}"
    def _pairs(pairs: list[tuple[str, object]]) -> dict[str, object]:
        if len(out := dict(pairs)) != len(pairs):
            raise ValueError("duplicate JSON key")
        return out
    def _flt(raw: str) -> float:
        if not math.isfinite(val := float(raw)):
            raise ValueError(f"non-finite JSON float {raw!r}")
        return val
    try:
        opts = {"object_pairs_hook": _pairs, "parse_float": _flt, "parse_constant": _flt}
        exp, act = (json.loads(p.read_text(encoding="utf-8"), **opts) for p in (expected_path, actual_path))
        err = _compare_values(name, exp, act, ())
    except (json.JSONDecodeError, ValueError) as exc:
        return f"DIFF {name}: {exc}"
    return f"DIFF {name}: {err}" if err else None


def _specs_for(fixture_set: str) -> tuple[FixtureSpec, ...]:
    return {"fast": FAST_SPECS, "slow": SLOW_SPECS}.get(fixture_set, FAST_SPECS + SLOW_SPECS)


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
        errors.extend(err for name in spec.outputs if (err := compare_fixture_files(name, ref_dir / name, out_dir / name)))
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
