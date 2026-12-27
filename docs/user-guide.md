# User Guide: Data Contract and Panel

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

Business-day and custom offset strings are rejected with `invalid_arg`. Use `.fc.freq_infer[ds]` to infer the frequency from any timestamp vector with at least two distinct values, and `.fc.step[ds;freq;k]` to advance timestamps by `k` steps.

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
- Whole-panel `panel_fit[P;opts]` receives the time-major panel `P` and returns a single panel state dictionary (`ids`, training lengths, model parameters, and optional `T x N` `fitted` matrix). `panel_predict[state;h;fctx;level]` returns `h x N` float matrices under `` `mean`lo`hi `` independent of training lengths.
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

Pass ``fallback: .fc.naive[()!()]`` to replace only failing series with a fallback model while preserving the primary model's alias, and ``threads: 1b`` to evaluate per-series work with `peach`. For `.fc.seasonal_naive`, series with `n <= season_length` have zero residual degrees of freedom (`sigma = 0f`): forecast intervals with `fitted:0b` collapse to the point forecast, whereas `fitted:1b` with `level` signals `nyi: fitted intervals (seasonal_naive, n <= season_length)` unless `fallback` is set.

## Temporal Cross-Validation and Backtesting

`.fc.cv_splits[P;opts]` generates cutoffs and series-local `[train_start; train_end)` and `[test_start; test_end)` bounds without mutating or copying series data. Two anchoring modes are supported:

- **End-anchored** (default, matching `statsforecast` and `utilsforecast`): specify `h`, `step_size` (default `1`), and either `n_windows` (default `1`) or `test_size` (with `(test_size - h) mod step_size = 0`). Every series must have length strictly greater than `test_size`.
- **Start-anchored** (matching `pmdarima` and `sktime`): specify `h`, `initial`, and `step_size` (mutually exclusive with `n_windows` and `test_size`). Training ends at `initial, initial + step_size, ...` while at least `h` observations remain; ragged series naturally yield as many windows as fit.

In either mode, omitting `input_size` (or setting `0N`) yields expanding windows starting at index `0`, while setting a positive `input_size` yields sliding windows starting at `0 | train_end - input_size`.

`.fc.cross_validation[models;t;opts]` evaluates models across all generated windows:

- `refit:1b` (default) refits every window independently (enabling `panel_fit`/`panel_predict` and `peach` parallelism across windows).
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

`.fc.conformal[opts]` configures distribution-free prediction intervals for any model spec, including models with ``intervals:`none`` and models that otherwise compute analytic intervals (which conformal intervals replace when `intervals` is supplied).

- **Calibration at fit time**: pass `intervals` to `.fc.fit` (or `.fc.forecast`). For each series of length `n`, the driver evaluates `eff_nw = min(n_windows, (n - 1) div h)` rolling `h`-step windows ending at the last observation and stores the `eff_nw x h` matrix of absolute forecast errors under `cs` inside the fitted state. `.fc.predict` reads only the stored `cs` and never needs the training history; passing `intervals` directly to `.fc.predict` signals `invalid_arg`.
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

## Baselines and Analytic Intervals (`qforecast.sf`)

Load `qforecast.sf` via `\l sf/q/load.q` (after `q/load.q`) on kdb+ 4.1 or ``sf:use`qforecast.sf`` on PeachQ/KDB-X (which automatically loads `qforecast` core). All nine baseline constructors register under `.sf` and provide both per-series (`fit`/`predict`) and whole-panel (`panel_fit`/`panel_predict`) execution:

- **Analytic normal intervals + fitted values**: `.sf.naive`, `.sf.seasonal_naive`, `.sf.rwd`, `.sf.historic_average`, `.sf.constant`, `.sf.zero`, and `.sf.nan`.
  - `.sf.rwd` extrapolates the historical drift `(y[n - 1] - y[0]) / (n - 1)` with forecast standard error `sigma * sqrt(step * (1 + step / (n - 1)))` and fitted standard error `sigma`.
  - `.sf.historic_average` forecasts the series mean with constant forecast and fitted standard error `sigma * sqrt(1 + 1 / n)`.
  - `.sf.constant`, `.sf.zero`, and `.sf.nan` output constant forecasts, fitted values, and zero-width interval bounds, and implement `forward` for non-refitting cross-validation (`refit:0b` or integer `k`).
- **Conformal-only intervals, no fitted values**: `.sf.window_average` and `.sf.seasonal_window_average`.
  - Both return `0n` forecasts when a series is shorter than the required window (`window_size` or `season_length * window_size`).
  - Neither provides in-sample fitted values; calling `.fc.fitted_values` or `.fc.forecast[..., fitted:1b]` signals `nyi: fitted (<alias>)`.
  - Pass a `.fc.conformal` specification via `opts`intervals` to compute prediction intervals for these models.

```q
\l sf/q/load.q
t:([] id:24#`s0; ds:2020.01.01+til 24; y:10f+(0.5*til 24)+2f*sin 0.5*til 24);
ms:(.sf.rwd[()!()]; .sf.historic_average[()!()]);
res:.fc.forecast[ms; t; 3; `level`fitted!(80 95; 1b)];
ci:.fc.conformal[`n_windows`h`method!(2; 3; `conformal_distribution)];
.fc.forecast[enlist .sf.window_average[(enlist `window_size)!enlist 6]; t; 3; `level`intervals!(80 95; ci)]
```
