# qforecast

Native q time-series forecasting library for kdb+ 4.1 and PeachQ (`>= 0.94.20261210`).

## Quick start

Use Git and either kdb+ 4.1 or PeachQ. Run these commands in a directory where you want both repositories. Here `q` is the executable for your engine.

```bash
git clone https://github.com/jsogarro/qforecast.git
git clone https://github.com/jsogarro/qstats.git
git -C qstats switch --detach ae92a6c431d9659e579ecf6ed3643fe5c7055f67
export QPATH="$PWD"
export QSTATS_LIB="$PWD/qstats/src/load.q"
cd qforecast
q -q
```

Choose one loading method. On **kdb+ 4.1 or PeachQ**, load the scripts from the qforecast directory.

```q
\l ../qstats/src/load.q
\l q/load.q
\l sf/q/load.q
\l hts/q/load.q
```

On **PeachQ**, you can instead load the modules from the parent directory on `QPATH`. Both methods define the same global namespaces.

```q
qs:use`qstats
fc:use`qforecast
sf:use`qforecast.sf
hts:use`qforecast.hts
```

### Forecast sales and reconcile the shop total

The table records sales of two items over two days. Aggregate by shop and item, then use the StatsForecast naive model to repeat the last observation for day 3.

```q
sales:([] shop:4#`A; item:`tea`coffee`tea`coffee; ds:1 1 2 2; y:3 6 4 8f);
tree:.hts.aggregate[sales;(enlist `shop;`shop`item);()!()];
base:.fc.forecast[enlist .sf.naive[()!()];tree`Y;1;()!()];
base
```

Coffee sells 8 units and tea sells 4, for a shop forecast of 12. Suppose a separate estimate puts shop sales at 15. Bottom-up reconciliation keeps the item forecasts and replaces the shop estimate with their sum. Compare `naive` and `naive_bottom_up` in the result.

```q
adjusted:update naive:15f from base where id=`A;
result:.hts.reconcile[adjusted;tree`S;tree`tags;.hts.bottom_up[];()!()];
result
```

Exit q with `\\` and run the tests and examples in the same shell.

```bash
q test/run_all.q -q
q examples/run_examples.q -q
```

See [Testing](#testing) for the packaging checks.

## Namespaces

| Namespace | Entry | Surface |
|-----------|-------|---------|
| `.fc` | `q/load.q`, `init.q` | `.fc.validate`, `.fc.require`, `.fc.has`, `.fc.need`, `.fc.register`, `.fc.panel`, `.fc.unpanel`, `.fc.fill_gaps`, `.fc.id_time_grid`, `.fc.future_frame`, `.fc.freq_infer`, `.fc.step`, `.fc.to_ref_names`, `.fc.from_ref_names`, `.fc.evaluate`, `.fc.spec`, `.fc.naive`, `.fc.seasonal_naive`, `.fc.fit`, `.fc.predict`, `.fc.forecast`, `.fc.fitted_values`, `.fc.cv_splits`, `.fc.cross_validation`, `.fc.cv_fitted_values`, `.fc.conformal`, `.fc.log`, `.fc.diff`, `.fc.standard`, `.fc.minmax`, `.fc.robust`, `.fc.global`, `.fc.tfm_fit_transform`, `.fc.tfm_inverse`, `.fc.tfm_update`, `.fc.pipeline`, `.fc.fourier`, `.fc.trend`, `.fc.time_features`, `.fc.future_exog_to_historic`, `.fc.features`, `.fc.simulate` |
| `.fcm` | `q/load.q`, `init.q` | `.fcm.mae`, `.fcm.mse`, `.fcm.rmse`, `.fcm.bias`, `.fcm.cfe`, `.fcm.pis`, `.fcm.spis`, `.fcm.linex`, `.fcm.mape`, `.fcm.smape`, `.fcm.nd`, `.fcm.wape`, `.fcm.mase`, `.fcm.rmae`, `.fcm.msse`, `.fcm.rmsse`, `.fcm.quantile_loss`, `.fcm.scaled_quantile_loss`, `.fcm.mqloss`, `.fcm.scaled_mqloss`, `.fcm.scaled_crps`, `.fcm.coverage`, `.fcm.calibration`, `.fcm.winkler`, `.fcm.tweedie_deviance` |
| `.sf` | `sf/q/load.q`, `sf/init.q` | `.sf.naive`, `.sf.seasonal_naive`, `.sf.rwd`, `.sf.historic_average`, `.sf.window_average`, `.sf.seasonal_window_average`, `.sf.constant`, `.sf.zero`, `.sf.nan`, `.sf.ses`, `.sf.ses_opt`, `.sf.seasonal_es`, `.sf.seasonal_es_opt`, `.sf.croston`, `.sf.croston_opt`, `.sf.croston_sba`, `.sf.adida`, `.sf.imapa`, `.sf.tsb`, `.sf.garch`, `.sf.arch` |
| `.hts` | `hts/q/load.q`, `hts/init.q` | `.hts.aggregate`, `.hts.aggregate_temporal`, `.hts.future_frame`, `.hts.cross_temporal_tags`, `.hts.smatrix`, `.hts.from_dense`, `.hts.is_strictly_hierarchical`, `.hts.bottom_up`, `.hts.top_down`, `.hts.middle_out`, `.hts.min_trace`, `.hts.optimal_combination`, `.hts.reconcile` |
| `.mlf` | `mlf/q/load.q`, `mlf/init.q` | `.mlf.lag`, `.mlf.rolling_mean`, `.mlf.rolling_std`, `.mlf.rolling_min`, `.mlf.rolling_max`, `.mlf.rolling_quantile`, `.mlf.seasonal_rolling_mean`, `.mlf.seasonal_rolling_std`, `.mlf.seasonal_rolling_min`, `.mlf.seasonal_rolling_max`, `.mlf.seasonal_rolling_quantile`, `.mlf.expanding_mean`, `.mlf.expanding_std`, `.mlf.expanding_min`, `.mlf.expanding_max`, `.mlf.expanding_quantile`, `.mlf.ewm`, `.mlf.offset`, `.mlf.combine`, `.mlf.lookup_lag`, `.mlf.feature_name`, `.mlf.differences`, `.mlf.local_standard`, `.mlf.local_minmax`, `.mlf.local_robust`, `.mlf.global_transform`, `.mlf.forecaster`, `.mlf.preprocess` |
| `.prophet` **(preview)** | `prophet/q/load.q`, `prophet/init.q` | Model specification, trend evaluation, seasonality, holiday and regressor features, the log posterior with its analytic gradient, MAP fitting (`.prophet.fit`), and deterministic prediction (`.prophet.predict`, `.prophet.predict_components`, `.prophet.make_future`). No interval columns yet. |

## Installation

qforecast provides two entry points that define the same global namespaces (`.fc`, `.fcm`) and print nothing on load:

- `q/load.q` loads the core modules from its own directory via `\l` on kdb+ 4.1 and PeachQ.
- `init.q` is the KDB-X / PeachQ module entry (``use`qforecast``), exporting `.fc` and `.fcm`.

Dependencies are declared in `qpkg.json` (currently pinning `qstats` at commit `ae92a6c431d9659e579ecf6ed3643fe5c7055f67`). `qpkg.json` is a repository-local manifest read by `scripts/install.sh` and `q/load.q`.

### Module path (PeachQ >= 0.94 / KDB-X)

Install `qforecast` and its pinned dependencies into a module directory and point `QPATH` at it:

```bash
sh scripts/install.sh --dir ~/q/mod
export QPATH="$HOME/q/mod"
```

```q
qs:use`qstats             / analytic intervals, GARCH, ARCH, MinTrace and OptimalCombination
fc:use`qforecast          / exports `fc`fcm!(.fc;.fcm) -> call fc.fc.forecast, fc.fcm.mae
sf:use`qforecast.sf       / exports .sf directly -> call sf.rwd
hts:use`qforecast.hts     / exports .hts directly -> call hts.reconcile
mlf:use`qforecast.mlf     / exports .mlf directly -> call mlf.preprocess
p:use`qforecast.prophet   / exports .prophet directly -> call p.model
```

### Plain `\l` (kdb+ 4.1 and PeachQ)

From the qforecast checkout with qstats alongside it, load all packages with these commands.

```q
\l ../qstats/src/load.q
\l q/load.q
\l sf/q/load.q
\l hts/q/load.q
\l mlf/q/load.q
\l prophet/q/load.q
```

Set `QSTATS_QUIET=1` in the environment to suppress the `qstats` load banner when loading via `src/load.q`.

## Data Contract and Panel

Long-format input tables have columns `id` (symbol), `ds` (temporal or integer), `y` (numeric), and optional numeric exogenous columns. Column names are configurable via `opts` (`id_col`, `time_col`, `target_col`).

```q
t:([] id:`a`a`b; ds:2020.01.01 2020.01.03 2020.01.02; y:1 3 10f);
.fc.freq_infer t`ds                                      / 1D00:00:00.000000000
.fc.step[2020.01.31; `month; 0 1 2]                      / 2020.01.31 2020.02.29 2020.03.31
.fc.id_time_grid[t; 1D00:00:00; ()!()]                   / regular (id, ds) grid
.fc.fill_gaps[t; 1D00:00:00; ()!()]                      / 0n-filled long table
.fc.future_frame[t; 2; (enlist `freq)!enlist 1D00:00:00] / next 2 timestamps per id
p:.fc.panel[t; ()!()]                                    / time-major panel (`ids`ds`freq`Y`n`start`X)
.fc.unpanel[p; enlist p`Y; enlist `y]                    / long table over each series' span
.fc.to_ref_names `id`ds`seasonal_naive_lo_90             / (`unique_id;`ds;`$"seasonal_naive-lo-90")
.fc.from_ref_names (`unique_id;`ds;`$"AutoETS-hi-95")    / `id`ds`AutoETS_hi_95
```

See [docs/api-reference.md](docs/api-reference.md) for signatures, arguments, return shapes, and error conditions, [docs/user-guide.md](docs/user-guide.md) for usage details, and [examples/run_examples.q](examples/run_examples.q) for the executable examples suite.

## Forecast Metrics and Evaluation

All 25 `utilsforecast`-compatible losses live in `.fcm` and accept either numeric vectors (returning a float scalar) or `T x N` time-major panel matrices (returning a float `N`-vector). `.fc.evaluate[t;metrics;opts]` computes metrics per `(id, metric)` (or `(id, cutoff, metric)`) with optional `train`, `level`, `agg` (`mean`, `median`, `sum`, `min`, `max`, `weighted_mean`, or a callable), and `weights`:

```q
.fcm.mae[10 12 14f; 9 13 15f]                                / 1f
.fcm.mase[10 12f; 11 11f; 6 8 10f; 1]                        / 0.5
.fcm.winkler[10 15f; 8 12f; 12 14f; 80]                      / 8f
t:([] id:`a`a`b`b; ds:1 2 1 2; y:10 12 20 24f; m1:9 13 19 25f; m2:11 11 21 23f);
.fc.evaluate[t; `mae`rmse`smape; ()!()]                      / per-series metrics table
.fc.evaluate[t; `mae`rmse; (enlist `agg)!enlist `mean]       / aggregated across series
```

## Model Contract and Many-Series Driver

Models implement a uniform specification built with `.fc.spec[name;fit;predict;opts]` supporting per-series (`fit`/`predict`), whole-panel (`panel_fit`/`panel_predict`), state-forwarding (`forward`), in-sample (`fitted`), required exogenous columns (`needs`), and interval modes (`analytic`, `conformal`, `none`).

```q
t:([] id:`a`a`a`b`b`b; ds:(2020.01.01+til 3),2020.01.01+til 3; y:1 2 3 10 12 14f);
ms:(.fc.naive[()!()]; .fc.seasonal_naive[(enlist `season_length)!enlist 2]);
fs:.fc.fit[ms; t; ()!()];
.fc.predict[fs; 2; (enlist `level)!enlist 80 95]          / forecasts with 80%/95% intervals
.fc.fitted_values fs                                      / in-sample fitted values
res:.fc.forecast[ms; t; 2; `level`fitted!(80 95; 1b)];   / one-shot forecast + fitted table
```

## Temporal Cross-Validation and Backtesting

`.fc.cv_splits[P;opts]` generates per-series training/test index ranges and cutoffs, `.fc.cross_validation[models;t;opts]` evaluates models across those windows with optional refit scheduling (`refit`: `1b`, `0b`, or integer `k`), confidence intervals (`level`), and in-sample predictions (`fitted:1b`), and `.fc.cv_fitted_values[res]` extracts the cross-validation fitted table.

```q
t:([] id:14#`s0; ds:2020.01.01+til 14; y:1f+til 14);
p:.fc.panel[t; ()!()];
.fc.cv_splits[p; `h`n_windows`step_size!(2; 3; 2)]                 / end-anchored expanding windows
.fc.cv_splits[p; `h`initial`step_size`input_size!(2; 5; 3; 5)]     / start-anchored sliding windows
cv:.fc.cross_validation[enlist .fc.naive[()!()]; t; `h`n_windows`step_size!(2; 3; 2)];
res:.fc.cross_validation[enlist .fc.naive[()!()]; t; `h`n_windows`step_size`fitted!(2; 3; 2; 1b)];
.fc.cv_fitted_values res
```

### Splitter Mapping (sktime, pmdarima, Darts)

| Reference splitter / method | `.fc.cv_splits` / `.fc.cross_validation` options |
|---|---|
| `sktime` `ExpandingWindowSplitter(fh=1..h, initial_window=w0, step_length=s)` | `` `h`initial`step_size!(h; w0; s) `` (`input_size` null/omitted) |
| `sktime` `SlidingWindowSplitter(fh=1..h, window_length=w, step_length=s)` | `` `h`initial`step_size`input_size!(h; w; s; w) `` |
| `sktime` `SingleWindowSplitter(fh=1..h, window_length=w)` | `` `h`n_windows`input_size!(h; 1; w) `` |
| `sktime` `CutoffSplitter` (regularly spaced cutoffs) | `` `h`initial`step_size`input_size!(h; first_cutoff+1; s; w) `` (runs through the end of the series; filter `.fc.cv_splits` via `sp2:select from sp where cutoff_idx in wanted`, then filter `cv` via `where (id;cutoff) in (sp2`id;sp2`cutoff)`) |
| `pmdarima` `RollingForecastCV(h=h, step=s, initial=w0)` | `` `h`initial`step_size!(h; w0; s) `` |
| `pmdarima` `SlidingWindowForecastCV(h=h, step=s, window_size=w)` | `` `h`initial`step_size`input_size!(h; w; s; w) `` |
| `Darts` `historical_forecasts(start, forecast_horizon=h, stride=s, retrain=r)` / `backtest` | `` `h`initial`step_size`refit!(h; start; s; r) `` (and `input_size` for fixed-length training windows; use ``select by id, cutoff from `ds xasc cv`` for `last_points_only`) |

## Conformal Prediction Intervals

`.fc.conformal[opts]` configures distribution-free prediction intervals (`conformal_distribution` or `conformal_error`) calibrated from rolling absolute forecast errors at fit time. Pass a conformal spec either globally via driver ``opts`intervals`` (applies to every model and overrides any model-level setting) or per model via `prediction_intervals` on `.fc.naive`, `.fc.seasonal_naive`, and `.sf.*` constructors (which lets you mix analytic and conformal models in a single `.fc.forecast`, `.fc.fit`/`.fc.predict`, or `.fc.cross_validation` call):

```q
t:([] id:20#`s0; ds:2020.01.01+til 20; y:10f+(0.5*til 20)+sin til 20);
ci:.fc.conformal[`n_windows`h`method!(3; 2; `conformal_distribution)];
fs:.fc.fit[enlist .fc.naive[()!()]; t; (enlist `intervals)!enlist ci];
.fc.predict[fs; 2; (enlist `level)!enlist 80 95]                                     / uses stored cs
.fc.forecast[enlist .fc.naive[()!()]; t; 2; `level`intervals!(80 95; ci)]            / one-shot conformal
.fc.forecast[(.fc.naive[()!()]; .fc.naive[`alias`prediction_intervals!(`nv_ci; ci)]);
  t; 2; (enlist `level)!enlist 80 95]                                                / analytic + conformal together
.fc.cross_validation[enlist .fc.naive[()!()]; t; `h`n_windows`level`intervals!(2; 2; enlist 80f; ci)]
```

## Target Transforms, Pipeline, and Exogenous Features

Invertible local transforms (`.fc.log`, `.fc.diff`, `.fc.standard`, `.fc.minmax`, `.fc.robust`) and pooled global transforms (`.fc.global`) can be applied standalone (`.fc.tfm_fit_transform`, `.fc.tfm_inverse`, `.fc.tfm_update`) or wrapped around any model spec with `.fc.pipeline[steps;model]`. Exogenous features (`.fc.fourier`, `.fc.trend`, `.fc.time_features`, `.fc.future_exog_to_historic`, `.fc.features`) produce aligned `` `df`future `` tables:

```q
t:([] id:6#`s0; ds:2020.01.01+til 6; y:10 12 15 19 24 30f; x1:1 2 3 4 5 6f);
m:.fc.pipeline[enlist .fc.diff 1; .fc.naive[(enlist `alias)!enlist `diff_naive]];
(.fc.forecast[enlist m; t; 3; ()!()])`diff_naive         / 36 42 48f
fe:.fc.features[t; (.fc.trend[; 1D00:00:00;]; .fc.fourier[; 1D00:00:00; 7; 1;]; .fc.time_features[; 1D00:00:00; `dayofweek`month;]); 2];
cols fe`future                                            / `id`ds`trend`sin1_7`cos1_7`dayofweek`month
```

## Simulation, Scale, and Benchmarks

`.fc.simulate[models;t;h;opts]` generates `n_paths` simulated future paths per series from models implementing `sample` (`.fc.naive`, `.fc.seasonal_naive`, or custom specs), supporting seeded normal or bootstrap draws and deterministic innovation replay via the `draws` option. `.fc.fit`, `.fc.predict`, `.fc.forecast`, `.fc.cross_validation`, and `.fc.simulate` accept `threads` + `chunk` for chunked `peach` execution, and `.fc.panel` accepts splayed and partitioned tables with `id_range` / `ids` filtering:

```q
t:([] id:6#`s0; ds:2020.01.01+til 6; y:10 12 11 14 13 16f);
.fc.simulate[.fc.naive[()!()]; t; 2; `n_paths`draws!(2; (1 2f; -1 -2f))]
t2:t,update id:`s1 from t;
.fc.simulate[(.fc.naive[()!()]; .fc.seasonal_naive[(enlist `season_length)!enlist 3]); t2; 4; `n_paths`seed`threads`chunk!(100; 42; 1b; 1)]
.fc.panel[t2; (enlist `id_range)!enlist `s0`s0]
```

Run the benchmark scripts for `N = 1,000; 10,000; 100,000` series of 144 daily observations (`h = 12`):

```bash
q benchmarks/run.q -q
"$PEACHQ_Q" benchmarks/run.q
python3 benchmarks/run.py --ns 1000,10000,100000 --t 144 --h 12 --n-jobs 1
```

Observed single-thread wall-clock seconds (`T = 144`, `h = 12`; kdb+ 4.1 and PeachQ 0.94 run in `linux/amd64` containers under Apple Silicon emulation, Python 3.12 runs natively; per-series fitted dictionaries cap at `N = 10,000` by default via `BENCH_MAX_PS_N`, while `panel_fit` scales cleanly to `N = 100,000`):

| Engine & Path | Model | N = 1,000 | N = 10,000 | N = 100,000 |
|---|---|---:|---:|---:|
| kdb+ 4.1 (`panel`) | `naive` | 0.020 s | 0.868 s | 10.54 s |
| kdb+ 4.1 (`panel`) | `seasonal_naive` | 0.026 s | 0.709 s | 6.60 s |
| kdb+ 4.1 (`per_series`) | `naive` | 0.029 s | 0.459 s | — |
| kdb+ 4.1 (`per_series`) | `seasonal_naive` | 0.035 s | 0.400 s | — |
| kdb+ 4.1 (`panel_slice` / `per_series`) | `ema` | 0.014 s / 0.004 s | 0.116 s / 0.012 s | — |
| PeachQ 0.94 (`panel`) | `naive` | 0.127 s | 1.241 s | 15.53 s |
| PeachQ 0.94 (`panel`) | `seasonal_naive` | 0.127 s | 1.159 s | 15.73 s |
| PeachQ 0.94 (`per_series`) | `naive` | 0.153 s | 3.604 s | — |
| PeachQ 0.94 (`per_series`) | `seasonal_naive` | 0.196 s | 3.739 s | — |
| PeachQ 0.94 (`panel_slice` / `per_series`) | `ema` | 0.055 s / 0.002 s | 0.447 s / 0.022 s | — |
| Python `statsforecast` 2.1.1 | `naive` | 0.072 s | 0.259 s | 15.20 s |
| Python `statsforecast` 2.1.1 | `seasonal_naive` | 0.031 s | 0.284 s | 12.80 s |

Default path selection: `naive` and `seasonal_naive` default to `panel_fit` / `panel_predict` (avoids allocating `N` per-series dictionaries at `N = 100,000` and is ~3x faster than per-series on PeachQ at `N = 10,000`); `ema`-based recursions default to per-series unpadded `ema` under chunked `peach` (10–20x faster than `.fc._ema_panel` at `N = 10,000`).

## Baselines and Simple Exponential Smoothing (`.sf`)

`qforecast.sf` (`sf/q/load.q` or ``use`qforecast.sf``) provides statsforecast-compatible baseline and simple exponential smoothing models implementing the full model contract (per-series and `panel_fit`/`panel_predict`):

- Analytic normal intervals and in-sample fitted values: `.sf.naive`, `.sf.seasonal_naive`, `.sf.rwd` (random walk with drift), `.sf.historic_average`, `.sf.constant`, `.sf.zero`, `.sf.nan`.
- Point forecasts with conformal-only intervals (via model-level `prediction_intervals` or driver ``opts`intervals``) and no in-sample fitted values: `.sf.window_average`, `.sf.seasonal_window_average`.
- Simple exponential smoothing built on native `ema` with in-sample fitted values and conformal-only intervals: `.sf.ses`, `.sf.ses_opt` (golden-section SSE optimisation on `(0.01, 0.99)`), `.sf.seasonal_es`, `.sf.seasonal_es_opt`.

```q
\l ../qstats/src/load.q
\l q/load.q
\l sf/q/load.q
t:([] id:12#`s0; ds:2020.01.01+til 12; y:10f+(1.5*til 12)+sin til 12);
ci:.fc.conformal[`n_windows`h!(2; 2)];
ms:(.sf.rwd[()!()]; .sf.window_average[`window_size`prediction_intervals!(4; ci)]);
.fc.forecast[ms; t; 2; (enlist `level)!enlist 80 95]
t:([] id:8#`s0; ds:2020.01.01+til 8; y:1f+til 8);
ms:(.sf.rwd[()!()]; .sf.historic_average[()!()]; .sf.ses[(enlist `alpha)!enlist 0.5]; .sf.seasonal_es[`season_length`alpha!(3; 0.5)]);
.fc.forecast[ms; t; 3; (enlist `fitted)!enlist 1b]
.fc.forecast[enlist .sf.seasonal_es_opt[(enlist `season_length)!enlist 3]; t; 3; ()!()]
```

## Intermittent demand (`.sf`)

Keep zero-demand periods in the history. Each model forecasts units per period and supports fitted values and conformal intervals. TSB smooths demand size and occurrence probability separately.

```q
t:([] id:7#`item; ds:2020.01.01+til 7; y:0 4 0 0 8 0 0f);
ms:(.sf.croston[()!()]; .sf.croston_opt[()!()]; .sf.croston_sba[()!()];
    .sf.adida[()!()]; .sf.imapa[()!()]; .sf.tsb[`alpha_d`alpha_p!0.2 0.3]);
.fc.forecast[ms;t;2;()!()]
```

## Volatility (`.sf`)

Load qstats before `qforecast.sf`. Use `.sf.garch` for returns whose variance depends on past squared returns and past variances. Use `.sf.arch` for squared returns alone. Both simulate a path. Supply standard normal innovations to reproduce it.

```q
t:([] id:8#`asset;ds:2020.01.01+til 8;y:1 -2 0.5 1 -1 0.2 -0.4 1.2);
d:`fitted`forecast!(7#0f;1 -1f);
m:.sf.garch[(enlist `draws)!enlist d];
a:.sf.arch[(enlist `draws)!enlist d];
.fc.forecast[(m;a);t;2;()!()]
```

The driver returns a column of simulated returns for each model. For conditional variances, read `` `sigma2 `` from the [model prediction](docs/api-reference.md#volatility-models).

## Hierarchical Aggregation and Reconciliation (`.hts`)

`qforecast.hts` aggregates bottom-level series into a hierarchy or grouping. Pass the summing structure `S` and level tags to `.hts.reconcile` to reconcile base forecasts. Load qstats first for MinTrace and OptimalCombination.

```q
\l ../qstats/src/load.q
\l q/load.q
\l hts/q/load.q
t:([] Country:`US`US`US`US; Region:`East`East`West`West; City:`BOS`NYC`LAX`SFO; ds:4#2021.01.01; y:10 20 30 40f);
r:.hts.aggregate[t; (enlist `Country; `Country`Region; `Country`Region`City); ()!()];
r`Y                                                / aggregated long table (Country, Country/Region, Country/Region/City)
r`S                                                / compact summing structure (`ids`bottom`idx)
r`tags                                             / level name -> sorted series ids
.hts.smatrix r`S                                   / dense 7 x 4 float 0/1 summing matrix
.hts.from_dense[.hts.smatrix r`S; (r`S)`ids]       / round-trip back to S
.hts.is_strictly_hierarchical[r`S; r`tags]         / 1b
yhat:([] id:(r`S)`ids; ds:7#2021.02.01; naive:120 40 90 15 25 35 45f);
recs:(.hts.bottom_up[]; .hts.top_down[(enlist `method)!enlist `average_proportions];
  .hts.middle_out[`middle_level`top_down_method!(`$"Country/Region"; `forecast_proportions)]);
.hts.reconcile[yhat; r`S; r`tags; recs; (enlist `fitted)!enlist r`Y]
mt:.hts.min_trace[(enlist `method)!enlist `ols];
oc:.hts.optimal_combination[(enlist `method)!enlist `wls_struct];
out:.hts.reconcile[yhat;r`S;r`tags;(mt;oc);()!()];
first out`naive_min_trace_ols                   / 122.8571
first out`naive_optimal_combination_wls_struct  / 123.3333
```

MinTrace also accepts `wls_var`, `mint_cov` and `mint_shrink`. Supply actuals and each model’s in-sample predictions in `fitted` for these methods.

To reconcile months into quarters, group observations in blocks of three. The quarter carries the last date in its block. `.hts.cross_temporal_tags` combines each store and period into a single identifier.

```q
monthly:([] id:3#`A;ds:2024.01.01 2024.02.01 2024.03.01;y:2 3 5f);
.hts.future_frame[monthly;`month;2]`ds                / 2024.04.01 2024.05.01
te:.hts.aggregate_temporal[monthly;`quarter`month!3 1;()!()];
(te`Y)`y                                            / 10 2 3 5f
cs:(enlist `store)!enlist enlist `A;
ct:.hts.cross_temporal_tags[te`Y;cs;te`tags];
first (ct`Y)`cross_temporal_id                      / A//quarter-1
pred:.fc.forecast[enlist .fc.naive[()!()];monthly;3;(enlist `freq)!enlist `month];
blocks:.hts.aggregate_temporal[pred;`quarter`month!3 1;(enlist `target_cols)!enlist `naive];
tr:.hts.reconcile[blocks`Y;blocks`S;blocks`tags;.hts.bottom_up[];(enlist `temporal)!enlist 1b];
tr`naive_bottom_up                                  / 15 5 5 5f
```

## Lag Transforms, Preprocessing, and Target Transforms (`.mlf`)

`qforecast.mlf` (`mlf/q/load.q` or ``use`qforecast.mlf``) implements plain lags (`.mlf.lag`), all 19 `mlforecast` lag transforms in batch (`.mlf._apply_lag_tfm`) and single-step incremental update (`.mlf._update_lag_tfm`) form with exact `mlforecast` feature names (`.mlf.feature_name`), invertible fixed target-transform specs wrapping core `.fc` steps, and the supervised training-table builder (`.mlf.forecaster`, `.mlf.preprocess`):

- Rolling: `.mlf.rolling_mean`, `.mlf.rolling_std`, `.mlf.rolling_min`, `.mlf.rolling_max`, `.mlf.rolling_quantile`
- Seasonal rolling: `.mlf.seasonal_rolling_mean`, `.mlf.seasonal_rolling_std`, `.mlf.seasonal_rolling_min`, `.mlf.seasonal_rolling_max`, `.mlf.seasonal_rolling_quantile`
- Expanding & EWM: `.mlf.expanding_mean`, `.mlf.expanding_std`, `.mlf.expanding_min`, `.mlf.expanding_max`, `.mlf.expanding_quantile`, `.mlf.ewm`
- Compositions & lookup: `.mlf.offset`, `.mlf.combine`, `.mlf.lookup_lag`
- Fixed target transforms (wrapping `.fc` steps): `.mlf.differences`, `.mlf.local_standard`, `.mlf.local_minmax`, `.mlf.local_robust`, `.mlf.global_transform`
- Preprocessing table: `.mlf.forecaster`, `.mlf.preprocess` (date features, static feature validation, `dropna`, `keep_last_n`, optional `return_state:1b`)

```q
\l q/load.q
\l mlf/q/load.q
ctx:`y`X!(10 20 30 40 50f; (enlist `p)!enlist `A`B`A`B`A);
sp:.mlf.combine[.mlf.rolling_max[3; ()!()]; .mlf.rolling_min[3; ()!()]; `sub];
r:.mlf._apply_lag_tfm[sp; 1; ctx];
r`values                                           / 0n 0n 0n 20 20f
(.mlf._update_lag_tfm[sp; r`state; 60f; ()!()])`value  / 20f
(.mlf._apply_lag_tfm[.mlf.lookup_lag `p; 1; ctx])`values  / 0n 0n 10 20 30f

t:([] id:5#`a; ds:2020.01.01+til 5; y:10 12 15 19 24f; st:5#100f);
fc:.mlf.forecaster[(); `freq`lags`date_features`target_transforms!(1D00:00:00; enlist 1; `dayofweek`daysinmonth; enlist .mlf.differences 1)];
.mlf.preprocess[fc; t; `static_features`dropna!(enlist `st; 1b)]
```

## Prophet (`.prophet`, preview)

The package fits a model by maximum a posteriori estimation and predicts deterministically. Forecasts carry `trend`, the seasonal, holiday and regressor components, and `yhat`; interval columns (`yhat_lower`, `yhat_upper`) are not produced yet. Fitting needs qstats.

`qforecast.prophet` (`prophet/q/load.q` or ``use`qforecast.prophet``) implements Prophet's model specification, scaling, changepoint selection, trend evaluation, seasonality/holiday/regressor feature construction, and Stan log posterior with analytic gradient (`.prophet.model`, `.prophet.piecewise_linear`, `.prophet.piecewise_logistic`, `.prophet.flat_trend`, `.prophet.predict_trend`, `.prophet.fourier_series`, `.prophet.add_seasonality`, `.prophet.add_regressor`, `.prophet.logpost`, `.prophet.logpost_grad`) and fits and predicts with them (`.prophet.fit`, `.prophet.make_future`, `.prophet.predict`, `.prophet.predict_components`):

```q
\l q/load.q
\l prophet/q/load.q
m:.prophet.model[`growth`scaling`n_changepoints!(`linear; `absmax; 3)];
.prophet.piecewise_linear[0 0.5 1f; enlist 1f; 2f; 1f; enlist 0.5]            / 1 2 3.5
.prophet.piecewise_logistic[0 0.5 1f; 10 10 10f; 0#0f; 2f; 0.5; 0#0f]         / saturating logistic curve
.prophet.flat_trend[0 0.5 1f; 4f]                                             / 4 4 4f
.prophet.fourier_series[2020.01.01+til 5; 7f; 3]                              / 5 x 6 Fourier matrix
m:.prophet.add_seasonality[m; `monthly; 30.5; 2; `prior_scale`mode!(6f; `multiplicative)];
m:.prophet.add_regressor[m; `x1; `prior_scale`standardize!(4f; `auto)];
t:([] ds:2020.01.01+til 10; y:10f+2f*til 10; x1:100f+2f*til 10);
sr:.prophet._setup[m; t; 1b];
fm:.prophet._changepoints[.prophet._auto_seasonalities[sr`model]];
feat:.prophet._features[fm; sr`df];                                           / `X`cols`prior_scales`component_cols`modes`model
ig:.prophet._init_growth[fm; sr`df];
fm[`params]:`k`m`delta!(ig`k; ig`m; (count fm`changepoints_t)#0f);
.prophet.predict_trend[fm; ([] ds:2020.01.11 2020.01.12; x1:120 122f)]        / 30 32f
dat:.prophet._data[.prophet.model[(enlist `n_changepoints)!enlist 3]; ([] ds:2020.01.01+til 10; y:10f+2f*til 10)];
par:.prophet._init_par[dat`model; dat];
.prophet.logpost[dat; par]                                                    / -2.010816 (Stan lp__)
(.prophet.logpost_grad[dat; par])`sigma_obs                                   / -14f (natural-scale grad)
t2:([] ds:2021.01.01+til 12; y:5 7 6 9 8 10 11 10 12 14 12 15f);
fm2:.prophet.fit[.prophet.model[`uncertainty_samples`n_changepoints!(0;2)]; t2; ()!()];
fc2:.prophet.predict[fm2; .prophet.make_future[fm2; 3; ()!()]; ()!()];
(count fc2; cols fc2)                                                         / (15; `ds`trend`additive_terms`multiplicative_terms`yhat)
```

Inspect a regressor, reuse a fit, or score a saved Prophet model. The same
model options also work with the many-series driver.

```q
rt:update temp:12 11 12 13 14 15 13 18 17 16 13 12f from t2;
rm:.prophet.add_regressor[.prophet.model[`n_changepoints`uncertainty_samples!(0;0)];`temp;()!()];
rf:.prophet.fit[rm;rt;()!()];
.prophet.regressor_coefficients rf
p:.prophet.warm_start_params rf
s:.prophet.to_json rf
saved:.prophet.from_json s
.prophet.predict[saved;([] ds:2021.01.13 2021.01.14;temp:18 11f);(enlist `uncertainty_samples)!enlist 0]
spec:.prophet.spec[`uncertainty_samples`n_changepoints!(0;2)];
.fc.forecast[spec;update id:`a from t2;3;()!()]
```

## Dependency Checks and Capability Registry

`.fc.require[dep;names]` verifies package-level dependencies, `.fc.has[names]` checks availability without signaling, `.fc.need[names;why]` enforces option-level dependencies at call time, and `.fc.register[pkg;name;needs;ctor]` binds constructors or missing-dependency stubs:

```q
.fc.require[`qstats; `.dist.qnorm`.lm.fit]
.fc.has `.dist.qnorm
.fc.need[`.dist.qnorm; "analytic intervals"]
```

## Testing

The test suite (`test/run_all.q`) runs on both kdb+ 4.1 and PeachQ 0.94.

### kdb+ 4.1

```bash
QSTATS_LIB=/path/to/qstats/src/load.q q test/run_all.q -q
QSTATS_DIR=/path/to/qstats sh test/packaging/run.sh
```

### PeachQ 0.94

```bash
QSTATS_LIB=/path/to/qstats/src/load.q "$PEACHQ_Q" test/run_all.q
PEACHQ_Q="$PEACHQ_Q" QSTATS_DIR=/path/to/qstats sh test/packaging/run_peachq.sh
```

Set `JUNIT_XML=junit.xml` to emit JUnit XML from `test/run_all.q`. Any PeachQ-only conformance failures are tracked in `test/peachq-known-gaps.txt`; kdb+ 4.1 never skips tests.

## License

MIT. See [LICENSE](LICENSE).
