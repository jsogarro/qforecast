#!/usr/bin/env python3
"""Generate reference fixtures for qforecast.sf tie-out tests.

Uses pinned statsforecast/utilsforecast/pandas/numpy (see requirements.lock)
to produce ground-truth JSON fixtures under test/reference/. Every reference
function is called with keyword arguments only.
"""
from __future__ import annotations

import json
import math
import os
import warnings
from pathlib import Path
from typing import Any
from unittest.mock import patch

import numpy as np
import pandas as pd
import scipy
import statsforecast
import utilsforecast
from statsforecast import StatsForecast, _lib, garch
from statsforecast.models import (
    ADIDA,
    ARCH,
    GARCH,
    IMAPA,
    TSB,
    ConstantModel,
    CrostonClassic,
    CrostonOptimized,
    CrostonSBA,
    HistoricAverage,
    Naive,
    NaNModel,
    RandomWalkWithDrift,
    SeasonalExponentialSmoothing,
    SeasonalExponentialSmoothingOptimized,
    SeasonalNaive,
    SeasonalWindowAverage,
    SimpleExponentialSmoothing,
    SimpleExponentialSmoothingOptimized,
    WindowAverage,
    ZeroModel,
    _chunk_sums,
    _demand,
    _intervals,
    _optimized_ses_forecast,
)
from statsforecast.utils import ConformalIntervals

OUT_DIR = Path(os.environ.get("QFORECAST_FIXTURE_OUT_DIR") or Path(__file__).resolve().parent)
_EXACT_EXCEPTION: tuple[type[BaseException], ...] = (Exception,)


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


def _fmt_vec(arr: np.ndarray) -> list[float | None]:
    return [_fmt_float(x) for x in np.asarray(arr, dtype=float).tolist()]


def _serialize_table(df: pd.DataFrame, kind: str) -> dict[str, list[Any]]:
    return {
        "id": [str(x) for x in df["unique_id"].tolist()],
        "ds": [_fmt_time(x, kind) for x in df["ds"].tolist()],
        "y": [_fmt_float(x) for x in df["y"].tolist()],
    }


def _serialize_any_df(df: pd.DataFrame, kind: str) -> dict[str, Any]:
    cols = [str(c) for c in df.columns]
    data: dict[str, list[Any]] = {}
    for col in cols:
        if col == "unique_id":
            data[col] = [str(x) for x in df[col].tolist()]
        elif col in ("ds", "cutoff"):
            data[col] = [_fmt_time(x, kind) for x in df[col].tolist()]
        else:
            data[col] = [_fmt_float(x) for x in df[col].tolist()]
    return {"cols": cols, "data": data}


def _shared_series() -> dict[str, dict[str, Any]]:
    """Deterministic shared fixture series for qforecast.sf waves."""
    rng = np.random.default_rng(20261226)

    t144 = np.arange(144, dtype=float)
    y_trend_144 = (
        100.0
        + 0.45 * t144
        + 12.0 * np.sin(2.0 * np.pi * t144 / 12.0)
        + 4.0 * np.cos(2.0 * np.pi * t144 / 6.0)
        + rng.normal(loc=0.0, scale=2.5, size=144)
    )

    t20 = np.arange(20, dtype=float)
    y_short_20 = (
        25.0
        + 0.8 * t20
        + 3.0 * np.sin(2.0 * np.pi * t20 / 4.0)
        + rng.normal(loc=0.0, scale=0.9, size=20)
    )

    y_const_30 = np.full(30, 42.0, dtype=float)
    y_len_4 = np.array([10.0, 13.5, 11.0, 16.0], dtype=float)
    y_len_2 = np.array([5.0, 9.0], dtype=float)
    y_part_nan = np.array([1.0, np.nan, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0], dtype=float)

    return {
        "trend_seasonal_144": {
            "y": y_trend_144,
            "ds": pd.date_range(start="2010-01-01", periods=144, freq="MS").tolist(),
            "py_freq": "MS",
            "q_freq": "month",
            "kind": "date",
        },
        "short_20": {
            "y": y_short_20,
            "ds": pd.date_range(start="2020-01-01", periods=20, freq="D").tolist(),
            "py_freq": "D",
            "q_freq": "1D00:00:00",
            "kind": "date",
        },
        "constant_30": {
            "y": y_const_30,
            "ds": pd.date_range(start="2020-01-01", periods=30, freq="D").tolist(),
            "py_freq": "D",
            "q_freq": "1D00:00:00",
            "kind": "date",
        },
        "len_4": {
            "y": y_len_4,
            "ds": pd.date_range(start="2020-01-01", periods=4, freq="D").tolist(),
            "py_freq": "D",
            "q_freq": "1D00:00:00",
            "kind": "date",
        },
        "len_2": {
            "y": y_len_2,
            "ds": pd.date_range(start="2020-01-01", periods=2, freq="D").tolist(),
            "py_freq": "D",
            "q_freq": "1D00:00:00",
            "kind": "date",
        },
        "part_nan_8": {
            "y": y_part_nan,
            "ds": pd.date_range(start="2020-01-01", periods=8, freq="D").tolist(),
            "py_freq": "D",
            "q_freq": "1D00:00:00",
            "kind": "date",
        },
    }


