# API Reference

All functions below live in the `.fc` namespace loaded by `q/load.q` or `use`qforecast``.
Every trailing `opts` parameter accepts `()!()` and signals `invalid_arg` on unknown keys.

## Validation and Dependencies

### `.fc.validate[cond;msg]`

Asserts `cond` is `1b`; signals `invalid_arg: <msg>` otherwise.

- **Arguments**: `cond` (boolean), `msg` (string)
- **Returns**: `1b`
- **Errors**: `invalid_arg: <msg>` when `cond` is not `1b`.

```q
.fc.validate[1b; "positive length required"]
/ -> 1b
```

### `.fc.require[dep;names]`

Verifies that every qualified symbol in `names` is defined in the current q session.

- **Arguments**: `dep` (symbol atom), `names` (symbol atom, symbol list, or `()`)
- **Returns**: `1b`
- **Errors**: `invalid_arg` on bad argument types; descriptive signal listing missing names and the pinned ref from `qpkg.json` when any symbol is absent.

```q
.fc.require[`qforecast; `.fc.panel`.fc.step]
/ -> 1b
```

### `.fc.has[names]`

Checks whether every qualified symbol in `names` is defined in the current session without signaling.

- **Arguments**: `names` (symbol atom, symbol list, or `()`)
- **Returns**: `1b` if every symbol is defined (or `names` is empty), `0b` otherwise.
- **Errors**: `invalid_arg` if `names` is not a symbol atom, symbol list, or `()`.

```q
.fc.has `.fc.validate`.fc.panel
/ -> 1b
```

### `.fc.need[names;why]`

Option-level runtime capability check that verifies every qualified symbol in `names` is defined and signals a package load hint if any are absent.

- **Arguments**: `names` (symbol atom, symbol list, or `()`), `why` (string describing the caller or feature)
- **Returns**: `1b` when all symbols are defined.
- **Errors**: `invalid_arg` on bad argument types; `<why> needs: <missing> (load <package>)` when any symbol is absent.

```q
.fc.need[`.fc.panel; "example check"]
/ -> 1b
```

### `.fc.register[pkg;name;needs;ctor]`

Registers a model constructor at `.<pkg>.<name>` when `.fc.has[needs]` is `1b`, or binds a stub that signals the missing dependencies when called.

- **Arguments**:
  - `pkg`: namespace symbol atom (for example `` `fc `` or `` `sf ``)
  - `name`: constructor symbol atom
  - `needs`: required qualified symbol atom, symbol list, or `()`
  - `ctor`: callable constructor function
- **Returns**: `1b` if `ctor` was bound directly, `0b` if a dependency stub was bound.
- **Errors**: `invalid_arg` on invalid argument types. Calling a stub signals `qforecast.<pkg>.<name> needs: <missing> (load <package>)`.

```q
.fc.register[`ex; `demo_ctor; `.fc.validate; {[o] o}]
/ -> 1b
```

## Frequency and Time Stepping

### `.fc.step[ds;freq;k]`

Advances timestamp(s) `ds` by `k` steps of `freq`.

- **Arguments**:
  - `ds`: temporal (`timestamp`, `month`, `date`, `timespan`, `minute`, `second`, `time`) or integer (`int`, `long`) atom or vector
  - `freq`: positive `timespan`, positive `long`, or one of `` `month`quarter`year ``
  - `k`: integer (`int`, `long`) atom or vector (positive, zero, or negative); when both `ds` and `k` are vectors they must have equal length
- **Returns**: atom or vector advanced by `k` steps, preserving `ds`'s type (except sub-daily timespans added to `date`, which promote to `timestamp`). Month-end dates map to the target month's last day (`2020.01.31 + 1 month -> 2020.02.29`); mid-month days clamp to the target month's end.
- **Errors**: `invalid_arg` on unsupported `freq` (including business-day or custom offsets), non-positive `freq`, incompatible `ds`/`freq` types, null `k`, or mismatched vector lengths.

```q
.fc.step[2020.01.31; `month; 0 1 2]
/ -> 2020.01.31 2020.02.29 2020.03.31
```

### `.fc.freq_infer[ds]`

Infers the grid frequency from the smallest positive step between distinct values in `ds`.

- **Arguments**: `ds` (non-empty temporal or integer vector without nulls, at least 2 distinct values)
- **Returns**: positive `timespan`, positive `long`, or one of `` `month`quarter`year `` (returned when all values are `month` values or aligned month-start/month-end dates/timestamps with constant time-of-day).
- **Errors**: `invalid_arg` on non-temporal/non-integer vectors, nulls, fewer than 2 distinct values, or non-standard month deltas.

```q
.fc.freq_infer 2020.01.01 2020.01.02 2020.01.05
/ -> 1D00:00:00.000000000
```

