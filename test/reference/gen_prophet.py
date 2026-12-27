#!/usr/bin/env python3
"""Generate reference fixtures for qforecast.prophet tie-out tests.

Uses pinned prophet 1.6.0 / cmdstanpy 2.0.0 / numpy / pandas (see
requirements.lock) to produce ground-truth JSON fixtures under
test/reference/. Every reference function is called with keyword arguments.
"""
from __future__ import annotations

import json
import logging
import math
from pathlib import Path
from typing import Any

import cmdstanpy
import numpy as np
import pandas as pd
import prophet
from prophet import Prophet

OUT_DIR = Path(__file__).resolve().parent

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


def _run_fitted_trend_config(
    *,
    name: str,
    df: pd.DataFrame,
    ds_kind: str,
    freq: str,
    horizon: int,
    prophet_kwargs: dict[str, Any],
    future_cap_floor: pd.DataFrame | None = None,
) -> dict[str, Any]:
    work_df = df.copy()
    m = Prophet(**prophet_kwargs)
    m.fit(df=work_df)

    hist = m.history
    growth = m.growth
    if growth == "linear":
        k_init, m_init = Prophet.linear_growth_init(df=hist)
    elif growth == "logistic":
        k_init, m_init = Prophet.logistic_growth_init(df=hist)
    else:
        k_init, m_init = Prophet.flat_growth_init(df=hist)

    future = m.make_future_dataframe(periods=horizon, freq=freq, include_history=True)
    if growth == "logistic":
        if future_cap_floor is None:
            raise AssertionError("future_cap_floor required for logistic growth")
        future = future.merge(future_cap_floor, on="ds", how="left")
        if not m.logistic_floor and "floor" in future.columns:
            future = future.drop(columns=["floor"])

    future_scaled = m.setup_dataframe(df=future.copy(), initialize_scales=False)
    pred_trend = m.predict_trend(df=future_scaled)

    k_val = _fmt_float(np.nanmean(m.params["k"]))
    m_val = _fmt_float(np.nanmean(m.params["m"]))
    deltas = np.nanmean(m.params["delta"], axis=0)
    cp_t = np.asarray(m.changepoints_t, dtype=np.float64)
    fut_t = future_scaled["t"].to_numpy(dtype=np.float64)

    if growth == "linear":
        static_trend = Prophet.piecewise_linear(
            t=fut_t,
            deltas=deltas,
            k=k_val,
            m=m_val,
            changepoint_ts=cp_t,
        )
    elif growth == "logistic":
        static_trend = Prophet.piecewise_logistic(
            t=fut_t,
            cap=future_scaled["cap_scaled"].to_numpy(dtype=np.float64),
            deltas=deltas,
            k=k_val,
            m=m_val,
            changepoint_ts=cp_t,
        )
    else:
        static_trend = Prophet.flat_trend(t=fut_t, m=m_val)

    # Sanity check: predict_trend == static_trend * y_scale + floor
    rebuilt = static_trend * float(m.y_scale) + future_scaled["floor"].to_numpy(dtype=np.float64)
    if float(np.max(np.abs(rebuilt - pred_trend))) > 1e-12:
        raise AssertionError(f"static_trend mismatch in {name}")

    # Sample rows for future trend evaluation to keep fixture JSON compact while covering full span + future tail
    hist_n = len(hist)
    tail_idx = list(range(max(0, len(future_scaled) - horizon - 5), len(future_scaled)))
    head_idx = _sample_indices(hist_n, max_rows=45)
    eval_idx = sorted(set(head_idx + tail_idx))

    cfg_opts: dict[str, Any] = {
        "growth": m.growth,
        "scaling": m.scaling,
        "n_changepoints_in": int(prophet_kwargs.get("n_changepoints", 25)),
    }
    if "changepoint_range" in prophet_kwargs:
        cr = prophet_kwargs["changepoint_range"]
        if isinstance(cr, tuple):
            cfg_opts["changepoint_range"] = [_fmt_time(cr[0], ds_kind), _fmt_time(cr[1], ds_kind)]
        else:
            cfg_opts["changepoint_range"] = _fmt_float(cr)
    else:
        cfg_opts["changepoint_range"] = 0.8
    if "changepoints" in prophet_kwargs and prophet_kwargs["changepoints"] is not None:
        cfg_opts["changepoints"] = [_fmt_time(x, ds_kind) for x in prophet_kwargs["changepoints"]]
    else:
        cfg_opts["changepoints"] = None
    cfg_opts["drop_floor"] = bool(growth == "logistic" and "floor" not in df.columns)

    hist_sample_idx = _sample_indices(hist_n, max_rows=40)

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
    if growth == "logistic":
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
    if m.growth == "linear":
        k_init, m_init = Prophet.linear_growth_init(df=hist)
    elif m.growth == "logistic":
        k_init, m_init = Prophet.logistic_growth_init(df=hist)
    else:
        k_init, m_init = Prophet.flat_growth_init(df=hist)

    cfg_opts: dict[str, Any] = {
        "growth": m.growth,
        "scaling": m.scaling,
        "n_changepoints_in": int(prophet_kwargs.get("n_changepoints", 25)),
    }
    if "changepoint_range" in prophet_kwargs:
        cr = prophet_kwargs["changepoint_range"]
        if isinstance(cr, tuple):
            cfg_opts["changepoint_range"] = [_fmt_time(cr[0], ds_kind), _fmt_time(cr[1], ds_kind)]
        else:
            cfg_opts["changepoint_range"] = _fmt_float(cr)
    else:
        cfg_opts["changepoint_range"] = 0.8
    if "changepoints" in prophet_kwargs and prophet_kwargs["changepoints"] is not None:
        cfg_opts["changepoints"] = [_fmt_time(x, ds_kind) for x in prophet_kwargs["changepoints"]]
    else:
        cfg_opts["changepoints"] = None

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
                    ds_kind=ds_kind,
                    freq=spec["freq"],
                    horizon=spec["horizon"],
                    prophet_kwargs=kwargs,
                    future_cap_floor=spec.get("future_cap_floor"),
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


def main() -> None:
    gen_prophet_trend()


if __name__ == "__main__":
    main()
