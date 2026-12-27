#!/usr/bin/env python3
"""Generate reference fixtures for qforecast core tie-out tests.

Uses pinned utilsforecast/statsforecast/pandas/numpy (see requirements.lock) to
produce ground-truth JSON fixtures under test/reference/. Every reference
function is called with keyword arguments only.
"""
from __future__ import annotations

import json
import math
import warnings
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import numpy as np
import pandas as pd
import statsforecast
import utilsforecast
import utilsforecast.preprocessing as uf_pre
import utilsforecast.processing as uf_proc
from statsforecast import StatsForecast
from statsforecast.models import Naive, SeasonalNaive

OUT_DIR = Path(__file__).resolve().parent


def _fmt_time(val: Any, kind: str) -> Any:
    if kind == "int":
        return int(val)
    ts = pd.Timestamp(val)
    if kind == "date":
        return ts.strftime("%Y-%m-%d")
    return ts.strftime("%Y-%m-%dT%H:%M:%S")


def _fmt_float(val: Any) -> float | None:
    if pd.isna(val):
        return None
    fval = float(val)
    if math.isnan(fval) or math.isinf(fval):
        raise ValueError(f"Non-finite value in fixture: {val}")
    return fval


def _serialize_grid(df: pd.DataFrame, kind: str) -> dict[str, list[Any]]:
    return {
        "id": [str(x) for x in df["unique_id"].tolist()],
        "ds": [_fmt_time(x, kind) for x in df["ds"].tolist()],
    }


def _serialize_table(
    df: pd.DataFrame,
    kind: str,
    extra_cols: list[str] | None = None,
) -> dict[str, list[Any]]:
    out = _serialize_grid(df, kind)
    out["y"] = [_fmt_float(x) for x in df["y"].tolist()]
    for col in extra_cols or []:
        out[col] = [_fmt_float(x) for x in df[col].tolist()]
    return out


def _build_ragged_df(
    grid: list[Any],
    kind: str,
    with_exog: bool = False,
) -> pd.DataFrame:
    """Build 6 ragged series over an 8-point grid with start, middle, and end gaps."""
    # Grid indices 0..7:
    # s0: full start to end, middle gap at 3
    # s1: late start (2), middle gap at 5, reaches end (7)
    # s2: starts at 0, early end (4) -> trailing gap
    # s3: late start (1) and early end (6), middle gaps at 3, 4
    # s4: single interior observation at 4 (start and end gaps)
    # s5: contiguous tail (5, 6, 7) -> leading gap only
    specs = {
        "s0": [0, 1, 2, 4, 5, 6, 7],
        "s1": [2, 3, 4, 6, 7],
        "s2": [0, 1, 2, 4],
        "s3": [1, 2, 5, 6],
        "s4": [4],
        "s5": [5, 6, 7],
    }
    rows: list[dict[str, Any]] = []
    for s_idx, (uid, idxs) in enumerate(specs.items()):
        for j, idx in enumerate(idxs):
            row: dict[str, Any] = {
                "unique_id": uid,
                "ds": grid[idx],
                "y": float((s_idx + 1) * 10.0 + idx + 0.25 * j),
            }
            if with_exog:
                row["x1"] = float(-2.5 + 0.5 * idx + s_idx)
            rows.append(row)
    df = pd.DataFrame(rows)
    if kind != "int":
        df["ds"] = pd.to_datetime(df["ds"])
    return df


def _bound_spec(val: Any, kind: str) -> Any:
    if isinstance(val, str) and val in ("per_serie", "global"):
        return val
    return _fmt_time(val, kind)


@dataclass(frozen=True)
class _CaseSpec:
    name: str
    py_freq: str | int
    q_freq: str | int
    kind: str
    grid: list[Any]
    explicit_start: Any
    explicit_end: Any
    with_exog: bool = False


