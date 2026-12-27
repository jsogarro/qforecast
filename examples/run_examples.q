/ run_examples.q — Executable verification of every API reference example
/ Usage: QSTATS_LIB=/path/to/qstats/src/load.q q examples/run_examples.q -q
/        QSTATS_LIB=/path/to/qstats/src/load.q "$PEACHQ_Q" examples/run_examples.q

{[p]
  if[0<count p;
    q0:getenv `QSTATS_QUIET;
    setenv[`QSTATS_QUIET;enlist "1"];
    r:@[{system "l ",x;`ok};p;{x}];
    setenv[`QSTATS_QUIET;q0];
    if[not r~`ok; -2 "ERROR: failed loading ",p,": ",r; exit 1]];
 } getenv `QSTATS_LIB;

{[p]
  r:@[{system "l ",x;`ok};p;{x}];
  if[not r~`ok; -2 "ERROR: failed loading ",p,": ",r; exit 1];
 } {$[count x;x;"q/load.q"]} getenv `QFORECAST_LIB;

{[p]
  r:@[{system "l ",x;`ok};p;{x}];
  if[not r~`ok; -2 "ERROR: failed loading ",p,": ",r; exit 1];
 } {$[count x;x;"sf/q/load.q"]} getenv `QFORECAST_SF_LIB;

.ex.ok:1b;
.ex.cnt:0;
.ex.check:{[nm;got;want]
  .ex.cnt+:1;
  if[not got~want;
    .ex.ok:0b;
    -2 "EXAMPLE FAIL [",nm,"]: got=",(-3!got)," want=",-3!want];
 };

/ .fc.validate
.ex.check["validate"; .fc.validate[1b; "positive length required"]; 1b];

/ .fc.require, .fc.has, .fc.need, .fc.register
.ex.check["require"; .fc.require[`qforecast; `.fc.panel`.fc.step]; 1b];
.ex.check["has"; .fc.has `.fc.validate`.fc.panel; 1b];
.ex.check["need"; .fc.need[`.fc.panel; "example check"]; 1b];
.ex.check["register"; .fc.register[`ex; `demo_ctor; `.fc.validate; {[o] o}]; 1b];
.ex.check["register call"; .ex.demo_ctor[(enlist `k)!enlist 1]; (enlist `k)!enlist 1];

/ .fc.step
.ex.check["step"; .fc.step[2020.01.31; `month; 0 1 2]; 2020.01.31 2020.02.29 2020.03.31];

/ .fc.freq_infer
.ex.check["freq_infer"; .fc.freq_infer 2020.01.01 2020.01.02 2020.01.05; 1D00:00:00];

/ .fc.id_time_grid, .fc.fill_gaps, .fc.future_frame
.ex.t1:([] id:`a`a`b; ds:2020.01.01 2020.01.03 2020.01.02; y:1 3 10f);
.ex.check["id_time_grid";
  .fc.id_time_grid[.ex.t1; 1D00:00:00; ()!()];
  ([] id:`a`a`a`b`b; ds:2020.01.01 2020.01.02 2020.01.03 2020.01.02 2020.01.03)];
.ex.check["fill_gaps";
  .fc.fill_gaps[.ex.t1; 1D00:00:00; ()!()];
  ([] id:`a`a`a`b`b; ds:2020.01.01 2020.01.02 2020.01.03 2020.01.02 2020.01.03; y:1 0n 3 10 0nf)];
.ex.check["future_frame";
  .fc.future_frame[.ex.t1; 2; (enlist `freq)!enlist 1D00:00:00];
  ([] id:`a`a`b`b; ds:2020.01.04 2020.01.05 2020.01.03 2020.01.04)];

/ .fc.panel and .fc.unpanel
.ex.t2:([] id:`a`a`b; ds:2020.01.01 2020.01.02 2020.01.02; y:1 2 10f);
.ex.p:.fc.panel[.ex.t2; ()!()];
.ex.check["panel"; .ex.p`Y; (1 0nf; 2 10f)];
.ex.check["unpanel"; .fc.unpanel[.ex.p; enlist .ex.p`Y; enlist `y]; .ex.t2];

/ .fc.to_ref_names and .fc.from_ref_names
.ex.check["to_ref_names";
  .fc.to_ref_names `id`ds`seasonal_naive_lo_90;
  `unique_id`ds,enlist `$"seasonal_naive-lo-90"];
.ex.check["from_ref_names";
  .fc.from_ref_names (`unique_id;`ds;`$"AutoETS-hi-95");
  `id`ds`AutoETS_hi_95];

/ .fc.spec, .fc.naive, .fc.seasonal_naive
.ex.m_cust:.fc.spec[`last_val;
  {[c;o] enlist[`v]!enlist last c`y};
  {[f;h;fc;l] enlist[`mean]!enlist h#f`v};
  ()!()];
