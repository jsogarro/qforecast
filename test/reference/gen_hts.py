#!/usr/bin/env python3
"""Generate reference fixtures for qforecast.hts tie-out tests.

Uses pinned hierarchicalforecast/pandas/numpy (see requirements.lock) to
produce ground-truth JSON fixtures under test/reference/. Every reference
function is called with keyword arguments only.
"""
from __future__ import annotations

import json
import math
from pathlib import Path
from typing import Any

import hierarchicalforecast
import numpy as np
import pandas as pd
from hierarchicalforecast.utils import aggregate, is_strictly_hierarchical

OUT_DIR = Path(__file__).resolve().parent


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
    key_cols: list[str],
    exog_vars: dict[str, str | list[str]] | None = None,
    seed: int = 100,
) -> dict[str, Any]:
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


def _make_strict_3level(n_periods: int = 60, with_exog: bool = False) -> tuple[pd.DataFrame, list[list[str]], list[str]]:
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
    return df, spec, ["Country", "Region", "City"]


def _make_grouped(n_periods: int = 24) -> tuple[pd.DataFrame, list[list[str]], list[str]]:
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
    return df, spec, ["Total", "GroupA", "GroupB"]


def _make_wide(n_periods: int = 6) -> tuple[pd.DataFrame, list[list[str]], list[str]]:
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
    return df, spec, ["Total", "Region", "Store"]


def _make_intermittent(n_periods: int = 24) -> tuple[pd.DataFrame, list[list[str]], list[str]]:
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
    return df, spec, ["Total", "Region", "Sku"]


def _make_absent_dates() -> tuple[pd.DataFrame, list[list[str]], list[str]]:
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
    return df, spec, ["Country", "Region", "City"]


def _make_duplicate_rows() -> tuple[pd.DataFrame, list[list[str]], list[str]]:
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
    return df, spec, ["Country", "State"]


def gen_hts_aggregate() -> dict[str, Any]:
    """Generate reference fixtures for Wave H1 (aggregation and summing structure)."""
    df_strict, spec_strict, keys_strict = _make_strict_3level(n_periods=60, with_exog=False)
    df_grouped, spec_grouped, keys_grouped = _make_grouped(n_periods=24)
    df_wide, spec_wide, keys_wide = _make_wide(n_periods=6)
    df_inter, spec_inter, keys_inter = _make_intermittent(n_periods=24)
    df_exog, spec_exog, keys_exog = _make_strict_3level(n_periods=12, with_exog=True)
    df_absent, spec_absent, keys_absent = _make_absent_dates()
    df_dup, spec_dup, keys_dup = _make_duplicate_rows()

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
            key_cols=keys_strict,
            seed=101,
        ),
        _run_aggregate_case(
            name="grouped",
            df=df_grouped,
            spec=spec_grouped,
            key_cols=keys_grouped,
            seed=102,
        ),
        _run_aggregate_case(
            name="wide",
            df=df_wide,
            spec=spec_wide,
            key_cols=keys_wide,
            seed=103,
        ),
        _run_aggregate_case(
            name="intermittent",
            df=df_inter,
            spec=spec_inter,
            key_cols=keys_inter,
            seed=104,
        ),
        _run_aggregate_case(
            name="strict_3level_exog",
            df=df_exog,
            spec=spec_exog,
            key_cols=keys_exog,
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
            key_cols=keys_absent,
            seed=106,
        ),
        _run_aggregate_case(
            name="duplicate_rows",
            df=df_dup,
            spec=spec_dup,
            key_cols=keys_dup,
            exog_vars={"x": ["sum", "mean", "count"]},
            seed=107,
        ),
        _run_aggregate_case(
            name="grouped_unsorted_spec",
            df=df_grouped.loc[df_grouped["ds"] < pd.Timestamp("2020-05-01")].reset_index(drop=True),
            spec=unsorted_grouped_spec,
            key_cols=keys_grouped,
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


def main() -> None:
    gen_hts_aggregate()


if __name__ == "__main__":
    main()
