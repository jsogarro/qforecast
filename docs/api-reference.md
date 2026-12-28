# API Reference

This reference documents all six namespaces in qforecast:

- `.fc` and `.fcm`: core data contract, driver, cross-validation, conformal intervals, transforms, features, simulation, and forecast metrics (`q/load.q` or ``fc:use`qforecast`` — note `use`qforecast`` exports a 2-key dictionary `` `fc`fcm!(.fc;.fcm) ``, so callers access `fc.fc.*` and `fc.fcm.*`)
- `.sf`: statsforecast-compatible baseline models (`sf/q/load.q` or ``sf:use`qforecast.sf``, exporting `.sf` directly as `sf.*`)
- `.hts`: hierarchical aggregation and reconciliation (`hts/q/load.q` or ``hts:use`qforecast.hts``, exporting `.hts` directly as `hts.*`)
- `.mlf`: lags, lag transforms, preprocessing, and fixed target transforms (`mlf/q/load.q` or ``mlf:use`qforecast.mlf``, exporting `.mlf` directly as `mlf.*`)
- `.prophet` (preview) provides Prophet model components (`prophet/q/load.q` or ``p:use`qforecast.prophet``, exporting `.prophet` directly as `p.*`).

Every trailing `opts` parameter signals `invalid_arg` on unknown keys and accepts `()!()` unless specific keys are documented as required (such as `season_length`, `window_size`, `constant`, `method`, or `middle_level`).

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
  - `t`: non-empty unkeyed table, mapped splayed or partitioned table, symbol name of a mapped table, or `hsym` directory path to a splayed table containing `id_col` (symbol or enumerated symbol), `time_col` (temporal or integer), `target_col` (numeric), and optional numeric exogenous columns
  - `opts`: dictionary accepting `id_col` (default `` `id ``), `time_col` (default `` `ds ``), `target_col` (default `` `y ``), `freq` (inferred via `.fc.freq_infer` when omitted), `id_range` (2-element symbol pair `` `lo`hi `` selecting `id within (lo;hi)` via qSQL), and `ids` (symbol atom or symbol list selecting `id in ids`; mutually exclusive with `id_range`)
- **Returns**: dictionary with keys `` `ids`ds`freq`Y`n`start`X ``:
  - `ids`: sorted unique un-enumerated symbol vector of length `N`
  - `ds`: regular common time grid of length `T` from global `min ds` to global `max ds`
  - `freq`: validated or inferred frequency
  - `Y`: list of `T` float `N`-vectors (time-major), `0n`-padded outside each series' observed timestamps
  - `n`: long `N`-vector of each series' grid span (`1 + last_row - first_row`)
  - `start`: long `N`-vector of each series' 0-based first row index in `ds`
  - `X`: dictionary mapping each exogenous column name to a `T x N` float matrix (empty symbol dictionary when none exist). On partitioned tables, the virtual partition column is omitted automatically unless it is `time_col`, `id_col`, or `target_col`.
- **Errors**: `invalid_arg` on invalid table or missing splayed path, missing/non-numeric target or exogenous column, invalid or empty `id_range`/`ids`, `id_range` combined with `ids`, duplicate `(id, ds)`, off-grid timestamps, uninferable/unsupported `freq`, or unknown options.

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
    - `panel_predict`: callable `[state;h;fctx;level]` returning a dictionary with `` `mean `` (`h x N` float matrix) and `` `lo`hi `` (each a list of `count level` `h x N` float matrices, or empty `()` when `level` is empty)
    - `forward`: callable `[fitted;ctx;h;fctx;level]` forecasting from new history without refitting
    - `fitted`: callable `[fitted;level]` returning in-sample `` `fitted `` (and optional `` `lo`hi ``)
    - `sample`: callable `[fitted;h;n_paths;fctx;sopts]` returning an `n_paths x h` float matrix of simulated trajectories (`sopts` has keys `` `draws`seed`error_distribution`error_params`pre_u ``)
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

- **Arguments**: `opts` dictionary accepting optional `alias` (default `` `naive ``) and optional `prediction_intervals` (conformal spec from `.fc.conformal` or `(::)`; when supplied, sets ``intervals:`conformal``).
- **Returns**: model spec with `fit`, `predict`, `panel_fit`, `panel_predict`, `forward`, `fitted`, `sample`, and ``intervals:`analytic`` (or `` `conformal `` when `prediction_intervals` is provided).
- **Errors**: `invalid_arg` on unknown option keys, invalid `alias`, or invalid `prediction_intervals`. Analytic intervals require `.dist.qnorm` from `qstats`. Requesting fitted intervals (`fitted:1b` with non-empty `level`) on a singleton series (`n <= 1`) signals `nyi: fitted intervals (naive, n <= 1)` unless a `fallback` model is provided.

```q
(.fc.naive[()!()])`alias
/ -> `naive
```

### `.fc.seasonal_naive[opts]`

Constructs a SeasonalNaive model specification (repeats the last `season_length` observations with `0n` for unobserved phases when `n < season_length`, analytic normal intervals with `sigma * sqrt(1 + floor((step - 1) / season_length))`).