.ex.check["spec"; .ex.m_cust`alias; `last_val];
.ex.check["naive"; (.fc.naive[()!()])`alias; `naive];
.ex.check["seasonal_naive"; (.fc.seasonal_naive[(enlist `season_length)!enlist 4])`alias; `seasonal_naive];

/ .fc.fit, .fc.predict, .fc.forecast, .fc.fitted_values
.ex.t3:([] id:`a`a`a`b`b`b; ds:(2020.01.01+til 3),2020.01.01+til 3; y:1 2 3 10 12 14f);
.ex.fs:.fc.fit[enlist .fc.naive[()!()]; .ex.t3; ()!()];
.ex.check["fit"; .ex.fs`ids; `a`b];
.ex.check["predict"; (.fc.predict[.ex.fs; 2; ()!()])`naive; 3 3 14 14f];
.ex.check["forecast"; (.fc.forecast[enlist .fc.naive[()!()]; .ex.t3; 2; ()!()])`naive; 3 3 14 14f];
.ex.check["fitted_values"; (.fc.fitted_values .ex.fs)`naive; 0n 1 2 0n 10 12f];

/ Forecast with analytic intervals and fitted:1b when qstats is loaded
if[.fc.has `.dist.qnorm;
  .ex.ms:(.fc.naive[()!()]; .fc.seasonal_naive[(enlist `season_length)!enlist 2]);
  .ex.res:.fc.forecast[.ex.ms; .ex.t3; 2; `level`fitted!(80 95; 1b)];
  .ex.check["forecast intervals cols";
    cols .ex.res`forecast;
    `id`ds`naive`naive_lo_80`naive_lo_95`naive_hi_80`naive_hi_95`seasonal_naive`seasonal_naive_lo_80`seasonal_naive_lo_95`seasonal_naive_hi_80`seasonal_naive_hi_95];
  .ex.check["forecast fitted accessor"; .fc.fitted_values .ex.res; .ex.res`fitted];
 ];

/ .fc.cv_splits, .fc.cross_validation, .fc.cv_fitted_values
.ex.t4:([] id:14#`s0; ds:2020.01.01+til 14; y:1f+til 14);
.ex.p4:.fc.panel[.ex.t4; ()!()];
.ex.sp_end:.fc.cv_splits[.ex.p4; `h`n_windows`step_size!(2; 3; 2)];
.ex.check["cv_splits end-anchored"; .ex.sp_end`train_end; 8 10 12];
.ex.sp_init:.fc.cv_splits[.ex.p4; `h`initial`step_size!(2; 5; 3)];
.ex.check["cv_splits start-anchored expanding"; (.ex.sp_init`train_end)-.ex.sp_init`train_start; 5 8 11];
.ex.sp_sl:.fc.cv_splits[.ex.p4; `h`initial`step_size`input_size!(2; 5; 3; 5)];
.ex.check["cv_splits start-anchored sliding"; .ex.sp_sl`train_start; 0 3 6];
.ex.cv:.fc.cross_validation[enlist .fc.naive[()!()]; .ex.t4; `h`n_windows`step_size!(2; 3; 2)];
.ex.check["cross_validation naive"; .ex.cv`naive; 8 8 10 10 12 12f];
.ex.cv_r2:.fc.cross_validation[enlist .fc.naive[()!()]; .ex.t4; `h`n_windows`step_size`refit!(2; 3; 2; 2)];
.ex.check["cross_validation refit:2"; .ex.cv_r2`naive; 8 8 10 10 12 12f];
.ex.t5:([] id:10#`s0; ds:2020.01.01+til 10; y:1f+til 10);
.ex.cv_f:.fc.cross_validation[enlist .fc.naive[()!()]; .ex.t5; `h`n_windows`step_size`fitted!(2; 2; 2; 1b)];
.ex.check["cv_fitted_values count"; count .fc.cv_fitted_values .ex.cv_f; 14];
.ex.check["cv_fitted_values accessor"; .fc.cv_fitted_values .ex.cv_f; .ex.cv_f`fitted];
if[.fc.has `.dist.qnorm;
  .ex.cv_lv:.fc.cross_validation[
    (.fc.naive[()!()]; .fc.seasonal_naive[(enlist `season_length)!enlist 4]);
    .ex.t4; `h`n_windows`step_size`level!(2; 2; 2; 80 95)];
  .ex.check["cross_validation intervals cols";
    cols .ex.cv_lv;
    `id`ds`cutoff`y`naive`naive_lo_80`naive_lo_95`naive_hi_80`naive_hi_95`seasonal_naive`seasonal_naive_lo_80`seasonal_naive_lo_95`seasonal_naive_hi_80`seasonal_naive_hi_95];
 ];

/ .fc.conformal with .fc.fit, .fc.predict, .fc.forecast, and .fc.cross_validation
.ex.ci:.fc.conformal[`n_windows`h`method!(3; 2; `conformal_distribution)];
.ex.check["conformal spec"; .ex.ci; `n_windows`h`method!(3; 2; `conformal_distribution)];
.ex.t6:([] id:20#`s0; ds:2020.01.01+til 20; y:10f+(0.5*til 20)+sin til 20);
.ex.fs_ci:.fc.fit[enlist .fc.naive[()!()]; .ex.t6; (enlist `intervals)!enlist .ex.ci];
.ex.pr_ci:.fc.predict[.ex.fs_ci; 2; (enlist `level)!enlist 80 95];
.ex.fc_ci:.fc.forecast[enlist .fc.naive[()!()]; .ex.t6; 2; `level`intervals!(80 95; .ex.ci)];
.ex.check["conformal predict cols";
  cols .ex.pr_ci; `id`ds`naive`naive_lo_95`naive_lo_80`naive_hi_80`naive_hi_95];
.ex.check["conformal fit+predict equals forecast"; .ex.pr_ci; .ex.fc_ci];
.ex.ci_err:.fc.conformal[`n_windows`h`method!(3; 2; `conformal_error)];
.ex.cv_ci:.fc.cross_validation[enlist .fc.naive[()!()]; .ex.t6;
  `h`n_windows`level`intervals!(2; 2; enlist 80f; .ex.ci_err)];
.ex.check["conformal cross_validation cols";
  cols .ex.cv_ci; `id`ds`cutoff`y`naive`naive_lo_80`naive_hi_80];

/ qforecast.sf baselines: .sf.naive, .sf.seasonal_naive, .sf.rwd, .sf.historic_average,
/ .sf.window_average, .sf.seasonal_window_average, .sf.constant, .sf.zero, .sf.nan
.ex.tsf1:([] id:4#`s0; ds:2020.01.01+til 4; y:10 12 14 16f);
.ex.check["sf.naive"; (.fc.forecast[enlist .sf.naive[()!()]; .ex.tsf1; 2; ()!()])`naive; 16 16f];
.ex.tsf2:([] id:4#`s0; ds:2020.01.01+til 4; y:10 20 12 22f);
.ex.check["sf.seasonal_naive";
  (.fc.forecast[enlist .sf.seasonal_naive[(enlist `season_length)!enlist 2]; .ex.tsf2; 3; ()!()])`seasonal_naive;
  12 22 12f];
.ex.tsf3:([] id:5#`s0; ds:2020.01.01+til 5; y:10 12 14 16 18f);
.ex.check["sf.rwd"; (.fc.forecast[enlist .sf.rwd[()!()]; .ex.tsf3; 3; ()!()])`rwd; 20 22 24f];
.ex.tsf4:([] id:4#`s0; ds:2020.01.01+til 4; y:10 20 30 40f);
.ex.check["sf.historic_average";
  (.fc.forecast[enlist .sf.historic_average[()!()]; .ex.tsf4; 2; ()!()])`historic_average;
  25 25f];
.ex.tsf5:([] id:5#`s0; ds:2020.01.01+til 5; y:2 4 6 8 10f);
.ex.check["sf.window_average";
  (.fc.forecast[enlist .sf.window_average[(enlist `window_size)!enlist 3]; .ex.tsf5; 2; ()!()])`window_average;
  8 8f];
.ex.tsf6:([] id:6#`s0; ds:2020.01.01+til 6; y:10 20 12 22 14 24f);
.ex.check["sf.seasonal_window_average";
  (.fc.forecast[enlist .sf.seasonal_window_average[`season_length`window_size!(2; 2)]; .ex.tsf6; 3; ()!()])`seasonal_window_average;
  13 23 13f];
.ex.tsf7:([] id:3#`s0; ds:2020.01.01+til 3; y:1 2 3f);
.ex.check["sf.constant";
  (.fc.forecast[enlist .sf.constant[(enlist `constant)!enlist 7.5]; .ex.tsf7; 2; ()!()])`constant;
  7.5 7.5f];
.ex.check["sf.zero"; (.fc.forecast[enlist .sf.zero[()!()]; .ex.tsf7; 2; ()!()])`zero; 0 0f];
.ex.check["sf.nan"; all null (.fc.forecast[enlist .sf.nan[()!()]; .ex.tsf7; 2; ()!()])`nan; 1b];
if[.fc.has `.dist.qnorm;
  .ex.sf_res:.fc.forecast[(.sf.rwd[()!()]; .sf.historic_average[()!()]);
    .ex.t6; 2; `level`fitted!(80 95; 1b)];
  .ex.check["sf analytic intervals cols";
    cols .ex.sf_res`forecast;
    `id`ds`rwd`rwd_lo_80`rwd_lo_95`rwd_hi_80`rwd_hi_95`historic_average`historic_average_lo_80`historic_average_lo_95`historic_average_hi_80`historic_average_hi_95];
  .ex.sf_ci:.fc.conformal[`n_windows`h`method!(2; 2; `conformal_distribution)];
  .ex.sf_wa_ci:.fc.forecast[enlist .sf.window_average[(enlist `window_size)!enlist 4];
    .ex.t6; 2; `level`intervals!(80 95; .ex.sf_ci)];
  .ex.check["sf window_average conformal cols";
    cols .ex.sf_wa_ci;
    `id`ds`window_average`window_average_lo_95`window_average_lo_80`window_average_hi_80`window_average_hi_95];
 ];

-1 $[.ex.ok; "EXAMPLES OK (",string[.ex.cnt],"/",string[.ex.cnt],")"; "EXAMPLES FAILED"];
exit $[.ex.ok; 0; 1];
