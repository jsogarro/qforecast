#!/usr/bin/env python3
"""Generate reference fixtures for qforecast.hts tie-out tests.

Uses pinned hierarchicalforecast/pandas/numpy (see requirements.lock) to
produce ground-truth JSON fixtures under test/reference/. Every reference
function is called with keyword arguments only.
"""
from __future__ import annotations

import argparse
import json
import math
import os
from pathlib import Path
from typing import Any
from unittest import TestCase

import hierarchicalforecast
import numpy as np
import pandas as pd
import statsforecast
from hierarchicalforecast.core import HierarchicalReconciliation
from hierarchicalforecast.methods import (
    BottomUp,
    BottomUpSparse,
    MiddleOut,
    MiddleOutSparse,
    MinTrace,
    MinTraceSparse,
    OptimalCombination,
    TopDown,
    TopDownSparse,
)
from hierarchicalforecast.utils import (
    aggregate,
    aggregate_temporal,
    get_cross_temporal_tags,
    is_strictly_hierarchical,
    make_future_dataframe,
)
from scipy.sparse import csr_matrix
from statsforecast import StatsForecast
from statsforecast.models import AutoETS, Naive

OUT_DIR = Path(os.environ.get("QFORECAST_FIXTURE_OUT_DIR") or Path(__file__).resolve().parent)


def _fmt_date(val: Any) -> str:
    return pd.Timestamp(val).strftime("%Y-%m-%d")


def _fmt_float(val: Any) -> float | None:
    if pd.isna(val):
        return None
    fval = float(val)
    if math.isnan(fval) or math.isinf(fval):
        raise ValueError(f"Non-finite value in fixture: {val}")
    return fval


def _serialize_df(
    df: pd.DataFrame,
    str_cols: set[str],
    date_cols: set[str],
    int_cols: set[str] | None = None,
) -> dict[str, Any]:
    ints = int_cols or set()
    cols = [str(c) for c in df.columns]
    data: dict[str, list[Any]] = {}
    for col in cols:
        if col in str_cols:
            data[col] = [str(x) for x in df[col].tolist()]
        elif col in date_cols:
            data[col] = [_fmt_date(x) for x in df[col].tolist()]
        elif col in ints:
            data[col] = [int(x) for x in df[col].tolist()]
        else:
            data[col] = [_fmt_float(x) for x in df[col].tolist()]
    return {"cols": cols, "data": data}


def _extract_s_struct(S_df: pd.DataFrame) -> dict[str, Any]:
    ids = [str(x) for x in S_df["unique_id"].tolist()]
    bottom = [str(c) for c in S_df.columns[1:]]
    mat = S_df.iloc[:, 1:].to_numpy(dtype=np.float64)
    idx = [[int(j) for j in np.flatnonzero(row == 1.0).tolist()] for row in mat]
    return {"ids": ids, "bottom": bottom, "idx": idx}


def _run_aggregate_case(
    name: str,
    df: pd.DataFrame,
    spec: list[list[str]],
    *,
    exog_vars: dict[str, str | list[str]] | None = None,
    seed: int = 100,
) -> dict[str, Any]:
    key_cols = list(dict.fromkeys(c for lvl in spec for c in lvl))
    Y_df, S_df, tags = aggregate(
        df=df,
        spec=spec,
        exog_vars=exog_vars,
        sparse_s=False,
    )
    Y_sp, S_sp, tags_sp = aggregate(
        df=df,
        spec=spec,
        exog_vars=exog_vars,
        sparse_s=True,
    )
    if not Y_df.equals(Y_sp):
        raise AssertionError(f"sparse_s Y_df mismatch in {name}")
    if list(tags.keys()) != list(tags_sp.keys()):
        raise AssertionError(f"sparse_s tags keys mismatch in {name}")
    for k in tags:
        if not np.array_equal(tags[k], tags_sp[k]):
            raise AssertionError(f"sparse_s tags[{k}] mismatch in {name}")
    S_dense = S_df.iloc[:, 1:].to_numpy(dtype=np.float64)
    if not np.array_equal(S_dense, S_sp.to_dense()):
        raise AssertionError(f"sparse_s S matrix mismatch in {name}")
    if [str(x) for x in S_df["unique_id"].tolist()] != [str(x) for x in S_sp.row_labels.tolist()]:
        raise AssertionError(f"sparse_s S row_labels mismatch in {name}")
    if [str(c) for c in S_df.columns[1:]] != [str(x) for x in S_sp.col_labels.tolist()]:
        raise AssertionError(f"sparse_s S col_labels mismatch in {name}")

    uid_to_idx = {str(u): i for i, u in enumerate(S_df["unique_id"].tolist())}
    tags_idx = {
        k: np.array([uid_to_idx[str(u)] for u in v], dtype=np.int64)
        for k, v in tags.items()
    }
    strict = bool(is_strictly_hierarchical(S=S_dense, tags=tags_idx))

    rng = np.random.default_rng(seed)
    n_series, n_bottom = S_dense.shape
    x_bot_vec = np.round(rng.uniform(low=-5.0, high=25.0, size=n_bottom), 4)
    x_bot_mat = np.round(rng.uniform(low=-5.0, high=25.0, size=(n_bottom, 3)), 4)
    x_all_vec = np.round(rng.uniform(low=-5.0, high=25.0, size=n_series), 4)
    x_all_mat = np.round(rng.uniform(low=-5.0, high=25.0, size=(n_series, 3)), 4)

    int_y_cols = {c for c in Y_df.columns if c.endswith("_count")}
    tag_levels = list(tags.keys())
    tags_out = {k: [str(u) for u in tags[k].tolist()] for k in tag_levels}

    return {
        "name": name,
        "spec": spec,
        "key_cols": key_cols,
        "exog_vars": exog_vars,
        "input": _serialize_df(df, str_cols=set(key_cols), date_cols={"ds"}),
        "Y": _serialize_df(
            Y_df,
            str_cols={"unique_id"},
            date_cols={"ds"},
            int_cols=int_y_cols,
        ),
        "S": _extract_s_struct(S_df),
        "tag_levels": tag_levels,
        "tags": tags_out,
        "is_strictly_hierarchical": strict,
        "linop": {
            "x_bot_vec": [_fmt_float(v) for v in x_bot_vec.tolist()],
            "sum_up_vec": [_fmt_float(v) for v in (S_dense @ x_bot_vec).tolist()],
            "x_bot_mat": [[_fmt_float(v) for v in row] for row in x_bot_mat.tolist()],
            "sum_up_mat": [[_fmt_float(v) for v in row] for row in (S_dense @ x_bot_mat).tolist()],
            "x_all_vec": [_fmt_float(v) for v in x_all_vec.tolist()],
            "sum_down_t_vec": [_fmt_float(v) for v in (S_dense.T @ x_all_vec).tolist()],
            "x_all_mat": [[_fmt_float(v) for v in row] for row in x_all_mat.tolist()],
            "sum_down_t_mat": [
                [_fmt_float(v) for v in row] for row in (S_dense.T @ x_all_mat).tolist()
            ],
        },
    }


