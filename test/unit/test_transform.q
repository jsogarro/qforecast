/ Unit tests and blocker guard for Wave C7a (transforms, pipeline, exogenous features)

-1 "\nunit: transforms, pipeline, and exogenous features";

/ ---------------------------------------------------------------------------
/ Blocker guard: test_core_independent_of_mlf
/ Core loads and runs with no .mlf package on the path, and no core source
/ file under q/ or init.q references .mlf.
/ ---------------------------------------------------------------------------
.ut._no_mlf_refs:{
  qfiles:`$string key `:q;
  qfiles:qfiles where (string qfiles) like "*.q";
  paths:{hsym `$"q/",string x} each qfiles;
  if[-11h=type key `:init.q; paths,:enlist `:init.q];
  (0<count paths) and all {[p]
    txt:"\n" sv read0 p;
    (0=count ss[txt;".mlf"]) and 0=count ss[txt;"`mlf"]
   } each paths
 };

.tst.assert["test_core_independent_of_mlf: no .mlf namespace loaded";
  not `mlf in key `];
.tst.assert["test_core_independent_of_mlf: no core source references .mlf";
  .ut._no_mlf_refs[]];

/ ---------------------------------------------------------------------------
/ Local transforms: constructors, round-trips, edge cases, validation
/ ---------------------------------------------------------------------------
.ut.t_pos:([] id:(6#`a),5#`b;
  ds:(2020.01.01+til 6),2020.01.01+til 5;
  y:1.5 2.4 3.8 5.1 7.2 9.9 10 25 40 80 120f);

/ Log round-trip and symbol shorthand
.ut.tf_log:.fc.tfm_fit_transform[enlist .fc.log[()!()]; .ut.t_pos; ()!()];
.tst.assert_approx["log forward equals native log"; (.ut.tf_log`data)`y; log .ut.t_pos`y; 1e-12];
.tst.assert_approx["log round-trip identity";
  (.fc.tfm_inverse[.ut.tf_log; .ut.tf_log`data; ()!()])`y; .ut.t_pos`y; 1e-12];
