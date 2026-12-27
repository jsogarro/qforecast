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
