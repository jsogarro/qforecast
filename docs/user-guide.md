# qforecast User Guide

## Loading Modules

Load qforecast via `\l q/load.q` (followed by any satellite loader such as `\l sf/q/load.q`) on kdb+ 4.1 and PeachQ, or via `use` on PeachQ / KDB-X. When using analytic prediction intervals (`.dist.qnorm`), load `qstats` first (`\l lib/qstats/src/load.q` in plain mode, or ``qs:use`qstats`` in module mode). Note that ``fc:use`qforecast`` exports a two-namespace dictionary `` `fc`fcm!(.fc;.fcm) `` (so call `fc.fc.forecast` and `fc.fcm.mae`), whereas every satellite package exports its namespace directly (`sf.rwd`, `hts.reconcile`, `mlf.preprocess`, `p.model`).

## Long Table Contract

qforecast accepts unkeyed long-format tables with three standard columns and optional numeric exogenous columns:

- `id` (symbol): series identifier, no nulls
- `ds` (temporal or integer): timestamp (`timestamp`, `date`, `month`, `timespan`, `minute`, `second`, `time`, `long`, or `int`), no nulls
- `y` (numeric, cast to `float`): target value, may contain `0n` nulls

Custom column names can be passed via `opts` using `id_col`, `time_col`, and `target_col`.

## Frequencies

Supported frequencies are:

- Fixed-width `timespan` atoms (for example `1D00:00:00`, `7D00:00:00`, `0D01:00:00`, `0D00:15:00`)
- Calendar symbols `` `month ``, `` `quarter ``, `` `year `` (using q `month` arithmetic; month-end dates stay month-end across leap years and 30/31-day months)
- Positive `long` integers for integer-indexed series (for example `1`, `2`)

Business-day and custom offset strings are rejected with `invalid_arg`. Use `.fc.freq_infer[ds]` to infer the frequency from a timestamp vector with at least two distinct values (month vectors require a minimum gap of 1 month, or 3 / 12 months with all gaps divisible by 3 / 12; otherwise pass explicit `freq`, such as `` (enlist `freq)!enlist `month ``), and `.fc.step[ds;freq;k]` to advance timestamps by `k` steps.

## Gap Filling and Future Frames

Use `.fc.id_time_grid` to build the regular `(id, ds)` grid and `.fc.fill_gaps` to left-join observations onto it with `0n` for missing entries. Both default to ``start:`per_serie`` and ``end:`global``, and also accept `` `global ``, `` `per_serie ``, or an explicit timestamp scalar.

```q
t:([] id:`a`a`b; ds:2020.01.01 2020.01.03 2020.01.02; y:10 30 5f);
.fc.fill_gaps[t; 1D00:00:00; `start`end!`global`global]
```

Use `.fc.future_frame[t;h;opts]` to generate the next `h` timestamps per series (sorted by `id`).

## Time-Major Panels

`.fc.panel[t;opts]` converts a long table into a time-major dictionary `` `ids`ds`freq`Y`n`start`X `` where `Y` is a list of `T` float `N`-vectors (`T = count ds`, `N = count ids`). Shorter or ragged series are `0n`-padded outside their `[start; start + n)` row range, while observed rows whose `y` is `0n` preserve their `start` and `n` bounds. Any extra numeric columns are stored as `T x N` float matrices in `X`.

`.fc.unpanel[P;M;names]` converts one or more `T x N` matrices back to a long table over each series' `[start; start + n)` window.

## Reference Name Interchange

qforecast uses `id`, `<alias>_lo_<level>`, and `<alias>_hi_<level>` so column names work directly in qSQL. `.fc.to_ref_names` and `.fc.from_ref_names` convert tables and symbol lists to and from `unique_id`, `<alias>-lo-<level>`, and `<alias>-hi-<level>`.

## Model Contract and Capability Registry

Every forecasting model in qforecast is a specification dictionary created with `.fc.spec[name;fit;predict;opts]`. Required keys are `` `name`alias`fit`predict`opts ``; optional keys support whole-panel execution (`panel_fit`, `panel_predict`), state-preserving updates (`forward`), in-sample predictions (`fitted`), simulation (`sample`), required exogenous columns (`needs`), and interval mode (`intervals`: `` `analytic ``, `` `conformal ``, or `` `none ``).

- Per-series `fit[ctx;opts]` receives `` `y`ds`X`id `` (unpadded series values, timestamps, exogenous dictionary, and series id). `predict[fitted;h;fctx;level]` receives future `` `ds`X `` and sorted confidence levels.
- Whole-panel `panel_fit[P;opts]` receives the time-major panel `P` and returns a single panel state dictionary (`ids`, training lengths, model parameters, and optional `T x N` `fitted` matrix). `panel_predict[state;h;fctx;level]` returns a dictionary with `` `mean `` (an `h x N` float matrix) plus `` `lo `` and `` `hi `` (each a list of `count level` `h x N` float matrices, or empty `()` when `level` is empty), independent of training lengths.
- Packages and constructors use `.fc.has`, `.fc.need`, and `.fc.register` for capability checks: missing optional dependencies bind signalling stubs at registration time or signal at the call path that needs them.

## Many-Series Driver and Built-in Baselines

Two built-in baselines implement the full model contract (per-series, panel, `forward`, `fitted`, and analytic normal intervals using `qstats` `.dist.qnorm`):

- `.fc.naive[opts]` carries the last observation forward (`sigma * sqrt(1..h)`).
- `.fc.seasonal_naive[opts]` repeats the last `season_length` observations (`0n` for unobserved phases when `n < season_length`, `sigma * sqrt(1 + floor((step - 1) / season_length))`).

Use `.fc.fit` + `.fc.predict` when reusing fitted state across multiple horizons or exogenous scenarios, or `.fc.forecast` for one-shot forecasting:

```q
t:([] id:`a`a`a`b`b`b; ds:(2020.01.01+til 3),2020.01.01+til 3; y:1 2 3 10 12 14f);
ms:(.fc.naive[()!()]; .fc.seasonal_naive[(enlist `season_length)!enlist 2]);
res:.fc.forecast[ms; t; 2; `level`fitted!(80 95; 1b)];
res`forecast   / future forecasts and 80%/95% prediction intervals
res`fitted     / in-sample fitted values and fitted intervals
```

Pass ``fallback: .fc.naive[()!()]`` to replace only failing series with a fallback model while preserving the primary model's alias, and ``threads: 1b`` to evaluate per-series work with `peach`. For `.fc.seasonal_naive`, series with `n <= season_length` have zero residual degrees of freedom (`sigma = 0f`): forecast intervals with `fitted:0b` collapse to the point forecast, whereas `fitted:1b` with `level` signals `nyi: fitted intervals (seasonal_naive, n <= season_length)` unless `fallback` is set (likewise `nyi: fitted intervals (...)` for singleton `n <= 1` series on `.fc.naive` and `.sf.rwd`).

## Temporal Cross-Validation and Backtesting

`.fc.cv_splits[P;opts]` generates cutoffs and series-local `[train_start; train_end)` and `[test_start; test_end)` bounds without mutating or copying series data. Two anchoring modes are supported:

- **End-anchored** (default, matching `statsforecast` and `utilsforecast`): specify `h`, `step_size` (default `1`), and either `n_windows` (default `1`) or `test_size` (with `(test_size - h) mod step_size = 0`). Every series must have length strictly greater than `test_size`.
- **Start-anchored** (matching `pmdarima` and `sktime`): specify `h`, `initial`, and `step_size` (mutually exclusive with `n_windows` and `test_size`). Training ends at `initial, initial + step_size, ...` while at least `h` observations remain; ragged series naturally yield as many windows as fit.

In either mode, omitting `input_size` (or setting `0N`) yields expanding windows starting at index `0`, while setting a positive `input_size` yields sliding windows starting at `0 | train_end - input_size`.

`.fc.cross_validation[models;t;opts]` evaluates models across all generated windows:

- `refit:1b` (default) refits every window independently (enabling `panel_fit`/`panel_predict` and `peach` parallelism across windows). Pooled `.fc.pipeline` models containing `.fc.global` require aligned cutoffs across series and refitting every window (`refit:1b` or `refit:1`).
- `refit:0b` (or `0`) fits once at window `0` and calls `forward` on every window; positive integer `refit:k` fits at zero-based windows `0, k, 2k, ...` and calls `forward` on every window carrying the most recent fitted state. Both require every model (and any `fallback`) to implement `forward`.
- `fitted:1b` returns `` `cv`fitted ``, where `.fc.cv_fitted_values` extracts the in-sample predictions ordered by `(window, id, ds)`.
- Exogenous columns declared in `needs` are sliced automatically per window from `t` into `ctx`X` (training) and `fctx`X` (test).

```q
t:([] id:14#`s0; ds:2020.01.01+til 14; y:1f+til 14);
ms:(.fc.naive[()!()]; .fc.seasonal_naive[(enlist `season_length)!enlist 4]);
res:.fc.cross_validation[ms; t; `h`n_windows`step_size`refit`fitted!(2; 3; 2; 2; 1b)];
res`cv                      / cross-validation forecasts with cutoff and actual y
.fc.cv_fitted_values res    / in-sample fitted values across all windows
```

## Conformal Prediction Intervals

`.fc.conformal[opts]` configures distribution-free prediction intervals for any model spec, including models with ``intervals:`none`` and models that otherwise compute analytic intervals (which conformal intervals replace when configured).

- **Per-model vs driver configuration**: pass `prediction_intervals` to `.fc.naive`, `.fc.seasonal_naive`, or any `.sf.*` constructor to configure conformal intervals per model (letting analytic models such as `.sf.rwd` and conformal-only models such as `.sf.window_average` run together in one `.fc.forecast`, `.fc.fit`/`.fc.predict`, or `.fc.cross_validation` call), or pass `intervals` in driver `opts` to apply one conformal spec across every model in the call. When both are supplied, driver ``opts`intervals`` takes precedence over model-level `prediction_intervals`.
- **Calibration at fit time**: pass `intervals` to `.fc.fit` (or `.fc.forecast`) or set `prediction_intervals` on a model constructor. For each series of length `n`, the driver evaluates `eff_nw = min(n_windows, (n - 1) div h)` rolling `h`-step windows ending at the last observation (pooled across all series for `.fc.pipeline` models containing `.fc.global`, which require aligned cutoffs) and stores the `eff_nw x h` matrix of absolute forecast errors under `cs` inside the fitted state. `.fc.predict` reads only the stored `cs` and never needs the training history; passing `intervals` directly to `.fc.predict` signals `invalid_arg`. Point-only `.fc.forecast` without `level` skips conformity calibration even when a model carries `prediction_intervals`.
- **Sample-size rules**: at least `2h + 1` observations are required (`eff_nw >= 2`), otherwise `.fc.fit` / `.fc.forecast` signals `invalid_arg`. Series shorter than `n_windows * h + 1` emit a warning and calibrate with `eff_nw` windows.
- **Two interval methods**:
  - `` `conformal_distribution `` (default): forms the `2 * eff_nw` symmetric paths `(mean - cs; mean + cs)` per horizon and takes empirical linear quantiles at `(100 - level) / 200` and `1 - (100 - level) / 200`.
  - `` `conformal_error ``: takes the `level / 100` empirical linear quantile of `cs` per horizon and adds/subtracts it around `mean`.
- **Cross-validation**: pass `intervals` together with `level` to `.fc.cross_validation`. In end-anchored mode each series requires at least `2h + 1 + test_size` observations; each CV window calibrates on its own training slice.

```q
t:([] id:40#`s0; ds:2020.01.01+til 40; y:20f+(0.25*til 40)+2f*sin 0.5*til 40);
ci:.fc.conformal[`n_windows`h`method!(3; 3; `conformal_distribution)];
fs:.fc.fit[enlist .fc.naive[()!()]; t; (enlist `intervals)!enlist ci];
.fc.predict[fs; 3; (enlist `level)!enlist 80 95]
.fc.cross_validation[enlist .fc.naive[()!()]; t; `h`n_windows`level`intervals!(3; 2; enlist 80f; ci)]
```

## Target Transforms and Pipeline

Core target transforms live in `q/transform.q` and provide invertible local and global transformations that work both standalone (`.fc.tfm_fit_transform`, `.fc.tfm_inverse`, `.fc.tfm_update`) and wrapped around any model spec (`.fc.pipeline`):

- **Local steps** (fitted independently per series in chronological order):
  - `.fc.log[()!()]` (shorthand `` `log ``): natural log on strictly positive series, inverted by `exp`.
  - `.fc.diff[lags]`: sequential differencing (`1`, `12`, `1 4`, ...) requiring `n >= sum lags`, inverted for multi-step forecasts via cumulative `sums` from stored tails and for in-sample fitted values via lag addition.
  - `.fc.standard[opts]`, `.fc.minmax[opts]`, `.fc.robust[opts]` (shorthands `` `standard ``, `` `minmax ``, `` `robust ``): per-series standardization (population `dev`), min-max `[0, 1]` scaling, and median-centered robust scaling (``scale:`iqr`` or ``scale:`mad``). Leading nulls (for example after `.fc.diff`) are skipped automatically, and zero-scale/constant series use an effective scale of `1f` so round-trip inversion is exact.
- **Global step**:
  - `.fc.global[fit;transform;inverse]` fits once over the pooled target column across all series, reuses that single fitted state on `.fc.tfm_update` without refitting, and inverts every forecast column in `.fc.tfm_inverse`.
- **Inversion alignment**:
  - `.fc.tfm_inverse` aligns `fitted:1b` differencing offsets to the historical training timestamps (`ds`), and when `t` contains a `sample_id` column (for example from `.fc.simulate`), inverts each simulated trajectory independently (excluding `sample_id` from default inverted columns).
- **Model pipeline**:
  - `.fc.pipeline[steps;model]` wraps any `.fc` model spec with left-to-right forward transforms and right-to-left inversion for forecasts, intervals, and in-sample fitted values. When `steps` includes `.fc.global`, `.fc.pipeline` executes via `panel_fit`/`panel_predict` so global transforms pool across all series once in `.fc.fit`, `.fc.forecast`, conformal calibration, and `.fc.cross_validation` (requiring aligned cutoffs and `refit:1b` or `refit:1`). Local-only pipelines preserve per-series `peach` parallelism when the wrapped model has no panel hooks.

```q
t:([] id:6#`s0; ds:2020.01.01+til 6; y:10 12 15 19 24 30f);
m:.fc.pipeline[(.fc.diff 1; .fc.standard[()!()]); .fc.naive[(enlist `alias)!enlist `ds_naive]];
.fc.forecast[enlist m; t; 3; (enlist `fitted)!enlist 1b]
```

## Exogenous Feature Engineering

`q/features.q` generates aligned historical and future exogenous feature tables (returning `` `df`future ``) that plug directly into `.fc.fit`, `.fc.predict`, and `.fc.forecast`:

- `.fc.fourier[t;freq;season_length;k;h]` and `.fc.trend[t;freq;h]` build a shared `N + h` grid (`N = max n_i`) using float32 (`real`) intermediates matching `utilsforecast`: series `i` takes `[N - n_i; N)` historically (preserving original row order) and every series takes `[N; N + h)` for future rows.
- `.fc.time_features[t;freq;features;h]` computes built-in calendar attributes (including Monday=0 `dayofweek` and exact ISO 8601 `week`) and custom callables on unique timestamps.
- `.fc.future_exog_to_historic[t;freq;features;h]` shifts exogenous columns forward by `h` steps into historical and future tables.
- `.fc.features[t;steps;h]` composes multiple feature steps (as q projections, `` `trend ``, or step dictionaries) into a single `` `df`future `` pair.

```q
t:([] id:(5#`a),3#`b; ds:(2020.01.01+til 5),2020.01.03+til 3; y:1 2 3 4 5 10 20 30f; x1:100 101 102 103 104 200 201 202f);
r:.fc.features[t; (
  .fc.future_exog_to_historic[; 1D00:00:00; enlist `x1;];
  .fc.fourier[; 1D00:00:00; 7; 2;];
  .fc.trend[; 1D00:00:00;];
  .fc.time_features[; 1D00:00:00; `dayofweek`month;]); 2];
r`df      / training table with shifted x1, harmonics, trend, and calendar features
r`future  / aligned h-step future exogenous table for .fc.predict
```

## Baselines and Analytic Intervals (`qforecast.sf`)

Load `qforecast.sf` via `\l sf/q/load.q` (after `q/load.q`) on kdb+ 4.1 or ``sf:use`qforecast.sf`` on PeachQ/KDB-X (which automatically loads `qforecast` core). All nine baseline constructors register under `.sf` and provide both per-series (`fit`/`predict`) and whole-panel (`panel_fit`/`panel_predict`) execution:

- **Analytic normal intervals + fitted values**: `.sf.naive`, `.sf.seasonal_naive`, `.sf.rwd`, `.sf.historic_average`, `.sf.constant`, `.sf.zero`, and `.sf.nan`.
  - `.sf.rwd` extrapolates the historical drift `(y[n - 1] - y[0]) / (n - 1)` with forecast standard error `sigma * sqrt(step * (1 + step / (n - 1)))` and fitted standard error `sigma`.
  - `.sf.historic_average` forecasts the series mean with constant forecast and fitted standard error `sigma * sqrt(1 + 1 / n)`.
  - `.sf.constant`, `.sf.zero`, and `.sf.nan` output constant forecasts, fitted values, and zero-width interval bounds, and implement `forward` for non-refitting cross-validation (`refit:0b` or integer `k`).
- **Conformal-only intervals, no fitted values**: `.sf.window_average` and `.sf.seasonal_window_average`.
  - Both return `0n` forecasts when a series is shorter than the required window (`window_size` or `season_length * window_size`).
  - Neither provides in-sample fitted values; calling `.fc.fitted_values` or `.fc.forecast[..., fitted:1b]` signals `nyi: fitted (<alias>)`.
  - Pass a `.fc.conformal` specification either on the model constructor (`prediction_intervals`) — enabling mixed analytic and conformal models in a single driver call — or globally via driver ``opts`intervals`` (which overrides `prediction_intervals`).
- **Simple exponential smoothing (`.sf.ses`, `.sf.ses_opt`, `.sf.seasonal_es`, `.sf.seasonal_es_opt`)**:
  - Built on native `ema` (with panel fits for `.sf.ses` using `.fc._ema_panel`); all four provide in-sample fitted values (`0n, -1 _ e`) and use conformal prediction intervals through `.fc.conformal`.
  - `.sf.ses` and `.sf.seasonal_es` require `alpha` strictly in `(0, 1)`. `.sf.ses_opt` and `.sf.seasonal_es_opt` optimise `alpha` over `(0.01, 0.99)` via golden-section search on one-step SSE (`.sf._ses_opt_alpha`).
  - Seasonal variants drop any incomplete leading season (`n mod season_length` leading points), fit each seasonal phase independently, and return `0n` forecasts when `n < season_length`.

```q
\l lib/qstats/src/load.q
\l q/load.q
\l sf/q/load.q
t:([] id:24#`s0; ds:2020.01.01+til 24; y:10f+(0.5*til 24)+2f*sin 0.5*til 24);
ci:.fc.conformal[`n_windows`h`method!(2; 3; `conformal_distribution)];
ms:(.sf.rwd[()!()]; .sf.window_average[`window_size`prediction_intervals!(6; ci)]);
.fc.forecast[ms; t; 3; (enlist `level)!enlist 80 95]
.fc.forecast[(.sf.window_average[(enlist `window_size)!enlist 6]; .sf.ses_opt[()!()]; .sf.seasonal_es_opt[(enlist `season_length)!enlist 4]); t; 3; `level`intervals!(80 95; ci)]
```

## Intermittent demand (`qforecast.sf`)

Include one row per period, including periods with zero sales. Each series gets a constant forecast in units per original period. A negative value counts as an occurrence for timing and probability. Only positive values enter the smoothed size. Aggregation uses the signed totals.

- `.sf.croston` divides smoothed size by smoothed time between occurrences. The first gap includes the first occurrence. `.sf.croston_sba` scales the result by 0.95. `.sf.croston_opt` selects the smoothing rate for each component separately.
- `.sf.tsb` updates the occurrence probability every period. A run of zeros lowers the forecast even when the last observed size stays the same.
- `.sf.adida` aggregates at the rounded mean interval. `.sf.imapa` averages forecasts from every level up to that interval. Both align complete groups to the latest observation, smooth the totals, and divide by group size. Forecasts round ties to even. For in-sample IMAPA values, ties round up.

```q
t:([] id:7#`item; ds:2020.01.01+til 7; y:0 4 0 0 8 0 0f);
ms:(.sf.croston[()!()]; .sf.croston_opt[()!()]; .sf.croston_sba[()!()];
    .sf.adida[()!()]; .sf.imapa[()!()]; .sf.tsb[`alpha_d`alpha_p!0.2 0.3]);
.fc.forecast[ms;t;2;()!()]
```

Use `.fc.fitted_values` after `.fc.fit` for one-step predictions. The first value is `0n`. Optimised models repeat the search on each available history, which can make long series expensive. For prediction intervals, supply `.fc.conformal` through `prediction_intervals` on the model or `intervals` on the driver.

## Volatility of returns (`qforecast.sf`)

Start with one return per period. Load qstats before `qforecast.sf`. Both models fit a Gaussian likelihood with bounded L-BFGS. Coefficients start at 0.1 and have a lower bound of `1e-8`. The lag weights must sum to less than one. The intercept is separate.

`.sf.arch` uses the most recent `p` squared returns. `.sf.garch` also uses the most recent `q` conditional variances. For each forecast step, the model multiplies a standard normal draw by the conditional standard deviation. That simulated return enters the next variance calculation, so different draws can change later variances.

```q
t:([] id:8#`asset;ds:2020.01.01+til 8;y:1 -2 0.5 1 -1 0.2 -0.4 1.2);
d:`fitted`forecast!(7#0f;1 -1f);
m:.sf.garch[(enlist `draws)!enlist d];
a:.sf.arch[(enlist `draws)!enlist d];
.fc.forecast[(m;a);t;2;()!()]
```

The example fixes the fitted shocks at zero and applies a positive shock followed by a negative one. For fresh paths, omit `draws`. Fixed draws must match each fit window and forecast horizon, so omit them for varying history lengths.

The `mean` field holds one simulated path. To inspect its volatility, take the square root of `sigma2` from the [prediction callback](api-reference.md#volatility-models). Following statsforecast 2.1.1, analytic forecast intervals multiply the normal quantile by the variance itself. Fitted intervals use the residual standard error.

## Hierarchical Aggregation and Summing Structure (`qforecast.hts`)

Load `qforecast.hts` via `\l hts/q/load.q` (after `q/load.q`) on kdb+ 4.1 or ``hts:use`qforecast.hts`` on PeachQ/KDB-X (which automatically loads `qforecast` core).

- **Aggregation (`.hts.aggregate[t;spec;opts]`)**: pass a bottom-level table `t` (symbol, string, or integer hierarchy key columns, temporal/integer `ds`, numeric `y`, and optional numeric exogenous columns) and a `spec` list of levels ending with the bottom level containing all hierarchy columns. Levels are stably sorted by column count ascending, series ids are joined with `"/"` and sorted lexicographically within each level, duplicate `(bottom_key, ds)` rows are summed, and absent bottom series on a date do not create synthetic zero rows. Pass `exog_vars` in `opts` to aggregate exogenous columns with `sum`, `mean`, `min`, `max`, `median`, `first`, `last`, `count`, `std`, `var`, or `prod`.
- **Compact summing structure (`S`)**: instead of storing an `n_series x n_bottom` dense matrix everywhere, `S` is a dictionary `` `ids`bottom`idx `` where `idx[i]` lists the 0-based positions of series `i`'s bottom-level members. Use `.hts.smatrix[S]` to materialise the dense float 0/1 matrix when algebraic methods require it, and `.hts.from_dense[M;ids]` to import an existing dense 0/1 matrix whose bottom block is the identity matrix.
- **Strictness check (`.hts.is_strictly_hierarchical[S;tags]`)**: returns `1b` for strict trees and multi-root forests where each non-root node has a single parent, and `0b` for grouped structures with crossing attributes.

```q
\l q/load.q
\l hts/q/load.q
t:([] Country:`US`US`US`US; Region:`East`East`West`West; City:`BOS`NYC`LAX`SFO; ds:4#2021.01.01; y:10 20 30 40f; temp:15 18 22 19f);
r:.hts.aggregate[t; (`Country; `Country`Region; `Country`Region`City); (enlist `exog_vars)!enlist (enlist `temp)!enlist `mean];
r`Y                                           / aggregated series with y and temp_mean
.hts.is_strictly_hierarchical[r`S; r`tags]    / 1b
.hts.from_dense[.hts.smatrix r`S; (r`S)`ids]  / exact round-trip of S
```

### Single-Level Reconciliation and Driver (`.hts.reconcile`)

Once base forecasts are produced for every series in ``S`ids`` (for example from `.fc.forecast`), pass one or more reconciler specifications to `.hts.reconcile[yhat;S;tags;reconcilers;opts]`:

- **`.hts.bottom_up[]`**: aggregates bottom-level base forecasts through `S` without requiring historical observations (`fitted`); supports both strict hierarchies and grouped structures.
- **`.hts.top_down[opts]`**: disaggregates top-level forecasts down a strictly hierarchical tree using `method` in `` `forecast_proportions `` (level-by-level ratios of base forecasts, falling back to equal splits when `abs sum v <= 1e-8 * max abs v` across sibling forecasts `v`; no `fitted` needed), `` `average_proportions `` (mean of period-by-period `y_bottom / y_top`; needs `fitted`), or `` `proportion_averages `` (`avg(y_bottom) / avg(y_top)`; needs `fitted`). Historical proportion rules average each leaf over its non-null periods matching `hierarchicalforecast` 1.5.3 (`y_tilde = S y_tilde_bottom` always holds; exact root preservation requires complete historical coverage across leaves).
- **`.hts.middle_out[opts]`**: anchors base forecasts at `middle_level`, sums upward by Bottom-Up, and disaggregates each middle-level subtree downward by Top-Down (`top_down_method`). Requires a strictly hierarchical structure and `middle_level in key tags`.

Cross-sectional reconciliation requires every series in `yhat` to share the identical forecast timestamp grid and `tags` to partition ``S`ids``. It aligns output rows to (``S`ids`` order, `time_col` ascending), preserves base and interval (`_lo_`/`_hi_`) columns untouched, and appends `<model>_<reconciler>` float columns satisfying `y_tilde = S y_tilde_bottom`.

```q
yhat:([] id:(r`S)`ids; ds:7#2021.02.01; naive:120 40 90 15 25 35 45f);
recs:(.hts.bottom_up[];
  .hts.top_down[(enlist `method)!enlist `forecast_proportions];
  .hts.top_down[(enlist `method)!enlist `average_proportions];
  .hts.middle_out[`middle_level`top_down_method!(`$"Country/Region"; `proportion_averages)]);
.hts.reconcile[yhat; r`S; r`tags; recs; (enlist `fitted)!enlist r`Y]
```

### MinTrace and OptimalCombination

Load qstats before the hierarchy package. Both constructors work with strict trees and grouped series. They use forecasts from every level. With the preceding `yhat` and `r`, the two estimates of the total are about 122.86 and 123.33.

```q
mt:.hts.min_trace[(enlist `method)!enlist `ols];
oc:.hts.optimal_combination[(enlist `method)!enlist `wls_struct];
out:.hts.reconcile[yhat;r`S;r`tags;(mt;oc);()!()];
first out`naive_min_trace_ols
first out`naive_optimal_combination_wls_struct
```

Use `ols` to give all series equal weight or `wls_struct` to scale by the number of bottom members. OptimalCombination supports these two choices. MinTrace offers three more when you supply `fitted` with actuals and the matching in-sample prediction columns. The driver aligns dates and series ids before subtracting each prediction from the actual.

- `wls_var` sums squared non-null residuals and divides by the full date count, then adds `2e-8`.
- `mint_cov` uses sample covariance on each pair’s shared dates. Pairs with fewer than two observations contribute zero. A singular covariance is valid if the aggregate constraints still yield a solvable system.
- `mint_shrink` scales off-diagonal covariances toward zero. If the reduced system is ill-conditioned, increase `mint_shr_ridge` to raise the minimum diagonal variance.

At 5,000 series, one dense covariance matrix takes about 200 MB before temporary allocations. Use `wls_var` above that size to keep the weights in a vector.

### Temporal and cross-temporal reconciliation

For monthly data, `` `year`quarter`month!12 3 1 `` groups the first twelve observations into a year and each consecutive three into a quarter. A series starting in February has a first quarter ending in April. The last block keeps any remaining observations. For calendar quarters, start with a January, April, July or October observation and fill gaps before aggregating.

Global aggregation requires every series to cover the same dates. With different dates, the summing structure can assign observations to the wrong blocks and produce totals that disagree with the aggregated table. In that case, `.hts.aggregate_temporal` signals `invalid_arg: put all series on a common date grid or use local aggregation`. Use `local` to count periods independently for each series.

Use ``.hts.future_frame[t;`month;12]`` to build the next twelve dates for each series. Passing this two-column grid to `.hts.aggregate_temporal` gives the period labels, end dates, summing structure and tags for joining forecasts made independently at each frequency.

To reconcile across stores and time, first reconcile the monthly forecasts with the store hierarchy. Pass the resulting model column in `target_cols` to build the temporal hierarchy. Supply its `S` and `tags` to `.hts.reconcile` with `temporal` set to `1b`. Bottom-Up sums the reconciled monthly values, so store totals remain coherent at each frequency.

```q
monthly:([] id:3#`A;ds:2024.01.01 2024.02.01 2024.03.01;y:2 3 5f);
pred:.fc.forecast[enlist .fc.naive[()!()];monthly;3;(enlist `freq)!enlist `month];
blocks:.hts.aggregate_temporal[pred;`quarter`month!3 1;(enlist `target_cols)!enlist `naive];
tr:.hts.reconcile[blocks`Y;blocks`S;blocks`tags;.hts.bottom_up[];(enlist `temporal)!enlist 1b];
tr`naive_bottom_up                      / 15 5 5 5f
```

Use `.hts.cross_temporal_tags` to label rows for reporting. It pairs the original hierarchy tags with the temporal tags. For example, the first quarter for store A has identifier `A//quarter-1`.

## Simulation, Scale, and On-Disk Panels

### Path Simulation (`.fc.simulate`)

`.fc.simulate[models;t;h;opts]` generates `n_paths` simulated future trajectories per series for models that implement `sample` (`.fc.naive`, `.fc.seasonal_naive`, and any custom model with a `sample` hook). Output rows follow `(id, sample_id, ds)` order with `sample_id` in `0..n_paths-1`:

- Pass `seed` for reproducible Box-Muller normal (``error_distribution:`normal``, default) or empirical residual bootstrap (``error_distribution:`bootstrap``) draws. Seeded reproducibility is scoped to a given q engine and version (kdb+ and PeachQ use different underlying PRNGs); within an engine, the driver derives per-series seeds on the main thread so `threads:1b` matches `threads:0b` identically.
- Pass `draws` for cross-engine deterministic replay of externally generated innovations (matrix for one series, id-keyed dictionary or list for one model, or alias-keyed dictionary for multiple models). Any shape mismatch signals `invalid_arg`.

```q
t:([] id:6#`s0; ds:2020.01.01+til 6; y:10 12 11 14 13 16f);
.fc.simulate[.fc.naive[()!()]; t; 2; `n_paths`draws!(2; (1 2f; -1 -2f))]
.fc.simulate[(.fc.naive[()!()]; .fc.seasonal_naive[(enlist `season_length)!enlist 3]); t; 4; `n_paths`seed!(100; 42)]
```

### Chunked `peach` Execution

`.fc.fit`, `.fc.predict`, `.fc.forecast`, `.fc.cross_validation`, and `.fc.simulate` accept `threads:1b` together with `chunk:<positive long>` to group per-series work into `chunk cut` batches before dispatching across `peach` workers (`q -s N`). Chunking reduces per-task dispatch overhead on large panels while producing results identical to sequential execution.

### Splayed and Partitioned Tables

`.fc.panel[t;opts]` (and every driver call that builds a panel) accepts:

- In-memory unkeyed tables
- Mapped splayed tables (for example loaded with `get` on a splayed directory) or `hsym` splayed paths (with or without trailing slash)
- Mapped partitioned tables (table value or symbol name after `\l hdb`)

Pass `id_range:(`lo;`hi)` or `ids:`s1`s2` in `opts` to push `id within` / `id in` predicates into the qSQL select before materializing the panel. Enumerated `id` columns are un-enumerated automatically to `11h`, and virtual partition columns (`date`, `month`, `year`, `int`) are dropped automatically unless selected as `time_col`, `id_col`, or `target_col`.

### Benchmarks and Path Selection

Run `benchmarks/run.q` (kdb+ 4.1 or PeachQ) and `benchmarks/run.py` (Python `statsforecast`) to measure wall-clock seconds across `N = 1,000; 10,000; 100,000` series of 144 points:

- `panel_fit` / `panel_predict` avoids allocating `N` per-series dictionaries and scales cleanly to `N = 100,000` series.
- Per-series fitted dictionaries hit a higher memory footprint around `N = 100,000` (use `panel_fit` or chunk over `id_range` slices on disk when memory is constrained).
- For `ema`-based recursions, per-series unpadded `ema` under chunked `peach` is faster than transposing into `.fc._ema_panel` (around 3–10x faster at `N = 1,000..10,000`), so `ema`-based models default to per-series unpadded `ema`.

## Lags and Lag Transforms (`qforecast.mlf`)

Load `qforecast.mlf` via `\l mlf/q/load.q` (after `q/load.q`) on kdb+ 4.1 or ``mlf:use`qforecast.mlf`` on PeachQ/KDB-X (which automatically loads `qforecast` core).

`qforecast.mlf` provides plain lags (`.mlf.lag`) and all 19 `mlforecast` lag transforms in both batch form (`.mlf._apply_lag_tfm[spec;lag;ctx]`, returning `` `values`state`name ``) and incremental single-step update form (`.mlf._update_lag_tfm[spec;state;ynew;fctx]`, evaluating the next step's feature from the stored state and advancing state with `ynew` and `fctx`):

- **Rolling windows**: `.mlf.rolling_mean`, `.mlf.rolling_std`, `.mlf.rolling_min`, `.mlf.rolling_max`, `.mlf.rolling_quantile` (accepting optional `min_samples` in `opts`, default `window_size`; standard deviation uses sample `ddof=1`).
- **Seasonal rolling windows**: `.mlf.seasonal_rolling_mean`, `.mlf.seasonal_rolling_std`, `.mlf.seasonal_rolling_min`, `.mlf.seasonal_rolling_max`, `.mlf.seasonal_rolling_quantile` over values spaced `season_length` steps apart.
- **Expanding and EWM**: `.mlf.expanding_mean`, `.mlf.expanding_std`, `.mlf.expanding_min`, `.mlf.expanding_max`, `.mlf.expanding_quantile`, and `.mlf.ewm`.
- **Compositions**: `.mlf.offset[spec;n]` shifts the effective lag to `lag + n`, and `.mlf.combine[spec1;spec2;op]` combines two transforms elementwise with `` `add ``/`+`, `` `sub ``/`-`, `` `mul ``/`*`, `` `truediv ``/`%`, or a custom binary function.
- **Partitioned lookup**: `.mlf.lookup_lag[partition_by]` looks up the target observed `lag` occurrences earlier within each bucket defined by one or more dynamic `partition_by` columns using exact typed keys (null keys yield `0n`). Pass partition columns in `ctx` (under `X` or as top-level keys) during batch evaluation and in `fctx` during updates; unseen buckets yield `0n`, and missing partition columns signal `invalid_arg`.

```q
\l q/load.q
\l mlf/q/load.q
ctx:`y`X!(10 20 30 40 50f; (enlist `p)!enlist `A`B`A`B`A);
sp:.mlf.rolling_mean[3; ()!()];
b:.mlf._apply_lag_tfm[sp; 1; ctx];
b`values                                            / 0n 0n 0n 20 30f
u:.mlf._update_lag_tfm[sp; b`state; 60f; ()!()];
u`value                                             / 40f

lu:.mlf.lookup_lag `p;
bl:.mlf._apply_lag_tfm[lu; 1; ctx];
(.mlf._update_lag_tfm[lu; bl`state; 60f; (enlist `X)!enlist (enlist `p)!enlist `A])`value  / 50f
(.mlf._update_lag_tfm[lu; bl`state; 60f; (enlist `X)!enlist (enlist `p)!enlist `Z])`value  / 0n
```

### Preprocessing Tables and Fixed Target Transforms

`.mlf.forecaster[models;opts]` packages `freq`, `lags`, `lag_transforms`, `date_features`, `target_transforms`, and optional `static_features` into a specification dictionary, and `.mlf.preprocess[fc;t;opts]` builds the supervised training table in one pass:

- **Fixed target transforms**: `.mlf.differences[lags]`, `.mlf.local_standard[]`, `.mlf.local_minmax[]`, `.mlf.local_robust[scale]`, and `.mlf.global_transform[fit;transform;inverse]` are thin constructors over core `.fc` steps (`.fc.diff`, `.fc.standard`, `.fc.minmax`, `.fc.robust`, `.fc.global`). Multiple transforms are applied left to right before lag computation and inverted right to left via `.fc.tfm_inverse` (and updated without refitting global parameters via `.fc.tfm_update`).
- **Static vs. dynamic exogenous columns**: when `static_features` is omitted on both `fc` and `opts`, every extra column other than `LookupLag` partition columns is checked for constancy over time per series; pass `` static_features:0#` `` when all exogenous columns are dynamic, or name the static columns explicitly.
- **Row filtering and state**: `dropna:1b` (default) drops rows with null lag/lag-transform features; rows whose transformed target is null (for example the leading rows of `Differences`) are always dropped. Pass `return_state:1b` to retrieve the fitted `target_tf`, `features` column order, per-series `static_features`, `lag_states`, `dropped_ids`, and `keep_last_n`-trimmed `history`.

```q
t:([] id:5#`a; ds:2020.01.01+til 5; y:10 12 15 19 24f; st:5#100f);
fc:.mlf.forecaster[();
  `freq`lags`lag_transforms`date_features`target_transforms!(
    1D00:00:00; enlist 1; (enlist 1)!enlist enlist .mlf.rolling_mean[2; ()!()];
    `dayofweek`daysinmonth; enlist .mlf.differences 1)];
pp:.mlf.preprocess[fc; t; `static_features`dropna!(enlist `st; 1b)];
st:.mlf.preprocess[fc; t; `static_features`dropna`keep_last_n`return_state!(enlist `st; 0b; 3; 1b)];
.fc.tfm_inverse[st`target_tf; ([] id:2#`a; ds:2020.01.06 2020.01.07; y:5 5f); ()!()]
```

## Forecast Metrics and Evaluation

### Direct Loss Functions (`.fcm.*`)

Every function in `.fcm` accepts either numeric vectors (returning a float scalar) or time-major `T x N` panel matrices (returning a float `N`-vector with one score per series, ignoring `0n` front-padding):

- **Scale-dependent point errors**: `.fcm.mae`, `.fcm.mse`, `.fcm.rmse`, `.fcm.bias` (`yhat - y`), `.fcm.cfe` (`sum yhat - y`), `.fcm.pis` (`sum abs yhat - y`), `.fcm.linex` (asymmetric exponential loss), `.fcm.tweedie_deviance` (`p >= 0`).
- **Percentage and volume-weighted errors**: `.fcm.mape` (drops zero actuals, matching `utilsforecast`), `.fcm.smape` (bounded in `[0, 1]`, `0/0 -> 0f`), `.fcm.nd` and its alias `.fcm.wape`.
- **Scaled and relative errors**: `.fcm.spis` (scaled by `avg ytrain`), `.fcm.mase`, `.fcm.msse`, `.fcm.rmsse` (scaled by lag-`m` seasonal naive error on `ytrain`), and `.fcm.rmae` (scaled by a baseline forecast's MAE).
- **Quantile, probabilistic, and interval scores**: `.fcm.quantile_loss`, `.fcm.scaled_quantile_loss`, `.fcm.mqloss`, `.fcm.scaled_mqloss`, `.fcm.scaled_crps` (scaled by `(sum abs y) + eps`, where `eps = 2.220446049250313e-16`), `.fcm.coverage`, `.fcm.calibration`, and `.fcm.winkler` (matching `utilsforecast.losses.winkler_score`, including on crossing intervals `lo > hi`).

### Evaluation Driver (`.fc.evaluate`)

`.fc.evaluate[t;metrics;opts]` evaluates multiple models and metrics in one pass over a forecast or cross-validation table:

- When `models` is omitted, every column except `id_col`, `time_col`, `target_col`, `cutoff_col`, and `*_lo_*` / `*_hi_*` interval columns is evaluated.
- When `cutoff_col` (default `` `cutoff ``) is present, scores are computed per `(cutoff, id)` and `train` is automatically filtered to `time_col <= cutoff_col` for every scaled metric.
- Pass `agg` (`` `mean ``, `` `median ``, `` `sum ``, `` `min ``, `` `max ``, `` `weighted_mean `` with `weights`, or a custom callable) to aggregate across series.
- Pass metric specification dictionaries (for example `` `name`seasonality!(`mase; 12) ``, `` `name`baseline!(`rmae; `naive) ``, or `` `name`fn!(`max_ae; {[y;yh] max abs y-yh}) ``) to supply per-metric parameters, aliases, or custom losses.

```q
t:([] id:`a`a`b`b; ds:1 2 1 2; y:10 12 20 24f; m1:9 13 19 25f; m2:11 11 21 23f;
  m1_lo_80:7 10 16 21f; m1_hi_80:11 16 22 29f; m2_lo_80:8 8 18 20f; m2_hi_80:14 14 24 26f);
tr:([] id:`a`a`a`b`b`b; ds:-2 -1 0 -2 -1 0; y:6 8 9 15 18 19f);
.fc.evaluate[t; (`mae; `name`seasonality!(`mase; 1); `coverage; `winkler); `train`level`agg!(tr; 80; `mean)]
```

## Prophet (preview)

`.prophet` supports model specification, trend evaluation, seasonality, holiday and regressor features, the log posterior with its analytic gradient, MAP fitting, and deterministic prediction. Forecasts have no interval columns yet.

`qforecast.prophet` (`prophet/q/load.q` or ``use`qforecast.prophet``) mirrors `prophet` 1.6.0's data preparation, changepoint placement, and growth curves:

- **Model configuration**: `.prophet.model[opts]` validates all growth, scaling, changepoint, seasonality, and holiday options up front (`mcmc_samples` must be `0`; `holidays_mode` inherits `seasonality_mode` when omitted).
- **Scaling modes**: `.prophet._setup` drops rows with null `y` before scaling (requiring at least 2 non-null rows). `absmax` scales by `max abs y` with `floor = 0f` (or `max abs (y - floor)` for logistic growth with a `floor` column); `minmax` scales by `max y - min y` with `floor = min y` (or `max cap - min floor` for logistic growth with `floor`). Zero scale defaults to `1f`. Because `floor` is a q keyword, build logistic tables with `` flip `ds`y`cap`floor!(...) ``.
- **Changepoints**: `changepoint_range` accepts either a fraction in `[0, 1]` or a 2-element `(start; end)` date/timestamp pair. Explicit `changepoints` are sorted chronologically; automatic `n_changepoints` is capped at `hist_size - 1`, positions use banker's rounding on evenly spaced indices matching NumPy, and zero-changepoint models place a dummy `0f` in `changepoints_t`.
- **Trend curves**: `.prophet.piecewise_linear`, `.prophet.piecewise_logistic`, and `.prophet.flat_trend` evaluate trends on scaled time `t` using `bin` and `sums` (plus a `scan` over changepoints for logistic continuity offsets). `.prophet.predict_trend[fm; future]` evaluates on raw or pre-scaled future tables (preserving `future`'s original row order) and rescales to the original target scale.
- **Seasonality, holiday, and regressor features**: `.prophet.fourier_series[t; period; order]` computes epoch-anchored Fourier design matrices (`1970-01-01` phase origin). `.prophet.add_seasonality` registers custom, conditional, or overridden built-in seasonalities, and `.prophet.add_regressor` registers external regressors (``standardize: `auto`` standardizes non-binary, non-constant regressors with sample standard deviation during `.prophet._setup`). `.prophet._auto_seasonalities` applies Prophet's automatic span and Nyquist-limit rules (730-day threshold for yearly, 14-day/7-day rules for weekly, 2-day/1-day rules for daily), and `.prophet._features` assembles the full feature matrix `X`, column names `cols`, prior-scale vector `prior_scales`, binary component indicator table `component_cols`, and additive/multiplicative `modes` (including holiday window indicators and the `zeros` fallback when no features are active).
- **Fitting and prediction**: `.prophet.fit[m; t; opts]` maximises the log posterior with qstats' Newton optimiser under 100 non-null rows and its L-BFGS otherwise (`algorithm` overrides) and returns the model with `params`, `lp` and `opt`; `.prophet.make_future[fm; n; opts]` builds the dates to forecast; `.prophet.predict[fm; df; opts]` returns `ds`, `trend`, the components and `yhat`, and `.prophet.predict_components[fm; df]` only the components. The fit is compared with Prophet's on the reference fixture series by `test/tieout/test_prophet_fit.q`, which states the tolerances and the cases that exceed them; `opt.reason` reports `converged`, `maximum iterations reached at smoothing stage K of 5` when `iter` ends the fit early, or `solver failed: ...`; with fixed parameters the forecasts match Prophet's to `1e-9`.
- **Stan log posterior and analytic gradient**: `.prophet._data[m; t]` drops null `y` rows (requiring at least 2 observations), runs setup, seasonalities, features, and changepoints, and builds the Stan data dictionary with cached `A`, `X_sa`, and `X_sm` matrices. `.prophet._init_par[m; data]` computes Prophet's initial parameter dictionary (`k`, `m`, zero `delta`, `sigma_obs = 1`, zero `beta`). `.prophet.logpost[data; par]` evaluates the exact `prophet.stan` MAP objective (`jacobian=False`, data-only constants dropped), and `.prophet.logpost_grad[data; par]` returns the natural-scale analytic gradient (multiply `g`sigma_obs` by `par`sigma_obs` to compare against Stan's unconstrained `log(sigma_obs)` gradient).

```q
\l q/load.q
\l prophet/q/load.q
hol:([] holiday:enlist `promo; ds:enlist 2020.01.10; lower_window:enlist -1; upper_window:enlist 1; prior_scale:enlist 5f);
m:.prophet.model[`holidays`weekly_seasonality!(hol; 0b)];
m:.prophet.add_seasonality[m; `monthly; 30.5; 2; `prior_scale`mode`condition_name!(6f; `multiplicative; `active)];
m:.prophet.add_regressor[m; `x1; `prior_scale`standardize`mode!(4f; `auto; `additive)];
t:([] ds:2020.01.01+til 20; y:10f+til 20; x1:100f+2f*til 20; active:20#10b);
sr:.prophet._setup[m; t; 1b];
fm:.prophet._changepoints[.prophet._auto_seasonalities[sr`model]];
feat:.prophet._features[fm; sr`df];
feat`cols
```

### Reuse a Prophet fit

`.prophet.regressor_coefficients` reports effects on the original input scale.
Use `.prophet.warm_start_params` for a second fit with matching changepoints
and features. To transfer a model between q and Python, pair `.prophet.to_json`
with Python's `model_from_json`, or pass Python's `model_to_json` output to
`.prophet.from_json`. The resulting model scores new rows without refitting.
Set `uncertainty_samples` to zero for deterministic comparisons.

### Forecast a panel

Give `.prophet.spec` the same options as `.prophet.model`. Each series gets its
own growth curve, scaling and coefficients. The driver aligns future inputs
by `id` and `ds`. Use the `model` option for a configured model with regressors.
Supply the same regressor and condition columns on both sides of the forecast
cutoff. Logistic growth also needs `cap` and any `floor` used during fitting.

```q
spec:.prophet.spec (enlist `model)!enlist m;
panel:update id:`a from t;
future:([] id:2#`a;ds:2020.01.21 2020.01.22;x1:140 142f;active:10b);
.fc.forecast[spec;panel;2;(enlist `X)!enlist future]
.fc.cross_validation[spec;panel;`h`n_windows`step_size!(2;2;2)]
```
