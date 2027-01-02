#!/usr/bin/env python3
"""Generate reference fixtures for qforecast.mlf tie-out tests.

Uses pinned mlforecast/coreforecast/pandas/numpy (see requirements.lock) to
produce ground-truth JSON fixtures under test/reference/. Every reference
function is called with keyword arguments only.
"""
from __future__ import annotations

import json
import math
import operator
import os
from pathlib import Path
from typing import Any

import coreforecast
import mlforecast
import numpy as np
import pandas as pd
from mlforecast import MLForecast
from mlforecast.lag_transforms import (
    Combine,
    ExpandingMax,
    ExpandingMean,
    ExpandingMin,
    ExpandingQuantile,
    ExpandingStd,
    ExponentiallyWeightedMean,
    LookupLag,
    Offset,
    RollingMax,
    RollingMean,
    RollingMin,
    RollingQuantile,
    RollingStd,
    SeasonalRollingMax,
    SeasonalRollingMean,
    SeasonalRollingMin,
    SeasonalRollingQuantile,
    SeasonalRollingStd,
)
from mlforecast.target_transforms import (
    Differences,
    GlobalSklearnTransformer,
    LocalMinMaxScaler,
    LocalRobustScaler,
    LocalStandardScaler,
)
from sklearn.base import BaseEstimator
from sklearn.preprocessing import StandardScaler

OUT_DIR = Path(os.environ.get("QFORECAST_FIXTURE_OUT_DIR") or Path(__file__).resolve().parent)


def _fmt_float(val: Any) -> float | None:
    if pd.isna(val):
        return None
    fval = float(val)
    if math.isnan(fval) or math.isinf(fval):
        raise ValueError(f"Non-finite value in fixture: {val}")
    return fval


def _sample_indices(n: int, edge: int = 20) -> list[int]:
    if n <= 2 * edge:
        return list(range(n))
    return list(range(edge)) + list(range(n - edge, n))


def _make_daily_panel() -> pd.DataFrame:
    """6 ragged daily series: 5 of 60-200 points + 1 shorter than longest lag (14)."""
    rng = np.random.default_rng(20261227)
    end_date = pd.Timestamp("2020-07-18")
    specs = [
        ("d0", 60, 20.0, 0.15),
        ("d1", 90, 50.0, -0.08),
        ("d2", 120, 100.0, 0.25),
        ("d3", 160, 35.0, 0.05),
        ("d4", 200, 80.0, 0.12),
        ("d5", 10, 15.0, 0.50),  # shorter than lag 14 and window 28
    ]
    p1_pool = ["A", "B", "C", "D"]
    rows: list[dict[str, Any]] = []
    for s_idx, (uid, n, base, slope) in enumerate(specs):
        dates = pd.date_range(end=end_date, periods=n, freq="D")
        for t, ds in enumerate(dates):
            val = round(
                base
                + slope * t
                + 6.0 * math.sin(2.0 * math.pi * t / 7.0 + 0.5 * s_idx)
                + 3.0 * math.cos(2.0 * math.pi * t / 28.0)
                + float(rng.normal(loc=0.0, scale=1.8)),
                6,
            )
            # Ensure repeated and varied buckets across both single and pair partitions
            p1 = p1_pool[(t * 3 + s_idx) % len(p1_pool)]
            if t == n - 1:
                p1 = "RARE"  # appears only once at the very end
            p2 = int((t + s_idx) % 3) + 1
            rows.append({"unique_id": uid, "ds": ds, "y": val, "p1": p1, "p2": p2})
    return pd.DataFrame(rows)


def _make_monthly_panel() -> pd.DataFrame:
    """4 monthly series for season_length=12 checks."""
    rng = np.random.default_rng(20261228)
    end_date = pd.Timestamp("2022-12-01")
    specs = [
        ("m0", 48, 30.0, 0.4),
        ("m1", 60, 75.0, 0.2),
        ("m2", 36, 45.0, -0.3),
        ("m3", 18, 25.0, 0.6),
    ]
    p1_pool = ["X", "Y", "Z"]
    rows: list[dict[str, Any]] = []
    for s_idx, (uid, n, base, slope) in enumerate(specs):
        dates = pd.date_range(end=end_date, periods=n, freq="MS")
        for t, ds in enumerate(dates):
            val = round(
                base
                + slope * t
                + 8.0 * math.sin(2.0 * math.pi * t / 12.0 + 0.3 * s_idx)
                + float(rng.normal(loc=0.0, scale=1.5)),
                6,
            )
            rows.append(
                {
                    "unique_id": uid,
                    "ds": ds,
                    "y": val,
                    "p1": p1_pool[(t + s_idx) % len(p1_pool)],
                    "p2": int((t % 2) + 1),
                }
            )
    return pd.DataFrame(rows)


def _make_constant_panel() -> pd.DataFrame:
    """Constant series for Std zero-variance checks."""
    dates = pd.date_range(start="2020-01-01", periods=30, freq="D")
    return pd.DataFrame(
        {
            "unique_id": ["c0"] * 30 + ["c1"] * 30,
            "ds": list(dates) * 2,
            "y": [42.0] * 30 + [100000.5] * 30,
            "p1": (["A", "B"] * 15) * 2,
            "p2": ([1, 1, 2] * 10) * 2,
        }
    )


_SIMPLE_KINDS: dict[type, str] = {
    ExpandingMean: "expanding_mean",
    ExpandingStd: "expanding_std",
    ExpandingMin: "expanding_min",
    ExpandingMax: "expanding_max",
}

