/ Unit tests and blocker guard for Wave M2 (preprocessing table & fixed target transforms)

-1 "\nunit: mlf preprocess table, date features, and fixed target transforms";

/ ---------------------------------------------------------------------------
/ Blocker guard: test_mlf_uses_core_transforms
/ 1. Loading qforecast.mlf defines NO name in .fc.
/ 2. No file under mlf/ assigns to .fc.*.
/ 3. Every .mlf target-transform constructor returns a spec whose `step` is a
/    core C7a/C7b step symbol and passes .fc._norm_step.
/ 4. Core's own transform tests run before mlf/q/load.q (see test_transform.q).
/ ---------------------------------------------------------------------------
.umlf2._CORE_STEPS:`log`diff`standard`minmax`robust`global`boxcox`auto_diff`auto_seas_diff`auto_season_and_diff;

.umlf2._is_fc_assign:{[line]
  s:trim line;
  if[(0=count s) or "/"=first s; :0b];
  if[not s like ".fc.*"; :0b];
  lhs:trim first ":" vs s;
  if[(count lhs)=count s; :0b];
  all lhs in .Q.an,"._"
 };

.umlf2._no_fc_defs_in_mlf:{
  qfiles:`$string key `:mlf/q;
  qfiles:qfiles where (string qfiles) like "*.q";
  paths:{hsym `$"mlf/q/",string x} each qfiles;
  if[-11h=type key `:mlf/init.q; paths,:enlist `:mlf/init.q];
  (0<count paths) and all {[p] not any .umlf2._is_fc_assign each read0 p} each paths
 };

.tst.assert["test_mlf_uses_core_transforms: loading .mlf defines no name in .fc";
  (asc key .fc)~.tst._fc_keys_before_mlf];
.tst.assert["test_mlf_uses_core_transforms: loading .mlf does not mutate .fc functions";
  (-8!.fc .tst._fc_keys_before_mlf except (`$"_registry"),`$"_warnings")~.tst._fc_vals_before_mlf];
.tst.assert["test_mlf_uses_core_transforms: guard catches .fc assignment";
  .umlf2._is_fc_assign ".fc.bad:{x}"];
.tst.assert["test_mlf_uses_core_transforms: no mlf source assigns to .fc";
  .umlf2._no_fc_defs_in_mlf[]];

.umlf2._check_core_step:{[nm;sp;want_step]
  ok:(99h=type sp) and (`step in key sp) and (sp[`step]~want_step) and
    (sp[`step] in .umlf2._CORE_STEPS) and (sp~.fc._norm_step sp);
  .tst.assert["test_mlf_uses_core_transforms: ",nm," wraps core step ",string want_step; ok];
 };

