/ Unit tests and edge-case guards for Wave P2 (qforecast.prophet features)

-1 "\nunit: prophet seasonality, holiday, and regressor features";

.tpfu.t30:([] ds:2020.01.01+til 30; y:10f+0.5*til 30);

/ ---------------------------------------------------------------------------
/ 1. .prophet.fourier_series validation and edge cases
/ ---------------------------------------------------------------------------
.tpfu.f1:.prophet.fourier_series[2020.01.01+til 5; 7f; 3];
.tst.assert_equal["fourier_series row count"; count .tpfu.f1; 5];
.tst.assert_equal["fourier_series col count"; count first .tpfu.f1; 6];
.tst.assert["fourier_series sin^2 + cos^2 = 1";
  all {[r] all 1e-12>abs (r[0 2 4]*r[0 2 4])+(r[1 3 5]*r[1 3 5])-1f} each .tpfu.f1];

/ Exact date-timestamp equivalence at midnight
.tst.assert_approx["fourier_series date equals midnight timestamp";
  raze .prophet.fourier_series[2020.01.01 2020.06.15; 365.25; 4];
  raze .prophet.fourier_series[2020.01.01D00:00:00 2020.06.15D00:00:00; 365.25; 4]; 1e-12];

/ Invalid inputs
.tst.assert_throws["fourier_series rejects empty t"; {.prophet.fourier_series[0#2020.01.01; 7f; 3]}];
.tst.assert_throws["fourier_series rejects null in t"; {.prophet.fourier_series[2020.01.01 0Nd; 7f; 3]}];
.tst.assert_throws["fourier_series rejects numeric t"; {.prophet.fourier_series[1 2 3f; 7f; 3]}];
.tst.assert_throws["fourier_series rejects period <= 0"; {.prophet.fourier_series[2020.01.01 2020.01.02; 0f; 3]}];
.tst.assert_throws["fourier_series rejects negative period"; {.prophet.fourier_series[2020.01.01 2020.01.02; -7f; 3]}];
.tst.assert_throws["fourier_series rejects order < 1"; {.prophet.fourier_series[2020.01.01 2020.01.02; 7f; 0]}];
.tst.assert_throws["fourier_series rejects non-int order"; {.prophet.fourier_series[2020.01.01 2020.01.02; 7f; 1.5]}];

/ ---------------------------------------------------------------------------
/ 2. .prophet.add_seasonality: duplicate names, reserved names, collisions, validation
/ ---------------------------------------------------------------------------
.tpfu.m0:.prophet.model[()!()];
.tpfu.m1:.prophet.add_seasonality[.tpfu.m0; `monthly; 30.5; 5; ()!()];
.tst.assert_equal["add_seasonality stores entry"; key .tpfu.m1`seasonalities; enlist `monthly];
.tst.assert_approx["add_seasonality defaults prior_scale"; (.tpfu.m1[`seasonalities;`monthly])`prior_scale; 10f; 1e-12];
.tst.assert_equal["add_seasonality defaults mode"; (.tpfu.m1[`seasonalities;`monthly])`mode; `additive];

/ Duplicate seasonality name overwrites cleanly without duplicating feature columns
.tpfu.m1dup:.prophet.add_seasonality[.tpfu.m1; `monthly; 30.5; 3; (enlist `prior_scale)!enlist 4f];
.tst.assert_equal["duplicate seasonality keeps single key"; key .tpfu.m1dup`seasonalities; enlist `monthly];
.tst.assert_equal["duplicate seasonality updates fourier_order"; (.tpfu.m1dup[`seasonalities;`monthly])`fourier_order; 3];
.tst.assert_approx["duplicate seasonality updates prior_scale"; (.tpfu.m1dup[`seasonalities;`monthly])`prior_scale; 4f; 1e-12];
.tpfu.sr_dup:.prophet._setup[.tpfu.m1dup; .tpfu.t30; 1b];
.tpfu.f_dup:.prophet._features[.tpfu.sr_dup`model; .tpfu.sr_dup`df];
.tst.assert_equal["duplicate seasonality produces 2*new_order columns"; count .tpfu.f_dup`cols; 6];

/ Built-in seasonality override (yearly/weekly/daily allowed, suppresses auto)
.tpfu.myr:.prophet.add_seasonality[.tpfu.m0; `yearly; 365.25; 4; ()!()];
.tpfu.t731:([] ds:2020.01.01+til 731; y:10f+0.1*til 731);
.tpfu.sryr:.prophet._setup[.tpfu.myr; .tpfu.t731; 1b];
.tpfu.myr_auto:.prophet._auto_seasonalities[.tpfu.sryr`model];
.tst.assert_equal["custom yearly disables auto yearly override"; (.tpfu.myr_auto[`seasonalities;`yearly])`fourier_order; 4];
.tst.assert_equal["custom yearly preserves key order before auto weekly"; key .tpfu.myr_auto`seasonalities; `yearly`weekly];

/ Reserved names and _delim_ rejected
.tst.assert_throws["add_seasonality rejects reserved trend";
  {.prophet.add_seasonality[.tpfu.m0; `trend; 30f; 3; ()!()]}];
