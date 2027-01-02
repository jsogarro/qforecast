#!/usr/bin/env python3
"""Generate reference fixtures for qforecast.prophet tie-out tests.

Uses pinned prophet 1.6.0 / cmdstanpy 2.0.0 / numpy / pandas (see
requirements.lock) to produce ground-truth JSON fixtures under
test/reference/. Every reference function is called with keyword arguments.
"""
from __future__ import annotations

import argparse
import dataclasses
import json
import logging
import math
import os
import struct
from pathlib import Path
from typing import Any

import cmdstanpy
import numpy as np
import pandas as pd
import prophet
from prophet import Prophet
from prophet.serialize import model_to_json
from prophet.utilities import regressor_coefficients, warm_start_params

OUT_DIR = Path(os.environ.get("QFORECAST_FIXTURE_OUT_DIR") or Path(__file__).resolve().parent)

logging.getLogger("prophet").setLevel(logging.ERROR)
logging.getLogger("cmdstanpy").setLevel(logging.ERROR)


def _fmt_float(val: Any) -> float:
    fval = float(val)
    if math.isnan(fval) or math.isinf(fval):
        raise ValueError(f"Non-finite value in fixture: {val}")
    return fval


def _fmt_time(val: Any, ds_kind: str) -> str:
    ts = pd.Timestamp(val)
    if ds_kind == "timestamp":
        if ts.nanosecond != 0 or ts.microsecond != 0:
            return ts.strftime("%Y-%m-%dT%H:%M:%S") + f".{ts.microsecond * 1000 + ts.nanosecond:09d}"
        return ts.strftime("%Y-%m-%dT%H:%M:%S")
    return ts.strftime("%Y-%m-%d")


def _make_daily_series(
    n_rows: int,
    *,
    start: str,
    seed: int,
) -> pd.DataFrame:
    rng = np.random.default_rng(seed)
    dates = pd.date_range(start=start, periods=n_rows, freq="D")
    idx = np.arange(n_rows, dtype=np.float64)
    # Piecewise linear trend with slope changes plus weekly & yearly seasonality
    trend = (
        50.0
        + 0.08 * idx
        - 0.05 * np.maximum(idx - 0.30 * n_rows, 0.0)
        + 0.09 * np.maximum(idx - 0.65 * n_rows, 0.0)
    )
    weekly = 4.5 * np.sin(2.0 * np.pi * idx / 7.0) + 2.0 * np.cos(2.0 * np.pi * idx / 7.0)
    yearly = 10.0 * np.sin(2.0 * np.pi * idx / 365.25) - 6.0 * np.cos(2.0 * np.pi * idx / 365.25)
    noise = rng.normal(loc=0.0, scale=1.5, size=n_rows)
    y = np.round(trend + weekly + yearly + noise, 6)
    return pd.DataFrame({"ds": dates, "y": y})


def _make_hourly_1440() -> pd.DataFrame:
    rng = np.random.default_rng(20260104)
    n_rows = 1440
    dates = pd.date_range(start="2022-01-01 00:00:00", periods=n_rows, freq="h")
    idx = np.arange(n_rows, dtype=np.float64)
    trend = 30.0 + 0.015 * idx - 0.02 * np.maximum(idx - 600.0, 0.0)
    daily = 6.0 * np.sin(2.0 * np.pi * idx / 24.0) + 2.5 * np.cos(2.0 * np.pi * idx / 24.0)
    weekly = 3.0 * np.sin(2.0 * np.pi * idx / 168.0)
    noise = rng.normal(loc=0.0, scale=0.8, size=n_rows)
    y = np.round(trend + daily + weekly + noise, 6)
    return pd.DataFrame({"ds": dates, "y": y})


def _make_monthly_120() -> pd.DataFrame:
    rng = np.random.default_rng(20260105)
    n_rows = 120
    dates = pd.date_range(start="2014-01-01", periods=n_rows, freq="MS")
    idx = np.arange(n_rows, dtype=np.float64)
    trend = 100.0 + 1.2 * idx - 0.8 * np.maximum(idx - 48.0, 0.0) + 0.5 * np.maximum(idx - 84.0, 0.0)
    yearly = 12.0 * np.sin(2.0 * np.pi * idx / 12.0) + 5.0 * np.cos(2.0 * np.pi * idx / 12.0)
    noise = rng.normal(loc=0.0, scale=2.0, size=n_rows)
    y = np.round(trend + yearly + noise, 6)
    return pd.DataFrame({"ds": dates, "y": y})


def _make_logistic_500() -> tuple[pd.DataFrame, pd.DataFrame]:
    rng = np.random.default_rng(20260106)
    n_rows = 500
    horizon = 30
    total = n_rows + horizon
    dates = pd.date_range(start="2020-01-01", periods=total, freq="D")
    idx = np.arange(total, dtype=np.float64)
    floor = np.round(10.0 + 0.015 * idx, 6)
    cap = np.round(120.0 + 0.06 * idx, 6)
    t_norm = idx / (n_rows - 1)
    true_trend = floor + (cap - floor) / (1.0 + np.exp(-3.2 * (t_norm - 0.45)))
    weekly = 2.0 * np.sin(2.0 * np.pi * idx[:n_rows] / 7.0)
    noise = rng.normal(loc=0.0, scale=1.2, size=n_rows)
    y = np.round(np.clip(true_trend[:n_rows] + weekly + noise, floor[:n_rows] + 1.0, cap[:n_rows] - 1.0), 6)
    df = pd.DataFrame({"ds": dates[:n_rows], "y": y, "cap": cap[:n_rows], "floor": floor[:n_rows]})
    future_meta = pd.DataFrame({"ds": dates, "cap": cap, "floor": floor})
    return df, future_meta


def _make_holiday_730() -> pd.DataFrame:
    rng = np.random.default_rng(20260107)
    n_rows = 730
    dates = pd.date_range(start="2020-01-01", periods=n_rows, freq="D")
    idx = np.arange(n_rows, dtype=np.float64)
    reg1 = np.round(np.sin(2.0 * np.pi * idx / 30.0) + rng.normal(loc=0.0, scale=0.2, size=n_rows), 6)
    reg2 = (idx % 14 < 3).astype(np.float64)
    trend = 80.0 + 0.05 * idx - 0.03 * np.maximum(idx - 300.0, 0.0)
    weekly = 3.5 * np.sin(2.0 * np.pi * idx / 7.0)
    noise = rng.normal(loc=0.0, scale=1.0, size=n_rows)
    y = np.round(trend + weekly + 4.0 * reg1 + 6.0 * reg2 + noise, 6)
    return pd.DataFrame({"ds": dates, "y": y})


def _sample_indices(n_total: int, max_rows: int = 80) -> list[int]:
    if n_total <= max_rows:
        return list(range(n_total))
    # Keep start, evenly spaced interior, end of history, and full future tail
    idx = np.unique(np.linspace(0, n_total - 1, max_rows).round().astype(int))
    return [int(i) for i in idx.tolist()]


def _init_growth_values(growth: str, hist: pd.DataFrame) -> tuple[float, float]:
    if growth == "linear":
        return Prophet.linear_growth_init(df=hist)
    if growth == "logistic":
        return Prophet.logistic_growth_init(df=hist)
    return Prophet.flat_growth_init(df=hist)


def _eval_static_trend(
    m: Prophet,
    future_scaled: pd.DataFrame,
    k_val: float,
    m_val: float,
    deltas: np.ndarray,
) -> np.ndarray:
    cp_t = np.asarray(m.changepoints_t, dtype=np.float64)
    fut_t = future_scaled["t"].to_numpy(dtype=np.float64)
    if m.growth == "linear":
        return Prophet.piecewise_linear(
            t=fut_t,
            deltas=deltas,
            k=k_val,
            m=m_val,
            changepoint_ts=cp_t,
        )
    if m.growth == "logistic":
        return Prophet.piecewise_logistic(
            t=fut_t,
            cap=future_scaled["cap_scaled"].to_numpy(dtype=np.float64),
            deltas=deltas,
            k=k_val,
            m=m_val,
            changepoint_ts=cp_t,
        )
    return Prophet.flat_trend(t=fut_t, m=m_val)


def _serialize_model_opts(
    m: Prophet,
    prophet_kwargs: dict[str, Any],
    ds_kind: str,
    *,
    drop_floor: bool | None = None,
) -> dict[str, Any]:
    cr = prophet_kwargs.get("changepoint_range", 0.8)
    cr_out: Any = (
        [_fmt_time(cr[0], ds_kind), _fmt_time(cr[1], ds_kind)]
        if isinstance(cr, tuple)
        else _fmt_float(cr)
    )
    cp_raw = prophet_kwargs.get("changepoints")
    cp_out = [_fmt_time(x, ds_kind) for x in cp_raw] if cp_raw is not None else None
    cfg_opts: dict[str, Any] = {
        "growth": m.growth,
        "scaling": m.scaling,
        "n_changepoints_in": int(prophet_kwargs.get("n_changepoints", 25)),
        "changepoint_range": cr_out,
        "changepoints": cp_out,
    }
    if drop_floor is not None:
        cfg_opts["drop_floor"] = drop_floor
    return cfg_opts


