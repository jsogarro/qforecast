#!/usr/bin/env python3
"""Generate reference fixtures for qforecast core tie-out tests.

Uses pinned utilsforecast/statsforecast/pandas/numpy (see requirements.lock) to
produce ground-truth JSON fixtures under test/reference/. Every reference
function is called with keyword arguments only.
"""
from __future__ import annotations

import json
import math
import os
import warnings
from dataclasses import dataclass
from functools import partial
from pathlib import Path
from typing import Any

import coreforecast
import mlforecast
import mlforecast.target_transforms as mlf_tt
import numpy as np
import pandas as pd
import pmdarima
import sktime
import statsforecast
import statsforecast.simulation as sf_sim
import utilsforecast
import utilsforecast.evaluation as uf_eval
import utilsforecast.feature_engineering as uf_fe
import utilsforecast.losses as uf_losses
import utilsforecast.preprocessing as uf_pre
import utilsforecast.processing as uf_proc
from mlforecast.grouped_array import GroupedArray as MlfGroupedArray
from pmdarima.model_selection import RollingForecastCV, SlidingWindowForecastCV
from sklearn.preprocessing import StandardScaler
from sktime.split import (
    CutoffSplitter,
    ExpandingWindowSplitter,
    SingleWindowSplitter,
    SlidingWindowSplitter,
)
from statsforecast import StatsForecast
from statsforecast.models import _TS, Naive, SeasonalNaive
from statsforecast.utils import ConformalIntervals

OUT_DIR = Path(os.environ.get("QFORECAST_FIXTURE_OUT_DIR") or Path(__file__).resolve().parent)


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
        elif c in ("ds", "cutoff"):
            data[c] = [_fmt_time(x, kind) for x in df[c].tolist()]
        elif c == "sample_id":
            data[c] = [int(x) for x in df[c].tolist()]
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


def _build_cv_ragged_df() -> pd.DataFrame:
    """Build 4 ragged series with varied start/end dates (lengths 36, 28, 24, 18)."""
    base_grid = pd.date_range(start="2020-01-01", periods=36, freq="D").tolist()
    specs = [
        ("s0", 0, 36, 20.0, 1.2),
        ("s1", 4, 28, 50.0, 0.9),
        ("s2", 12, 24, 15.0, 1.5),
        ("s3", 8, 18, 35.0, 0.7),
    ]
    rows: list[dict[str, Any]] = []
    for s_idx, (uid, start_off, length, base, amp) in enumerate(specs):
        for j in range(length):
            t = start_off + j
            val = (
                base
                + 0.15 * j
                + amp * math.sin(2.0 * math.pi * j / 4.0 + 0.4 * s_idx)
                + 0.3 * math.cos(2.0 * math.pi * j / 7.0 + 0.2 * s_idx)
            )
            rows.append({"unique_id": uid, "ds": base_grid[t], "y": float(val)})
    df = pd.DataFrame(rows)
    df["ds"] = pd.to_datetime(df["ds"])
    return df


@dataclass(frozen=True)
class _CvCaseSpec:
    name: str
    h: int
    n_windows: int | None
    step_size: int
    test_size: int | None
    input_size: int | None
    refit: bool | int
    level: list[int] | None
    fitted: bool


def _cv_splits_from_backtest(
    df: pd.DataFrame,
    n_windows: int,
    h: int,
    step_size: int,
    input_size: int | None,
) -> dict[str, list[Any]]:
    """Extract per-(id, window) split indices from utilsforecast.backtest_splits."""
    per_id_dates = {
        uid: grp["ds"].tolist() for uid, grp in df.groupby("unique_id", sort=True)
    }
    raw_rows: list[dict[str, Any]] = []
    splits = uf_proc.backtest_splits(
        df=df,
        n_windows=n_windows,
        h=h,
        id_col="unique_id",
        time_col="ds",
        freq="D",
        step_size=step_size,
        input_size=input_size,
    )
    for w_idx, (cutoffs, train_df, valid_df) in enumerate(splits):
        co_col = "ds" if "ds" in cutoffs else "cutoff"
        co_map = dict(
            zip(cutoffs["unique_id"].tolist(), cutoffs[co_col].tolist(), strict=True)
        )
        tr_grp = {uid: grp["ds"].tolist() for uid, grp in train_df.groupby("unique_id", sort=True)}
        va_grp = {uid: grp["ds"].tolist() for uid, grp in valid_df.groupby("unique_id", sort=True)}
        for uid in sorted(per_id_dates):
            ds_all = per_id_dates[uid]
            tr_ds = tr_grp[uid]
            va_ds = va_grp[uid]
            tr_start = ds_all.index(tr_ds[0])
            tr_end = ds_all.index(tr_ds[-1]) + 1
            va_start = ds_all.index(va_ds[0])
            va_end = ds_all.index(va_ds[-1]) + 1
            co_idx = ds_all.index(co_map[uid])
            if co_idx != tr_end - 1 or va_start != tr_end or va_end - va_start != h:
                raise AssertionError(f"Split invariant failed for {uid} window {w_idx}")
            raw_rows.append(
                {
                    "id": uid,
                    "window": w_idx,
                    "train_start": tr_start,
                    "train_end": tr_end,
                    "test_start": va_start,
                    "test_end": va_end,
                    "cutoff_idx": co_idx,
                    "cutoff": _fmt_time(co_map[uid], "date"),
                }
            )
    raw_rows.sort(key=lambda r: (r["id"], r["window"]))
    cols = ["id", "window", "train_start", "train_end", "test_start", "test_end", "cutoff_idx", "cutoff"]
    return {c: [r[c] for r in raw_rows] for c in cols}


def _cv_case(df: pd.DataFrame, season_length: int, spec: _CvCaseSpec) -> dict[str, Any]:
    sf = StatsForecast(
        models=[Naive(), SeasonalNaive(season_length=season_length)],
        freq="D",
    )
    cv_kwargs: dict[str, Any] = {
        "h": spec.h,
        "df": df,
        "step_size": spec.step_size,
        "input_size": spec.input_size,
        "level": spec.level,
        "fitted": spec.fitted,
        "refit": spec.refit,
    }
    if spec.test_size is not None:
        cv_kwargs["test_size"] = spec.test_size
        eff_n_windows = 1 + (spec.test_size - spec.h) // spec.step_size
    else:
        if spec.n_windows is None:
            raise ValueError(f"n_windows required when test_size is None ({spec.name})")
        cv_kwargs["n_windows"] = spec.n_windows
        eff_n_windows = spec.n_windows

    cv_df = sf.cross_validation(**cv_kwargs)
    splits = _cv_splits_from_backtest(
        df=df,
        n_windows=eff_n_windows,
        h=spec.h,
        step_size=spec.step_size,
        input_size=spec.input_size,
    )
    # Cross-check cutoffs against cv_df
    cv_cutoffs = (
        cv_df[["unique_id", "cutoff"]]
        .drop_duplicates()
        .sort_values(["unique_id", "cutoff"])
    )
    if [_fmt_time(x, "date") for x in cv_cutoffs["cutoff"].tolist()] != splits["cutoff"]:
        raise AssertionError(f"backtest_splits cutoff mismatch for {spec.name}")

    out: dict[str, Any] = {
        "name": spec.name,
        "h": spec.h,
        "n_windows": spec.n_windows,
        "step_size": spec.step_size,
        "test_size": spec.test_size,
        "input_size": spec.input_size,
        "refit": spec.refit,
        "level": spec.level,
        "fitted": spec.fitted,
        "splits": splits,
        "cv": _serialize_any_df(cv_df, "date"),
    }
    if spec.fitted:
        fv_df = sf.cross_validation_fitted_values()
        out["fitted_values"] = _serialize_any_df(fv_df, "date")
    return out


@dataclass(frozen=True)
class _StartCaseSpec:
    name: str
    n_obs: int
    h: int
    step_size: int
    initial: int | None
    input_size: int | None
    n_windows: int | None


def _start_anchored_case(
    spec: _StartCaseSpec,
    ref_splits: list[tuple[np.ndarray, np.ndarray]],
    sktime_splits: list[tuple[np.ndarray, np.ndarray]],
) -> dict[str, Any]:
    if len(ref_splits) != len(sktime_splits):
        raise AssertionError(f"Split count mismatch for {spec.name}")
    for (r_tr, r_te), (s_tr, s_te) in zip(ref_splits, sktime_splits, strict=True):
        if not (np.array_equal(r_tr, s_tr) and np.array_equal(r_te, s_te)):
            raise AssertionError(f"pmdarima/sktime mismatch for {spec.name}")

    dates = pd.date_range(start="2020-01-01", periods=spec.n_obs, freq="D").tolist()
    df = pd.DataFrame(
        {
            "unique_id": ["s0"] * spec.n_obs,
            "ds": dates,
            "y": [float(i + 1) for i in range(spec.n_obs)],
        }
    )
    rows = []
    for w_idx, (tr, te) in enumerate(ref_splits):
        tr_start = int(tr[0])
        tr_end = int(tr[-1]) + 1
        te_start = int(te[0])
        te_end = int(te[-1]) + 1
        co_idx = tr_end - 1
        rows.append(
            {
                "id": "s0",
                "window": w_idx,
                "train_start": tr_start,
                "train_end": tr_end,
                "test_start": te_start,
                "test_end": te_end,
                "cutoff_idx": co_idx,
                "cutoff": _fmt_time(dates[co_idx], "date"),
            }
        )
    cols = ["id", "window", "train_start", "train_end", "test_start", "test_end", "cutoff_idx", "cutoff"]
    return {
        "name": spec.name,
        "n": spec.n_obs,
        "h": spec.h,
        "step_size": spec.step_size,
        "initial": spec.initial,
        "input_size": spec.input_size,
        "n_windows": spec.n_windows,
        "kind": "date",
        "input": _serialize_table(df, "date"),
        "splits": {c: [r[c] for r in rows] for c in cols},
    }