def _make_strict_3level(n_periods: int = 60, with_exog: bool = False) -> tuple[pd.DataFrame, list[list[str]]]:
    """1 total, 3 regions, 9 bottom (13 series total)."""
    rng = np.random.default_rng(20261227)
    dates = pd.date_range(start="2018-01-01", periods=n_periods, freq="MS")
    regions = [("R1", ["C1", "C2", "C3"]), ("R2", ["C4", "C5", "C6"]), ("R3", ["C7", "C8", "C9"])]
    rows: list[dict[str, Any]] = []
    for r_idx, (reg, cities) in enumerate(regions):
        for c_idx, city in enumerate(cities):
            base = 20.0 + 10.0 * r_idx + 3.0 * c_idx
            for t_idx, ds in enumerate(dates):
                val = round(
                    base
                    + 0.35 * t_idx
                    + 4.0 * math.sin(2.0 * math.pi * t_idx / 12.0 + 0.4 * c_idx)
                    + float(rng.normal(loc=0.0, scale=1.2)),
                    6,
                )
                row: dict[str, Any] = {
                    "Country": "Total",
                    "Region": reg,
                    "City": city,
                    "ds": ds,
                    "y": val,
                }
                if with_exog:
                    row["temp"] = round(15.0 + 5.0 * r_idx + 0.5 * c_idx + 0.2 * t_idx, 4)
                    row["promo"] = float((r_idx + c_idx + t_idx) % 3)
                rows.append(row)
    df = pd.DataFrame(rows)
    spec = [["Country"], ["Country", "Region"], ["Country", "Region", "City"]]
    return df, spec


def _make_grouped(n_periods: int = 24) -> tuple[pd.DataFrame, list[list[str]]]:
    """Two crossing attributes: 1 total + 4 GroupA + 6 GroupB + 12 bottom = 23 series."""
    rng = np.random.default_rng(20261228)
    dates = pd.date_range(start="2020-01-01", periods=n_periods, freq="MS")
    group_a = ["A1", "A2", "A3", "A4"]
    group_b = ["B1", "B2", "B3", "B4", "B5", "B6"]
    pairs = [(a, b) for i, a in enumerate(group_a) for j, b in enumerate(group_b) if (i + j) % 2 == 0]
    if len(pairs) != 12:
        raise AssertionError(f"Expected 12 bottom pairs, got {len(pairs)}")
    rows: list[dict[str, Any]] = []
    for p_idx, (a, b) in enumerate(pairs):
        for t_idx, ds in enumerate(dates):
            val = round(12.0 + 2.5 * p_idx + 0.4 * t_idx + float(rng.normal(loc=0.0, scale=0.8)), 6)
            rows.append(
                {
                    "Total": "All",
                    "GroupA": a,
                    "GroupB": b,
                    "ds": ds,
                    "y": val,
                }
            )
    df = pd.DataFrame(rows)
    spec = [["Total"], ["Total", "GroupA"], ["Total", "GroupB"], ["Total", "GroupA", "GroupB"]]
    return df, spec


def _make_wide(n_periods: int = 6) -> tuple[pd.DataFrame, list[list[str]]]:
    """1 total + 10 regions + 200 bottom = 211 series."""
    rng = np.random.default_rng(20261229)
    dates = pd.date_range(start="2022-01-01", periods=n_periods, freq="MS")
    rows: list[dict[str, Any]] = []
    for r in range(10):
        reg = f"R{r:02d}"
        for s in range(20):
            store_num = r * 20 + s
            store = f"S{store_num:03d}"
            base = 5.0 + 0.1 * store_num
            for t_idx, ds in enumerate(dates):
                val = round(base + 0.25 * t_idx + float(rng.uniform(low=0.0, high=2.0)), 4)
                rows.append(
                    {
                        "Total": "All",
                        "Region": reg,
                        "Store": store,
                        "ds": ds,
                        "y": val,
                    }
                )
    df = pd.DataFrame(rows)
    spec = [["Total"], ["Total", "Region"], ["Total", "Region", "Store"]]
    return df, spec