def _build_future_scaled(
    m: Prophet,
    spec: dict[str, Any],
) -> pd.DataFrame:
    future = m.make_future_dataframe(
        periods=spec["horizon"],
        freq=spec["freq"],
        include_history=True,
    )
    if m.growth == "logistic":
        future_cap_floor = spec.get("future_cap_floor")
        if future_cap_floor is None:
            raise AssertionError("future_cap_floor required for logistic growth")
        future = future.merge(future_cap_floor, on="ds", how="left")
        if not m.logistic_floor and "floor" in future.columns:
            future = future.drop(columns=["floor"])
    return m.setup_dataframe(df=future.copy(), initialize_scales=False)


def _run_fitted_trend_config(
    *,
    name: str,
    df: pd.DataFrame,
    spec: dict[str, Any],
    prophet_kwargs: dict[str, Any],
) -> dict[str, Any]:
    ds_kind = spec["ds_kind"]
    horizon = spec["horizon"]
    m = Prophet(**prophet_kwargs)
    m.fit(df=df.copy())

    hist = m.history
    k_init, m_init = _init_growth_values(m.growth, hist)
    future_scaled = _build_future_scaled(m, spec)
    pred_trend = m.predict_trend(df=future_scaled)

    k_val = _fmt_float(np.nanmean(m.params["k"]))
    m_val = _fmt_float(np.nanmean(m.params["m"]))
    deltas = np.nanmean(m.params["delta"], axis=0)
    cp_t = np.asarray(m.changepoints_t, dtype=np.float64)
    static_trend = _eval_static_trend(m, future_scaled, k_val, m_val, deltas)

    rebuilt = static_trend * float(m.y_scale) + future_scaled["floor"].to_numpy(dtype=np.float64)
    if float(np.max(np.abs(rebuilt - pred_trend))) > 1e-12:
        raise AssertionError(f"static_trend mismatch in {name}")

    hist_n = len(hist)
    tail_idx = list(range(max(0, len(future_scaled) - horizon - 5), len(future_scaled)))
    eval_idx = sorted(set(_sample_indices(hist_n, max_rows=45) + tail_idx))
    hist_sample_idx = _sample_indices(hist_n, max_rows=40)
    cfg_opts = _serialize_model_opts(
        m,
        prophet_kwargs,
        ds_kind,
        drop_floor=bool(m.growth == "logistic" and "floor" not in df.columns),
    )

    out: dict[str, Any] = {
        "config_name": name,
        "opts": cfg_opts,
        "start": _fmt_time(m.start, ds_kind),
        "t_scale_ns": int(m.t_scale.value),
        "y_min": _fmt_float(m.y_min),
        "y_scale": _fmt_float(m.y_scale),
        "logistic_floor": bool(m.logistic_floor),
        "n_changepoints": int(m.n_changepoints),
        "changepoints": [_fmt_time(x, ds_kind) for x in m.changepoints.tolist()],
        "changepoints_t": [_fmt_float(x) for x in cp_t.tolist()],
        "init_growth": {"k": _fmt_float(k_init), "m": _fmt_float(m_init)},
        "params": {
            "k": k_val,
            "m": m_val,
            "delta": [_fmt_float(x) for x in deltas.tolist()],
        },
        "history_sample_idx": hist_sample_idx,
        "history_t": [_fmt_float(hist["t"].iloc[i]) for i in hist_sample_idx],
        "history_y_scaled": [_fmt_float(hist["y_scaled"].iloc[i]) for i in hist_sample_idx],
        "history_floor": [_fmt_float(hist["floor"].iloc[i]) for i in hist_sample_idx],
        "future_ds": [_fmt_time(future_scaled["ds"].iloc[i], ds_kind) for i in eval_idx],
        "future_t": [_fmt_float(future_scaled["t"].iloc[i]) for i in eval_idx],
        "future_floor": [_fmt_float(future_scaled["floor"].iloc[i]) for i in eval_idx],
        "static_trend": [_fmt_float(static_trend[i]) for i in eval_idx],
        "predict_trend": [_fmt_float(pred_trend[i]) for i in eval_idx],
    }
    if m.growth == "logistic":
        out["history_cap_scaled"] = [_fmt_float(hist["cap_scaled"].iloc[i]) for i in hist_sample_idx]
        out["future_cap"] = [_fmt_float(future_scaled["cap"].iloc[i]) for i in eval_idx]
        out["future_cap_scaled"] = [_fmt_float(future_scaled["cap_scaled"].iloc[i]) for i in eval_idx]
    return out


def _run_setup_edge_case(
    *,
    name: str,
    df: pd.DataFrame,
    ds_kind: str,
    prophet_kwargs: dict[str, Any],
) -> dict[str, Any]:
    m = Prophet(**prophet_kwargs)
    hist = m.setup_dataframe(df=df.copy(), initialize_scales=True)
    m.history = hist
    m.set_changepoints()
    k_init, m_init = _init_growth_values(m.growth, hist)
    cfg_opts = _serialize_model_opts(m, prophet_kwargs, ds_kind)

    inp: dict[str, Any] = {
        "ds": [_fmt_time(x, ds_kind) for x in df["ds"].tolist()],
        "y": [_fmt_float(x) for x in df["y"].tolist()],
    }
    if "cap" in df.columns:
        inp["cap"] = [_fmt_float(x) for x in df["cap"].tolist()]
    if "floor" in df.columns:
        inp["floor"] = [_fmt_float(x) for x in df["floor"].tolist()]

    out: dict[str, Any] = {
        "name": name,
        "ds_kind": ds_kind,
        "input": inp,
        "opts": cfg_opts,
        "start": _fmt_time(m.start, ds_kind),
        "t_scale_ns": int(m.t_scale.value),
        "y_min": _fmt_float(m.y_min),
        "y_scale": _fmt_float(m.y_scale),
        "logistic_floor": bool(m.logistic_floor),
        "n_changepoints": int(m.n_changepoints),
        "changepoints": [_fmt_time(x, ds_kind) for x in m.changepoints.tolist()],
        "changepoints_t": [_fmt_float(x) for x in np.asarray(m.changepoints_t, dtype=np.float64).tolist()],
        "init_growth": {"k": _fmt_float(k_init), "m": _fmt_float(m_init)},
        "history_t": [_fmt_float(x) for x in hist["t"].tolist()],
        "history_y_scaled": [_fmt_float(x) for x in hist["y_scaled"].tolist()],
        "history_floor": [_fmt_float(x) for x in hist["floor"].tolist()],
    }
    if m.growth == "logistic":
        out["history_cap_scaled"] = [_fmt_float(x) for x in hist["cap_scaled"].tolist()]
    return out