.tst.assert_throws["add_seasonality rejects reserved yhat";
  {.prophet.add_seasonality[.tpfu.m0; `yhat; 30f; 3; ()!()]}];
.tst.assert_throws["add_seasonality rejects reserved additive_terms";
  {.prophet.add_seasonality[.tpfu.m0; `additive_terms; 30f; 3; ()!()]}];
.tst.assert_throws["add_seasonality rejects reserved trend_lower";
  {.prophet.add_seasonality[.tpfu.m0; `trend_lower; 30f; 3; ()!()]}];
.tst.assert_throws["add_seasonality rejects reserved ds";
  {.prophet.add_seasonality[.tpfu.m0; `ds; 30f; 3; ()!()]}];
.tst.assert_throws["add_seasonality rejects _delim_ in name";
  {.prophet.add_seasonality[.tpfu.m0; `a_delim_b; 30f; 3; ()!()]}];

/ Collisions with holidays and regressors rejected
.tpfu.mh:.prophet.model[(enlist `holidays)!enlist ([] holiday:enlist `promo; ds:enlist 2020.01.10)];
.tst.assert_throws["add_seasonality rejects name used by holiday";
  {.prophet.add_seasonality[.tpfu.mh; `promo; 30f; 3; ()!()]}];
.tpfu.mr:.prophet.add_regressor[.tpfu.m0; `x1; ()!()];
.tst.assert_throws["add_seasonality rejects name used by regressor";
  {.prophet.add_seasonality[.tpfu.mr; `x1; 30f; 3; ()!()]}];

/ condition_name validation
.tst.assert_throws["add_seasonality rejects reserved condition_name";
  {.prophet.add_seasonality[.tpfu.m0; `s1; 30f; 3; (enlist `condition_name)!enlist `trend]}];
.tst.assert_throws["add_seasonality rejects condition_name colliding with seasonality";
  {.prophet.add_seasonality[.tpfu.m1; `s2; 15f; 2; (enlist `condition_name)!enlist `monthly]}];
.tst.assert_throws["add_seasonality rejects condition_name colliding with regressor";
  {.prophet.add_seasonality[.tpfu.mr; `s2; 15f; 2; (enlist `condition_name)!enlist `x1]}];

/ Bad options & post-fit rejection
.tst.assert_throws["add_seasonality rejects period <= 0";
  {.prophet.add_seasonality[.tpfu.m0; `s1; 0f; 3; ()!()]}];