def _make_intermittent(n_periods: int = 24) -> tuple[pd.DataFrame, list[list[str]]]:
    """Bottom series with exact zeros: 1 total + 2 regions + 6 SKUs = 9 series."""
    rng = np.random.default_rng(20261230)
    dates = pd.date_range(start="2020-01-01", periods=n_periods, freq="MS")
    regions = [("N", ["K1", "K2", "K3"]), ("S", ["K4", "K5", "K6"])]
    rows: list[dict[str, Any]] = []
    for reg, skus in regions:
        for sku in skus:
            for ds in dates:
                active = float(rng.random()) < 0.4
                val = float(rng.integers(low=1, high=12)) if active else 0.0
                rows.append(
                    {
                        "Total": "All",
                        "Region": reg,
                        "Sku": sku,
                        "ds": ds,
                        "y": val,
                    }
                )
    df = pd.DataFrame(rows)
    spec = [["Total"], ["Total", "Region"], ["Total", "Region", "Sku"]]
    return df, spec


def _make_absent_dates() -> tuple[pd.DataFrame, list[list[str]]]:
    """Bottom series absent on some dates."""
    rows = [
        {"Country": "US", "Region": "East", "City": "BOS", "ds": pd.Timestamp("2021-01-01"), "y": 10.0},
        {"Country": "US", "Region": "East", "City": "NYC", "ds": pd.Timestamp("2021-01-01"), "y": 25.0},
        {"Country": "US", "Region": "East", "City": "BOS", "ds": pd.Timestamp("2021-02-01"), "y": 12.0},
        {"Country": "US", "Region": "West", "City": "LAX", "ds": pd.Timestamp("2021-02-01"), "y": 30.0},
        {"Country": "US", "Region": "West", "City": "SFO", "ds": pd.Timestamp("2021-02-01"), "y": 18.0},
        {"Country": "US", "Region": "East", "City": "NYC", "ds": pd.Timestamp("2021-03-01"), "y": 28.0},
        {"Country": "US", "Region": "West", "City": "LAX", "ds": pd.Timestamp("2021-03-01"), "y": 33.0},
        {"Country": "US", "Region": "West", "City": "SFO", "ds": pd.Timestamp("2021-03-01"), "y": 21.0},
    ]
    df = pd.DataFrame(rows)
    spec = [["Country"], ["Country", "Region"], ["Country", "Region", "City"]]
    return df, spec


def _make_duplicate_rows() -> tuple[pd.DataFrame, list[list[str]]]:
    """Duplicate (bottom key, ds) rows are summed by reference aggregate."""
    rows = [
        {"Country": "US", "State": "CA", "ds": pd.Timestamp("2021-01-01"), "y": 10.0, "x": 2.0},
        {"Country": "US", "State": "CA", "ds": pd.Timestamp("2021-01-01"), "y": 5.5, "x": 6.0},
        {"Country": "US", "State": "NY", "ds": pd.Timestamp("2021-01-01"), "y": 20.0, "x": 10.0},
        {"Country": "US", "State": "CA", "ds": pd.Timestamp("2021-02-01"), "y": 14.0, "x": 4.0},
        {"Country": "US", "State": "NY", "ds": pd.Timestamp("2021-02-01"), "y": 22.0, "x": 8.0},
        {"Country": "US", "State": "NY", "ds": pd.Timestamp("2021-02-01"), "y": 3.0, "x": 12.0},
    ]
    df = pd.DataFrame(rows)
    spec = [["Country"], ["Country", "State"]]
    return df, spec