_ROLLING_KINDS: dict[type, str] = {
    RollingMean: "rolling_mean",
    RollingStd: "rolling_std",
    RollingMin: "rolling_min",
    RollingMax: "rolling_max",
    RollingQuantile: "rolling_quantile",
}

_SEASONAL_ROLLING_KINDS: dict[type, str] = {
    SeasonalRollingMean: "seasonal_rolling_mean",
    SeasonalRollingStd: "seasonal_rolling_std",
    SeasonalRollingMin: "seasonal_rolling_min",
    SeasonalRollingMax: "seasonal_rolling_max",
    SeasonalRollingQuantile: "seasonal_rolling_quantile",
}


def _describe_rolling(tfm: Any, kind: str, *, seasonal: bool = False) -> dict[str, Any]:
    desc: dict[str, Any] = {"kind": kind}
    if hasattr(tfm, "p"):
        desc["p"] = float(tfm.p)
    if seasonal:
        desc["season_length"] = int(tfm.season_length)
    desc["window_size"] = int(tfm.window_size)
    desc["min_samples"] = None if tfm.min_samples is None else int(tfm.min_samples)
    return desc


def _describe_spec(tfm: Any) -> dict[str, Any]:
    t = type(tfm)
    desc: dict[str, Any] | None = None
    if t in _SIMPLE_KINDS:
        desc = {"kind": _SIMPLE_KINDS[t]}
    elif t in _ROLLING_KINDS:
        desc = _describe_rolling(tfm, _ROLLING_KINDS[t])
    elif t in _SEASONAL_ROLLING_KINDS:
        desc = _describe_rolling(tfm, _SEASONAL_ROLLING_KINDS[t], seasonal=True)
    elif isinstance(tfm, Offset):
        desc = {"kind": "offset", "n": int(tfm.n), "tfm": _describe_spec(tfm.tfm)}
    elif isinstance(tfm, Combine):
        desc = {
            "kind": "combine",
            "op": tfm.operator.__name__,
            "tfm1": _describe_spec(tfm.tfm1),
            "tfm2": _describe_spec(tfm.tfm2),
        }
    elif isinstance(tfm, LookupLag):
        desc = {"kind": "lookup_lag", "partition_by": list(tfm.partition_by)}
    elif isinstance(tfm, ExponentiallyWeightedMean):
        desc = {"kind": "ewm", "alpha": float(tfm.alpha)}
    elif isinstance(tfm, ExpandingQuantile):
        desc = {"kind": "expanding_quantile", "p": float(tfm.p)}
    if desc is None:
        raise TypeError(f"Unsupported lag transform: {t}")
    return desc


def _run_panel_fixture(
    name: str,
    df: pd.DataFrame,
    freq: str,
    lags: list[int],
    lag_transforms: dict[int, list[Any]],
) -> dict[str, Any]:
    mlf = MLForecast(
        models=[],
        freq=freq,
        lags=lags,
        lag_transforms=lag_transforms,
    )
    out = mlf.preprocess(df=df, static_features=[], dropna=False)
    base_cols = {"unique_id", "ds", "y", "p1", "p2"}
    feat_cols = [str(c) for c in out.columns if c not in base_cols]

    # Map every feature column to its exact spec + lag metadata
    specs_meta: list[dict[str, Any]] = [
        {"col": f"lag{lag}", "lag": int(lag), "spec": {"kind": "lag"}}
        for lag in lags
    ]
    for lag, tfms in lag_transforms.items():
        specs_meta.extend(
            {"col": tfm._get_name(lag), "lag": int(lag), "spec": _describe_spec(tfm)}
            for tfm in tfms
        )

    expected_cols = [m["col"] for m in specs_meta]
    if feat_cols != expected_cols:
        raise AssertionError(
            f"Feature column mismatch in {name}:\n  got:  {feat_cols}\n  want: {expected_cols}"
        )

    series_entries: list[dict[str, Any]] = []
    for uid in sorted(df["unique_id"].unique().tolist()):
        sub_in = df[df["unique_id"] == uid].sort_values(by="ds").reset_index(drop=True)
        sub_out = out[out["unique_id"] == uid].sort_values(by="ds").reset_index(drop=True)
        n = len(sub_in)
        idxs = _sample_indices(n=n, edge=20)
        features = {
            col: [_fmt_float(sub_out[col].iloc[i]) for i in idxs]
            for col in feat_cols
        }
        series_entries.append(
            {
                "id": str(uid),
                "n": int(n),
                "y": [_fmt_float(v) for v in sub_in["y"].tolist()],
                "p1": [str(v) for v in sub_in["p1"].tolist()],
                "p2": [int(v) for v in sub_in["p2"].tolist()],
                "sample_idx": idxs,
                "features": features,
            }
        )

    return {
        "name": name,
        "freq": freq,
        "lags": lags,
        "feature_specs": specs_meta,
        "series": series_entries,
    }