.umlf2._check_core_step["differences"; .mlf.differences 1 4; `diff];
.umlf2._check_core_step["local_standard"; .mlf.local_standard[]; `standard];
.umlf2._check_core_step["local_minmax"; .mlf.local_minmax[]; `minmax];
.umlf2._check_core_step["local_robust default"; .mlf.local_robust[]; `robust];
.umlf2._check_core_step["local_robust mad"; .mlf.local_robust[`mad]; `robust];
.umlf2._check_core_step["global_transform";
  .mlf.global_transform[{[y] avg y}; {[s;y] y-s}; {[s;y] y+s}]; `global];

/ ---------------------------------------------------------------------------
/ Transform order matters: left-to-right forward, right-to-left inverse
/ ---------------------------------------------------------------------------
.umlf2.t_ord:([] id:10#`s0; ds:2020.01.01+til 10; y:10 13 17 20 26 31 39 46 57 68f);
.umlf2.fc_ds:.mlf.forecaster[();
  `freq`lags`target_transforms!(1D00:00:00; enlist 1; (.mlf.differences 1; .mlf.local_standard[]))];
.umlf2.fc_sd:.mlf.forecaster[();
  `freq`lags`target_transforms!(1D00:00:00; enlist 1; (.mlf.local_standard[]; .mlf.differences 1))];
.umlf2.r_ds:.mlf.preprocess[.umlf2.fc_ds; .umlf2.t_ord; `dropna`return_state!(0b; 1b)];
.umlf2.r_sd:.mlf.preprocess[.umlf2.fc_sd; .umlf2.t_ord; `dropna`return_state!(0b; 1b)];
.tst.assert["transform order matters on forward y";
  not all 1e-6>abs ((.umlf2.r_ds`data)`y)-(.umlf2.r_sd`data)`y];
.umlf2.f_in:([] id:3#`s0; ds:2020.01.11+til 3; yhat:0.5 0.5 0.5f);
.umlf2.i_ds:(.fc.tfm_inverse[.umlf2.r_ds`target_tf; .umlf2.f_in; ()!()])`yhat;
.umlf2.i_sd:(.fc.tfm_inverse[.umlf2.r_sd`target_tf; .umlf2.f_in; ()!()])`yhat;
.tst.assert["transform order matters on inverse forecast";
  not all 1e-6>abs .umlf2.i_ds-.umlf2.i_sd];
/ Both round-trip in-sample fitted values (indices 1..9) exactly
.tst.assert_approx["diff->standard fitted round-trip";
  1_(.fc.tfm_inverse[.umlf2.r_ds`target_tf; (.umlf2.r_ds`target_tf)`data; (enlist `fitted)!enlist 1b])`y;
  1_.umlf2.t_ord`y; 1e-12];
.tst.assert_approx["standard->diff fitted round-trip";
  1_(.fc.tfm_inverse[.umlf2.r_sd`target_tf; (.umlf2.r_sd`target_tf)`data; (enlist `fitted)!enlist 1b])`y;
  1_.umlf2.t_ord`y; 1e-12];

/ ---------------------------------------------------------------------------
/ Differences edge cases: longer than series signals; n = sum lags yields 0 rows
/ ---------------------------------------------------------------------------
.umlf2.t_short:([] id:4#`s0; ds:2020.01.01+til 4; y:1 2 3 4f);
.umlf2.fc_d14:.mlf.forecaster[();
  `freq`lags`target_transforms!(1D00:00:00; enlist 1; enlist .mlf.differences 1 4)];
.tst.assert_throws["differences longer than series signals";
  {.mlf.preprocess[.umlf2.fc_d14; .umlf2.t_short; (enlist `dropna)!enlist 0b]}];

.umlf2.t_exact:([] id:5#`s0; ds:2020.01.01+til 5; y:1 2 3 4 5f);
.umlf2.r_ex:.mlf.preprocess[.umlf2.fc_d14; .umlf2.t_exact; `dropna`return_state!(0b; 1b)];
.tst.assert_equal["differences n = sum lags yields 0 rows"; count .umlf2.r_ex`data; 0];
.tst.assert_equal["differences n = sum lags preserves schema";
  cols .umlf2.r_ex`data; `id`ds`y`lag1];
.tst.assert_equal["differences n = sum lags records dropped_ids";
  .umlf2.r_ex`dropped_ids; enlist `s0];

/ ---------------------------------------------------------------------------
/ Date features: builtins, aliases, leap days, custom callables, unknown errors
/ ---------------------------------------------------------------------------
.umlf2.ds_cal:2020.01.01 2020.02.29 2021.02.28 2020.12.31;
.umlf2.df_cal:.mlf._date_features[.umlf2.ds_cal;
  `year`month`day`dayofweek`day_of_week`weekday`dayofyear`day_of_year`quarter`week`weekofyear`daysinmonth`is_month_start`is_month_end`is_quarter_start`is_quarter_end`is_year_start`is_year_end];
.tst.assert_equal["date_features daysinmonth leap vs non-leap";
  .umlf2.df_cal`daysinmonth; 31 29 28 31];
.tst.assert_equal["date_features day_of_week equals dayofweek";
  .umlf2.df_cal`day_of_week; .umlf2.df_cal`dayofweek];
.tst.assert_equal["date_features day_of_year equals dayofyear";
  .umlf2.df_cal`day_of_year; .umlf2.df_cal`dayofyear];
.tst.assert_equal["date_features weekofyear equals week";
  .umlf2.df_cal`weekofyear; .umlf2.df_cal`week];

/ Custom callable pair and dict in _date_features and forecaster
.umlf2.is_wknd:{[ds] `long$5<=((`int$`date$ds)-2i) mod 7i};
.umlf2.df_cust:.mlf._date_features[.umlf2.ds_cal; (`month; (`is_wknd; .umlf2.is_wknd))];
.tst.assert_equal["date_features custom pair"; .umlf2.df_cust`is_wknd; 0 1 1 0];
.umlf2.df_cdict:.mlf._date_features[.umlf2.ds_cal; (enlist `is_wknd)!enlist .umlf2.is_wknd];
.tst.assert_equal["date_features custom dict"; .umlf2.df_cdict`is_wknd; 0 1 1 0];

/ Empty ds preserves empty typed vectors
.umlf2.df_empty:.mlf._date_features[0#2020.01.01; `dayofweek`daysinmonth];
.tst.assert_equal["date_features empty ds"; .umlf2.df_empty`daysinmonth; 0#0];

/ Integer ds rejects calendar date features but allows custom callables
.tst.assert_throws["date_features calendar on int ds signals";
  {.mlf._date_features[1 2 3; enlist `dayofweek]}];
.tst.assert_equal["date_features custom callable on int ds";
  (.mlf._date_features[1 2 3 4; enlist (`mod2; {[x] x mod 2})])`mod2; 1 0 1 0];

/ Unknown date feature signals in both forecaster and _date_features
.tst.assert_throws["forecaster rejects unknown date feature";
  {.mlf.forecaster[(); `freq`date_features!(1D00:00:00; enlist `bogus_date_feat)]}];
