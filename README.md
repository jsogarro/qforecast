# qforecast

Native q time-series forecasting library for kdb+ 4.1 and PeachQ (`>= 0.94.20261210`).

## Namespaces

| Namespace | Entry | Surface |
|-----------|-------|---------|
| `.fc` | `q/load.q`, `init.q` | `.fc.validate`, `.fc.require`, `.fc.has`, `.fc.need`, `.fc.register`, `.fc.panel`, `.fc.unpanel`, `.fc.fill_gaps`, `.fc.id_time_grid`, `.fc.future_frame`, `.fc.freq_infer`, `.fc.step`, `.fc.to_ref_names`, `.fc.from_ref_names`, `.fc.spec`, `.fc.naive`, `.fc.seasonal_naive`, `.fc.fit`, `.fc.predict`, `.fc.forecast`, `.fc.fitted_values` |
| `.fcm` | `q/load.q`, `init.q` | Forecast metrics namespace |

## Installation

qforecast provides two entry points that define the same global namespaces (`.fc`, `.fcm`) and print nothing on load:

- `q/load.q` loads the core modules from its own directory via `\l` on kdb+ 4.1 and PeachQ.
- `init.q` is the KDB-X / PeachQ module entry (``use`qforecast``), exporting `.fc` and `.fcm`.

Dependencies are declared in `qpkg.json` (currently pinning `qstats` at commit `86b1179726d78f419f4a670bae05e3a879db701c`). `qpkg.json` is a repository-local manifest read by `scripts/install.sh` and `q/load.q`.

### Module path (PeachQ >= 0.94 / KDB-X)

Install `qforecast` and its pinned dependencies into a module directory and point `QPATH` at it:

```bash
sh scripts/install.sh --dir ~/q/mod
export QPATH="$HOME/q/mod"
```

```q
fc:use`qforecast
```

### Plain `\l` (kdb+ 4.1 and PeachQ)

Vendor the repository (for example as a git submodule) alongside `qstats`:

```q
\l lib/qstats/src/load.q
\l lib/qforecast/q/load.q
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
