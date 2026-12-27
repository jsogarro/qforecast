# Changelog

All notable changes to qforecast are documented in this file.

## [Unreleased]

### Added

- Data contract and time-major panel module (`q/panel.q`): `.fc.panel`, `.fc.unpanel`, `.fc.fill_gaps`, `.fc.id_time_grid`, `.fc.future_frame`, `.fc.freq_infer`, `.fc.step`, `.fc.to_ref_names`, and `.fc.from_ref_names`.
- Reference fixture generator (`test/reference/gen_core.py`, `test/reference/requirements.lock`, `test/reference/panel.json`), tie-out tests (`test/tieout/test_panel.q`), and unit tests (`test/unit/test_panel.q`).
- API reference (`docs/api-reference.md`), user guide (`docs/user-guide.md`), and runnable examples (`examples/run_examples.q`).

## [0.1.0] - 2026-12-26

### Added

- Core loader (`q/load.q`) and KDB-X / PeachQ module entry (`init.q`) exporting `.fc` and `.fcm`.
- `.fc.validate` and `.fc.require` dependency capability check.
- Package manifest (`qpkg.json`), `VERSION`, and `scripts/install.sh`.
- Test runner (`test/run_all.q`) supporting kdb+ 4.1 and PeachQ 0.94 with `test/peachq-known-gaps.txt` and JUnit XML output.
- Packaging test suites (`test/packaging/run.sh`, `test/packaging/run_peachq.sh`) and GitHub Actions CI workflow (`.github/workflows/ci.yml`).