- **Arguments**: `opts` dictionary requiring `season_length` (positive integer) and accepting optional `alias` (default `` `seasonal_naive ``) and optional `prediction_intervals` (conformal spec from `.fc.conformal` or `(::)`; when supplied, sets ``intervals:`conformal``).
- **Returns**: model spec with `fit`, `predict`, `panel_fit`, `panel_predict`, `forward`, `fitted`, `sample`, and ``intervals:`analytic`` (or `` `conformal `` when `prediction_intervals` is provided).
- **Errors**: `invalid_arg` on missing or non-positive `season_length`, invalid `prediction_intervals`, or unknown option keys. Requesting fitted intervals (`fitted:1b` with non-empty `level`) on a series with `n <= season_length` signals `nyi: fitted intervals (seasonal_naive, n <= season_length)` unless a `fallback` model is provided.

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
  - `opts`: dictionary accepting `id_col`, `time_col`, `target_col`, `freq`, `id_range`, `ids`, `fallback` (model spec used per series when primary fit signals), `threads` (`1b` or integer `> 1` enables `peach` across the process's `q -s` workers without modifying `\s`; `0b` or `1` runs sequentially), `chunk` (positive integer chunk size for `peach` batches via `chunk cut`), `intervals` (conformal spec from `.fc.conformal` overriding any model-level `prediction_intervals`: validates at least `2h + 1` samples per series, warns below `n_windows * h + 1`, computes conformity scores at fit time, and stores them under `cs` in each fitted model/panel state)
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
  - `opts`: dictionary accepting `level` (numeric scalar or list of confidence levels in `(0, 100)`), `X` (future exogenous table covering every `(id, ds)` in the forecast frame), `threads` (`1b` or integer `> 1` enables `peach` across `q -s` workers; `0b` or `1` runs sequentially), `chunk` (positive integer chunk size for `peach` batches)
- **Returns**: unkeyed table with `id_col`, `time_col`, and for each model `<alias>` plus `<alias>_lo_<level>` and `<alias>_hi_<level>` columns when `level` is non-empty (conformal intervals emit `lo` in descending level order and `hi` in ascending level order; analytic intervals emit both ascending; non-integer levels format with shortest round-trip precision).
- **Errors**: `invalid_arg` on invalid `fs`, `h < 1`, unknown options (including `intervals`, which belongs to `.fc.fit`), invalid `level` (including levels that collide after formatting or round to `100`), duplicate output column names (for example an alias colliding with `id_col`, `time_col`, or another model's interval column), `h` mismatching the conformal spec's `h`, missing required `X` columns or rows, or requesting `level` on a model with neither analytic intervals nor stored calibration state `cs`.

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
- **Returns**: forecast table when `fitted` is `0b` or omitted; dictionary `` `forecast`fitted `` holding both the forecast table and the in-sample fitted values table (including fitted intervals when `level` is non-empty for analytic models that supply them; conformal models return point fitted values only) when `fitted:1b`.
- **Errors**: same as `.fc.fit` and `.fc.predict`, plus `invalid_arg` when `intervals` is provided without `level` or with `h` differing from the conformal spec's `h`; `nyi: fitted (<alias>)` when `fitted:1b` is requested for a model that does not supply fitted values, or `nyi: fitted intervals (...)` when fitted intervals are requested on an unsupported short/singleton series without `fallback`.

```q
t:([] id:`a`a`a`b`b`b; ds:(2020.01.01+til 3),2020.01.01+til 3; y:1 2 3 10 12 14f);
(.fc.forecast[enlist .fc.naive[()!()]; t; 2; ()!()])`naive
/ -> 3 3 14 14f
```

### `.fc.fitted_values[x]`

Extracts in-sample fitted values as a long-format table with columns `(id_col; time_col; target_col)` followed by one column per model alias (plus fitted interval columns for analytic models when extracted from a `.fc.forecast[..., fitted:1b]` result with `level`; conformal models emit point fitted values only).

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
  - `opts`: dictionary accepting all `.fc.panel` options (`id_col`, `time_col`, `target_col`, `freq`, `id_range`, `ids`), all `.fc.cv_splits` options (`h`, `n_windows`, `step_size`, `test_size`, `input_size`, `initial`), plus:
    - `refit`: boolean or non-negative integer (default `1b`). `1b` refits on every window (using `panel_fit`/`panel_predict` when available and all series share equal window counts, or per-series `fit`/`predict`). `0b` or `0` fits once at window `0` and calls `forward` on every window. Positive integer `k` fits at zero-based windows `0, k, 2k, ...` and calls `forward` on every window carrying the most recent fitted state. Pooled `.fc.pipeline` models (containing `.fc.global`) require aligned cutoffs across series and refitting every window (`refit:1b` or `refit:1`).
    - `level`: numeric scalar or list of confidence levels in `(0, 100)`
    - `fitted`: boolean (default `0b`); when `1b`, collects in-sample fitted values for every window
    - `fallback`: model spec used per series when primary fit signals (must implement `forward` when `refit` is not `1b`)
    - `threads`: `1b` or integer `> 1` enables `peach` across `q -s` workers (over series, and across windows when `refit:1b`); `0b` or `1` runs sequentially
    - `chunk`: positive integer chunk size for chunked `peach` dispatch (`chunk cut`)
    - `intervals`: conformal interval spec from `.fc.conformal` (overrides any model-level `prediction_intervals`; requires `level` and `h = intervals.h`; checks at least `2 * intervals.h + 1` observations in each series' shortest training window — `2h + 1 + test_size` in end-anchored mode — warns below `n_windows * h + 1 + test_size`, and calibrates each CV window on its own training slice)
- **Returns**:
  - When `fitted` is `0b` or omitted: unkeyed table sorted by `(id_col, cutoff, time_col)` ascending with columns ``(id_col; time_col; `cutoff; target_col)`` followed by `<alias>` (and `<alias>_lo_<level>`, `<alias>_hi_<level>` when `level` is non-empty) per model.
  - When `fitted:1b`: dictionary `` `cv`fitted `` holding the CV forecast table (`cv`) and the in-sample fitted table (`fitted`, ordered by `(window, id_col, time_col)` with columns ``(id_col; time_col; `cutoff; target_col)`` plus one column per model alias).
- **Errors**: `invalid_arg` on invalid models/options, missing exogenous columns, invalid splits or short series, unaligned cutoffs or non-every-window `refit` for pooled `.fc.pipeline` models, `refit` not `1b` with a model or `fallback` lacking `forward`, `intervals` without `level`, `level` on a model without interval support, or duplicate output columns; `nyi: fitted (<alias>)` when `fitted:1b` is requested on a model that does not supply fitted values.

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

## Simulation

### `.fc.simulate[models;t;h;opts]`

Generates `n_paths` simulated future trajectories per series for every model that implements the `sample` hook (including `.fc.naive` and `.fc.seasonal_naive`).

- **Arguments**:
  - `models`: single model spec or non-empty list of model specs (aliases must be unique and not `` `sample_id ``; each must define `sample`)
  - `t`: long-format table (in-memory, splayed, or partitioned) matching the `.fc.panel` contract
  - `h`: positive integer simulation horizon
  - `opts`: dictionary accepting `id_col`, `time_col`, `target_col`, `freq`, `id_range`, `ids`, `X` (future exogenous table when required by `needs`), plus:
    - `n_paths`: positive integer number of sample paths per series (default `1`)
    - `seed`: optional integer seed for reproducible draws within the same q engine and version (kdb+ and PeachQ use different underlying PRNGs; use `draws` for cross-engine deterministic replay). Derives one seed per series on the main thread; `seed:0` is normalized so both kdb+ 4.1 and PeachQ accept it, and `threads:1b` matches `threads:0b` identically within an engine
    - `draws`: optional pre-supplied innovations for deterministic replay:
      - multi-model: dictionary keyed by model alias mapping to per-series draws
      - single-model: dictionary keyed by model alias, dictionary keyed by series `id` -> `n_paths x h` numeric matrix, list of `N` matrices in sorted `ids` order, or a single `n_paths x h` matrix when `N = 1`
    - `error_distribution`: symbol atom, `` `normal `` (default, Box-Muller draws scaled by `sigma`) or `` `bootstrap `` (resampling from non-null in-sample residuals)
    - `error_params`: optional dictionary of distribution parameters (default `()!()`); ignored by the built-in `normal` and `bootstrap` samplers and forwarded in `sopts` to custom `sample` hooks
    - `threads`: `1b` or integer `> 1` enables `peach` across `q -s` workers; `0b` or `1` runs sequentially
    - `chunk`: positive integer chunk size for `peach` batches
- **Returns**: unkeyed table with `N * n_paths * h` rows ordered by `(id_col, sample_id, time_col)` with columns ``(id_col; time_col; `sample_id)`` followed by one float column per model alias (`sample_id` is `0..n_paths-1`).
- **Errors**: `invalid_arg` on invalid `h`/`n_paths`/`seed`/`chunk`/`error_distribution`/`error_params`, unknown options, wrong-shape or null `draws`, missing required `X`, or alias `` `sample_id ``; `nyi: simulate (<alias>)` when a model defines no `sample` hook.

```q
t:([] id:6#`s0; ds:2020.01.01+til 6; y:10 12 11 14 13 16f);
sim:.fc.simulate[.fc.naive[()!()]; t; 2; `n_paths`draws!(2; (1 2f; -1 -2f))];
sim`naive
/ -> 17 19 15 13f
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

## Target Transforms and Pipeline

### `.fc.log[opts]`

Constructs a local natural-logarithm target transform step (`log y`, inverted by `exp y`). Bare symbol `` `log `` is accepted as shorthand in step lists.

- **Arguments**: `opts` dictionary (`()!()`, no options).
- **Returns**: step spec dictionary `` `step`scope!(`log; `local) ``.
- **Errors**: `invalid_arg` on non-dictionary `opts` or unknown keys; at transform/update time, non-positive non-null target values (`y <= 0`) signal `invalid_arg`.

```q
t:([] id:3#`a; ds:2020.01.01+til 3; y:1 2 4f);
tf:.fc.tfm_fit_transform[enlist .fc.log[()!()]; t; ()!()];
(.fc.tfm_inverse[tf; tf`data; ()!()])`y
/ -> 1 2 4f
```

### `.fc.diff[lags]`

Constructs a local sequential differencing transform step (`y - d xprev y` for each lag `d`, inverted in reverse order by cumulative `sums` with stored tails).

- **Arguments**: `lags`, a positive integer atom (for example `1` or `12`) or a non-empty list of positive integers (for example `1 4`).
- **Returns**: step spec dictionary `` `step`scope`lags `` with `lags` normalized to a `long` list.
- **Errors**: `invalid_arg` on empty, null, non-integer, or non-positive `lags`; at fit time, any series with length `< sum lags` signals `invalid_arg`.

```q
t:([] id:5#`a; ds:2020.01.01+til 5; y:10 12 15 19 24f);
tf:.fc.tfm_fit_transform[enlist .fc.diff 1; t; ()!()];
(tf`data)`y
/ -> 0n 2 3 4 5f
```

### `.fc.standard[opts]`

Constructs a local per-series standardizer (`(y - avg v) % dev v`, population standard deviation `ddof=0`). Constant series (`scale = 0f`) use an effective scale of `1f` so transformed values are `0f` and inversion is exact. Bare symbol `` `standard `` is accepted as shorthand.

- **Arguments**: `opts` dictionary accepting optional `skipna` (boolean, default `0b`; leading nulls are always skipped, and `skipna:1b` also skips interior nulls).
- **Returns**: step spec dictionary `` `step`scope`skipna ``.
- **Errors**: `invalid_arg` on unknown keys or non-boolean `skipna`.

```q
t:([] id:5#`a; ds:2020.01.01+til 5; y:1 2 3 4 5f);
tf:.fc.tfm_fit_transform[enlist .fc.standard[()!()]; t; ()!()];
(.fc.tfm_inverse[tf; tf`data; ()!()])`y
/ -> 1 2 3 4 5f
```

### `.fc.minmax[opts]`

Constructs a local per-series min-max scaler (`(y - min v) % (max v - min v)`). Constant series (`scale = 0f`) use an effective scale of `1f`. Bare symbol `` `minmax `` is accepted as shorthand.

- **Arguments**: `opts` dictionary accepting optional `skipna` (boolean, default `0b`).
- **Returns**: step spec dictionary `` `step`scope`skipna ``.
- **Errors**: `invalid_arg` on unknown keys or non-boolean `skipna`.

```q
t:([] id:5#`a; ds:2020.01.01+til 5; y:1 2 3 4 5f);
((.fc.tfm_fit_transform[enlist .fc.minmax[()!()]; t; ()!()])`data)`y
/ -> 0 0.25 0.5 0.75 1f
```

### `.fc.robust[opts]`

Constructs a local per-series robust scaler centered at the median and scaled by either the interquartile range (`` `iqr ``, default, linear quantiles at 0.25 and 0.75) or the median absolute deviation (`` `mad ``, `med abs v - med v`). Zero-scale series use an effective scale of `1f`. Bare symbol `` `robust `` is accepted as shorthand (defaults to ``scale:`iqr``).

- **Arguments**: `opts` dictionary accepting optional `scale` (`` `iqr `` or `` `mad ``, default `` `iqr ``) and `skipna` (boolean, default `0b`).
- **Returns**: step spec dictionary `` `step`scope`scale`skipna ``.
- **Errors**: `invalid_arg` on unknown keys, unsupported `scale`, or non-boolean `skipna`.

```q
t:([] id:5#`a; ds:2020.01.01+til 5; y:1 2 3 4 5f);
((.fc.tfm_fit_transform[enlist .fc.robust[(enlist `scale)!enlist `mad]; t; ()!()])`data)`y
/ -> -2 -1 0 1 2f
```

### `.fc.global[fit;transform;inverse]`

Constructs a global target transform step whose `fit` runs once over the pooled target values of every series in the input, whose `transform` applies that single fitted state (reused without refitting on updates), and whose `inverse` maps forecast columns back to the original scale.

- **Arguments**:
  - `fit`: unary callable `fit[y]` returning a fitted state over the pooled float target vector `y`
  - `transform`: binary callable `transform[state;y]` returning a float vector of the same length as `y`
  - `inverse`: binary callable `inverse[state;y]` returning a float vector of the same length as `y`
- **Returns**: step spec dictionary `` `step`scope`fit`transform`inverse `` with ``scope:`global``.
- **Errors**: `invalid_arg` if any argument is not callable, or if `transform`/`inverse` returns a mismatched length.

```q
g:.fc.global[{[y] `m`s!(avg y; dev y)}; {[st;y] (y-st`m)%st`s}; {[st;y] (st`m)+y*st`s}];
t:([] id:`a`a`b`b; ds:2020.01.01 2020.01.02 2020.01.01 2020.01.02; y:1 3 10 30f);
tf:.fc.tfm_fit_transform[enlist g; t; ()!()];
(.fc.tfm_inverse[tf; tf`data; ()!()])`y
/ -> 1 3 10 30f
```

### `.fc.tfm_fit_transform[steps;t;opts]`

Fits and applies one or more transform steps left-to-right to the target column of long table `t`. Local steps fit independently per series in chronological order; global steps fit once across all series. Original row order of `t` is preserved.

- **Arguments**:
  - `steps`: single step spec (or shorthand symbol `` `log ``/`` `standard ``/`` `minmax ``/`` `robust ``) or non-empty list of steps
  - `t`: unkeyed long table
  - `opts`: dictionary accepting optional `id_col`, `time_col`, `target_col` (defaults `` `id`ds`y ``)
- **Returns**: dictionary `` `data`state`steps`ids`id_col`time_col`target_col `` where `data` is `t` with the transformed float target column and `state` holds each step's fitted state (per-id dictionary for local steps; single state for global steps).
- **Errors**: `invalid_arg` on empty/invalid `steps`, invalid table, missing/non-numeric target, duplicate `(id, ds)`, or step-specific failures (non-positive `log`, short series for `diff`).

```q
t:([] id:5#`a; ds:2020.01.01+til 5; y:10 12 15 19 24f);
tf:.fc.tfm_fit_transform[(.fc.diff 1; .fc.standard[()!()]); t; ()!()];
count tf`state
/ -> 2
```

### `.fc.tfm_inverse[tf;t;opts]`

Applies the inverse of every step in fitted transform dictionary `tf` in reverse order across the numeric forecast columns of `t`.

- **Arguments**:
  - `tf`: fitted transform dictionary from `.fc.tfm_fit_transform` or `.fc.tfm_update`
  - `t`: unkeyed table containing `id_col` and one or more numeric columns to invert
  - `opts`: dictionary accepting optional `cols` (symbol or symbol list to invert; defaults to all columns except `id_col`, `time_col`, `cutoff`, `sample_id`) and `fitted` (boolean, default `0b`; when `1b`, uses in-sample lag addition for `diff` steps aligned by `time_col`). When `t` contains `sample_id` (such as `.fc.simulate` output), each trajectory `(id, sample_id)` is inverted independently.
- **Returns**: table with the selected columns inverted to the original scale.
- **Errors**: `invalid_arg` on invalid `tf`, unknown `id`, unknown `fitted` timestamps, missing/non-numeric columns, or unknown options.

```q
t:([] id:5#`a; ds:2020.01.01+til 5; y:10 12 15 19 24f);
tf:.fc.tfm_fit_transform[enlist .fc.diff 1; t; ()!()];
fc:([] id:3#`a; ds:2020.01.06+til 3; y:5 5 5f);
(.fc.tfm_inverse[tf; fc; ()!()])`y
/ -> 29 34 39f
```

### `.fc.tfm_update[tf;tnew]`

Transforms new observations `tnew` using the stored states in `tf` without refitting scalers or global steps, while advancing stored tails for `diff` steps.

- **Arguments**:
  - `tf`: fitted transform dictionary from `.fc.tfm_fit_transform` or `.fc.tfm_update`
  - `tnew`: unkeyed table of new observations (`id_col`, `time_col`, `target_col`) for ids present in `tf`ids`
- **Returns**: updated transform dictionary `` `data`state`steps`ids`id_col`time_col`target_col `` where `data` holds the transformed `tnew` rows and `state` holds updated `diff` tails.
- **Errors**: `invalid_arg` on invalid `tf`, unknown `id`, duplicate `(id, ds)`, non-positive `y` for `log`, or missing columns.

```q
t:([] id:5#`a; ds:2020.01.01+til 5; y:10 12 15 19 24f);
tf:.fc.tfm_fit_transform[enlist .fc.diff 1; t; ()!()];
tu:.fc.tfm_update[tf; ([] id:`a`a; ds:2020.01.06 2020.01.07; y:30 37f)];
(tu`data)`y
/ -> 6 7f
```

### `.fc.pipeline[steps;model]`

Wraps any `.fc` model spec with invertible target transform steps applied before fitting and inverted on forecasts, intervals, and in-sample fitted values. When `steps` includes `.fc.global`, exposes `panel_fit`/`panel_predict` so global transforms pool across all series once in `.fc.fit`, `.fc.forecast`, conformal calibration, and `.fc.cross_validation` (requiring aligned cutoffs and `refit:1b` or `refit:1`). Local-only pipelines expose `panel_fit`/`panel_predict` only when the wrapped `model` does, preserving per-series `peach` parallelism otherwise.

- **Arguments**:
  - `steps`: single step spec/symbol or non-empty list of transform steps
  - `model`: validated model spec dictionary (for example `.fc.naive[()!()]`)
- **Returns**: model spec with ``name:`pipeline``, `alias` inherited from `model`, optional `panel_fit`/`panel_predict`, and `fitted`, `forward`, `needs`, `intervals` forwarded from `model` when present.
- **Errors**: `invalid_arg` on empty/invalid `steps` or invalid `model`; transform errors propagate at fit time (and trigger `fallback` when configured).

```q
t:([] id:6#`s0; ds:2020.01.01+til 6; y:10 12 15 19 24 30f);
m:.fc.pipeline[enlist .fc.diff 1; .fc.naive[(enlist `alias)!enlist `diff_naive]];
(.fc.forecast[enlist m; t; 3; ()!()])`diff_naive
/ -> 36 42 48f
```

## Exogenous Feature Engineering

### `.fc.fourier[t;freq;season_length;k;h]`

Generates `2k` Fourier harmonic columns (`sin1_<m>..sin<k>_<m>`, `cos1_<m>..cos<k>_<m>`) on a shared grid of length `max n + h` using float32 (`real`) intermediates matching `utilsforecast.feature_engineering.fourier`. Series `i` receives historical slice `[N - n_i; N)` (preserving original row order) and every series receives future slice `[N; N + h)`.

- **Arguments**:
  - `t`: unkeyed long table with `id` and `ds`
  - `freq`: supported frequency compatible with `t`ds`
  - `season_length`: positive integer seasonal period `m`
  - `k`: positive integer number of sine/cosine pairs
  - `h`: non-negative integer forecast horizon (`0` returns an empty future table)
- **Returns**: dictionary `` `df`future `` where `df` is `t` with the `2k` float harmonic columns appended and `future` is the `h`-step future table (empty when `h = 0`).
- **Errors**: `invalid_arg` on invalid table/freq, `season_length < 1`, `k < 1`, or `h < 0`.

```q
t:([] id:(5#`a),3#`b; ds:(2020.01.01+til 5),2020.01.03+til 3; y:1 2 3 4 5 10 20 30f);
r:.fc.fourier[t; 1D00:00:00; 7; 2; 2];
cols r`future
/ -> `id`ds`sin1_7`sin2_7`cos1_7`cos2_7
```

### `.fc.trend[t;freq;h]`

Adds a `trend` column of consecutive `1..N + h` indices on the shared panel grid (`[N - n_i; N)` per series historically, `[N; N + h)` for future rows), matching `utilsforecast.feature_engineering.trend`.

- **Arguments**: `t` (unkeyed long table with `id`, `ds`), `freq` (compatible frequency), `h` (non-negative integer horizon).
- **Returns**: dictionary `` `df`future `` with float column `trend` appended to `df` and in `future` (empty when `h = 0`).
- **Errors**: `invalid_arg` on invalid table/freq or `h < 0`.

```q
t:([] id:(5#`a),3#`b; ds:(2020.01.01+til 5),2020.01.03+til 3; y:1 2 3 4 5 10 20 30f);
r:.fc.trend[t; 1D00:00:00; 2];
((r`df)`trend; (r`future)`trend)
/ -> (1 2 3 4 5 3 4 5f; 6 7 6 7f)
```

### `.fc.time_features[t;freq;features;h]`

Computes calendar and custom timestamp-based features for both historical rows and future timestamps, matching `utilsforecast.feature_engineering.time_features`.

- **Arguments**:
  - `t`: unkeyed long table with `id` and `ds`
  - `freq`: compatible frequency
  - `features`: built-in symbol or symbol list from `` `year`month`day`dayofweek`weekday`dayofyear`quarter`week`weekofyear`hour`minute`second`is_month_start`is_month_end`is_quarter_start`is_quarter_end`is_year_start`is_year_end `` (`dayofweek`/`weekday` are Monday=0..Sunday=6; `week`/`weekofyear` are ISO 8601 week 1..53), a dictionary ``name -> fn[ds]``, or a mixed list containing built-in symbols and ``(`name; fn)`` pairs
  - `h`: non-negative integer horizon
- **Returns**: dictionary `` `df`future `` with feature columns (`long` for built-ins) appended to `df` and in `future` (empty when `h = 0`).
- **Errors**: `invalid_arg` on unknown feature name, non-temporal `ds` with calendar built-ins, wrong length from custom callable, or `h < 0`.

```q
t:([] id:2#`a; ds:2020.12.31 2021.01.01; y:1 2f);
r:.fc.time_features[t; 1D00:00:00; `dayofweek`week; 1];
((r`df)`week; (r`future)`dayofweek)
/ -> (53 53; enlist 5)
```

### `.fc.future_exog_to_historic[t;freq;features;h]`

Shifts exogenous feature columns forward by `h` frequency steps so historical rows receive values from `h` steps earlier (with nulls where unavailable) and the next `h` future rows receive the last `h` observed values, matching `utilsforecast.feature_engineering.future_exog_to_historic`.

- **Arguments**: `t` (unkeyed long table without duplicate `(id, ds)`), `freq` (compatible frequency), `features` (non-empty symbol or symbol list of existing columns other than `id`/`ds`), `h` (non-negative integer horizon; `h = 0` returns `t` unchanged and an empty future table).
- **Returns**: dictionary `` `df`future `` with shifted feature columns on both tables.
- **Errors**: `invalid_arg` on missing feature columns, `id`/`ds` in `features`, duplicate `(id, ds)`, or `h < 0`.

```q
t:([] id:4#`a; ds:2020.01.01+til 4; y:1 2 3 4f; x1:10 20 30 40f);
r:.fc.future_exog_to_historic[t; 1D00:00:00; enlist `x1; 2];
((r`df)`x1; (r`future)`x1)
/ -> (0n 0n 10 20f; 30 40f)
```

### `.fc.features[t;steps;h]`

Runs a sequence of exogenous feature steps and merges their historical and future columns into one `` `df`future `` pair, matching `utilsforecast.feature_engineering.pipeline`.

- **Arguments**:
  - `t`: unkeyed long table with `id` and `ds`
  - `steps`: single step or non-empty list where each step is a 2-arg projection `[t;h]` (for example `.fc.fourier[; 1D00:00:00; 7; 2;]`), a 3-arg callable `[t;freq;h]` (inferring `freq` via `.fc.freq_infer`), symbol `` `trend ``, or a step dictionary (`step` in `` `fourier`trend`time_features`future_exog_to_historic `` plus step parameters and optional `freq`)
  - `h`: non-negative integer horizon
- **Returns**: dictionary `` `df`future `` combining all generated feature columns without duplicate column names.
- **Errors**: `invalid_arg` on empty/invalid `steps`, missing required step keys, or `h < 0`.

```q
t:([] id:(5#`a),3#`b; ds:(2020.01.01+til 5),2020.01.03+til 3; y:1 2 3 4 5 10 20 30f; x1:100 101 102 103 104 200 201 202f);
r:.fc.features[t; (.fc.trend[; 1D00:00:00;]; .fc.fourier[; 1D00:00:00; 7; 1;]); 2];
cols r`future
/ -> `id`ds`trend`sin1_7`cos1_7
```

## Baselines and Analytic Intervals (`.sf`)

All constructors below live in the `.sf` namespace loaded by `sf/q/load.q` (after `q/load.q`) or ``use`qforecast.sf``. Every constructor returns a validated model spec dictionary implementing both per-series (`fit`/`predict`) and whole-panel (`panel_fit`/`panel_predict`) execution.

### `.sf.naive[opts]`

Re-export of `.fc.naive[opts]`. Carries the last observation forward with analytic normal intervals `sigma * sqrt(1..h)` and in-sample fitted values `prev y`.

- **Arguments**: `opts` dictionary accepting optional `alias` (default `` `naive ``) and optional `prediction_intervals` (conformal spec from `.fc.conformal` or `(::)`).
- **Returns**: model spec with `fit`, `predict`, `panel_fit`, `panel_predict`, `forward`, `fitted`, `sample`, and ``intervals:`analytic`` (or `` `conformal `` when `prediction_intervals` is provided).
- **Errors**: `invalid_arg` on unknown options, invalid `alias`, or invalid `prediction_intervals`. Analytic intervals require `.dist.qnorm` from `qstats`. Requesting fitted intervals (`fitted:1b` with non-empty `level`) on a singleton series (`n <= 1`) signals `nyi: fitted intervals (naive, n <= 1)` unless a `fallback` model is provided.

```q
t:([] id:4#`s0; ds:2020.01.01+til 4; y:10 12 14 16f);
(.fc.forecast[enlist .sf.naive[()!()]; t; 2; ()!()])`naive
/ -> 16 16f
```

### `.sf.seasonal_naive[opts]`

Re-export of `.fc.seasonal_naive[opts]`. Repeats the last `season_length` observations with analytic normal intervals `sigma * sqrt(1 + floor((step - 1) / season_length))`.

- **Arguments**: `opts` dictionary requiring `season_length` (positive integer) and accepting optional `alias` (default `` `seasonal_naive ``) and optional `prediction_intervals` (conformal spec from `.fc.conformal` or `(::)`).
- **Returns**: model spec with `fit`, `predict`, `panel_fit`, `panel_predict`, `forward`, `fitted`, `sample`, and ``intervals:`analytic`` (or `` `conformal `` when `prediction_intervals` is provided).
- **Errors**: `invalid_arg` on missing or non-positive `season_length`, invalid `prediction_intervals`, or unknown options. Requesting fitted intervals with `n <= season_length` signals `nyi: fitted intervals (seasonal_naive, n <= season_length)` unless a `fallback` is given.

```q
t:([] id:4#`s0; ds:2020.01.01+til 4; y:10 20 12 22f);
(.fc.forecast[enlist .sf.seasonal_naive[(enlist `season_length)!enlist 2]; t; 3; ()!()])`seasonal_naive
/ -> 12 22 12f
```

### `.sf.rwd[opts]`

Random Walk with Drift: extrapolates the linear slope `(y[n - 1] - y[0]) / (n - 1)` from the last observation (`last_y + slope * step`), with in-sample fitted values `0n, (-1 _ y) + slope` and analytic normal intervals using `sigmah = sigma * sqrt(step * (1 + step / (n - 1)))` (fitted intervals use `sigma`). Returns `0n` forecasts when `n = 1`.

- **Arguments**: `opts` dictionary accepting optional `alias` (default `` `rwd ``) and optional `prediction_intervals` (conformal spec from `.fc.conformal` or `(::)`).
- **Returns**: model spec with `fit`, `predict`, `panel_fit`, `panel_predict`, `fitted`, and ``intervals:`analytic`` (or `` `conformal `` when `prediction_intervals` is provided). Per-series `fit` returns `` `model`params`last_y`slope`n`fitted`resid`sigma ``.
- **Errors**: `invalid_arg` on unknown options, invalid `alias`, or invalid `prediction_intervals`. Analytic intervals require `.dist.qnorm` from `qstats`. Requesting fitted intervals (`fitted:1b` with non-empty `level`) on a singleton series (`n <= 1`) signals `nyi: fitted intervals (rwd, n <= 1)` unless a `fallback` model is provided.

```q
t:([] id:5#`s0; ds:2020.01.01+til 5; y:10 12 14 16 18f);
(.fc.forecast[enlist .sf.rwd[()!()]; t; 3; ()!()])`rwd
/ -> 20 22 24f
```

### `.sf.historic_average[opts]`

Historic average (mean method): forecasts the sample mean of all historical observations across every step, with constant analytic normal intervals using `sigmah = sigma * sqrt(1 + 1 / n)` for both forecast and fitted intervals. Propagates `0n` when any observation in `y` is null; on a finite singleton series (`n = 1`), `sigma = 0f` yields zero-width forecast and fitted intervals.

- **Arguments**: `opts` dictionary accepting optional `alias` (default `` `historic_average ``) and optional `prediction_intervals` (conformal spec from `.fc.conformal` or `(::)`).
- **Returns**: model spec with `fit`, `predict`, `panel_fit`, `panel_predict`, `fitted`, and ``intervals:`analytic`` (or `` `conformal `` when `prediction_intervals` is provided). Per-series `fit` returns `` `model`params`mean_val`n`fitted`resid`sigma`sigmah ``.
- **Errors**: `invalid_arg` on unknown options, invalid `alias`, or invalid `prediction_intervals`. Analytic intervals require `.dist.qnorm` from `qstats`.

```q
t:([] id:4#`s0; ds:2020.01.01+til 4; y:10 20 30 40f);
(.fc.forecast[enlist .sf.historic_average[()!()]; t; 2; ()!()])`historic_average
/ -> 25 25f
```

### `.sf.window_average[opts]`

Window average: forecasts the mean of the last `window_size` observations across every step. Returns `0n` when `n < window_size` or any observation in the trailing window is null.

- **Arguments**: `opts` dictionary requiring `window_size` (positive integer) and accepting optional `alias` (default `` `window_average ``) and optional `prediction_intervals` (conformal spec from `.fc.conformal` or `(::)`).
- **Returns**: model spec with `fit`, `predict`, `panel_fit`, `panel_predict`, and ``intervals:`none`` (or `` `conformal `` when `prediction_intervals` is provided; no `fitted` key). Per-series `fit` returns `` `model`params`mean_val`n ``.
- **Errors**: `invalid_arg` on missing/non-positive `window_size`, invalid `prediction_intervals`, unknown options, or requesting `level` without `.fc.conformal` `intervals` or `prediction_intervals`. Requesting fitted values via `.fc.fitted_values` or `.fc.forecast[..., fitted:1b]` signals `nyi: fitted (<alias>)`.

```q
t:([] id:5#`s0; ds:2020.01.01+til 5; y:2 4 6 8 10f);
(.fc.forecast[enlist .sf.window_average[(enlist `window_size)!enlist 3]; t; 2; ()!()])`window_average
/ -> 8 8f
```

### `.sf.seasonal_window_average[opts]`

Seasonal window average: averages the last `window_size` observations of each seasonal phase over the trailing `season_length * window_size` observations and repeats them cyclically for `h` steps. Returns `0n` when `n < season_length * window_size`, and propagates `0n` per phase when any observation in that phase's window is null.

- **Arguments**: `opts` dictionary requiring `season_length` (positive integer) and `window_size` (positive integer), and accepting optional `alias` (default `` `seasonal_window_average ``) and optional `prediction_intervals` (conformal spec from `.fc.conformal` or `(::)`).
- **Returns**: model spec with `fit`, `predict`, `panel_fit`, `panel_predict`, and ``intervals:`none`` (or `` `conformal `` when `prediction_intervals` is provided; no `fitted` key). Per-series `fit` returns `` `model`params`season_vals`season_length`window_size`n ``.
- **Errors**: `invalid_arg` on missing/non-positive `season_length` or `window_size`, invalid `prediction_intervals`, unknown options, or requesting `level` without `.fc.conformal` `intervals` or `prediction_intervals`. Requesting fitted values signals `nyi: fitted (<alias>)`.

```q
t:([] id:6#`s0; ds:2020.01.01+til 6; y:10 20 12 22 14 24f);
(.fc.forecast[enlist .sf.seasonal_window_average[`season_length`window_size!(2; 2)]; t; 3; ()!()])`seasonal_window_average
/ -> 13 23 13f
```

### `.sf.constant[opts]`

Constant model: outputs `constant` for every forecast step, fitted value, and zero-width analytic interval bound (`lo = hi = constant`).

- **Arguments**: `opts` dictionary requiring `constant` (numeric scalar, including `0n`) and accepting optional `alias` (default `` `constant ``) and optional `prediction_intervals` (conformal spec from `.fc.conformal` or `(::)`).
- **Returns**: model spec with `fit`, `predict`, `panel_fit`, `panel_predict`, `forward`, `fitted`, and ``intervals:`analytic`` (or `` `conformal `` when `prediction_intervals` is provided). Per-series `fit` returns `` `model`params`constant`n`fitted`resid`sigma ``.
- **Errors**: `invalid_arg` on missing/non-numeric/non-scalar `constant`, invalid `prediction_intervals`, or unknown options.

```q
t:([] id:3#`s0; ds:2020.01.01+til 3; y:1 2 3f);
(.fc.forecast[enlist .sf.constant[(enlist `constant)!enlist 7.5]; t; 2; ()!()])`constant
/ -> 7.5 7.5f
```

### `.sf.zero[opts]`

Zero model: specialization of `.sf.constant` with `constant = 0f`.

- **Arguments**: `opts` dictionary accepting optional `alias` (default `` `zero ``) and optional `prediction_intervals` (conformal spec from `.fc.conformal` or `(::)`).
- **Returns**: model spec with `fit`, `predict`, `panel_fit`, `panel_predict`, `forward`, `fitted`, and ``intervals:`analytic`` (or `` `conformal `` when `prediction_intervals` is provided).
- **Errors**: `invalid_arg` on unknown options, invalid `alias`, or invalid `prediction_intervals`.

```q
t:([] id:3#`s0; ds:2020.01.01+til 3; y:1 2 3f);
(.fc.forecast[enlist .sf.zero[()!()]; t; 2; ()!()])`zero
/ -> 0 0f
```

### `.sf.nan[opts]`

NaN model: specialization of `.sf.constant` with `constant = 0n`.

- **Arguments**: `opts` dictionary accepting optional `alias` (default `` `nan ``) and optional `prediction_intervals` (conformal spec from `.fc.conformal` or `(::)`).
- **Returns**: model spec with `fit`, `predict`, `panel_fit`, `panel_predict`, `forward`, `fitted`, and ``intervals:`analytic`` (or `` `conformal `` when `prediction_intervals` is provided).
- **Errors**: `invalid_arg` on unknown options, invalid `alias`, or invalid `prediction_intervals`.

```q
t:([] id:3#`s0; ds:2020.01.01+til 3; y:1 2 3f);
(.fc.forecast[enlist .sf.nan[()!()]; t; 2; ()!()])`nan
/ -> 0n 0nf
```

### `.sf.ses[opts]`

Simple Exponential Smoothing with fixed smoothing constant `alpha` built on native `ema` (`e = ema[alpha; y]`, forecast `h # last e`, in-sample fitted values `0n, -1 _ e`, propagating `0n` from the first observed null).

- **Arguments**: `opts` dictionary requiring `alpha` (finite numeric scalar strictly in `(0, 1)`) and accepting optional `alias` (default `` `ses ``).
- **Returns**: model spec with `fit`, `predict`, `panel_fit` (via `.fc._ema_panel`), `panel_predict`, `fitted`, and ``intervals:`none``. Per-series `fit` returns `` `model`params`level`alpha`n`fitted`resid`sigma ``.
- **Errors**: `invalid_arg` on missing or out-of-range `alpha` (`<= 0`, `>= 1`, null, infinite, or non-scalar), unknown options, requesting `level` without `.fc.conformal` `intervals`, or requesting fitted intervals (`fitted:1b` with `level`).

```q
t:([] id:4#`s0; ds:2020.01.01+til 4; y:10 20 30 40f);
(.fc.forecast[enlist .sf.ses[(enlist `alpha)!enlist 0.5]; t; 2; ()!()])`ses
/ -> 31.25 31.25
```

### `.sf.ses_opt[opts]`

Simple Exponential Smoothing with `alpha` optimised over `(0.01; 0.99)` by golden-section search minimizing one-step-ahead SSE (`.sf._ses_opt_alpha`).

- **Arguments**: `opts` dictionary accepting optional `alias` (default `` `ses_opt ``).
- **Returns**: model spec with `fit`, `predict`, `panel_fit`, `panel_predict`, `fitted`, and ``intervals:`none``. Per-series `fit` returns `` `model`params`level`alpha`n`fitted`resid`sigma `` with `alpha` in `[0.01, 0.99]`.
- **Errors**: `invalid_arg` on unknown options, requesting `level` without `.fc.conformal` `intervals`, or requesting fitted intervals.

```q
t:([] id:8#`s0; ds:2020.01.01+til 8; y:1f+til 8);
(.fc.forecast[enlist .sf.ses_opt[()!()]; t; 2; ()!()])`ses_opt
/ -> 7.989899 7.989899
```

### `.sf.seasonal_es[opts]`

Seasonal Exponential Smoothing with fixed smoothing constant `alpha`: drops the leading incomplete season (`n mod season_length` observations), applies SES independently to each of the `season_length` phase sub-series, and repeats the resulting seasonal forecasts cyclically for `h` steps. Returns `0n` forecasts and `0n` fitted values when `n < season_length`.

- **Arguments**: `opts` dictionary requiring `season_length` (positive integer) and `alpha` (finite numeric scalar strictly in `(0, 1)`), and accepting optional `alias` (default `` `seasonal_es ``).
- **Returns**: model spec with `fit`, `predict`, `panel_fit`, `panel_predict`, `fitted`, and ``intervals:`none``. Per-series `fit` returns `` `model`params`season_vals`season_length`alpha`n`fitted`resid`sigma ``.
- **Errors**: `invalid_arg` on missing/invalid `season_length` or `alpha`, unknown options, requesting `level` without `.fc.conformal` `intervals`, or requesting fitted intervals.

```q
t:([] id:8#`s0; ds:2020.01.01+til 8; y:1f+til 8);
(.fc.forecast[enlist .sf.seasonal_es[`season_length`alpha!(3; 0.5)]; t; 3; ()!()])`seasonal_es
/ -> 4.5 5.5 6.5
```

### `.sf.seasonal_es_opt[opts]`

Seasonal Exponential Smoothing with per-phase `alpha` optimised independently over `(0.01; 0.99)` by golden-section search minimizing each phase sub-series' one-step-ahead SSE. Drops the leading incomplete season (`n mod season_length` observations) and returns `0n` forecasts and `0n` fitted values when `n < season_length`.

- **Arguments**: `opts` dictionary requiring `season_length` (positive integer) and accepting optional `alias` (default `` `seasonal_es_opt ``).
- **Returns**: model spec with `fit`, `predict`, `panel_fit`, `panel_predict`, `fitted`, and ``intervals:`none``. Per-series `fit` returns `` `model`params`season_vals`season_length`alpha`n`fitted`resid`sigma `` where `alpha` is a float vector of length `season_length`.
- **Errors**: `invalid_arg` on missing/invalid `season_length`, unknown options, requesting `level` without `.fc.conformal` `intervals`, or requesting fitted intervals.

```q
t:([] id:8#`s0; ds:2020.01.01+til 8; y:1f+til 8);
(.fc.forecast[enlist .sf.seasonal_es_opt[(enlist `season_length)!enlist 3]; t; 3; ()!()])`seasonal_es_opt
/ -> 4.5 5.5 6.5
```

## Intermittent demand (`.sf`)

All six constructors take an `opts` dictionary. Optional `alias` is a symbol that defaults to the constructor name without `.sf.`. Optional `prediction_intervals` accepts a `.fc.conformal` spec or `(::)`. Only TSB requires additional options.

Each returns a per-series model spec with `` `name`alias`fit`predict`opts`fitted`intervals ``. The interval mode is `` `none `` by default and `` `conformal `` with model-level calibration. `fit[ctx;opts]` returns `` `model`params`level`n`fitted`resid`sigma ``. The fitted and residual vectors have length `n` and start with `0n`. `predict[f;h;fctx;level]` returns `` `mean`lo`hi `` with the estimated level repeated `h` times and empty bounds. The driver supplies calibrated bounds when requested.

Unknown options, invalid aliases or calibration specs, levels without calibration and fitted interval requests signal `invalid_arg`. All-zero histories give zero forecasts.

### `.sf.croston[opts]`

Divides positive demand size by the interval between nonzero observations after smoothing each with rate 0.1. When no size is positive, the forecast repeats the last observation.

```q
t:([] id:7#`item; ds:2020.01.01+til 7; y:0 4 0 0 8 0 0f);
(.fc.forecast[enlist .sf.croston[()!()];t;2;()!()])`croston
/ Both periods forecast approximately 2.0952380952380953.
```

### `.sf.croston_opt[opts]`

Chooses separate smoothing rates for sizes and intervals by minimising one-step squared error on [0.1, 0.3]. Uses the same fallback as Croston Classic.

```q
t:([] id:7#`item; ds:2020.01.01+til 7; y:0 4 0 0 8 0 0f);
(.fc.forecast[enlist .sf.croston_opt[()!()];t;2;()!()])`croston_opt
/ Both periods forecast approximately 2.181818181818182.
```

### `.sf.croston_sba[opts]`

Applies the Syntetos–Boylan correction to both forecasts and fitted values by multiplying Croston Classic by 0.95.

```q
t:([] id:7#`item; ds:2020.01.01+til 7; y:0 4 0 0 8 0 0f);
(.fc.forecast[enlist .sf.croston_sba[()!()];t;2;()!()])`croston_sba
/ Both periods forecast approximately 1.9904761904761905.
```

### `.sf.adida[opts]`

Sums complete groups of observations ending at the latest period. The group size is the rounded mean interval. Dividing the optimised smoothed total by the group size gives demand per period.

```q
t:([] id:7#`item; ds:2020.01.01+til 7; y:0 4 0 0 8 0 0f);
(.fc.forecast[enlist .sf.adida[()!()];t;2;()!()])`adida
/ Both periods forecast approximately 1.98.
```

### `.sf.imapa[opts]`

Averages the per-period forecasts from group sizes one through the rounded mean interval. Each group size uses its own optimised smoothing rate.

```q
t:([] id:7#`item; ds:2020.01.01+til 7; y:0 4 0 0 8 0 0f);
(.fc.forecast[enlist .sf.imapa[()!()];t;2;()!()])`imapa
/ Both periods forecast approximately 1.432098.
```

### `.sf.tsb[opts]`

Multiplies the smoothed positive demand size by the smoothed probability of a nonzero observation. In `opts`, `alpha_d` controls size and `alpha_p` controls probability. Both are required finite numeric scalars strictly between zero and one. Missing or invalid rates signal `invalid_arg`. A series with nonzero observations and no positive size also signals `invalid_arg`.

```q
t:([] id:7#`item; ds:2020.01.01+til 7; y:0 4 0 0 8 0 0f);
(.fc.forecast[enlist .sf.tsb[`alpha_d`alpha_p!0.2 0.3];t;2;()!()])`tsb
/ Both periods forecast approximately 0.9476208.
```

## Volatility models

Load qstats (`.opt.lbfgs`) and the core before `sf/q/load.q`. Both constructors return per-series model specs with `name`, `alias`, `opts`, `fit`, `predict`, `fitted` and `intervals`. Pass a dictionary of options, or `()!()` for defaults.

- `p` is a positive integer, default 1. Each model uses the last `p` squared returns.
- `alias` is a symbol naming the driver output column. `prediction_intervals` accepts a `.fc.conformal` spec. The default intervals are analytic.
- `draws` optionally supplies a dictionary of finite numeric vectors keyed by `` `fitted`forecast ``. Provide `n-p` independent standard normal innovations for fitting and `h` for prediction. Without this option each call draws fresh innovations.

`fit[ctx;opts]` uses `n` finite returns from `` ctx`y ``. It returns `model`, `params`, `n`, `fitted`, `resid`, `sigma` and `draws`. The first `p` fitted values are null. In `params`, `coeff` lists the intercept, then `p` return weights and `q` variance weights, most recent lag first. The state also stores `p`, `q`, `y_vals` and `sigma2_vals`.

`predict[f;h;fctx;level]` returns length-`h` float vectors `mean` and `sigma2` plus `lo` and `hi`, each a list of vectors in ascending level order. The lists are empty for `level=()`. The driver exposes `mean` and the requested intervals. The model callback also exposes the variance path.

Unknown options, invalid orders, malformed draws, mismatched draw lengths, nonfinite returns and fewer than `p+q+2` observations signal `invalid_arg`. A missing optimizer signals a qstats dependency error.

### `.sf.garch[opts]`

`q` is the non-negative number of lagged conditional variances, default 1. The default alias is `` `garch ``.

```q
t:([] id:8#`asset;ds:2020.01.01+til 8;y:1 -2 0.5 1 -1 0.2 -0.4 1.2);
d:`fitted`forecast!(7#0f;1 -1f);
m:.sf.garch[(enlist `draws)!enlist d];
f:m[`fit][(enlist `y)!enlist t`y;m`opts];
m[`predict][f;2;()!();()]`sigma2
/ 0.6407148 0.6014493
```

### `.sf.arch[opts]`

ARCH fixes `q` at zero. Supplying a `q` option signals `invalid_arg`. The default alias is `` `arch ``.

```q
t:([] id:8#`asset;ds:2020.01.01+til 8;y:1 -2 0.5 1 -1 0.2 -0.4 1.2);
d:`fitted`forecast!(7#0f;1 -1f);
a:.sf.arch[(enlist `draws)!enlist d];
f:a[`fit][(enlist `y)!enlist t`y;a`opts];
a[`predict][f;2;()!();()]`mean
/ 1.067697 -1.067697
```

## Forecast Metrics (`.fcm`) and Evaluation (`.fc.evaluate`)

All 25 `.fcm.*` functions accept either non-empty numeric vectors (returning a float scalar) or `T x N` time-major numeric panel matrices (returning a float `N`-vector, one score per series, ignoring `0n` front-padding). Conventions follow `utilsforecast` 0.2.17: `bias` and `cfe` use `yhat - y`, `mape` drops zero actuals, `smape` is scaled to `[0, 1]` with `0/0 -> 0f`, `scaled_crps` scales by `(sum abs y) + 2.220446049250313e-16`, and `mase`/`msse`/`rmsse`/`spis` return `0w` (or `0n` for `0/0`) when the training scale is zero.

### `.fcm.mae[y;yhat]`

Mean Absolute Error: `avg abs y - yhat`.

- **Arguments**: `y`, `yhat` (matching non-empty numeric vectors or `T x N` panel matrices)
- **Returns**: float scalar (vector input) or float `N`-vector (panel matrix input)
- **Errors**: `invalid_arg` on empty, non-numeric, scalar, or mismatched shapes.

```q
.fcm.mae[10 12 14f; 9 13 15f]
/ -> 1f
```

### `.fcm.mse[y;yhat]`

Mean Squared Error: `avg (y - yhat)^2`.

- **Arguments**: `y`, `yhat` (matching numeric vectors or panel matrices)
- **Returns**: float scalar or float `N`-vector
- **Errors**: `invalid_arg` on empty, non-numeric, scalar, or mismatched shapes.

```q
.fcm.mse[10 12f; 8 14f]
/ -> 4f
```

### `.fcm.rmse[y;yhat]`

Root Mean Squared Error: `sqrt .fcm.mse[y;yhat]`.

- **Arguments**: `y`, `yhat` (matching numeric vectors or panel matrices)
- **Returns**: float scalar or float `N`-vector
- **Errors**: `invalid_arg` on empty, non-numeric, scalar, or mismatched shapes.

```q
.fcm.rmse[10 12f; 8 14f]
/ -> 2f
```

### `.fcm.bias[y;yhat]`

Mean signed forecast error (`prediction - actual`): `avg yhat - y`.

- **Arguments**: `y`, `yhat` (matching numeric vectors or panel matrices)
- **Returns**: float scalar or float `N`-vector
- **Errors**: `invalid_arg` on empty, non-numeric, scalar, or mismatched shapes.

```q
.fcm.bias[10 20f; 12 24f]
/ -> 3f
```

### `.fcm.cfe[y;yhat]`

Cumulative Forecast Error (`prediction - actual`): `sum yhat - y`.

- **Arguments**: `y`, `yhat` (matching numeric vectors or panel matrices)
- **Returns**: float scalar or float `N`-vector
- **Errors**: `invalid_arg` on empty, non-numeric, scalar, or mismatched shapes.

```q
.fcm.cfe[10 20f; 12 24f]
/ -> 6f
```

### `.fcm.pis[y;yhat]`

Absolute Periods In Stock (sum of absolute forecast errors): `sum abs yhat - y`.

- **Arguments**: `y`, `yhat` (matching numeric vectors or panel matrices)
- **Returns**: float scalar or float `N`-vector
- **Errors**: `invalid_arg` on empty, non-numeric, scalar, or mismatched shapes.

```q
.fcm.pis[10 20f; 12 17f]
/ -> 5f
```

### `.fcm.spis[y;yhat;ytrain]`

Scaled Periods In Stock: `.fcm.pis[y;yhat] % avg ytrain`.

- **Arguments**: `y`, `yhat` (matching numeric vectors or `T x N` matrices); `ytrain` (numeric vector or `T_train x N` matrix)
- **Returns**: float scalar or float `N`-vector (`0w` on zero-mean `ytrain` with non-zero error, `0n` for `0/0`)
- **Errors**: `invalid_arg` on empty, non-numeric, scalar, or mismatched shapes/column counts.

```q
.fcm.spis[10 20f; 12 17f; 2 4 6 8f]
/ -> 1f
```

### `.fcm.linex[y;yhat;a]`

Linear-Exponential (Linex) asymmetric loss: `avg (exp[a * e] - a * e) - 1`, where `e = y - yhat`. Positive `a` penalizes under-forecasting (`y > yhat`) more heavily; negative `a` penalizes over-forecasting more heavily.

- **Arguments**: `y`, `yhat` (matching numeric vectors or panel matrices); `a` (finite numeric scalar with `abs[a] > 1e-8`)
- **Returns**: float scalar or float `N`-vector
- **Errors**: `invalid_arg` on bad shapes or `abs[a] <= 1e-8`.

```q
.fcm.linex[10 10f; 10 10f; 0.5]
/ -> 0f
```

### `.fcm.mape[y;yhat]`

Mean Absolute Percentage Error (`utilsforecast` convention): zero actuals are mapped to `0n` and excluded from the mean (returns `0n` if all actuals are zero).

- **Arguments**: `y`, `yhat` (matching numeric vectors or panel matrices)
- **Returns**: float scalar or float `N`-vector
- **Errors**: `invalid_arg` on empty, non-numeric, scalar, or mismatched shapes.

```q
.fcm.mape[0 1 2f; 1 1 3f]
/ -> 0.25
```

### `.fcm.smape[y;yhat]`

Symmetric Mean Absolute Percentage Error scaled to `[0, 1]` (`utilsforecast` convention): `avg abs[yhat - y] % (abs[yhat] + abs[y])`, with `0f` when both `y` and `yhat` are zero.

- **Arguments**: `y`, `yhat` (matching numeric vectors or panel matrices)
- **Returns**: float scalar or float `N`-vector in `[0, 1]`
- **Errors**: `invalid_arg` on empty, non-numeric, scalar, or mismatched shapes.

```q
.fcm.smape[0 1f; 0 0f]
/ -> 0.5
```

### `.fcm.nd[y;yhat]`

Normalized Deviation: `(sum abs y - yhat) % sum abs y` (returns `0n` when `sum abs y = 0`).

- **Arguments**: `y`, `yhat` (matching numeric vectors or panel matrices)
- **Returns**: float scalar or float `N`-vector
- **Errors**: `invalid_arg` on empty, non-numeric, scalar, or mismatched shapes.

```q
.fcm.nd[1 3f; 2 2f]
/ -> 0.5
```

### `.fcm.wape[y;yhat]`

Weighted Absolute Percentage Error, exact alias of `.fcm.nd[y;yhat]`.

- **Arguments**: `y`, `yhat` (matching numeric vectors or panel matrices)
- **Returns**: float scalar or float `N`-vector
- **Errors**: `invalid_arg` on empty, non-numeric, scalar, or mismatched shapes.

```q
.fcm.wape[1 3f; 2 2f]
/ -> 0.5
```

### `.fcm.mase[y;yhat;ytrain;m]`

Mean Absolute Scaled Error: `.fcm.mae[y;yhat] % avg abs ytrain - m xprev ytrain`.

- **Arguments**: `y`, `yhat` (matching vectors or `T x N` matrices); `ytrain` (vector or `T_train x N` matrix); `m` (positive integer seasonality)
- **Returns**: float scalar or float `N`-vector (`0n` when `count ytrain <= m`; `0w` or `0n` on constant `ytrain`)
- **Errors**: `invalid_arg` on invalid shapes or non-positive/non-integer `m`.

```q
.fcm.mase[10 12f; 11 11f; 6 8 10f; 1]
/ -> 0.5
```

### `.fcm.rmae[y;yhat;ybase]`

Relative Mean Absolute Error: `.fcm.mae[y;yhat] % .fcm.mae[y;ybase]` (returns `0n` when baseline MAE is zero).

- **Arguments**: `y`, `yhat`, `ybase` (matching numeric vectors or panel matrices; `ybase` must not contain nulls at observed positions)
- **Returns**: float scalar or float `N`-vector
- **Errors**: `invalid_arg` on mismatched shapes or nulls in `ybase`.

```q
.fcm.rmae[10 12f; 11 11f; 8 10f]
/ -> 0.5
```

### `.fcm.msse[y;yhat;ytrain;m]`

Mean Squared Scaled Error: `.fcm.mse[y;yhat] % avg (ytrain - m xprev ytrain)^2`.

- **Arguments**: `y`, `yhat`, `ytrain`, `m` (positive integer seasonality)
- **Returns**: float scalar or float `N`-vector
- **Errors**: `invalid_arg` on invalid shapes or non-positive/non-integer `m`.

```q
.fcm.msse[10 12f; 11 11f; 6 8 10f; 1]
/ -> 0.25
```

### `.fcm.rmsse[y;yhat;ytrain;m]`

Root Mean Squared Scaled Error: `sqrt .fcm.msse[y;yhat;ytrain;m]`.

- **Arguments**: `y`, `yhat`, `ytrain`, `m` (positive integer seasonality)
- **Returns**: float scalar or float `N`-vector
- **Errors**: `invalid_arg` on invalid shapes or non-positive/non-integer `m`.

```q
.fcm.rmsse[10 12f; 11 11f; 6 8 10f; 1]
/ -> 0.5
```

### `.fcm.quantile_loss[y;yq;q]`

Pinball / quantile loss for quantile `q`: `avg max(q * (y - yq); (q - 1) * (y - yq))`.

- **Arguments**: `y`, `yq` (matching numeric vectors or panel matrices); `q` (numeric scalar in `[0, 1]`)
- **Returns**: float scalar or float `N`-vector
- **Errors**: `invalid_arg` on bad shapes or `q` outside `[0, 1]`.

```q
.fcm.quantile_loss[10 14f; 12 12f; 0.5]
/ -> 1f
```

### `.fcm.scaled_quantile_loss[y;yq;q;ytrain;m]`

Quantile loss divided by the seasonal naive training MAE (`avg abs ytrain - m xprev ytrain`).

- **Arguments**: `y`, `yq`, `q` (in `[0, 1]`), `ytrain`, `m` (positive integer seasonality)
- **Returns**: float scalar or float `N`-vector
- **Errors**: `invalid_arg` on bad shapes, `q` outside `[0, 1]`, or invalid `m`.

```q
.fcm.scaled_quantile_loss[10 14f; 12 12f; 0.5; 6 8 10f; 1]
/ -> 0.5
```

### `.fcm.mqloss[y;YQ;qs]`

Multi-Quantile Loss: average of `.fcm.quantile_loss` across quantile levels `qs` (sorted ascending internally to match `utilsforecast`).

- **Arguments**: `y` (vector or `T x N` matrix); `YQ` (list of `count qs` vectors or `T x N` matrices); `qs` (non-empty numeric vector in `[0, 1]`)
- **Returns**: float scalar or float `N`-vector
- **Errors**: `invalid_arg` on empty/out-of-range `qs` or shape/length mismatches.

```q
.fcm.mqloss[10 12f; (8 10f; 12 14f); 0.1 0.9]
/ -> 0.2
```

### `.fcm.scaled_mqloss[y;YQ;qs;ytrain;m]`

Multi-Quantile Loss divided by the seasonal naive training MAE.

- **Arguments**: `y`, `YQ`, `qs`, `ytrain`, `m` (positive integer seasonality)
- **Returns**: float scalar or float `N`-vector
- **Errors**: `invalid_arg` on invalid shapes, `qs`, or `m`.

```q
.fcm.scaled_mqloss[10 12f; (8 10f; 12 14f); 0.1 0.9; 6 8 10f; 1]
/ -> 0.1
```

### `.fcm.scaled_crps[y;YQ;qs]`

Scaled Continuous Ranked Probability Score: direct calls compute `2 * mqloss * (sum not null y) % ((sum abs y) + eps)` per series (ignoring `0n` panel padding), where `eps = 2.220446049250313e-16` (float64 machine epsilon). Scales by evaluated actuals, not `ytrain`. (In `.fc.evaluate`, long-table groups follow `utilsforecast`'s `2 * mqloss * count[y] % ((sum abs y) + eps)` convention.)

- **Arguments**: `y` (vector or `T x N` matrix); `YQ` (list of `count qs` vectors or `T x N` matrices); `qs` (non-empty numeric vector in `[0, 1]`)
- **Returns**: float scalar or float `N`-vector
- **Errors**: `invalid_arg` on invalid shapes or `qs`.

```q
.fcm.scaled_crps[10 10f; (8 8f; 12 12f); 0.1 0.9]
/ -> 0.04
```

### `.fcm.coverage[y;lo;hi]`

Empirical interval coverage: fraction of non-null observations satisfying `lo <= y <= hi` (inclusive endpoints).

- **Arguments**: `y`, `lo`, `hi` (matching numeric vectors or panel matrices)
- **Returns**: float scalar or float `N`-vector in `[0, 1]`
- **Errors**: `invalid_arg` on empty, non-numeric, scalar, or mismatched shapes.

```q
.fcm.coverage[10 15f; 8 12f; 12 14f]
/ -> 0.5
```

### `.fcm.calibration[y;yq]`

Empirical quantile calibration: fraction of non-null observations satisfying `y <= yq`.

- **Arguments**: `y`, `yq` (matching numeric vectors or panel matrices)
- **Returns**: float scalar or float `N`-vector in `[0, 1]`
- **Errors**: `invalid_arg` on empty, non-numeric, scalar, or mismatched shapes.

```q
.fcm.calibration[10 15f; 12 14f]
/ -> 0.5
```

### `.fcm.winkler[y;lo;hi;level]`

Winkler interval score at confidence `level` in `(0, 100)` (`alpha = (100 - level) / 100`): `avg (hi - lo) + penalty`, where `penalty` is `(2 / alpha) * (lo - y)` if `y < lo`, else `(2 / alpha) * (y - hi)` if `y > hi`, else `0f` (matching `utilsforecast.losses.winkler_score`, including on crossing bounds `lo > hi`).

- **Arguments**: `y`, `lo`, `hi` (matching numeric vectors or panel matrices); `level` (numeric scalar strictly inside `(0, 100)`)
- **Returns**: float scalar or float `N`-vector
- **Errors**: `invalid_arg` on bad shapes or `level` outside `(0, 100)`.

```q
.fcm.winkler[10 15f; 8 12f; 12 14f; 80]
/ -> 8f
```

### `.fcm.tweedie_deviance[y;yhat;p]`

Mean Tweedie deviance for power parameter `p >= 0` (`p = 0`: normal/MSE, `p = 1`: Poisson, `1 < p < 2`: compound Poisson-Gamma, `p = 2`: Gamma, `p > 2`: inverse Gaussian).

- **Arguments**: `y`, `yhat` (matching numeric vectors or panel matrices; all `yhat > 0`, and all `y > 0` when `p >= 2`); `p` (finite numeric scalar `>= 0`)
- **Returns**: float scalar or float `N`-vector
- **Errors**: `invalid_arg` on bad shapes, `p < 0`, non-positive `yhat`, or non-positive `y` when `p >= 2`.

```q
.fcm.tweedie_deviance[1 3f; 2 2f; 0f]
/ -> 1f
```

### `.fc.evaluate[t;metrics;opts]`

Evaluates one or more forecast metrics across series (and cross-validation cutoffs when `cutoff_col` is present) for one or more models, matching `utilsforecast.evaluation.evaluate`.

- **Arguments**:
  - `t`: unkeyed long table with `id_col`, `time_col`, `target_col`, optional `cutoff_col`, model forecast columns, and optional `<model>_lo_<level>` / `<model>_hi_<level>` columns
  - `metrics`: symbol atom, symbol list, specification dictionary, or list of symbols/dictionaries. Built-in metric symbols cover all 25 `.fcm.*` names. Specification dictionaries accept `` `name `` plus optional `seasonality`, `baseline`, `a`, `p`, `alias`, or custom `fn` (`{[y;yhat] ...}`)
  - `opts`: dictionary accepting `models` (default: all non-index, non-interval columns), `train` (required for `spis`, `mase`, `msse`, `rmsse`, `scaled_quantile_loss`, `scaled_mqloss`; automatically filtered to `time_col <= cutoff_col` when cutoffs are present), `level` (required for quantile/interval metrics), `agg` (`` `mean ``/`` `avg ``, `` `median ``/`` `med ``, `` `sum ``, `` `min ``, `` `max ``, `` `weighted_mean ``, or a callable), `weights` (`` `auto `` or weight table with `id_col`, optional `cutoff_col`, and `weight`; valid only with ``agg:`weighted_mean``), `id_col`, `time_col`, `target_col`, `cutoff_col`, `seasonality`, `baseline`, `a`, `p`
- **Returns**: unkeyed table with columns `id`, optional `cutoff`, `metric`, and one float column per model (or `metric` / `(cutoff; metric)` plus model columns when `agg` is set). Quantile metrics expand to `<name>_q<q>` and interval metrics expand to `<name>_level<lvl>`; `rmae` names `<name>_<baseline>` unless `alias` is given. For `scaled_crps`, `.fc.evaluate` scales each long-table group by `count y` (matching `utilsforecast`), whereas direct `.fcm.scaled_crps` scales by `sum not null y`.
- **Errors**: `invalid_arg` on unknown options, empty/unknown metrics, missing `train`/series/interval columns/`level`/`seasonality`/`baseline`, invalid `agg`/`weights` combinations, missing or duplicate weights, or zero effective weight sums.

```q
t:([] id:`a`a`b`b; ds:1 2 1 2; y:10 12 20 24f; m1:9 13 19 25f; m2:11 11 21 23f);
.fc.evaluate[t; `mae`bias; (enlist `agg)!enlist `mean]
/ -> ([] metric:`mae`bias; m1:1 0f; m2:1 0f)
```

## Hierarchical Aggregation and Summing Structure (`.hts`)

All functions below live in the `.hts` namespace loaded by `hts/q/load.q` (after `q/load.q`) or ``use`qforecast.hts``.

### `.hts.aggregate[t;spec;opts]`

Aggregates bottom-level series in `t` across all levels defined in `spec`, producing the long table `Y`, the compact child-index summing structure `S`, and the level-to-ids dictionary `tags`, matching `hierarchicalforecast.utils.aggregate`.

- **Arguments**:
  - `t`: non-empty unkeyed table containing `time_col`, `target_cols`, every hierarchy column named in `spec`, and any columns named in `exog_vars`. No column may contain nulls (or empty strings for string key columns).
  - `spec`: non-empty generic list (`0h`) of hierarchy levels, where each level is a symbol atom or non-empty symbol list of distinct column names (for a single-level hierarchy, wrap with ``enlist enlist `Col`` so `spec` has type `0h` rather than `11h`). The last level must contain every column appearing in `spec`. Levels are stably sorted by column count ascending.
  - `opts`: dictionary accepting optional keys:
    - `id_col`: symbol atom for the output series id column (default `` `id ``)
    - `time_col`: symbol atom for the timestamp/integer time column (default `` `ds ``)
    - `target_cols`: symbol atom or non-empty symbol list of numeric target columns summed per `(level, time_col)` (default `` enlist `y ``)
    - `exog_vars`: dictionary mapping numeric column symbol to aggregation symbol or symbol list from `` `sum`mean`min`max`median`first`last`count`std`var`prod ``; output columns are named `<col>_<agg>`
- **Returns**: dictionary `` `Y`S`tags ``:
  - `Y`: unkeyed long table with columns `(id_col; time_col), target_cols, exog_out_cols`, ordered by stably sorted level and ascending `(id_col, time_col)` within each level. Series ids join level values with `"/"`. Duplicate `(bottom_key, ds)` rows are summed; absent bottom series on a date do not fabricate zero rows.
  - `S`: summing structure dictionary `` `ids`bottom`idx `` where `ids` is the full series symbol vector in level order, `bottom` is the sorted bottom-level series symbol vector, and `idx` is the list of 0-based `long` bottom-index vectors for each series.
  - `tags`: dictionary mapping level name symbol (`"/"`-joined column names) to sorted series id vectors in stably sorted level order.
- **Errors**: `invalid_arg` on invalid/empty/keyed `t`, missing or invalid columns, null values, empty/malformed/duplicate `spec`, last level missing hierarchy columns, unsupported `exog_vars` aggregations, or unknown `opts` keys.

```q
t:([] Country:`US`US`US`US; Region:`East`East`West`West; City:`BOS`NYC`LAX`SFO; ds:4#2021.01.01; y:10 20 30 40f);
r:.hts.aggregate[t; (enlist `Country; `Country`Region; `Country`Region`City); ()!()];
(key r; exec y from r`Y where id=`US)
/ -> (`Y`S`tags; enlist 100f)
```

### `.hts.smatrix[S]`

Materialises the dense `n_series x n_bottom` float `0f`/`1f` summing matrix from a compact summing structure `S`.

- **Arguments**: `S` (valid summing structure dictionary `` `ids`bottom`idx ``).
- **Returns**: list of `count S`ids` float vectors, each of length `count S`bottom`.
- **Errors**: `invalid_arg` on malformed `S`, null/duplicate ids, or out-of-range/empty/duplicate indices in `S`idx`.

```q
t:([] Country:`US`US`US`US; Region:`East`East`West`West; City:`BOS`NYC`LAX`SFO; ds:4#2021.01.01; y:10 20 30 40f);
r:.hts.aggregate[t; (enlist `Country; `Country`Region; `Country`Region`City); ()!()];
m:.hts.smatrix r`S;
(count m; count first m)
/ -> 7 4
```

### `.hts.from_dense[M;ids]`

Constructs a compact summing structure `` `ids`bottom`idx `` from a dense `0`/`1` summing matrix `M` and series identifier vector `ids`.

- **Arguments**:
  - `M`: non-empty rectangular `n_series x n_bottom` (`n_series >= n_bottom > 0`) matrix of `0`/`1` numeric or boolean entries whose last `n_bottom` rows form the `n_bottom x n_bottom` identity matrix and where every row has at least one `1`.
  - `ids`: distinct non-null symbol vector of length `n_series`.
- **Returns**: summing structure dictionary `` `ids`bottom`idx `` with `bottom` equal to the last `n_bottom` elements of `ids`.
- **Errors**: `invalid_arg` on empty/ragged/non-0/1/null `M`, all-zero rows, non-identity bottom block, or mismatched/duplicate/null `ids`.

```q
m:(1 1f; 1 0f; 0 1f);
.hts.from_dense[m; `tot`a`b]
/ -> `ids`bottom`idx!(`tot`a`b; `a`b; (0 1; enlist 0; enlist 1))
```

### `.hts.is_strictly_hierarchical[S;tags]`

Tests whether `(S; tags)` forms a strictly hierarchical tree (every non-root node has a single parent, with no crossing attributes), matching `hierarchicalforecast.utils.is_strictly_hierarchical`.

- **Arguments**:
  - `S`: valid summing structure dictionary `` `ids`bottom`idx ``
  - `tags`: non-empty dictionary mapping level name symbols to distinct non-null symbol vectors of series ids present in `S`ids`
- **Returns**: `1b` if strictly hierarchical, `0b` otherwise (for example grouped hierarchies with crossing attributes).
- **Errors**: `invalid_arg` on invalid `S`, empty/malformed `tags`, or unknown series ids in `tags`.

```q
t:([] Total:4#`All; GroupA:`A1`A1`A2`A2; GroupB:`B1`B2`B1`B2; ds:4#2021.01.01; y:1 2 3 4f);
r:.hts.aggregate[t; (enlist `Total; `Total`GroupA; `Total`GroupB; `Total`GroupA`GroupB); ()!()];
.hts.is_strictly_hierarchical[r`S; r`tags]
/ -> 0b
```

## Hierarchical Reconciliation (`.hts`)

### `.hts.bottom_up[]` / `.hts.bottom_up[opts]`

Constructs a Bottom-Up reconciler specification matching `hierarchicalforecast.methods.BottomUp` (and `BottomUpSparse`). Sums bottom-level base forecasts through `S` to produce coherent aggregates; works on both strictly hierarchical and grouped structures and requires no in-sample table.

- **Arguments**: optional `opts` dictionary (omit as `.hts.bottom_up[]` or pass `()!()`) accepting optional `name` (non-null symbol atom, default `` `bottom_up ``).
- **Returns**: reconciler spec dictionary `` `name`method`opts `` with `` method:`bottom_up ``.
- **Errors**: `invalid_arg` on non-dictionary argument, unknown option keys, or invalid `name`.

```q
.hts.bottom_up[]
/ -> `name`method`opts!(`bottom_up; `bottom_up; (`symbol$())!())
```

### `.hts.top_down[opts]`

Constructs a Top-Down reconciler specification matching `hierarchicalforecast.methods.TopDown` (and `TopDownSparse`). Disaggregates top-level forecasts down a strictly hierarchical tree using one of three proportion rules:

- `` `forecast_proportions ``: recursively disaggregates level by level using ratios of base forecasts (falling back to equal sibling splits when `abs sum v <= 1e-8 * max abs v` across sibling forecasts `v`); does not require `fitted`.
- `` `average_proportions ``: computes bottom-to-top proportions as the mean across historical periods of `y_bottom / y_top` (skipping `0/0` and null periods per leaf, matching `hierarchicalforecast` 1.5.3; exact root preservation requires complete bottom coverage); requires `fitted`.
- `` `proportion_averages ``: computes proportions as `avg(y_bottom) / avg(y_top)` (skipping nulls per leaf, matching `hierarchicalforecast` 1.5.3); requires `fitted`.

- **Arguments**: `opts` dictionary requiring `method` (one of `` `forecast_proportions`average_proportions`proportion_averages ``) and accepting optional `name` (non-null symbol atom, default `` `top_down_<method> ``).
- **Returns**: reconciler spec dictionary `` `name`method`opts `` with `` method:`top_down ``.
- **Errors**: `invalid_arg` on missing/unknown `method`, unknown option keys, or invalid `name`. At reconcile time, signals `invalid_arg` on non-strict hierarchies, missing `fitted` (for historical proportion rules), or zero historical totals.

```q
.hts.top_down[(enlist `method)!enlist `forecast_proportions]
/ -> `name`method`opts!(`top_down_forecast_proportions; `top_down; (enlist `method)!enlist `forecast_proportions)
```

### `.hts.middle_out[opts]`

Constructs a Middle-Out reconciler specification matching `hierarchicalforecast.methods.MiddleOut` (and `MiddleOutSparse`). Anchors base forecasts at `middle_level`, aggregates upward by Bottom-Up, and disaggregates each middle-level subtree downward by Top-Down using `top_down_method`. Requires a strictly hierarchical structure.

- **Arguments**: `opts` dictionary requiring:
  - `middle_level`: non-null symbol atom naming a level present in `tags`
  - `top_down_method`: one of `` `forecast_proportions`average_proportions`proportion_averages ``
  - optional `name`: non-null symbol atom (default `` `middle_out_<sanitized_middle_level>_<top_down_method> `` with `/`, `-`, and spaces replaced by `_`)
- **Returns**: reconciler spec dictionary `` `name`method`opts `` with `` method:`middle_out ``.
- **Errors**: `invalid_arg` on missing/invalid `middle_level` or `top_down_method`, unknown option keys, or invalid `name`. At reconcile time, signals `invalid_arg` on non-strict hierarchies, `middle_level` absent from `tags`, missing `fitted` (for historical proportion rules), or zero historical subtree totals.

```q
.hts.middle_out[`middle_level`top_down_method!(`$"Country/Region"; `forecast_proportions)]
/ -> `name`method`opts!(`middle_out_Country_Region_forecast_proportions; `middle_out; `middle_level`top_down_method!(`$"Country/Region"; `forecast_proportions))
```

### `.hts.min_trace[opts]`

Builds a MinTrace specification for a hierarchy or grouping. Load qstats before calling the constructor.

- **Arguments** — `opts` is a dictionary with a required symbol `method`. Choose `ols` for identity weights, `wls_struct` for bottom-member counts, `wls_var` for mean squared residuals plus `2e-8`, `mint_cov` for sample covariance or `mint_shrink` for Schäfer–Strimmer shrinkage. The optional non-null symbol `name` defaults to `min_trace_<method>`. For `mint_shrink`, `mint_shr_ridge` sets a finite non-negative floor on each diagonal entry and defaults to `2e-8`.
- **Returns** — a `` `name`method`opts `` dictionary with ``method=`min_trace`` and the estimator in ``opts`method``.
- **Errors** — missing qstats functions raise a dependency error. Invalid options, method, name or shrinkage floor signal `invalid_arg`. At reconciliation, the three residual methods require `fitted` and reject near-zero residual sums on more than 98% of series. A singular reduced system signals `ill-conditioned`. For `mint_shrink` the error suggests increasing `mint_shr_ridge`.

```q
mt:.hts.min_trace[(enlist `method)!enlist `ols];
mt`name  / `min_trace_ols
```

### `.hts.optimal_combination[opts]`

Builds an OptimalCombination specification for a hierarchy or grouping. Load qstats first.

- **Arguments** — `opts` is a dictionary requiring the symbol `method` (`ols` or `wls_struct`). The optional non-null symbol `name` defaults to `optimal_combination_<method>`.
- **Returns** — a `` `name`method`opts `` dictionary with ``method=`optimal_combination``. Both methods produce the corresponding MinTrace forecasts without requiring `fitted`.
- **Errors** — missing qstats functions raise a dependency error. Invalid options, missing or unsupported methods and invalid names signal `invalid_arg`.

```q
oc:.hts.optimal_combination[(enlist `method)!enlist `wls_struct];
oc`name  / `optimal_combination_wls_struct
```

### `.hts.aggregate_temporal[t;spec;opts]`

Groups each series into consecutive blocks and assigns each block its last observed timestamp.

- **Arguments**. `t` is a non-empty unkeyed table with symbol ids, temporal or integer times and numeric targets. A grid containing only ids and times needs no target. `spec` maps level symbols to distinct positive integer block sizes in output order. The last size is 1.
- **Options**. `id_col`, `time_col` and `id_time_col` default to `` `id`ds`temporal_id ``. `target_cols` selects one or more columns to sum, defaulting to `y`. `exog_vars` accepts the same column-to-aggregation dictionary as `.hts.aggregate`. `aggregation_type` defaults to `` `local `` for independent counts per series. `` `global `` counts distinct times on a common date grid.
- **Returns**. A `` `Y`S`tags `` dictionary. `Y` contains the temporal id, series id, block end, summed targets and exogenous aggregates, ordered by level, series and time. `S` contains `` `ids`bottom`idx `` with zero-based bottom positions. `tags` maps each level to its ordered temporal ids. Partial blocks remain in the output.
- **Global grids**. After sorting, every series must have identical timestamps. Different grids can make the totals computed with `S` disagree with `Y`. The function then signals `invalid_arg: put all series on a common date grid or use local aggregation`.
- **Errors**. `invalid_arg` for invalid levels or sizes, missing columns, null inputs, nonnumeric targets, duplicate output columns or invalid options.

```q
monthly:([] id:3#`A;ds:2024.01.01 2024.02.01 2024.03.01;y:2 3 5f);
te:.hts.aggregate_temporal[monthly;`quarter`month!3 1;()!()];
(te`Y)`y                         / 10 2 3 5f
```

### `.hts.future_frame[t;freq;h]`

Builds the future grid for temporal aggregation.

- **Arguments**. `t` contains symbol `id` and temporal or integer `ds`. `freq` is a positive long step, positive timespan or calendar symbol from `` `month`quarter`year ``. `h` is a positive integer.
- **Returns**. An unkeyed `` `id`ds `` table sorted by id, with `h` timestamps after each series’ latest observation, using `.fc.step`.
- **Errors**. `invalid_arg` for empty or invalid input, missing or null keys, incompatible frequency or invalid horizon.

```q
monthly:([] id:3#`A;ds:2024.01.01 2024.02.01 2024.03.01;y:2 3 5f);
.hts.future_frame[monthly;`month;2]`ds    / 2024.04.01 2024.05.01
```

### `.hts.cross_temporal_tags[t;tags_cs;tags_te]`

Combines cross-sectional and temporal identifiers using `//`.

- **Arguments**. `t` is an unkeyed table with symbol columns `id` and `temporal_id`. `tags_cs` and `tags_te` map level symbols to vectors of series and temporal ids respectively.
- **Returns**. A `` `Y`tags `` dictionary. `Y` preserves the input rows and adds `cross_temporal_id`. Each entry of `tags` contains the Cartesian product for one level pair, with temporal ids varying fastest.
- **Errors**. `invalid_arg` for missing, null or nonsymbol id columns, empty tags or invalid tag types.

```q
monthly:([] id:3#`A;ds:2024.01.01 2024.02.01 2024.03.01;y:2 3 5f);
te:.hts.aggregate_temporal[monthly;`quarter`month!3 1;()!()];
cs:(enlist `store)!enlist enlist `A;
ct:.hts.cross_temporal_tags[te`Y;cs;te`tags];
first (ct`Y)`cross_temporal_id             / A//quarter-1
```

### `.hts.reconcile[yhat;S;tags;reconcilers;opts]`

Applies one or more reconciler specifications to every base model column in `yhat`, matching `hierarchicalforecast.core.HierarchicalReconciliation.reconcile`.

- **Arguments**:
  - `yhat` is a non-empty unkeyed base-forecast table with `id_col` (default `` `id ``), `time_col` (default `` `ds ``), and at least one numeric non-null finite model column. Optional `_lo_`/`_hi_`/`_median` interval columns are preserved. Cross-sectional reconciliation requires every series in ``S`ids`` with the identical forecast timestamp grid (`h > 0`) and no duplicate `(id, ds)` rows.
  - `S`: valid summing structure `` `ids`bottom`idx `` whose bottom ``count S`bottom`` rows form the identity matrix.
  - `tags`: non-empty level-to-ids dictionary partitioning ``S`ids`` (every series id in ``S`ids`` appears in `tags`, with no unknown ids).
  - `reconcilers`: single reconciler spec dictionary or non-empty list of reconciler specs with distinct `name` values.
  - `opts`: dictionary accepting optional keys:
    - `fitted` holds the unkeyed in-sample table with `id_col`, `time_col` and `target_col` for historical methods. MinTrace residual methods also require a numeric prediction column for each selected model. Missing observations and predictions yield null residuals.
    - `models`: symbol atom or non-empty symbol list restricting which base model columns in `yhat` are reconciled
    - `id_col`, `time_col`, `target_col`: custom column names (defaults `` `id`ds`y ``)
    - `intervals_method`: one of `` `normality`bootstrap`permbu`conformal ``
    - `level`: confidence levels (signals `nyi: probabilistic reconciliation intervals` when non-empty)
    - `temporal` defaults to `0b`. With `1b`, supply the temporal `S` and `tags` and one row for each series and temporal id. `id_time_col` defaults to `` `temporal_id ``. Each series reconciles independently. A short horizon, `fitted`, history-dependent methods and interval methods requiring history signal `invalid_arg`.
- **Returns**. An unkeyed table in ``S`ids`` order, then ascending time for cross-sectional reconciliation or ascending series id for temporal reconciliation. Original columns precede one float column `<model>_<reconciler>` per reconciler and model. Every reconciled column satisfies `y_tilde = S y_tilde_bottom` to `1e-9`.
- **Errors**: `invalid_arg` on invalid `yhat`/`S`/`tags`/`reconcilers`/`opts`, missing or non-numeric/null model columns, series mismatch or unequal horizons, duplicate `(id, ds)`, non-strict hierarchy for `top_down`/`middle_out`, missing `fitted` when required, zero historical totals for historical proportion rules, `middle_level` not in `tags`, non-finite reconciled forecasts, or column name collisions.

```q
t:([] Country:`US`US`US`US; Region:`East`East`West`West; City:`BOS`NYC`LAX`SFO; ds:4#2021.01.01; y:10 20 30 40f);
r:.hts.aggregate[t; (enlist `Country; `Country`Region; `Country`Region`City); ()!()];
yhat:([] id:(r`S)`ids; ds:7#2021.02.01; naive:120 40 90 15 25 35 45f);
recs:(.hts.bottom_up[]; .hts.top_down[(enlist `method)!enlist `average_proportions];
  .hts.middle_out[`middle_level`top_down_method!(`$"Country/Region"; `forecast_proportions)]);
rec:.hts.reconcile[yhat; r`S; r`tags; recs; (enlist `fitted)!enlist r`Y];
(first rec`naive_bottom_up; first rec`naive_middle_out_Country_Region_forecast_proportions)
/ -> 120 130f
```

Temporal reconciliation of three monthly forecasts gives a quarterly total of 15.

```q
monthly:([] id:3#`A;ds:2024.01.01 2024.02.01 2024.03.01;y:2 3 5f);
pred:.fc.forecast[enlist .fc.naive[()!()];monthly;3;(enlist `freq)!enlist `month];
blocks:.hts.aggregate_temporal[pred;`quarter`month!3 1;(enlist `target_cols)!enlist `naive];
tr:.hts.reconcile[blocks`Y;blocks`S;blocks`tags;.hts.bottom_up[];(enlist `temporal)!enlist 1b];
tr`naive_bottom_up                        / 15 5 5 5f
```

## Lags and Lag Transforms (`.mlf`)

All functions below live in the `.mlf` namespace loaded by `mlf/q/load.q` (after `q/load.q`) or ``use`qforecast.mlf``.
Transform constructors return specification dictionaries consumed by `.mlf._apply_lag_tfm[spec;lag;ctx]` (batch over a series history, returning `` `values`state`name ``) and `.mlf._update_lag_tfm[spec;state;ynew;fctx]` (single-step incremental evaluation and state advance, returning `` `value`state ``). Rolling and seasonal rolling transforms accept optional `` `min_samples `` in `opts` (default `window`, capped at `window`; standard deviation always requires at least 2 observations with sample degrees of freedom `ddof=1`).

### `.mlf.lag[opts]`

Constructs a plain lag specification (`` `lag ``).

- **Arguments**: `opts` (`::` via `.mlf.lag[]` or empty dictionary `()!()`).
- **Returns**: specification dictionary `` (enlist `kind)!enlist `lag ``.
- **Errors**: `invalid_arg` on unknown keys or non-dictionary `opts`.

```q
(.mlf._apply_lag_tfm[.mlf.lag[]; 2; (enlist `y)!enlist 10 20 30 40f])`values
/ -> 0n 0n 10 20f
```

### `.mlf.rolling_mean[window;opts]`

Constructs a rolling mean lag transform over `window` lagged observations (backed by native `mavg`).

- **Arguments**: `window` (positive integer), `opts` (dictionary accepting optional positive integer `min_samples`).
- **Returns**: specification dictionary with `` `kind`window_size`min_samples ``.
- **Errors**: `invalid_arg` on non-positive `window`, invalid `min_samples`, or unknown `opts` keys.

```q
(.mlf._apply_lag_tfm[.mlf.rolling_mean[3; ()!()]; 1; (enlist `y)!enlist 10 20 30 40 50f])`values
/ -> 0n 0n 0n 20 30f
```

### `.mlf.rolling_std[window;opts]`

Constructs a rolling sample standard deviation (`ddof=1`) lag transform over `window` lagged observations (backed by native `mdev` with Bessel correction).

- **Arguments**: `window` (positive integer), `opts` (dictionary accepting optional positive integer `min_samples`).
- **Returns**: specification dictionary with `` `kind`window_size`min_samples ``. Produces `0n` whenever fewer than `max(2, min(min_samples, window))` samples are available.
- **Errors**: `invalid_arg` on non-positive `window`, invalid `min_samples`, or unknown `opts` keys.

```q
(.mlf._apply_lag_tfm[.mlf.rolling_std[3; ()!()]; 1; (enlist `y)!enlist 10 10 10 10 10f])`values
/ -> 0n 0n 0n 0 0f
```

### `.mlf.rolling_min[window;opts]`

Constructs a rolling minimum lag transform over `window` lagged observations (backed by native `mmin`).

- **Arguments**: `window` (positive integer), `opts` (dictionary accepting optional positive integer `min_samples`).
- **Returns**: specification dictionary with `` `kind`window_size`min_samples ``.
- **Errors**: `invalid_arg` on non-positive `window`, invalid `min_samples`, or unknown `opts` keys.

```q
(.mlf._apply_lag_tfm[.mlf.rolling_min[3; ()!()]; 1; (enlist `y)!enlist 30 10 20 40 5f])`values
/ -> 0n 0n 0n 10 10f
```

### `.mlf.rolling_max[window;opts]`

Constructs a rolling maximum lag transform over `window` lagged observations (backed by native `mmax`).

- **Arguments**: `window` (positive integer), `opts` (dictionary accepting optional positive integer `min_samples`).
- **Returns**: specification dictionary with `` `kind`window_size`min_samples ``.
- **Errors**: `invalid_arg` on non-positive `window`, invalid `min_samples`, or unknown `opts` keys.

```q
(.mlf._apply_lag_tfm[.mlf.rolling_max[3; ()!()]; 1; (enlist `y)!enlist 30 10 20 40 5f])`values
/ -> 0n 0n 0n 30 40f
```

### `.mlf.rolling_quantile[p;window;opts]`

Constructs a rolling empirical quantile lag transform (type-7 linear interpolation matching `numpy.quantile`) using a sorted sliding window (`O(n*w)` per series).

- **Arguments**: `p` (numeric scalar in `[0, 1]`), `window` (positive integer), `opts` (dictionary accepting optional positive integer `min_samples`).
- **Returns**: specification dictionary with `` `kind`p`window_size`min_samples ``.
- **Errors**: `invalid_arg` on `p` outside `[0, 1]`, non-positive `window`, invalid `min_samples`, or unknown `opts` keys.

```q
(.mlf._apply_lag_tfm[.mlf.rolling_quantile[0.5; 3; ()!()]; 1; (enlist `y)!enlist 30 10 20 40 5f])`values
/ -> 0n 0n 0n 20 20f
```

### `.mlf.seasonal_rolling_mean[season_length;window;opts]`

Constructs a seasonal rolling mean over `window` values spaced `season_length` steps apart.

- **Arguments**: `season_length` (positive integer), `window` (positive integer), `opts` (dictionary accepting optional positive integer `min_samples`).
- **Returns**: specification dictionary with `` `kind`season_length`window_size`min_samples ``.
- **Errors**: `invalid_arg` on non-positive `season_length` or `window`, invalid `min_samples`, or unknown `opts` keys.

```q
(.mlf._apply_lag_tfm[.mlf.seasonal_rolling_mean[2; 2; ()!()]; 1; (enlist `y)!enlist 10 20 30 40 50f])`values
/ -> 0n 0n 0n 20 30f
```

### `.mlf.seasonal_rolling_std[season_length;window;opts]`

Constructs a seasonal rolling sample standard deviation (`ddof=1`) over `window` seasonal values spaced `season_length` steps apart.

- **Arguments**: `season_length` (positive integer), `window` (positive integer), `opts` (dictionary accepting optional positive integer `min_samples`).
- **Returns**: specification dictionary with `` `kind`season_length`window_size`min_samples ``.
- **Errors**: `invalid_arg` on non-positive `season_length` or `window`, invalid `min_samples`, or unknown `opts` keys.

```q
(.mlf._apply_lag_tfm[.mlf.seasonal_rolling_std[2; 2; ()!()]; 1; (enlist `y)!enlist 5 5 5 5 5f])`values
/ -> 0n 0n 0n 0 0f
```

### `.mlf.seasonal_rolling_min[season_length;window;opts]`

Constructs a seasonal rolling minimum over `window` seasonal values spaced `season_length` steps apart.

- **Arguments**: `season_length` (positive integer), `window` (positive integer), `opts` (dictionary accepting optional positive integer `min_samples`).
- **Returns**: specification dictionary with `` `kind`season_length`window_size`min_samples ``.
- **Errors**: `invalid_arg` on non-positive `season_length` or `window`, invalid `min_samples`, or unknown `opts` keys.

```q
(.mlf._apply_lag_tfm[.mlf.seasonal_rolling_min[2; 2; ()!()]; 1; (enlist `y)!enlist 30 40 10 20 50f])`values
/ -> 0n 0n 0n 10 20f
```

### `.mlf.seasonal_rolling_max[season_length;window;opts]`

Constructs a seasonal rolling maximum over `window` seasonal values spaced `season_length` steps apart.

- **Arguments**: `season_length` (positive integer), `window` (positive integer), `opts` (dictionary accepting optional positive integer `min_samples`).
- **Returns**: specification dictionary with `` `kind`season_length`window_size`min_samples ``.
- **Errors**: `invalid_arg` on non-positive `season_length` or `window`, invalid `min_samples`, or unknown `opts` keys.

```q
(.mlf._apply_lag_tfm[.mlf.seasonal_rolling_max[2; 2; ()!()]; 1; (enlist `y)!enlist 30 40 10 20 50f])`values
/ -> 0n 0n 0n 30 40f
```

### `.mlf.seasonal_rolling_quantile[p;season_length;window;opts]`

Constructs a seasonal rolling empirical quantile over `window` seasonal values spaced `season_length` steps apart.

- **Arguments**: `p` (numeric scalar in `[0, 1]`), `season_length` (positive integer), `window` (positive integer), `opts` (dictionary accepting optional positive integer `min_samples`).
- **Returns**: specification dictionary with `` `kind`p`season_length`window_size`min_samples ``.
- **Errors**: `invalid_arg` on `p` outside `[0, 1]`, non-positive `season_length` or `window`, invalid `min_samples`, or unknown `opts` keys.

```q
(.mlf._apply_lag_tfm[.mlf.seasonal_rolling_quantile[0.5; 2; 2; ()!()]; 1; (enlist `y)!enlist 10 20 30 40 50f])`values
/ -> 0n 0n 0n 20 30f
```

### `.mlf.expanding_mean[opts]`

Constructs an expanding mean lag transform (backed by native `avgs`).

- **Arguments**: `opts` (`::` via `.mlf.expanding_mean[]` or `()!()`).
- **Returns**: specification dictionary `` (enlist `kind)!enlist `expanding_mean ``.
- **Errors**: `invalid_arg` on unknown keys or non-dictionary `opts`.

```q
(.mlf._apply_lag_tfm[.mlf.expanding_mean[]; 1; (enlist `y)!enlist 10 20 30 40f])`values
/ -> 0n 10 15 20f
```

### `.mlf.expanding_std[opts]`

Constructs an expanding sample standard deviation (`ddof=1`) lag transform using Welford's online algorithm in both batch and update forms.

- **Arguments**: `opts` (`::` via `.mlf.expanding_std[]` or `()!()`).
- **Returns**: specification dictionary `` (enlist `kind)!enlist `expanding_std ``. Returns `0n` until at least 2 lagged observations exist.
- **Errors**: `invalid_arg` on unknown keys or non-dictionary `opts`.

```q
(.mlf._apply_lag_tfm[.mlf.expanding_std[]; 1; (enlist `y)!enlist 5 5 5 5f])`values
/ -> 0n 0n 0 0f
```

### `.mlf.expanding_min[opts]`

Constructs an expanding minimum lag transform (backed by native `mins`).

- **Arguments**: `opts` (`::` via `.mlf.expanding_min[]` or `()!()`).
- **Returns**: specification dictionary `` (enlist `kind)!enlist `expanding_min ``.
- **Errors**: `invalid_arg` on unknown keys or non-dictionary `opts`.

```q
(.mlf._apply_lag_tfm[.mlf.expanding_min[]; 1; (enlist `y)!enlist 20 10 30 5f])`values
/ -> 0n 20 10 10f
```

### `.mlf.expanding_max[opts]`

Constructs an expanding maximum lag transform (backed by native `maxs`).

- **Arguments**: `opts` (`::` via `.mlf.expanding_max[]` or `()!()`).
- **Returns**: specification dictionary `` (enlist `kind)!enlist `expanding_max ``.
- **Errors**: `invalid_arg` on unknown keys or non-dictionary `opts`.

```q
(.mlf._apply_lag_tfm[.mlf.expanding_max[]; 1; (enlist `y)!enlist 20 10 30 5f])`values
/ -> 0n 20 20 30f
```

### `.mlf.expanding_quantile[p]`

Constructs an expanding empirical quantile lag transform (type-7 linear interpolation matching `numpy.quantile`).

- **Arguments**: `p` (numeric scalar in `[0, 1]`).
- **Returns**: specification dictionary `` `kind`p!(`expanding_quantile; `float$p) ``.
- **Errors**: `invalid_arg` on non-numeric `p` or `p` outside `[0, 1]`.

```q
(.mlf._apply_lag_tfm[.mlf.expanding_quantile 0.5; 1; (enlist `y)!enlist 10 30 20 40f])`values
/ -> 0n 10 20 20f
```

### `.mlf.ewm[alpha]`

Constructs an exponentially weighted mean lag transform (backed by native `ema`).

- **Arguments**: `alpha` (numeric scalar in `[0, 1]`).
- **Returns**: specification dictionary `` `kind`alpha!(`ewm; `float$alpha) ``.
- **Errors**: `invalid_arg` on non-numeric `alpha` or `alpha` outside `[0, 1]`.

```q
(.mlf._apply_lag_tfm[.mlf.ewm 0.5; 1; (enlist `y)!enlist 10 20 30 40f])`values
/ -> 0n 10 15 22.5f
```

### `.mlf.offset[spec;n]`

Shifts the effective lag of `spec` by `n` steps (`effective_lag = lag + n`).

- **Arguments**: `spec` (valid lag-transform specification dictionary), `n` (integer).
- **Returns**: specification dictionary `` `kind`tfm`n!(`offset; spec; `long$n) ``.
- **Errors**: `invalid_arg` on invalid `spec` or non-integer `n`; `.mlf.feature_name` and `.mlf._apply_lag_tfm` also signal `invalid_arg` if `lag + n < 1`.

```q
r:.mlf._apply_lag_tfm[.mlf.offset[.mlf.rolling_mean[2; ()!()]; 2]; 1; (enlist `y)!enlist 10 20 30 40 50f];
(r`name; r`values)
/ -> (`rolling_mean_lag3_window_size2; 0n 0n 0n 0n 15f)
```

### `.mlf.combine[spec1;spec2;op]`

Combines the outputs of two lag transforms elementwise using binary operator `op`.

- **Arguments**:
  - `spec1`, `spec2`: valid lag-transform specification dictionaries
  - `op`: symbol from `` `add`sub`mul`truediv ``, native binary operator (`+`, `-`, `*`, `%`), or a custom binary callable `{[a;b] ...}`
- **Returns**: specification dictionary `` `kind`tfm1`tfm2`op`op_name ``.
- **Errors**: `invalid_arg` on invalid specs or unsupported/non-callable `op`.

```q
sp:.mlf.combine[.mlf.rolling_max[3; ()!()]; .mlf.rolling_min[3; ()!()]; `sub];
(.mlf._apply_lag_tfm[sp; 1; (enlist `y)!enlist 10 30 20 50 40f])`values
/ -> 0n 0n 0n 20 30f
```

### `.mlf.lookup_lag[partition_by]`

Constructs a partitioned occurrence-lookup lag transform matching `mlforecast.lag_transforms.LookupLag`. Within each series, returns the target observed `lag` occurrences earlier in the same `partition_by` bucket (`0n` for unseen buckets or buckets with fewer than `lag` prior occurrences).

- **Arguments**: `partition_by` — non-empty symbol atom, non-empty symbol list, or single-key dictionary `` (enlist `partition_by)!enlist cols `` (deduplicated preserving order).
- **Returns**: specification dictionary `` `kind`partition_by!(`lookup_lag; cols) ``.
- **Errors**: `invalid_arg` if `partition_by` is omitted, empty, null, or malformed. At batch/update time, missing partition columns in `ctx` or `fctx` signal `invalid_arg`.

```q
ctx:`y`X!(10 20 30 40f; (enlist `p)!enlist `A`B`A`B);
b:.mlf._apply_lag_tfm[.mlf.lookup_lag `p; 1; ctx];
u:.mlf._update_lag_tfm[.mlf.lookup_lag `p; b`state; 50f; (enlist `X)!enlist (enlist `p)!enlist `A];
(b`values; u`value)
/ -> (0n 0n 10 20f; 30f)
```

### `.mlf.feature_name[spec;lag]`

Returns the canonical `mlforecast` feature column symbol for `spec` evaluated at `lag`.

- **Arguments**: `spec` (valid lag-transform spec dictionary), `lag` (positive integer).
- **Returns**: symbol atom matching `mlforecast` naming (for example `` `rolling_mean_lag7_window_size28 `` or `` `partby_p1__p2_lookup_lag1 ``).
- **Errors**: `invalid_arg` on invalid `spec`, non-positive `lag`, or `Offset` with `lag + n < 1`.

```q
.mlf.feature_name[.mlf.rolling_mean[7; ()!()]; 1]
/ -> `rolling_mean_lag1_window_size7
```

### `.mlf.differences[lags]`

Constructs a per-series differencing target-transform spec matching `mlforecast.target_transforms.Differences`, wrapping `.fc.diff`.

- **Arguments**: `lags` — positive integer atom or non-empty list of positive integers applied left to right.
- **Returns**: core transform step dictionary `` `step`scope`lags!(`diff; `local; ls) ``.
- **Errors**: `invalid_arg` on empty, null, or non-positive `lags`. At preprocess/fit time, signals `invalid_arg` if any series has length `< sum lags`.

```q
(.mlf.differences 1 4)`step
/ -> `diff
```

### `.mlf.local_standard[opts]`

Constructs a per-series z-score scaler matching `mlforecast.target_transforms.LocalStandardScaler`, wrapping `.fc.standard`.

- **Arguments**: `opts` (`::` via `.mlf.local_standard[]`, `()!()`, or dictionary accepting optional boolean `skipna`, default `0b`).
- **Returns**: core transform step dictionary `` `step`scope`skipna!(`standard; `local; bool) ``.
- **Errors**: `invalid_arg` on unknown `opts` keys or non-boolean `skipna`.

```q
(.mlf.local_standard[])`step
/ -> `standard
```

### `.mlf.local_minmax[opts]`

Constructs a per-series `[0, 1]` min-max scaler matching `mlforecast.target_transforms.LocalMinMaxScaler`, wrapping `.fc.minmax`.

- **Arguments**: `opts` (`::` via `.mlf.local_minmax[]`, `()!()`, or dictionary accepting optional boolean `skipna`, default `0b`).
- **Returns**: core transform step dictionary `` `step`scope`skipna!(`minmax; `local; bool) ``.
- **Errors**: `invalid_arg` on unknown `opts` keys or non-boolean `skipna`.

```q
(.mlf.local_minmax[])`step
/ -> `minmax
```

### `.mlf.local_robust[opts]`

Constructs a per-series median-centered robust scaler matching `mlforecast.target_transforms.LocalRobustScaler`, wrapping `.fc.robust`.

- **Arguments**: `opts` — `::` via `.mlf.local_robust[]` (default `` scale:`iqr ``), symbol atom shorthand (`` `iqr `` or `` `mad ``), or dictionary accepting `scale` (`` `iqr `` or `` `mad ``) and optional boolean `skipna` (default `0b`).
- **Returns**: core transform step dictionary `` `step`scope`scale`skipna!(`robust; `local; scale; bool) ``.
- **Errors**: `invalid_arg` on unknown `scale`, unknown `opts` keys, or non-boolean `skipna`.

```q
(.mlf.local_robust[`mad])`scale
/ -> `mad
```

### `.mlf.global_transform[fit;transform;inverse]`

Constructs a pooled target-transform spec matching `mlforecast.target_transforms.GlobalSklearnTransformer`, wrapping `.fc.global`. Fits once over the concatenated target column across all series and reuses the stored state during updates and inverse transforms.

- **Arguments**:
  - `fit`: unary callable `{[y] state}` over the pooled float target vector
  - `transform`: binary callable `{[state;y] y_transformed}`
  - `inverse`: binary callable `{[state;y] y_original}`
- **Returns**: core transform step dictionary `` `step`scope`fit`transform`inverse!(`global; `global; fit; transform; inverse) ``.
- **Errors**: `invalid_arg` if any argument is not callable.

```q
gt:.mlf.global_transform[{[y] `m`s!(avg y; dev y)}; {[st;y] (y-st`m)%st`s}; {[st;y] (st`m)+y*st`s}];
gt`step
/ -> `global
```

### `.mlf.forecaster[models;opts]`

Constructs a forecaster specification dictionary matching `mlforecast.MLForecast(...)`.

- **Arguments**:
  - `models`: estimator spec list, symbol-keyed dictionary of estimator specs, or empty `()`
  - `opts`: dictionary accepting optional keys:
    - `freq`: positive timespan, positive long, or `` `month`quarter`year `` (if omitted, inferred from `time_col` at preprocess time)
    - `lags`: positive integer atom or list of positive integers (deduplicated preserving order)
    - `lag_transforms`: dictionary mapping positive integer lag -> single lag-transform spec or list of specs
    - `date_features`: symbol atom, symbol/pair list (known calendar symbols or `(`name; fn)` pairs), or dictionary `name -> fn`. Supported builtins: `` `year`month`day`dayofweek`day_of_week`weekday`dayofyear`day_of_year`quarter`week`weekofyear`daysinmonth`hour`minute`second`is_month_start`is_month_end`is_quarter_start`is_quarter_end`is_year_start`is_year_end ``
    - `target_transforms`: single core transform step or list of steps applied left to right and inverted right to left
    - `static_features`: symbol atom, symbol list, or empty symbol list (`` 0#` `` / `()`)
    - `drop_auxiliary_columns`: boolean (default `1b`), drops `LookupLag` `partition_by` columns from `features` order while keeping them in the preprocessed table
- **Returns**: specification dictionary with keys `` `models`freq`lags`lag_transforms`date_features`target_transforms`static_features`drop_auxiliary_columns ``.
- **Errors**: `invalid_arg` on invalid `models`, unknown `opts` keys, invalid `freq`, non-positive `lags`, invalid lag/target transform specs, or unknown date features.

```q
fc:.mlf.forecaster[(); `freq`lags`date_features!(1D00:00:00; 1 7; `dayofweek`month)];
fc`lags
/ -> 1 7
```

### `.mlf.preprocess[fc;t;opts]`

Builds the supervised-learning training table for forecaster `fc` on long-format panel table `t`, matching `MLForecast.preprocess`. Applies `target_transforms` left to right via `.fc.tfm_fit_transform`, validates static features for constancy over time, evaluates lags and lag transforms per series (skipping leading `0n` prefixes from differencing), filters null rows, computes date features, and preserves input row order.

- **Arguments**:
  - `fc`: forecaster dictionary from `.mlf.forecaster`
  - `t`: non-empty unkeyed table with `id_col`, `time_col`, numeric non-null `target_col`, and any exogenous or `LookupLag` partition columns
  - `opts`: dictionary accepting optional keys:
    - `dropna`: boolean (default `1b`); drops rows with any null lag/lag-transform feature. Rows with null transformed target (for example from `Differences`) are always dropped
    - `keep_last_n`: positive integer or null; slices stored per-series `history` tails to the last `keep_last_n` observations (default: inferred from bounded transforms when all transforms are bounded, otherwise `0N`)
    - `static_features`: overrides `` fc`static_features ``; if omitted on both `fc` and `opts`, every column except `id_col`, `time_col`, `target_col`, and `LookupLag` partition columns is checked as static
    - `id_col`, `time_col`, `target_col`: column names (defaults `` `id`ds`y ``)
    - `return_state`: boolean (default `0b`); when `1b`, returns the full preprocessing state dictionary instead of only the table
- **Returns**:
  - When `return_state:0b` (default): unkeyed preprocessed table with original columns (transformed `target_col`), new lag/lag-transform columns, and new date feature columns (existing columns in `t` with the same name are preserved untouched).
  - When `return_state:1b`: dictionary with keys `` `data`features`static_features`target_tf`lag_states`history`ids`last_ds`keep_last_n`dropped_ids`id_col`time_col`target_col ``.
- **Errors**: `invalid_arg` on invalid `fc`/`t`/`opts`, null values in input `target_col`, duplicate `(id, ds)`, changing or missing static features, missing `LookupLag` partition columns, duplicate feature names produced by distinct lag-transform specs, non-positive `keep_last_n`, series shorter than `sum lags` for `Differences`, or calendar date features on integer timestamps.

```q
t:([] id:5#`a; ds:2020.01.01+til 5; y:10 12 15 19 24f; st:5#100f);
fc:.mlf.forecaster[();
  `freq`lags`lag_transforms`date_features`target_transforms!(
    1D00:00:00; enlist 1; (enlist 1)!enlist enlist .mlf.rolling_mean[2; ()!()];
    `dayofweek`daysinmonth; enlist .mlf.differences 1)];
pp:.mlf.preprocess[fc; t; `static_features`dropna!(enlist `st; 1b)];
(cols pp; pp`y; pp`lag1)
/ -> (`id`ds`y`st`lag1`rolling_mean_lag1_window_size2`dayofweek`daysinmonth; 4 5f; 3 4f)
```

## Prophet (`.prophet`, preview)

The package supports model specification, trend evaluation, seasonality, holiday and regressor features, the log posterior with its analytic gradient, MAP fitting, and deterministic prediction. Prediction returns the point forecast and its components; interval columns (`yhat_lower`, `yhat_upper`) are not produced yet, whatever `uncertainty_samples` is. Fitting needs qstats (`.opt.lbfgs`, `.opt.newton`).

All functions below live in the `.prophet` namespace loaded by `prophet/q/load.q` (after `q/load.q`) or ``use`qforecast.prophet``. When building logistic input tables with a `floor` column, use `` flip `ds`y`cap`floor!(...) `` or functional update `` ![t; (); 0b; (enlist `floor)!enlist ...] `` because `floor` is a q keyword.

### `.prophet.model[opts]`

Constructs a validated Prophet model specification dictionary matching `prophet.Prophet(...)` (`prophet` 1.6.0).

- **Arguments**: `opts` dictionary accepting optional keys:
  - `growth`: `` `linear `` (default), `` `logistic ``, or `` `flat ``
  - `changepoints`: `(::)` (default) or date/timestamp atom/vector without nulls; overrides `n_changepoints` to `count changepoints`
  - `n_changepoints`: non-negative integer (default `25`)
  - `changepoint_range`: float in `[0, 1]` (default `0.8`) or 2-element `(start; end)` date/timestamp pair with `start < end`
  - `yearly_seasonality`, `weekly_seasonality`, `daily_seasonality`: `` `auto `` (default), boolean, or non-negative integer Fourier order
  - `holidays`: `(::)` (default) or unkeyed table with `holiday` and `ds` (plus optional `lower_window`/`upper_window` both present with `lower_window <= 0` and `upper_window >= 0`, and optional positive `prior_scale`)
  - `seasonality_mode`: `` `additive `` (default) or `` `multiplicative ``
  - `holidays_mode`: `` `additive `` or `` `multiplicative `` (defaults to `seasonality_mode`)
  - `seasonality_prior_scale`, `holidays_prior_scale`, `changepoint_prior_scale`: positive finite floats (defaults `10f`, `10f`, `0.05`)
  - `mcmc_samples`: `0` (default; any non-zero value signals `invalid_arg`)
  - `interval_width`: finite float strictly in `(0, 1)` (default `0.8`)
  - `uncertainty_samples`: non-negative integer or `0b` (default `1000`)
  - `scaling`: `` `absmax `` (default) or `` `minmax ``
- **Returns**: model specification dictionary carrying all option fields plus initialized state slots (`start`, `t_scale`, `y_min`, `y_scale`, `logistic_floor`, `changepoints_t`, `seasonalities`, `extra_regressors`, `train_holiday_names`, `train_component_cols`, `component_cols`, `component_modes`, `history`, `params`).
- **Errors**: `invalid_arg` on unknown keys (including `stan_backend`), non-zero `mcmc_samples`, out-of-range parameters, invalid `changepoint_range`, or malformed `holidays` tables (including reserved names or names containing `"_delim_"`).

```q
m:.prophet.model[`growth`scaling`n_changepoints!(`linear; `minmax; 10)];
m`growth`scaling`n_changepoints
/ -> (`linear; `minmax; 10)
```

### `.prophet.piecewise_linear[t;deltas;k;m;changepoints_t]`

Evaluates Prophet's piecewise-linear trend `(k + A delta) * t + (m + A gamma)` with `gamma = -changepoints_t * deltas`, matching `Prophet.piecewise_linear`.

- **Arguments**: `t` (non-empty numeric vector of scaled times), `deltas` (numeric vector of slope changes, may be empty `0#0f`), `k` (finite numeric initial slope), `m` (finite numeric initial offset), `changepoints_t` (numeric vector of scaled changepoint times matching `count deltas`).
- **Returns**: float vector of length `count t`.
- **Errors**: `invalid_arg` on empty/non-numeric `t`, non-finite `k`/`m`/`deltas`/`changepoints_t`, or length mismatch between `deltas` and `changepoints_t`.

```q
.prophet.piecewise_linear[0 0.5 1f; enlist 1f; 2f; 1f; enlist 0.5]
/ -> 1 2 3.5
```

### `.prophet.piecewise_logistic[t;cap;deltas;k;m;changepoints_t]`

Evaluates Prophet's piecewise-logistic saturating growth curve `cap / (1 + exp(-k_t * (t - m_t)))` with recursive continuity offsets `gamma_j = (s_j - m - sum_{i<j} gamma_i) * (1 - k_cum[j] / k_cum[j + 1])`, matching `Prophet.piecewise_logistic`.

- **Arguments**: `t` (non-empty numeric vector), `cap` (finite numeric scalar or vector matching `count t`), `deltas` (numeric vector of rate changes), `k` (finite initial rate), `m` (finite initial offset), `changepoints_t` (numeric vector matching `count deltas`).
- **Returns**: float vector of length `count t`.
- **Errors**: `invalid_arg` on empty/non-numeric `t`, mismatched/non-finite `cap`, non-finite `k`/`m`/`deltas`/`changepoints_t`, or length mismatch between `deltas` and `changepoints_t`.

```q
.prophet.piecewise_logistic[0 0.5 1f; 10 10 10f; 0#0f; 2f; 0.5; 0#0f]
/ -> 2.689414 5 7.310586
```

### `.prophet.flat_trend[t;m]`

Evaluates Prophet's constant trend `m` across every entry of `t`, matching `Prophet.flat_trend`.

- **Arguments**: `t` (non-empty numeric vector), `m` (finite numeric scalar).
- **Returns**: float vector `(count t)#float$m`.
- **Errors**: `invalid_arg` on empty/non-numeric `t` or non-finite `m`.

```q
.prophet.flat_trend[0 0.5 1f; 4f]
/ -> 4 4 4f
```

### `.prophet.predict_trend[fm;future]`

Evaluates the unscaled trend curve `trend_scaled * y_scale + floor` for a model carrying fitted trend parameters (`params` keys `k`, `m`, `delta`) on a future table, matching `Prophet.predict_trend`.

- **Arguments**:
  - `fm`: model dictionary with initialized scales (`start`, `t_scale`, `y_scale`, `changepoints_t`) and `params` containing `k`, `m`, and `delta` (scalars or posterior sample lists, averaged across samples).
  - `future`: non-empty unkeyed table. If already prepared by `.prophet._setup` (containing `t`, `floor`, and `cap_scaled` for logistic growth), those columns are used directly; otherwise `.prophet._setup[fm; future; 0b]` is applied automatically to `ds` (plus `cap` and, when `logistic_floor` is `1b`, `floor`). Output aligns to `future`'s original row order even when `ds` is unsorted.
- **Returns**: float vector of length `count future` on the original `y` scale.
- **Errors**: `invalid_arg` on malformed `fm`, missing `params`, empty/invalid `future`, missing `cap`/`floor` for logistic growth, non-positive `cap_scaled`, or `cap <= floor`. (Note: `.prophet._setup[m; t; 1b]` drops null-`y` rows before scaling and requires at least 2 non-null rows; `.prophet._changepoints` sorts explicit `changepoints` chronologically.)

```q
t:([] ds:2020.01.01+til 10; y:10f+2f*til 10);
sr:.prophet._setup[.prophet.model[(enlist `n_changepoints)!enlist 3]; t; 1b];
fm:.prophet._changepoints[sr`model];
ig:.prophet._init_growth[fm; sr`df];
fm[`params]:`k`m`delta!(ig`k; ig`m; (count fm`changepoints_t)#0f);
.prophet.predict_trend[fm; ([] ds:2020.01.11 2020.01.12)]
/ -> 30 32f
```

### `.prophet.fourier_series[t;period;order]`

Generates Prophet's Fourier seasonality design matrix over dates or timestamps measured in days since the Unix epoch (`1970-01-01`), matching `Prophet.fourier_series`.

- **Arguments**:
  - `t`: non-empty date (`14h`) or timestamp (`12h`) vector without nulls.
  - `period`: positive finite numeric period in days (for example `365.25` for yearly, `7f` for weekly, `1f` for daily, `30.5` for monthly).
  - `order`: positive integer Fourier order (`>= 1`).
- **Returns**: row-major `(count t) x (2 * order)` float matrix with columns alternating `sin(2 * pi * k * days / period)` and `cos(2 * pi * k * days / period)` for `k = 1..order`.
- **Errors**: `invalid_arg` on empty/non-temporal/null `t`, non-positive or non-finite `period`, or non-positive/non-integer `order`.

```q
f:.prophet.fourier_series[2020.01.01+til 5; 7f; 3];
(count f; count first f)
/ -> 5 6
```

### `.prophet.add_seasonality[m;name;period;fourier_order;opts]`

Registers a custom or overridden seasonality component on an unfitted Prophet model dictionary, matching `Prophet.add_seasonality`.

- **Arguments**:
  - `m`: unfitted Prophet model dictionary (`(::)~m`history`).
  - `name`: non-empty symbol or string component name. Built-in names (`daily`, `weekly`, `yearly`) overwrite the built-in entry and suppress automatic seasonality selection when left on `` `auto ``; repeating a custom name overwrites its entry.
  - `period`: positive finite numeric period in days.
  - `fourier_order`: positive integer Fourier order (`>= 1`).
  - `opts`: dictionary accepting optional keys:
    - `prior_scale`: positive finite float (defaults to `m`seasonality_prior_scale`).
    - `mode`: `` `additive `` or `` `multiplicative `` (defaults to `m`seasonality_mode`).
    - `condition_name`: `(::)` (default) or non-empty symbol/string naming a boolean column required in training and future tables to mask the seasonality.
- **Returns**: updated model dictionary with `m[`seasonalities; `$name]` populated (`period`, `fourier_order`, `prior_scale`, `mode`, `condition_name`).
- **Errors**: `invalid_arg` on fitted `m`, invalid/unknown options, reserved `name` (other than `daily`, `weekly`, `yearly`), `name` containing `"_delim_"`, `name` colliding with a holiday or added regressor, invalid/colliding `condition_name`, or non-positive `period`/`fourier_order`/`prior_scale`.

```q
m:.prophet.model[()!()];
m:.prophet.add_seasonality[m; `monthly; 30.5; 2; `prior_scale`mode`condition_name!(6f; `multiplicative; `active)];
(m[`seasonalities; `monthly])`period`fourier_order`mode`condition_name
/ -> (30.5; 2; `multiplicative; `active)
```

### `.prophet.add_regressor[m;name;opts]`

Registers an external regressor column on an unfitted Prophet model dictionary, matching `Prophet.add_regressor`.

- **Arguments**:
  - `m`: unfitted Prophet model dictionary (`(::)~m`history`).
  - `name`: non-empty symbol or string column name required in both training and future tables.
  - `opts`: dictionary accepting optional keys:
    - `prior_scale`: positive finite float (defaults to `m`holidays_prior_scale`).
    - `standardize`: `` `auto `` (default; standardizes using sample standard deviation unless the column is binary `{0, 1}` or constant), `1b`, or `0b`.
    - `mode`: `` `additive `` or `` `multiplicative `` (defaults to `m`seasonality_mode`).
- **Returns**: updated model dictionary with `m[`extra_regressors; `$name]` populated (`prior_scale`, `standardize`, `mu`, `std`, `mode`).
- **Errors**: `invalid_arg` on fitted `m`, invalid/unknown options, reserved `name`, `name` containing `"_delim_"`, `name` colliding with a holiday or seasonality, non-positive `prior_scale`, or invalid `standardize`/`mode`.

```q
m:.prophet.model[()!()];
m:.prophet.add_regressor[m; `x1; `prior_scale`standardize`mode!(4f; `auto; `additive)];
(m[`extra_regressors; `x1])`prior_scale`standardize`mode
/ -> (4f; `auto; `additive)
```

### `.prophet.logpost[data;par]`

Evaluates Prophet's Stan log posterior `lp__` (matching `CmdStanModel(prophet_model.bin).log_prob(params, data, jacobian=False, sig_figs=17)` with data-only normalizing constants dropped) across linear (`trend_indicator=0`), logistic (`trend_indicator=1`), and flat (`trend_indicator=2`) growth models.

- **Arguments**:
  - `data`: Stan data dictionary (typically produced by `.prophet._data[m; t]`) containing `T` (positive int), `S` (non-negative int), `K` (positive int), `tau` (positive float), `trend_indicator` (`0`, `1`, or `2`), `y` (`T`-float), `t` (`T`-float), `cap` (`T`-float), `t_change` (`S`-float), `X` (`T x K` float matrix), `sigmas` (`K` positive floats), `s_a` (`K`-float additive mask), and `s_m` (`K`-float multiplicative mask). Optional cached `A`, `X_sa`, and `X_sm` matrices are reused when present.
  - `par`: parameter dictionary on the natural (constrained) scale with keys `k` (finite scalar), `m` (finite scalar), `delta` (`S`-float vector), `sigma_obs` (strictly positive finite scalar), and `beta` (`K`-float vector).
- **Returns**: float scalar (`-9h`) log posterior value `lp__`.
- **Errors**: `invalid_arg` on missing or malformed `data`/`par` keys, `sigma_obs <= 0` or non-finite parameters, invalid `trend_indicator`, non-positive `tau` or `sigmas`, dimension mismatches, or a zero logistic segment growth rate.

```q
t:([] ds:2020.01.01+til 10; y:10f+2f*til 10);
d:.prophet._data[.prophet.model[(enlist `n_changepoints)!enlist 3]; t];
p:.prophet._init_par[d`model; d];
.prophet.logpost[d; p]
/ -> -2.010816
```

### `.prophet.logpost_grad[data;par]`

Computes the exact closed-form analytic gradient of `.prophet.logpost[data; par]` with respect to the natural (constrained) parameters `k`, `m`, `delta`, `sigma_obs`, and `beta`, including the reverse-mode adjoint through the piecewise-logistic continuity offsets `gamma`.

- **Arguments**: identical to `.prophet.logpost[data; par]`.
- **Returns**: dictionary `` `k`m`delta`sigma_obs`beta!(g_k; g_m; g_delta; g_sigma_obs; g_beta) `` with scalar float partials for `k`, `m`, and `sigma_obs`, an `S`-float vector for `delta` (using subgradient `0` at `delta = 0`, matching Stan's autodiff of `fabs`), and a `K`-float vector for `beta`. Multiply `g_sigma_obs` by `par`sigma_obs` to obtain the unconstrained-scale gradient with respect to `log(sigma_obs)` reported by Stan `log_prob`.
- **Errors**: same `invalid_arg` checks as `.prophet.logpost`.

```q
t:([] ds:2020.01.01+til 10; y:10f+2f*til 10);
d:.prophet._data[.prophet.model[(enlist `n_changepoints)!enlist 3]; t];
p:.prophet._init_par[d`model; d];
g:.prophet.logpost_grad[d; p];
(key g; g`sigma_obs)
/ -> (`k`m`delta`sigma_obs`beta; -14f)
```

### `.prophet.fit[m;t;opts]`

Fits a model by maximum a posteriori estimation of the Stan objective that `.prophet.logpost` evaluates, and returns the model dictionary with the fitted state.

- **Arguments**:
  - `m`: unfitted model from `.prophet.model` (with any `add_seasonality` / `add_regressor` calls applied).
  - `t`: unkeyed table with `ds` and numeric `y` (plus `cap` for logistic growth, optional `floor`, and every regressor and condition column the model uses). Rows with null `y` are kept for prediction dates only; at least 2 non-null `y` are required.
  - `opts`: dictionary with optional keys `algorithm` (`` `LBFGS `` or `` `Newton ``; default `` `Newton `` under 100 non-null rows and `` `LBFGS `` otherwise, as Prophet's Stan backend chooses), `iter` (positive integer iteration cap, default `10000`), and `init` (dictionary of any of `k`, `m`, `delta`, `sigma_obs`, `beta` that replaces Prophet's initial values, for example a previous fit's `params` as a warm start).
- **Returns**: the model dictionary with `params` (`k`, `m`, `delta`, `sigma_obs`, `beta` on the natural scale), `lp` (log posterior at `params`), `opt` (dictionary `algorithm`, `iterations`, `gradient_norm`, `reason`), `history` (the non-null rows, scaled), `history_dates` (every `ds` of `t`, ascending), `y_scale`, and the other fields `.prophet.model` lists.
- **Behaviour**: the optimiser minimises the negative log posterior over `k`, `m`, `delta`, `log sigma_obs`, `beta`. The Laplace prior on `delta` is smoothed as `sqrt(delta^2 + e^2)` for `e` from `1e-1` down to `1e-9`, each level starting at the previous solution; `lp` is evaluated on the exact objective, and the fit never returns a point with a lower `lp` than its start. The `gradient_norm` entry of `opt` is the largest absolute gradient of the smoothed objective at the stage where the optimiser stopped. `iter` caps the total iterations over all stages. `opt.reason` is `converged` when the last smoothing level converged, `maximum iterations reached at smoothing stage K of 5` when the cap ended the fit at stage `K` (the fit is then an intermediate point of the continuation, not an optimum), `solver failed: ...` when the optimiser reported a failure or the objective was not finite, and `constant series` when the optimiser was skipped. A series with constant `y` and `` `linear `` or `` `flat `` growth skips the optimiser and returns the initial parameters with `sigma_obs = 1e-9`; with no changepoints the placeholder `delta` stays `0`. On the reference fixture series (`test/reference/prophet_fit.json`) the fit is compared with Prophet's fit in `test/tieout/test_prophet_fit.q`; that test states the tolerances and the cases that exceed them.
- **Errors**: `invalid_arg` on unknown options, an unknown `algorithm`, a non-positive `iter`, invalid `init` keys or values (`sigma_obs <= 0`, wrong `delta` or `beta` length), or fewer than 2 non-null `y`. Without qstats loaded it raises `qforecast needs qstats names: ...` followed by the missing names.

```q
t:([] ds:2021.01.01+til 12; y:5 7 6 9 8 10 11 10 12 14 12 15f);
fm:.prophet.fit[.prophet.model[`uncertainty_samples`n_changepoints!(0;2)]; t; ()!()];
(fm`opt)`algorithm
/ -> `Newton
```

### `.prophet.make_future[fm;n;opts]`

Builds the table of dates to forecast, matching `Prophet.make_future_dataframe`.

- **Arguments**: `fm` a fitted model; `n` non-negative integer number of periods; `opts` with optional keys `freq` (positive timespan step, default `1D00:00:00`, whole days when `ds` are dates; or `` `month `` for month starts, keeping any time of day) and `include_history` (boolean, default `1b`; history dates include rows whose `y` was null).
- **Returns**: unkeyed table with column `ds` of the history type: the history dates when `include_history` is true followed by `n` dates after the last one.
- **Errors**: `invalid_arg` when the model is not fitted, `n` is negative, `freq` is not a positive timespan or `` `month ``, or a date model gets a step that is not whole days.

```q
.prophet.make_future[fm; 2; `freq`include_history!(2D00:00:00; 0b)]
/ -> ([] ds:2021.01.14 2021.01.16)
```

### `.prophet.predict[fm;df;opts]`

Evaluates the fitted model on the dates in `df`, matching `Prophet.predict` with `uncertainty_samples` 0.

- Pass a fitted `fm` and an unkeyed `df` with `ds` plus the capacity, floor, regressors and conditions the model uses. Leave `opts` empty or set `uncertainty_samples` to zero to score a model saved with sampling enabled.
- **Returns**: unkeyed table in ascending `ds` order with columns `ds`, `trend`, `cap` (when `df` has it), `floor` (for logistic models with a floor), one column per seasonal, holiday and regressor component (including `additive_terms` and `multiplicative_terms`) and `yhat = trend * (1 + multiplicative_terms) + additive_terms`.
- An unfitted model, empty `df`, missing input column or unsupported option signals `invalid_arg`.

```q
fut:.prophet.make_future[fm; 3; ()!()];
fc:.prophet.predict[fm; fut; ()!()];
(count fc; cols fc)
/ -> (15; `ds`trend`additive_terms`multiplicative_terms`yhat)
```

### `.prophet.predict_components[fm;df]`

Returns only the component columns of `.prophet.predict` (`additive_terms`, `multiplicative_terms`, and every seasonal, holiday and regressor component), one row per `df` row in ascending `ds` order.

- **Arguments and errors**: as `.prophet.predict` without `opts`.

```q
cols .prophet.predict_components[fm; fut]
/ -> `additive_terms`multiplicative_terms
```

### `.prophet.regressor_coefficients[fm]`

Pass a fitted MAP model with extra regressors. The result is an unkeyed table with
one row per regressor in registration order. It contains symbol columns
`regressor` and `regressor_mode` and float columns `center`, `coef_lower`,
`coef` and `coef_upper`. The three coefficient columns coincide for a MAP fit.
An additive coefficient gives the change in the target per unit of input.
Multiply a multiplicative coefficient by the trend to get that change.
An unfitted model or a model without regressors signals `invalid_arg`.

```q
t:([] ds:2021.01.01+til 12; y:5 7 6 9 8 10 11 10 12 14 12 15f; temp:12 11 12 13 14 15 13 18 17 16 13 12f);
m:.prophet.add_regressor[.prophet.model[`n_changepoints`uncertainty_samples!(0;0)];`temp;()!()];
fm:.prophet.fit[m;t;()!()];
.prophet.regressor_coefficients fm
```

### `.prophet.warm_start_params[fm]`

Pass a fitted MAP model to get the `init` dictionary for another fit. It contains
float atoms `k`, `m` and `sigma_obs` and float vectors `delta` and `beta`.
An unfitted model signals `invalid_arg`. Keep the same changepoint count and
feature order when reusing the parameters.

```q
p:.prophet.warm_start_params fm
.prophet.fit[m;t;(enlist `init)!enlist p]
```

### `.prophet.to_json[fm]`

Pass a fitted MAP model to get a character vector for Python Prophet's
`model_from_json` or q's `.prophet.from_json`. This includes the training
history and regressor statistics. The function restores the session display
precision after writing the numbers. An unfitted model signals `invalid_arg`.

```q
s:.prophet.to_json fm
```

### `.prophet.from_json[s]`

Pass a JSON character vector from Prophet 1.6.0 or `.prophet.to_json` to get
a fitted dictionary for prediction. The reader accepts missing training history,
calendar dates for changepoints, component tables and fit metadata. Predicting
still requires the time and target scales, scaled changepoints, MAP parameters
and the feature definitions used for training. Malformed JSON, missing required
fields and MCMC fits signal `invalid_arg`.

```q
saved:.prophet.from_json s
.prophet.predict[saved;([] ds:2021.01.13 2021.01.14;temp:18 11f);(enlist `uncertainty_samples)!enlist 0]
```

### `.prophet.spec[opts]`

Returns a `.fc.spec` dictionary for fitting one Prophet MAP model per series.
Pass the options of `.prophet.model` directly or supply an unfitted model under
`model` to include custom seasonalities and regressors. Either form accepts
`alias`, a symbol that names the forecast column and defaults to `prophet`.
The spec supports fitted values, deterministic forecasts and cross-validation
with or without refitting. Use the driver's conformal option for intervals.

Invalid model options, mixing `model` with constructor options, a fitted model
or a reserved alias signal `invalid_arg`. Fitting requires qstats and date or
timestamp series. Supply future regressor, condition and capacity columns in `X`.

```q
spec:.prophet.spec[`uncertainty_samples`n_changepoints!(0;2)];
panel:update id:`a from t;
.fc.forecast[spec;panel;3;()!()]
```