def _run_analytic_model(
    model: Any,
    y: np.ndarray,
    h: int,
    levels: list[int],
    include_fitted: bool = True,
) -> dict[str, Any]:
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        fc = model.forecast(y=y, h=h, level=levels, fitted=include_fitted)
        model.fit(y=y)
        pr = model.predict(h=h, level=levels)

    # Confirm fit+predict matches forecast on mean and interval bounds
    if not np.allclose(fc["mean"], pr["mean"], rtol=0.0, atol=1e-12, equal_nan=True):
        raise AssertionError(f"fit+predict mean mismatch for {model.alias}")
    for lv in levels:
        for side in ("lo", "hi"):
            key = f"{side}-{lv}"
            if not np.allclose(fc[key], pr[key], rtol=0.0, atol=1e-12, equal_nan=True):
                raise AssertionError(f"fit+predict {key} mismatch for {model.alias}")

    out: dict[str, Any] = {
        "mean": _fmt_vec(fc["mean"]),
        "lo": {str(lv): _fmt_vec(fc[f"lo-{lv}"]) for lv in levels},
        "hi": {str(lv): _fmt_vec(fc[f"hi-{lv}"]) for lv in levels},
    }
    if include_fitted:
        out["fitted"] = _fmt_vec(fc["fitted"])
        out["fitted_lo"] = {str(lv): _fmt_vec(fc[f"fitted-lo-{lv}"]) for lv in levels}
        out["fitted_hi"] = {str(lv): _fmt_vec(fc[f"fitted-hi-{lv}"]) for lv in levels}
    return out


def _run_window_model(model: Any, y: np.ndarray, h: int) -> dict[str, Any]:
    fc = model.forecast(y=y, h=h, fitted=False)
    model.fit(y=y)
    pr = model.predict(h=h)
    if not np.allclose(fc["mean"], pr["mean"], rtol=0.0, atol=1e-12, equal_nan=True):
        raise AssertionError(f"fit+predict mean mismatch for {model.alias}")

    fitted_err: dict[str, str] | None = None
    try:
        model.forecast(y=y, h=h, fitted=True)
    except NotImplementedError as exc:
        fitted_err = {"type": type(exc).__name__, "message": str(exc)}
    if fitted_err is None or fitted_err["message"] != "return fitted":
        raise AssertionError(
            f"Expected NotImplementedError('return fitted') for {model.alias}, got {fitted_err}"
        )

    level_err: dict[str, str] | None = None
    try:
        model.forecast(y=y, h=h, level=[80, 95], fitted=False)
    except _EXACT_EXCEPTION as exc:
        if type(exc) is not Exception:
            raise
        level_err = {"type": type(exc).__name__, "message": str(exc)}
    if level_err is None:
        raise AssertionError(f"Expected interval error without prediction_intervals for {model.alias}")

    return {
        "mean": _fmt_vec(fc["mean"]),
        "fitted_error": fitted_err,
        "interval_error": level_err,
    }


def _build_ragged_panel_df() -> pd.DataFrame:
    """Build 5 ragged series (lengths 36, 28, 24, 15, 30) including a constant series."""
    base_grid = pd.date_range(start="2020-01-01", periods=40, freq="D").tolist()
    specs = [
        ("s0", 0, 36, 20.0, 0.25, 2.0),
        ("s1", 6, 28, 50.0, -0.15, 1.5),
        ("s2", 14, 24, 10.0, 0.40, 3.0),
        ("s3", 25, 15, 30.0, 0.10, 1.0),
        ("s4", 10, 30, 17.5, 0.00, 0.0),
    ]
    rows: list[dict[str, Any]] = []
    for s_idx, (uid, start_off, length, base, slope, amp) in enumerate(specs):
        for j in range(length):
            t = start_off + j
            val = (
                base
                + slope * j
                + amp * math.sin(2.0 * math.pi * j / 12.0 + 0.3 * s_idx)
                + (0.5 * amp) * math.cos(2.0 * math.pi * j / 4.0 + 0.2 * s_idx)
            )
            rows.append({"unique_id": uid, "ds": base_grid[t], "y": float(val)})
    df = pd.DataFrame(rows)
    df["ds"] = pd.to_datetime(df["ds"])
    return df