def gen_cv() -> dict[str, Any]:
    """Generate reference fixtures for Wave C4 (temporal CV and backtesting)."""
    season_length = 4
    df = _build_cv_ragged_df()

    grid_specs = [
        _CvCaseSpec("single_expanding", h=1, n_windows=1, step_size=1, test_size=None, input_size=None, refit=True, level=[80, 95], fitted=True),
        _CvCaseSpec("overlap_expanding", h=2, n_windows=3, step_size=1, test_size=None, input_size=None, refit=True, level=[80, 95], fitted=True),
        _CvCaseSpec("contiguous_expanding", h=3, n_windows=3, step_size=3, test_size=None, input_size=None, refit=True, level=None, fitted=True),
        _CvCaseSpec("gapped_step_gt_h", h=2, n_windows=3, step_size=4, test_size=None, input_size=None, refit=True, level=[80], fitted=False),
        _CvCaseSpec("sliding_8", h=2, n_windows=3, step_size=2, test_size=None, input_size=8, refit=True, level=[80, 95], fitted=True),
        _CvCaseSpec("sliding_10_h3", h=3, n_windows=4, step_size=2, test_size=None, input_size=10, refit=True, level=None, fitted=True),
        _CvCaseSpec("sliding_clamped_14", h=2, n_windows=3, step_size=2, test_size=None, input_size=14, refit=True, level=None, fitted=True),
        _CvCaseSpec("test_size_expanding", h=2, n_windows=None, step_size=2, test_size=6, input_size=None, refit=True, level=[80, 95], fitted=False),
        _CvCaseSpec("test_size_sliding", h=3, n_windows=None, step_size=3, test_size=9, input_size=8, refit=True, level=None, fitted=False),
        _CvCaseSpec("refit_false", h=2, n_windows=4, step_size=2, test_size=None, input_size=None, refit=False, level=[80, 95], fitted=True),
        _CvCaseSpec("refit_2_five_windows", h=2, n_windows=5, step_size=2, test_size=None, input_size=None, refit=2, level=[80], fitted=True),
        _CvCaseSpec("refit_2_sliding_8", h=2, n_windows=4, step_size=2, test_size=None, input_size=8, refit=2, level=None, fitted=True),
    ]
    grid_cases = [_cv_case(df, season_length, spec) for spec in grid_specs]

    y14 = np.arange(14, dtype=float)
    y19 = np.arange(19, dtype=float)
    start_cases = [
        _start_anchored_case(
            spec=_StartCaseSpec(
                name="pmd_rolling_n14",
                n_obs=14,
                h=2,
                step_size=3,
                initial=5,
                input_size=None,
                n_windows=None,
            ),
            ref_splits=list(RollingForecastCV(h=2, step=3, initial=5).split(y=y14)),
            sktime_splits=list(
                ExpandingWindowSplitter(fh=[1, 2], initial_window=5, step_length=3).split(y=y14)
            ),
        ),
        _start_anchored_case(
            spec=_StartCaseSpec(
                name="pmd_sliding_n14",
                n_obs=14,
                h=2,
                step_size=3,
                initial=5,
                input_size=5,
                n_windows=None,
            ),
            ref_splits=list(SlidingWindowForecastCV(h=2, step=3, window_size=5).split(y=y14)),
            sktime_splits=list(
                SlidingWindowSplitter(fh=[1, 2], window_length=5, step_length=3).split(y=y14)
            ),
        ),
        _start_anchored_case(
            spec=_StartCaseSpec(
                name="pmd_rolling_n19_rem",
                n_obs=19,
                h=3,
                step_size=4,
                initial=6,
                input_size=None,
                n_windows=None,
            ),
            ref_splits=list(RollingForecastCV(h=3, step=4, initial=6).split(y=y19)),
            sktime_splits=list(
                ExpandingWindowSplitter(fh=[1, 2, 3], initial_window=6, step_length=4).split(y=y19)
            ),
        ),
        _start_anchored_case(
            spec=_StartCaseSpec(
                name="pmd_sliding_n19_rem",
                n_obs=19,
                h=3,
                step_size=4,
                initial=6,
                input_size=6,
                n_windows=None,
            ),
            ref_splits=list(SlidingWindowForecastCV(h=3, step=4, window_size=6).split(y=y19)),
            sktime_splits=list(
                SlidingWindowSplitter(fh=[1, 2, 3], window_length=6, step_length=4).split(y=y19)
            ),
        ),
        _start_anchored_case(
            spec=_StartCaseSpec(
                name="sktime_single_window",
                n_obs=14,
                h=2,
                step_size=1,
                initial=None,
                input_size=5,
                n_windows=1,
            ),
            ref_splits=list(SingleWindowSplitter(fh=[1, 2], window_length=5).split(y=y14)),
            sktime_splits=list(SingleWindowSplitter(fh=[1, 2], window_length=5).split(y=y14)),
        ),
        _start_anchored_case(
            spec=_StartCaseSpec(
                name="sktime_cutoff_splitter",
                n_obs=14,
                h=2,
                step_size=3,
                initial=5,
                input_size=5,
                n_windows=None,
            ),
            ref_splits=list(
                CutoffSplitter(cutoffs=np.array([4, 7, 10]), fh=[1, 2], window_length=5).split(y=y14)
            ),
            sktime_splits=list(
                SlidingWindowSplitter(fh=[1, 2], window_length=5, step_length=3).split(y=y14)
            ),
        ),
    ]

    data = {
        "statsforecast_version": statsforecast.__version__,
        "utilsforecast_version": utilsforecast.__version__,
        "pmdarima_version": pmdarima.__version__,
        "sktime_version": sktime.__version__,
        "pandas_version": pd.__version__,
        "numpy_version": np.__version__,
        "panel": {
            "season_length": season_length,
            "q_freq": "1D00:00:00",
            "kind": "date",
            "input": _serialize_table(df, "date"),
        },
        "grid_cases": grid_cases,
        "start_anchored_cases": start_cases,
    }
    out_path = OUT_DIR / "cv.json"
    with out_path.open("w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=2, allow_nan=False)
        fh.write("\n")
    return data


class _LinearDriftStub(_TS):
    """Core-only _TS twin without analytic intervals for conformal fixtures."""

    def __init__(
        self,
        alias: str = "LinearDriftStub",
        prediction_intervals: ConformalIntervals | None = None,
    ) -> None:
        self.alias = alias
        self.prediction_intervals = prediction_intervals

    def fit(self, y: np.ndarray, X: np.ndarray | None = None) -> _LinearDriftStub:
        arr = np.asarray(y, dtype=np.float64)
        slope = float((arr[-1] - arr[0]) / (len(arr) - 1)) if len(arr) > 1 else 0.0
        self.model_ = {"last": float(arr[-1]), "slope": slope}
        self._store_cs(y=arr, X=X)
        return self

    def predict(
        self,
        h: int,
        level: list[int | float] | None = None,
        **_kwargs: Any,
    ) -> dict[str, np.ndarray]:
        steps = np.arange(1, h + 1, dtype=np.float64)
        res: dict[str, np.ndarray] = {
            "mean": self.model_["last"] + self.model_["slope"] * steps
        }
        if level is None:
            return res
        sorted_level = sorted(level)
        if self.prediction_intervals is not None:
            return self._add_predict_conformal_intervals(res, sorted_level)
        raise ValueError("LinearDriftStub does not support analytic intervals")

    def forecast(
        self,
        y: np.ndarray,
        h: int,
        level: list[int | float] | None = None,
        **kwargs: Any,
    ) -> dict[str, np.ndarray]:
        x_hist = kwargs.get("X")
        arr = np.asarray(y, dtype=np.float64)
        slope = float((arr[-1] - arr[0]) / (len(arr) - 1)) if len(arr) > 1 else 0.0
        steps = np.arange(1, h + 1, dtype=np.float64)
        res: dict[str, np.ndarray] = {"mean": arr[-1] + slope * steps}
        if level is None:
            return res
        sorted_level = sorted(level)
        if self.prediction_intervals is not None:
            return self._add_conformal_intervals(fcst=res, y=arr, X=x_hist, level=sorted_level)
        raise ValueError("LinearDriftStub does not support analytic intervals")


def _build_conformal_ragged_df() -> pd.DataFrame:
    """Build 4 ragged series (lengths 48, 42, 36, 30) for conformal fixtures."""
    base_grid = pd.date_range(start="2020-01-01", periods=48, freq="D").tolist()
    specs = [
        ("s0", 0, 48, 25.0, 0.22, 2.4),
        ("s1", 6, 42, 40.0, -0.14, 1.8),
        ("s2", 12, 36, 15.0, 0.31, 3.1),
        ("s3", 10, 30, 60.0, 0.08, 1.5),
    ]
    rows: list[dict[str, Any]] = []
    for s_idx, (uid, start_off, length, base, trend, amp) in enumerate(specs):
        for j in range(length):
            t = start_off + j
            val = (
                base
                + trend * j
                + amp * math.sin(2.0 * math.pi * j / 12.0 + 0.5 * s_idx)
                + 0.7 * math.cos(2.0 * math.pi * j / 5.0 + 0.3 * s_idx)
            )
            rows.append({"unique_id": uid, "ds": base_grid[t], "y": float(val)})
    df = pd.DataFrame(rows)
    df["ds"] = pd.to_datetime(df["ds"])
    return df


def _build_series_df(uid: str, n_obs: int) -> pd.DataFrame:
    dates = pd.date_range(start="2020-01-01", periods=n_obs, freq="D").tolist()
    vals = [
        20.0
        + 0.25 * i
        + 2.2 * math.sin(2.0 * math.pi * i / 7.0)
        + 0.8 * math.cos(2.0 * math.pi * i / 4.0)
        for i in range(n_obs)
    ]
    df = pd.DataFrame({"unique_id": [uid] * n_obs, "ds": dates, "y": vals})
    df["ds"] = pd.to_datetime(df["ds"])
    return df


def _conformal_forecast_cases(
    df_panel: pd.DataFrame,
    season_length: int,
    h: int,
    levels: list[int],
) -> list[dict[str, Any]]:
    cases: list[dict[str, Any]] = []
    uids = sorted(df_panel["unique_id"].unique().tolist())
    for method in ("conformal_distribution", "conformal_error"):
        for n_windows in (2, 5):
            pi = ConformalIntervals(n_windows=n_windows, h=h, method=method)
            sf_fc = StatsForecast(
                models=[
                    Naive(),
                    SeasonalNaive(season_length=season_length),
                    _LinearDriftStub(),
                ],
                freq="D",
            )
            fc = sf_fc.forecast(h=h, df=df_panel, level=levels, prediction_intervals=pi)

            sf_fp = StatsForecast(
                models=[
                    Naive(),
                    SeasonalNaive(season_length=season_length),
                    _LinearDriftStub(),
                ],
                freq="D",
            )
            sf_fp.fit(df=df_panel, prediction_intervals=pi)
            pr = sf_fp.predict(h=h, level=levels)
            if not fc.equals(pr):
                raise AssertionError(
                    f"fit+predict mismatch for method={method}, n_windows={n_windows}"
                )

            cs_by_model: dict[str, dict[str, list[list[float | None]]]] = {}
            for m_idx, alias in enumerate(("Naive", "SeasonalNaive", "LinearDriftStub")):
                cs_by_model[alias] = {
                    uid: [
                        [_fmt_float(v) for v in row]
                        for row in sf_fp.fitted_[u_idx, m_idx]._cs.tolist()
                    ]
                    for u_idx, uid in enumerate(uids)
                }

            cases.append(
                {
                    "name": f"{method}_w{n_windows}",
                    "method": method,
                    "n_windows": n_windows,
                    "h": h,
                    "levels": levels,
                    "fit_predict_equal": True,
                    "forecast": _serialize_any_df(fc, "date"),
                    "conformity_scores": cs_by_model,
                }
            )
    return cases


def _conformal_short_cases(df_short: pd.DataFrame, h: int) -> list[dict[str, Any]]:
    cases: list[dict[str, Any]] = []
    for method in ("conformal_distribution", "conformal_error"):
        pi_short = ConformalIntervals(n_windows=5, h=h, method=method)
        sf_short = StatsForecast(models=[Naive(), _LinearDriftStub()], freq="D")
        with warnings.catch_warnings(record=True) as caught:
            warnings.simplefilter("always")
            fc_short = sf_short.forecast(
                h=h,
                df=df_short,
                level=[80, 95],
                prediction_intervals=pi_short,
            )
        warn_msgs = [str(w.message) for w in caught]
        if not any("16" in msg for msg in warn_msgs):
            raise AssertionError(f"Expected warning mentioning 16 samples, got {warn_msgs}")
        cases.append(
            {
                "name": f"short_warn_{method}",
                "method": method,
                "n_windows": 5,
                "effective_windows": 2,
                "h": h,
                "levels": [80, 95],
                "warnings": warn_msgs,
                "forecast": _serialize_any_df(fc_short, "date"),
            }
        )
    return cases


def _conformal_cv_cases(df40: pd.DataFrame, season_length: int) -> list[dict[str, Any]]:
    cases: list[dict[str, Any]] = []
    for method in ("conformal_distribution", "conformal_error"):
        pi_cv = ConformalIntervals(n_windows=2, h=3, method=method)
        sf_cv = StatsForecast(
            models=[
                Naive(),
                SeasonalNaive(season_length=season_length),
                _LinearDriftStub(),
            ],
            freq="D",
        )
        cv_df = sf_cv.cross_validation(
            h=3,
            df=df40,
            n_windows=2,
            level=[80],
            prediction_intervals=pi_cv,
        )
        cases.append(
            {
                "name": f"cv40_{method}",
                "method": method,
                "h": 3,
                "n_windows": 2,
                "step_size": 1,
                "refit": True,
                "conformal_n_windows": 2,
                "conformal_h": 3,
                "levels": [80],
                "models": ["Naive", "SeasonalNaive", "LinearDriftStub"],
                "cv": _serialize_any_df(cv_df, "date"),
            }
        )

    for refit_val, tag in ((False, "refit_false"), (2, "refit_2")):
        pi_rf = ConformalIntervals(n_windows=2, h=3, method="conformal_error")
        sf_rf = StatsForecast(
            models=[Naive(), SeasonalNaive(season_length=season_length)],
            freq="D",
        )
        cv_rf = sf_rf.cross_validation(
            h=3,
            df=df40,
            n_windows=3,
            step_size=3,
            refit=refit_val,
            level=[80, 95],
            prediction_intervals=pi_rf,
        )
        cases.append(
            {
                "name": f"cv40_{tag}",
                "method": "conformal_error",
                "h": 3,
                "n_windows": 3,
                "step_size": 3,
                "refit": refit_val,
                "conformal_n_windows": 2,
                "conformal_h": 3,
                "levels": [80, 95],
                "models": ["Naive", "SeasonalNaive"],
                "cv": _serialize_any_df(cv_rf, "date"),
            }
        )
    return cases


def _capture_value_error(fn: Any) -> dict[str, str]:
    try:
        fn()
    except ValueError as exc:
        return {"type": type(exc).__name__, "message": str(exc)}
    raise AssertionError("Expected ValueError was not raised")


def _conformal_exceptions(df40: pd.DataFrame) -> dict[str, Any]:
    df10 = _build_series_df("s0", 10)
    df6 = _build_series_df("s0", 6)
    return {
        "cv_too_short_10": {
            "n": 10,
            "h": 3,
            "n_windows": 2,
            "conformal_n_windows": 2,
            "conformal_h": 3,
            "levels": [80],
            "min_samples": 11,
            "input": _serialize_table(df10, "date"),
            "error": _capture_value_error(
                lambda: StatsForecast(models=[Naive()], freq="D").cross_validation(
                    h=3,
                    df=df10,
                    n_windows=2,
                    level=[80],
                    prediction_intervals=ConformalIntervals(n_windows=2, h=3),
                )
            ),
        },
        "cv_no_level": {
            "h": 3,
            "n_windows": 2,
            "conformal_n_windows": 2,
            "conformal_h": 3,
            "error": _capture_value_error(
                lambda: StatsForecast(models=[Naive()], freq="D").cross_validation(
                    h=3,
                    df=df40,
                    n_windows=2,
                    prediction_intervals=ConformalIntervals(n_windows=2, h=3),
                )
            ),
        },
        "forecast_too_short_6": {
            "n": 6,
            "h": 3,
            "conformal_n_windows": 2,
            "conformal_h": 3,
            "levels": [80],
            "min_samples": 7,
            "input": _serialize_table(df6, "date"),
            "error": _capture_value_error(
                lambda: StatsForecast(models=[Naive()], freq="D").forecast(
                    h=3,
                    df=df6,
                    level=[80],
                    prediction_intervals=ConformalIntervals(n_windows=2, h=3),
                )
            ),
        },
        "forecast_no_level": {
            "h": 3,
            "conformal_n_windows": 2,
            "conformal_h": 3,
            "error": _capture_value_error(
                lambda: StatsForecast(models=[Naive()], freq="D").forecast(
                    h=3,
                    df=df40,
                    prediction_intervals=ConformalIntervals(n_windows=2, h=3),
                )
            ),
        },
        "n_windows_lt_2": {
            "n_windows": 1,
            "h": 3,
            "error": _capture_value_error(lambda: ConformalIntervals(n_windows=1, h=3)),
        },
    }


def gen_conformal() -> dict[str, Any]:
    """Generate reference fixtures for Wave C5 (conformal prediction intervals)."""
    season_length = 12
    h = 3
    levels = [80, 90, 95]
    df_panel = _build_conformal_ragged_df()
    df_short = _build_series_df("s_short", 8)
    df40 = _build_series_df("s0", 40)

    q_x = [3.5, 1.2, 7.8, 2.4, 5.1, 0.9]
    q_ps = [0.0, 0.025, 0.05, 0.1, 0.5, 0.8, 0.9, 0.95, 0.975, 1.0]
    quantile_check = {
        "x": q_x,
        "ps": q_ps,
        "expected": [float(v) for v in np.quantile(np.array(q_x, dtype=float), q_ps).tolist()],
    }

    data = {
        "statsforecast_version": statsforecast.__version__,
        "utilsforecast_version": utilsforecast.__version__,
        "pandas_version": pd.__version__,
        "numpy_version": np.__version__,
        "quantile_check": quantile_check,
        "panel": {
            "season_length": season_length,
            "q_freq": "1D00:00:00",
            "kind": "date",
            "input": _serialize_table(df_panel, "date"),
        },
        "forecast_cases": _conformal_forecast_cases(df_panel, season_length, h, levels),
        "short_warning": {
            "kind": "date",
            "input": _serialize_table(df_short, "date"),
            "cases": _conformal_short_cases(df_short, h),
        },
        "cv40": {
            "season_length": season_length,
            "kind": "date",
            "input": _serialize_table(df40, "date"),
            "cases": _conformal_cv_cases(df40, season_length),
        },
        "exceptions": _conformal_exceptions(df40),
    }
    out_path = OUT_DIR / "conformal.json"
    with out_path.open("w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=2, allow_nan=False)
        fh.write("\n")
    return data


def _local_scaler_fixture(
    name: str,
    tfm: Any,
    df_train: pd.DataFrame,
    df_upd: pd.DataFrame,
) -> dict[str, Any]:
    uids = sorted(df_train["unique_id"].unique().tolist())
    tr_arrs = [
        df_train.loc[df_train["unique_id"] == u, "y"].to_numpy(dtype=np.float64)
        for u in uids
    ]
    tr_indptr = np.cumsum([0] + [len(a) for a in tr_arrs]).astype(np.int32)
    ga_tr = MlfGroupedArray(data=np.concatenate(tr_arrs), indptr=tr_indptr)
    ga_out = tfm.fit_transform(ga=ga_tr)
    ga_inv = tfm.inverse_transform(ga=ga_out)

    upd_arrs = [
        df_upd.loc[df_upd["unique_id"] == u, "y"].to_numpy(dtype=np.float64)
        for u in uids
    ]
    upd_indptr = np.cumsum([0] + [len(a) for a in upd_arrs]).astype(np.int32)
    ga_upd_out = tfm.update(
        ga=MlfGroupedArray(data=np.concatenate(upd_arrs), indptr=upd_indptr)
    )

    stats = tfm.scaler_.stats_
    return {
        "name": name,
        "stats": {
            u: [_fmt_float(stats[i, 0]), _fmt_float(stats[i, 1])]
            for i, u in enumerate(uids)
        },
        "transformed": [_fmt_float(v) for v in ga_out.data.tolist()],
        "inverse": [_fmt_float(v) for v in ga_inv.data.tolist()],
        "updated": [_fmt_float(v) for v in ga_upd_out.data.tolist()],
    }


def _diff_fixture(
    name: str,
    lags: list[int],
    df_train: pd.DataFrame,
    df_upd: pd.DataFrame,
    fc_vals: dict[str, list[float]],
) -> dict[str, Any]:
    uids = sorted(df_train["unique_id"].unique().tolist())
    tr_arrs = [
        df_train.loc[df_train["unique_id"] == u, "y"].to_numpy(dtype=np.float64)
        for u in uids
    ]
    tr_indptr = np.cumsum([0] + [len(a) for a in tr_arrs]).astype(np.int32)
    ga_tr = MlfGroupedArray(data=np.concatenate(tr_arrs), indptr=tr_indptr)
    tfm = mlf_tt.Differences(differences=lags)
    tfm.store_fitted = True
    ga_out = tfm.fit_transform(ga=ga_tr)
    ga_fit_inv = tfm.inverse_transform_fitted(ga=ga_out)

    fc_arrs = [np.asarray(fc_vals[u], dtype=np.float64) for u in uids]
    fc_indptr = np.cumsum([0] + [len(a) for a in fc_arrs]).astype(np.int32)
    ga_fc_inv = tfm.inverse_transform(
        ga=MlfGroupedArray(data=np.concatenate(fc_arrs), indptr=fc_indptr)
    )

    upd_arrs = [
        df_upd.loc[df_upd["unique_id"] == u, "y"].to_numpy(dtype=np.float64)
        for u in uids
    ]
    upd_indptr = np.cumsum([0] + [len(a) for a in upd_arrs]).astype(np.int32)
    ga_upd = tfm.update(
        ga=MlfGroupedArray(data=np.concatenate(upd_arrs), indptr=upd_indptr)
    )
    ga_fc_inv_after = tfm.inverse_transform(
        ga=MlfGroupedArray(data=np.concatenate(fc_arrs), indptr=fc_indptr)
    )
    return {
        "name": name,
        "lags": lags,
        "transformed": [_fmt_float(v) for v in ga_out.data.tolist()],
        "inverse_fitted": [_fmt_float(v) for v in ga_fit_inv.data.tolist()],
        "forecast_in": fc_vals,
        "forecast_inverse": [_fmt_float(v) for v in ga_fc_inv.data.tolist()],
        "updated": [_fmt_float(v) for v in ga_upd.data.tolist()],
        "forecast_inverse_after_update": [
            _fmt_float(v) for v in ga_fc_inv_after.data.tolist()
        ],
    }


def _gen_local_transforms_section() -> dict[str, Any]:
    rows_tr: list[dict[str, Any]] = []
    rows_upd: list[dict[str, Any]] = []
    series_tr = {
        "s0": [10.0, 13.0, 15.0, 20.0, 22.0, 27.0, 31.0, 38.0, 41.0, 46.0, 52.0, 60.0],
        "s1": [5.0, 8.0, 12.0, 15.0, 21.0, 24.0, 30.0, 33.0, 40.0],
        "s2": [7.5, 7.5, 7.5, 7.5, 7.5, 7.5],
        "s3": [1.0, 2.0, 2.0, 2.0, 100.0],
    }
    series_upd = {
        "s0": [64.0, 70.0],
        "s1": [44.0, 49.0],
        "s2": [7.5, 9.5],
        "s3": [50.0, 2.0],
    }
    for uid, vals in series_tr.items():
        dates = pd.date_range(start="2020-01-01", periods=len(vals) + 2, freq="D")
        for i, v in enumerate(vals):
            rows_tr.append({"unique_id": uid, "ds": dates[i], "y": v})
        for j, v in enumerate(series_upd[uid]):
            rows_upd.append({"unique_id": uid, "ds": dates[len(vals) + j], "y": v})
    df_tr = pd.DataFrame(rows_tr)
    df_upd = pd.DataFrame(rows_upd)

    scalers = [
        _local_scaler_fixture("standard", mlf_tt.LocalStandardScaler(), df_tr, df_upd),
        _local_scaler_fixture("minmax", mlf_tt.LocalMinMaxScaler(), df_tr, df_upd),
        _local_scaler_fixture("robust_iqr", mlf_tt.LocalRobustScaler(scale="iqr"), df_tr, df_upd),
        _local_scaler_fixture("robust_mad", mlf_tt.LocalRobustScaler(scale="mad"), df_tr, df_upd),
    ]

    df_diff_tr = df_tr[df_tr["unique_id"].isin(["s0", "s1"])].reset_index(drop=True)
    df_diff_upd = df_upd[df_upd["unique_id"].isin(["s0", "s1"])].reset_index(drop=True)
    fc_vals = {
        "s0": [1.0, 2.0, 0.5, -1.0, 3.0, 0.0],
        "s1": [2.0, 1.0, 0.0, -0.5, 1.5, 0.5],
    }
    diffs = [
        _diff_fixture("diff_1", [1], df_diff_tr, df_diff_upd, fc_vals),
        _diff_fixture("diff_1_4", [1, 4], df_diff_tr, df_diff_upd, fc_vals),
    ]

    # Compound: Differences([1, 4]) followed by LocalStandardScaler()
    uids_d = ["s0", "s1"]
    tr_arrs = [
        df_diff_tr.loc[df_diff_tr["unique_id"] == u, "y"].to_numpy(dtype=np.float64)
        for u in uids_d
    ]
    tr_indptr = np.cumsum([0] + [len(a) for a in tr_arrs]).astype(np.int32)
    ga_c = MlfGroupedArray(data=np.concatenate(tr_arrs), indptr=tr_indptr)
    t_diff = mlf_tt.Differences(differences=[1, 4])
    t_std = mlf_tt.LocalStandardScaler()
    ga_c1 = t_diff.fit_transform(ga=ga_c)
    ga_c2 = t_std.fit_transform(ga=ga_c1)
    fc_arrs = [np.asarray(fc_vals[u], dtype=np.float64) for u in uids_d]
    fc_indptr = np.cumsum([0] + [len(a) for a in fc_arrs]).astype(np.int32)
    ga_fc = MlfGroupedArray(data=np.concatenate(fc_arrs), indptr=fc_indptr)
    ga_fc_inv = t_diff.inverse_transform(ga=t_std.inverse_transform(ga=ga_fc))

    return {
        "kind": "date",
        "train": _serialize_table(df_tr, "date"),
        "update": _serialize_table(df_upd, "date"),
        "diff_train": _serialize_table(df_diff_tr, "date"),
        "diff_update": _serialize_table(df_diff_upd, "date"),
        "scalers": scalers,
        "diffs": diffs,
        "compound_diff_standard": {
            "lags": [1, 4],
            "transformed": [_fmt_float(v) for v in ga_c2.data.tolist()],
            "forecast_in": fc_vals,
            "forecast_inverse": [_fmt_float(v) for v in ga_fc_inv.data.tolist()],
        },
    }


def _gen_global_transform_section() -> dict[str, Any]:
    series_tr = {
        "g0": [1.0, 2.0, 3.0, 4.0, 5.0],
        "g1": [10.0, 20.0, 30.0, 40.0],
        "g2": [1000.0, 2000.0, 3000.0, 4000.0, 5000.0, 6000.0],
    }
    series_upd = {
        "g0": [6.0, 7.0],
        "g1": [50.0, 60.0],
        "g2": [7000.0, 8000.0],
    }
    rows_tr: list[dict[str, Any]] = []
    rows_upd: list[dict[str, Any]] = []
    for uid, vals in series_tr.items():
        dates = pd.date_range(start="2020-01-01", periods=len(vals) + 2, freq="D")
        for i, v in enumerate(vals):
            rows_tr.append({"unique_id": uid, "ds": dates[i], "y": v})
        for j, v in enumerate(series_upd[uid]):
            rows_upd.append({"unique_id": uid, "ds": dates[len(vals) + j], "y": v})
    df_tr = pd.DataFrame(rows_tr)
    df_upd = pd.DataFrame(rows_upd)

    gst = mlf_tt.GlobalSklearnTransformer(transformer=StandardScaler())
    gst.set_column_names(id_col="unique_id", time_col="ds", target_col="y")
    df_tr_out = gst.fit_transform(df=df_tr)
    df_upd_out = gst.update(df=df_upd)

    df_fc = pd.DataFrame(
        {
            "unique_id": ["g0", "g0", "g1", "g1", "g2", "g2"],
            "ds": pd.to_datetime(
                [
                    "2020-01-06",
                    "2020-01-07",
                    "2020-01-05",
                    "2020-01-06",
                    "2020-01-07",
                    "2020-01-08",
                ]
            ),
            "m1": [-0.5, -0.4, 0.0, 0.1, 1.5, 2.0],
            "m2": [-0.6, -0.3, -0.1, 0.2, 1.2, 1.8],
        }
    )
    df_fc_inv = gst.inverse_transform(df=df_fc)

    return {
        "kind": "date",
        "train": _serialize_table(df_tr, "date"),
        "update": _serialize_table(df_upd, "date"),
        "pooled_mean": _fmt_float(gst.transformer_.mean_[0]),
        "pooled_scale": _fmt_float(gst.transformer_.scale_[0]),
        "transformed": _serialize_table(df_tr_out, "date"),
        "updated": _serialize_table(df_upd_out, "date"),
        "forecast_in": _serialize_any_df(df_fc, "date"),
        "forecast_inverse": _serialize_any_df(df_fc_inv, "date"),
    }


def _gen_features_section() -> dict[str, Any]:
    # 1. Ragged daily panel (lengths 5 and 3)
    df_rag = pd.DataFrame(
        {
            "unique_id": ["a"] * 5 + ["b"] * 3,
            "ds": list(pd.date_range(start="2020-01-01", periods=5, freq="D"))
            + list(pd.date_range(start="2020-01-03", periods=3, freq="D")),
            "y": [1.0, 2.0, 3.0, 4.0, 5.0, 10.0, 20.0, 30.0],
            "x1": [100.0, 101.0, 102.0, 103.0, 104.0, 200.0, 201.0, 202.0],
            "x2": [1.5, 2.5, 3.5, 4.5, 5.5, 10.5, 11.5, 12.5],
        }
    )
    df_unsorted = df_rag.iloc[[5, 2, 0, 7, 1, 6, 4, 3]].reset_index(drop=True)

    f_tr, f_fut = uf_fe.fourier(
        df=df_rag, freq="D", season_length=7, k=2, h=2, id_col="unique_id", time_col="ds"
    )
    f_tr0, _ = uf_fe.fourier(
        df=df_rag, freq="D", season_length=7, k=2, h=0, id_col="unique_id", time_col="ds"
    )
    f_un_tr, f_un_fut = uf_fe.fourier(
        df=df_unsorted, freq="D", season_length=7, k=2, h=2, id_col="unique_id", time_col="ds"
    )

    # 144-row + 50-row panel for float32 intermediate precision check
    df_144 = pd.DataFrame(
        {
            "unique_id": ["s0"] * 144 + ["s1"] * 50,
            "ds": list(pd.date_range(start="2020-01-01", periods=144, freq="D"))
            + list(pd.date_range(start="2020-02-01", periods=50, freq="D")),
            "y": [float(i) for i in range(194)],
        }
    )
    f144_tr, f144_fut = uf_fe.fourier(
        df=df_144, freq="D", season_length=12, k=3, h=12, id_col="unique_id", time_col="ds"
    )

    # Integer-indexed panel for fourier + future_exog_to_historic
    df_int = pd.DataFrame(
        {
            "unique_id": ["i0"] * 5 + ["i1"] * 3,
            "ds": [10, 12, 14, 16, 18, 12, 14, 16],
            "y": [1.0, 2.0, 3.0, 4.0, 5.0, 8.0, 9.0, 10.0],
            "x1": [11.0, 12.0, 13.0, 14.0, 15.0, 21.0, 22.0, 23.0],
        }
    )
    fi_tr, fi_fut = uf_fe.fourier(
        df=df_int, freq=2, season_length=4, k=2, h=3, id_col="unique_id", time_col="ds"
    )
    fe_int_tr, fe_int_fut = uf_fe.future_exog_to_historic(
        df=df_int, freq=2, features=["x1"], h=2, id_col="unique_id", time_col="ds"
    )

    # Trend
    t_tr, t_fut = uf_fe.trend(
        df=df_rag, freq="D", h=2, id_col="unique_id", time_col="ds"
    )
    t_tr0, _ = uf_fe.trend(
        df=df_rag, freq="D", h=0, id_col="unique_id", time_col="ds"
    )
    t_un_tr, t_un_fut = uf_fe.trend(
        df=df_unsorted, freq="D", h=2, id_col="unique_id", time_col="ds"
    )

    # Time features: tricky timestamps (leap year, ISO week boundaries, hourly)
    df_ts = pd.DataFrame(
        {
            "unique_id": ["a"] * 6,
            "ds": pd.to_datetime(
                [
                    "2019-12-30 00:00:00",
                    "2020-01-01 06:30:15",
                    "2020-02-29 12:00:00",
                    "2020-03-31 18:45:30",
                    "2020-12-31 23:59:59",
                    "2021-01-01 01:02:03",
                ]
            ),
            "y": [1.0, 2.0, 3.0, 4.0, 5.0, 6.0],
        }
    )
    ts_feat_names = [
        "year",
        "month",
        "day",
        "dayofweek",
        "weekday",
        "dayofyear",
        "quarter",
        "week",
        "hour",
        "minute",
        "second",
    ]
    tf_ts_tr, tf_ts_fut = uf_fe.time_features(
        df=df_ts,
        freq="h",
        features=ts_feat_names,
        h=3,
        id_col="unique_id",
        time_col="ds",
    )

    date_feat_names = ["year", "month", "day", "dayofweek", "dayofyear", "quarter", "week"]
    tf_d_tr, tf_d_fut = uf_fe.time_features(
        df=df_rag,
        freq="D",
        features=date_feat_names,
        h=2,
        id_col="unique_id",
        time_col="ds",
    )

    # future_exog_to_historic: daily (with gap in b) and monthly month-end
    df_gap = pd.DataFrame(
        {
            "unique_id": ["a"] * 5 + ["b"] * 3,
            "ds": [
                *pd.date_range(start="2020-01-01", periods=5, freq="D"),
                pd.Timestamp("2020-01-01"),
                pd.Timestamp("2020-01-02"),
                pd.Timestamp("2020-01-04"),
            ],
            "y": [1.0, 2.0, 3.0, 4.0, 5.0, 10.0, 20.0, 40.0],
            "x1": [100.0, 101.0, 102.0, 103.0, 104.0, 200.0, 201.0, 203.0],
            "x2": [1.5, 2.5, 3.5, 4.5, 5.5, 10.5, 11.5, 13.5],
        }
    )
    fe_d_tr, fe_d_fut = uf_fe.future_exog_to_historic(
        df=df_gap, freq="D", features=["x1", "x2"], h=2, id_col="unique_id", time_col="ds"
    )
    df_me = pd.DataFrame(
        {
            "unique_id": ["m0"] * 4,
            "ds": pd.date_range(start="2020-01-31", periods=4, freq="ME"),
            "y": [10.0, 20.0, 30.0, 40.0],
            "x1": [1.0, 2.0, 3.0, 4.0],
        }
    )
    fe_me_tr, fe_me_fut = uf_fe.future_exog_to_historic(
        df=df_me, freq="ME", features=["x1"], h=2, id_col="unique_id", time_col="ds"
    )

    # pipeline (utilsforecast.feature_engineering.pipeline -> .fc.features)
    pipe_steps = [
        partial(uf_fe.future_exog_to_historic, features=["x1"]),
        partial(uf_fe.fourier, season_length=7, k=2),
        uf_fe.trend,
        partial(uf_fe.time_features, features=["dayofweek", "month"]),
    ]
    p_tr, p_fut = uf_fe.pipeline(
        df=df_rag, features=pipe_steps, freq="D", h=2, id_col="unique_id", time_col="ds"
    )
    p_tr0, _ = uf_fe.pipeline(
        df=df_rag,
        features=[
            partial(uf_fe.fourier, season_length=7, k=1),
            uf_fe.trend,
            partial(uf_fe.time_features, features=["dayofweek"]),
        ],
        freq="D",
        h=0,
        id_col="unique_id",
        time_col="ds",
    )

    return {
        "ragged_daily": {
            "kind": "date",
            "q_freq": "1D00:00:00",
            "input": _serialize_table(df_rag, "date", extra_cols=["x1", "x2"]),
            "unsorted_input": _serialize_table(df_unsorted, "date", extra_cols=["x1", "x2"]),
            "fourier_h2": {
                "season_length": 7,
                "k": 2,
                "h": 2,
                "df": _serialize_any_df(f_tr, "date"),
                "future": _serialize_any_df(f_fut, "date"),
            },
            "fourier_h0": {
                "season_length": 7,
                "k": 2,
                "h": 0,
                "df": _serialize_any_df(f_tr0, "date"),
            },
            "fourier_unsorted_h2": {
                "season_length": 7,
                "k": 2,
                "h": 2,
                "df": _serialize_any_df(f_un_tr, "date"),
                "future": _serialize_any_df(f_un_fut, "date"),
            },
            "trend_h2": {
                "h": 2,
                "df": _serialize_any_df(t_tr, "date"),
                "future": _serialize_any_df(t_fut, "date"),
            },
            "trend_h0": {
                "h": 0,
                "df": _serialize_any_df(t_tr0, "date"),
            },
            "trend_unsorted_h2": {
                "h": 2,
                "df": _serialize_any_df(t_un_tr, "date"),
                "future": _serialize_any_df(t_un_fut, "date"),
            },
            "time_features_date_h2": {
                "features": date_feat_names,
                "h": 2,
                "df": _serialize_any_df(tf_d_tr, "date"),
                "future": _serialize_any_df(tf_d_fut, "date"),
            },
            "pipeline_h2": {
                "h": 2,
                "df": _serialize_any_df(p_tr, "date"),
                "future": _serialize_any_df(p_fut, "date"),
            },
            "pipeline_h0": {
                "h": 0,
                "df": _serialize_any_df(p_tr0, "date"),
            },
        },
        "fourier_144": {
            "kind": "date",
            "q_freq": "1D00:00:00",
            "season_length": 12,
            "k": 3,
            "h": 12,
            "input": _serialize_table(df_144, "date"),
            "df": _serialize_any_df(f144_tr, "date"),
            "future": _serialize_any_df(f144_fut, "date"),
        },
        "integer": {
            "kind": "int",
            "q_freq": 2,
            "input": _serialize_table(df_int, "int", extra_cols=["x1"]),
            "fourier_h3": {
                "season_length": 4,
                "k": 2,
                "h": 3,
                "df": _serialize_any_df(fi_tr, "int"),
                "future": _serialize_any_df(fi_fut, "int"),
            },
            "future_exog_h2": {
                "features": ["x1"],
                "h": 2,
                "df": _serialize_any_df(fe_int_tr, "int"),
                "future": _serialize_any_df(fe_int_fut, "int"),
            },
        },
        "time_features_ts": {
            "kind": "timestamp",
            "q_freq": "0D01:00:00",
            "features": ts_feat_names,
            "h": 3,
            "input": _serialize_table(df_ts, "timestamp"),
            "df": _serialize_any_df(tf_ts_tr, "timestamp"),
            "future": _serialize_any_df(tf_ts_fut, "timestamp"),
        },
        "future_exog_gap": {
            "kind": "date",
            "q_freq": "1D00:00:00",
            "features": ["x1", "x2"],
            "h": 2,
            "input": _serialize_table(df_gap, "date", extra_cols=["x1", "x2"]),
            "df": _serialize_any_df(fe_d_tr, "date"),
            "future": _serialize_any_df(fe_d_fut, "date"),
        },
        "future_exog_month_end": {
            "kind": "date",
            "q_freq": "month",
            "features": ["x1"],
            "h": 2,
            "input": _serialize_table(df_me, "date", extra_cols=["x1"]),
            "df": _serialize_any_df(fe_me_tr, "date"),
            "future": _serialize_any_df(fe_me_fut, "date"),
        },
    }


def gen_transform() -> dict[str, Any]:
    """Generate reference fixtures for Wave C7a (transforms, pipeline, features)."""
    data = {
        "utilsforecast_version": utilsforecast.__version__,
        "mlforecast_version": mlforecast.__version__,
        "coreforecast_version": coreforecast.__version__,
        "pandas_version": pd.__version__,
        "numpy_version": np.__version__,
        "local_transforms": _gen_local_transforms_section(),
        "global_transform": _gen_global_transform_section(),
        "features": _gen_features_section(),
    }
    out_path = OUT_DIR / "transform.json"
    with out_path.open("w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=2, allow_nan=False)
        fh.write("\n")
    return data


def _build_sim_ragged_df() -> pd.DataFrame:
    """Build 4 ragged daily series (lengths 36, 28, 20, 15) for simulation."""
    base_grid = pd.date_range(start="2020-01-01", periods=36, freq="D").tolist()
    specs = [
        ("s0", 0, 36, 20.0, 1.4),
        ("s1", 4, 28, 50.0, 2.1),
        ("s2", 12, 20, 12.0, 0.8),
        ("s3", 21, 15, 35.0, 1.6),
    ]
    rows: list[dict[str, Any]] = []
    for s_idx, (uid, start_off, length, base, amp) in enumerate(specs):
        for j in range(length):
            t = start_off + j
            val = (
                base
                + 0.12 * j
                + amp * math.sin(2.0 * math.pi * j / 4.0 + 0.35 * s_idx)
                + 0.45 * math.cos(2.0 * math.pi * j / 7.0 + 0.25 * s_idx)
            )
            rows.append({"unique_id": uid, "ds": base_grid[t], "y": float(val)})
    df = pd.DataFrame(rows)
    df["ds"] = pd.to_datetime(df["ds"])
    return df


@dataclass(frozen=True)
class _SimCaseSpec:
    name: str
    season_length: int
    h: int
    n_paths: int
    seed: int
    error_distribution: str = "normal"
    error_params: dict[str, Any] | None = None


def _simulate_case(df: pd.DataFrame, spec: _SimCaseSpec) -> dict[str, Any]:
    uids = sorted(df["unique_id"].unique().tolist())
    n_groups = len(uids)

    # Record per-series seeds following statsforecast GroupedArray.simulate
    np.random.seed(spec.seed)
    group_seeds = [int(x) for x in np.random.randint(0, 2**31, size=n_groups).tolist()]

    model_names = ["Naive", "SeasonalNaive"]
    captured: list[list[list[float]]] = []
    orig_sample_errors = sf_sim.sample_errors

    def _wrapped_sample_errors(*args: Any, **kwargs: Any) -> np.ndarray:
        arr = orig_sample_errors(*args, **kwargs)
        captured.append([[float(v) for v in row] for row in np.asarray(arr, dtype=float)])
        return arr

    sf_sim.sample_errors = _wrapped_sample_errors
    try:
        with warnings.catch_warnings():
            warnings.simplefilter("ignore")
            sf = StatsForecast(
                models=[Naive(), SeasonalNaive(season_length=spec.season_length)],
                freq="D",
            )
            sim_df = sf.simulate(
                h=spec.h,
                df=df,
                n_paths=spec.n_paths,
                seed=spec.seed,
                error_distribution=spec.error_distribution,
                error_params=spec.error_params,
            )
    finally:
        sf_sim.sample_errors = orig_sample_errors

    expected_calls = len(model_names) * n_groups
    if len(captured) != expected_calls:
        raise AssertionError(
            f"Expected {expected_calls} sample_errors calls for {spec.name}, got {len(captured)}"
        )

    draws_by_model: dict[str, dict[str, list[list[float]]]] = {}
    idx = 0
    for m_name in model_names:
        draws_by_model[m_name] = {}
        for uid in uids:
            draws_by_model[m_name][uid] = captured[idx]
            idx += 1

    return {
        "name": spec.name,
        "season_length": spec.season_length,
        "h": spec.h,
        "n_paths": spec.n_paths,
        "seed": spec.seed,
        "group_seeds": group_seeds,
        "error_distribution": spec.error_distribution,
        "q_freq": "1D00:00:00",
        "kind": "date",
        "input": _serialize_table(df, "date"),
        "draws": draws_by_model,
        "simulated": _serialize_any_df(sim_df, "date"),
    }


def gen_simulate() -> dict[str, Any]:
    """Generate reference fixtures for Wave C8 (simulation, scale, benchmarks)."""
    df_panel = _build_sim_ragged_df()
    df_short = pd.DataFrame(
        {
            "unique_id": ["p5"] * 5 + ["e12"] * 12 + ["f16"] * 16,
            "ds": (
                pd.date_range(start="2020-01-01", periods=5, freq="D").tolist()
                + pd.date_range(start="2020-01-01", periods=12, freq="D").tolist()
                + pd.date_range(start="2020-01-01", periods=16, freq="D").tolist()
            ),
            "y": (
                [float(i + 1) + 0.1 * (i % 3) for i in range(5)]
                + [float(i + 1) + 0.1 * (i % 3) for i in range(12)]
                + [10.0 + 0.2 * i + math.sin(2.0 * math.pi * i / 12.0) for i in range(16)]
            ),
        }
    )
    df_short["ds"] = pd.to_datetime(df_short["ds"])

    cases = [
        _simulate_case(
            df_panel,
            _SimCaseSpec(
                name="normal_multi_h12",
                season_length=4,
                h=12,
                n_paths=5,
                seed=42,
                error_distribution="normal",
            ),
        ),
        _simulate_case(
            df_short,
            _SimCaseSpec(
                name="normal_partial_and_exact_m12",
                season_length=12,
                h=9,
                n_paths=4,
                seed=99,
                error_distribution="normal",
            ),
        ),
        _simulate_case(
            df_panel,
            _SimCaseSpec(
                name="bootstrap_multi_h8",
                season_length=4,
                h=8,
                n_paths=6,
                seed=123,
                error_distribution="bootstrap",
            ),
        ),
        _simulate_case(
            df_panel,
            _SimCaseSpec(
                name="single_path_h1",
                season_length=4,
                h=1,
                n_paths=1,
                seed=7,
                error_distribution="normal",
            ),
        ),
    ]

    # Moment check series for default-path 2,000-path statistical test
    df_stat = df_panel[df_panel["unique_id"] == "s0"].reset_index(drop=True)
    y_stat = df_stat["y"].to_numpy(dtype=float)
    m_stat = 4
    h_stat = 8
    nv_mod = Naive().fit(y=y_stat)
    sn_mod = SeasonalNaive(season_length=m_stat).fit(y=y_stat)
    nv_sigma = float(nv_mod.model_["sigma"])
    sn_sigma = float(sn_mod.model_["sigma"])
    nv_mean = [float(y_stat[-1])] * h_stat
    nv_var = [float((k + 1) * (nv_sigma**2)) for k in range(h_stat)]
    sn_last = y_stat[-m_stat:].tolist()
    sn_mean = [float(sn_last[k % m_stat]) for k in range(h_stat)]
    sn_var = [float((1 + k // m_stat) * (sn_sigma**2)) for k in range(h_stat)]

    data = {
        "statsforecast_version": statsforecast.__version__,
        "utilsforecast_version": utilsforecast.__version__,
        "pandas_version": pd.__version__,
        "numpy_version": np.__version__,
        "cases": cases,
        "statistical_moments": {
            "season_length": m_stat,
            "h": h_stat,
            "n_paths": 2000,
            "kind": "date",
            "input": _serialize_table(df_stat, "date"),
            "Naive": {"sigma": nv_sigma, "mean": nv_mean, "var": nv_var},
            "SeasonalNaive": {"sigma": sn_sigma, "mean": sn_mean, "var": sn_var},
        },
    }
    out_path = OUT_DIR / "simulate.json"
    with out_path.open("w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=2, allow_nan=False)
        fh.write("\n")
    return data


def _fmt_metric_val(val: Any) -> float | str | None:
    if pd.isna(val):
        return None
    fval = float(val)
    if math.isnan(fval):
        return None
    if math.isinf(fval):
        return "inf" if fval > 0 else "-inf"
    return fval


def _serialize_loss_df(df: pd.DataFrame, models: list[str]) -> dict[str, Any]:
    out: dict[str, Any] = {"id": [str(x) for x in df["unique_id"].tolist()]}
    if "cutoff" in df.columns:
        out["cutoff"] = [int(x) for x in df["cutoff"].tolist()]
    for m in models:
        out[m] = [_fmt_metric_val(x) for x in df[m].tolist()]
    return out


def _serialize_eval_df(df: pd.DataFrame, models: list[str]) -> dict[str, Any]:
    out: dict[str, Any] = {}
    if "unique_id" in df.columns:
        out["id"] = [str(x) for x in df["unique_id"].tolist()]
    if "cutoff" in df.columns:
        out["cutoff"] = [int(x) for x in df["cutoff"].tolist()]
    out["metric"] = [str(x) for x in df["metric"].tolist()]
    for m in models:
        out[m] = [_fmt_metric_val(x) for x in df[m].tolist()]
    return out


def _build_metrics_dfs() -> tuple[pd.DataFrame, pd.DataFrame, list[str], list[str]]:
    rng = np.random.default_rng(20261227)
    uids = [f"s{i}" for i in range(5)]
    models = ["m0", "m1", "m2"]
    horizon = 24
    train_len = 36
    train_rows: list[dict[str, Any]] = []
    eval_rows: list[dict[str, Any]] = []
    for s_idx, uid in enumerate(uids):
        base = 12.0 + 5.0 * s_idx
        for t in range(train_len):
            seas = 3.0 * math.sin(2.0 * math.pi * t / 12.0)
            y_tr = max(0.5, base + 0.15 * t + seas + float(rng.normal(0.0, 0.6)))
            train_rows.append({"unique_id": uid, "ds": t, "y": round(y_tr, 6)})
        for h in range(horizon):
            t = train_len + h
            seas = 3.0 * math.sin(2.0 * math.pi * t / 12.0)
            y_val = round(
                max(0.5, base + 0.15 * t + seas + float(rng.normal(0.0, 0.8))), 6
            )
            if (s_idx == 1 and h in (2, 9, 17)) or (s_idx == 3 and h in (0, 12)):
                y_val = 0.0
            row: dict[str, Any] = {"unique_id": uid, "ds": t, "y": y_val}
            for m_idx, m in enumerate(models):
                bias_shift = (-0.6, 0.4, 0.15 * (s_idx - 2))[m_idx]
                pred = round(
                    max(
                        0.25,
                        y_val + bias_shift + float(rng.normal(0.0, 0.7 + 0.25 * m_idx)),
                    ),
                    6,
                )
                if s_idx == 1 and h == 2 and m_idx == 0:
                    pred = 0.0
                row[m] = pred
                spread = 1.2 + 0.35 * m_idx + 0.05 * h
                row[f"{m}_q10"] = round(pred - 1.28 * spread, 6)
                row[f"{m}_q50"] = round(pred + 0.05 * (m_idx - 1), 6)
                row[f"{m}_q90"] = round(pred + 1.28 * spread, 6)
                row[f"{m}-lo-80"] = round(pred - 1.28155 * spread, 6)
                row[f"{m}-hi-80"] = round(pred + 1.28155 * spread, 6)
                row[f"{m}-lo-95"] = round(pred - 1.95996 * spread, 6)
                row[f"{m}-hi-95"] = round(pred + 1.95996 * spread, 6)
            eval_rows.append(row)
    return pd.DataFrame(train_rows), pd.DataFrame(eval_rows), uids, models


@dataclass(frozen=True)
class _MetricsCtx:
    train_df: pd.DataFrame
    eval_df: pd.DataFrame
    eval_driver_df: pd.DataFrame
    tweedie_df: pd.DataFrame
    tweedie_pos_df: pd.DataFrame
    cv_df: pd.DataFrame
    cv_train_df: pd.DataFrame
    custom_weights: pd.DataFrame
    models: list[str]
    levels: list[int]
    quantiles: np.ndarray


def _metrics_losses_dict(ctx: _MetricsCtx) -> dict[str, Any]:
    eval_df = ctx.eval_df
    train_df = ctx.train_df
    tweedie_df = ctx.tweedie_df
    tweedie_pos_df = ctx.tweedie_pos_df
    models = ctx.models
    quantiles = ctx.quantiles
    q_map_10 = {m: f"{m}_q10" for m in models}
    q_map_50 = {m: f"{m}_q50" for m in models}
    q_map_90 = {m: f"{m}_q90" for m in models}
    mq_map = {m: [f"{m}_q10", f"{m}_q50", f"{m}_q90"] for m in models}
    return {
        "mae": _serialize_loss_df(uf_losses.mae(df=eval_df, models=models), models),
        "mse": _serialize_loss_df(uf_losses.mse(df=eval_df, models=models), models),
        "rmse": _serialize_loss_df(uf_losses.rmse(df=eval_df, models=models), models),
        "bias": _serialize_loss_df(uf_losses.bias(df=eval_df, models=models), models),
        "cfe": _serialize_loss_df(uf_losses.cfe(df=eval_df, models=models), models),
        "pis": _serialize_loss_df(uf_losses.pis(df=eval_df, models=models), models),
        "spis": _serialize_loss_df(
            uf_losses.spis(df=eval_df, models=models, train_df=train_df), models
        ),
        "linex_pos": _serialize_loss_df(
            uf_losses.linex(df=eval_df, models=models, a=0.5), models
        ),
        "linex_neg": _serialize_loss_df(
            uf_losses.linex(df=eval_df, models=models, a=-0.3), models
        ),
        "mape": _serialize_loss_df(uf_losses.mape(df=eval_df, models=models), models),
        "smape": _serialize_loss_df(uf_losses.smape(df=eval_df, models=models), models),
        "nd": _serialize_loss_df(uf_losses.nd(df=eval_df, models=models), models),
        "wape": _serialize_loss_df(uf_losses.wape(df=eval_df, models=models), models),
        "mase_1": _serialize_loss_df(
            uf_losses.mase(df=eval_df, models=models, seasonality=1, train_df=train_df),
            models,
        ),
        "mase_12": _serialize_loss_df(
            uf_losses.mase(df=eval_df, models=models, seasonality=12, train_df=train_df),
            models,
        ),
        "rmae_m0": _serialize_loss_df(
            uf_losses.rmae(df=eval_df, models=models, baseline="m0"), models
        ),
        "msse_1": _serialize_loss_df(
            uf_losses.msse(df=eval_df, models=models, seasonality=1, train_df=train_df),
            models,
        ),
        "msse_12": _serialize_loss_df(
            uf_losses.msse(df=eval_df, models=models, seasonality=12, train_df=train_df),
            models,
        ),
        "rmsse_1": _serialize_loss_df(
            uf_losses.rmsse(df=eval_df, models=models, seasonality=1, train_df=train_df),
            models,
        ),
        "rmsse_12": _serialize_loss_df(
            uf_losses.rmsse(
                df=eval_df, models=models, seasonality=12, train_df=train_df
            ),
            models,
        ),
        "quantile_loss_01": _serialize_loss_df(
            uf_losses.quantile_loss(df=eval_df, models=q_map_10, q=0.1), models
        ),
        "quantile_loss_05": _serialize_loss_df(
            uf_losses.quantile_loss(df=eval_df, models=q_map_50, q=0.5), models
        ),
        "quantile_loss_09": _serialize_loss_df(
            uf_losses.quantile_loss(df=eval_df, models=q_map_90, q=0.9), models
        ),
        "scaled_quantile_loss_01_m1": _serialize_loss_df(
            uf_losses.scaled_quantile_loss(
                df=eval_df, models=q_map_10, seasonality=1, train_df=train_df, q=0.1
            ),
            models,
        ),
        "scaled_quantile_loss_09_m12": _serialize_loss_df(
            uf_losses.scaled_quantile_loss(
                df=eval_df, models=q_map_90, seasonality=12, train_df=train_df, q=0.9
            ),
            models,
        ),
        "mqloss": _serialize_loss_df(
            uf_losses.mqloss(df=eval_df, models=mq_map, quantiles=quantiles), models
        ),
        "scaled_mqloss_1": _serialize_loss_df(
            uf_losses.scaled_mqloss(
                df=eval_df,
                models=mq_map,
                quantiles=quantiles,
                seasonality=1,
                train_df=train_df,
            ),
            models,
        ),
        "scaled_mqloss_12": _serialize_loss_df(
            uf_losses.scaled_mqloss(
                df=eval_df,
                models=mq_map,
                quantiles=quantiles,
                seasonality=12,
                train_df=train_df,
            ),
            models,
        ),
        "scaled_crps": _serialize_loss_df(
            uf_losses.scaled_crps(df=eval_df, models=mq_map, quantiles=quantiles),
            models,
        ),
        "coverage_80": _serialize_loss_df(
            uf_losses.coverage(df=eval_df, models=models, level=80), models
        ),
        "coverage_95": _serialize_loss_df(
            uf_losses.coverage(df=eval_df, models=models, level=95), models
        ),
        "calibration_01": _serialize_loss_df(
            uf_losses.calibration(df=eval_df, models=q_map_10), models
        ),
        "calibration_09": _serialize_loss_df(
            uf_losses.calibration(df=eval_df, models=q_map_90), models
        ),
        "winkler_80": _serialize_loss_df(
            uf_losses.winkler_score(df=eval_df, models=models, level=80), models
        ),
        "winkler_95": _serialize_loss_df(
            uf_losses.winkler_score(df=eval_df, models=models, level=95), models
        ),
        "tweedie_0": _serialize_loss_df(
            uf_losses.tweedie_deviance(df=tweedie_df, models=models, power=0.0), models
        ),
        "tweedie_05": _serialize_loss_df(
            uf_losses.tweedie_deviance(df=tweedie_df, models=models, power=0.5), models
        ),
        "tweedie_1": _serialize_loss_df(
            uf_losses.tweedie_deviance(df=tweedie_df, models=models, power=1.0), models
        ),
        "tweedie_15": _serialize_loss_df(
            uf_losses.tweedie_deviance(df=tweedie_df, models=models, power=1.5), models
        ),
        "tweedie_2": _serialize_loss_df(
            uf_losses.tweedie_deviance(df=tweedie_pos_df, models=models, power=2.0),
            models,
        ),
        "tweedie_25": _serialize_loss_df(
            uf_losses.tweedie_deviance(df=tweedie_pos_df, models=models, power=2.5),
            models,
        ),
    }


def _metrics_evaluate_and_edges(
    ctx: _MetricsCtx,
) -> tuple[dict[str, Any], dict[str, Any]]:
    eval_driver_df = ctx.eval_driver_df
    train_df = ctx.train_df
    cv_df = ctx.cv_df
    cv_train_df = ctx.cv_train_df
    custom_weights = ctx.custom_weights
    models = ctx.models
    levels = ctx.levels
    quantiles = ctx.quantiles
    driver_metrics = [
        uf_losses.mae,
        uf_losses.rmse,
        uf_losses.smape,
        uf_losses.spis,
        partial(uf_losses.mase, seasonality=12),
        partial(uf_losses.rmae, baseline="m0"),
        uf_losses.quantile_loss,
        partial(uf_losses.scaled_quantile_loss, seasonality=12),
        uf_losses.mqloss,
        partial(uf_losses.scaled_mqloss, seasonality=12),
        uf_losses.scaled_crps,
        uf_losses.coverage,
        uf_losses.calibration,
        uf_losses.winkler_score,
    ]
    cv_metrics = [
        uf_losses.mae,
        uf_losses.spis,
        partial(uf_losses.mase, seasonality=12),
        uf_losses.scaled_crps,
        uf_losses.winkler_score,
    ]
    eval_out = {
        "per_id": _serialize_eval_df(
            uf_eval.evaluate(
                df=eval_driver_df,
                metrics=driver_metrics,
                models=models,
                train_df=train_df,
                level=levels,
            ),
            models,
        ),
        "agg_mean": _serialize_eval_df(
            uf_eval.evaluate(
                df=eval_driver_df,
                metrics=driver_metrics,
                models=models,
                train_df=train_df,
                level=levels,
                agg_fn="mean",
            ),
            models,
        ),
        "agg_median": _serialize_eval_df(
            uf_eval.evaluate(
                df=eval_driver_df,
                metrics=driver_metrics,
                models=models,
                train_df=train_df,
                level=levels,
                agg_fn="median",
            ),
            models,
        ),
        "agg_weighted_auto": _serialize_eval_df(
            uf_eval.evaluate(
                df=eval_driver_df,
                metrics=[uf_losses.mae, uf_losses.smape, uf_losses.scaled_crps],
                models=models,
                level=levels,
                agg_fn="weighted_mean",
                weights="auto",
            ),
            models,
        ),
        "agg_weighted_custom": _serialize_eval_df(
            uf_eval.evaluate(
                df=eval_driver_df,
                metrics=[uf_losses.mae, uf_losses.smape, uf_losses.scaled_crps],
                models=models,
                level=levels,
                agg_fn="weighted_mean",
                weights=custom_weights,
            ),
            models,
        ),
        "cv_per_id": _serialize_eval_df(
            uf_eval.evaluate(
                df=cv_df,
                metrics=cv_metrics,
                models=models,
                train_df=cv_train_df,
                level=levels,
            ),
            models,
        ),
        "cv_agg_mean": _serialize_eval_df(
            uf_eval.evaluate(
                df=cv_df,
                metrics=cv_metrics,
                models=models,
                train_df=cv_train_df,
                level=levels,
                agg_fn="mean",
            ),
            models,
        ),
    }
    df_cross = pd.DataFrame(
        {
            "unique_id": ["e0", "e0", "e0"],
            "ds": [0, 1, 2],
            "y": [5.0, 1.0, 9.0],
            "m0-lo-80": [8.0, 6.0, 7.0],
            "m0-hi-80": [2.0, 4.0, 3.0],
        }
    )
    winkler_cross = uf_losses.winkler_score(df=df_cross, models=["m0"], level=80)
    df_zero_crps = pd.DataFrame(
        {
            "unique_id": ["e0", "e0", "e0"],
            "ds": [0, 1, 2],
            "y": [0.0, 0.0, 0.0],
            "m0_q10": [-1.0, -2.0, -0.5],
            "m0_q50": [0.5, 0.0, 1.0],
            "m0_q90": [1.5, 2.0, 2.5],
        }
    )
    crps_all_zero = uf_losses.scaled_crps(
        df=df_zero_crps,
        models={"m0": ["m0_q10", "m0_q50", "m0_q90"]},
        quantiles=quantiles,
    )
    edges_out = {
        "winkler_crossing": {
            "y": df_cross["y"].tolist(),
            "lo": df_cross["m0-lo-80"].tolist(),
            "hi": df_cross["m0-hi-80"].tolist(),
            "level": 80,
            "expected": float(winkler_cross["m0"].iloc[0]),
        },
        "scaled_crps_all_zero": {
            "y": df_zero_crps["y"].tolist(),
            "YQ": [
                df_zero_crps["m0_q10"].tolist(),
                df_zero_crps["m0_q50"].tolist(),
                df_zero_crps["m0_q90"].tolist(),
            ],
            "quantiles": quantiles.tolist(),
            "expected": float(crps_all_zero["m0"].iloc[0]),
        },
    }
    return eval_out, edges_out


def gen_metrics() -> dict[str, Any]:
    """Generate Wave C2 fixtures for all 25 utilsforecast losses and evaluate."""
    train_df, eval_df, uids, models = _build_metrics_dfs()
    train_len = 36
    quantiles = np.array([0.1, 0.5, 0.9], dtype=float)
    levels = [80, 95]

    tweedie_df = eval_df[["unique_id", "ds", "y", *models]].copy()
    for m in models:
        tweedie_df[m] = tweedie_df[m].clip(lower=0.25)
    tweedie_pos_df = tweedie_df.copy()
    tweedie_pos_df["y"] = tweedie_pos_df["y"].clip(lower=0.25)

    int_cols = [
        f"{m}-{side}-{lvl}" for m in models for side in ("lo", "hi") for lvl in levels
    ]
    eval_driver_df = eval_df[["unique_id", "ds", "y", *models, *int_cols]].copy()
    custom_weights = pd.DataFrame(
        {"unique_id": uids, "weight": [1.0, 2.5, 0.5, 3.0, 1.5]}
    )
    cv_df = eval_driver_df.copy()
    cv_df["cutoff"] = np.where(
        cv_df["ds"] < train_len + 12, train_len - 1, train_len + 11
    )
    cv_train_df = pd.concat(
        [train_df, eval_df[eval_df["ds"] < train_len + 12][["unique_id", "ds", "y"]]],
        ignore_index=True,
    )
    cv_scaled_crps = uf_losses.scaled_crps(
        df=cv_df,
        models={
            m: [f"{m}-lo-95", f"{m}-lo-80", f"{m}-hi-80", f"{m}-hi-95"] for m in models
        },
        quantiles=np.array([0.025, 0.1, 0.9, 0.975]),
    )
    ctx = _MetricsCtx(
        train_df=train_df,
        eval_df=eval_df,
        eval_driver_df=eval_driver_df,
        tweedie_df=tweedie_df,
        tweedie_pos_df=tweedie_pos_df,
        cv_df=cv_df,
        cv_train_df=cv_train_df,
        custom_weights=custom_weights,
        models=models,
        levels=levels,
        quantiles=quantiles,
    )
    losses_out = _metrics_losses_dict(ctx)
    eval_out, edges_out = _metrics_evaluate_and_edges(ctx)
    eval_extra = [c for c in eval_df.columns if c not in ("unique_id", "ds", "y")]
    data = {
        "utilsforecast_version": utilsforecast.__version__,
        "pandas_version": pd.__version__,
        "numpy_version": np.__version__,
        "models": models,
        "quantiles": quantiles.tolist(),
        "levels": levels,
        "train": _serialize_table(train_df, "int"),
        "eval": _serialize_table(eval_df, "int", extra_cols=eval_extra),
        "tweedie": _serialize_table(tweedie_df, "int", extra_cols=models),
        "tweedie_pos": _serialize_table(tweedie_pos_df, "int", extra_cols=models),
        "cv_train": _serialize_table(cv_train_df, "int"),
        "cv": _serialize_table(
            cv_df, "int", extra_cols=["cutoff", *models, *int_cols]
        ),
        "custom_weights": {
            "id": custom_weights["unique_id"].tolist(),
            "weight": custom_weights["weight"].tolist(),
        },
        "losses": losses_out,
        "cv_scaled_crps": _serialize_loss_df(cv_scaled_crps, models),
        "evaluate": eval_out,
        "edges": edges_out,
    }
    out_path = OUT_DIR / "metrics.json"
    with out_path.open("w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=2, allow_nan=False)
        fh.write("\n")
    return data


if __name__ == "__main__":
    gen_panel()
    gen_metrics()
    gen_driver()
    gen_cv()
    gen_conformal()
    gen_transform()
    gen_simulate()