.ut.tf_log_sym:.fc.tfm_fit_transform[`log; .ut.t_pos; ()!()];
.tst.assert_approx["log bare symbol shorthand"; (.ut.tf_log_sym`data)`y; (.ut.tf_log`data)`y; 1e-12];

/ Log update without refit
.ut.t_pos_upd:([] id:`a`b; ds:2020.01.07 2020.01.06; y:12.5 160f);
.tst.assert_approx["log update equals native log";
  ((.fc.tfm_update[.ut.tf_log; .ut.t_pos_upd])`data)`y; log 12.5 160f; 1e-12];

/ Non-positive values for log signal invalid_arg
.ut.t_zero:([] id:3#`a; ds:2020.01.01+til 3; y:1 0 2f);
.ut.t_neg:([] id:3#`a; ds:2020.01.01+til 3; y:1 -3 2f);
.tst.assert_throws["log rejects zero y"; {.fc.tfm_fit_transform[enlist .fc.log[()!()]; .ut.t_zero; ()!()]}];
.tst.assert_throws["log rejects negative y"; {.fc.tfm_fit_transform[enlist .fc.log[()!()]; .ut.t_neg; ()!()]}];
.tst.assert_throws["log update rejects non-positive y";
  {.fc.tfm_update[.ut.tf_log; ([] id:enlist `a; ds:enlist 2020.01.07; y:enlist 0f)]}];

/ Constant series for standard, minmax, robust (iqr & mad)
.ut.t_const:([] id:5#`c0; ds:2020.01.01+til 5; y:5#42f);
{[nm;st]
  tf:.fc.tfm_fit_transform[enlist st; .ut.t_const; ()!()];
  .tst.assert_approx["constant series ",nm," transformed to 0"; (tf`data)`y; 5#0f; 1e-12];
  inv_t:.fc.tfm_inverse[tf; tf`data; ()!()];
  .tst.assert_approx["constant series ",nm," inverse recovers 42"; inv_t`y; 5#42f; 1e-12];
 }'[("standard";"minmax";"robust_iqr";"robust_mad");
    (.fc.standard[()!()]; .fc.minmax[()!()]; .fc.robust[(enlist `scale)!enlist `iqr]; .fc.robust[(enlist `scale)!enlist `mad])];

/ High-offset constant series avoids catastrophic cancellation in standard scaler
.ut.t_bigc:([] id:3#`a; ds:2020.01.01+til 3; y:3#(1e9+0.3f));
.ut.tf_bigc:.fc.tfm_fit_transform[enlist .fc.standard[()!()]; .ut.t_bigc; ()!()];
.tst.assert_approx["standard high-offset constant series transformed to 0";
  (.ut.tf_bigc`data)`y; 3#0f; 1e-12];
.tst.assert_approx["standard high-offset constant series inverse recovers value";
  (.fc.tfm_inverse[.ut.tf_bigc; .ut.tf_bigc`data; ()!()])`y; 3#(1e9+0.3f); 1e-6];

/ Bare symbol shorthand for standard, minmax, robust
{[sym;step]
  a:.fc.tfm_fit_transform[sym; .ut.t_pos; ()!()];
  b:.fc.tfm_fit_transform[enlist step; .ut.t_pos; ()!()];
  .tst.assert_approx["shorthand ",string[sym]," matches constructor"; (a`data)`y; (b`data)`y; 1e-12];
 }'[`standard`minmax`robust; (.fc.standard[()!()]; .fc.minmax[()!()]; .fc.robust[()!()])];

/ Compound round-trip: log -> standard -> minmax
.ut.cmp3:(.fc.log[()!()]; .fc.standard[()!()]; .fc.minmax[()!()]);
.ut.tf_c3:.fc.tfm_fit_transform[.ut.cmp3; .ut.t_pos; ()!()];
.tst.assert_approx["compound log+standard+minmax round-trip";
  (.fc.tfm_inverse[.ut.tf_c3; .ut.tf_c3`data; ()!()])`y; .ut.t_pos`y; 1e-12];

/ Differences edge cases: sum lags > n signals, sum lags = n succeeds with all 0n
.ut.t_short:([] id:4#`a; ds:2020.01.01+til 4; y:1 2 3 4f);
.tst.assert_throws["diff rejects series shorter than sum lags";
  {.fc.tfm_fit_transform[enlist .fc.diff 1 4; .ut.t_short; ()!()]}];
.ut.t_exact:([] id:5#`a; ds:2020.01.01+til 5; y:1 2 3 4 5f);
.ut.tf_ex:.fc.tfm_fit_transform[enlist .fc.diff 1 4; .ut.t_exact; ()!()];
.tst.assert["diff with n = sum lags yields all 0n"; all null (.ut.tf_ex`data)`y];
.tst.assert_throws["diff rejects non-positive lag"; {.fc.diff 0}];
.tst.assert_throws["diff rejects negative lag"; {.fc.diff 1 -2}];
.tst.assert_throws["diff rejects empty lags"; {.fc.diff 0#0}];

/ Global step validation and pooled-once behavior
.ut.g_cnt:0;
.ut.g_step:.fc.global[
  {[y] .ut.g_cnt+:1; `m`s!(avg y; dev y)};
  {[st;y] (y-st`m)%st`s};
  {[st;y] (st`m)+y*st`s}];
.ut.t_3scale:([] id:(4#`s1),(4#`s2),4#`s3;
  ds:(2020.01.01+til 4),(2020.01.01+til 4),2020.01.01+til 4;
  y:1 2 3 4 10 20 30 40 1000 2000 3000 4000f);
.ut.tf_g:.fc.tfm_fit_transform[enlist .ut.g_step; .ut.t_3scale; ()!()];
.tst.assert_equal["global step fits once across 3 differently scaled series"; .ut.g_cnt; 1];
.tst.assert_approx["global step round-trip";
  (.fc.tfm_inverse[.ut.tf_g; .ut.tf_g`data; ()!()])`y; .ut.t_3scale`y; 1e-12];
.ut.tf_gu:.fc.tfm_update[.ut.tf_g; ([] id:`s1`s3; ds:2020.01.05 2020.01.05; y:5 5000f)];
.tst.assert_equal["global step update does not refit"; .ut.g_cnt; 1];
.tst.assert_throws["global rejects non-callable fit"; {.fc.global[1; {[s;y] y}; {[s;y] y}]}];
.tst.assert_throws["global rejects non-callable transform"; {.fc.global[{[y] 1}; 2; {[s;y] y}]}];
.tst.assert_throws["global rejects non-callable inverse"; {.fc.global[{[y] 1}; {[s;y] y}; 3]}];

/ Option validation
.tst.assert_throws["log unknown opt"; {.fc.log[(enlist `bad)!enlist 1]}];
.tst.assert_throws["standard unknown opt"; {.fc.standard[(enlist `bad)!enlist 1]}];
.tst.assert_throws["minmax unknown opt"; {.fc.minmax[(enlist `bad)!enlist 1]}];
.tst.assert_throws["robust invalid scale"; {.fc.robust[(enlist `scale)!enlist `bad]}];
.tst.assert_throws["tfm_fit_transform empty steps"; {.fc.tfm_fit_transform[(); .ut.t_pos; ()!()]}];
.tst.assert_throws["tfm_inverse unknown id";
  {.fc.tfm_inverse[.ut.tf_log; ([] id:enlist `zzz; ds:enlist 2020.01.01; y:enlist 1f); ()!()]}];

/ ---------------------------------------------------------------------------
/ .fc.pipeline[steps;model] integration with driver, CV, conformal, fallback
/ ---------------------------------------------------------------------------
/ 1. Log + Naive: forecast, fit+predict equality, fitted values, analytic intervals
.ut.p_log_naive:.fc.pipeline[enlist .fc.log[()!()]; .fc.naive[(enlist `alias)!enlist `log_naive]];
.ut.fc_ln:.fc.forecast[enlist .ut.p_log_naive; .ut.t_pos; 2; `level`fitted!(80 95; 1b)];
.ut.fs_ln:.fc.fit[enlist .ut.p_log_naive; .ut.t_pos; ()!()];
.ut.pr_ln:.fc.predict[.ut.fs_ln; 2; (enlist `level)!enlist 80 95];
.tst.assert_approx["pipeline log+naive forecast mean equals last y";
  (.ut.fc_ln`forecast)`log_naive; 9.9 9.9 120 120f; 1e-10];
.tst.assert_approx["pipeline log+naive fit+predict equals forecast";
  .ut.pr_ln`log_naive; (.ut.fc_ln`forecast)`log_naive; 1e-12];
.tst.assert_approx["pipeline log+naive fit+predict lo_80 equals forecast";
  .ut.pr_ln`log_naive_lo_80; (.ut.fc_ln`forecast)`log_naive_lo_80; 1e-12];
.tst.assert_approx["pipeline log+naive fitted values equal prev y";
  (.ut.fc_ln`fitted)`log_naive; 0n 1.5 2.4 3.8 5.1 7.2 0n 10 25 40 80f; 1e-10];
.ut.fc_ln_t:.ut.fc_ln`forecast;
.tst.assert["pipeline log+naive analytic intervals positive and ordered";
  all ((.ut.fc_ln_t`log_naive_lo_95) < .ut.fc_ln_t`log_naive_lo_80) and
      ((.ut.fc_ln_t`log_naive_lo_80) < .ut.fc_ln_t`log_naive) and
      ((.ut.fc_ln_t`log_naive) < .ut.fc_ln_t`log_naive_hi_80) and
      ((.ut.fc_ln_t`log_naive_hi_80) < .ut.fc_ln_t`log_naive_hi_95) and
      0f < .ut.fc_ln_t`log_naive_lo_95];

/ 2. Diff(1) + Naive: extrapolates last increment, works in CV with refit:1b and refit:0b
.ut.t_lin:([] id:10#`s0; ds:2020.01.01+til 10; y:10 12 15 19 24 30 37 45 54 64f);
.ut.p_diff_naive:.fc.pipeline[enlist .fc.diff 1; .fc.naive[(enlist `alias)!enlist `diff_naive]];
.ut.fc_dn:.fc.forecast[enlist .ut.p_diff_naive; .ut.t_lin; 3; (enlist `fitted)!enlist 1b];
/ Last diff is 64 - 54 = 10 -> next 3 forecasts: 74, 84, 94
.tst.assert_approx["pipeline diff(1)+naive forecast";
  (.ut.fc_dn`forecast)`diff_naive; 74 84 94f; 1e-10];
/ Fitted at t>=2: y[t-1] + (y[t-1] - y[t-2])
.tst.assert_approx["pipeline diff(1)+naive fitted";
  (.ut.fc_dn`fitted)`diff_naive; 0n 0n 14 18 23 29 36 44 53 63f; 1e-10];
.ut.cv_dn1:.fc.cross_validation[enlist .ut.p_diff_naive; .ut.t_lin; `h`n_windows`step_size!(2; 3; 2)];
.ut.cv_dn0:.fc.cross_validation[enlist .ut.p_diff_naive; .ut.t_lin; `h`n_windows`step_size`refit!(2; 3; 2; 0b)];
.tst.assert_approx["pipeline diff(1)+naive CV refit:0b equals refit:1b";
  .ut.cv_dn0`diff_naive; .ut.cv_dn1`diff_naive; 1e-10];

/ 3. Compound [diff(1); standard] + SeasonalNaive(4)
.ut.t_seas:([] id:16#`s0; ds:2020.01.01+til 16;
  y:10 14 11 16 12 16 13 18 14 18 15 20 16 20 17 22f);
.ut.p_ds_sn:.fc.pipeline[(.fc.diff 1; .fc.standard[()!()]);
  .fc.seasonal_naive[`season_length`alias!(4; `ds_sn)]];
.ut.fs_ds:.fc.fit[enlist .ut.p_ds_sn; .ut.t_seas; ()!()];
.ut.pr_ds:.fc.predict[.ut.fs_ds; 4; ()!()];
.ut.fc_ds:.fc.forecast[enlist .ut.p_ds_sn; .ut.t_seas; 4; ()!()];
.tst.assert_approx["pipeline diff+standard+snaive fit+predict equals forecast";
  .ut.pr_ds`ds_sn; .ut.fc_ds`ds_sn; 1e-10];
/ Differences cycle 4, -3, 5, -4 -> from last y=22: 26, 23, 28, 24? Wait: y[12..15]=16,20,17,22
/ diffs at 12..15: 16-20=-4, 20-16=4, 17-20=-3, 22-17=5 -> next 4 from 22: 18, 22, 19, 24
.tst.assert_approx["pipeline diff+standard+snaive values";
  .ut.fc_ds`ds_sn; 18 22 19 24f; 1e-10];

/ 4. Global step inside .fc.pipeline fits ONCE across all 3 series (both panel & per-series inner)
.ut.pg_cnt:0;
.ut.pg_step:.fc.global[
  {[y] .ut.pg_cnt+:1; s:dev y; `m`s!(avg y; $[s=0f; 1f; s])};
  {[st;y] (y-st`m)%st`s};
  {[st;y] (st`m)+y*st`s}];
.ut.p_g_naive:.fc.pipeline[enlist .ut.pg_step; .fc.naive[(enlist `alias)!enlist `g_naive]];
.ut.fs_gn:.fc.fit[enlist .ut.p_g_naive; .ut.t_3scale; ()!()];
.tst.assert_equal["pipeline global step fits once across 3-series panel"; .ut.pg_cnt; 1];
.ut.pr_gn:.fc.predict[.ut.fs_gn; 2; ()!()];
.tst.assert_approx["pipeline global+naive recovers per-series last values";
  .ut.pr_gn`g_naive; 4 4 40 40 4000 4000f; 1e-10];

/ Per-series-only inner model (no panel_fit) still pools global step once
.ut.ps_stub:.fc.spec[`ps_last;
  {[ctx;o] enlist[`v]!enlist last ctx`y};
  {[f;h;fctx;l] enlist[`mean]!enlist h#f`v};
  ()!()];
.ut.pg_cnt:0;
.ut.p_g_ps:.fc.pipeline[enlist .ut.pg_step; .ut.ps_stub];
.ut.fc_gps:.fc.forecast[enlist .ut.p_g_ps; .ut.t_3scale; 2; ()!()];
.tst.assert_equal["pipeline global+per-series stub fits global once"; .ut.pg_cnt; 1];
.tst.assert_approx["pipeline global+per-series stub forecast";
  .ut.fc_gps`ps_last; 4 4 40 40 4000 4000f; 1e-10];

/ 5. Pipeline + Conformal intervals
.ut.t_ci:([] id:20#`s0; ds:2020.01.01+til 20; y:10f+(0.5*til 20)+sin til 20);
.ut.ci:.fc.conformal[`n_windows`h`method!(3; 2; `conformal_distribution)];
.ut.fc_pci:.fc.forecast[enlist .fc.pipeline[enlist .fc.log[()!()]; .fc.naive[()!()]];
  .ut.t_ci; 2; `level`intervals!(80 95; .ut.ci)];
.tst.assert_equal["pipeline+conformal columns";
  cols .ut.fc_pci; `id`ds`naive`naive_lo_95`naive_lo_80`naive_hi_80`naive_hi_95];

/ 6. Pipeline + fallback when one series fails log (non-positive y)
.ut.t_fb:([] id:(4#`ok),4#`bad;
  ds:(2020.01.01+til 4),2020.01.01+til 4;
  y:1 2 4 8 -1 0 1 2f);
.ut.fc_fb:.fc.forecast[enlist .fc.pipeline[enlist .fc.log[()!()]; .fc.naive[()!()]];
  .ut.t_fb; 2; (enlist `fallback)!enlist .fc.naive[()!()]];
.tst.assert_approx["pipeline fallback replaces failing series only";
  .ut.fc_fb`naive; 2 2 8 8f; 1e-10];

/ 7. Pipeline propagates `needs` from inner model
.ut.ex_stub:.fc.spec[`ex_m;
  {[ctx;o] enlist[`v]!enlist last (ctx`y)+(ctx`X)`x1};
  {[f;h;fctx;l] enlist[`mean]!enlist (h#f`v)+(fctx`X)`x1};
  (enlist `needs)!enlist enlist `x1];
.ut.p_ex:.fc.pipeline[enlist .fc.standard[()!()]; .ut.ex_stub];
.tst.assert_equal["pipeline forwards inner model needs"; .ut.p_ex`needs; enlist `x1];

/ 8. Pipeline diff with n == sum lags rejects all-null transformed output and triggers fallback
.ut.t_d12:([] id:12#`a; ds:2020.01.01+til 12; y:1f+til 12);
.ut.p_d12:.fc.pipeline[enlist .fc.diff 12; .fc.naive[()!()]];
.tst.assert_throws["pipeline diff(12) on n=12 without fallback signals invalid_arg";
  {.fc.forecast[enlist .ut.p_d12; .ut.t_d12; 3; ()!()]}];
.ut.fc_d12_fb:.fc.forecast[enlist .ut.p_d12; .ut.t_d12; 3; (enlist `fallback)!enlist .fc.naive[()!()]];
.tst.assert_approx["pipeline diff(12) on n=12 triggers fallback to naive";
  .ut.fc_d12_fb`naive; 12 12 12f; 1e-12];

/ _pipe_order_bounds propagates null when either bound is null (scalar and vector)
.ut.ob_null:.fc._pipe_order_bounds[-5f; 0n];
.tst.assert["_pipe_order_bounds propagates null on lo=-5f, hi=0n";
  (null .ut.ob_null 0) and null .ut.ob_null 1];
.tst.assert_equal["_pipe_order_bounds vector propagates null";
  .fc._pipe_order_bounds[-5 2f; 0n 4f]; (0n 2f; 0n 4f)];

/ 9. Pipeline propagates model-level prediction_intervals across forecast, fit+predict, and CV
.ut._test_pipe_pi:{[]
  t:.ut.t_ci; ci:.ut.ci;
  pm:.fc.pipeline[enlist .fc.standard[()!()]; .fc.naive[(enlist `prediction_intervals)!enlist ci]];
  pm_ref:.fc.pipeline[enlist .fc.standard[()!()]; .fc.naive[()!()]];
  fc_p:.[{.fc.forecast[enlist x; y; 2; (enlist `level)!enlist 80 95]}; (pm; t); {(`err; x)}];
  fc_ref:.fc.forecast[enlist pm_ref; t; 2; `level`intervals!(80 95; ci)];
  .tst.assert_equal["pipeline+model prediction_intervals forecast matches driver intervals"; fc_p; fc_ref];
  fs_p:.[{.fc.fit[enlist x; y; ()!()]}; (pm; t); {(`err; x)}];
  pr_p:$[99h=type fs_p; @[{.fc.predict[x; 2; (enlist `level)!enlist 80 95]}; fs_p; {(`err; x)}]; fs_p];
  .tst.assert_equal["pipeline+model prediction_intervals fit+predict equals forecast"; pr_p; fc_ref];
  cv_p:.[{.fc.cross_validation[enlist x; y; `h`n_windows`level!(2; 2; enlist 80f)]}; (pm; t); {(`err; x)}];
  cv_ref:.fc.cross_validation[enlist pm_ref; t; `h`n_windows`level`intervals!(2; 2; enlist 80f; ci)];
  .tst.assert_equal["pipeline+model prediction_intervals CV matches driver intervals"; cv_p; cv_ref];
 };
.ut._test_pipe_pi[];

/ 10. _pipe_forward uses fitted id state when called with a different ctx`id
.ut._test_pipe_fwd_diff_id:{[]
  pm:.fc.pipeline[enlist .fc.standard[()!()]; .fc.naive[()!()]];
  ctx0:`y`ds`X`id!(10 20 30 40f; 2020.01.01+til 4; (0#`)!(); `s0);
  ctx1:`y`ds`X`id!(10 20 30 50f; 2020.01.01+til 4; (0#`)!(); `s1);
  f:(pm`fit)[ctx0; pm`opts];
  r:(pm`forward)[f; ctx1; 2; `ds`X!(2020.01.05 2020.01.06; (0#`)!()); 0#0f];
  .tst.assert_approx["_pipe_forward on different ctx id returns non-null forecast";
    r`mean; 50 50f; 1e-10];
 };
.ut._test_pipe_fwd_diff_id[];

/ ---------------------------------------------------------------------------
/ Exogenous features: unit and edge-case tests
/ ---------------------------------------------------------------------------
.ut.t_feat:([] id:(5#`a),3#`b;
  ds:(2020.01.01+til 5),2020.01.03+til 3;
  y:1 2 3 4 5 10 20 30f;
  x1:100 101 102 103 104 200 201 202f);

/ Ragged panel Fourier slice rule: [N - n_i; N) for historic, [N; N + h) for future
.ut.ff:.fc.fourier[.ut.t_feat; 1D00:00:00; 7; 2; 2];
/ Series b (len 3) historic rows match last 3 rows of series a (len 5)
.tst.assert_approx["fourier ragged slice [N-n_i;N) matches series tail";
  ((.ut.ff`df)`sin1_7) 5 6 7; ((.ut.ff`df)`sin1_7) 2 3 4; 1e-12];
/ Both series get identical future slice [N; N+h)
.tst.assert_approx["fourier future slice [N;N+h) identical across series";
  ((.ut.ff`future)`sin1_7) 0 1; ((.ut.ff`future)`sin1_7) 2 3; 1e-12];

/ Custom callable feature in time_features (dict form and pair form)
.ut.is_wknd:{[ds] `long$5<=((`int$`date$ds)-2i) mod 7i};
.ut.tf_pair:.fc.time_features[.ut.t_feat; 1D00:00:00; (`dayofweek; (`is_weekend; .ut.is_wknd)); 2];
.tst.assert_equal["time_features custom callable pair df";
  (.ut.tf_pair`df)`is_weekend; 0 0 0 1 1 0 1 1];
.tst.assert_equal["time_features custom callable pair future";
  (.ut.tf_pair`future)`is_weekend; 0 0 0 0];
.ut.tf_dict:.fc.time_features[.ut.t_feat; 1D00:00:00; (enlist `is_weekend)!enlist .ut.is_wknd; 2];
.tst.assert_equal["time_features custom callable dict df";
  (.ut.tf_dict`df)`is_weekend; 0 0 0 1 1 0 1 1];

/ Calendar boundary helpers and aliases in time_features
.ut.t_cal:([] id:4#`a; ds:2020.01.01 2020.02.29 2020.03.31 2020.12.31; y:1 2 3 4f);
.ut.tf_cal:.fc.time_features[.ut.t_cal; 1D00:00:00;
  `week`weekofyear`dayofweek`weekday`hour`minute`second`is_month_start`is_month_end`is_quarter_start`is_quarter_end`is_year_start`is_year_end; 0];
.tst.assert_equal["time_features weekofyear equals week"; (.ut.tf_cal`df)`weekofyear; (.ut.tf_cal`df)`week];
.tst.assert_equal["time_features weekday equals dayofweek"; (.ut.tf_cal`df)`weekday; (.ut.tf_cal`df)`dayofweek];
.tst.assert_equal["time_features date hour is 0"; (.ut.tf_cal`df)`hour; 0 0 0 0];
.tst.assert_equal["time_features is_month_start"; (.ut.tf_cal`df)`is_month_start; 1 0 0 0];
.tst.assert_equal["time_features is_month_end"; (.ut.tf_cal`df)`is_month_end; 0 1 1 1];
.tst.assert_equal["time_features is_quarter_start"; (.ut.tf_cal`df)`is_quarter_start; 1 0 0 0];
.tst.assert_equal["time_features is_quarter_end"; (.ut.tf_cal`df)`is_quarter_end; 0 0 1 1];
.tst.assert_equal["time_features is_year_start"; (.ut.tf_cal`df)`is_year_start; 1 0 0 0];
.tst.assert_equal["time_features is_year_end"; (.ut.tf_cal`df)`is_year_end; 0 0 0 1];

/ future_exog_to_historic h=0 returns unchanged df and empty future
.ut.fe0:.fc.future_exog_to_historic[.ut.t_feat; 1D00:00:00; enlist `x1; 0];
.tst.assert_equal["future_exog_to_historic h=0 df unchanged"; .ut.fe0`df; .ut.t_feat];
.tst.assert_equal["future_exog_to_historic h=0 future empty"; count .ut.fe0`future; 0];

/ .fc.features with spec dicts, symbol `trend, and future_exog_to_historic second (no duplicate col)
.ut.fspec_r:.fc.features[.ut.t_feat;
  (`trend;
   `step`season_length`k!(`fourier; 7; 1);
   `step`features!(`future_exog_to_historic; enlist `x1);
   `step`features!(`time_features; enlist `dayofweek));
  2];
.tst.assert_equal["features spec-dict cols unique and complete";
  asc cols .ut.fspec_r`df; asc `id`ds`y`x1`trend`sin1_7`cos1_7`dayofweek];
.tst.assert_equal["features spec-dict future cols";
  cols .ut.fspec_r`future; `id`ds`trend`sin1_7`cos1_7`x1`dayofweek];

/ .fc.features chains acc_df from earlier steps into subsequent steps
.ut.fchain:@[{.fc.features[.ut.t_feat; (`trend; `step`features!(`future_exog_to_historic; enlist `trend)); 2]}; ::; {(`err; x)}];
.tst.assert["features chains trend into future_exog_to_historic"; 99h=type .ut.fchain];
if[99h=type .ut.fchain;
  .tst.assert_approx["features chained trend df shifted by h=2";
    (.ut.fchain`df)`trend; 0n 0n 1 2 3 0n 0n 3f; 1e-12];
  .tst.assert_approx["features chained trend future";
    (.ut.fchain`future)`trend; 4 5 4 5f; 1e-12]];

/ Validation errors for feature functions
.tst.assert_throws["fourier rejects k<=0"; {.fc.fourier[.ut.t_feat; 1D00:00:00; 7; 0; 2]}];
.tst.assert_throws["fourier rejects season_length<=0"; {.fc.fourier[.ut.t_feat; 1D00:00:00; 0; 2; 2]}];
.tst.assert_throws["fourier rejects negative h"; {.fc.fourier[.ut.t_feat; 1D00:00:00; 7; 2; -1]}];
.tst.assert_throws["trend rejects negative h"; {.fc.trend[.ut.t_feat; 1D00:00:00; -1]}];
.tst.assert_throws["time_features rejects unknown feature";
  {.fc.time_features[.ut.t_feat; 1D00:00:00; enlist `not_a_feature; 2]}];
.tst.assert_throws["future_exog_to_historic rejects missing col";
  {.fc.future_exog_to_historic[.ut.t_feat; 1D00:00:00; enlist `missing_x; 2]}];
.tst.assert_throws["features rejects empty steps"; {.fc.features[.ut.t_feat; (); 2]}];
.tst.assert_throws["pipeline rejects empty steps"; {.fc.pipeline[(); .fc.naive[()!()]]}];

/ .fc.features h=0 chaining, arity/return validation, and (id, ds) future alignment
.ut.fchain0:@[{.fc.features[.ut.t_feat; (`trend; {[t;h] `df`future!(update tr2:2f*t`trend from t; 0#select id, ds from t)}); 0]}; ::; {(`err; x)}];
.tst.assert["features dependent chaining at h=0 succeeds"; 99h=type .ut.fchain0];
if[99h=type .ut.fchain0;
  .tst.assert_approx["features h=0 chained col values";
    (.ut.fchain0`df)`tr2; 2f*(.ut.fchain0`df)`trend; 1e-12]];

.tst.assert_throws["features rejects wrong-arity callable (.fc.fourier)";
  {.fc.features[.ut.t_feat; .fc.fourier; 2]}];
.tst.assert_throws["features rejects callable returning non-dict";
  {.fc.features[.ut.t_feat; {[t;h] t}; 2]}];

.ut.t_uns:([] id:`b`b`a`a; ds:2020.01.01 2020.01.02 2020.01.01 2020.01.02; y:10 20 1 2f);
.ut.f_rev_step:{[t;h]
  df:update tag:?[t[`id]=`a; 1f; 2f] from t;
  fut:([] id:`b`b`a`a; ds:2020.01.03 2020.01.04 2020.01.03 2020.01.04; tag:200 201 100 101f);
  `df`future!(df; fut)
 };
.ut.f_al:@[{.fc.features[.ut.t_uns; (`trend; .ut.f_rev_step); 2]}; ::; {(`err; x)}];
.tst.assert["features aligns reversed future rows by (id, ds)"; 99h=type .ut.f_al];
if[99h=type .ut.f_al;
  .tst.assert_approx["features aligned future tag matches (id, ds)";
    (.ut.f_al`future)`tag; 100 101 200 201f; 1e-12]];

/ ---------------------------------------------------------------------------
/ Phase 3 edge cases: global pipeline CV & conformal calibration, local-only
/ pipeline peach/no-panel, masked leading X, fitted-key pipeline, chained diff
/ length, tfm_inverse fitted ds alignment, features hardening
/ ---------------------------------------------------------------------------
/ Global pipeline rejects misaligned cutoffs in CV and preserves pooled calibration in conformal
.ut.g_step:.fc.global[
  {[y] s:dev y; `m`s!(avg y; $[0f=s; 1f; s])};
  {[st;y] (y-st`m)%st`s};
  {[st;y] (st`m)+y*st`s}];
.ut.p_glob:.fc.pipeline[enlist .ut.g_step; .fc.naive[()!()]];
.ut.t_mis_cv:([] id:(10#`a),8#`b; ds:(2020.01.01+til 10),2020.01.01+til 8; y:(1f+til 10),100f+10f*til 8);
.tst.assert_throws_like["global pipeline CV rejects misaligned cutoffs";
  {.fc.cross_validation[enlist .ut.p_glob; .ut.t_mis_cv; `h`n_windows!(2; 2)]}; "*aligned cutoffs*"];

/ Global pipeline conformal fit uses pooled panel calibration (not per-series!)
.ut._gfit_n:0;
.ut.g_cnt:.fc.global[
  {[y] .ut._gfit_n+:1; `m`s!(avg y; 1f)};
  {[st;y] y-st`m};
  {[st;y] y+st`m}];
.ut.p_gcnt:.fc.pipeline[enlist .ut.g_cnt; .fc.naive[()!()]];
.ut.t_al_ci:([] id:(10#`a),10#`b; ds:(2020.01.01+til 10),2020.01.01+til 10; y:(1f+til 10),100f+10f*til 10);
.ut.ci_g:.fc.conformal[`n_windows`h!(2; 2)];
.ut._gfit_n:0;
.ut.fs_gci:.fc.fit[enlist .ut.p_gcnt; .ut.t_al_ci; (enlist `intervals)!enlist .ut.ci_g];
/ 1 full panel fit + 2 pooled calibration windows = 3 global fits (NOT 1 + 4 per-series!)
.tst.assert_equal["global pipeline conformal fit pools calibration windows (3 global fits)"; .ut._gfit_n; 3];

/ Local-only pipeline wrapping per-series-only model does NOT attach panel_fit/panel_predict
.ut.m_ps_only:.fc.spec[`ps_only; {[c;o] `v`fitted!(last c`y; prev c`y)}; {[f;h;fc;l] enlist[`mean]!enlist h#f`v}; ()!()];
.ut.p_loc_ps:.fc.pipeline[enlist .fc.standard[()!()]; .ut.m_ps_only];
.tst.assert["local pipeline wrapping per-series model omits panel_fit"; not `panel_fit in key .ut.p_loc_ps];
/ Pipeline attaches fitted hook even when inner model stores `fitted in state without a `fitted hook
.tst.assert["pipeline attaches fitted hook for state-fitted models"; `fitted in key .ut.p_loc_ps];
.ut.fv_ps:.fc.fitted_values .fc.fit[enlist .ut.p_loc_ps; .ut.t_al_ci; ()!()];
.tst.assert_approx["pipeline fitted_values works for inner model storing state`fitted";
  1_((.ut.fv_ps`ps_only) where (.ut.fv_ps`id)=`a); 1 2 3 4 5 6 7 8 9f; 1e-12];

/ Chained .fc.diff validates effective non-null length (not raw length)
.tst.assert_throws["chained diff(2), diff(3) rejects n=4 (effective 2 < 3)";
  {.fc.tfm_fit_transform[(.fc.diff 2; .fc.diff 3); ([] id:4#`a; ds:2020.01.01+til 4; y:1 2 3 4f); ()!()]}];

/ tfm_inverse fitted:1b aligns by requested ds subset
.ut.tf_d1:.fc.tfm_fit_transform[enlist .fc.diff 1; ([] id:5#`a; ds:2020.01.01+til 5; y:10 13 17 22 28f); ()!()];
.ut.sub_f:([] id:2#`a; ds:2020.01.03 2020.01.05; y:4 6f);
.tst.assert_approx["tfm_inverse fitted:1b aligns subset by ds";
  (.fc.tfm_inverse[.ut.tf_d1; .ut.sub_f; (enlist `fitted)!enlist 1b])`y; 17 28f; 1e-12];

/ tfm_inverse with sample_id inverts each simulation trajectory independently and preserves sample_id
.ut.sim_d:([] id:4#`a; ds:2020.01.06 2020.01.07 2020.01.06 2020.01.07; sample_id:0 0 1 1; y:1 1 2 2f);
.ut.sim_inv:.fc.tfm_inverse[.ut.tf_d1; .ut.sim_d; ()!()];
.tst.assert_equal["tfm_inverse preserves sample_id col"; .ut.sim_inv`sample_id; 0 0 1 1];
.tst.assert_approx["tfm_inverse inverts each sample_id trajectory independently";
  .ut.sim_inv`y; 29 30 30 32f; 1e-12];

/ Global pipeline with integer refit:1 matches refit:1b (stays pooled)
.ut.cv_g1b:.fc.cross_validation[enlist .ut.p_glob; .ut.t_al_ci; `h`refit!(2; 1b)];
.ut.cv_g1i:.fc.cross_validation[enlist .ut.p_glob; .ut.t_al_ci; `h`refit!(2; 1)];
.tst.assert_equal["global pipeline CV refit:1 matches refit:1b"; .ut.cv_g1i; .ut.cv_g1b];

/ _pipe_panel_fit masks dropped leading X rows to 0n
.ut._seen_x0:0f;
.ut.m_xchk:.fc.spec[`xchk;
  {[c;o] enlist[`v]!enlist last c`y};
  {[f;h;fc;l] enlist[`mean]!enlist h#f`v};
  `needs`panel_fit`panel_predict!(enlist `x1;
    {[p;o] .ut._seen_x0:(p[`X;`x1])[0;0]; `ids`v!(p`ids; (count p`ids)#1f)};
    {[st;h;fc;l] `mean`lo`hi!(h#enlist st`v; (); ())})];
.ut.p_xchk:.fc.pipeline[enlist .fc.diff 1; .ut.m_xchk];
.fc.fit[enlist .ut.p_xchk; ([] id:4#`a; ds:2020.01.01+til 4; y:1 2 3 4f; x1:10 20 30 40f); ()!()];
.tst.assert["_pipe_panel_fit masks dropped leading X row to 0n"; null .ut._seen_x0];

/ features.q Phase 3 fixes: duplicate overwrite, duplicate (id,ds) check, calendar anchor, bool exog, step validation, enum id
.ut.t_ex_ov:update trend:100f from .ut.t_feat;
.ut.r_ov:.fc.trend[.ut.t_ex_ov; 1D00:00:00; 2];
.tst.assert_equal["trend overwrites existing trend col without duplicate col name";
  count cols .ut.r_ov`df; count distinct cols .ut.r_ov`df];
.tst.assert_throws["fourier rejects duplicate (id, ds)";
  {.fc.fourier[([] id:`a`a; ds:2020.01.01 2020.01.01; y:1 2f); 1D00:00:00; 7; 1; 1]}];
.tst.assert_throws["trend rejects duplicate (id, ds)";
  {.fc.trend[([] id:`a`a; ds:2020.01.01 2020.01.01; y:1 2f); 1D00:00:00; 1]}];
.tst.assert_throws["future_exog_to_historic rejects sub-daily freq on date col";
  {.fc.future_exog_to_historic[.ut.t_feat; 0D06:00:00; enlist `x1; 2]}];
.ut.t_jan30:([] id:3#`a; ds:2020.01.30 2020.02.29 2020.03.30; y:1 2 3f; x1:10 20 30f);
.ut.fe_cal:.fc.future_exog_to_historic[.ut.t_jan30; `month; enlist `x1; 2];
.tst.assert_approx["future_exog_to_historic preserves Jan 30 calendar anchor across Feb 29 -> Mar 30";
  (.ut.fe_cal`df)`x1; 0n 0n 10f; 1e-12];
.ut.t_bool:update b:10101010b from .ut.t_feat;
.ut.fe_bool:.fc.future_exog_to_historic[.ut.t_bool; 1D00:00:00; enlist `b; 2];
.tst.assert["future_exog_to_historic boolean exog uses 0n (not 0b) for missing historic rows";
  all null ((.ut.fe_bool`df)`b) 0 1];
.tst.assert_throws["features rejects unknown key in step dict";
  {.fc.features[.ut.t_feat; enlist `step`bogus!(`trend; 1); 2]}];
.tst.assert_throws["features rejects unary primitive callable";
  {.fc.features[.ut.t_feat; count; 2]}];
