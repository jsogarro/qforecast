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