.tst.assert_throws["add_seasonality rejects fourier_order <= 0";
  {.prophet.add_seasonality[.tpfu.m0; `s1; 30f; 0; ()!()]}];
.tst.assert_throws["add_seasonality rejects prior_scale <= 0";
  {.prophet.add_seasonality[.tpfu.m0; `s1; 30f; 3; (enlist `prior_scale)!enlist 0f]}];
.tst.assert_throws["add_seasonality rejects bad mode";
  {.prophet.add_seasonality[.tpfu.m0; `s1; 30f; 3; (enlist `mode)!enlist `log]}];
.tst.assert_throws["add_seasonality rejects unknown opt";
  {.prophet.add_seasonality[.tpfu.m0; `s1; 30f; 3; (enlist `bogus)!enlist 1]}];
.tst.assert_throws["add_seasonality rejects after setup/fit";
  {sr:.prophet._setup[.tpfu.m0; .tpfu.t30; 1b];
   .prophet.add_seasonality[sr`model; `s1; 30f; 3; ()!()]}];

/ ---------------------------------------------------------------------------
/ 3. .prophet.add_regressor validation and missing regressor / condition guards
/ ---------------------------------------------------------------------------
.tpfu.r1:.prophet.add_regressor[.tpfu.m0; `x1; ()!()];
.tst.assert_approx["add_regressor defaults prior_scale to holidays_prior_scale";
  (.tpfu.r1[`extra_regressors;`x1])`prior_scale; 10f; 1e-12];
.tst.assert_equal["add_regressor defaults standardize to auto";
  (.tpfu.r1[`extra_regressors;`x1])`standardize; `auto];
.tst.assert_equal["add_regressor defaults mode to seasonality_mode";
  (.tpfu.r1[`extra_regressors;`x1])`mode; `additive];

/ Duplicate regressor overwrites cleanly
.tpfu.r1dup:.prophet.add_regressor[.tpfu.r1; `x1; `prior_scale`standardize`mode!(2.5; 0b; `multiplicative)];
.tst.assert_equal["duplicate regressor keeps single key"; key .tpfu.r1dup`extra_regressors; enlist `x1];
.tst.assert_approx["duplicate regressor updates prior_scale"; (.tpfu.r1dup[`extra_regressors;`x1])`prior_scale; 2.5; 1e-12];

/ Reserved and colliding regressor names rejected
.tst.assert_throws["add_regressor rejects reserved name";
  {.prophet.add_regressor[.tpfu.m0; `yearly; ()!()]}];
.tst.assert_throws["add_regressor rejects _delim_ in name";
  {.prophet.add_regressor[.tpfu.m0; `x_delim_1; ()!()]}];
.tst.assert_throws["add_regressor rejects name used by seasonality";
  {.prophet.add_regressor[.tpfu.m1; `monthly; ()!()]}];
.tst.assert_throws["add_regressor rejects name used by holiday";
  {.prophet.add_regressor[.tpfu.mh; `promo; ()!()]}];
.tst.assert_throws["add_regressor rejects bad standardize";
  {.prophet.add_regressor[.tpfu.m0; `x1; (enlist `standardize)!enlist `always]}];
.tst.assert_throws["add_regressor rejects prior_scale <= 0";
  {.prophet.add_regressor[.tpfu.m0; `x1; (enlist `prior_scale)!enlist -1f]}];
.tst.assert_throws["add_regressor rejects after setup/fit";
  {sr:.prophet._setup[.tpfu.m0; .tpfu.t30; 1b];
   .prophet.add_regressor[sr`model; `x1; ()!()]}];

/ Regressor missing from training table and from future table
.tst.assert_throws["_setup rejects regressor missing from training table";
  {.prophet._setup[.tpfu.r1; .tpfu.t30; 1b]}];

.tpfu.t30_r:flip (`ds`y`x1)!(2020.01.01+til 30; 10f+0.5*til 30; 1f+til 30);
.tpfu.sr_r:.prophet._setup[.tpfu.r1; .tpfu.t30_r; 1b];
.tst.assert_throws["_setup rejects regressor missing from future table";
  {.prophet._setup[.tpfu.sr_r`model; ([] ds:2020.02.01 2020.02.02); 0b]}];
.tst.assert_throws["_features rejects regressor missing from future table";
  {.prophet._features[.tpfu.sr_r`model; ([] ds:2020.02.01 2020.02.02)]}];
.tst.assert_throws["_setup rejects null in regressor column";
  {.prophet._setup[.tpfu.r1; flip `ds`y`x1!(2020.01.01 2020.01.02; 1 2f; 1 0nf); 1b]}];

/ Condition column missing or non-boolean
.tpfu.mc:.prophet.add_seasonality[.tpfu.m0; `s_cond; 7f; 2; (enlist `condition_name)!enlist `flag];
.tst.assert_throws["_setup rejects missing condition column";
  {.prophet._setup[.tpfu.mc; .tpfu.t30; 1b]}];
.tst.assert_throws["_setup rejects non-boolean condition column";
  {.prophet._setup[.tpfu.mc; flip `ds`y`flag!(2020.01.01+til 5; 1 2 3 4 5f; 0 1 2 0 1); 1b]}];
.tpfu.t30_c:flip `ds`y`flag!(2020.01.01+til 30; 10f+0.5*til 30; 30#10b);
.tpfu.sr_c:.prophet._setup[.tpfu.mc; .tpfu.t30_c; 1b];
.tst.assert_throws["_setup rejects missing condition column in future table";
  {.prophet._setup[.tpfu.sr_c`model; ([] ds:2020.02.01 2020.02.02); 0b]}];
.tst.assert_throws["_features rejects missing condition column in future table";
  {.prophet._features[.tpfu.sr_c`model; ([] ds:2020.02.01 2020.02.02)]}];

/ ---------------------------------------------------------------------------
/ 4. Holidays outside history & inconsistent prior_scale
/ ---------------------------------------------------------------------------
.tpfu.hout:([] holiday:enlist `far_future; ds:enlist 2030.01.01; lower_window:enlist -1; upper_window:enlist 1; prior_scale:enlist 5f);
.tpfu.mhout:.prophet.model[`yearly_seasonality`weekly_seasonality`daily_seasonality`holidays!(0b; 0b; 0b; .tpfu.hout)];
.tpfu.srhout:.prophet._setup[.tpfu.mhout; .tpfu.t30; 1b];
.tpfu.fhout:.prophet._features[.tpfu.srhout`model; .tpfu.srhout`df];
.tst.assert_equal["holiday outside history still emits sorted window cols";
  .tpfu.fhout`cols; `$"far_future_delim_",/:("+0";"+1";"-1")];
.tst.assert["holiday outside history matrix is all zeros";
  all all 0f=.tpfu.fhout`X];
.tst.assert_equal["holiday outside history sets train_holiday_names";
  (.tpfu.fhout`model)`train_holiday_names; enlist `far_future];

/ Inconsistent prior_scale for the same holiday raises invalid_arg
.tpfu.hbad:([] holiday:`h1`h1; ds:2020.01.05 2020.01.15; prior_scale:5 8f);
.tpfu.mhbad:.prophet.model[(enlist `holidays)!enlist .tpfu.hbad];
.tst.assert_throws["_holiday_features rejects inconsistent prior_scale for same holiday";
  {.prophet._holiday_features[.tpfu.mhbad; .tpfu.t30`ds; .tpfu.hbad]}];

/ Empty holidays table produces no holiday features (falls back to zeros dummy)
.tpfu.hempty:([] holiday:0#`; ds:0#2020.01.01);
.tpfu.mhempty:.prophet.model[`yearly_seasonality`weekly_seasonality`daily_seasonality`holidays!(0b; 0b; 0b; .tpfu.hempty)];
.tpfu.srhempty:.prophet._setup[.tpfu.mhempty; .tpfu.t30; 1b];
.tpfu.fhempty:.prophet._features[.tpfu.srhempty`model; .tpfu.srhempty`df];
.tst.assert_equal["empty holidays falls back to zeros dummy"; .tpfu.fhempty`cols; enlist `zeros];
.tst.assert_approx["zeros dummy prior_scale is 1"; .tpfu.fhempty`prior_scales; enlist 1f; 1e-12];
