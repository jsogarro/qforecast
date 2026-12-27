#!/usr/bin/env python3
"""Benchmark harness comparing statsforecast (Python) against qforecast.

Produces a table of wall-clock seconds per model for N in 1e3, 1e4, 1e5 series
of T=144 daily observations and horizon h=12.

Usage:
    python3 benchmarks/run.py
    python3 benchmarks/run.py --ns 1000,10000,100000 --t 144 --h 12 --n-jobs 1
"""
from __future__ import annotations

import argparse
import gc
import sys
import time

import numpy as np
import pandas as pd
from statsforecast import StatsForecast
from statsforecast.models import Naive, SeasonalNaive


def _make_df(n_series: int, n_obs: int) -> pd.DataFrame:
    uids = np.repeat([f"s{i}" for i in range(n_series)], n_obs)
    dates = np.tile(pd.date_range(start="2020-01-01", periods=n_obs, freq="D").to_numpy(), n_series)
    base = 10.0 + np.sin(2.0 * np.pi * np.arange(n_obs, dtype=float) / 12.0)
    offsets = 0.01 * np.arange(n_series, dtype=float)[:, None]
    y = (base[None, :] + offsets).ravel()
    return pd.DataFrame({"unique_id": uids, "ds": dates, "y": y})


def _bench_one(
    df: pd.DataFrame,
    model: object,
    h: int,
    n_jobs: int,
) -> float:
    sf = StatsForecast(models=[model], freq="D", n_jobs=n_jobs)
    t0 = time.perf_counter()
    sf.forecast(h=h, df=df)
    return time.perf_counter() - t0


def run_benchmarks(
    ns: list[int],
    n_obs: int,
    h: int,
    n_jobs: int,
) -> pd.DataFrame:
    df_warm = _make_df(16, max(24, n_obs))
    for model in (Naive(), SeasonalNaive(season_length=12)):
        _bench_one(df=df_warm, model=model, h=h, n_jobs=n_jobs)
    del df_warm
    gc.collect()

    rows: list[dict[str, object]] = []
    for n_series in ns:
        df = _make_df(n_series, n_obs)
        for name, model in (
            ("naive", Naive()),
            ("seasonal_naive", SeasonalNaive(season_length=12)),
        ):
            sec = _bench_one(df=df, model=model, h=h, n_jobs=n_jobs)
            rows.append(
                {
                    "engine": "statsforecast",
                    "n_series": n_series,
                    "model": name,
                    "path": "python",
                    "threads": n_jobs,
                    "seconds": round(sec, 4),
                }
            )
        del df
        gc.collect()
    return pd.DataFrame(rows)


def main() -> None:
    parser = argparse.ArgumentParser(description="Benchmark statsforecast across N series.")
    parser.add_argument("--ns", default="1000,10000,100000", help="Comma-separated series counts.")
    parser.add_argument("--t", type=int, default=144, help="Observations per series.")
    parser.add_argument("--h", type=int, default=12, help="Forecast horizon.")
    parser.add_argument("--n-jobs", type=int, default=1, help="StatsForecast n_jobs.")
    args = parser.parse_args()

    ns = [int(x.strip()) for x in args.ns.split(",") if x.strip()]
    sys.stdout.write(f"=== statsforecast Benchmarks (T={args.t}, h={args.h}, n_jobs={args.n_jobs}) ===\n")
    res = run_benchmarks(ns=ns, n_obs=args.t, h=args.h, n_jobs=args.n_jobs)
    sys.stdout.write(f"{res.to_string(index=False)}\n")


if __name__ == "__main__":
    main()