def _run_lookup_future_fixture() -> dict[str, Any]:
    """Generate recursive future X_df fixture for LookupLag with repeated & unseen buckets."""
    dates = pd.date_range(start="2020-01-01", periods=16, freq="D")
    df_train = pd.DataFrame(
        {
            "unique_id": ["s0"] * 16 + ["s1"] * 16,
            "ds": list(dates) * 2,
            "y": [
                10.0, 20.0, 15.0, 25.0, 30.0, 35.0, 40.0, 45.0,
                50.0, 55.0, 60.0, 65.0, 70.0, 75.0, 80.0, 85.0,
                100.0, 90.0, 110.0, 80.0, 120.0, 70.0, 130.0, 60.0,
                140.0, 50.0, 150.0, 40.0, 160.0, 30.0, 170.0, 20.0,
            ],
            "p1": (["A", "B", "A", "C", "B", "A", "C", "B"] * 2) * 2,
            "p2": ([1, 1, 2, 1, 2, 1, 2, 1] * 2) * 2,
        }
    )
    fut_dates = pd.date_range(start="2020-01-17", periods=8, freq="D")
    X_fut = pd.DataFrame(
        {
            "unique_id": ["s0"] * 8 + ["s1"] * 8,
            "ds": list(fut_dates) * 2,
            # Includes seen ("A","B","C"), unseen ("U"), then repeated ("U")
            "p1": [
                "A", "U", "B", "U", "C", "A", "U", "B",
                "B", "A", "W", "W", "C", "A", "W", "B",
            ],
            "p2": [1, 1, 2, 1, 9, 1, 1, 2, 2, 1, 1, 1, 2, 2, 1, 1],
        }
    )

    step_preds = {
        "s0": [91.0, 92.0, 93.0, 94.0, 95.0, 96.0, 97.0, 98.0],
        "s1": [201.0, 202.0, 203.0, 204.0, 205.0, 206.0, 207.0, 208.0],
    }
    recorded: list[dict[str, dict[str, float | None]]] = []

    class _StepRecorder(BaseEstimator):
        def fit(self, _X: pd.DataFrame, _y: pd.Series) -> _StepRecorder:
            self.step_ = 0
            return self

        def predict(self, X: pd.DataFrame) -> np.ndarray:
            k = self.step_
            self.step_ += 1
            step_map: dict[str, dict[str, float | None]] = {}
            uids = ["s0", "s1"]
            for i, uid in enumerate(uids):
                row = X.iloc[i]
                step_map[uid] = {
                    str(col): _fmt_float(row[col]) for col in X.columns
                }
            recorded.append(step_map)
            return np.array([step_preds["s0"][k], step_preds["s1"][k]], dtype=np.float64)

    lag_tfms = {
        1: [
            LookupLag(partition_by=["p1"]),
            LookupLag(partition_by=["p1", "p2"]),
            Offset(tfm=LookupLag(partition_by=["p1"]), n=2),
        ],
        2: [
            LookupLag(partition_by=["p1"]),
        ],
    }
    mlf = MLForecast(
        models={"rec": _StepRecorder()},
        freq="D",
        lags=[1],
        lag_transforms=lag_tfms,
    )
    mlf.fit(df=df_train, static_features=[])
    mlf.predict(h=8, X_df=X_fut)

    feature_specs = [
        {"col": "partby_p1_lookup_lag1", "lag": 1, "spec": {"kind": "lookup_lag", "partition_by": ["p1"]}},
        {"col": "partby_p1__p2_lookup_lag1", "lag": 1, "spec": {"kind": "lookup_lag", "partition_by": ["p1", "p2"]}},
        {"col": "partby_p1_lookup_lag3", "lag": 1, "spec": {"kind": "offset", "n": 2, "tfm": {"kind": "lookup_lag", "partition_by": ["p1"]}}},
        {"col": "partby_p1_lookup_lag2", "lag": 2, "spec": {"kind": "lookup_lag", "partition_by": ["p1"]}},
    ]

    series_out: list[dict[str, Any]] = []
    for uid in ["s0", "s1"]:
        tr = df_train[df_train["unique_id"] == uid].reset_index(drop=True)
        fu = X_fut[X_fut["unique_id"] == uid].reset_index(drop=True)
        feats_by_col = {
            fs["col"]: [recorded[step][uid][fs["col"]] for step in range(8)]
            for fs in feature_specs
        }
        series_out.append(
            {
                "id": uid,
                "train_y": [_fmt_float(v) for v in tr["y"].tolist()],
                "train_p1": [str(v) for v in tr["p1"].tolist()],
                "train_p2": [int(v) for v in tr["p2"].tolist()],
                "future_y": step_preds[uid],
                "future_p1": [str(v) for v in fu["p1"].tolist()],
                "future_p2": [int(v) for v in fu["p2"].tolist()],
                "expected_future_features": feats_by_col,
            }
        )

    return {
        "feature_specs": feature_specs,
        "series": series_out,
    }