def gen_prophet_trend() -> dict[str, Any]:
    """Generate reference fixtures for Wave P1 (scaling, changepoints, trend functions)."""
    df_daily_731 = _make_daily_series(n_rows=731, start="2020-01-01", seed=20260101)
    df_daily_730 = _make_daily_series(n_rows=730, start="2020-01-01", seed=20260102)
    df_daily_90 = _make_daily_series(n_rows=90, start="2022-01-01", seed=20260103)
    df_hourly_1440 = _make_hourly_1440()
    df_monthly_120 = _make_monthly_120()
    df_logistic_500, logistic_future_meta = _make_logistic_500()
    df_holiday_730 = _make_holiday_730()

    series_specs: list[dict[str, Any]] = [
        {
            "name": "daily_731",
            "df": df_daily_731,
            "ds_kind": "date",
            "freq": "D",
            "horizon": 30,
            "configs": [
                ("linear_absmax_default", {"growth": "linear", "scaling": "absmax"}),
                (
                    "linear_minmax_10cp",
                    {"growth": "linear", "scaling": "minmax", "n_changepoints": 10, "changepoint_range": 0.85},
                ),
                (
                    "linear_absmax_range_tuple",
                    {
                        "growth": "linear",
                        "scaling": "absmax",
                        "n_changepoints": 8,
                        "changepoint_range": ("2020-03-01", "2021-06-01"),
                    },
                ),
                (
                    "linear_explicit_cp",
                    {
                        "growth": "linear",
                        "scaling": "absmax",
                        "changepoints": ["2020-06-01", "2020-12-01", "2021-06-01"],
                    },
                ),
                ("flat_absmax", {"growth": "flat", "scaling": "absmax"}),
            ],
        },
        {
            "name": "daily_730",
            "df": df_daily_730,
            "ds_kind": "date",
            "freq": "D",
            "horizon": 30,
            "configs": [
                ("linear_absmax_default", {"growth": "linear", "scaling": "absmax"}),
                ("linear_minmax_default", {"growth": "linear", "scaling": "minmax"}),
                ("linear_zero_cp", {"growth": "linear", "scaling": "absmax", "n_changepoints": 0}),
                (
                    "linear_range_tuple",
                    {
                        "growth": "linear",
                        "scaling": "absmax",
                        "n_changepoints": 12,
                        "changepoint_range": ("2020-02-15", "2021-08-15"),
                    },
                ),
                ("flat_minmax", {"growth": "flat", "scaling": "minmax"}),
            ],
        },
        {
            "name": "daily_90",
            "df": df_daily_90,
            "ds_kind": "date",
            "freq": "D",
            "horizon": 14,
            "configs": [
                ("linear_absmax_default", {"growth": "linear", "scaling": "absmax"}),
                ("linear_minmax_default", {"growth": "linear", "scaling": "minmax"}),
                ("linear_capped_cp", {"growth": "linear", "scaling": "absmax", "n_changepoints": 100}),
                (
                    "linear_explicit_cp",
                    {
                        "growth": "linear",
                        "scaling": "absmax",
                        "changepoints": ["2022-01-20", "2022-02-15", "2022-03-05"],
                    },
                ),
                ("flat_absmax", {"growth": "flat", "scaling": "absmax"}),
            ],
        },
        {
            "name": "hourly_1440",
            "df": df_hourly_1440,
            "ds_kind": "timestamp",
            "freq": "h",
            "horizon": 48,
            "configs": [
                ("linear_absmax_default", {"growth": "linear", "scaling": "absmax"}),
                ("linear_minmax_15cp", {"growth": "linear", "scaling": "minmax", "n_changepoints": 15}),
                (
                    "linear_range_tuple",
                    {
                        "growth": "linear",
                        "scaling": "absmax",
                        "n_changepoints": 6,
                        "changepoint_range": ("2022-01-05 00:00:00", "2022-02-10 12:00:00"),
                    },
                ),
                (
                    "linear_explicit_cp",
                    {
                        "growth": "linear",
                        "scaling": "absmax",
                        "changepoints": ["2022-01-15 06:00:00", "2022-02-01 18:00:00"],
                    },
                ),
                ("flat_absmax", {"growth": "flat", "scaling": "absmax"}),
            ],
        },
        {
            "name": "monthly_120",
            "df": df_monthly_120,
            "ds_kind": "date",
            "freq": "MS",
            "horizon": 12,
            "configs": [
                ("linear_absmax_default", {"growth": "linear", "scaling": "absmax"}),
                ("linear_minmax_default", {"growth": "linear", "scaling": "minmax"}),
                ("linear_5cp", {"growth": "linear", "scaling": "absmax", "n_changepoints": 5, "changepoint_range": 0.9}),
                (
                    "linear_explicit_cp",
                    {
                        "growth": "linear",
                        "scaling": "minmax",
                        "changepoints": ["2017-01-01", "2020-01-01"],
                    },
                ),
                ("flat_minmax", {"growth": "flat", "scaling": "minmax"}),
            ],
        },
        {
            "name": "logistic_500",
            "df": df_logistic_500,
            "ds_kind": "date",
            "freq": "D",
            "horizon": 30,
            "future_cap_floor": logistic_future_meta,
            "configs": [
                ("logistic_floor_absmax", {"growth": "logistic", "scaling": "absmax"}),
                ("logistic_floor_minmax", {"growth": "logistic", "scaling": "minmax"}),
                ("logistic_nofloor_absmax", {"growth": "logistic", "scaling": "absmax", "_drop_floor": True}),
                ("logistic_nofloor_minmax", {"growth": "logistic", "scaling": "minmax", "_drop_floor": True}),
                (
                    "logistic_floor_explicit_cp",
                    {
                        "growth": "logistic",
                        "scaling": "absmax",
                        "changepoints": ["2020-05-01", "2020-09-01", "2021-01-01"],
                    },
                ),
            ],
        },
        {
            "name": "holiday_730",
            "df": df_holiday_730,
            "ds_kind": "date",
            "freq": "D",
            "horizon": 30,
            "configs": [
                ("linear_absmax_default", {"growth": "linear", "scaling": "absmax"}),
                ("linear_minmax_default", {"growth": "linear", "scaling": "minmax"}),
                (
                    "linear_range_tuple",
                    {
                        "growth": "linear",
                        "scaling": "absmax",
                        "n_changepoints": 10,
                        "changepoint_range": ("2020-04-01", "2021-05-01"),
                    },
                ),
                ("linear_empty_cp", {"growth": "linear", "scaling": "absmax", "changepoints": []}),
                ("flat_absmax", {"growth": "flat", "scaling": "absmax"}),
            ],
        },
    ]

    series_out: list[dict[str, Any]] = []
    for spec in series_specs:
        df_s = spec["df"]
        ds_kind = spec["ds_kind"]
        inp_data: dict[str, Any] = {
            "ds": [_fmt_time(x, ds_kind) for x in df_s["ds"].tolist()],
            "y": [_fmt_float(x) for x in df_s["y"].tolist()],
        }
        if "cap" in df_s.columns:
            inp_data["cap"] = [_fmt_float(x) for x in df_s["cap"].tolist()]
        if "floor" in df_s.columns:
            inp_data["floor"] = [_fmt_float(x) for x in df_s["floor"].tolist()]

        fitted_models: list[dict[str, Any]] = []
        for cfg_name, raw_kwargs in spec["configs"]:
            kwargs = dict(raw_kwargs)
            drop_floor = bool(kwargs.pop("_drop_floor", False))
            df_use = df_s.drop(columns=["floor"]) if drop_floor else df_s
            fitted_models.append(
                _run_fitted_trend_config(
                    name=f"{spec['name']}/{cfg_name}",
                    df=df_use,
                    spec=spec,
                    prophet_kwargs=kwargs,
                )
            )

        series_out.append(
            {
                "name": spec["name"],
                "ds_kind": ds_kind,
                "input": inp_data,
                "models": fitted_models,
            }
        )

    # Edge cases for setup, changepoints (including banker's rounding ties), and growth init
    dates_20 = pd.date_range(start="2021-01-01", periods=20, freq="D")
    dates_10 = pd.date_range(start="2021-01-01", periods=10, freq="D")
    dates_15 = pd.date_range(start="2021-01-01", periods=15, freq="D")
    df_const_5 = pd.DataFrame({"ds": dates_20, "y": np.full(20, 5.0)})
    df_zero = pd.DataFrame({"ds": dates_20, "y": np.zeros(20)})
    df_small_10 = pd.DataFrame({"ds": dates_10, "y": np.linspace(10.0, 25.0, 10)})
    df_small_15 = pd.DataFrame({"ds": dates_15, "y": np.linspace(10.0, 30.0, 15)})
    df_log_const = pd.DataFrame(
        {
            "ds": dates_20,
            "y": np.full(20, 15.0),
            "cap": np.full(20, 30.0),
            "floor": np.full(20, 5.0),
        }
    )

    edge_cases = [
        _run_setup_edge_case(
            name="const_y_linear_absmax",
            df=df_const_5,
            ds_kind="date",
            prophet_kwargs={"growth": "linear", "scaling": "absmax"},
        ),
        _run_setup_edge_case(
            name="const_y_linear_minmax",
            df=df_const_5,
            ds_kind="date",
            prophet_kwargs={"growth": "linear", "scaling": "minmax"},
        ),
        _run_setup_edge_case(
            name="const_y_flat_absmax",
            df=df_const_5,
            ds_kind="date",
            prophet_kwargs={"growth": "flat", "scaling": "absmax"},
        ),
        _run_setup_edge_case(
            name="const_y_flat_minmax",
            df=df_const_5,
            ds_kind="date",
            prophet_kwargs={"growth": "flat", "scaling": "minmax"},
        ),
        _run_setup_edge_case(
            name="const_y_logistic_floor_absmax",
            df=df_log_const,
            ds_kind="date",
            prophet_kwargs={"growth": "logistic", "scaling": "absmax"},
        ),
        _run_setup_edge_case(
            name="zero_y_linear_absmax",
            df=df_zero,
            ds_kind="date",
            prophet_kwargs={"growth": "linear", "scaling": "absmax"},
        ),
        _run_setup_edge_case(
            name="zero_y_linear_minmax",
            df=df_zero,
            ds_kind="date",
            prophet_kwargs={"growth": "linear", "scaling": "minmax"},
        ),
        _run_setup_edge_case(
            name="capped_changepoints_10rows",
            df=df_small_10,
            ds_kind="date",
            prophet_kwargs={"growth": "linear", "n_changepoints": 25, "changepoint_range": 0.8},
        ),
        _run_setup_edge_case(
            name="linspace_even_tie_10rows_4cp",
            df=df_small_10,
            ds_kind="date",
            prophet_kwargs={"growth": "linear", "n_changepoints": 4, "changepoint_range": 1.0},
        ),
        _run_setup_edge_case(
            name="linspace_even_tie_15rows_4cp",
            df=df_small_15,
            ds_kind="date",
            prophet_kwargs={"growth": "linear", "n_changepoints": 4, "changepoint_range": 1.0},
        ),
        _run_setup_edge_case(
            name="zero_changepoints_dummy",
            df=df_small_10,
            ds_kind="date",
            prophet_kwargs={"growth": "linear", "n_changepoints": 0},
        ),
        _run_setup_edge_case(
            name="empty_explicit_changepoints_dummy",
            df=df_small_10,
            ds_kind="date",
            prophet_kwargs={"growth": "linear", "changepoints": []},
        ),
    ]

    data = {
        "prophet_version": prophet.__version__,
        "cmdstanpy_version": cmdstanpy.__version__,
        "pandas_version": pd.__version__,
        "numpy_version": np.__version__,
        "series": series_out,
        "edge_cases": edge_cases,
    }
    out_path = OUT_DIR / "prophet_trend.json"
    with out_path.open("w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=2, allow_nan=False)
        fh.write("\n")
    return data


def _make_holiday_730_with_features() -> tuple[pd.DataFrame, pd.DataFrame]:
    """Return the holiday_730 dataframe with reg1/reg2 plus a holiday table."""
    rng = np.random.default_rng(20260107)
    n_rows = 730
    dates = pd.date_range(start="2020-01-01", periods=n_rows, freq="D")
    idx = np.arange(n_rows, dtype=np.float64)
    reg1 = np.round(np.sin(2.0 * np.pi * idx / 30.0) + rng.normal(loc=0.0, scale=0.2, size=n_rows), 6)
    reg2 = (idx % 14 < 3).astype(np.float64)
    trend = 80.0 + 0.05 * idx - 0.03 * np.maximum(idx - 300.0, 0.0)
    weekly = 3.5 * np.sin(2.0 * np.pi * idx / 7.0)
    noise = rng.normal(loc=0.0, scale=1.0, size=n_rows)
    y = np.round(trend + weekly + 4.0 * reg1 + 6.0 * reg2 + noise, 6)
    df = pd.DataFrame({"ds": dates, "y": y, "reg1": reg1, "reg2": reg2})
    holidays = pd.DataFrame(
        {
            "holiday": ["promo", "promo", "launch", "launch", "year_end"],
            "ds": pd.to_datetime(
                ["2020-03-15", "2021-03-15", "2020-07-04", "2021-07-04", "2020-12-31"]
            ),
            "lower_window": [-2, -2, 0, 0, -1],
            "upper_window": [1, 1, 2, 2, 0],
            "prior_scale": [5.0, 5.0, 12.0, 12.0, np.nan],
        }
    )
    return df, holidays


def _holiday_edge_indices(df: pd.DataFrame, holidays: pd.DataFrame | None) -> set[int]:
    if holidays is None or len(holidays) == 0:
        return set()
    chosen: set[int] = set()
    dates_only = pd.DatetimeIndex(df["ds"].dt.date)
    for row in holidays.itertuples():
        dt = pd.Timestamp(row.ds).date()
        lw = int(getattr(row, "lower_window", 0))
        uw = int(getattr(row, "upper_window", 0))
        for off in (lw - 1, lw, 0, uw, uw + 1):
            matches = np.where(dates_only == pd.Timestamp(dt + pd.Timedelta(days=off)))[0]
            if len(matches) > 0:
                chosen.add(int(matches[0]))
                chosen.add(int(matches[-1]))
    return chosen


def _condition_edge_indices(df: pd.DataFrame, condition_cols: list[str] | None) -> set[int]:
    if not condition_cols:
        return set()
    chosen: set[int] = set()
    for col in condition_cols:
        vals = df[col].to_numpy(dtype=bool)
        for tr in np.where(vals[1:] != vals[:-1])[0][:4]:
            chosen.add(int(tr))
            chosen.add(int(tr + 1))
    return chosen


def _pick_feature_rows(
    df: pd.DataFrame,
    *,
    holidays: pd.DataFrame | None = None,
    condition_cols: list[str] | None = None,
    max_rows: int = 60,
) -> list[int]:
    n_total = len(df)
    if n_total <= max_rows:
        return list(range(n_total))
    chosen: set[int] = {0, 1, n_total - 2, n_total - 1}
    chosen |= _holiday_edge_indices(df, holidays)
    chosen |= _condition_edge_indices(df, condition_cols)
    if len(chosen) > max_rows:
        ordered = sorted(chosen)
        pick = np.linspace(0, len(ordered) - 1, max_rows).round().astype(int)
        return sorted({ordered[int(i)] for i in pick})
    for g in np.linspace(0, n_total - 1, max_rows).round().astype(int):
        if len(chosen) >= max_rows:
            break
        chosen.add(int(g))
    return sorted(chosen)


def _serialize_holidays(holidays: pd.DataFrame | None, ds_kind: str) -> list[dict[str, Any]] | None:
    if holidays is None:
        return None
    rows: list[dict[str, Any]] = []
    has_win = "lower_window" in holidays.columns and "upper_window" in holidays.columns
    has_ps = "prior_scale" in holidays.columns
    for row in holidays.itertuples():
        item: dict[str, Any] = {
            "holiday": str(row.holiday),
            "ds": _fmt_time(row.ds, ds_kind),
        }
        if has_win:
            item["lower_window"] = int(row.lower_window)
            item["upper_window"] = int(row.upper_window)
        if has_ps:
            ps = float(row.prior_scale)
            item["prior_scale"] = None if math.isnan(ps) else _fmt_float(ps)
        rows.append(item)
    return rows


def _serialize_df_input(df: pd.DataFrame, ds_kind: str) -> dict[str, Any]:
    inp: dict[str, Any] = {"ds": [_fmt_time(x, ds_kind) for x in df["ds"].tolist()]}
    for col in df.columns:
        if col == "ds":
            continue
        if df[col].dtype == bool:
            inp[col] = [bool(x) for x in df[col].tolist()]
        else:
            inp[col] = [_fmt_float(x) for x in df[col].tolist()]
    return inp


def _serialize_feature_block(
    sf: pd.DataFrame,
    prior_scales: list[float],
    comp_cols: pd.DataFrame,
    modes: dict[str, list[str]],
    row_idx: list[int],
) -> dict[str, Any]:
    mat = sf.iloc[row_idx].to_numpy(dtype=np.float64)
    return {
        "sample_idx": row_idx,
        "cols": [str(c) for c in sf.columns.tolist()],
        "X": [[_fmt_float(v) for v in r] for r in mat.tolist()],
        "prior_scales": [_fmt_float(p) for p in prior_scales],
        "component_col_names": [str(c) for c in comp_cols.columns.tolist()],
        "component_cols": {
            str(c): [int(v) for v in comp_cols[c].tolist()] for c in comp_cols.columns.tolist()
        },
        "modes": {
            "additive": [str(x) for x in modes["additive"]],
            "multiplicative": [str(x) for x in modes["multiplicative"]],
        },
    }


def _serialize_feature_model_state(m: Prophet) -> dict[str, Any]:
    seas_out = {
        str(k): {
            "period": _fmt_float(v["period"]),
            "fourier_order": int(v["fourier_order"]),
            "prior_scale": _fmt_float(v["prior_scale"]),
            "mode": str(v["mode"]),
            "condition_name": None if v["condition_name"] is None else str(v["condition_name"]),
        }
        for k, v in m.seasonalities.items()
    }
    regs_out = {
        str(k): {
            "prior_scale": _fmt_float(v["prior_scale"]),
            "standardize": v["standardize"],
            "mu": _fmt_float(v["mu"]),
            "std": _fmt_float(v["std"]),
            "mode": str(v["mode"]),
        }
        for k, v in m.extra_regressors.items()
    }
    return {
        "expected_seasonalities_order": [str(k) for k in m.seasonalities],
        "expected_seasonalities": seas_out,
        "expected_regressors": regs_out,
        "train_holiday_names": (
            None if m.train_holiday_names is None else [str(x) for x in m.train_holiday_names.tolist()]
        ),
    }


_FEATURE_MODEL_OPT_KEYS = (
    "growth",
    "scaling",
    "yearly_seasonality",
    "weekly_seasonality",
    "daily_seasonality",
    "seasonality_mode",
    "holidays_mode",
    "seasonality_prior_scale",
    "holidays_prior_scale",
)


def _run_feature_case(spec: dict[str, Any]) -> dict[str, Any]:
    df: pd.DataFrame = spec["df"]
    ds_kind: str = spec["ds_kind"]
    prophet_kwargs: dict[str, Any] = spec.get("prophet_kwargs", {})
    added_s: list[dict[str, Any]] = spec.get("added_seasonalities", [])
    added_r: list[dict[str, Any]] = spec.get("added_regressors", [])
    holidays: pd.DataFrame | None = spec.get("holidays")
    future_df: pd.DataFrame | None = spec.get("future_df")

    kwargs = dict(prophet_kwargs)
    if holidays is not None:
        kwargs["holidays"] = holidays.copy()
    m = Prophet(**kwargs)
    for sp in added_s:
        m.add_seasonality(**sp)
    for rp in added_r:
        m.add_regressor(**rp)

    hist = m.setup_dataframe(df=df.copy(), initialize_scales=True)
    m.history = hist
    m.set_auto_seasonalities()
    sf, prior_scales, comp_cols, modes = m.make_all_seasonality_features(df=hist)
    m.train_component_cols = comp_cols
    m.component_modes = modes

    cond_cols = [sp["condition_name"] for sp in added_s if sp.get("condition_name")]
    row_idx = _pick_feature_rows(hist, holidays=holidays, condition_cols=cond_cols, max_rows=60)
    out: dict[str, Any] = {
        "name": spec["name"],
        "ds_kind": ds_kind,
        "input": _serialize_df_input(df, ds_kind),
        "bool_cols": [c for c in df.columns if df[c].dtype == bool],
        "model_opts": {k: prophet_kwargs[k] for k in _FEATURE_MODEL_OPT_KEYS if k in prophet_kwargs},
        "holidays": _serialize_holidays(holidays, ds_kind),
        "added_seasonalities": added_s,
        "added_regressors": added_r,
        **_serialize_feature_model_state(m),
        "features": _serialize_feature_block(sf, prior_scales, comp_cols, modes, row_idx),
    }

    if future_df is not None:
        fut_scaled = m.setup_dataframe(df=future_df.copy(), initialize_scales=False)
        fsf, fps, fcc, fmodes = m.make_all_seasonality_features(df=fut_scaled)
        out["future_input"] = _serialize_df_input(future_df, ds_kind)
        out["future_features"] = _serialize_feature_block(fsf, fps, fcc, fmodes, list(range(len(fut_scaled))))
    return out


def gen_prophet_features() -> dict[str, Any]:
    """Generate reference fixtures for Wave P2 (seasonality, holiday, regressor features)."""
    df_daily_731 = _make_daily_series(n_rows=731, start="2020-01-01", seed=20260101)
    df_daily_730 = _make_daily_series(n_rows=730, start="2020-01-01", seed=20260102)
    df_daily_90 = _make_daily_series(n_rows=90, start="2022-01-01", seed=20260103)
    df_hourly_1440 = _make_hourly_1440()
    df_monthly_120 = _make_monthly_120()
    df_logistic_500, _ = _make_logistic_500()
    df_holiday_730, holidays_730 = _make_holiday_730_with_features()

    # Standalone Fourier series fixtures
    d_dates = pd.Series(pd.date_range(start="2020-01-01", periods=60, freq="D"))
    h_dates = pd.Series(pd.date_range(start="2022-01-01 00:00:00", periods=60, freq="h"))
    single_date = pd.Series(pd.to_datetime(["2021-06-15"]))
    fourier_cases = [
        {
            "name": "daily_yearly_10",
            "ds_kind": "date",
            "ds": [_fmt_time(x, "date") for x in d_dates.tolist()],
            "period": 365.25,
            "order": 10,
            "matrix": [
                [_fmt_float(v) for v in row]
                for row in Prophet.fourier_series(dates=d_dates, period=365.25, series_order=10).tolist()
            ],
        },
        {
            "name": "daily_monthly_5",
            "ds_kind": "date",
            "ds": [_fmt_time(x, "date") for x in d_dates.tolist()],
            "period": 30.5,
            "order": 5,
            "matrix": [
                [_fmt_float(v) for v in row]
                for row in Prophet.fourier_series(dates=d_dates, period=30.5, series_order=5).tolist()
            ],
        },
        {
            "name": "hourly_daily_4",
            "ds_kind": "timestamp",
            "ds": [_fmt_time(x, "timestamp") for x in h_dates.tolist()],
            "period": 1.0,
            "order": 4,
            "matrix": [
                [_fmt_float(v) for v in row]
                for row in Prophet.fourier_series(dates=h_dates, period=1.0, series_order=4).tolist()
            ],
        },
        {
            "name": "hourly_weekly_3",
            "ds_kind": "timestamp",
            "ds": [_fmt_time(x, "timestamp") for x in h_dates.tolist()],
            "period": 7.0,
            "order": 3,
            "matrix": [
                [_fmt_float(v) for v in row]
                for row in Prophet.fourier_series(dates=h_dates, period=7.0, series_order=3).tolist()
            ],
        },
        {
            "name": "single_date_order_1",
            "ds_kind": "date",
            "ds": [_fmt_time(x, "date") for x in single_date.tolist()],
            "period": 7.0,
            "order": 1,
            "matrix": [
                [_fmt_float(v) for v in row]
                for row in Prophet.fourier_series(dates=single_date, period=7.0, series_order=1).tolist()
            ],
        },
    ]

    # Conditional seasonality dataframe on daily_731
    df_cond = df_daily_731.copy()
    months = df_cond["ds"].dt.month
    df_cond["is_summer"] = months.isin([6, 7, 8]).astype(bool)
    df_cond["is_winter"] = (~df_cond["is_summer"]).astype(bool)
    fut_cond_ds = pd.date_range(start="2022-01-01", periods=20, freq="D")
    fut_cond = pd.DataFrame(
        {
            "ds": fut_cond_ds,
            "is_summer": fut_cond_ds.month.isin([6, 7, 8]).astype(bool),
            "is_winter": (~fut_cond_ds.month.isin([6, 7, 8])).astype(bool),
        }
    )

    # Future dataframe for holiday_730 (includes a future promo date + reg1/reg2)
    fut_hol_ds = pd.date_range(start="2021-12-20", periods=25, freq="D")
    fut_hol_idx = np.arange(len(fut_hol_ds), dtype=np.float64)
    fut_hol = pd.DataFrame(
        {
            "ds": fut_hol_ds,
            "reg1": np.round(np.cos(2.0 * np.pi * fut_hol_idx / 30.0), 6),
            "reg2": (fut_hol_idx % 7 < 2).astype(np.float64),
        }
    )

    # Regressor standardization variants dataframe
    reg_dates = pd.date_range(start="2021-01-01", periods=50, freq="D")
    reg_idx = np.arange(50, dtype=np.float64)
    df_regs = pd.DataFrame(
        {
            "ds": reg_dates,
            "y": np.round(10.0 + 0.3 * reg_idx, 6),
            "r_cont_auto": np.round(100.0 + 2.5 * reg_idx, 6),
            "r_bin_auto": (reg_idx % 3 == 0).astype(np.float64),
            "r_bin_force": (reg_idx % 4 == 0).astype(np.float64),
            "r_cont_no": np.round(5.0 + 0.5 * reg_idx, 6),
            "r_const": np.full(50, 7.0),
        }
    )
    fut_regs = pd.DataFrame(
        {
            "ds": pd.date_range(start="2021-02-20", periods=10, freq="D"),
            "r_cont_auto": np.round(230.0 + 2.5 * np.arange(10, dtype=np.float64), 6),
            "r_bin_auto": np.array([1.0, 0.0, 0.0, 1.0, 0.0, 1.0, 0.0, 0.0, 1.0, 0.0]),
            "r_bin_force": np.array([0.0, 1.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0]),
            "r_cont_no": np.round(30.0 + 0.5 * np.arange(10, dtype=np.float64), 6),
            "r_const": np.full(10, 7.0),
        }
    )

    # Hourly dataframe with holiday (verifies timestamp truncation to date)
    holidays_hourly = pd.DataFrame(
        {
            "holiday": ["outage"],
            "ds": pd.to_datetime(["2022-01-10 15:30:00"]),
            "lower_window": [-1],
            "upper_window": [1],
            "prior_scale": [3.0],
        }
    )

    # Holiday completely outside history dates
    holidays_outside = pd.DataFrame(
        {
            "holiday": ["future_event"],
            "ds": pd.to_datetime(["2026-01-01"]),
            "lower_window": [-1],
            "upper_window": [1],
            "prior_scale": [4.0],
        }
    )

    case_specs: list[dict[str, Any]] = [
        {"name": "auto_daily_731", "df": df_daily_731, "ds_kind": "date"},
        {"name": "auto_daily_730", "df": df_daily_730, "ds_kind": "date"},
        {"name": "auto_daily_90", "df": df_daily_90, "ds_kind": "date"},
        {"name": "auto_hourly_1440", "df": df_hourly_1440, "ds_kind": "timestamp"},
        {"name": "auto_monthly_120", "df": df_monthly_120, "ds_kind": "date"},
        {
            "name": "auto_logistic_500",
            "df": df_logistic_500,
            "ds_kind": "date",
            "prophet_kwargs": {"growth": "logistic"},
        },
        {
            "name": "custom_monthly_daily_731",
            "df": df_daily_731,
            "ds_kind": "date",
            "prophet_kwargs": {"seasonality_mode": "additive", "seasonality_prior_scale": 10.0},
            "added_seasonalities": [
                {
                    "name": "monthly",
                    "period": 30.5,
                    "fourier_order": 5,
                    "prior_scale": 5.0,
                    "mode": "multiplicative",
                }
            ],
        },
        {
            "name": "conditional_seasonality_daily_731",
            "df": df_cond,
            "ds_kind": "date",
            "prophet_kwargs": {"weekly_seasonality": False},
            "added_seasonalities": [
                {
                    "name": "weekly_summer",
                    "period": 7.0,
                    "fourier_order": 3,
                    "prior_scale": 8.0,
                    "mode": "additive",
                    "condition_name": "is_summer",
                },
                {
                    "name": "weekly_winter",
                    "period": 7.0,
                    "fourier_order": 3,
                    "prior_scale": 4.0,
                    "mode": "multiplicative",
                    "condition_name": "is_winter",
                },
            ],
            "future_df": fut_cond,
        },
        {
            "name": "holiday_730_windows_and_regressors",
            "df": df_holiday_730,
            "ds_kind": "date",
            "prophet_kwargs": {
                "seasonality_mode": "additive",
                "holidays_mode": "multiplicative",
                "holidays_prior_scale": 10.0,
            },
            "holidays": holidays_730,
            "added_regressors": [
                {"name": "reg1", "prior_scale": 2.5, "standardize": "auto", "mode": "additive"},
                {"name": "reg2", "prior_scale": 6.0, "standardize": "auto", "mode": "multiplicative"},
            ],
            "future_df": fut_hol,
        },
        {
            "name": "regressor_standardization_modes",
            "df": df_regs,
            "ds_kind": "date",
            "prophet_kwargs": {"weekly_seasonality": False, "holidays_prior_scale": 7.5},
            "added_regressors": [
                {"name": "r_cont_auto", "standardize": "auto", "mode": "additive"},
                {"name": "r_bin_auto", "prior_scale": 3.0, "standardize": "auto", "mode": "additive"},
                {"name": "r_bin_force", "prior_scale": 4.0, "standardize": True, "mode": "multiplicative"},
                {"name": "r_cont_no", "prior_scale": 5.0, "standardize": False, "mode": "additive"},
                {"name": "r_const", "prior_scale": 2.0, "standardize": True, "mode": "additive"},
            ],
            "future_df": fut_regs,
        },
        {
            "name": "hourly_with_holiday",
            "df": df_hourly_1440,
            "ds_kind": "timestamp",
            "prophet_kwargs": {"holidays_prior_scale": 10.0},
            "holidays": holidays_hourly,
        },
        {
            "name": "holiday_outside_history",
            "df": df_daily_90,
            "ds_kind": "date",
            "prophet_kwargs": {"yearly_seasonality": False, "weekly_seasonality": False, "daily_seasonality": False},
            "holidays": holidays_outside,
        },
        {
            "name": "zeros_dummy_no_features",
            "df": df_daily_90,
            "ds_kind": "date",
            "prophet_kwargs": {"yearly_seasonality": False, "weekly_seasonality": False, "daily_seasonality": False},
        },
        {
            "name": "override_builtin_yearly",
            "df": df_daily_731,
            "ds_kind": "date",
            "prophet_kwargs": {"yearly_seasonality": "auto"},
            "added_seasonalities": [
                {"name": "yearly", "period": 365.25, "fourier_order": 4, "prior_scale": 6.0, "mode": "additive"}
            ],
        },
    ]
    cases = [_run_feature_case(spec) for spec in case_specs]

    data = {
        "prophet_version": prophet.__version__,
        "cmdstanpy_version": cmdstanpy.__version__,
        "pandas_version": pd.__version__,
        "numpy_version": np.__version__,
        "fourier_cases": fourier_cases,
        "feature_cases": cases,
    }
    out_path = OUT_DIR / "prophet_features.json"
    with out_path.open("w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=2, allow_nan=False)
        fh.write("\n")
    return data


def _to_stan_json(d: dict[str, Any]) -> dict[str, Any]:
    out: dict[str, Any] = {}
    for k, v in d.items():
        if isinstance(v, (pd.Series, pd.DataFrame)):
            out[k] = v.to_numpy().tolist()
        elif isinstance(v, np.ndarray):
            out[k] = v.tolist()
        elif isinstance(v, (np.floating, np.integer)):
            out[k] = v.item()
        else:
            out[k] = v
    return out


def _eval_stan_log_prob(
    csm: cmdstanpy.CmdStanModel,
    par: dict[str, Any],
    dat_json: dict[str, Any],
    *,
    jacobian: bool = False,
    sig_figs: int | None = 17,
) -> tuple[float, dict[str, Any]]:
    n_cp = len(par["delta"])
    n_reg = len(par["beta"])
    kwargs: dict[str, Any] = {
        "params": _to_stan_json(par),
        "data": dat_json,
        "jacobian": jacobian,
    }
    if sig_figs is not None:
        kwargs["sig_figs"] = sig_figs
    row = csm.log_prob(**kwargs).iloc[0]
    lp = _fmt_float(row["lp__"])
    grad = {
        "k": _fmt_float(row["g_k"]),
        "m": _fmt_float(row["g_m"]),
        "delta": [_fmt_float(row[f"g_delta.{i + 1}"]) for i in range(n_cp)],
        "sigma_obs": _fmt_float(row["g_sigma_obs"]),
        "beta": [_fmt_float(row[f"g_beta.{j + 1}"]) for j in range(n_reg)],
    }
    return lp, grad


def _dropped_constant(dat: dict[str, Any]) -> float:
    n_t = int(dat["T"])
    n_s = int(dat["S"])
    n_k = int(dat["K"])
    tau = float(dat["tau"])
    sigmas = np.asarray(dat["sigmas"], dtype=np.float64)
    return _fmt_float(
        -0.5 * (n_t + n_k + 3) * math.log(2.0 * math.pi)
        - 2.0 * math.log(5.0)
        - math.log(0.5)
        - n_s * math.log(2.0 * tau)
        - float(np.sum(np.log(sigmas)))
    )


def _make_perturbations(
    init_par: dict[str, Any],
    fit_par: dict[str, Any],
    growth: str,
    seed: int,
) -> list[tuple[str, dict[str, Any]]]:
    rng = np.random.default_rng(seed)
    k0 = float(fit_par["k"])
    m0 = float(fit_par["m"])
    d0 = np.asarray(fit_par["delta"], dtype=np.float64)
    b0 = np.asarray(fit_par["beta"], dtype=np.float64)
    n_cp = len(d0)
    n_reg = len(b0)

    def _safe_delta(scale: float, sparse: bool = False) -> list[float]:
        raw = rng.uniform(low=-scale, high=scale, size=n_cp)
        # Keep non-zero entries well away from 0 so centered finite-diff tests do not cross the kink
        raw = np.where(np.abs(raw) < 0.25 * scale, np.where(raw >= 0.0, 0.35 * scale, -0.35 * scale), raw)
        if sparse and n_cp > 1:
            raw[::2] = 0.0
        if growth == "logistic":
            # Ensure every cumulative segment rate k + cumsum(delta) stays safely bounded away from 0
            k_base = k0 if abs(k0) >= 0.25 else (0.5 if k0 >= 0.0 else -0.5)
            cum = k_base + np.cumsum(raw)
            for idx in range(n_cp):
                if abs(cum[idx]) < 0.2:
                    raw[idx] += 0.35 if k_base >= 0.0 else -0.35
                    cum = k_base + np.cumsum(raw)
        return [_fmt_float(x) for x in raw.tolist()]

    def _rand_beta(scale: float) -> list[float]:
        raw = b0 + rng.uniform(low=-scale, high=scale, size=n_reg)
        return [_fmt_float(x) for x in raw.tolist()]

    k_safe = k0 if (growth != "logistic" or abs(k0) >= 0.25) else (0.5 if k0 >= 0.0 else -0.5)
    p1 = {
        "k": _fmt_float(k_safe + 0.15),
        "m": _fmt_float(m0 - 0.08),
        "delta": _safe_delta(0.08, sparse=False),
        "sigma_obs": 0.35,
        "beta": _rand_beta(0.12),
    }
    p2 = {
        "k": _fmt_float(k_safe - 0.12 if growth != "logistic" else k_safe + 0.30),
        "m": _fmt_float(m0 + 0.14),
        "delta": _safe_delta(0.15, sparse=False),
        "sigma_obs": 0.12,
        "beta": _rand_beta(0.25),
    }
    p3 = {
        "k": _fmt_float(float(init_par["k"]) + 0.05),
        "m": _fmt_float(float(init_par["m"]) - 0.04),
        "delta": _safe_delta(0.06, sparse=True),
        "sigma_obs": 0.75,
        "beta": _rand_beta(0.05),
    }
    p4 = {
        "k": _fmt_float(k_safe + 0.22),
        "m": _fmt_float(m0 - 0.20),
        "delta": [_fmt_float(x) for x in (d0 + np.where(np.arange(n_cp) % 2 == 0, 0.04, -0.04)).tolist()]
        if growth != "logistic"
        else _safe_delta(0.10, sparse=False),
        "sigma_obs": 1.8,
        "beta": _rand_beta(0.18),
    }
    return [
        ("perturb_1", p1),
        ("perturb_2", p2),
        ("perturb_3", p3),
        ("perturb_4", p4),
    ]


_LOGPOST_MODEL_OPT_KEYS = (
    "growth",
    "scaling",
    "n_changepoints",
    "changepoint_range",
    "changepoint_prior_scale",
    "yearly_seasonality",
    "weekly_seasonality",
    "daily_seasonality",
    "seasonality_mode",
    "holidays_mode",
    "seasonality_prior_scale",
    "holidays_prior_scale",
)


def _map_params(model: Prophet) -> dict[str, Any]:
    params = {}
    for key in ("k", "m", "delta", "sigma_obs", "beta"):
        values = np.asarray(model.params[key])
        if key in ("delta", "beta"):
            params[key] = [_fmt_float(x) for x in values.ravel()]
        else:
            params[key] = _fmt_float(values.item())
    return params


def _run_logpost_case(
    csm: cmdstanpy.CmdStanModel,
    spec: dict[str, Any],
    seed: int,
) -> dict[str, Any]:
    df: pd.DataFrame = spec["df"]
    ds_kind: str = spec["ds_kind"]
    prophet_kwargs: dict[str, Any] = spec.get("prophet_kwargs", {})
    added_s: list[dict[str, Any]] = spec.get("added_seasonalities", [])
    added_r: list[dict[str, Any]] = spec.get("added_regressors", [])
    holidays: pd.DataFrame | None = spec.get("holidays")

    kwargs = dict(prophet_kwargs)
    if holidays is not None:
        kwargs["holidays"] = holidays.copy()

    # Preprocess on a fresh Prophet object to get Stan inputs & initial params
    m_prep = Prophet(**kwargs)
    for sp in added_s:
        m_prep.add_seasonality(**sp)
    for rp in added_r:
        m_prep.add_regressor(**rp)
    mi = m_prep.preprocess(df=df.copy())
    dat = dataclasses.asdict(mi)
    dat_json = _to_stan_json(dat)
    init_raw = dataclasses.asdict(m_prep.calculate_initial_params(num_total_regressors=mi.K))
    init_par = {
        "k": _fmt_float(init_raw["k"]),
        "m": _fmt_float(init_raw["m"]),
        "delta": [_fmt_float(x) for x in np.asarray(init_raw["delta"], dtype=np.float64).tolist()],
        "sigma_obs": _fmt_float(init_raw["sigma_obs"]),
        "beta": [_fmt_float(x) for x in np.asarray(init_raw["beta"], dtype=np.float64).tolist()],
    }

    # Fit a second identical Prophet object to get the MAP optimum on Stan's parameterisation
    m_fit = Prophet(**kwargs)
    for sp in added_s:
        m_fit.add_seasonality(**sp)
    for rp in added_r:
        m_fit.add_regressor(**rp)
    m_fit.fit(df=df.copy())
    fit_par = _map_params(m_fit)

    n_cp = int(dat["S"])
    n_reg = int(dat["K"])
    points_spec: list[tuple[str, dict[str, Any]]] = [
        ("initial", init_par),
        ("fitted", fit_par),
        *_make_perturbations(init_par, fit_par, m_prep.growth, seed),
    ]

    points_out: list[dict[str, Any]] = []
    for label, par in points_spec:
        lp, grad = _eval_stan_log_prob(
            csm=csm,
            par=par,
            dat_json=dat_json,
            jacobian=False,
            sig_figs=17,
        )
        points_out.append(
            {
                "label": label,
                "params": par,
                "lp": lp,
                "grad_unconstrained": grad,
            }
        )

    y_arr = np.asarray(dat["y"], dtype=np.float64)
    t_arr = np.asarray(dat["t"], dtype=np.float64)
    cap_arr = np.asarray(dat["cap"], dtype=np.float64)
    x_arr = np.asarray(dat["X"], dtype=np.float64)
    sample_idx = _sample_indices(len(y_arr), max_rows=30)

    data_summary = {
        "T": int(dat["T"]),
        "S": n_cp,
        "K": n_reg,
        "tau": _fmt_float(dat["tau"]),
        "trend_indicator": int(dat["trend_indicator"]),
        "t_change": [_fmt_float(x) for x in np.asarray(dat["t_change"], dtype=np.float64).tolist()],
        "sigmas": [_fmt_float(x) for x in np.asarray(dat["sigmas"], dtype=np.float64).tolist()],
        "s_a": [_fmt_float(x) for x in np.asarray(dat["s_a"], dtype=np.float64).tolist()],
        "s_m": [_fmt_float(x) for x in np.asarray(dat["s_m"], dtype=np.float64).tolist()],
        "sample_idx": sample_idx,
        "y_sample": [_fmt_float(y_arr[i]) for i in sample_idx],
        "t_sample": [_fmt_float(t_arr[i]) for i in sample_idx],
        "cap_sample": [_fmt_float(cap_arr[i]) for i in sample_idx],
        "X_sample": [[_fmt_float(v) for v in x_arr[i].tolist()] for i in sample_idx],
    }

    return {
        "name": spec["name"],
        "ds_kind": ds_kind,
        "input": _serialize_df_input(df, ds_kind),
        "bool_cols": [c for c in df.columns if df[c].dtype == bool],
        "model_opts": {k: prophet_kwargs[k] for k in _LOGPOST_MODEL_OPT_KEYS if k in prophet_kwargs},
        "holidays": _serialize_holidays(holidays, ds_kind),
        "added_seasonalities": added_s,
        "added_regressors": added_r,
        "data_summary": data_summary,
        "dropped_constant": _dropped_constant(dat),
        "init_par": init_par,
        "points": points_out,
        "_sentinel_dat": dat_json,
    }


def gen_prophet_logpost() -> dict[str, Any]:
    """Generate reference fixtures for Wave P3 (Stan log posterior and analytic gradient)."""
    exe = Path(prophet.__file__).parent / "stan_model" / "prophet_model.bin"
    csm = cmdstanpy.CmdStanModel(exe_file=str(exe))

    df_daily_731 = _make_daily_series(n_rows=731, start="2020-01-01", seed=20260101)
    df_daily_730 = _make_daily_series(n_rows=730, start="2020-01-01", seed=20260102)
    df_daily_90 = _make_daily_series(n_rows=90, start="2022-01-01", seed=20260103)
    df_hourly_1440 = _make_hourly_1440()
    df_monthly_120 = _make_monthly_120()
    df_logistic_500, _ = _make_logistic_500()
    df_holiday_730, holidays_730 = _make_holiday_730_with_features()

    case_specs: list[dict[str, Any]] = [
        {"name": "daily_731", "df": df_daily_731, "ds_kind": "date"},
        {
            "name": "daily_730_multiplicative",
            "df": df_daily_730,
            "ds_kind": "date",
            "prophet_kwargs": {"seasonality_mode": "multiplicative"},
        },
        {"name": "daily_90", "df": df_daily_90, "ds_kind": "date"},
        {
            "name": "daily_90_flat",
            "df": df_daily_90,
            "ds_kind": "date",
            "prophet_kwargs": {"growth": "flat"},
        },
        {
            "name": "daily_90_zero_cp_no_seas",
            "df": df_daily_90,
            "ds_kind": "date",
            "prophet_kwargs": {
                "n_changepoints": 0,
                "yearly_seasonality": False,
                "weekly_seasonality": False,
                "daily_seasonality": False,
            },
        },
        {"name": "hourly_1440", "df": df_hourly_1440, "ds_kind": "timestamp"},
        {"name": "monthly_120", "df": df_monthly_120, "ds_kind": "date"},
        {
            "name": "logistic_500",
            "df": df_logistic_500,
            "ds_kind": "date",
            "prophet_kwargs": {"growth": "logistic"},
        },
        {
            "name": "holiday_730",
            "df": df_holiday_730,
            "ds_kind": "date",
            "prophet_kwargs": {
                "seasonality_mode": "additive",
                "holidays_mode": "multiplicative",
                "holidays_prior_scale": 10.0,
            },
            "holidays": holidays_730,
            "added_regressors": [
                {"name": "reg1", "prior_scale": 2.5, "standardize": "auto", "mode": "additive"},
                {"name": "reg2", "prior_scale": 6.0, "standardize": "auto", "mode": "multiplicative"},
            ],
        },
    ]

    cases: list[dict[str, Any]] = []
    sentinel_src: dict[str, Any] | None = None
    for idx, spec in enumerate(case_specs):
        res = _run_logpost_case(csm=csm, spec=spec, seed=20260301 + idx)
        dat_json = res.pop("_sentinel_dat")
        if spec["name"] == "daily_731":
            sentinel_src = {"case": res, "dat_json": dat_json}
        cases.append(res)

    if sentinel_src is None:
        raise AssertionError("daily_731 sentinel case missing")
    scase = sentinel_src["case"]
    sdat = sentinel_src["dat_json"]
    pt_a = scase["points"][0]
    pt_b = scase["points"][1]
    lp_def_sig_a, _ = _eval_stan_log_prob(
        csm=csm, par=pt_a["params"], dat_json=sdat, jacobian=False, sig_figs=None
    )
    lp_def_sig_b, _ = _eval_stan_log_prob(
        csm=csm, par=pt_b["params"], dat_json=sdat, jacobian=False, sig_figs=None
    )
    lp_def_jac_a, _ = _eval_stan_log_prob(
        csm=csm, par=pt_a["params"], dat_json=sdat, jacobian=True, sig_figs=17
    )
    lp_def_jac_b, _ = _eval_stan_log_prob(
        csm=csm, par=pt_b["params"], dat_json=sdat, jacobian=True, sig_figs=17
    )
    diff_sig17 = pt_b["lp"] - pt_a["lp"]
    diff_def_sig = lp_def_sig_b - lp_def_sig_a
    diff_def_jac = lp_def_jac_b - lp_def_jac_a
    if abs(diff_def_sig - diff_sig17) <= 1e-9:
        raise AssertionError("Default-precision sentinel did not exceed 1e-9 gate")
    if abs(diff_def_jac - diff_sig17) <= 1e-9:
        raise AssertionError("Default-jacobian sentinel did not exceed 1e-9 gate")

    data = {
        "prophet_version": prophet.__version__,
        "cmdstanpy_version": cmdstanpy.__version__,
        "pandas_version": pd.__version__,
        "numpy_version": np.__version__,
        "oracle_settings": {
            "stan_exe": "prophet/stan_model/prophet_model.bin",
            "jacobian": False,
            "sig_figs": 17,
            "params_scale": "constrained",
            "sentinel": {
                "series": "daily_731",
                "point_a": pt_a["label"],
                "point_b": pt_b["label"],
                "lp_default_sig_figs_a": lp_def_sig_a,
                "lp_default_sig_figs_b": lp_def_sig_b,
                "lp_default_jacobian_a": lp_def_jac_a,
                "lp_default_jacobian_b": lp_def_jac_b,
                "lp_sig17_a": pt_a["lp"],
                "lp_sig17_b": pt_b["lp"],
            },
        },
        "cases": cases,
    }
    out_path = OUT_DIR / "prophet_logpost.json"
    with out_path.open("w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=2, allow_nan=False)
        fh.write("\n")
    return data


def _fit_case(
    csm: cmdstanpy.CmdStanModel,
    series: tuple[str, pd.DataFrame, str, int],
    config: str,
) -> dict[str, Any]:
    name, df, freq, horizon = series
    kind = "timestamp" if freq == "h" else "date"
    train = df[["ds", "y"]].copy()
    context = pd.DataFrame(index=range(len(train) + horizon))
    opts = {}
    regressors = []
    holidays = None
    if config == "multiplicative":
        opts["seasonality_mode"] = "multiplicative"
    elif config == "logistic":
        opts["growth"] = "logistic"
        if name == "logistic_500":
            _, capacity = _make_logistic_500()
            context = capacity[["cap", "floor"]].copy()
        else:
            context["cap"] = 1.5 * train["y"].max()
            context["floor"] = 0.0
    elif config == "holidays":
        opts["holidays_mode"] = "multiplicative"
        holiday_data, holidays = _make_holiday_730_with_features()
        if name != "holiday_730":
            rows = np.linspace(2, len(train) - 3, len(holidays), dtype=int)
            holidays["ds"] = train["ds"].iloc[rows].dt.normalize().to_numpy()
        for col, scale, mode in (("reg1", 2.5, "additive"), ("reg2", 6.0, "multiplicative")):
            context[col] = np.resize(holiday_data[col].to_numpy(), len(context))
            regressors.append({"name": col, "prior_scale": scale, "standardize": "auto", "mode": mode})
    train = train.join(context)

    def model() -> Prophet:
        m = Prophet(**opts, holidays=holidays, uncertainty_samples=0)
        for reg in regressors:
            m.add_regressor(**reg)
        return m

    data = _to_stan_json(dataclasses.asdict(model().preprocess(df=train.copy())))
    fitted = model().fit(df=train.copy())
    params = _map_params(fitted)
    lp, _ = _eval_stan_log_prob(csm=csm, par=params, dat_json=data, jacobian=False, sig_figs=17)
    future = fitted.make_future_dataframe(periods=horizon, freq=freq, include_history=True)
    future = future.join(context)
    forecast = fitted.predict(df=future)
    return {
        "name": f"{name}_{config}",
        "ds_kind": kind,
        "freq": freq,
        "periods": horizon,
        "model_opts": opts,
        "holidays": _serialize_holidays(holidays, kind),
        "added_regressors": regressors,
        "input": _serialize_df_input(train, kind),
        "params": params,
        "lp__": lp,
        "y_scale": _fmt_float(fitted.y_scale),
        "future": _serialize_df_input(future, kind),
        "forecast": _serialize_df_input(forecast, kind),
    }


def gen_prophet_fit() -> dict[str, Any]:
    """Deterministic MAP fits and full history plus out-of-sample forecasts."""
    exe = Path(prophet.__file__).parent / "stan_model" / "prophet_model.bin"
    csm = cmdstanpy.CmdStanModel(exe_file=str(exe))
    logistic, _ = _make_logistic_500()
    holiday_data, _ = _make_holiday_730_with_features()
    series = [
        ("daily_731", _make_daily_series(731, start="2020-01-01", seed=20260101), "D", 30),
        ("daily_730", _make_daily_series(730, start="2020-01-01", seed=20260102), "D", 30),
        ("daily_90", _make_daily_series(90, start="2022-01-01", seed=20260103), "D", 14),
        ("hourly_1440", _make_hourly_1440(), "h", 48),
        ("monthly_120", _make_monthly_120(), "MS", 12),
        ("logistic_500", logistic, "D", 30),
        ("holiday_730", holiday_data, "D", 30),
    ]
    cases = [
        _fit_case(csm, spec, config)
        for spec in series
        for config in ("default", "multiplicative", "logistic", "holidays")
    ]
    data = {
        "prophet_version": prophet.__version__,
        "cmdstanpy_version": cmdstanpy.__version__,
        "pandas_version": pd.__version__,
        "numpy_version": np.__version__,
        "oracle_settings": {"jacobian": False, "sig_figs": 17, "params_scale": "constrained"},
        "cases": cases,
    }
    with (OUT_DIR / "prophet_fit.json").open("w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=2, allow_nan=False)
        fh.write("\n")
    return data


def gen_prophet_util() -> dict[str, Any]:
    """Score a saved model across a holiday with both kinds of regressor."""
    df, holidays = _make_holiday_730_with_features()
    m = Prophet(holidays=holidays, n_changepoints=3, uncertainty_samples=100)
    m.add_seasonality(name="cycle", period=30.5, fourier_order=2)
    m.add_regressor(name="reg1", mode="additive")
    m.add_regressor(name="reg2", mode="multiplicative")
    m.fit(df=df.iloc[:68].copy(), seed=71)
    saved = model_to_json(model=m)
    warm = warm_start_params(m=m)
    bits = {
        key: [struct.pack(">d", x).hex() for x in np.atleast_1d(value)]
        for key, value in warm.items()
    }
    minimal = json.loads(saved)
    for key in ("history", "history_dates", "changepoints", "train_component_cols",
                "train_holiday_names", "fit_kwargs", "component_modes", "scaling",
                "y_min", "holidays_mode", "__prophet_version"):
        del minimal[key]
    m.uncertainty_samples = 0
    future = df.iloc[68:82].drop(columns="y")
    data = {
        "prophet_version": prophet.__version__,
        "model": saved,
        "minimal": json.dumps(minimal, allow_nan=False),
        "bits": bits,
        "coefficients": regressor_coefficients(m=m).to_dict(orient="list"),
        "future": _serialize_df_input(future, "date"),
        "forecast": _serialize_df_input(m.predict(df=future), "date"),
    }
    with (OUT_DIR / "prophet_util.json").open("w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=2, allow_nan=False)
        fh.write("\n")
    return data


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate Prophet reference fixtures.")
    parser.add_argument(
        "--only",
        choices=("trend", "features", "logpost", "fit", "util"),
        default=None,
        help="Generate only the selected fixture file.",
    )
    args = parser.parse_args()
    if args.only is None or args.only == "trend":
        gen_prophet_trend()
    if args.only is None or args.only == "features":
        gen_prophet_features()
    if args.only is None or args.only == "logpost":
        gen_prophet_logpost()
    if args.only is None or args.only == "fit":
        gen_prophet_fit()
    if args.only is None or args.only == "util":
        gen_prophet_util()


if __name__ == "__main__":
    main()