def _panel_case(spec: _CaseSpec) -> dict[str, Any]:
    df = _build_ragged_df(spec.grid, spec.kind, with_exog=spec.with_exog)
    extra_cols = ["x1"] if spec.with_exog else []

    bound_modes = [
        ("per_serie_global", "per_serie", "global"),
        ("global_per_serie", "global", "per_serie"),
        ("global_global", "global", "global"),
        ("per_serie_per_serie", "per_serie", "per_serie"),
        ("explicit", spec.explicit_start, spec.explicit_end),
    ]
    grids: dict[str, Any] = {}
    filled: dict[str, Any] = {}
    for label, st, en in bound_modes:
        g = uf_pre.id_time_grid(
            df=df,
            freq=spec.py_freq,
            start=st,
            end=en,
            id_col="unique_id",
            time_col="ds",
        )
        fg = uf_pre.fill_gaps(
            df=df,
            freq=spec.py_freq,
            start=st,
            end=en,
            id_col="unique_id",
            time_col="ds",
        )
        grids[label] = {
            "start": _bound_spec(st, spec.kind),
            "end": _bound_spec(en, spec.kind),
            "expected": _serialize_grid(g, spec.kind),
        }
        filled[label] = {
            "start": _bound_spec(st, spec.kind),
            "end": _bound_spec(en, spec.kind),
            "expected": _serialize_table(fg, spec.kind, extra_cols=extra_cols),
        }

    last_by_id = df.groupby("unique_id", observed=True)["ds"].max()
    futures: dict[str, Any] = {}
    for h in (1, 4):
        fut = uf_proc.make_future_dataframe(
            uids=last_by_id.index,
            last_times=last_by_id,
            freq=spec.py_freq,
            h=h,
            id_col="unique_id",
            time_col="ds",
        )
        futures[str(h)] = {
            "h": h,
            "expected": _serialize_grid(fut, spec.kind),
        }

    return {
        "name": spec.name,
        "py_freq": spec.py_freq,
        "q_freq": spec.q_freq,
        "kind": spec.kind,
        "input": _serialize_table(df, spec.kind, extra_cols=extra_cols),
        "id_time_grid": grids,
        "fill_gaps": filled,
        "future_frame": futures,
    }


