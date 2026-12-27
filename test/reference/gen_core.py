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
import pmdarima
import sktime
import statsforecast
import utilsforecast
import utilsforecast.preprocessing as uf_pre
import utilsforecast.processing as uf_proc
from pmdarima.model_selection import RollingForecastCV, SlidingWindowForecastCV
from sktime.split import (
    CutoffSplitter,
    ExpandingWindowSplitter,
    SingleWindowSplitter,
    SlidingWindowSplitter,
)
from statsforecast import StatsForecast
from statsforecast.models import _TS, Naive, SeasonalNaive
from statsforecast.utils import ConformalIntervals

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
        elif c in ("ds", "cutoff"):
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


if __name__ == "__main__":
    gen_panel()
    gen_driver()
    gen_cv()
    gen_conformal()
