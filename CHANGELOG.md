# Changelog

All notable changes to qforecast are documented in this file.

## [Unreleased]

### Added

- `qforecast.sf` simple exponential smoothing family (`sf/q/ses.q`, updated `sf/q/load.q`): `.sf.ses`, `.sf.ses_opt`, `.sf.seasonal_es`, `.sf.seasonal_es_opt`, and `.sf._ses_opt_alpha` (golden-section one-step SSE search, native `ema` / `.fc._ema_panel`, `panel_fit`/`panel_predict`, in-sample fitted values, and conformal interval support).
- `qforecast.sf` SES reference fixtures (`test/reference/sf_ses.json`, updated `test/reference/gen_sf.py`), tie-out tests (`test/tieout/test_sf_ses.q`), unit tests (`test/unit/test_sf_ses.q`), and updated packaging checks for `sf/q/load.q` and ``use`qforecast.sf``.
- `qforecast.prophet` seasonality, holiday, and regressor features (`prophet/q/features.q`, updated `prophet/q/trend.q` and `prophet/q/load.q`): `.prophet.fourier_series`, `.prophet.add_seasonality`, `.prophet.add_regressor`, `.prophet._auto_seasonalities`, `.prophet._holiday_features`, and `.prophet._features` (with regressor standardization and condition-column validation in `.prophet._setup`).
- `qforecast.prophet` Wave P2 reference fixtures (`test/reference/prophet_features.json`, updated `test/reference/gen_prophet.py`), tie-out tests (`test/tieout/test_prophet_features.q`), unit tests (`test/unit/test_prophet_features.q`), and updated packaging checks for `prophet/q/load.q` and ``use`qforecast.prophet``.
- `qforecast.mlf` package (`mlf/init.q`, `mlf/q/load.q`, `mlf/q/lag_transforms.q`) implementing plain lags and all 19 lag transforms in batch (`.mlf._apply_lag_tfm`) and incremental update (`.mlf._update_lag_tfm`) form: `.mlf.lag`, `.mlf.rolling_mean`, `.mlf.rolling_std`, `.mlf.rolling_min`, `.mlf.rolling_max`, `.mlf.rolling_quantile`, `.mlf.seasonal_rolling_mean`, `.mlf.seasonal_rolling_std`, `.mlf.seasonal_rolling_min`, `.mlf.seasonal_rolling_max`, `.mlf.seasonal_rolling_quantile`, `.mlf.expanding_mean`, `.mlf.expanding_std`, `.mlf.expanding_min`, `.mlf.expanding_max`, `.mlf.expanding_quantile`, `.mlf.ewm`, `.mlf.offset`, `.mlf.combine`, `.mlf.lookup_lag`, and `.mlf.feature_name`.
- `qforecast.mlf` lag-transform reference fixtures (`test/reference/gen_mlf.py`, `test/reference/mlf_lagtfm.json`), tie-out tests (`test/tieout/test_mlf_lag_transforms.q`), unit tests (`test/unit/test_mlf_lag_transforms.q`), and packaging checks for `mlf/q/load.q` and ``use`qforecast.mlf``.

- `qforecast.prophet` package (`prophet/init.q`, `prophet/q/load.q`, `prophet/q/trend.q`) implementing Prophet model specification, scaling, changepoints, growth initialization, and trend curves: `.prophet.model`, `.prophet._setup`, `.prophet._changepoints`, `.prophet._init_growth`, `.prophet.piecewise_linear`, `.prophet.piecewise_logistic`, `.prophet.flat_trend`, and `.prophet.predict_trend`.
- `qforecast.prophet` Wave P1 reference fixtures (`test/reference/gen_prophet.py`, `test/reference/prophet_trend.json`, updated `test/reference/requirements.lock`), tie-out tests (`test/tieout/test_prophet_trend.q`), unit tests (`test/unit/test_prophet_trend.q`), and packaging checks for `prophet/q/load.q` and ``use`qforecast.prophet``.
- `qforecast.hts` single-level reconciliation methods and driver (`hts/q/single_level.q`, `hts/q/reconcile.q`): `.hts.bottom_up`, `.hts.top_down` (`forecast_proportions`, `average_proportions`, `proportion_averages`), `.hts.middle_out`, and `.hts.reconcile`.
- `qforecast.hts` single-level reference fixtures (`test/reference/hts_single.json`, updated `test/reference/gen_hts.py`), tie-out tests (`test/tieout/test_hts_single.q`), unit tests (`test/unit/test_hts_single.q`), and updated packaging checks for `hts/q/load.q` and ``use`qforecast.hts``.
- `qforecast.hts` package (`hts/init.q`, `hts/q/load.q`, `hts/q/aggregate.q`) implementing hierarchical and grouped aggregation and compact summing structures: `.hts.aggregate`, `.hts.smatrix`, `.hts.from_dense`, `.hts.is_strictly_hierarchical`, `.hts._sum_up`, and `.hts._sum_down_t`.
- `qforecast.hts` aggregation reference fixtures (`test/reference/gen_hts.py`, `test/reference/hts_aggregate.json`, updated `test/reference/requirements.lock`), tie-out tests (`test/tieout/test_hts_aggregate.q`), unit tests (`test/unit/test_hts_aggregate.q`), and packaging checks for `hts/q/load.q` and ``use`qforecast.hts``.
- Simulation, scale, and benchmark layer (`q/scale.q`, `benchmarks/run.q`, `benchmarks/run.py`): `.fc.simulate` with `sample` hooks on `.fc.naive` and `.fc.seasonal_naive`, seeded normal/bootstrap sampling and deterministic `draws` replay; chunked `peach` execution (`chunk`) across `.fc.fit`, `.fc.predict`, `.fc.forecast`, `.fc.cross_validation`, and `.fc.simulate`; splayed and partitioned table support with `id_range`/`ids` selection in `.fc.panel`; and q/Python benchmark harnesses for `N = 1e3, 1e4, 1e5`.
- Simulation reference fixtures (`test/reference/simulate.json`, updated `test/reference/gen_core.py`), tie-out and moment tests (`test/tieout/test_simulate.q`), and scale/disk unit tests (`test/unit/test_scale.q`).
- Target transforms, pipeline, and exogenous feature engineering (`q/transform.q`, `q/features.q`): `.fc.log`, `.fc.diff`, `.fc.standard`, `.fc.minmax`, `.fc.robust`, `.fc.global`, `.fc.tfm_fit_transform`, `.fc.tfm_inverse`, `.fc.tfm_update`, `.fc.pipeline`, `.fc.fourier`, `.fc.trend`, `.fc.time_features`, `.fc.future_exog_to_historic`, and `.fc.features`.
- `qforecast.sf` package (`sf/init.q`, `sf/q/load.q`, `sf/q/baseline.q`) implementing baseline models and analytic normal intervals: `.sf.naive`, `.sf.seasonal_naive`, `.sf.rwd`, `.sf.historic_average`, `.sf.window_average`, `.sf.seasonal_window_average`, `.sf.constant`, `.sf.zero`, `.sf.nan`, `.sf._sigma`, and `.sf._normal_intervals` (all with `panel_fit`/`panel_predict`).
- `qforecast.sf` baseline reference fixtures (`test/reference/gen_sf.py`, `test/reference/sf_baseline.json`), tie-out tests and fitted-unsupported guard (`test/tieout/test_sf_baseline.q`), unit tests (`test/unit/test_sf_baseline.q`), and packaging checks for `sf/q/load.q` and ``use`qforecast.sf``.
- Conformal prediction intervals module (`q/conformal.q`): `.fc.conformal`, `.fc._quantile`, `.fc._conformity_scores`, `.fc._conformal_distribution`, and `.fc._conformal_error`, wired into `.fc.fit`, `.fc.predict`, `.fc.forecast`, and `.fc.cross_validation` via `opts`intervals`.
- Conformal prediction reference fixtures (`test/reference/conformal.json`, updated `test/reference/gen_core.py`), tie-out tests (`test/tieout/test_conformal.q`), and unit/guard tests (`test/unit/test_conformal.q`).
- Temporal cross-validation and backtesting module (`q/cv.q`): `.fc.cv_splits` (end-anchored expanding/sliding and start-anchored `initial` splits), `.fc.cross_validation` (`refit` boolean/integer scheduling, `forward` state propagation, exogenous slicing, fallback, `level`, `fitted`, `threads`), and `.fc.cv_fitted_values`.
- Cross-validation reference fixtures (`test/reference/cv.json`, updated `test/reference/gen_core.py` and `test/reference/requirements.lock`), tie-out tests (`test/tieout/test_cv.q`), and unit tests (`test/unit/test_cv.q`).
- Model contract, capability registry, built-in baselines, and many-series driver (`q/model.q`, `q/require.q`): `.fc.spec`, `.fc.fit`, `.fc.predict`, `.fc.forecast`, `.fc.fitted_values`, `.fc.naive`, `.fc.seasonal_naive`, `.fc.has`, `.fc.need`, `.fc.register`, and `.fc._ema_panel`.
- Driver reference fixtures (`test/reference/driver.json`, updated `test/reference/gen_core.py` and `test/reference/requirements.lock`), tie-out tests (`test/tieout/test_driver.q`), and unit/guard tests (`test/unit/test_model.q`).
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
