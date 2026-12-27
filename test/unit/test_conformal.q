/ Unit tests and blocker guard for Wave C5 (conformal prediction intervals)

-1 "\nunit: conformal spec, quantile, scores, methods, guard, driver integration";

/ ---------------------------------------------------------------------------
/ 1. Blocker guard: test_conformal_core_only
/    Verifies no .sf namespace is defined and C5 works with core + stubs only.
/ ---------------------------------------------------------------------------
.tcfu._test_conformal_core_only:{[]
  .tst.assert["test_conformal_core_only no .sf namespace defined"; not `sf in key `];
  .tst.assert["test_conformal_core_only .fc.conformal defined"; .fc.has `.fc.conformal];

  t:([]
    id:24#`s0;
    ds:2020.01.01+til 24;
    y:10f+(0.5*til 24)+(2f*sin 0.5*til 24));
  m_stub:.fc.spec[`core_stub;
    {[ctx;o] enlist[`last]!enlist last ctx`y};
    {[f;h;fctx;lvl] enlist[`mean]!enlist h#f`last};
    (enlist `intervals)!enlist `none];
  ci:.fc.conformal[`n_windows`h`method!(3;2;`conformal_distribution)];

  fs:.fc.fit[(m_stub; .fc.naive[()!()]); t; (enlist `intervals)!enlist ci];
  pr:.fc.predict[fs; 2; (enlist `level)!enlist 80 95];
  fc:.fc.forecast[(m_stub; .fc.naive[()!()]); t; 2; `level`intervals!(80 95; ci)];
  cv:.fc.cross_validation[enlist m_stub; t; `h`n_windows`level`intervals!(2; 2; enlist 80f; ci)];

  .tst.assert_equal["test_conformal_core_only fit+predict equals forecast"; pr; fc];
  .tst.assert_equal["test_conformal_core_only cv row count"; count cv; 4];
  .tst.assert["test_conformal_core_only cv has lo_80 and hi_80";
    all `core_stub_lo_80`core_stub_hi_80 in cols cv];
 };
.tcfu._test_conformal_core_only[];

/ ---------------------------------------------------------------------------
/ 2. .fc.conformal constructor defaults and validation
/ ---------------------------------------------------------------------------
.tst.assert_equal["conformal default spec";
  .fc.conformal[()!()]; `n_windows`h`method!(2;1;`conformal_distribution)];
.tst.assert_equal["conformal custom spec";
  .fc.conformal[`n_windows`h`method!(4;3;`conformal_error)];
  `n_windows`h`method!(4;3;`conformal_error)];