## Grid, Gap Filling, and Future Timestamps

### `.fc.id_time_grid[t;freq;opts]`

Generates the expected `(id, ds)` grid for every series in `t`, sorted by `(id, ds)` ascending.

- **Arguments**:
  - `t`: non-empty unkeyed table containing `id_col` (symbol, no nulls) and `time_col` (temporal or integer, no nulls)
  - `freq`: valid frequency compatible with `t[time_col]`
  - `opts`: dictionary accepting `id_col` (default `` `id ``), `time_col` (default `` `ds ``), `start` (default `` `per_serie ``), `end` (default `` `global ``). `start` and `end` accept `` `per_serie ``, `` `global ``, or a scalar matching `t[time_col]`'s type.
- **Returns**: unkeyed table with columns `(id_col; time_col)`. Returns an empty table with the same schema when `start > end`.
- **Errors**: `invalid_arg` on invalid table, missing/invalid columns, unsupported or incompatible `freq`, sub-daily `freq` on a `date` column, invalid `start`/`end`, or unknown options.

```q
t:([] id:`a`a`b; ds:2020.01.01 2020.01.03 2020.01.02; y:1 3 10f);
.fc.id_time_grid[t; 1D00:00:00; ()!()]
/ -> ([] id:`a`a`a`b`b; ds:2020.01.01 2020.01.02 2020.01.03 2020.01.02 2020.01.03)
```

### `.fc.fill_gaps[t;freq;opts]`

Expands `t` onto `.fc.id_time_grid[t;freq;opts]` and fills missing observations with q nulls across all value and exogenous columns.

- **Arguments**: same as `.fc.id_time_grid`.
- **Returns**: unkeyed table with `id_col` and `time_col` first, followed by all remaining columns of `t` in their original order.
- **Errors**: same as `.fc.id_time_grid`, plus `invalid_arg` on duplicate `(id, ds)` pairs.

```q
t:([] id:`a`a`b; ds:2020.01.01 2020.01.03 2020.01.02; y:1 3 10f);
.fc.fill_gaps[t; 1D00:00:00; ()!()]
/ -> ([] id:`a`a`a`b`b; ds:2020.01.01 2020.01.02 2020.01.03 2020.01.02 2020.01.03; y:1 0n 3 10 0nf)
```

### `.fc.future_frame[t;h;opts]`

Generates the next `h` future timestamps after each series' last timestamp, sorted by `id_col` ascending.

- **Arguments**:
  - `t`: non-empty unkeyed table containing `id_col` and `time_col`
  - `h`: positive integer horizon (`h > 0`)
  - `opts`: dictionary accepting `id_col` (default `` `id ``), `time_col` (default `` `ds ``), `freq` (inferred via `.fc.freq_infer` when omitted)
- **Returns**: unkeyed table with `(count distinct ids) * h` rows and columns `(id_col; time_col)`.
- **Errors**: `invalid_arg` on invalid table, non-positive/non-integer `h`, uninferable/unsupported `freq`, or unknown options.

```q
t:([] id:`a`a`b; ds:2020.01.01 2020.01.03 2020.01.02; y:1 3 10f);
.fc.future_frame[t; 2; (enlist `freq)!enlist 1D00:00:00]
/ -> ([] id:`a`a`b`b; ds:2020.01.04 2020.01.05 2020.01.03 2020.01.04)
```

## Time-Major Panel Conversion

### `.fc.panel[t;opts]`

Converts a long-format table into a rectangular time-major panel dictionary.

- **Arguments**:
  - `t`: non-empty unkeyed table containing `id_col` (symbol), `time_col` (temporal or integer), `target_col` (numeric), and optional numeric exogenous columns
  - `opts`: dictionary accepting `id_col` (default `` `id ``), `time_col` (default `` `ds ``), `target_col` (default `` `y ``), `freq` (inferred via `.fc.freq_infer` when omitted)
- **Returns**: dictionary with keys `` `ids`ds`freq`Y`n`start`X ``:
  - `ids`: sorted unique symbol vector of length `N`
  - `ds`: regular common time grid of length `T` from global `min ds` to global `max ds`
  - `freq`: validated or inferred frequency
  - `Y`: list of `T` float `N`-vectors (time-major), `0n`-padded outside each series' observed timestamps
  - `n`: long `N`-vector of each series' grid span (`1 + last_row - first_row`)
  - `start`: long `N`-vector of each series' 0-based first row index in `ds`
  - `X`: dictionary mapping each exogenous column name to a `T x N` float matrix (`(0#`)!()` when none exist)
- **Errors**: `invalid_arg` on invalid table, missing/non-numeric target or exogenous column, duplicate `(id, ds)`, off-grid timestamps, uninferable/unsupported `freq`, or unknown options.

```q
t:([] id:`a`a`b; ds:2020.01.01 2020.01.02 2020.01.02; y:1 2 10f);
p:.fc.panel[t; ()!()];
p`Y
/ -> (1 0nf; 2 10f)
```

### `.fc.unpanel[P;M;names]`

Converts one or more `T x N` panel-shaped float matrices back into a long-format table over each series' `[start; start + n)` rows.

- **Arguments**:
  - `P`: panel dictionary returned by `.fc.panel`
  - `M`: single `T x N` float matrix (when `names` has 1 symbol) or list of `K` such matrices
  - `names`: symbol atom or unique symbol list of length `K` (must not contain `` `id `` or `` `ds ``)
- **Returns**: unkeyed table with columns `` `id`ds `` followed by `names`.
- **Errors**: `invalid_arg` on malformed `P`, shape mismatch in `M`, empty/duplicate/colliding `names`, or length mismatch between `M` and `names`.

```q
t:([] id:`a`a`b; ds:2020.01.01 2020.01.02 2020.01.02; y:1 2 10f);
p:.fc.panel[t; ()!()];
.fc.unpanel[p; enlist p`Y; enlist `y]
/ -> ([] id:`a`a`b; ds:2020.01.01 2020.01.02 2020.01.02; y:1 2 10f)
```

## Reference Name Interchange

### `.fc.to_ref_names[x]`

Converts qforecast column names (`id`, `<alias>_lo_<level>`, `<alias>_hi_<level>`) to reference conventions (`unique_id`, `<alias>-lo-<level>`, `<alias>-hi-<level>`).

- **Arguments**: `x` (unkeyed table, symbol atom, or symbol list)
- **Returns**: renamed table, symbol atom, or symbol list. Non-matching columns and underscores inside `<alias>` are preserved.
- **Errors**: `invalid_arg` on unsupported input type or column name collision (for example a table containing both `id` and `unique_id`).

```q
.fc.to_ref_names `id`ds`seasonal_naive_lo_90
/ -> (`unique_id;`ds;`$"seasonal_naive-lo-90")
```

### `.fc.from_ref_names[x]`

Inverse of `.fc.to_ref_names`: converts `unique_id`, `<alias>-lo-<level>`, and `<alias>-hi-<level>` to `id`, `<alias>_lo_<level>`, and `<alias>_hi_<level>`.

- **Arguments**: `x` (unkeyed table, symbol atom, or symbol list)
- **Returns**: renamed table, symbol atom, or symbol list.
- **Errors**: `invalid_arg` on unsupported input type or column name collision.

```q
.fc.from_ref_names (`unique_id;`ds;`$"AutoETS-hi-95")
/ -> `id`ds`AutoETS_hi_95
```

## Model Contract and Built-in Models

### `.fc.spec[name;fit;predict;opts]`

Builds a validated model specification dictionary consumed by `.fc.fit` and `.fc.forecast`.

- **Arguments**:
  - `name`: model name symbol atom
  - `fit`: callable `[ctx;opts]` returning a fitted dictionary (`ctx` has keys `` `y`ds`X`id ``)
  - `predict`: callable `[fitted;h;fctx;level]` returning `` `mean `` (and `` `lo`hi `` when `level` is non-empty; `fctx` has keys `` `ds`X ``)
  - `opts`: dictionary accepting optional keys:
    - `alias`: output column name symbol atom (defaults to `name`; must not be `` `id ``, `` `ds ``, `` `y ``, or `` `cutoff ``)
    - `opts`: model-specific options dictionary (default `()!()`)
    - `panel_fit`: callable `[P;opts]` returning a panel state dictionary (must be paired with `panel_predict`)
    - `panel_predict`: callable `[state;h;fctx;level]` returning `` `mean`lo`hi `` with `h x N` float matrices
    - `forward`: callable `[fitted;ctx;h;fctx;level]` forecasting from new history without refitting
    - `fitted`: callable `[fitted;level]` returning in-sample `` `fitted `` (and optional `` `lo`hi ``)
    - `sample`: callable for path simulation
    - `needs`: symbol atom or symbol list of required exogenous/context columns
    - `intervals`: one of `` `analytic ``, `` `conformal ``, or `` `none ``
- **Returns**: model specification dictionary with required keys `` `name`alias`fit`predict`opts `` plus supplied optional keys.
- **Errors**: `invalid_arg` on unknown option keys, non-callable hooks, unpaired `panel_fit`/`panel_predict`, invalid `intervals`, or reserved `alias`.

```q
m:.fc.spec[`last_val; {[c;o] enlist[`v]!enlist last c`y}; {[f;h;fc;l] enlist[`mean]!enlist h#f`v}; ()!()];
m`alias
/ -> `last_val
```

### `.fc.naive[opts]`

Constructs a Naive model specification (last observed value carried forward, analytic normal intervals with `sigma * sqrt(1..h)`).

- **Arguments**: `opts` dictionary accepting optional `alias` (default `` `naive ``).
- **Returns**: model spec with `fit`, `predict`, `panel_fit`, `panel_predict`, `forward`, `fitted`, and ``intervals:`analytic``.
- **Errors**: `invalid_arg` on unknown option keys or invalid `alias`. Analytic intervals require `.dist.qnorm` from `qstats`.

```q
(.fc.naive[()!()])`alias
/ -> `naive
```

### `.fc.seasonal_naive[opts]`

Constructs a SeasonalNaive model specification (repeats the last `season_length` observations with `0n` for unobserved phases when `n < season_length`, analytic normal intervals with `sigma * sqrt(1 + floor((step - 1) / season_length))`).

- **Arguments**: `opts` dictionary requiring `season_length` (positive integer) and accepting optional `alias` (default `` `seasonal_naive ``).
- **Returns**: model spec with `fit`, `predict`, `panel_fit`, `panel_predict`, `forward`, `fitted`, and ``intervals:`analytic``.
- **Errors**: `invalid_arg` on missing or non-positive `season_length` or unknown option keys. Requesting fitted intervals (`fitted:1b` with non-empty `level`) on a series with `n <= season_length` signals `nyi: fitted intervals (seasonal_naive, n <= season_length)` unless a `fallback` model is provided.

```q
(.fc.seasonal_naive[(enlist `season_length)!enlist 4])`alias
/ -> `seasonal_naive
```

## Many-Series Driver

### `.fc.fit[models;t;opts]`

Fits one or more models across every series in long-format table `t`. Uses `panel_fit` when present, falling back to per-series `fit` otherwise (or per-series with `fallback` if a panel fit signals).

- **Arguments**:
  - `models`: single model spec dictionary or non-empty list of model spec dictionaries (aliases must be unique)
  - `t`: long-format table matching the `.fc.panel` contract
  - `opts`: dictionary accepting `id_col`, `time_col`, `target_col`, `freq`, `fallback` (model spec used per series when primary fit signals), `threads` (boolean or positive integer enabling `peach` over series), `intervals` (conformal spec from `.fc.conformal`: validates at least `2h + 1` samples per series, warns below `n_windows * h + 1`, computes conformity scores at fit time, and stores them under `cs` in each fitted model/panel state)
- **Returns**: fitted set dictionary containing `` `models`ids`last_ds`freq`fitted `` and metadata required by `.fc.predict` and `.fc.fitted_values`.
- **Errors**: `invalid_arg` on invalid/duplicate model specs, unknown keys, missing required exogenous columns (`needs`), or bad options; propagates model fit errors when no `fallback` is given.

```q
t:([] id:`a`a`a`b`b`b; ds:(2020.01.01+til 3),2020.01.01+til 3; y:1 2 3 10 12 14f);
fs:.fc.fit[enlist .fc.naive[()!()]; t; ()!()];
fs`ids
/ -> `a`b
```

### `.fc.predict[fs;h;opts]`

Generates `h`-step-ahead forecasts from a fitted set `fs`.

- **Arguments**:
  - `fs`: fitted set dictionary returned by `.fc.fit`
  - `h`: positive integer forecast horizon
  - `opts`: dictionary accepting `level` (numeric scalar or list of confidence levels in `(0, 100)`), `X` (future exogenous table covering every `(id, ds)` in the forecast frame), `threads` (boolean or positive integer)
- **Returns**: unkeyed table with `id_col`, `time_col`, and for each model `<alias>` plus `<alias>_lo_<level>` and `<alias>_hi_<level>` columns when `level` is non-empty (conformal intervals emit `lo` in descending level order and `hi` in ascending level order; analytic intervals emit both ascending).
- **Errors**: `invalid_arg` on invalid `fs`, `h < 1`, unknown options (including `intervals`, which belongs to `.fc.fit`), invalid `level`, `h` mismatching the conformal spec's `h`, missing required `X` columns or rows, or requesting `level` on a model with neither analytic intervals nor stored calibration state `cs`.

```q
t:([] id:`a`a`a`b`b`b; ds:(2020.01.01+til 3),2020.01.01+til 3; y:1 2 3 10 12 14f);
fs:.fc.fit[enlist .fc.naive[()!()]; t; ()!()];
(.fc.predict[fs; 2; ()!()])`naive
/ -> 3 3 14 14f
```

### `.fc.forecast[models;t;h;opts]`

Fits and predicts in one call without retaining the fitted set.

- **Arguments**:
  - `models`: single model spec or non-empty list of model specs
  - `t`: long-format input table
  - `h`: positive integer forecast horizon
  - `opts`: dictionary accepting all `.fc.fit` and `.fc.predict` options plus `fitted` (boolean, default `0b`)
- **Returns**: forecast table when `fitted` is `0b` or omitted; dictionary `` `forecast`fitted `` holding both the forecast table and the in-sample fitted values table (with fitted intervals when `level` is non-empty) when `fitted:1b`.
- **Errors**: same as `.fc.fit` and `.fc.predict`, plus `invalid_arg` when `intervals` is provided without `level` or with `h` differing from the conformal spec's `h`, or when `fitted:1b` is requested for a model that does not supply fitted values.

```q
t:([] id:`a`a`a`b`b`b; ds:(2020.01.01+til 3),2020.01.01+til 3; y:1 2 3 10 12 14f);
(.fc.forecast[enlist .fc.naive[()!()]; t; 2; ()!()])`naive
/ -> 3 3 14 14f
```

### `.fc.fitted_values[x]`

Extracts in-sample fitted values as a long-format table with columns `(id_col; time_col; target_col)` followed by one column per model alias (and fitted interval columns when extracted from a `.fc.forecast[..., fitted:1b]` result with `level`).

- **Arguments**: `x` — either a fitted set returned by `.fc.fit` or a `` `forecast`fitted `` result dictionary returned by `.fc.forecast` with `fitted:1b`.
- **Returns**: unkeyed table of in-sample fitted values.
- **Errors**: `invalid_arg` if `x` is neither a fitted set nor a forecast result dictionary; `nyi: fitted (<alias>)` if a model in `fs` does not provide fitted values.

```q
t:([] id:`a`a`a; ds:2020.01.01+til 3; y:1 2 3f);
(.fc.fitted_values .fc.fit[enlist .fc.naive[()!()]; t; ()!()])`naive
/ -> 0n 1 2f
```

## Temporal Cross-Validation and Backtesting

### `.fc.cv_splits[P;opts]`

Generates per-series temporal cross-validation split indices and cutoff timestamps for panel `P`.

- **Arguments**:
  - `P`: panel dictionary returned by `.fc.panel`
  - `opts`: dictionary accepting:
    - `h` (required): positive integer forecast horizon
    - `step_size`: positive integer step between consecutive windows (default `1`)
    - `input_size`: positive integer maximum training window length (sliding window), or omitted/`0N` for expanding windows (clamped to `0` when `train_end < input_size`)
    - `n_windows`: positive integer number of end-anchored windows (default `1` when `test_size` and `initial` are omitted)
    - `test_size`: positive integer total test span (`>= h`, `(test_size - h) mod step_size = 0`); overrides `n_windows` and recomputes `n_windows = 1 + (test_size - h) div step_size`
    - `initial`: positive integer first training window length for start-anchored splits (windows advance by `step_size` while at least `h` observations remain); mutually exclusive with `n_windows` and `test_size`
- **Returns**: unkeyed table sorted by `(id, window)` ascending with columns:
  - `id` (symbol): series identifier
  - `window` (long): 0-based window index
  - `train_start` (long): 0-based series-local inclusive start of training slice
  - `train_end` (long): 0-based series-local exclusive end of training slice
  - `test_start` (long): 0-based series-local inclusive start of test slice (`= train_end`)
  - `test_end` (long): 0-based series-local exclusive end of test slice (`= train_end + h`)
  - `cutoff_idx` (long): 0-based series-local index of cutoff observation (`= train_end - 1`)
  - `cutoff`: timestamp of the cutoff observation (same type as `P`ds`)
- **Errors**: `invalid_arg` on malformed `P`, missing/invalid `h` or split options, unknown options, `initial` combined with `n_windows`/`test_size`, `(test_size - h)` not divisible by `step_size`, `test_size < h`, or any series too short (`n <= test_size` in end-anchored mode or `n < initial + h` in start-anchored mode; offending series ids are listed in the message).

```q
t:([] id:14#`s0; ds:2020.01.01+til 14; y:1f+til 14);
p:.fc.panel[t; ()!()];
sp:.fc.cv_splits[p; `h`initial`step_size!(2; 5; 3)];
(sp`train_end)-sp`train_start
/ -> 5 8 11
```

### `.fc.cross_validation[models;t;opts]`

Runs temporal cross-validation for one or more models over long-format table `t`.

- **Arguments**:
  - `models`: single model spec or non-empty list of model specs (aliases must be unique)
  - `t`: long-format input table matching the `.fc.panel` contract (including any exogenous columns required by `needs`)
  - `opts`: dictionary accepting all `.fc.panel` options (`id_col`, `time_col`, `target_col`, `freq`), all `.fc.cv_splits` options (`h`, `n_windows`, `step_size`, `test_size`, `input_size`, `initial`), plus:
    - `refit`: boolean or non-negative integer (default `1b`). `1b` refits on every window (using `panel_fit`/`panel_predict` when available and all series share equal window counts, or per-series `fit`/`predict`). `0b` or `0` fits once at window `0` and calls `forward` on every window. Positive integer `k` fits at zero-based windows `0, k, 2k, ...` and calls `forward` on every window carrying the most recent fitted state.
    - `level`: numeric scalar or list of confidence levels in `(0, 100)`
    - `fitted`: boolean (default `0b`); when `1b`, collects in-sample fitted values for every window
    - `fallback`: model spec used per series when primary fit signals (must implement `forward` when `refit` is not `1b`)
    - `threads`: boolean or positive integer enabling `peach` (over series, and across windows when `refit:1b`)
    - `intervals`: conformal interval spec from `.fc.conformal` (requires `level` and `h = intervals.h`; checks at least `2 * intervals.h + 1` observations in each series' shortest training window — `2h + 1 + test_size` in end-anchored mode — warns below `n_windows * h + 1 + test_size`, and calibrates each CV window on its own training slice)
- **Returns**:
  - When `fitted` is `0b` or omitted: unkeyed table sorted by `(id_col, cutoff, time_col)` ascending with columns ``(id_col; time_col; `cutoff; target_col)`` followed by `<alias>` (and `<alias>_lo_<level>`, `<alias>_hi_<level>` when `level` is non-empty) per model.
  - When `fitted:1b`: dictionary `` `cv`fitted `` holding the CV forecast table (`cv`) and the in-sample fitted table (`fitted`, ordered by `(window, id_col, time_col)` with columns ``(id_col; time_col; `cutoff; target_col)`` plus one column per model alias).
- **Errors**: `invalid_arg` on invalid models/options, missing exogenous columns, invalid splits or short series, `refit` not `1b` with a model or `fallback` lacking `forward`, `intervals` without `level`, `level` on a model without interval support, or `fitted:1b` on a model that does not supply fitted values.

```q
t:([] id:14#`s0; ds:2020.01.01+til 14; y:1f+til 14);
cv:.fc.cross_validation[enlist .fc.naive[()!()]; t; `h`n_windows`step_size!(2; 3; 2)];
cv`naive
/ -> 8 8 10 10 12 12f
```

### `.fc.cv_fitted_values[x]`

Extracts the in-sample cross-validation fitted table from a `.fc.cross_validation` result dictionary created with `fitted:1b`.

- **Arguments**: `x` — `` `cv`fitted `` dictionary returned by `.fc.cross_validation[..., fitted:1b]`.
- **Returns**: unkeyed table with columns ``(id_col; time_col; `cutoff; target_col)`` plus one column per model alias, ordered by `(window, id_col, time_col)`.
- **Errors**: `invalid_arg` if `x` is not a `` `cv`fitted `` dictionary whose `fitted` entry is a table.

```q
t:([] id:10#`s0; ds:2020.01.01+til 10; y:1f+til 10);
res:.fc.cross_validation[enlist .fc.naive[()!()]; t; `h`n_windows`step_size`fitted!(2; 2; 2; 1b)];
count .fc.cv_fitted_values res
/ -> 14
```

## Conformal Prediction Intervals

### `.fc.conformal[opts]`

Constructs a validated conformal prediction interval specification consumed via the `intervals` option of `.fc.fit`, `.fc.forecast`, and `.fc.cross_validation`.

- **Arguments**: `opts` dictionary accepting optional keys:
  - `n_windows`: integer `>= 2`, number of rolling calibration windows (default `2`)
  - `h`: positive integer calibration horizon (default `1`); must match the prediction/CV horizon `h` when intervals are requested
  - `method`: symbol atom, either `` `conformal_distribution `` (default; symmetric forecast-path quantiles at `(100 - level) / 200` and `1 - (100 - level) / 200`) or `` `conformal_error `` (error quantiles at `level / 100` added/subtracted around the point forecast)
- **Returns**: dictionary `` `n_windows`h`method `` with `long` values for `n_windows` and `h` and a symbol atom for `method`.
- **Errors**: `invalid_arg` on non-dictionary `opts`, unknown keys, `n_windows < 2`, `h < 1`, non-integer/null counts, or unsupported `method`. At fit/CV time, any series with fewer than `2h + 1` training observations (or `2h + 1 + test_size` in end-anchored CV) signals `invalid_arg`; series with fewer than `n_windows * h + 1` observations emit a warning and calibrate on `min(n_windows, (n - 1) div h)` windows.

```q
ci:.fc.conformal[`n_windows`h`method!(3; 2; `conformal_distribution)];
t:([] id:20#`s0; ds:2020.01.01+til 20; y:10f+(0.5*til 20)+sin til 20);
fs:.fc.fit[enlist .fc.naive[()!()]; t; (enlist `intervals)!enlist ci];
cols .fc.predict[fs; 2; (enlist `level)!enlist 80 95]
/ -> `id`ds`naive`naive_lo_95`naive_lo_80`naive_hi_80`naive_hi_95
```

## Baselines and Analytic Intervals (`.sf`)

All constructors below live in the `.sf` namespace loaded by `sf/q/load.q` (after `q/load.q`) or ``use`qforecast.sf``. Every constructor returns a validated model spec dictionary implementing both per-series (`fit`/`predict`) and whole-panel (`panel_fit`/`panel_predict`) execution.

### `.sf.naive[opts]`

Re-export of `.fc.naive[opts]`. Carries the last observation forward with analytic normal intervals `sigma * sqrt(1..h)` and in-sample fitted values `prev y`.

- **Arguments**: `opts` dictionary accepting optional `alias` (default `` `naive ``).
- **Returns**: model spec with `fit`, `predict`, `panel_fit`, `panel_predict`, `forward`, `fitted`, and ``intervals:`analytic``.
- **Errors**: `invalid_arg` on unknown options or invalid `alias`. Analytic intervals require `.dist.qnorm` from `qstats`.

```q
t:([] id:4#`s0; ds:2020.01.01+til 4; y:10 12 14 16f);
(.fc.forecast[enlist .sf.naive[()!()]; t; 2; ()!()])`naive
/ -> 16 16f
```

### `.sf.seasonal_naive[opts]`

Re-export of `.fc.seasonal_naive[opts]`. Repeats the last `season_length` observations with analytic normal intervals `sigma * sqrt(1 + floor((step - 1) / season_length))`.

- **Arguments**: `opts` dictionary requiring `season_length` (positive integer) and accepting optional `alias` (default `` `seasonal_naive ``).
- **Returns**: model spec with `fit`, `predict`, `panel_fit`, `panel_predict`, `forward`, `fitted`, and ``intervals:`analytic``.
- **Errors**: `invalid_arg` on missing or non-positive `season_length` or unknown options. Requesting fitted intervals with `n <= season_length` signals `nyi: fitted intervals (seasonal_naive, n <= season_length)` unless a `fallback` is given.

```q
t:([] id:4#`s0; ds:2020.01.01+til 4; y:10 20 12 22f);
(.fc.forecast[enlist .sf.seasonal_naive[(enlist `season_length)!enlist 2]; t; 3; ()!()])`seasonal_naive
/ -> 12 22 12f
```

### `.sf.rwd[opts]`

Random Walk with Drift: extrapolates the linear slope `(y[n - 1] - y[0]) / (n - 1)` from the last observation (`last_y + slope * step`), with in-sample fitted values `0n, (-1 _ y) + slope` and analytic normal intervals using `sigmah = sigma * sqrt(step * (1 + step / (n - 1)))` (fitted intervals use `sigma`). Returns `0n` forecasts when `n = 1`.

- **Arguments**: `opts` dictionary accepting optional `alias` (default `` `rwd ``).
- **Returns**: model spec with `fit`, `predict`, `panel_fit`, `panel_predict`, `fitted`, and ``intervals:`analytic``. Per-series `fit` returns `` `model`params`last_y`slope`n`fitted`resid`sigma ``.
- **Errors**: `invalid_arg` on unknown options or invalid `alias`. Analytic intervals require `.dist.qnorm` from `qstats`.

```q
t:([] id:5#`s0; ds:2020.01.01+til 5; y:10 12 14 16 18f);
(.fc.forecast[enlist .sf.rwd[()!()]; t; 3; ()!()])`rwd
/ -> 20 22 24f
```

### `.sf.historic_average[opts]`

Historic average (mean method): forecasts the sample mean of all historical observations across every step, with constant analytic normal intervals using `sigmah = sigma * sqrt(1 + 1 / n)` for both forecast and fitted intervals. Propagates `0n` when any observation in `y` is null.

- **Arguments**: `opts` dictionary accepting optional `alias` (default `` `historic_average ``).
- **Returns**: model spec with `fit`, `predict`, `panel_fit`, `panel_predict`, `fitted`, and ``intervals:`analytic``. Per-series `fit` returns `` `model`params`mean_val`n`fitted`resid`sigma`sigmah ``.
- **Errors**: `invalid_arg` on unknown options or invalid `alias`. Analytic intervals require `.dist.qnorm` from `qstats`.

```q
t:([] id:4#`s0; ds:2020.01.01+til 4; y:10 20 30 40f);
(.fc.forecast[enlist .sf.historic_average[()!()]; t; 2; ()!()])`historic_average
/ -> 25 25f
```

### `.sf.window_average[opts]`

Window average: forecasts the mean of the last `window_size` observations across every step. Returns `0n` when `n < window_size` or any observation in the trailing window is null.

- **Arguments**: `opts` dictionary requiring `window_size` (positive integer) and accepting optional `alias` (default `` `window_average ``).
- **Returns**: model spec with `fit`, `predict`, `panel_fit`, `panel_predict`, and ``intervals:`none`` (no `fitted` key). Per-series `fit` returns `` `model`params`mean_val`n ``.
- **Errors**: `invalid_arg` on missing/non-positive `window_size`, unknown options, or requesting `level` without `.fc.conformal` `intervals`. Requesting fitted values via `.fc.fitted_values` or `.fc.forecast[..., fitted:1b]` signals `nyi: fitted (<alias>)`.

```q
t:([] id:5#`s0; ds:2020.01.01+til 5; y:2 4 6 8 10f);
(.fc.forecast[enlist .sf.window_average[(enlist `window_size)!enlist 3]; t; 2; ()!()])`window_average
/ -> 8 8f
```

### `.sf.seasonal_window_average[opts]`

Seasonal window average: averages the last `window_size` observations of each seasonal phase over the trailing `season_length * window_size` observations and repeats them cyclically for `h` steps. Returns `0n` when `n < season_length * window_size`, and propagates `0n` per phase when any observation in that phase's window is null.

- **Arguments**: `opts` dictionary requiring `season_length` (positive integer) and `window_size` (positive integer), and accepting optional `alias` (default `` `seasonal_window_average ``).
- **Returns**: model spec with `fit`, `predict`, `panel_fit`, `panel_predict`, and ``intervals:`none`` (no `fitted` key). Per-series `fit` returns `` `model`params`season_vals`season_length`window_size`n ``.
- **Errors**: `invalid_arg` on missing/non-positive `season_length` or `window_size`, unknown options, or requesting `level` without `.fc.conformal` `intervals`. Requesting fitted values signals `nyi: fitted (<alias>)`.

```q
t:([] id:6#`s0; ds:2020.01.01+til 6; y:10 20 12 22 14 24f);
(.fc.forecast[enlist .sf.seasonal_window_average[`season_length`window_size!(2; 2)]; t; 3; ()!()])`seasonal_window_average
/ -> 13 23 13f
```

### `.sf.constant[opts]`

Constant model: outputs `constant` for every forecast step, fitted value, and zero-width analytic interval bound (`lo = hi = constant`).

- **Arguments**: `opts` dictionary requiring `constant` (numeric scalar, including `0n`) and accepting optional `alias` (default `` `constant ``).
- **Returns**: model spec with `fit`, `predict`, `panel_fit`, `panel_predict`, `forward`, `fitted`, and ``intervals:`analytic``. Per-series `fit` returns `` `model`params`constant`n`fitted`resid`sigma ``.
- **Errors**: `invalid_arg` on missing/non-numeric/non-scalar `constant` or unknown options.

```q
t:([] id:3#`s0; ds:2020.01.01+til 3; y:1 2 3f);
(.fc.forecast[enlist .sf.constant[(enlist `constant)!enlist 7.5]; t; 2; ()!()])`constant
/ -> 7.5 7.5f
```

### `.sf.zero[opts]`

Zero model: specialization of `.sf.constant` with `constant = 0f`.

- **Arguments**: `opts` dictionary accepting optional `alias` (default `` `zero ``).
- **Returns**: model spec with `fit`, `predict`, `panel_fit`, `panel_predict`, `forward`, `fitted`, and ``intervals:`analytic``.
- **Errors**: `invalid_arg` on unknown options or invalid `alias`.

```q
t:([] id:3#`s0; ds:2020.01.01+til 3; y:1 2 3f);
(.fc.forecast[enlist .sf.zero[()!()]; t; 2; ()!()])`zero
/ -> 0 0f
```

### `.sf.nan[opts]`

NaN model: specialization of `.sf.constant` with `constant = 0n`.

- **Arguments**: `opts` dictionary accepting optional `alias` (default `` `nan ``).
- **Returns**: model spec with `fit`, `predict`, `panel_fit`, `panel_predict`, `forward`, `fitted`, and ``intervals:`analytic``.
- **Errors**: `invalid_arg` on unknown options or invalid `alias`.

```q
t:([] id:3#`s0; ds:2020.01.01+til 3; y:1 2 3f);
(.fc.forecast[enlist .sf.nan[()!()]; t; 2; ()!()])`nan
/ -> 0n 0nf
```