def gen_sf_baseline() -> dict[str, Any]:
    """Generate reference fixtures for Wave S1 (baselines and analytic intervals)."""
    series_map = _shared_series()

    # 1. Per-series fixtures covering all 9 models, levels [80, 95] (and [90] on trend_seasonal_144)
    per_series_specs = [
        ("trend_seasonal_144", 15, 12, 6, 3, [80, 90, 95]),
        ("short_20", 6, 4, 5, 2, [80, 95]),
        ("constant_30", 5, 6, 6, 2, [80, 95]),
        ("len_4", 5, 6, 6, 2, [80, 95]),
        ("len_2", 3, 4, 4, 2, [80, 95]),
        ("part_nan_8", 4, 3, 4, 2, [80, 95]),
    ]
    series_cases: list[dict[str, Any]] = []
    for name, h, m_len, win_sz, swa_win, levels in per_series_specs:
        s = series_map[name]
        y = s["y"]
        n_obs = len(y)
        df = pd.DataFrame({"unique_id": [name] * n_obs, "ds": s["ds"], "y": y})

        models_out: dict[str, Any] = {
            "naive": _run_analytic_model(
                model=Naive(alias="naive"),
                y=y,
                h=h,
                levels=levels,
                include_fitted=True,
            ),
            "seasonal_naive": _run_analytic_model(
                model=SeasonalNaive(season_length=m_len, alias="seasonal_naive"),
                y=y,
                h=h,
                levels=levels,
                include_fitted=(n_obs > m_len),
            ),
            "rwd": _run_analytic_model(
                model=RandomWalkWithDrift(alias="rwd"),
                y=y,
                h=h,
                levels=levels,
                include_fitted=True,
            ),
            "historic_average": _run_analytic_model(
                model=HistoricAverage(alias="historic_average"),
                y=y,
                h=h,
                levels=levels,
                include_fitted=True,
            ),
            "constant": _run_analytic_model(
                model=ConstantModel(constant=12.5, alias="constant"),
                y=y,
                h=h,
                levels=levels,
                include_fitted=True,
            ),
            "zero": _run_analytic_model(
                model=ZeroModel(alias="zero"),
                y=y,
                h=h,
                levels=levels,
                include_fitted=True,
            ),
            "nan": _run_analytic_model(
                model=NaNModel(alias="nan"),
                y=y,
                h=h,
                levels=levels,
                include_fitted=True,
            ),
            "window_average": _run_window_model(
                model=WindowAverage(window_size=win_sz, alias="window_average"),
                y=y,
                h=h,
            ),
            "seasonal_window_average": _run_window_model(
                model=SeasonalWindowAverage(
                    season_length=m_len,
                    window_size=swa_win,
                    alias="seasonal_window_average",
                ),
                y=y,
                h=h,
            ),
        }
        series_cases.append(
            {
                "name": name,
                "h": h,
                "season_length": m_len,
                "window_size": win_sz,
                "swa_window_size": swa_win,
                "constant": 12.5,
                "levels": levels,
                "q_freq": s["q_freq"],
                "kind": s["kind"],
                "input": _serialize_table(df, s["kind"]),
                "models": models_out,
            }
        )

    # 2. Multi-series ragged panel fixture through StatsForecast
    panel_df = _build_ragged_panel_df()
    panel_h = 6
    panel_m = 12
    panel_w = 6
    panel_swa_m = 4
    panel_swa_w = 2
    panel_levels = [80, 95]

    sf_analytic = StatsForecast(
        models=[
            Naive(alias="naive"),
            SeasonalNaive(season_length=panel_m, alias="seasonal_naive"),
            RandomWalkWithDrift(alias="rwd"),
            HistoricAverage(alias="historic_average"),
            ConstantModel(constant=7.5, alias="constant"),
            ZeroModel(alias="zero"),
            NaNModel(alias="nan"),
        ],
        freq="D",
    )
    panel_fc_analytic = sf_analytic.forecast(
        h=panel_h,
        df=panel_df,
        level=panel_levels,
        fitted=True,
    )
    panel_fv_analytic = sf_analytic.forecast_fitted_values()

    sf_window = StatsForecast(
        models=[
            WindowAverage(window_size=panel_w, alias="window_average"),
            SeasonalWindowAverage(
                season_length=panel_swa_m,
                window_size=panel_swa_w,
                alias="seasonal_window_average",
            ),
        ],
        freq="D",
    )
    panel_fc_window = sf_window.forecast(h=panel_h, df=panel_df, fitted=False)

    # 3. Conformal-interval integration fixtures for WindowAverage(6) and SeasonalWindowAverage
    #    on trend_seasonal_144 (n_windows=2, levels 80/95, both conformal methods)
    s144 = series_map["trend_seasonal_144"]
    df144 = pd.DataFrame(
        {
            "unique_id": ["trend_seasonal_144"] * len(s144["y"]),
            "ds": s144["ds"],
            "y": s144["y"],
        }
    )
    conformal_cases: list[dict[str, Any]] = []
    for meth in ("conformal_distribution", "conformal_error"):
        ci = ConformalIntervals(n_windows=2, h=4, method=meth)
        sf_ci = StatsForecast(
            models=[
                WindowAverage(window_size=6, alias="window_average", prediction_intervals=ci),
                SeasonalWindowAverage(
                    season_length=12,
                    window_size=3,
                    alias="seasonal_window_average",
                    prediction_intervals=ci,
                ),
            ],
            freq="MS",
        )
        fc_ci = sf_ci.forecast(h=4, df=df144, level=[80, 95])
        sf_ci2 = StatsForecast(
            models=[
                WindowAverage(window_size=6, alias="window_average", prediction_intervals=ci),
                SeasonalWindowAverage(
                    season_length=12,
                    window_size=3,
                    alias="seasonal_window_average",
                    prediction_intervals=ci,
                ),
            ],
            freq="MS",
        )
        sf_ci2.fit(df=df144)
        pr_ci = sf_ci2.predict(h=4, level=[80, 95])
        if not fc_ci.equals(pr_ci):
            raise AssertionError(f"conformal fit+predict mismatch for {meth}")
        conformal_cases.append(
            {
                "name": f"trend_seasonal_144_{meth}",
                "h": 4,
                "n_windows": 2,
                "method": meth,
                "window_size": 6,
                "season_length": 12,
                "swa_window_size": 3,
                "levels": [80, 95],
                "q_freq": "month",
                "kind": "date",
                "input": _serialize_table(df144, "date"),
                "forecast": _serialize_any_df(fc_ci, "date"),
            }
        )

    # Also test conformal WindowAverage(6) + SeasonalWindowAverage(4, 2) on the ragged panel
    ci_pan = ConformalIntervals(n_windows=2, h=3, method="conformal_distribution")
    sf_ci_pan = StatsForecast(
        models=[
            WindowAverage(window_size=6, alias="window_average", prediction_intervals=ci_pan),
            SeasonalWindowAverage(
                season_length=4,
                window_size=2,
                alias="seasonal_window_average",
                prediction_intervals=ci_pan,
            ),
        ],
        freq="D",
    )
    fc_ci_pan = sf_ci_pan.forecast(h=3, df=panel_df, level=[80, 95])
    conformal_cases.append(
        {
            "name": "ragged_panel_conformal_distribution",
            "h": 3,
            "n_windows": 2,
            "method": "conformal_distribution",
            "window_size": 6,
            "season_length": 4,
            "swa_window_size": 2,
            "levels": [80, 95],
            "q_freq": "1D00:00:00",
            "kind": "date",
            "input": _serialize_table(panel_df, "date"),
            "forecast": _serialize_any_df(fc_ci_pan, "date"),
        }
    )

    data = {
        "statsforecast_version": statsforecast.__version__,
        "utilsforecast_version": utilsforecast.__version__,
        "pandas_version": pd.__version__,
        "numpy_version": np.__version__,
        "series_cases": series_cases,
        "panel_case": {
            "h": panel_h,
            "season_length": panel_m,
            "window_size": panel_w,
            "swa_season_length": panel_swa_m,
            "swa_window_size": panel_swa_w,
            "constant": 7.5,
            "levels": panel_levels,
            "q_freq": "1D00:00:00",
            "kind": "date",
            "input": _serialize_table(panel_df, "date"),
            "analytic_forecast": _serialize_any_df(panel_fc_analytic, "date"),
            "analytic_fitted": _serialize_any_df(panel_fv_analytic, "date"),
            "window_forecast": _serialize_any_df(panel_fc_window, "date"),
        },
        "conformal_cases": conformal_cases,
    }
    out_path = OUT_DIR / "sf_baseline.json"
    with out_path.open("w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=2, allow_nan=False)
        fh.write("\n")
    return data


def _run_ses_model(
    model: Any,
    y: np.ndarray,
    h: int,
    check_fit_predict: bool = True,
) -> dict[str, Any]:
    fc = model.forecast(y=y, h=h, fitted=True)
    has_fitted = "fitted" in fc
    if check_fit_predict:
        model.fit(y=y)
        pr = model.predict(h=h)
        if not np.allclose(fc["mean"], pr["mean"], rtol=0.0, atol=1e-12, equal_nan=True):
            raise AssertionError(f"fit+predict mean mismatch for {model.alias}")
        if has_fitted:
            ins = model.predict_in_sample()
            if not np.allclose(fc["fitted"], ins["fitted"], rtol=0.0, atol=1e-12, equal_nan=True):
                raise AssertionError(f"fit+predict_in_sample mismatch for {model.alias}")

    level_err: dict[str, str] | None = None
    try:
        model.forecast(y=y, h=h, level=[80, 95], fitted=False)
    except _EXACT_EXCEPTION as exc:
        if type(exc) is not Exception:
            raise
        level_err = {"type": type(exc).__name__, "message": str(exc)}
    if level_err is None:
        raise AssertionError(f"Expected interval error without prediction_intervals for {model.alias}")

    out: dict[str, Any] = {
        "mean": _fmt_vec(fc["mean"]),
        "interval_error": level_err,
    }
    if has_fitted:
        out["fitted"] = _fmt_vec(fc["fitted"])
    if check_fit_predict and hasattr(model, "model_") and "alpha" in model.model_:
        a = model.model_["alpha"]
        out["alpha"] = _fmt_vec(a) if isinstance(a, np.ndarray) else _fmt_float(a)
    return out


def _ses_extra_series() -> dict[str, dict[str, Any]]:
    """Build SES-specific series for interior optima, length 1, and seasonal remainders."""
    rng = np.random.default_rng(20261227)
    y_osc_30 = np.array(
        [15.0 + (6.0 if i % 2 == 0 else -6.0) + 0.15 * i for i in range(30)],
        dtype=float,
    )
    y_noisy_50 = 50.0 + rng.normal(loc=0.0, scale=4.0, size=50)
    y_rem_0 = np.array([10.0, 20.0, 30.0, 12.0, 24.0, 28.0, 16.0, 22.0, 35.0], dtype=float)
    y_mix_32 = np.empty(32, dtype=float)
    y_mix_32[0], y_mix_32[1] = 999.0, -999.0
    for k in range(10):
        y_mix_32[2 + 3 * k + 0] = 10.0 + 5.0 * k
        y_mix_32[2 + 3 * k + 1] = 20.0 + (8.0 if k % 2 == 0 else -8.0)
        y_mix_32[2 + 3 * k + 2] = 50.0 + rng.normal(loc=0.0, scale=4.0)

    raw_map = {
        "oscillating_30": y_osc_30,
        "noisy_50": y_noisy_50,
        "len_1": np.array([5.0], dtype=float),
        "seq_1_to_8": np.arange(1.0, 9.0, dtype=float),
        "seas_m3_r0": y_rem_0,
        "seas_m3_r1": np.concatenate([np.array([999.0]), y_rem_0]),
        "seas_m3_r2": np.concatenate([np.array([999.0, -999.0]), y_rem_0]),
        "seas_mix_32": y_mix_32,
    }
    return {
        name: {
            "y": arr,
            "ds": pd.date_range(start="2020-01-01", periods=len(arr), freq="D").tolist(),
            "q_freq": "1D00:00:00",
            "kind": "date",
        }
        for name, arr in raw_map.items()
    }


def _build_ses_conformal_cases(s144: dict[str, Any]) -> list[dict[str, Any]]:
    df144 = pd.DataFrame(
        {
            "unique_id": ["trend_seasonal_144"] * len(s144["y"]),
            "ds": s144["ds"],
            "y": s144["y"],
        }
    )
    cases: list[dict[str, Any]] = []
    for meth in ("conformal_distribution", "conformal_error"):
        ci = ConformalIntervals(n_windows=2, h=4, method=meth)
        sf_ci = StatsForecast(
            models=[
                SimpleExponentialSmoothing(alpha=0.3, alias="ses", prediction_intervals=ci),
                SimpleExponentialSmoothingOptimized(alias="ses_opt", prediction_intervals=ci),
                SeasonalExponentialSmoothing(
                    season_length=12, alpha=0.5, alias="seasonal_es", prediction_intervals=ci
                ),
                SeasonalExponentialSmoothingOptimized(
                    season_length=12, alias="seasonal_es_opt", prediction_intervals=ci
                ),
            ],
            freq="MS",
        )
        fc_ci = sf_ci.forecast(h=4, df=df144, level=[80, 95])
        sf_ci2 = StatsForecast(
            models=[
                SimpleExponentialSmoothing(alpha=0.3, alias="ses", prediction_intervals=ci),
                SimpleExponentialSmoothingOptimized(alias="ses_opt", prediction_intervals=ci),
                SeasonalExponentialSmoothing(
                    season_length=12, alpha=0.5, alias="seasonal_es", prediction_intervals=ci
                ),
                SeasonalExponentialSmoothingOptimized(
                    season_length=12, alias="seasonal_es_opt", prediction_intervals=ci
                ),
            ],
            freq="MS",
        )
        sf_ci2.fit(df=df144)
        pr_ci = sf_ci2.predict(h=4, level=[80, 95])
        if not fc_ci.equals(pr_ci):
            raise AssertionError(f"SES conformal fit+predict mismatch for {meth}")
        cases.append(
            {
                "name": f"trend_seasonal_144_{meth}",
                "h": 4,
                "n_windows": 2,
                "method": meth,
                "alpha": 0.3,
                "seas_alpha": 0.5,
                "season_length": 12,
                "levels": [80, 95],
                "q_freq": "month",
                "kind": "date",
                "input": _serialize_table(df144, "date"),
                "forecast": _serialize_any_df(fc_ci, "date"),
            }
        )
    return cases


def gen_sf_ses() -> dict[str, Any]:
    """Generate reference fixtures for Wave S2 (simple exponential smoothing family)."""
    series_map = _shared_series()
    all_series = {**series_map, **_ses_extra_series()}

    opt_alpha_cases: list[dict[str, Any]] = []
    for name in (
        "trend_seasonal_144",
        "short_20",
        "constant_30",
        "oscillating_30",
        "noisy_50",
        "len_1",
        "len_2",
        "part_nan_8",
    ):
        y = all_series[name]["y"]
        for lo, hi in ((0.01, 0.99), (0.1, 0.3)):
            a_star = float(_lib.ses.golden_section_ses(y, lo, hi))
            opt_alpha_cases.append(
                {
                    "name": f"{name}_{lo}_{hi}",
                    "y": _fmt_vec(y),
                    "bounds": [lo, hi],
                    "alpha": _fmt_float(a_star),
                    "sse": _fmt_float(float(_lib.ses.ses_sse(a_star, y))),
                }
            )

    per_series_specs: list[tuple[str, int, int, list[float]]] = [
        ("trend_seasonal_144", 15, 12, [0.1, 0.3, 0.5, 0.9]),
        ("short_20", 6, 4, [0.1, 0.5, 0.9]),
        ("constant_30", 5, 6, [0.1, 0.5, 0.9]),
        ("oscillating_30", 6, 4, [0.1, 0.5, 0.9]),
        ("noisy_50", 6, 5, [0.1, 0.5, 0.9]),
        ("len_1", 3, 3, [0.1, 0.5, 0.9]),
        ("len_2", 4, 3, [0.1, 0.5, 0.9]),
        ("seq_1_to_8", 5, 3, [0.1, 0.5, 0.9]),
        ("seas_m3_r0", 5, 3, [0.1, 0.5, 0.9]),
        ("seas_m3_r1", 5, 3, [0.1, 0.5, 0.9]),
        ("seas_m3_r2", 5, 3, [0.1, 0.5, 0.9]),
        ("seas_mix_32", 6, 3, [0.1, 0.5, 0.9]),
        ("part_nan_8", 4, 3, [0.1, 0.5, 0.9]),
    ]
    series_cases: list[dict[str, Any]] = []
    for name, h, m_len, alphas in per_series_specs:
        s = all_series[name]
        y = s["y"]
        df = pd.DataFrame({"unique_id": [name] * len(y), "ds": s["ds"], "y": y})
        can_seas_fit = len(y) >= m_len
        ses_by_alpha = {
            str(a): _run_ses_model(
                model=SimpleExponentialSmoothing(alpha=a, alias=f"ses_{a}"),
                y=y,
                h=h,
                check_fit_predict=True,
            )
            for a in alphas
        }
        seas_by_alpha = {
            str(a): _run_ses_model(
                model=SeasonalExponentialSmoothing(
                    season_length=m_len, alpha=a, alias=f"seasonal_es_{a}"
                ),
                y=y,
                h=h,
                check_fit_predict=can_seas_fit,
            )
            for a in alphas
        }
        series_cases.append(
            {
                "name": name,
                "h": h,
                "season_length": m_len,
                "alphas": alphas,
                "q_freq": s["q_freq"],
                "kind": s["kind"],
                "input": _serialize_table(df, s["kind"]),
                "models": {
                    "ses": ses_by_alpha,
                    "ses_opt": _run_ses_model(
                        model=SimpleExponentialSmoothingOptimized(alias="ses_opt"),
                        y=y,
                        h=h,
                        check_fit_predict=True,
                    ),
                    "seasonal_es": seas_by_alpha,
                    "seasonal_es_opt": _run_ses_model(
                        model=SeasonalExponentialSmoothingOptimized(
                            season_length=m_len, alias="seasonal_es_opt"
                        ),
                        y=y,
                        h=h,
                        check_fit_predict=can_seas_fit,
                    ),
                },
            }
        )

    panel_df = _build_ragged_panel_df()
    sf_panel = StatsForecast(
        models=[
            SimpleExponentialSmoothing(alpha=0.3, alias="ses"),
            SimpleExponentialSmoothingOptimized(alias="ses_opt"),
            SeasonalExponentialSmoothing(season_length=4, alpha=0.3, alias="seasonal_es"),
            SeasonalExponentialSmoothingOptimized(season_length=4, alias="seasonal_es_opt"),
        ],
        freq="D",
    )
    panel_fc = sf_panel.forecast(h=6, df=panel_df, fitted=True)
    panel_fv = sf_panel.forecast_fitted_values()

    data = {
        "statsforecast_version": statsforecast.__version__,
        "utilsforecast_version": utilsforecast.__version__,
        "pandas_version": pd.__version__,
        "numpy_version": np.__version__,
        "opt_alpha_cases": opt_alpha_cases,
        "series_cases": series_cases,
        "panel_case": {
            "h": 6,
            "season_length": 4,
            "alpha": 0.3,
            "q_freq": "1D00:00:00",
            "kind": "date",
            "input": _serialize_table(panel_df, "date"),
            "forecast": _serialize_any_df(panel_fc, "date"),
            "fitted": _serialize_any_df(panel_fv, "date"),
        },
        "conformal_cases": _build_ses_conformal_cases(series_map["trend_seasonal_144"]),
    }
    out_path = OUT_DIR / "sf_ses.json"
    with out_path.open("w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=2, allow_nan=False)
        fh.write("\n")
    return data


def _intermittent_components(y: np.ndarray) -> list[dict[str, Any]]:
    gaps = _intervals(x=y)
    inputs = {"demand": _demand(x=y), "intervals": gaps}
    for k in range(1, round(gaps.mean()) + 1):
        inputs[f"level_{k}"] = _chunk_sums(array=y[len(y) % k :], chunk_size=k)
    components = []
    for name, x in inputs.items():
        _, fitted, alpha = _optimized_ses_forecast(x=x)
        sse = np.square(x[1:] - fitted[1:]).sum()
        components.append({"name": name, "alpha": float(alpha), "sse": float(sse)})
    return components


def gen_sf_intermittent() -> dict[str, Any]:
    """Generate intermittent demand means, fitted values and Croston intervals."""
    sparse = np.zeros(60)
    sparse[[2, 7, 13, 14, 20, 27, 33, 40, 43, 49, 55]] = [4, 2, 7, 1, 8, 5, 6, 3, 1, 9, 4]
    series = {
        "intermittent_60": sparse,
        "dense": np.array([3, 7, 2, 4, 2, 9, 8, 6, 5, 11, 3, 6], dtype=float),
        "single": np.array([0, 0, 0, 0, 0, 8, 0, 0, 0, 0, 0], dtype=float),
        "negative": np.array([0, 0, -2, 0, 4, 0, 0, 8, 0, 0], dtype=float),
    }
    h = 4
    cases = []
    for name, y in series.items():
        opts = {"alpha_d": 0.2, "alpha_p": 0.2 if name == "intermittent_60" else 0.3}
        models = {
            "croston": CrostonClassic(),
            "croston_opt": CrostonOptimized(),
            "croston_sba": CrostonSBA(),
            "adida": ADIDA(),
            "imapa": IMAPA(),
            "tsb": TSB(**opts),
        }
        with warnings.catch_warnings():
            warnings.filterwarnings("ignore", message="Computing fitted values.*")
            results = {key: _run_ses_model(model=model, y=y, h=h) for key, model in models.items()}
        cases.append({
            "name": name, "y": _fmt_vec(y), "h": h, "tsb": opts,
            "models": results, "components": _intermittent_components(y),
        })

    df = pd.DataFrame({
        "unique_id": "sparse", "ds": pd.date_range("2020-01-01", periods=len(sparse)), "y": sparse
    })
    conformal = []
    for method in ("conformal_distribution", "conformal_error"):
        ci = ConformalIntervals(n_windows=2, h=h, method=method)
        sf = StatsForecast(models=[CrostonClassic(alias="croston", prediction_intervals=ci)], freq="D")
        fc = sf.forecast(h=h, df=df, level=[80, 95])
        sf.fit(df=df)
        if not fc.equals(sf.predict(h=h, level=[80, 95])):
            raise AssertionError(f"Croston fit+predict mismatch for {method}")
        conformal.append({
            "method": method, "h": h, "n_windows": 2, "levels": [80, 95],
            "input": _serialize_table(df, "date"), "forecast": _serialize_any_df(fc, "date"),
        })
    data = {
        "statsforecast_version": statsforecast.__version__,
        "utilsforecast_version": utilsforecast.__version__,
        "pandas_version": pd.__version__,
        "numpy_version": np.__version__,
        "series_cases": cases,
        "conformal_cases": conformal,
    }
    with (OUT_DIR / "sf_intermittent.json").open("w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=2, allow_nan=False)
        fh.write("\n")
    return data


def _garch_case(alpha: list[float], beta: list[float], levels: list[int]) -> dict[str, Any]:
    h = 6
    p, q = len(alpha), len(beta)
    y = garch.generate_garch_data(n=160, w=0.15, alpha=alpha, beta=beta)
    model = GARCH(p=p, q=q) if q else ARCH(p=p)
    fitted_draws: list[float] = []
    forecast_draws: list[float] = []
    randn, normal = np.random.randn, np.random.normal

    def draw_fitted() -> float:
        fitted_draws.append(randn())
        return fitted_draws[-1]

    def draw_forecast(*, loc: float, scale: float) -> float:
        forecast_draws.append(normal(loc=loc, scale=scale))
        return forecast_draws[-1]

    with patch.object(np.random, "randn", draw_fitted):
        model.fit(y=y)
    with patch.object(np.random, "normal", draw_forecast):
        pred = model.predict(h=h, level=levels)
    insample = model.predict_in_sample(level=levels)
    coeff = model.model_["coeff"]
    sigma2 = garch.garch_sigma2(x0=coeff, x=y, p=p, q=q)
    np.testing.assert_allclose(insample["fitted"][p:], fitted_draws * np.sqrt(sigma2[p:]))
    np.testing.assert_allclose(pred["mean"], forecast_draws * np.sqrt(pred["sigma2"]))
    return {
        "name": model.alias, "p": p, "q": q, "y": _fmt_vec(y), "h": h,
        "coeff": _fmt_vec(coeff), "sigma2": _fmt_vec(sigma2),
        "objective": garch.garch_loglik(x0=coeff, x=y, p=p, q=q),
        "draws": {"fitted": fitted_draws, "forecast": forecast_draws},
        "insample": {k: _fmt_vec(v) for k, v in insample.items()},
        "prediction": {k: _fmt_vec(v) for k, v in pred.items()},
    }


def gen_sf_garch() -> dict[str, Any]:
    """Record the two independently seeded innovation streams and SLSQP fits."""
    levels = [80, 95]
    params = [([0.15], [0.7]), ([0.2, 0.15], [0.5]), ([0.3, 0.25], [])]
    cases = [_garch_case(alpha, beta, levels) for alpha, beta in params]
    data = {
        "statsforecast_version": statsforecast.__version__,
        "utilsforecast_version": utilsforecast.__version__,
        "numpy_version": np.__version__, "scipy_version": scipy.__version__,
        "levels": levels, "series_cases": cases,
    }
    with (OUT_DIR / "sf_garch.json").open("w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=2, allow_nan=False)
        fh.write("\n")
    return data


def main() -> None:
    gen_sf_baseline()
    gen_sf_ses()
    gen_sf_intermittent()
    gen_sf_garch()


if __name__ == "__main__":
    main()