.tst.assert_throws["_date_features rejects unknown date feature";
  {.mlf._date_features[.umlf2.ds_cal; enlist `bogus_date_feat]}];

/ ---------------------------------------------------------------------------
/ Static features validation, existing column preservation, keep_last_n, custom cols
/ ---------------------------------------------------------------------------
.umlf2.t_exog:([] id:(4#`a),4#`b; ds:(2020.01.01+til 4),2020.01.01+til 4;
  y:1 2 3 4 10 20 30 40f; st:100 100 100 100 200 200 200 200f; dyn:1 2 3 4 5 6 7 8f);
.umlf2.fc_l1:.mlf.forecaster[(); `freq`lags!(1D00:00:00; enlist 1)];

/ Omitting static_features when a column changes over time signals
.tst.assert_throws["preprocess omitted static_features rejects changing exog";
  {.mlf.preprocess[.umlf2.fc_l1; .umlf2.t_exog; ()!()]}];
/ Declaring a changing column as static signals
.tst.assert_throws["preprocess rejects changing declared static feature";
  {.mlf.preprocess[.umlf2.fc_l1; .umlf2.t_exog; (enlist `static_features)!enlist enlist `dyn]}];
/ Interior-changing feature with identical start and end values (0 1 0f) is rejected as static
.umlf2.t_intchg:([] id:3#`a; ds:2020.01.01+til 3; y:10 20 30f; promo:0 1 0f);
.tst.assert_throws["preprocess omitted static_features rejects interior-changing promo (0 1 0f)";
  {.mlf.preprocess[.umlf2.fc_l1; .umlf2.t_intchg; ()!()]}];
.tst.assert_throws["preprocess explicit static_features rejects interior-changing promo (0 1 0f)";
  {.mlf.preprocess[.umlf2.fc_l1; .umlf2.t_intchg; (enlist `static_features)!enlist enlist `promo]}];
/ Declaring a missing static column signals
.tst.assert_throws["preprocess rejects missing static feature";
  {.mlf.preprocess[.umlf2.fc_l1; .umlf2.t_exog; (enlist `static_features)!enlist enlist `no_such_col]}];
/ Forecaster-level static_features honored and overridable in preprocess opts
.umlf2.fc_st:.mlf.forecaster[(); `freq`lags`static_features!(1D00:00:00; enlist 1; enlist `st)];
.umlf2.r_st:.mlf.preprocess[.umlf2.fc_st; .umlf2.t_exog; (enlist `return_state)!enlist 1b];
.tst.assert_equal["forecaster static_features respected"; cols .umlf2.r_st`static_features; `id`st];
.tst.assert_equal["forecaster static_features table values"; (.umlf2.r_st`static_features)`st; 100 200f];

/ Existing date_feature AND existing lag column preserved (matches MLForecast 1.1.0)
.umlf2.t_pre:([] id:4#`a; ds:2020.01.01+til 4; y:1 2 3 4f; month:4#99; lag1:4#-1f);
.umlf2.fc_pre:.mlf.forecaster[(); `freq`lags`date_features!(1D00:00:00; 1 2; `month`dayofweek)];
.umlf2.o_pre:.mlf.preprocess[.umlf2.fc_pre; .umlf2.t_pre; `static_features`dropna!(`month`lag1; 0b)];
.tst.assert_equal["existing month and existing lag1 preserved";
  (.umlf2.o_pre`month; .umlf2.o_pre`lag1); (4#99; 4#-1f)];
.tst.assert_equal["existing cols not duplicated";
  cols .umlf2.o_pre; `id`ds`y`month`lag1`lag2`dayofweek];
.umlf2.o_pre_drop:.mlf.preprocess[.umlf2.fc_pre; .umlf2.t_pre; `static_features`dropna!(`month`lag1; 1b)];
.tst.assert_equal["existing lag1 preserved and dropna filters only newly computed lag2";
  (.umlf2.o_pre_drop`lag1; .umlf2.o_pre_drop`lag2); (2#-1f; 1 2f)];

/ Duplicate lags deduplicated preserving order
.umlf2.fc_dupl:.mlf.forecaster[(); `freq`lags!(1D00:00:00; 2 1 2)];
.tst.assert_equal["forecaster deduplicates lags"; .umlf2.fc_dupl`lags; 2 1];

/ keep_last_n: matches MLForecast update_samples (1 for expanding/ewm, l for lookup_lag,
/ (l-1)+sl*w for seasonal rolling, unbounded 0N for expanding_quantile)
.umlf2.fc_bnd:.mlf.forecaster[(); `freq`lags`lag_transforms!(1D00:00:00; 1 3; (enlist 1)!enlist enlist .mlf.rolling_mean[4; ()!()])];
.umlf2.r_bnd:.mlf.preprocess[.umlf2.fc_bnd; .umlf2.t_ord; `dropna`return_state!(0b; 1b)];
.tst.assert_equal["keep_last_n inferred max update_samples (1+4-1=4)"; .umlf2.r_bnd`keep_last_n; 4];
.tst.assert_equal["history trimmed to inferred keep_last_n"; count (.umlf2.r_bnd`history)`s0; 4];

.umlf2.fc_exp1:.mlf.forecaster[(); `freq`lags`lag_transforms!(1D00:00:00; 0#0; (enlist 1)!enlist (.mlf.expanding_mean[]; .mlf.ewm 0.2))];
.umlf2.r_exp1:.mlf.preprocess[.umlf2.fc_exp1; .umlf2.t_ord; `dropna`return_state!(0b; 1b)];
.tst.assert_equal["keep_last_n for expanding_mean and ewm is 1"; .umlf2.r_exp1`keep_last_n; 1];
.umlf2.fc_srm:.mlf.forecaster[(); `freq`lags`lag_transforms!(1D00:00:00; 0#0; (enlist 1)!enlist enlist .mlf.seasonal_rolling_mean[2; 3; ()!()])];
.umlf2.r_srm:.mlf.preprocess[.umlf2.fc_srm; .umlf2.t_ord; `dropna`return_state!(0b; 1b)];
.tst.assert_equal["keep_last_n for seasonal_rolling_mean(2,3) at lag=1 is 6"; .umlf2.r_srm`keep_last_n; 6];

.umlf2.fc_unb:.mlf.forecaster[(); `freq`lags`lag_transforms!(1D00:00:00; enlist 1; (enlist 1)!enlist enlist .mlf.expanding_quantile 0.5)];
.umlf2.r_unb:.mlf.preprocess[.umlf2.fc_unb; .umlf2.t_ord; `dropna`return_state!(0b; 1b)];
.tst.assert["keep_last_n null when expanding_quantile present"; null .umlf2.r_unb`keep_last_n];
.tst.assert_equal["history keeps full series when unbounded"; count (.umlf2.r_unb`history)`s0; 10];

.umlf2.r_k3:.mlf.preprocess[.umlf2.fc_unb; .umlf2.t_ord; `dropna`keep_last_n`return_state!(0b; 3; 1b)];
.tst.assert_equal["explicit keep_last_n overrides unbounded"; count (.umlf2.r_k3`history)`s0; 3];
.tst.assert_approx["explicit keep_last_n keeps trailing values"; (.umlf2.r_k3`history)`s0; 46 57 68f; 1e-12];

/ Custom id_col, time_col, target_col
.umlf2.t_cust:([] uid:4#`s0; ts:2020.01.01+til 4; val:10 20 30 40f);
.umlf2.o_cust:.mlf.preprocess[.umlf2.fc_l1; .umlf2.t_cust;
  `id_col`time_col`target_col`dropna!(`uid; `ts; `val; 1b)];
.tst.assert_equal["custom col names cols"; cols .umlf2.o_cust; `uid`ts`val`lag1];
.tst.assert_approx["custom col names lag1"; .umlf2.o_cust`lag1; 10 20 30f; 1e-12];

/ ---------------------------------------------------------------------------
/ Input validation errors
/ ---------------------------------------------------------------------------
.tst.assert_throws["preprocess rejects null y in input";
  {.mlf.preprocess[.umlf2.fc_l1; ([] id:3#`a; ds:2020.01.01+til 3; y:1 0n 3f); ()!()]}];
.tst.assert_throws["preprocess rejects keep_last_n=0";
  {.mlf.preprocess[.umlf2.fc_l1; .umlf2.t_ord; (enlist `keep_last_n)!enlist 0]}];
.tst.assert_throws["preprocess rejects unknown opt";
  {.mlf.preprocess[.umlf2.fc_l1; .umlf2.t_ord; (enlist `bad_opt)!enlist 1]}];
.tst.assert_throws["preprocess rejects non-bool dropna";
  {.mlf.preprocess[.umlf2.fc_l1; .umlf2.t_ord; (enlist `dropna)!enlist 1]}];
.tst.assert_throws["forecaster rejects unknown opt";
  {.mlf.forecaster[(); (enlist `bad_opt)!enlist 1]}];
.tst.assert_throws["forecaster rejects bad freq";
  {.mlf.forecaster[(); (enlist `freq)!enlist `bad_freq]}];
.tst.assert_throws["forecaster rejects lag=0";
  {.mlf.forecaster[(); (enlist `lags)!enlist 0 1]}];
.tst.assert_throws["forecaster rejects bad lag_transform spec";
  {.mlf.forecaster[(); (enlist `lag_transforms)!enlist (enlist 1)!enlist enlist ()!()]}];
.tst.assert_throws["forecaster rejects bad target_transform";
  {.mlf.forecaster[(); (enlist `target_transforms)!enlist enlist `bogus]}];
.tst.assert_throws["differences rejects 0"; {.mlf.differences 0}];
.tst.assert_throws["local_standard rejects unknown opt"; {.mlf.local_standard (enlist `bad)!enlist 1}];
.tst.assert_throws["local_minmax rejects unknown opt"; {.mlf.local_minmax (enlist `bad)!enlist 1}];
.tst.assert_throws["local_robust rejects unknown scale"; {.mlf.local_robust `bad}];
.tst.assert_throws["global_transform rejects non-callable"; {.mlf.global_transform[1; {[s;y] y}; {[s;y] y}]}];

/ ---------------------------------------------------------------------------
/ Phase 3 edge cases: reserved col collisions, duplicate custom Combine names,
/ duplicate date_features, and top-level partition key in _apply_lag_tfm_lead
/ ---------------------------------------------------------------------------
.tst.assert_throws["preprocess rejects lag colliding with target_col";
  {.mlf.preprocess[.umlf2.fc_l1; ([] id:4#`a; ds:2020.01.01+til 4; lag1:1 2 3 4f); (enlist `target_col)!enlist `lag1]}];
.tst.assert_throws["preprocess rejects date_feature colliding with id_col";
  {.mlf.preprocess[.mlf.forecaster[(); `freq`date_features!(1D00:00:00; enlist `dayofweek)];
    ([] dayofweek:4#`a; ds:2020.01.01+til 4; y:1 2 3 4f); (enlist `id_col)!enlist `dayofweek]}];
.tst.assert_throws["preprocess rejects distinct custom Combine transforms sharing feature name";
  {fc:.mlf.forecaster[(); `freq`lag_transforms!(1D00:00:00; (enlist 1)!enlist (
    .mlf.combine[.mlf.lag[]; .mlf.lag[]; {[a;b] a+2f*b}];
    .mlf.combine[.mlf.lag[]; .mlf.lag[]; {[a;b] a-2f*b}]))];
   .mlf.preprocess[fc; .umlf2.t_ord; ()!()]}];
.umlf2.fc_dd:.mlf.forecaster[(); `freq`date_features!(1D00:00:00; `dayofweek`dayofweek)];
.tst.assert_equal["preprocess deduplicates duplicate date_features";
  cols .mlf.preprocess[.umlf2.fc_dd; .umlf2.t_ord; ()!()]; `id`ds`y`dayofweek];
.umlf2.lead_top:.mlf._apply_lag_tfm_lead[.mlf.lookup_lag `p1; 1; `y`p1!(0n 10 20 30f; `A`A`B`A)];
.tst.assert_approx["_apply_lag_tfm_lead preserves top-level partition key";
  .umlf2.lead_top`values; 0n 0n 0n 10f; 1e-12];