def gen_hts_aggregate() -> dict[str, Any]:
    """Generate reference fixtures for Wave H1 (aggregation and summing structure)."""
    df_strict, spec_strict = _make_strict_3level(n_periods=60, with_exog=False)
    df_grouped, spec_grouped = _make_grouped(n_periods=24)
    df_wide, spec_wide = _make_wide(n_periods=6)
    df_inter, spec_inter = _make_intermittent(n_periods=24)
    df_exog, spec_exog = _make_strict_3level(n_periods=12, with_exog=True)
    df_absent, spec_absent = _make_absent_dates()
    df_dup, spec_dup = _make_duplicate_rows()

    unsorted_grouped_spec = [
        ["Total", "GroupB"],
        ["Total"],
        ["Total", "GroupA"],
        ["Total", "GroupA", "GroupB"],
    ]

    cases = [
        _run_aggregate_case(
            name="strict_3level",
            df=df_strict,
            spec=spec_strict,
            seed=101,
        ),
        _run_aggregate_case(
            name="grouped",
            df=df_grouped,
            spec=spec_grouped,
            seed=102,
        ),
        _run_aggregate_case(
            name="wide",
            df=df_wide,
            spec=spec_wide,
            seed=103,
        ),
        _run_aggregate_case(
            name="intermittent",
            df=df_inter,
            spec=spec_inter,
            seed=104,
        ),
        _run_aggregate_case(
            name="strict_3level_exog",
            df=df_exog,
            spec=spec_exog,
            exog_vars={
                "temp": "mean",
                "promo": ["sum", "max", "min", "first", "last", "median", "count", "std", "var"],
            },
            seed=105,
        ),
        _run_aggregate_case(
            name="absent_dates",
            df=df_absent,
            spec=spec_absent,
            seed=106,
        ),
        _run_aggregate_case(
            name="duplicate_rows",
            df=df_dup,
            spec=spec_dup,
            exog_vars={"x": ["sum", "mean", "count"]},
            seed=107,
        ),
        _run_aggregate_case(
            name="grouped_unsorted_spec",
            df=df_grouped.loc[df_grouped["ds"] < pd.Timestamp("2020-05-01")].reset_index(drop=True),
            spec=unsorted_grouped_spec,
            seed=108,
        ),
    ]

    data = {
        "hierarchicalforecast_version": hierarchicalforecast.__version__,
        "pandas_version": pd.__version__,
        "numpy_version": np.__version__,
        "cases": cases,
    }
    out_path = OUT_DIR / "hts_aggregate.json"
    with out_path.open("w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=2, allow_nan=False)
        fh.write("\n")
    return data


def _reconciler_specs_strict(middle_level: str) -> list[dict[str, Any]]:
    ml_clean = middle_level.replace("/", "_").replace("-", "_").replace(" ", "_")
    return [
        {
            "name": "bottom_up",
            "method": "bottom_up",
            "opts": {},
            "dense": BottomUp(),
            "sparse": BottomUpSparse(),
        },
        {
            "name": "top_down_forecast_proportions",
            "method": "top_down",
            "opts": {"method": "forecast_proportions"},
            "dense": TopDown(method="forecast_proportions"),
            "sparse": TopDownSparse(method="forecast_proportions"),
        },
        {
            "name": "top_down_average_proportions",
            "method": "top_down",
            "opts": {"method": "average_proportions"},
            "dense": TopDown(method="average_proportions"),
            "sparse": TopDownSparse(method="average_proportions"),
        },
        {
            "name": "top_down_proportion_averages",
            "method": "top_down",
            "opts": {"method": "proportion_averages"},
            "dense": TopDown(method="proportion_averages"),
            "sparse": TopDownSparse(method="proportion_averages"),
        },
        {
            "name": f"middle_out_{ml_clean}_forecast_proportions",
            "method": "middle_out",
            "opts": {"middle_level": middle_level, "top_down_method": "forecast_proportions"},
            "dense": MiddleOut(middle_level=middle_level, top_down_method="forecast_proportions"),
            "sparse": MiddleOutSparse(middle_level=middle_level, top_down_method="forecast_proportions"),
        },
        {
            "name": f"middle_out_{ml_clean}_average_proportions",
            "method": "middle_out",
            "opts": {"middle_level": middle_level, "top_down_method": "average_proportions"},
            "dense": MiddleOut(middle_level=middle_level, top_down_method="average_proportions"),
            "sparse": MiddleOutSparse(middle_level=middle_level, top_down_method="average_proportions"),
        },
        {
            "name": f"middle_out_{ml_clean}_proportion_averages",
            "method": "middle_out",
            "opts": {"middle_level": middle_level, "top_down_method": "proportion_averages"},
            "dense": MiddleOut(middle_level=middle_level, top_down_method="proportion_averages"),
            "sparse": MiddleOutSparse(middle_level=middle_level, top_down_method="proportion_averages"),
        },
    ]


def _run_single_case(
    name: str,
    hier: tuple[pd.DataFrame | None, pd.DataFrame, Any, dict[str, np.ndarray]],
    Y_hat_df: pd.DataFrame,
    rec_specs: list[dict[str, Any]],
    *,
    check_sparse: bool = True,
) -> dict[str, Any]:
    Y_df, S_df, S_sp, tags = hier
    with_fitted = Y_df is not None
    dense_recs = [spec["dense"] for spec in rec_specs]
    hrec_d = HierarchicalReconciliation(reconcilers=dense_recs)
    reconciled_d = hrec_d.reconcile(
        Y_hat_df=Y_hat_df,
        S_df=S_df,
        tags=tags,
        Y_df=Y_df,
    )

    if check_sparse:
        sparse_recs = [spec["sparse"] for spec in rec_specs]
        hrec_s = HierarchicalReconciliation(reconcilers=sparse_recs)
        reconciled_s = hrec_s.reconcile(
            Y_hat_df=Y_hat_df,
            S_df=S_sp,
            tags=tags,
            Y_df=Y_df,
        )
        if len(reconciled_d.columns) != len(reconciled_s.columns):
            raise AssertionError(f"dense/sparse col count mismatch in {name}")
        for cd, cs in zip(reconciled_d.columns, reconciled_s.columns, strict=True):
            if cd in ("unique_id", "ds"):
                if not (reconciled_d[cd].to_numpy() == reconciled_s[cs].to_numpy()).all():
                    raise AssertionError(f"dense/sparse key mismatch on {cd} in {name}")
            else:
                diff = float(
                    np.max(np.abs(reconciled_d[cd].to_numpy() - reconciled_s[cs].to_numpy()))
                )
                if not np.isfinite(diff) or diff > 1e-10:
                    raise AssertionError(
                        f"dense/sparse value mismatch on {cd} vs {cs} in {name}: {diff}"
                    )

    base_cols = [str(c) for c in Y_hat_df.columns]
    model_cols = [
        c
        for c in base_cols
        if c not in ("unique_id", "ds", "y")
        and not ("-lo-" in c or "-hi-" in c or "-median" in c)
    ]

    # Map Python's <model>/<ReconcilerName> columns to q's <model>_<reconciler> columns
    py_rec_cols = [str(c) for c in reconciled_d.columns[len(base_cols) :]]
    q_rec_cols = [f"{m}_{spec['name']}" for spec in rec_specs for m in model_cols]
    if len(py_rec_cols) != len(q_rec_cols):
        raise AssertionError(
            f"reconciled column count mismatch in {name}: {py_rec_cols} vs {q_rec_cols}"
        )
    rename_map = dict(zip(py_rec_cols, q_rec_cols, strict=True))
    reconciled_q = reconciled_d.rename(columns=rename_map)

    S_mat = S_df.iloc[:, 1:].to_numpy(dtype=np.float64)
    n_series, n_bottom = S_mat.shape
    for col in q_rec_cols:
        mat = reconciled_q[col].to_numpy(dtype=np.float64).reshape(n_series, -1)
        coh_err = float(np.max(np.abs(mat - S_mat @ mat[n_series - n_bottom :])))
        if not np.isfinite(coh_err) or coh_err > 1e-9:
            raise AssertionError(
                f"Reference fixture incoherent on {name}.{col}: {coh_err}"
            )

    tag_levels = list(tags.keys())
    tags_out = {k: [str(u) for u in tags[k].tolist()] for k in tag_levels}

    return {
        "name": name,
        "models": model_cols,
        "with_fitted": with_fitted,
        "reconcilers": [
            {"name": spec["name"], "method": spec["method"], "opts": spec["opts"]}
            for spec in rec_specs
        ],
        "S": _extract_s_struct(S_df),
        "tag_levels": tag_levels,
        "tags": tags_out,
        "Y": _serialize_df(Y_df, str_cols={"unique_id"}, date_cols={"ds"}) if Y_df is not None else None,
        "Y_hat": _serialize_df(Y_hat_df, str_cols={"unique_id"}, date_cols={"ds"}),
        "reconciled": _serialize_df(reconciled_q, str_cols={"unique_id"}, date_cols={"ds"}),
    }


def gen_hts_single() -> dict[str, Any]:
    """Generate reference fixtures for Wave H2 (single-level methods and driver)."""
    cases: list[dict[str, Any]] = []

    # 1. strict_3level: 1 total, 3 regions, 9 cities (60 monthly points, h=6), Naive + AutoETS(12)
    df_strict, spec_strict = _make_strict_3level(n_periods=60, with_exog=False)
    Y_s, S_s, tags_s = aggregate(df=df_strict, spec=spec_strict, sparse_s=False)
    _, S_s_sp, _ = aggregate(df=df_strict, spec=spec_strict, sparse_s=True)
    sf_s = StatsForecast(models=[Naive(), AutoETS(season_length=12)], freq="MS", n_jobs=1)
    Y_hat_s = sf_s.forecast(df=Y_s, h=6, level=[80])
    cases.append(
        _run_single_case(
            name="strict_3level",
            hier=(Y_s, S_s, S_s_sp, tags_s),
            Y_hat_df=Y_hat_s,
            rec_specs=_reconciler_specs_strict(middle_level="Country/Region"),
            check_sparse=True,
        )
    )

    # 2. wide: 1 total, 10 regions, 200 stores (12 monthly points, h=4), Naive + AutoETS(1)
    df_wide, spec_wide = _make_wide(n_periods=12)
    Y_w, S_w, tags_w = aggregate(df=df_wide, spec=spec_wide, sparse_s=False)
    _, S_w_sp, _ = aggregate(df=df_wide, spec=spec_wide, sparse_s=True)
    sf_w = StatsForecast(models=[Naive(), AutoETS(season_length=1)], freq="MS", n_jobs=1)
    Y_hat_w = sf_w.forecast(df=Y_w, h=4)
    cases.append(
        _run_single_case(
            name="wide",
            hier=(Y_w, S_w, S_w_sp, tags_w),
            Y_hat_df=Y_hat_w,
            rec_specs=_reconciler_specs_strict(middle_level="Total/Region"),
            check_sparse=True,
        )
    )

    # 3. grouped: 23 series, 12 bottom (24 monthly points, h=4), BottomUp only; verify strict methods fail
    df_grp, spec_grp = _make_grouped(n_periods=24)
    Y_g, S_g, tags_g = aggregate(df=df_grp, spec=spec_grp, sparse_s=False)
    _, S_g_sp, _ = aggregate(df=df_grp, spec=spec_grp, sparse_s=True)
    sf_g = StatsForecast(models=[Naive(), AutoETS(season_length=1)], freq="MS", n_jobs=1)
    Y_hat_g = sf_g.forecast(df=Y_g, h=4)
    for bad_rec in [
        TopDown(method="forecast_proportions"),
        TopDown(method="average_proportions"),
        TopDown(method="proportion_averages"),
        MiddleOut(middle_level="Total/GroupA", top_down_method="forecast_proportions"),
    ]:
        raised = False
        try:
            HierarchicalReconciliation(reconcilers=[bad_rec]).reconcile(
                Y_hat_df=Y_hat_g,
                S_df=S_g,
                tags=tags_g,
                Y_df=Y_g,
            )
        except ValueError:
            raised = True
        if not raised:
            raise AssertionError(f"Expected ValueError for {bad_rec} on grouped hierarchy")

    cases.append(
        _run_single_case(
            name="grouped_bottom_up",
            hier=(None, S_g, S_g_sp, tags_g),
            Y_hat_df=Y_hat_g,
            rec_specs=[
                {
                    "name": "bottom_up",
                    "method": "bottom_up",
                    "opts": {},
                    "dense": BottomUp(),
                    "sparse": BottomUpSparse(),
                }
            ],
            check_sparse=True,
        )
    )

    # 4. strict_zero_sibling_sum: sibling base forecasts sum to 0 -> equal-split rule in dense forecast_proportions
    Y_hat_z = Y_hat_s[["unique_id", "ds", "Naive"]].copy()
    mask_r1_cities = Y_hat_z["unique_id"].isin(
        ["Total/R1/C1", "Total/R1/C2", "Total/R1/C3"]
    )
    first_ds = Y_hat_z["ds"].min()
    Y_hat_z.loc[mask_r1_cities & (Y_hat_z["ds"] == first_ds), "Naive"] = 0.0
    # Also test cancelling non-zero siblings summing to 0 at second horizon
    second_ds = sorted(Y_hat_z["ds"].unique())[1]
    Y_hat_z.loc[(Y_hat_z["unique_id"] == "Total/R2/C4") & (Y_hat_z["ds"] == second_ds), "Naive"] = 5.0
    Y_hat_z.loc[(Y_hat_z["unique_id"] == "Total/R2/C5") & (Y_hat_z["ds"] == second_ds), "Naive"] = -3.0
    Y_hat_z.loc[(Y_hat_z["unique_id"] == "Total/R2/C6") & (Y_hat_z["ds"] == second_ds), "Naive"] = -2.0
    cases.append(
        _run_single_case(
            name="strict_zero_sibling_sum",
            hier=(None, S_s, S_s_sp, tags_s),
            Y_hat_df=Y_hat_z,
            rec_specs=[
                {
                    "name": "top_down_forecast_proportions",
                    "method": "top_down",
                    "opts": {"method": "forecast_proportions"},
                    "dense": TopDown(method="forecast_proportions"),
                    "sparse": TopDownSparse(method="forecast_proportions"),
                },
                {
                    "name": "middle_out_Country_Region_forecast_proportions",
                    "method": "middle_out",
                    "opts": {
                        "middle_level": "Country/Region",
                        "top_down_method": "forecast_proportions",
                    },
                    "dense": MiddleOut(
                        middle_level="Country/Region",
                        top_down_method="forecast_proportions",
                    ),
                    "sparse": MiddleOutSparse(
                        middle_level="Country/Region",
                        top_down_method="forecast_proportions",
                    ),
                },
            ],
            check_sparse=False,  # Sparse TopDown replaces 0 with eps and produces inf/nan on cancelling sums
        )
    )

    # 5. unbalanced_fitted: absent early dates for Region R1 -> nanmean handling in TopDown/MiddleOut
    df_unbal = df_strict.loc[
        ~((df_strict["Region"] == "R1") & (df_strict["ds"] < pd.Timestamp("2018-04-01")))
    ].reset_index(drop=True)
    Y_u, S_u, tags_u = aggregate(df=df_unbal, spec=spec_strict, sparse_s=False)
    _, S_u_sp, _ = aggregate(df=df_unbal, spec=spec_strict, sparse_s=True)
    cases.append(
        _run_single_case(
            name="unbalanced_fitted",
            hier=(Y_u, S_u, S_u_sp, tags_u),
            Y_hat_df=Y_hat_s[["unique_id", "ds", "Naive"]].copy(),
            rec_specs=[
                {
                    "name": "top_down_average_proportions",
                    "method": "top_down",
                    "opts": {"method": "average_proportions"},
                    "dense": TopDown(method="average_proportions"),
                    "sparse": TopDownSparse(method="average_proportions"),
                },
                {
                    "name": "top_down_proportion_averages",
                    "method": "top_down",
                    "opts": {"method": "proportion_averages"},
                    "dense": TopDown(method="proportion_averages"),
                    "sparse": TopDownSparse(method="proportion_averages"),
                },
                {
                    "name": "middle_out_Country_Region_average_proportions",
                    "method": "middle_out",
                    "opts": {
                        "middle_level": "Country/Region",
                        "top_down_method": "average_proportions",
                    },
                    "dense": MiddleOut(
                        middle_level="Country/Region",
                        top_down_method="average_proportions",
                    ),
                    "sparse": MiddleOutSparse(
                        middle_level="Country/Region",
                        top_down_method="average_proportions",
                    ),
                },
                {
                    "name": "middle_out_Country_Region_proportion_averages",
                    "method": "middle_out",
                    "opts": {
                        "middle_level": "Country/Region",
                        "top_down_method": "proportion_averages",
                    },
                    "dense": MiddleOut(
                        middle_level="Country/Region",
                        top_down_method="proportion_averages",
                    ),
                    "sparse": MiddleOutSparse(
                        middle_level="Country/Region",
                        top_down_method="proportion_averages",
                    ),
                },
            ],
            check_sparse=False,  # TopDownSparse uses np.mean instead of np.nanmean
        )
    )

    data = {
        "hierarchicalforecast_version": hierarchicalforecast.__version__,
        "statsforecast_version": statsforecast.__version__,
        "pandas_version": pd.__version__,
        "numpy_version": np.__version__,
        "cases": cases,
    }
    out_path = OUT_DIR / "hts_single.json"
    with out_path.open("w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=2, allow_nan=False)
        fh.write("\n")
    return data


def _shrink_reference(weights: np.ndarray, residuals: np.ndarray) -> dict[str, Any]:
    # The backend exposes only W. Recover its common off-diagonal multiplier
    # from the largest pairwise covariance to avoid division by a small value.
    cov = pd.DataFrame(residuals.T).cov().to_numpy()
    np.fill_diagonal(cov, 0)
    i, j = np.unravel_index(np.nanargmax(np.abs(cov)), cov.shape)
    return {"intensity": weights[i, j] / cov[i, j], "W": weights[:30, :30].tolist()}


def _mint_case(name: str, panel: tuple[pd.DataFrame, list[list[str]]]) -> dict[str, Any]:
    df, spec = panel
    y, summing, tags = aggregate(df=df, spec=spec, sparse_s=False)
    season = 12 if name == "strict_3level" else 1
    sf = StatsForecast(models=[Naive(), AutoETS(season_length=season)], freq="MS", n_jobs=1)
    forecasts = sf.forecast(df=y, h=4, fitted=True)
    fitted = sf.forecast_fitted_values()
    matrix = summing.iloc[:, 1:].to_numpy(dtype=float)
    ids = summing["unique_id"]
    expected = {}
    shrink = {}
    for model in ("Naive", "AutoETS"):
        hist = fitted.pivot(index="unique_id", columns="ds", values=["y", model]).loc[ids]
        args = {
            "S": matrix,
            "y_hat": forecasts.pivot(index="unique_id", columns="ds", values=model).loc[ids].to_numpy(),
            "y_insample": hist["y"].to_numpy(),
            "y_hat_insample": hist[model].to_numpy(),
        }
        for method in ("ols", "wls_struct", "wls_var", "mint_shrink", "mint_cov"):
            # Naive residuals are coherent, so their constraint covariance is zero.
            if model == "Naive" and method == "mint_cov":
                continue
            rec = MinTrace(method=method)
            mean = rec.fit_predict(**args)["mean"]
            if method == "mint_cov":
                # Covariance is invariant to jointly reversing the history.
                reverse = args | {k: v[:, ::-1] for k, v in args.items() if k.endswith("insample")}
                other = MinTrace(method=method).fit_predict(**reverse)["mean"]
                np.testing.assert_allclose(mean, other, rtol=0, atol=1e-8 if name == "wide" else 1e-9)
            expected[f"{model}_min_trace_{method}"] = mean.ravel().tolist()
            if method == "mint_shrink":
                shrink[model] = _shrink_reference(rec.W, args["y_insample"] - args["y_hat_insample"])
            if method in ("ols", "wls_struct"):
                oc = OptimalCombination(method=method)
                expected[f"{model}_optimal_combination_{method}"] = oc.fit_predict(**args)["mean"].ravel().tolist()
    return {
        "name": name,
        "S": _extract_s_struct(summing),
        "tags": {k: v.tolist() for k, v in tags.items()},
        "tag_levels": list(tags),
        "Y_hat": _serialize_df(forecasts, str_cols={"unique_id"}, date_cols={"ds"}),
        "Y": _serialize_df(fitted, str_cols={"unique_id"}, date_cols={"ds"}),
        "expected": expected,
        "shrink": shrink,
    }


def _mint_guards() -> dict[str, Any]:
    matrix = np.vstack([np.ones(4), np.eye(4)])
    forecasts = np.array([[30, 50], [6, 8], [4, 7], [5, 9], [8, 10]], dtype=float)
    residuals = np.array([[1, 2, 4], [2, 4, 1], [4, 1, 2], [2, 1, 4], [4, 2, 1]], dtype=float)
    args = {"y_hat": forecasts, "y_insample": residuals, "y_hat_insample": np.zeros_like(residuals)}
    rec = MinTrace(method="mint_cov")
    result = rec.fit_predict(S=matrix, **args)["mean"]
    if np.linalg.matrix_rank(rec.W) != 2:
        raise AssertionError("expected rank-two covariance")
    # Sparse wls_var uses sample variance. Permutations make both diagonals
    # proportional while the forecasts still require a nonzero adjustment.
    sparse = {}
    for method in ("ols", "wls_struct", "wls_var"):
        sp = MinTraceSparse(method=method).fit_predict(S=csr_matrix(matrix), **args)["mean"]
        dense = MinTrace(method=method).fit_predict(S=matrix, **args)["mean"]
        np.testing.assert_allclose(sp, dense, atol=1e-9, rtol=0)
        sparse[method] = sp.tolist()
    singular = matrix @ residuals[1:]
    with TestCase().assertRaisesRegex(Exception, "ill-conditioned") as caught:
        rec.fit_predict(S=matrix, **(args | {"y_insample": singular}))
    masked = np.array([[1, 2, 3, 4], [2, np.nan, 4, 6], [np.nan, 2, 3, 4],
                       [1, 2, 4, np.nan], [2, np.nan, np.nan, np.nan]])
    masked_args = {"y_insample": masked, "y_hat_insample": np.zeros_like(masked)}
    shrink = MinTrace(method="mint_shrink", mint_shr_ridge=0.5)
    mean = shrink.fit_predict(S=matrix, y_hat=forecasts, **masked_args)["mean"]
    cov = MinTrace(method="mint_cov")
    cov_mean = cov.fit_predict(S=matrix, y_hat=forecasts, **masked_args)["mean"]
    return {
        "S": matrix.tolist(), "forecasts": forecasts.tolist(), "residuals": residuals.tolist(),
        "rank_two": result.tolist(), "sparse": sparse, "singular": singular.tolist(),
        "error": str(caught.exception), "masked": [list(map(_fmt_float, row)) for row in masked],
        "shrink": _shrink_reference(shrink.W, masked), "shrink_mean": mean.tolist(),
        "cov": cov.W.tolist(), "cov_mean": cov_mean.tolist(),
    }


def gen_hts_mintrace() -> dict[str, Any]:
    # Nearly identical trends across levels make the first 36 months alone
    # unstable under history reversal. Add a period of higher volatility.
    grouped, spec = _make_grouped(n_periods=36)
    later = grouped.copy()
    later["ds"] += pd.DateOffset(months=36)
    later["y"] *= np.random.default_rng(312).uniform(0.5, 1.5, len(later))
    data = {
        "hierarchicalforecast_version": hierarchicalforecast.__version__,
        "statsforecast_version": statsforecast.__version__,
        "numpy_version": np.__version__,
        "pandas_version": pd.__version__,
        "guards": _mint_guards(),
        "cases": [
            _mint_case("strict_3level", _make_strict_3level(n_periods=60)),
            _mint_case("grouped", (pd.concat([grouped, later], ignore_index=True), spec)),
            _mint_case("wide", _make_wide(n_periods=24)),
        ],
    }
    with (OUT_DIR / "hts_mintrace.json").open("w", encoding="utf-8") as fh:
        json.dump(data, fh, allow_nan=False, indent=2)
        fh.write("\n")
    return data


def _temporal_frame(frame: pd.DataFrame) -> dict[str, Any]:
    return _serialize_df(
        frame.rename(columns={"unique_id": "id"}),
        {"id", "temporal_id", "cross_temporal_id"},
        {"ds"},
    )


def _temporal_case(frame: pd.DataFrame, spec: dict[str, int], **kwargs: Any) -> dict[str, Any]:
    values, summing, tags = aggregate_temporal(df=frame, spec=spec, **kwargs)
    return {
        "input": _temporal_frame(frame),
        "Y": _temporal_frame(values),
        "S": _extract_s_struct(summing.rename(columns={"temporal_id": "unique_id"})),
        "tags": {key: ids.tolist() for key, ids in tags.items()},
    }


def gen_hts_temporal() -> dict[str, Any]:
    bottom, levels = _make_strict_3level(n_periods=60)
    history, spatial, spatial_tags = aggregate(df=bottom, spec=levels)
    spec = {"year": 12, "quarter": 3, "month": 1}
    future = make_future_dataframe(df=history, freq="MS", h=12)
    base = StatsForecast(models=[Naive(alias="naive")], freq="MS").forecast(df=history, h=12)
    pipeline = HierarchicalReconciliation(reconcilers=[BottomUp()]).reconcile(
        Y_hat_df=base, S_df=spatial, tags=spatial_tags
    ).rename(columns={"naive/BottomUp": "naive_bottom_up"})
    forecasts, summing, tags = aggregate_temporal(
        df=pipeline, spec=spec, target_cols=["naive_bottom_up"]
    )
    # An independent aggregate forecast makes the projection observable.
    forecasts["adjusted"] = forecasts["naive_bottom_up"] + np.where(
        forecasts["temporal_id"].str.startswith("month-"), 0.0, 7.0
    )
    reconciled = HierarchicalReconciliation(
        reconcilers=[BottomUp(), MinTrace(method="ols")]
    ).reconcile(Y_hat_df=forecasts, S_df=summing, tags=tags, temporal=True)
    reconciled.columns = [
        name.replace("/BottomUp", "_bottom_up").replace("/MinTrace_method-ols", "_min_trace_ols")
        for name in reconciled.columns
    ]
    cross, cross_tags = get_cross_temporal_tags(
        df=reconciled, tags_cs=spatial_tags, tags_te=tags
    )
    monthly = history.iloc[:24].copy()
    partial = monthly.iloc[1:15].copy()
    partial["price"] = np.arange(len(partial), dtype=float)
    ragged = pd.concat([monthly, history.iloc[62:79]], ignore_index=True)
    data = {
        "hierarchicalforecast_version": hierarchicalforecast.__version__,
        "statsforecast_version": statsforecast.__version__,
        "pandas_version": pd.__version__,
        "numpy_version": np.__version__,
        "spec": spec,
        "monthly": _temporal_case(monthly, spec),
        "partial": _temporal_case(partial, spec, exog_vars={"price": ["mean", "last"]}),
        "global": _temporal_case(ragged, spec, aggregation_type="global"),
        "future": _temporal_case(future, spec),
        "pipeline": _temporal_frame(pipeline),
        "forecasts": _temporal_frame(forecasts),
        "reconciled": _temporal_frame(reconciled),
        "cross_ids": cross["cross_temporal_id"].tolist(),
        "cross_tags": cross_tags,
    }
    with (OUT_DIR / "hts_temporal.json").open("w", encoding="utf-8") as fh:
        json.dump(data, fh, allow_nan=False, indent=2)
        fh.write("\n")
    return data


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate hierarchicalforecast reference fixtures.")
    parser.add_argument(
        "--only",
        nargs="+",
        choices=("aggregate", "single", "mintrace", "temporal"),
        default=None,
        help="Generate only the selected fixture file(s).",
    )
    args = parser.parse_args()
    selected = set(args.only) if args.only is not None else {"aggregate", "single", "mintrace", "temporal"}
    if "aggregate" in selected:
        gen_hts_aggregate()
    if "single" in selected:
        gen_hts_single()
    if "mintrace" in selected:
        gen_hts_mintrace()
    if "temporal" in selected:
        gen_hts_temporal()


if __name__ == "__main__":
    main()