def gen_panel() -> dict[str, Any]:
    """Generate reference fixtures for Wave C1 (panel, gaps, grids, future frames)."""
    specs = [
        _CaseSpec(
            name="daily",
            py_freq="D",
            q_freq="1D00:00:00",
            kind="date",
            grid=pd.date_range(start="2020-01-01", periods=8, freq="D").tolist(),
            explicit_start=pd.Timestamp("2019-12-31"),
            explicit_end=pd.Timestamp("2020-01-10"),
            with_exog=True,
        ),
        _CaseSpec(
            name="hourly",
            py_freq="h",
            q_freq="0D01:00:00",
            kind="timestamp",
            grid=pd.date_range(start="2020-03-01 00:00:00", periods=8, freq="h").tolist(),
            explicit_start=pd.Timestamp("2020-02-29 23:00:00"),
            explicit_end=pd.Timestamp("2020-03-01 09:00:00"),
        ),
        _CaseSpec(
            name="min15",
            py_freq="15min",
            q_freq="0D00:15:00",
            kind="timestamp",
            grid=pd.date_range(start="2020-06-15 09:00:00", periods=8, freq="15min").tolist(),
            explicit_start=pd.Timestamp("2020-06-15 08:45:00"),
            explicit_end=pd.Timestamp("2020-06-15 11:15:00"),
        ),
        _CaseSpec(
            name="monthly_ms",
            py_freq="MS",
            q_freq="month",
            kind="date",
            grid=pd.date_range(start="2020-01-01", periods=8, freq="MS").tolist(),
            explicit_start=pd.Timestamp("2019-12-01"),
            explicit_end=pd.Timestamp("2020-10-01"),
        ),
        _CaseSpec(
            name="monthly_me",
            py_freq="ME",
            q_freq="month",
            kind="date",
            grid=pd.date_range(start="2020-01-31", periods=8, freq="ME").tolist(),
            explicit_start=pd.Timestamp("2019-12-31"),
            explicit_end=pd.Timestamp("2020-10-31"),
        ),
        _CaseSpec(
            name="quarterly_qs",
            py_freq="QS",
            q_freq="quarter",
            kind="date",
            grid=pd.date_range(start="2020-01-01", periods=8, freq="QS").tolist(),
            explicit_start=pd.Timestamp("2019-10-01"),
            explicit_end=pd.Timestamp("2022-04-01"),
        ),
        _CaseSpec(
            name="quarterly_qe",
            py_freq="QE",
            q_freq="quarter",
            kind="date",
            grid=pd.date_range(start="2020-03-31", periods=8, freq="QE").tolist(),
            explicit_start=pd.Timestamp("2019-12-31"),
            explicit_end=pd.Timestamp("2022-06-30"),
        ),
        _CaseSpec(
            name="yearly_ys",
            py_freq="YS",
            q_freq="year",
            kind="date",
            grid=pd.date_range(start="2018-01-01", periods=8, freq="YS").tolist(),
            explicit_start=pd.Timestamp("2017-01-01"),
            explicit_end=pd.Timestamp("2027-01-01"),
        ),
        _CaseSpec(
            name="integer",
            py_freq=2,
            q_freq=2,
            kind="int",
            grid=[10 + 2 * i for i in range(8)],
            explicit_start=8,
            explicit_end=28,
        ),
    ]
    cases = [_panel_case(spec) for spec in specs]
    data = {
        "utilsforecast_version": utilsforecast.__version__,
        "pandas_version": pd.__version__,
        "cases": cases,
    }
    out_path = OUT_DIR / "panel.json"
    with out_path.open("w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=2, allow_nan=False)
        fh.write("\n")
    return data


def _serialize_any_df(df: pd.DataFrame, kind: str) -> dict[str, Any]:
    cols = [str(c) for c in df.columns]
    data: dict[str, list[Any]] = {}
    for c in cols:
        if c == "unique_id":
            data[c] = [str(x) for x in df[c].tolist()]
        elif c == "ds":
            data[c] = [_fmt_time(x, kind) for x in df[c].tolist()]
        else:
            data[c] = [_fmt_float(x) for x in df[c].tolist()]
    return {"cols": cols, "data": data}


def _build_driver_ragged_df() -> pd.DataFrame:
    """Build 8 ragged full-season series (n >= 13, including boundary n = 13)."""
    base_grid = pd.date_range(start="2020-01-01", periods=48, freq="D").tolist()
    # Series definitions: uid, start offset, length, base level, amplitude.
    specs = [
        ("s0", 0, 48, 20.0, 0.80),
        ("s1", 5, 36, 15.0, 0.65),
        ("s2", 12, 30, 30.0, 0.90),
        ("s3", 0, 24, 10.0, 0.50),
        ("s4", 20, 28, 25.0, 0.70),
        ("s5", 10, 18, 12.0, 0.60),
        ("s6", 33, 15, 18.0, 0.55),
        ("s7", 35, 13, 22.0, 0.45),
    ]
    rows: list[dict[str, Any]] = []
    for s_idx, (uid, start_off, length, base, amp) in enumerate(specs):
        for j in range(length):
            t = start_off + j
            val = (
                base
                + 0.04 * j
                + amp * math.sin(2.0 * math.pi * j / 12.0 + 0.3 * s_idx)
                + 0.25 * math.cos(2.0 * math.pi * j / 5.0 + 0.5 * s_idx)
            )
            rows.append({"unique_id": uid, "ds": base_grid[t], "y": float(val)})
    df = pd.DataFrame(rows)
    df["ds"] = pd.to_datetime(df["ds"])
    return df


def _partial_season_case(
    name: str,
    n_obs: int,
    season_length: int,
    h: int,
    levels: list[int],
) -> dict[str, Any]:
    df = pd.DataFrame(
        {
            "unique_id": [name] * n_obs,
            "ds": pd.date_range(start="2020-01-01", periods=n_obs, freq="D"),
            "y": [float(i) for i in range(1, n_obs + 1)],
        }
    )

    with warnings.catch_warnings():
        warnings.simplefilter("ignore")

        # Mode (a): fitted=False, no fallback -> sigma=0, bounds equal mean
        sf_a = StatsForecast(
            models=[SeasonalNaive(season_length=season_length)],
            freq="D",
        )
        fc_a = sf_a.forecast(h=h, df=df, level=levels, fitted=False)
        sf_a2 = StatsForecast(
            models=[SeasonalNaive(season_length=season_length)],
            freq="D",
        )
        sf_a2.fit(df=df)
        pr_a = sf_a2.predict(h=h, level=levels)
        if not fc_a.equals(pr_a):
            raise AssertionError(f"mode_a fit/predict mismatch for {name}")
        mode_a = {
            "fitted": False,
            "fallback": None,
            "fit_predict_equal": True,
            "forecast": _serialize_any_df(fc_a, "date"),
        }

        # Mode (b): fitted=True with levels, no fallback -> reference raises AttributeError
        sf_b = StatsForecast(
            models=[SeasonalNaive(season_length=season_length)],
            freq="D",
        )
        err_type: str | None = None
        err_msg: str | None = None
        try:
            sf_b.forecast(h=h, df=df, level=levels, fitted=True)
        except AttributeError as exc:
            err_type = type(exc).__name__
            err_msg = str(exc)
        if err_type != "AttributeError":
            raise AssertionError(
                f"Expected AttributeError in mode_b for {name}, got {err_type}: {err_msg}"
            )
        mode_b = {
            "fitted": True,
            "fallback": None,
            "expected_error": {"type": err_type, "message": err_msg},
            "q_signal": "nyi: fitted intervals (seasonal_naive, n <= season_length)",
        }

        # Mode (c): fitted=True with levels, fallback_model=Naive() -> fallback replaces model
        sf_c = StatsForecast(
            models=[SeasonalNaive(season_length=season_length)],
            freq="D",
            fallback_model=Naive(),
        )
        fc_c = sf_c.forecast(h=h, df=df, level=levels, fitted=True)
        fv_c = sf_c.forecast_fitted_values()
        mode_c = {
            "fitted": True,
            "fallback": "Naive",
            "forecast": _serialize_any_df(fc_c, "date"),
            "fitted_values": _serialize_any_df(fv_c, "date"),
        }

    return {
        "name": name,
        "n": n_obs,
        "season_length": season_length,
        "h": h,
        "levels": levels,
        "q_freq": "1D00:00:00",
        "kind": "date",
        "input": _serialize_table(df, "date"),
        "mode_a": mode_a,
        "mode_b": mode_b,
        "mode_c": mode_c,
    }


def gen_driver() -> dict[str, Any]:
    """Generate reference fixtures for Wave C3 (model contract & driver)."""
    season_length = 12
    levels = [80, 95]
    df = _build_driver_ragged_df()

    horizons: dict[str, Any] = {}
    for h in (1, 6, 24):
        sf = StatsForecast(
            models=[Naive(), SeasonalNaive(season_length=season_length)],
            freq="D",
        )
        fc = sf.forecast(h=h, df=df, level=levels, fitted=True)
        fv = sf.forecast_fitted_values()

        sf2 = StatsForecast(
            models=[Naive(), SeasonalNaive(season_length=season_length)],
            freq="D",
        )
        sf2.fit(df=df)
        pr = sf2.predict(h=h, level=levels)
        if not fc.equals(pr):
            raise AssertionError(f"fit/predict mismatch at h={h}")

        horizons[str(h)] = {
            "h": h,
            "fit_predict_equal": True,
            "forecast": _serialize_any_df(fc, "date"),
            "fitted_values": _serialize_any_df(fv, "date"),
        }

    partial_cases = [
        _partial_season_case(
            name="partial_5",
            n_obs=5,
            season_length=season_length,
            h=9,
            levels=levels,
        ),
        _partial_season_case(
            name="exact_12",
            n_obs=12,
            season_length=season_length,
            h=9,
            levels=levels,
        ),
    ]

    data = {
        "statsforecast_version": statsforecast.__version__,
        "utilsforecast_version": utilsforecast.__version__,
        "pandas_version": pd.__version__,
        "numpy_version": np.__version__,
        "full_panel": {
            "season_length": season_length,
            "levels": levels,
            "q_freq": "1D00:00:00",
            "kind": "date",
            "input": _serialize_table(df, "date"),
            "horizons": horizons,
        },
        "partial_season_cases": partial_cases,
    }
    out_path = OUT_DIR / "driver.json"
    with out_path.open("w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=2, allow_nan=False)
        fh.write("\n")
    return data


if __name__ == "__main__":
    gen_panel()
    gen_driver()
