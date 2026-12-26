# Changelog

All notable changes to qforecast are documented in this file.

## [0.1.0] - 2026-12-26

### Added

- Core loader (`q/load.q`) and KDB-X / PeachQ module entry (`init.q`) exporting `.fc` and `.fcm`.
- `.fc.validate` and `.fc.require` dependency capability check.
- Package manifest (`qpkg.json`), `VERSION`, and `scripts/install.sh`.
- Test runner (`test/run_all.q`) supporting kdb+ 4.1 and PeachQ 0.94 with `test/peachq-known-gaps.txt` and JUnit XML output.
- Packaging test suites (`test/packaging/run.sh`, `test/packaging/run_peachq.sh`) and GitHub Actions CI workflow (`.github/workflows/ci.yml`).