def gen_mlf_lagtfm() -> dict[str, Any]:
    """Generate reference fixtures for Wave M1 (lags and lag transforms)."""
    daily_df = _make_daily_panel()
    monthly_df = _make_monthly_panel()
    const_df = _make_constant_panel()

    daily_tfms: dict[int, list[Any]] = {
        1: [
            RollingMean(window_size=3),
            RollingMean(window_size=3, min_samples=1),
            RollingMean(window_size=7),
            RollingMean(window_size=28),
            RollingMean(window_size=28, min_samples=1),
            RollingStd(window_size=3),
            RollingStd(window_size=3, min_samples=1),
            RollingStd(window_size=7),
            RollingStd(window_size=28),
            RollingStd(window_size=28, min_samples=1),
            RollingMin(window_size=3),
            RollingMin(window_size=3, min_samples=1),
            RollingMin(window_size=7),
            RollingMin(window_size=28),
            RollingMax(window_size=3),
            RollingMax(window_size=3, min_samples=1),
            RollingMax(window_size=7),
            RollingMax(window_size=28),
            RollingQuantile(p=0.1, window_size=7),
            RollingQuantile(p=0.5, window_size=7, min_samples=1),
            RollingQuantile(p=0.9, window_size=7),
            RollingQuantile(p=0.5, window_size=28),
            SeasonalRollingMean(season_length=7, window_size=3),
            SeasonalRollingMean(season_length=7, window_size=3, min_samples=1),
            SeasonalRollingStd(season_length=7, window_size=3),
            SeasonalRollingStd(season_length=7, window_size=3, min_samples=1),
            SeasonalRollingMin(season_length=7, window_size=3),
            SeasonalRollingMin(season_length=7, window_size=3, min_samples=1),
            SeasonalRollingMax(season_length=7, window_size=3),
            SeasonalRollingMax(season_length=7, window_size=3, min_samples=1),
            SeasonalRollingQuantile(p=0.1, season_length=7, window_size=3),
            SeasonalRollingQuantile(p=0.5, season_length=7, window_size=3, min_samples=1),
            SeasonalRollingQuantile(p=0.9, season_length=7, window_size=3),
            ExpandingMean(),
            ExpandingStd(),
            ExpandingMin(),
            ExpandingMax(),
            ExpandingQuantile(p=0.1),
            ExpandingQuantile(p=0.5),
            ExpandingQuantile(p=0.9),
            ExponentiallyWeightedMean(alpha=0.1),
            ExponentiallyWeightedMean(alpha=0.3),
            ExponentiallyWeightedMean(alpha=0.7),
            Offset(tfm=RollingMean(window_size=7), n=3),
            Offset(tfm=ExpandingMean(), n=7),
            Offset(tfm=LookupLag(partition_by=["p1"]), n=2),
            Combine(
                tfm1=RollingMean(window_size=3),
                tfm2=RollingMean(window_size=7),
                operator=operator.truediv,
            ),
            Combine(
                tfm1=RollingMean(window_size=7),
                tfm2=RollingStd(window_size=7),
                operator=operator.sub,
            ),
            Combine(
                tfm1=Offset(tfm=RollingMean(window_size=3), n=7),
                tfm2=RollingMean(window_size=3),
                operator=operator.add,
            ),
            Combine(
                tfm1=ExpandingMean(),
                tfm2=ExponentiallyWeightedMean(alpha=0.3),
                operator=operator.mul,
            ),
            LookupLag(partition_by=["p1"]),
            LookupLag(partition_by=["p1", "p2"]),
        ],
        7: [
            RollingMean(window_size=7),
            RollingStd(window_size=7),
            RollingMin(window_size=7),
            RollingMax(window_size=7),
            RollingQuantile(p=0.5, window_size=7),
            SeasonalRollingMean(season_length=7, window_size=3),
            ExpandingMean(),
            ExpandingStd(),
            ExponentiallyWeightedMean(alpha=0.3),
            Combine(
                tfm1=RollingMax(window_size=7),
                tfm2=RollingMin(window_size=7),
                operator=operator.sub,
            ),
            LookupLag(partition_by=["p1"]),
        ],
    }

    monthly_tfms: dict[int, list[Any]] = {
        1: [
            RollingMean(window_size=3),
            RollingMean(window_size=12, min_samples=1),
            RollingStd(window_size=3),
            RollingQuantile(p=0.5, window_size=6),
            SeasonalRollingMean(season_length=12, window_size=3),
            SeasonalRollingMean(season_length=12, window_size=3, min_samples=1),
            SeasonalRollingStd(season_length=12, window_size=3),
            SeasonalRollingStd(season_length=12, window_size=3, min_samples=1),
            SeasonalRollingMin(season_length=12, window_size=3),
            SeasonalRollingMax(season_length=12, window_size=3),
            SeasonalRollingQuantile(p=0.5, season_length=12, window_size=3),
            SeasonalRollingQuantile(p=0.5, season_length=12, window_size=3, min_samples=1),
            ExpandingMean(),
            ExpandingStd(),
            ExpandingQuantile(p=0.5),
            ExponentiallyWeightedMean(alpha=0.4),
            Offset(tfm=RollingMean(window_size=3), n=5),
            Combine(
                tfm1=SeasonalRollingMean(season_length=12, window_size=2),
                tfm2=RollingMean(window_size=3),
                operator=operator.sub,
            ),
            LookupLag(partition_by=["p1"]),
        ],
        12: [
            RollingMean(window_size=3),
            SeasonalRollingMean(season_length=12, window_size=2),
        ],
    }

    const_tfms: dict[int, list[Any]] = {
        1: [
            RollingStd(window_size=3),
            RollingStd(window_size=3, min_samples=1),
            RollingStd(window_size=7),
            SeasonalRollingStd(season_length=7, window_size=3),
            SeasonalRollingStd(season_length=7, window_size=3, min_samples=1),
            ExpandingStd(),
        ],
    }

    data = {
        "mlforecast_version": mlforecast.__version__,
        "coreforecast_version": coreforecast.__version__,
        "pandas_version": pd.__version__,
        "numpy_version": np.__version__,
        "panels": [
            _run_panel_fixture(
                name="daily",
                df=daily_df,
                freq="D",
                lags=[1, 7, 14],
                lag_transforms=daily_tfms,
            ),
            _run_panel_fixture(
                name="monthly",
                df=monthly_df,
                freq="MS",
                lags=[1, 12],
                lag_transforms=monthly_tfms,
            ),
            _run_panel_fixture(
                name="constant",
                df=const_df,
                freq="D",
                lags=[1],
                lag_transforms=const_tfms,
            ),
        ],
        "lookup_future": _run_lookup_future_fixture(),
    }

    out_path = OUT_DIR / "mlf_lagtfm.json"
    with out_path.open("w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=2, allow_nan=False)
        fh.write("\n")
    return data


def _fmt_time_val(val: Any, kind: str) -> str | int:
    if kind == "int":
        return int(val)
    ts = pd.Timestamp(val)
    if kind == "date":
        return ts.strftime("%Y.%m.%d")
    return ts.strftime("%Y.%m.%dD%H:%M:%S.%f000")


def _serialize_df(df: pd.DataFrame, time_kind: str) -> dict[str, Any]:
    cols = [str(c) for c in df.columns]
    col_types: dict[str, str] = {}
    data: dict[str, list[Any]] = {}
    for col in cols:
        s = df[col]
        if col == "unique_id":
            col_types[col] = "sym"
            data[col] = [str(v) for v in s.tolist()]
        elif col == "ds":
            col_types[col] = time_kind
            data[col] = [_fmt_time_val(v, time_kind) for v in s.tolist()]
        elif pd.api.types.is_string_dtype(s) or s.dtype == object:
            col_types[col] = "sym"
            data[col] = [str(v) for v in s.tolist()]
        elif pd.api.types.is_bool_dtype(s) or pd.api.types.is_integer_dtype(s):
            col_types[col] = "int"
            data[col] = [int(v) for v in s.tolist()]
        else:
            col_types[col] = "float"
            data[col] = [_fmt_float(v) for v in s.tolist()]
    return {"cols": cols, "types": col_types, "n_rows": len(df), "data": data}


def _make_preprocess_daily_panel() -> pd.DataFrame:
    """6 ragged daily series with static, dynamic, and partition columns."""
    base_df = _make_daily_panel()
    stat_cat_map = {"d0": "north", "d1": "south", "d2": "north", "d3": "east", "d4": "west", "d5": "south"}
    stat_num_map = {"d0": 1.5, "d1": 2.5, "d2": 3.5, "d3": 4.5, "d4": 5.5, "d5": 6.5}
    df = base_df.copy()
    # Replace the trailing one-off bucket with a seen bucket so only short series d5 has its tail dropped
    df["p1"] = df["p1"].replace("RARE", "A")
    df["stat_cat"] = df["unique_id"].map(stat_cat_map)
    df["stat_num"] = df["unique_id"].map(stat_num_map).astype(float)
    df["dyn_x"] = np.round(np.arange(len(df), dtype=float) * 0.25 + 1.0, 6)
    return df[["unique_id", "ds", "y", "stat_cat", "stat_num", "dyn_x", "p1"]]


def _make_hourly_panel() -> pd.DataFrame:
    """2 hourly series spanning leap day, month end, and midnight."""
    times0 = pd.date_range(start="2020-02-28 20:00:00", periods=36, freq="h")
    times1 = pd.date_range(start="2020-12-31 18:00:00", periods=32, freq="h")
    rows: list[dict[str, Any]] = []
    for uid, times, base in [("h0", times0, 10.0), ("h1", times1, 50.0)]:
        for i, ds in enumerate(times):
            rows.append(
                {
                    "unique_id": uid,
                    "ds": ds,
                    "y": round(base + 0.5 * i + 2.0 * math.sin(i / 4.0), 6),
                }
            )
    return pd.DataFrame(rows)


def _make_tfm_panel() -> pd.DataFrame:
    """3 series of varying lengths and scales for target-transform tie-outs."""
    specs = [
        ("t0", 14, 10.0, 1.8, 3.0),
        ("t1", 18, 120.0, 4.5, 11.0),
        ("t2", 12, 5.0, 0.7, 1.5),
    ]
    rows: list[dict[str, Any]] = []
    end_date = pd.Timestamp("2020-01-18")
    for s_idx, (uid, n, base, slope, amp) in enumerate(specs):
        dates = pd.date_range(end=end_date, periods=n, freq="D")
        for t, ds in enumerate(dates):
            val = round(
                base + slope * t + 0.12 * (t**2) + amp * math.sin(2.0 * math.pi * t / 4.0 + s_idx),
                6,
            )
            rows.append(
                {
                    "unique_id": uid,
                    "ds": ds,
                    "y": val,
                    "p1": "A" if (t % 2 == 0) else "B",
                }
            )
    return pd.DataFrame(rows)


class _ConstStubRegressor(BaseEstimator):
    """Constant predictor used to isolate target-transform inversion in MLForecast.predict."""

    def __init__(self, value: float = 0.25) -> None:
        self.value = value

    def fit(self, _X: pd.DataFrame, _y: pd.Series) -> _ConstStubRegressor:
        return self

    def predict(self, X: pd.DataFrame) -> np.ndarray:
        return np.full(len(X), self.value, dtype=np.float64)


def _sample_preprocessed_df(df: pd.DataFrame, edge: int = 12) -> pd.DataFrame:
    """Keep first and last `edge` rows per series (preserving original row order)."""
    keep_mask = np.zeros(len(df), dtype=bool)
    for _, grp in df.groupby("unique_id", sort=False):
        pos = grp.index.to_numpy()
        idxs = _sample_indices(n=len(pos), edge=edge)
        keep_mask[pos[idxs]] = True
    return df.loc[keep_mask].reset_index(drop=True)


def _extract_ga_history(mlf: MLForecast) -> dict[str, list[float | None]]:
    ga = mlf.ts.ga
    uids = [str(u) for u in mlf.ts.uids.tolist()]
    return {
        uid: [_fmt_float(v) for v in ga.data[ga.indptr[i] : ga.indptr[i + 1]].tolist()]
        for i, uid in enumerate(uids)
    }


def _gen_preprocess_tables() -> dict[str, Any]:
    daily_df = _make_preprocess_daily_panel()
    all_date_feats = [
        "year",
        "month",
        "day",
        "dayofweek",
        "day_of_week",
        "weekday",
        "dayofyear",
        "day_of_year",
        "quarter",
        "week",
        "daysinmonth",
        "is_month_start",
        "is_month_end",
        "is_quarter_start",
        "is_quarter_end",
        "is_year_start",
        "is_year_end",
    ]

    # 1. Full daily panel with dropna=True (short series d5 dropped completely)
    mlf_full = MLForecast(
        models=[],
        freq="D",
        lags=[1, 7, 14],
        lag_transforms={
            1: [RollingMean(window_size=7), ExpandingMean(), LookupLag(partition_by=["p1"])],
            7: [RollingStd(window_size=7)],
        },
        date_features=all_date_feats,
    )
    out_full = mlf_full.preprocess(
        df=daily_df.copy(),
        static_features=["stat_cat", "stat_num"],
        dropna=True,
    )
    out_full_reset = out_full.reset_index(drop=True)
    full_counts = {
        str(uid): int(cnt) for uid, cnt in out_full_reset.groupby("unique_id", sort=True).size().items()
    }
    dropped_full = (
        [str(mlf_full.ts.uids[i]) for i in mlf_full.ts._dropped_series]
        if mlf_full.ts._dropped_series is not None
        else []
    )

    # 2. Daily panel with dropna=False and keep_last_n=10
    mlf_kln = MLForecast(
        models=[],
        freq="D",
        lags=[1, 7],
        lag_transforms={1: [RollingMean(window_size=3)]},
        date_features=["dayofweek", "month"],
    )
    out_kln = mlf_kln.preprocess(
        df=daily_df.copy(),
        static_features=["stat_cat", "stat_num"],
        dropna=False,
        keep_last_n=10,
    ).reset_index(drop=True)

    # 3. Hourly timestamps with hour/minute/second + calendar boundaries
    hourly_df = _make_hourly_panel()
    hourly_feats = ["year", "month", "day", "hour", "minute", "second", "dayofweek", "daysinmonth", "is_month_end"]
    mlf_hr = MLForecast(
        models=[],
        freq="h",
        lags=[1, 24],
        date_features=hourly_feats,
    )
    out_hr = mlf_hr.preprocess(df=hourly_df.copy(), static_features=[], dropna=True).reset_index(drop=True)

    # 4. Unsorted monthly panel (verifies input row order preservation)
    monthly_df = _make_monthly_panel()[["unique_id", "ds", "y"]].copy()
    perm = list(reversed(range(len(monthly_df))))
    # Interleave to make row order non-monotonic across series and time
    perm = perm[::3] + perm[1::3] + perm[2::3]
    monthly_shuf = monthly_df.iloc[perm].reset_index(drop=True)
    mlf_mo = MLForecast(
        models=[],
        freq="MS",
        lags=[1, 12],
        date_features=["year", "month", "quarter", "daysinmonth"],
    )
    out_mo = mlf_mo.preprocess(df=monthly_shuf.copy(), static_features=[], dropna=False).reset_index(drop=True)

    # 5. Auto-detected static_features (static_features omitted / None)
    static_only_df = daily_df[daily_df["unique_id"].isin(["d0", "d1"])][
        ["unique_id", "ds", "y", "stat_cat", "stat_num"]
    ].groupby("unique_id", sort=True).head(15).reset_index(drop=True)
    mlf_st = MLForecast(models=[], freq="D", lags=[1, 3], date_features=["dayofweek"])
    out_st = mlf_st.preprocess(df=static_only_df.copy(), dropna=True).reset_index(drop=True)

    return {
        "daily_input": _serialize_df(daily_df, "date"),
        "daily_full_dropna_true": {
            "lags": [1, 7, 14],
            "date_features": all_date_feats,
            "static_features": ["stat_cat", "stat_num"],
            "features_order": list(mlf_full.ts.features_order_),
            "dropped_ids": dropped_full,
            "row_counts": full_counts,
            "total_rows": len(out_full_reset),
            "sampled": _serialize_df(_sample_preprocessed_df(out_full_reset, edge=10), "date"),
            "static_table": _serialize_df(mlf_full.ts.static_features_.reset_index(drop=True), "date"),
        },
        "daily_dropna_false_keep_last_n": {
            "lags": [1, 7],
            "date_features": ["dayofweek", "month"],
            "static_features": ["stat_cat", "stat_num"],
            "keep_last_n": 10,
            "features_order": list(mlf_kln.ts.features_order_),
            "total_rows": len(out_kln),
            "sampled": _serialize_df(_sample_preprocessed_df(out_kln, edge=8), "date"),
            "history": _extract_ga_history(mlf_kln),
        },
        "hourly": {
            "input": _serialize_df(hourly_df, "timestamp"),
            "lags": [1, 24],
            "date_features": hourly_feats,
            "features_order": list(mlf_hr.ts.features_order_),
            "output": _serialize_df(out_hr, "timestamp"),
        },
        "monthly_unsorted": {
            "input": _serialize_df(monthly_shuf, "date"),
            "lags": [1, 12],
            "date_features": ["year", "month", "quarter", "daysinmonth"],
            "features_order": list(mlf_mo.ts.features_order_),
            "output": _serialize_df(out_mo, "date"),
        },
        "static_auto_detect": {
            "input": _serialize_df(static_only_df, "date"),
            "lags": [1, 3],
            "date_features": ["dayofweek"],
            "features_order": list(mlf_st.ts.features_order_),
            "static_table": _serialize_df(mlf_st.ts.static_features_.reset_index(drop=True), "date"),
            "output": _serialize_df(out_st, "date"),
        },
    }


def _gen_preprocess_target_transforms() -> dict[str, Any]:
    tfm_df = _make_tfm_panel()
    base_df = tfm_df[["unique_id", "ds", "y"]].copy()
    uids = sorted(base_df["unique_id"].unique().tolist())

    # 1. Local scalers: per-series stats, preprocessed table, round-trip, stub predict inverse
    scaler_cases: list[dict[str, Any]] = []
    for name, ctor in [
        ("local_standard", LocalStandardScaler),
        ("local_minmax", LocalMinMaxScaler),
        ("local_robust_iqr", lambda: LocalRobustScaler(scale="iqr")),
        ("local_robust_mad", lambda: LocalRobustScaler(scale="mad")),
    ]:
        mlf_pp = MLForecast(models=[], freq="D", lags=[1, 2], target_transforms=[ctor()])
        pp_out = mlf_pp.preprocess(df=base_df.copy(), static_features=[], dropna=False).reset_index(drop=True)
        stats_arr = mlf_pp.ts.target_transforms[0].scaler_.stats_
        stats_map = {
            uid: [_fmt_float(stats_arr[i, 0]), _fmt_float(stats_arr[i, 1])]
            for i, uid in enumerate(uids)
        }

        mlf_fit = MLForecast(
            models={"stub": _ConstStubRegressor(value=0.35)},
            freq="D",
            lags=[1, 2],
            target_transforms=[ctor()],
        )
        mlf_fit.fit(df=base_df.copy(), static_features=[])
        pred_out = mlf_fit.predict(h=4)

        scaler_cases.append(
            {
                "name": name,
                "stats": stats_map,
                "preprocessed": _serialize_df(pp_out, "date"),
                "stub_value": 0.35,
                "h": 4,
                "pred_inverse": _serialize_df(pred_out, "date"),
            }
        )

    # 2. Differences + lag transforms (tests leading-NaN handling + dropna=False/True + multi-step inverse)
    mlf_d1 = MLForecast(
        models=[],
        freq="D",
        lags=[1, 2],
        lag_transforms={
            1: [
                RollingMean(window_size=3),
                RollingMean(window_size=3, min_samples=1),
                ExpandingMean(),
                ExponentiallyWeightedMean(alpha=0.3),
                LookupLag(partition_by=["p1"]),
            ]
        },
        target_transforms=[Differences(differences=[1])],
    )
    out_d1_false = mlf_d1.preprocess(df=tfm_df.copy(), static_features=[], dropna=False).reset_index(drop=True)

    mlf_d1_t = MLForecast(
        models=[],
        freq="D",
        lags=[1, 2],
        lag_transforms={
            1: [
                RollingMean(window_size=3),
                RollingMean(window_size=3, min_samples=1),
                ExpandingMean(),
                ExponentiallyWeightedMean(alpha=0.3),
                LookupLag(partition_by=["p1"]),
            ]
        },
        target_transforms=[Differences(differences=[1])],
    )
    out_d1_true = mlf_d1_t.preprocess(df=tfm_df.copy(), static_features=[], dropna=True).reset_index(drop=True)

    mlf_d14_fit = MLForecast(
        models={"stub": _ConstStubRegressor(value=0.5)},
        freq="D",
        lags=[1],
        target_transforms=[Differences(differences=[1, 4])],
    )
    out_d14_pp = mlf_d14_fit.preprocess(df=base_df.copy(), static_features=[], dropna=False).reset_index(drop=True)
    mlf_d14_fit.fit(df=base_df.copy(), static_features=[])
    pred_d14 = mlf_d14_fit.predict(h=6)

    # 3. Compound order sensitivity: [Differences([1, 4]), LocalStandardScaler()] vs reversed
    compound_cases: list[dict[str, Any]] = []
    for cname, make_tt in [
        ("diff_then_std", lambda: [Differences(differences=[1, 4]), LocalStandardScaler()]),
        ("std_then_diff", lambda: [LocalStandardScaler(), Differences(differences=[1, 4])]),
    ]:
        mlf_c = MLForecast(
            models={"stub": _ConstStubRegressor(value=0.25)},
            freq="D",
            lags=[1, 2],
            target_transforms=make_tt(),
        )
        c_pp = mlf_c.preprocess(df=base_df.copy(), static_features=[], dropna=False).reset_index(drop=True)
        mlf_c.fit(df=base_df.copy(), static_features=[])
        c_pred = mlf_c.predict(h=5)
        compound_cases.append(
            {
                "name": cname,
                "stub_value": 0.25,
                "h": 5,
                "preprocessed": _serialize_df(c_pp, "date"),
                "pred_inverse": _serialize_df(c_pred, "date"),
            }
        )

    # 4. GlobalSklearnTransformer(StandardScaler()) on widely different scales + update reusing pooled stats
    g_tr_rows: list[dict[str, Any]] = []
    g_upd_rows: list[dict[str, Any]] = []
    g_specs = [
        ("g0", [1.0, 2.0, 3.0, 4.0, 5.0, 6.0], [7.0, 8.0]),
        ("g1", [100.0, 120.0, 140.0, 160.0, 180.0], [200.0, 220.0]),
        ("g2", [10000.0, 12000.0, 14000.0, 16000.0, 18000.0, 20000.0, 22000.0], [24000.0, 26000.0]),
    ]
    for uid, tr_vals, upd_vals in g_specs:
        dates = pd.date_range(start="2020-01-01", periods=len(tr_vals) + len(upd_vals), freq="D")
        for i, v in enumerate(tr_vals):
            g_tr_rows.append({"unique_id": uid, "ds": dates[i], "y": v})
        for j, v in enumerate(upd_vals):
            g_upd_rows.append({"unique_id": uid, "ds": dates[len(tr_vals) + j], "y": v})
    df_g_tr = pd.DataFrame(g_tr_rows)
    df_g_upd = pd.DataFrame(g_upd_rows)

    mlf_g = MLForecast(
        models={"stub": _ConstStubRegressor(value=0.15)},
        freq="D",
        lags=[1],
        target_transforms=[GlobalSklearnTransformer(transformer=StandardScaler())],
    )
    g_pp = mlf_g.preprocess(df=df_g_tr.copy(), static_features=[], dropna=False).reset_index(drop=True)
    mlf_g.fit(df=df_g_tr.copy(), static_features=[])
    g_tfm = mlf_g.ts.target_transforms[0]
    g_mean = _fmt_float(g_tfm.transformer_.mean_[0])
    g_scale = _fmt_float(g_tfm.transformer_.scale_[0])
    g_pred = mlf_g.predict(h=3)

    # Standalone GlobalSklearnTransformer.update to capture updated transformed y
    gst_standalone = GlobalSklearnTransformer(transformer=StandardScaler())
    gst_standalone.set_column_names(id_col="unique_id", time_col="ds", target_col="y")
    gst_standalone.fit_transform(df=df_g_tr.copy())
    g_upd_out = gst_standalone.update(df=df_g_upd.copy())

    # Compound: Differences([1]) then GlobalSklearnTransformer(StandardScaler())
    mlf_dg = MLForecast(
        models={"stub": _ConstStubRegressor(value=0.1)},
        freq="D",
        lags=[1],
        target_transforms=[Differences(differences=[1]), GlobalSklearnTransformer(transformer=StandardScaler())],
    )
    dg_pp = mlf_dg.preprocess(df=df_g_tr.copy(), static_features=[], dropna=False).reset_index(drop=True)
    mlf_dg.fit(df=df_g_tr.copy(), static_features=[])
    dg_pred = mlf_dg.predict(h=3)
    dg_tfm = mlf_dg.ts.target_transforms[1]

    return {
        "input_full": _serialize_df(tfm_df, "date"),
        "input_base": _serialize_df(base_df, "date"),
        "scalers": scaler_cases,
        "diff_single_lagtfms": {
            "lags": [1, 2],
            "dropna_false": _serialize_df(out_d1_false, "date"),
            "dropna_true": _serialize_df(out_d1_true, "date"),
        },
        "diff_seasonal": {
            "lags": [1, 4],
            "stub_value": 0.5,
            "h": 6,
            "preprocessed": _serialize_df(out_d14_pp, "date"),
            "pred_inverse": _serialize_df(pred_d14, "date"),
        },
        "compounds": compound_cases,
        "global_standard": {
            "train": _serialize_df(df_g_tr, "date"),
            "update": _serialize_df(df_g_upd, "date"),
            "pooled_mean": g_mean,
            "pooled_scale": g_scale,
            "preprocessed": _serialize_df(g_pp, "date"),
            "updated": _serialize_df(g_upd_out, "date"),
            "stub_value": 0.15,
            "h": 3,
            "pred_inverse": _serialize_df(g_pred, "date"),
        },
        "compound_diff_global": {
            "pooled_mean": _fmt_float(dg_tfm.transformer_.mean_[0]),
            "pooled_scale": _fmt_float(dg_tfm.transformer_.scale_[0]),
            "preprocessed": _serialize_df(dg_pp, "date"),
            "stub_value": 0.1,
            "h": 3,
            "pred_inverse": _serialize_df(dg_pred, "date"),
        },
    }


def gen_mlf_preprocess() -> dict[str, Any]:
    """Generate reference fixtures for Wave M2 (preprocessing table and fixed target transforms)."""
    data = {
        "mlforecast_version": mlforecast.__version__,
        "coreforecast_version": coreforecast.__version__,
        "pandas_version": pd.__version__,
        "numpy_version": np.__version__,
        "tables": _gen_preprocess_tables(),
        "target_transforms": _gen_preprocess_target_transforms(),
    }
    out_path = OUT_DIR / "mlf_preprocess.json"
    with out_path.open("w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=2, allow_nan=False)
        fh.write("\n")
    return data


def main() -> None:
    gen_mlf_lagtfm()
    gen_mlf_preprocess()


if __name__ == "__main__":
    main()
