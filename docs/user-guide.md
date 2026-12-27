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