.tst.assert_throws["conformal rejects n_windows = 1"; {.fc.conformal[(enlist `n_windows)!enlist 1]}];
.tst.assert_throws["conformal rejects n_windows = 0"; {.fc.conformal[(enlist `n_windows)!enlist 0]}];
.tst.assert_throws["conformal rejects negative n_windows"; {.fc.conformal[(enlist `n_windows)!enlist -2]}];
.tst.assert_throws["conformal rejects float n_windows"; {.fc.conformal[(enlist `n_windows)!enlist 2.5]}];
.tst.assert_throws["conformal rejects null n_windows"; {.fc.conformal[(enlist `n_windows)!enlist 0N]}];
.tst.assert_throws["conformal rejects h = 0"; {.fc.conformal[(enlist `h)!enlist 0]}];
.tst.assert_throws["conformal rejects negative h"; {.fc.conformal[(enlist `h)!enlist -1]}];
.tst.assert_throws["conformal rejects float h"; {.fc.conformal[(enlist `h)!enlist 1.5]}];
.tst.assert_throws["conformal rejects unknown method"; {.fc.conformal[(enlist `method)!enlist `bogus]}];
.tst.assert_throws["conformal rejects string method"; {.fc.conformal[(enlist `method)!enlist "conformal_error"]}];
.tst.assert_throws["conformal rejects unknown option"; {.fc.conformal[(enlist `extra)!enlist 1]}];
.tst.assert_throws["conformal rejects non-dict"; {.fc.conformal 42}];

/ ---------------------------------------------------------------------------
/ 3. .fc._quantile, .fc._conformal_distribution, .fc._conformal_error
/ ---------------------------------------------------------------------------
.tst.assert_approx["_quantile single element"; .fc._quantile[enlist 5f; 0.0 0.5 1.0]; 5 5 5f; 1e-15];
.tst.assert_approx["_quantile unsorted 4 elements";
  .fc._quantile[40 10 30 20f; 0.0 0.25 0.5 0.75 1.0]; 10 17.5 25 32.5 40f; 1e-14];
.tst.assert["_quantile propagates null"; all null .fc._quantile[1 0n 3f; 0.5 0.8]];
.tst.assert_throws["_quantile rejects empty x"; {.fc._quantile[0#0f; enlist 0.5]}];
.tst.assert_throws["_quantile rejects p < 0"; {.fc._quantile[1 2f; enlist -0.1]}];
.tst.assert_throws["_quantile rejects p > 1"; {.fc._quantile[1 2f; enlist 1.1]}];

/ Hand-calculated conformal_error and conformal_distribution
.tcfu.cs_hand:(1 2f; 3 6f);
.tcfu.mn_hand:10 20f;
.tcfu.ce_hand:.fc._conformal_error[.tcfu.mn_hand; .tcfu.cs_hand; 50 80f];
/ q50(1,3)=2, q80(1,3)=2.6; q50(2,6)=4, q80(2,6)=5.2
.tst.assert_approx["_conformal_error hand lo 50"; (.tcfu.ce_hand`lo) 0; 8 16f; 1e-14];
.tst.assert_approx["_conformal_error hand lo 80"; (.tcfu.ce_hand`lo) 1; 7.4 14.8f; 1e-14];
.tst.assert_approx["_conformal_error hand hi 50"; (.tcfu.ce_hand`hi) 0; 12 24f; 1e-14];
.tst.assert_approx["_conformal_error hand hi 80"; (.tcfu.ce_hand`hi) 1; 12.6 25.2f; 1e-14];
/ Symmetry: mean - lo == hi - mean
.tst.assert_approx["_conformal_error symmetric";
  (.tcfu.mn_hand-(.tcfu.ce_hand`lo) 1); ((.tcfu.ce_hand`hi) 1)-.tcfu.mn_hand; 1e-14];

.tcfu.cd_hand:.fc._conformal_distribution[.tcfu.mn_hand; .tcfu.cs_hand; 50 80f];
/ paths h=0: (7 9 11 13), p=0.25 -> 8.5, p=0.75 -> 11.5; p=0.10 -> 7.6, p=0.90 -> 12.4
/ paths h=1: (14 18 22 26), p=0.25 -> 17.0, p=0.75 -> 23.0; p=0.10 -> 15.2, p=0.90 -> 24.8
.tst.assert_approx["_conformal_distribution hand lo 50"; (.tcfu.cd_hand`lo) 0; 8.5 17f; 1e-14];
.tst.assert_approx["_conformal_distribution hand hi 50"; (.tcfu.cd_hand`hi) 0; 11.5 23f; 1e-14];
.tst.assert_approx["_conformal_distribution hand lo 80"; (.tcfu.cd_hand`lo) 1; 7.6 15.2f; 1e-14];
.tst.assert_approx["_conformal_distribution hand hi 80"; (.tcfu.cd_hand`hi) 1; 12.4 24.8f; 1e-14];
/ Monotonicity: lo_80 <= lo_50 <= mean <= hi_50 <= hi_80
.tst.assert["_conformal_distribution monotone";
  all (((.tcfu.cd_hand`lo) 1)<=((.tcfu.cd_hand`lo) 0)) and
      (((.tcfu.cd_hand`lo) 0)<=.tcfu.mn_hand) and
      (.tcfu.mn_hand<=((.tcfu.cd_hand`hi) 0)) and
      (((.tcfu.cd_hand`hi) 0)<=((.tcfu.cd_hand`hi) 1))];

/ Horizon mismatch between mean and cs signals invalid_arg
.tst.assert_throws["_conformal_error rejects horizon mismatch";
  {.fc._conformal_error[10 20 30f; .tcfu.cs_hand; enlist 80f]}];
.tst.assert_throws["_conformal_distribution rejects horizon mismatch";
  {.fc._conformal_distribution[10 20 30f; .tcfu.cs_hand; enlist 80f]}];

/ h=1 with single level (1x1 flip edge case on both kdb+ and PeachQ)
.tcfu.cs_h1:(enlist 1f; enlist 3f);
.tcfu.ce_h1:.fc._conformal_error[enlist 10f; .tcfu.cs_h1; enlist 80f];
.tst.assert_approx["_conformal_error h=1 single level lo"; (.tcfu.ce_h1`lo) 0; enlist 7.4f; 1e-14];
.tst.assert_approx["_conformal_error h=1 single level hi"; (.tcfu.ce_h1`hi) 0; enlist 12.6f; 1e-14];
.tcfu.cd_h1:.fc._conformal_distribution[enlist 10f; .tcfu.cs_h1; enlist 80f];
.tst.assert_approx["_conformal_distribution h=1 single level lo"; (.tcfu.cd_h1`lo) 0; enlist 7.6f; 1e-14];
.tst.assert_approx["_conformal_distribution h=1 single level hi"; (.tcfu.cd_h1`hi) 0; enlist 12.4f; 1e-14];
.tcfu.t10h1:([] id:10#`s0; ds:2020.01.01+til 10; y:1 3 2 5 4 7 6 9 8 11f);
.tcfu.ci_h1:.fc.conformal[`n_windows`h`method!(3;1;`conformal_distribution)];
.tcfu.fc_h1:.fc.forecast[enlist .fc.naive[()!()]; .tcfu.t10h1; 1; `level`intervals!(enlist 80f; .tcfu.ci_h1)];
.tst.assert_equal["forecast h=1 single level cols"; cols .tcfu.fc_h1; `id`ds`naive`naive_lo_80`naive_hi_80];
.tst.assert["forecast h=1 single level lo <= mean <= hi";
  all (.tcfu.fc_h1[`naive_lo_80]<=.tcfu.fc_h1`naive) and .tcfu.fc_h1[`naive]<=.tcfu.fc_h1`naive_hi_80];

/ ---------------------------------------------------------------------------
/ 4. Size checks (2h + 1 minimum) and fewer-windows warnings
/ ---------------------------------------------------------------------------
.tcfu.m_noint:.fc.spec[`no_int;
  {[ctx;o] enlist[`last]!enlist last ctx`y};
  {[f;h;fctx;lvl] enlist[`mean]!enlist h#f`last};
  (enlist `intervals)!enlist `none];
.tcfu.ci3:.fc.conformal[`n_windows`h!(5;3)];

/ Series of length 6 (< 2*3+1 = 7) signals with 2h + 1 count
.tcfu.t6:([] id:6#`a; ds:2020.01.01+til 6; y:1 2 3 4 5 6f);
.tcfu.ctx6:`y`ds`X`id!(1 2 3 4 5 6f; 2020.01.01+til 6; (0#`)!(); `a);
.tcfu.msg_cs:@[{.fc._conformity_scores[.tcfu.m_noint; .tcfu.ctx6; .tcfu.ci3]; ""}; ::; {x}];
.tst.assert["_conformity_scores short series signals invalid_arg"; .tcfu.msg_cs like "invalid_arg:*"];
.tst.assert["_conformity_scores short series mentions 7"; .tcfu.msg_cs like "*7*"];

.tcfu.msg_fit:@[{.fc.fit[enlist .tcfu.m_noint; .tcfu.t6; (enlist `intervals)!enlist .tcfu.ci3]; ""}; ::; {x}];
.tst.assert["fit short series signals invalid_arg"; .tcfu.msg_fit like "invalid_arg:*"];
.tst.assert["fit short series mentions 7 and id a"; (.tcfu.msg_fit like "*7*") and .tcfu.msg_fit like "*a*"];

/ Exact boundary length 7 = 2*3+1 succeeds with 2 windows and warns (< 5*3+1 = 16)
.tcfu.t7:([] id:7#`a; ds:2020.01.01+til 7; y:1 2 4 7 11 16 22f);
.fc._warnings:();
.tcfu.cs7:.fc._conformity_scores[.tcfu.m_noint; `y`ds`X`id!(.tcfu.t7`y; .tcfu.t7`ds; (0#`)!(); `a); .tcfu.ci3];
.tst.assert_equal["_conformity_scores exact boundary 2h+1 uses 2 windows"; count .tcfu.cs7; 2];
.tst.assert["_conformity_scores fewer windows emits warning"; 0<count .fc._warnings];

.fc._warnings:();
.tcfu.fs7:.fc.fit[enlist .tcfu.m_noint; .tcfu.t7; (enlist `intervals)!enlist .tcfu.ci3];
.tst.assert["fit fewer windows emits warning mentioning 16"; any .fc._warnings like "*16*"];
.tst.assert["fit stores cs in fitted dict"; `cs in key .tcfu.fs7[`fitted][0;0]];
.tst.assert_equal["fit stored cs has 2 rows"; count (.tcfu.fs7[`fitted][0;0])`cs; 2];

/ ---------------------------------------------------------------------------
/ 5. Fit + predict contract: stored cs needs no history; predict guards
/ ---------------------------------------------------------------------------
.tcfu.t20:([]
  id:(20#`a),(16#`b);
  ds:(2020.01.01+til 20),(2020.01.05+til 16);
  y:(10f+0.5*til 20),(100f+(til 16)*1.2));
.tcfu.ci2:.fc.conformal[`n_windows`h`method!(3;2;`conformal_distribution)];

/ Fit WITHOUT intervals on no-interval model -> predict with level signals
.tcfu.fs_noci:.fc.fit[enlist .tcfu.m_noint; .tcfu.t20; ()!()];
.tst.assert_throws["predict with level after fit without intervals on no-interval model signals";
  {.fc.predict[.tcfu.fs_noci; 2; (enlist `level)!enlist 80 95]}];

/ .fc.predict rejects `intervals` option
.tst.assert_throws["predict rejects intervals key";
  {.fc.predict[.tcfu.fs_noci; 2; `level`intervals!(80 95; .tcfu.ci2)]}];

/ Level outside (0, 100) signals
.tcfu.fs_ci:.fc.fit[enlist .tcfu.m_noint; .tcfu.t20; (enlist `intervals)!enlist .tcfu.ci2];
.tst.assert_throws["conformal predict rejects level 0";
  {.fc.predict[.tcfu.fs_ci; 2; (enlist `level)!enlist 0]}];
.tst.assert_throws["conformal predict rejects level 100";
  {.fc.predict[.tcfu.fs_ci; 2; (enlist `level)!enlist 100]}];
.tst.assert_throws["conformal predict rejects negative level";
  {.fc.predict[.tcfu.fs_ci; 2; (enlist `level)!enlist -10]}];
.tst.assert_throws["conformal predict rejects null level";
  {.fc.predict[.tcfu.fs_ci; 2; (enlist `level)!enlist 0n]}];

/ Predict with level uses ONLY stored cs and NO history (drop y_long/ds_grid/n/start)
.tcfu.pr_full:.fc.predict[.tcfu.fs_ci; 2; (enlist `level)!enlist 80 95];
.tcfu.fs_nohist:(`y_long`ds_grid`n`start) _ .tcfu.fs_ci;
.tcfu.pr_nohist:.fc.predict[.tcfu.fs_nohist; 2; (enlist `level)!enlist 80 95];
.tst.assert_equal["predict uses stored cs with no history"; .tcfu.pr_nohist; .tcfu.pr_full];

/ Same check for panel model (.fc.naive)
.tcfu.fs_nv_ci:.fc.fit[enlist .fc.naive[()!()]; .tcfu.t20; (enlist `intervals)!enlist .tcfu.ci2];
.tst.assert["panel fit stores cs in panel state"; `cs in key .tcfu.fs_nv_ci[`fitted] 0];
.tcfu.pr_nv_full:.fc.predict[.tcfu.fs_nv_ci; 2; (enlist `level)!enlist 80 95];
.tcfu.pr_nv_nohist:.fc.predict[(`y_long`ds_grid`n`start) _ .tcfu.fs_nv_ci; 2; (enlist `level)!enlist 80 95];
.tst.assert_equal["panel predict uses stored cs with no history"; .tcfu.pr_nv_nohist; .tcfu.pr_nv_full];

/ Predict WITHOUT level on conformal-fitted fs returns point forecasts only
.tcfu.pr_nolv:.fc.predict[.tcfu.fs_ci; 2; ()!()];
.tst.assert_equal["conformal fit + predict without level returns point cols only";
  cols .tcfu.pr_nolv; `id`ds`no_int];

/ Predict horizon mismatch with conformal h signals
.tst.assert_throws["conformal predict rejects h != intervals.h";
  {.fc.predict[.tcfu.fs_ci; 3; (enlist `level)!enlist 80]}];
.tst.assert_throws["conformal forecast rejects h != intervals.h";
  {.fc.forecast[enlist .tcfu.m_noint; .tcfu.t20; 3; `level`intervals!(enlist 80; .tcfu.ci2)]}];

/ ---------------------------------------------------------------------------
/ 6. Exogenous columns, fallback, fitted:1b, CV edge cases
/ ---------------------------------------------------------------------------
/ Exogenous column sliced cleanly in calibration windows
.tcfu.texog:update x1:2f*y from .tcfu.t20;
.tcfu.m_exog:.fc.spec[`ex_conf;
  {[ctx;o] enlist[`r]!enlist (last ctx`y)%last ctx[`X;`x1]};
  {[f;h;fctx;lvl] enlist[`mean]!enlist (f`r)*fctx[`X;`x1]};
  `needs`intervals!(enlist `x1; `none)];
.tcfu.xfut:([]
  id:`a`a`b`b;
  ds:2020.01.21 2020.01.22 2020.01.21 2020.01.22;
  x1:40 42 240 244f);
.tcfu.fc_ex:.fc.forecast[enlist .tcfu.m_exog; .tcfu.texog; 2;
  `level`intervals`X!(enlist 80f; .tcfu.ci2; .tcfu.xfut)];
/ Perfect linear relationship -> all conformity scores 0 -> lo = hi = mean
.tst.assert_approx["exogenous conformal zero errors collapse bounds to mean";
  .tcfu.fc_ex`ex_conf_lo_80; .tcfu.fc_ex`ex_conf; 1e-12];
.tst.assert_approx["exogenous conformal hi equals mean";
  .tcfu.fc_ex`ex_conf_hi_80; .tcfu.fc_ex`ex_conf; 1e-12];

/ Selective fallback with conformal intervals
.tcfu.m_pfail:.fc.spec[`pfail;
  {[ctx;o] if[`a~ctx`id; '"boom_a"]; enlist[`last]!enlist last ctx`y};
  {[f;h;fctx;lvl] enlist[`mean]!enlist h#f`last};
  (enlist `intervals)!enlist `none];
.tcfu.fc_fb:.fc.forecast[enlist .tcfu.m_pfail; .tcfu.t20; 2;
  `level`intervals`fallback!(enlist 80f; .tcfu.ci2; .fc.naive[()!()])];
.tcfu.fc_nv:.fc.forecast[enlist .fc.naive[()!()]; .tcfu.t20; 2;
  `level`intervals!(enlist 80f; .tcfu.ci2)];
.tst.assert_approx["conformal selective fallback replaces failing series a with naive bounds";
  .tcfu.fc_fb[`pfail_lo_80] where .tcfu.fc_fb[`id]=`a;
  .tcfu.fc_nv[`naive_lo_80] where .tcfu.fc_nv[`id]=`a; 1e-12];

/ Forecast with intervals + level + fitted:1b
.tcfu.res_fit:.fc.forecast[enlist .fc.naive[()!()]; .tcfu.t20; 2;
  `level`intervals`fitted!(80 95; .tcfu.ci2; 1b)];
.tst.assert_equal["conformal forecast + fitted:1b forecast cols";
  cols .tcfu.res_fit`forecast; `id`ds`naive`naive_lo_95`naive_lo_80`naive_hi_80`naive_hi_95];
.tst.assert_equal["conformal forecast + fitted:1b fitted accessor";
  .fc.fitted_values .tcfu.res_fit; .tcfu.res_fit`fitted];

/ Cross-validation with intervals + fitted:1b + custom columns
.tcfu.tcust:([] uid:20#`u0; ts:til 20; val:10f+(0.5*til 20)+sin til 20);
.tcfu.cv_f:.fc.cross_validation[enlist .fc.naive[()!()]; .tcfu.tcust;
  `id_col`time_col`target_col`h`n_windows`level`intervals`fitted!(`uid;`ts;`val;2;2;80 95;.tcfu.ci2;1b)];
.tst.assert_equal["CV conformal + fitted:1b custom cols";
  cols .tcfu.cv_f`cv; `uid`ts`cutoff`val`naive`naive_lo_95`naive_lo_80`naive_hi_80`naive_hi_95];
.tst.assert_equal["CV conformal + fitted:1b fitted cols";
  cols .fc.cv_fitted_values .tcfu.cv_f; `uid`ts`cutoff`val`naive];

/ CV with intervals warns when n - test_size < n_windows * h + 1 (here 16 - 4 = 12 < 5*3+1 = 16? use n=14, h=2, n_win_cv=2 -> test_size=3 -> 11; ci n_windows=6, h=2 -> req 13+3=16, min 5+3=8)
.tcfu.t14:([] id:14#`s0; ds:2020.01.01+til 14; y:10f+(0.5*til 14)+sin til 14);
.tcfu.ci_w6:.fc.conformal[`n_windows`h!(6;2)];
.fc._warnings:();
.tcfu.cv_w:.fc.cross_validation[enlist .fc.naive[()!()]; .tcfu.t14;
  `h`n_windows`level`intervals!(2;2;enlist 80f;.tcfu.ci_w6)];
.tst.assert["CV conformal fewer windows warns mentioning 16"; any .fc._warnings like "*16*"];
.tst.assert_equal["CV conformal fewer windows succeeds"; count .tcfu.cv_w; 4];

/ CV start-anchored `initial` with conformal intervals (and rejection when initial < 2h+1)
.tcfu.cv_init:.fc.cross_validation[enlist .tcfu.m_noint; .tcfu.t20;
  `h`initial`step_size`level`intervals!(2;8;4;enlist 80f;.tcfu.ci2)];
.tst.assert["CV initial conformal produces lo_80/hi_80"; all `no_int_lo_80`no_int_hi_80 in cols .tcfu.cv_init];
.tst.assert_throws["CV initial conformal rejects initial < 2h+1";
  {.fc.cross_validation[enlist .tcfu.m_noint; .tcfu.t20;
    `h`initial`step_size`level`intervals!(2;4;4;enlist 80f;.tcfu.ci2)]}];

/ CV conformal rejects h != intervals.h
.tst.assert_throws["CV conformal rejects h != intervals.h";
  {.fc.cross_validation[enlist .fc.naive[()!()]; .tcfu.t20;
    `h`n_windows`level`intervals!(3;2;enlist 80f;.tcfu.ci2)]}];

/ ---------------------------------------------------------------------------
/ 7. Model-level prediction_intervals option on .fc.naive / .fc.seasonal_naive
/ ---------------------------------------------------------------------------
.tcfu._test_model_pi:{[]
  ci2:.tcfu.ci2; t20:.tcfu.t20;
  m_nv_pi:@[{.fc.naive[`alias`prediction_intervals!(`nv_pi; x)]}; ci2; {(`err; x)}];
  .tst.assert_equal["naive with prediction_intervals sets intervals:`conformal";
    $[99h=type m_nv_pi; m_nv_pi`intervals; m_nv_pi]; `conformal];
  m_nv_nil:@[{.fc.naive[(enlist `prediction_intervals)!enlist (::)]}; ::; {(`err; x)}];
  .tst.assert_equal["naive with prediction_intervals:: keeps intervals:`analytic";
    $[99h=type m_nv_nil; m_nv_nil`intervals; m_nv_nil]; `analytic];
  .tst.assert_throws["naive rejects invalid prediction_intervals";
    {.fc.naive[(enlist `prediction_intervals)!enlist 42]}];

  m_sn_pi:@[{.fc.seasonal_naive[`season_length`alias`prediction_intervals!(4; `sn_pi; x)]}; ci2; {(`err; x)}];
  .tst.assert_equal["seasonal_naive with prediction_intervals sets intervals:`conformal";
    $[99h=type m_sn_pi; m_sn_pi`intervals; m_sn_pi]; `conformal];

  if[not 99h=type m_nv_pi; :()];

  / Mixed analytic + model-level conformal in a single forecast / fit+predict / CV call
  if[.fc.has `.dist.qnorm;
    fc_mix:.fc.forecast[(.fc.naive[()!()]; m_nv_pi); t20; 2; (enlist `level)!enlist 80 95];
    fc_an_only:.fc.forecast[enlist .fc.naive[()!()]; t20; 2; (enlist `level)!enlist 80 95];
    fc_ci_only:.fc.forecast[enlist .fc.naive[(enlist `alias)!enlist `nv_pi]; t20; 2; `level`intervals!(80 95; ci2)];
    .tst.assert_approx["mixed forecast analytic naive_lo_80 matches standalone";
      fc_mix`naive_lo_80; fc_an_only`naive_lo_80; 1e-12];
    .tst.assert_approx["mixed forecast conformal nv_pi_lo_80 matches standalone";
      fc_mix`nv_pi_lo_80; fc_ci_only`nv_pi_lo_80; 1e-12];
    fs_mix:.fc.fit[(.fc.naive[()!()]; m_nv_pi); t20; ()!()];
    pr_mix:.fc.predict[fs_mix; 2; (enlist `level)!enlist 80 95];
    .tst.assert_equal["mixed fit+predict equals forecast"; pr_mix; fc_mix];
    cv_mix:.fc.cross_validation[(.fc.naive[()!()]; m_nv_pi); t20; `h`n_windows`level!(2; 2; enlist 80f)];
    cv_ci_only:.fc.cross_validation[enlist .fc.naive[(enlist `alias)!enlist `nv_pi]; t20; `h`n_windows`level`intervals!(2; 2; enlist 80f; ci2)];
    .tst.assert_approx["mixed CV conformal nv_pi_lo_80 matches standalone";
      cv_mix`nv_pi_lo_80; cv_ci_only`nv_pi_lo_80; 1e-12]];

  / Driver opts`intervals overrides model-level prediction_intervals
  ci2_err:.fc.conformal[`n_windows`h`method!(3; 2; `conformal_error)];
  fc_ovr:.fc.forecast[enlist m_nv_pi; t20; 2; `level`intervals!(enlist 80f; ci2_err)];
  fc_err_ref:.fc.forecast[enlist .fc.naive[(enlist `alias)!enlist `nv_pi]; t20; 2; `level`intervals!(enlist 80f; ci2_err)];
  .tst.assert_approx["driver intervals overrides model prediction_intervals";
    fc_ovr`nv_pi_lo_80; fc_err_ref`nv_pi_lo_80; 1e-12];

  / Fail-fast on mismatched h before .fc.fit runs
  .tcfu._ff_hits:0;
  m_cnt:.fc.spec[`cnt_pi;
    {[ctx;o] .tcfu._ff_hits+:1; enlist[`v]!enlist last ctx`y};
    {[f;h;fc;l] enlist[`mean]!enlist h#f`v};
    `opts`intervals!((enlist `prediction_intervals)!enlist ci2; `conformal)];
  .tst.assert_throws["forecast model prediction_intervals fails fast on h mismatch";
    {[m;t;d] .fc.forecast[enlist m; t; 3; (enlist `level)!enlist 80]}[m_cnt; t20]];
  .tst.assert_equal["forecast h mismatch does not invoke model fit"; .tcfu._ff_hits; 0];

  / Point-only forecast without level skips conformal calibration on short series
  t_short:([] id:4#`s0; ds:2020.01.01+til 4; y:10 12 14 16f);
  fc_pt:.[{.fc.forecast[enlist x; y; 2; ()!()]}; (m_nv_pi; t_short); {(`err; x)}];
  .tst.assert_equal["point-only forecast skips conformal calibration on short series";
    $[98h=type fc_pt; fc_pt`nv_pi; fc_pt]; 16 16f];

  / Per-series-only model (is_p=0b) with prediction_intervals across forecast, fit+predict, and refit:0b CV
  m_ps_pi:.fc.spec[`ps_pi;
    {[ctx;o] enlist[`v]!enlist last ctx`y};
    {[f;h;fc;l] enlist[`mean]!enlist h#f`v};
    `opts`forward`intervals!(
      (enlist `prediction_intervals)!enlist ci2;
      {[f;ctx;h;fc;l] enlist[`mean]!enlist h#last ctx`y};
      `conformal)];
  fc_ps:.[{.fc.forecast[enlist x; y; 2; (enlist `level)!enlist 80]}; (m_ps_pi; t20); {(`err; x)}];
  fc_ps_ref:.fc.forecast[enlist .fc.naive[(enlist `alias)!enlist `ps_pi]; t20; 2; `level`intervals!(enlist 80f; ci2)];
  .tst.assert_equal["per-series model prediction_intervals forecast matches conformal naive"; fc_ps; fc_ps_ref];
  fs_ps:.fc.fit[enlist m_ps_pi; t20; ()!()];
  .tst.assert_equal["per-series model prediction_intervals fit+predict equals forecast";
    .fc.predict[fs_ps; 2; (enlist `level)!enlist 80]; fc_ps_ref];
  cv_ps0:.[{.fc.cross_validation[enlist x; y; `h`n_windows`refit`level!(2; 2; 0b; enlist 80f)]}; (m_ps_pi; t20); {(`err; x)}];
  cv_ref0:.fc.cross_validation[enlist .fc.naive[(enlist `alias)!enlist `ps_pi]; t20; `h`n_windows`refit`level`intervals!(2; 2; 0b; enlist 80f; ci2)];
  .tst.assert_equal["per-series model prediction_intervals refit:0b CV matches conformal naive"; cv_ps0; cv_ref0];

  / Fallback model carrying its own prediction_intervals
  t12:([] id:12#`s0; ds:2020.01.01+til 12; y:1f+til 12);
  m_fail:.fc.pipeline[enlist .fc.diff 12; .fc.naive[()!()]];
  fb_pi:.fc.naive[(enlist `prediction_intervals)!enlist ci2];
  fc_fb_pi:.[{.fc.forecast[enlist x; y; 2; `level`fallback!(80 95; z)]}; (m_fail; t12; fb_pi); {(`err; x)}];
  fc_fb_ref:.fc.forecast[enlist .fc.naive[()!()]; t12; 2; `level`intervals!(80 95; ci2)];
  .tst.assert_equal["fallback with own prediction_intervals forecast matches conformal"; fc_fb_pi; fc_fb_ref];
  fs_fb_pi:.[{.fc.fit[enlist x; y; (enlist `fallback)!enlist z]}; (m_fail; t12; fb_pi); {(`err; x)}];
  pr_fb_pi:$[99h=type fs_fb_pi; @[{.fc.predict[x; 2; (enlist `level)!enlist 80 95]}; fs_fb_pi; {(`err; x)}]; fs_fb_pi];
  .tst.assert_equal["fallback with own prediction_intervals fit+predict matches conformal"; pr_fb_pi; fc_fb_ref];
  .tst.assert_throws["fallback with own prediction_intervals rejects h mismatch in predict";
    {[fs;d] .fc.predict[fs; 3; (enlist `level)!enlist 80]}[fs_fb_pi]];
  t16:([] id:16#`s0; ds:2020.01.01+til 16; y:1f+til 16);
  m_fail_cv:.fc.pipeline[enlist .fc.diff 15; .fc.naive[()!()]];
  cv_fb_pi:.[{.fc.cross_validation[enlist x; y; `h`n_windows`level`fallback!(2; 2; 80 95; z)]}; (m_fail_cv; t16; fb_pi); {(`err; x)}];
  cv_fb_ref:.fc.cross_validation[enlist .fc.naive[()!()]; t16; `h`n_windows`level`intervals!(2; 2; 80 95; ci2)];
  .tst.assert_equal["fallback with own prediction_intervals CV matches conformal"; cv_fb_pi; cv_fb_ref];

  / Analytic fallback when primary has prediction_intervals (fitted:1b fallback)
  if[.fc.has `.dist.qnorm;
    fc_an_fb:.[{.fc.forecast[enlist x; y; 2; `level`fitted`fallback!(80 95; 1b; .fc.naive[()!()])]}; (m_ps_pi; t12); {(`err; x)}];
    fc_an_ref:.fc.forecast[enlist .fc.naive[(enlist `alias)!enlist `ps_pi]; t12; 2; `level`fitted!(80 95; 1b)];
    .tst.assert_equal["fitted:1b fallback to analytic naive emits analytic intervals, not primary conformal";
      $[99h=type fc_an_fb; fc_an_fb`forecast; fc_an_fb]; fc_an_ref`forecast]];

  / CV end mode with input_size emits single conformal short-series warning (no duplicates)
  .fc._warnings:();
  .fc.cross_validation[enlist .fc.naive[()!()]; .tcfu.t14;
    `h`n_windows`input_size`level`intervals!(2; 2; 8; enlist 80f; .tcfu.ci_w6)];
  .tst.assert_equal["CV end mode with input_size emits at most one conformal warning"; count .fc._warnings; 1];
 };
.tcfu._test_model_pi[];

/ _quantile_one near-1 boundary does not index out of bounds under kdb+ 4.1 floor tolerance
.tcfu.q_near1:.fc._quantile_one[`float$til 1047; 1047; 1f - 91 * 2 xexp -53];
.tst.assert["_quantile_one near-1 is non-null"; not null .tcfu.q_near1];
.tst.assert_approx["_quantile_one near-1 matches exact linear interpolation";
  .tcfu.q_near1; 1046f * 1f - 91 * 2 xexp -53; 1e-12];
