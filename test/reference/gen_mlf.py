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
from sklearn.base import BaseEstimator

OUT_DIR = Path(__file__).resolve().parent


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


def _describe_spec(tfm: Any) -> dict[str, Any]:
    if isinstance(tfm, Offset):
        return {"kind": "offset", "n": int(tfm.n), "tfm": _describe_spec(tfm.tfm)}
    if isinstance(tfm, Combine):
        return {
            "kind": "combine",
            "op": tfm.operator.__name__,
            "tfm1": _describe_spec(tfm.tfm1),
            "tfm2": _describe_spec(tfm.tfm2),
        }
    if isinstance(tfm, LookupLag):
        return {"kind": "lookup_lag", "partition_by": list(tfm.partition_by)}
    if isinstance(tfm, ExponentiallyWeightedMean):
        return {"kind": "ewm", "alpha": float(tfm.alpha)}
    if isinstance(tfm, ExpandingQuantile):
        return {"kind": "expanding_quantile", "p": float(tfm.p)}
    if isinstance(tfm, ExpandingMean):
        return {"kind": "expanding_mean"}
    if isinstance(tfm, ExpandingStd):
        return {"kind": "expanding_std"}
    if isinstance(tfm, ExpandingMin):
        return {"kind": "expanding_min"}
    if isinstance(tfm, ExpandingMax):
        return {"kind": "expanding_max"}
    if isinstance(tfm, SeasonalRollingQuantile):
        return {
            "kind": "seasonal_rolling_quantile",
            "p": float(tfm.p),
            "season_length": int(tfm.season_length),
            "window_size": int(tfm.window_size),
            "min_samples": None if tfm.min_samples is None else int(tfm.min_samples),
        }
    if isinstance(tfm, SeasonalRollingMean):
        return {
            "kind": "seasonal_rolling_mean",
            "season_length": int(tfm.season_length),
            "window_size": int(tfm.window_size),
            "min_samples": None if tfm.min_samples is None else int(tfm.min_samples),
        }
    if isinstance(tfm, SeasonalRollingStd):
        return {
            "kind": "seasonal_rolling_std",
            "season_length": int(tfm.season_length),
            "window_size": int(tfm.window_size),
            "min_samples": None if tfm.min_samples is None else int(tfm.min_samples),
        }
    if isinstance(tfm, SeasonalRollingMin):
        return {
            "kind": "seasonal_rolling_min",
            "season_length": int(tfm.season_length),
            "window_size": int(tfm.window_size),
            "min_samples": None if tfm.min_samples is None else int(tfm.min_samples),
        }
    if isinstance(tfm, SeasonalRollingMax):
        return {
            "kind": "seasonal_rolling_max",
            "season_length": int(tfm.season_length),
            "window_size": int(tfm.window_size),
            "min_samples": None if tfm.min_samples is None else int(tfm.min_samples),
        }
    if isinstance(tfm, RollingQuantile):
        return {
            "kind": "rolling_quantile",
            "p": float(tfm.p),
            "window_size": int(tfm.window_size),
            "min_samples": None if tfm.min_samples is None else int(tfm.min_samples),
        }
    if isinstance(tfm, RollingMean):
        return {
            "kind": "rolling_mean",
            "window_size": int(tfm.window_size),
            "min_samples": None if tfm.min_samples is None else int(tfm.min_samples),
        }
    if isinstance(tfm, RollingStd):
        return {
            "kind": "rolling_std",
            "window_size": int(tfm.window_size),
            "min_samples": None if tfm.min_samples is None else int(tfm.min_samples),
        }
    if isinstance(tfm, RollingMin):
        return {
            "kind": "rolling_min",
            "window_size": int(tfm.window_size),
            "min_samples": None if tfm.min_samples is None else int(tfm.min_samples),
        }
    if isinstance(tfm, RollingMax):
        return {
            "kind": "rolling_max",
            "window_size": int(tfm.window_size),
            "min_samples": None if tfm.min_samples is None else int(tfm.min_samples),
        }
    raise TypeError(f"Unsupported lag transform: {type(tfm)}")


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
    specs_meta: list[dict[str, Any]] = []
    for lag in lags:
        specs_meta.append({"col": f"lag{lag}", "lag": int(lag), "spec": {"kind": "lag"}})
    for lag, tfms in lag_transforms.items():
        for tfm in tfms:
            col_name = tfm._get_name(lag)
            specs_meta.append(
                {"col": col_name, "lag": int(lag), "spec": _describe_spec(tfm)}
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
            "p1": ["A", "U", "B", "U", "C", "A", "U", "B"]
            + ["B", "A", "W", "W", "C", "A", "W", "B"],
            "p2": [1, 1, 2, 1, 9, 1, 1, 2]
            + [2, 1, 1, 1, 2, 2, 1, 1],
        }
    )

    step_preds = {
        "s0": [91.0, 92.0, 93.0, 94.0, 95.0, 96.0, 97.0, 98.0],
        "s1": [201.0, 202.0, 203.0, 204.0, 205.0, 206.0, 207.0, 208.0],
    }
    recorded: list[dict[str, dict[str, float | None]]] = []

    class _StepRecorder(BaseEstimator):
        def fit(self, X: pd.DataFrame, y: pd.Series) -> _StepRecorder:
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


def main() -> None:
    gen_mlf_lagtfm()


if __name__ == "__main__":
    main()
