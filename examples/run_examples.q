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

{[p]
  r:@[{system "l ",x;`ok};p;{x}];
  if[not r~`ok; -2 "ERROR: failed loading ",p,": ",r; exit 1];
 } {$[count x;x;"hts/q/load.q"]} getenv `QFORECAST_HTS_LIB;

{[p]
  r:@[{system "l ",x;`ok};p;{x}];
  if[not r~`ok; -2 "ERROR: failed loading ",p,": ",r; exit 1];
 } {$[count x;x;"mlf/q/load.q"]} getenv `QFORECAST_MLF_LIB;

{[p]
  r:@[{system "l ",x;`ok};p;{x}];
  if[not r~`ok; -2 "ERROR: failed loading ",p,": ",r; exit 1];
 } {$[count x;x;"prophet/q/load.q"]} getenv `QFORECAST_PROPHET_LIB;

if[not .fc.has `.dist.qnorm;
  -2 "ERROR: full examples require qstats (.dist.qnorm)";
  exit 1];

.ex.ok:1b;
.ex.cnt:0;
.ex.check:{[nm;got;want]
  .ex.cnt+:1;
  if[not got~want;
    .ex.ok:0b;
    -2 "EXAMPLE FAIL [",nm,"]: got=",(-3!got)," want=",-3!want];
 };

.ex.approx:{[a;b;tol]
  if[not (type tol) in -5 -6 -7 -8 -9h; :0b];
  if[not (not null tol) and (tol>=0f) and tol<0w; :0b];
  ta:type a; tb:type b;
  ok_s:(ta in -5 -6 -7 -8 -9h) and tb in -5 -6 -7 -8 -9h;
  ok_v:(ta in 5 6 7 8 9h) and (tb in 5 6 7 8 9h) and (0<count a) and (count a)=count b;
  if[not ok_s or ok_v; :0b];
  af:`float$a; bf:`float$b;
  if[(any null af) or (any null bf) or (any 0w=abs af) or any 0w=abs bf; :0b];
  d:abs af-bf;
  (not any null d) and all tol>d
 };

/ .fc.validate
.ex.check["validate"; .fc.validate[1b; "positive length required"]; 1b];

/ .fc.require, .fc.has, .fc.need, .fc.register
.ex.check["require"; .fc.require[`qforecast; `.fc.panel`.fc.step]; 1b];
.ex.check["has"; .fc.has `.fc.validate`.fc.panel; 1b];
.ex.check["need"; .fc.need[`.fc.panel; "example check"]; 1b];
.ex.check["register"; .fc.register[`ex; `demo_ctor; `.fc.validate; {[o] o}]; 1b];
.ex.check["register call"; .ex.demo_ctor[(enlist `k)!enlist 1]; (enlist `k)!enlist 1];
.fc._registry:(enlist `.ex.demo_ctor) _ .fc._registry;
![`.ex; (); 0b; enlist `demo_ctor];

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
.ex.m_pan:.fc.spec[`zero_pan;
  {[c;o] enlist[`n]!enlist count c`y};
  {[f;h;fc;l] `mean`lo`hi!(h#0f; (count l)#enlist h#-1f; (count l)#enlist h#1f)};
  `panel_fit`panel_predict`intervals!(
    {[p;o] enlist[`ids]!enlist p`ids};
    {[s;h;fc;l] mm:h#enlist (count s`ids)#0f; `mean`lo`hi!(mm; (count l)#enlist mm-1f; (count l)#enlist mm+1f)};
    `analytic)];
.ex.check["panel_predict level list contract";
  (.fc.forecast[enlist .ex.m_pan; ([] id:`a`a`b`b; ds:1 2 1 2; y:1 2 3 4f); 2; (enlist `level)!enlist 80])`zero_pan_lo_80;
  -1 -1 -1 -1f];
.ex.check["naive"; (.fc.naive[()!()])`alias; `naive];
.ex.check["seasonal_naive"; (.fc.seasonal_naive[(enlist `season_length)!enlist 4])`alias; `seasonal_naive];
.ex.check["required season_length";
  @[.fc.seasonal_naive; ()!(); {x}];
  "invalid_arg: season_length is required"];

/ .fc.fit, .fc.predict, .fc.forecast, .fc.fitted_values
.ex.t3:([] id:`a`a`a`b`b`b; ds:(2020.01.01+til 3),2020.01.01+til 3; y:1 2 3 10 12 14f);
.ex.fs:.fc.fit[enlist .fc.naive[()!()]; .ex.t3; ()!()];
.ex.check["fit"; .ex.fs`ids; `a`b];
.ex.check["predict"; (.fc.predict[.ex.fs; 2; ()!()])`naive; 3 3 14 14f];
.ex.check["forecast"; (.fc.forecast[enlist .fc.naive[()!()]; .ex.t3; 2; ()!()])`naive; 3 3 14 14f];
.ex.check["fitted_values"; (.fc.fitted_values .ex.fs)`naive; 0n 1 2 0n 10 12f];

/ Forecast with analytic intervals and fitted:1b
.ex.ms:(.fc.naive[()!()]; .fc.seasonal_naive[(enlist `season_length)!enlist 2]);
.ex.res:.fc.forecast[.ex.ms; .ex.t3; 2; `level`fitted!(80 95; 1b)];
.ex.check["forecast intervals cols";
  cols .ex.res`forecast;
  `id`ds`naive`naive_lo_80`naive_lo_95`naive_hi_80`naive_hi_95`seasonal_naive`seasonal_naive_lo_80`seasonal_naive_lo_95`seasonal_naive_hi_80`seasonal_naive_hi_95];
.ex.check["forecast fitted accessor"; .fc.fitted_values .ex.res; .ex.res`fitted];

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
.ex.cv_lv:.fc.cross_validation[
  (.fc.naive[()!()]; .fc.seasonal_naive[(enlist `season_length)!enlist 4]);
  .ex.t4; `h`n_windows`step_size`level!(2; 2; 2; 80 95)];
.ex.check["cross_validation intervals cols";
  cols .ex.cv_lv;
  `id`ds`cutoff`y`naive`naive_lo_80`naive_lo_95`naive_hi_80`naive_hi_95`seasonal_naive`seasonal_naive_lo_80`seasonal_naive_lo_95`seasonal_naive_hi_80`seasonal_naive_hi_95];

/ .fc.conformal with .fc.fit, .fc.predict, .fc.forecast, and .fc.cross_validation
.ex.ci:.fc.conformal[`n_windows`h`method!(3; 2; `conformal_distribution)];
.ex.check["conformal spec"; .ex.ci; `n_windows`h`method!(3; 2; `conformal_distribution)];
.ex.t6:([] id:20#`s0; ds:2020.01.01+til 20; y:10f+(0.5*til 20)+sin til 20);
.ex.fs_ci:.fc.fit[enlist .fc.naive[()!()]; .ex.t6; (enlist `intervals)!enlist .ex.ci];
.ex.pr_ci:.fc.predict[.ex.fs_ci; 2; (enlist `level)!enlist 80 95];
.ex.fc_ci:.fc.forecast[enlist .fc.naive[()!()]; .ex.t6; 2; `level`intervals!(80 95; .ex.ci)];
.ex.fc_ci_fit:.fc.forecast[enlist .fc.naive[()!()]; .ex.t6; 2; `level`fitted`intervals!(80 95; 1b; .ex.ci)];
.ex.check["conformal fitted table has point values only";
  cols .ex.fc_ci_fit`fitted; `id`ds`y`naive];
.ex.check["conformal predict cols";
  cols .ex.pr_ci; `id`ds`naive`naive_lo_95`naive_lo_80`naive_hi_80`naive_hi_95];
.ex.check["conformal fit+predict equals forecast"; .ex.pr_ci; .ex.fc_ci];
.ex.ci_err:.fc.conformal[`n_windows`h`method!(3; 2; `conformal_error)];
.ex.cv_ci:.fc.cross_validation[enlist .fc.naive[()!()]; .ex.t6;
  `h`n_windows`level`intervals!(2; 2; enlist 80f; .ex.ci_err)];
.ex.check["conformal cross_validation cols";
  cols .ex.cv_ci; `id`ds`cutoff`y`naive`naive_lo_80`naive_hi_80];

/ Target transforms and pipeline: .fc.log, .fc.diff, .fc.standard, .fc.minmax, .fc.robust,
/ .fc.global, .fc.tfm_fit_transform, .fc.tfm_inverse, .fc.tfm_update, .fc.pipeline
.ex.tt1:([] id:3#`a; ds:2020.01.01+til 3; y:1 2 4f);
.ex.tf_log:.fc.tfm_fit_transform[enlist .fc.log[()!()]; .ex.tt1; ()!()];
.ex.check["log round-trip"; .ex.approx[(.fc.tfm_inverse[.ex.tf_log; .ex.tf_log`data; ()!()])`y; 1 2 4f; 1e-12]; 1b];

.ex.tt2:([] id:5#`a; ds:2020.01.01+til 5; y:10 12 15 19 24f);
.ex.tf_diff:.fc.tfm_fit_transform[enlist .fc.diff 1; .ex.tt2; ()!()];
.ex.check["diff forward"; (.ex.tf_diff`data)`y; 0n 2 3 4 5f];
.ex.check["tfm_inverse diff forecast";
  (.fc.tfm_inverse[.ex.tf_diff; ([] id:3#`a; ds:2020.01.06+til 3; y:5 5 5f); ()!()])`y; 29 34 39f];
.ex.tf_du:.fc.tfm_update[.ex.tf_diff; ([] id:`a`a; ds:2020.01.06 2020.01.07; y:30 37f)];
.ex.check["tfm_update diff"; (.ex.tf_du`data)`y; 6 7f];

.ex.tt3:([] id:5#`a; ds:2020.01.01+til 5; y:1 2 3 4 5f);
.ex.tf_std:.fc.tfm_fit_transform[enlist .fc.standard[()!()]; .ex.tt3; ()!()];
.ex.check["standard round-trip";
  .ex.approx[(.fc.tfm_inverse[.ex.tf_std; .ex.tf_std`data; ()!()])`y; 1 2 3 4 5f; 1e-12]; 1b];
.ex.check["minmax forward";
  ((.fc.tfm_fit_transform[enlist .fc.minmax[()!()]; .ex.tt3; ()!()])`data)`y; 0 0.25 0.5 0.75 1f];
.ex.check["robust mad forward";
  ((.fc.tfm_fit_transform[enlist .fc.robust[(enlist `scale)!enlist `mad]; .ex.tt3; ()!()])`data)`y; -2 -1 0 1 2f];
.ex.tf_cmp:.fc.tfm_fit_transform[(.fc.diff 1; .fc.standard[()!()]); .ex.tt2; ()!()];
.ex.check["tfm_fit_transform compound state count"; count .ex.tf_cmp`state; 2];

.ex.gstep:.fc.global[{[y] `m`s!(avg y; dev y)}; {[st;y] (y-st`m)%st`s}; {[st;y] (st`m)+y*st`s}];
.ex.ttg:([] id:`a`a`b`b; ds:2020.01.01 2020.01.02 2020.01.01 2020.01.02; y:1 3 10 30f);
.ex.tfg:.fc.tfm_fit_transform[enlist .ex.gstep; .ex.ttg; ()!()];
.ex.check["global round-trip";
  .ex.approx[(.fc.tfm_inverse[.ex.tfg; .ex.tfg`data; ()!()])`y; 1 3 10 30f; 1e-12]; 1b];

.ex.tpipe:([] id:6#`s0; ds:2020.01.01+til 6; y:10 12 15 19 24 30f);
.ex.mpipe:.fc.pipeline[enlist .fc.diff 1; .fc.naive[(enlist `alias)!enlist `diff_naive]];
.ex.check["pipeline diff+naive";
  (.fc.forecast[enlist .ex.mpipe; .ex.tpipe; 3; ()!()])`diff_naive; 36 42 48f];
.ex.tgci:([] id:`a`a`a`b`b`b; ds:1 2 3 1 2 3; y:1 1 1 11 11 11f);
.ex.mgci:.fc.pipeline[.fc.global[{[y] avg y}; {[s;y] y-s}; {[s;y] y+s}]; .sf.zero[()!()]];
.ex.rgci:.fc.forecast[.ex.mgci; .ex.tgci; 1; `level`intervals!(80; .fc.conformal[()!()])];
.ex.check["pooled pipeline conformal bounds";
  (.ex.rgci`zero_lo_80; .ex.rgci`zero_hi_80); (1 1f; 11 11f)];

/ Exogenous features: .fc.fourier, .fc.trend, .fc.time_features, .fc.future_exog_to_historic, .fc.features
.ex.tfe:([] id:(5#`a),3#`b; ds:(2020.01.01+til 5),2020.01.03+til 3; y:1 2 3 4 5 10 20 30f; x1:100 101 102 103 104 200 201 202f);
.ex.rfour:.fc.fourier[.ex.tfe; 1D00:00:00; 7; 2; 2];
.ex.check["fourier future cols"; cols .ex.rfour`future; `id`ds`sin1_7`sin2_7`cos1_7`cos2_7];
.ex.rtrend:.fc.trend[.ex.tfe; 1D00:00:00; 2];
.ex.check["trend df"; (.ex.rtrend`df)`trend; 1 2 3 4 5 3 4 5f];
.ex.check["trend future"; (.ex.rtrend`future)`trend; 6 7 6 7f];
.ex.ttf:([] id:2#`a; ds:2020.12.31 2021.01.01; y:1 2f);
.ex.rtf:.fc.time_features[.ex.ttf; 1D00:00:00; `dayofweek`week; 1];
.ex.check["time_features iso week"; (.ex.rtf`df)`week; 53 53];
.ex.check["time_features future dow"; (.ex.rtf`future)`dayofweek; enlist 5];
.ex.tex:([] id:4#`a; ds:2020.01.01+til 4; y:1 2 3 4f; x1:10 20 30 40f);
.ex.rex:.fc.future_exog_to_historic[.ex.tex; 1D00:00:00; enlist `x1; 2];
.ex.check["future_exog_to_historic df"; (.ex.rex`df)`x1; 0n 0n 10 20f];
.ex.check["future_exog_to_historic future"; (.ex.rex`future)`x1; 30 40f];
.ex.rfeats:.fc.features[.ex.tfe; (.fc.trend[; 1D00:00:00;]; .fc.fourier[; 1D00:00:00; 7; 1;]); 2];
.ex.check["features future cols"; cols .ex.rfeats`future; `id`ds`trend`sin1_7`cos1_7];

/ Simulation, chunked execution, and id_range selection: .fc.simulate, chunk, id_range
.ex.tsim:([] id:6#`s0; ds:2020.01.01+til 6; y:10 12 11 14 13 16f);
.ex.sim_d:.fc.simulate[.fc.naive[()!()]; .ex.tsim; 2; `n_paths`draws!(2; (1 2f; -1 -2f))];
.ex.check["simulate replay cols"; cols .ex.sim_d; `id`ds`sample_id`naive];
.ex.check["simulate replay values"; .ex.sim_d`naive; 17 19 15 13f];
.ex.tsim2:.ex.tsim,update id:`s1 from .ex.tsim;
.ex.sim_s1:.fc.simulate[(.fc.naive[()!()]; .fc.seasonal_naive[(enlist `season_length)!enlist 3]);
  .ex.tsim2; 4; `n_paths`seed!(10; 42)];
.ex.sim_s2:.fc.simulate[(.fc.naive[()!()]; .fc.seasonal_naive[(enlist `season_length)!enlist 3]);
  .ex.tsim2; 4; `n_paths`seed`threads`chunk!(10; 42; 1b; 1)];
.ex.check["simulate seeded reproducible with chunk"; .ex.sim_s1; .ex.sim_s2];
.ex.prng:.fc.panel[.ex.t3; (enlist `id_range)!enlist `b`b];
.ex.check["panel id_range selection"; .ex.prng`ids; enlist `b];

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
/ qforecast.sf simple exponential smoothing: .sf.ses, .sf.ses_opt, .sf.seasonal_es, .sf.seasonal_es_opt
.ex.tsf8:([] id:8#`s0; ds:2020.01.01+til 8; y:1f+til 8);
.ex.check["sf.ses";
  all 1e-12>abs ((.fc.forecast[enlist .sf.ses[(enlist `alpha)!enlist 0.5]; .ex.tsf4; 2; ()!()])`ses)-31.25 31.25; 1b];
.ex.sf_so:.fc.forecast[enlist .sf.ses_opt[()!()]; .ex.tsf8; 2; (enlist `fitted)!enlist 1b];
.ex.check["sf.ses_opt monotonic"; all 7.9<(.ex.sf_so`forecast)`ses_opt; 1b];
.ex.check["sf.seasonal_es";
  all 1e-12>abs ((.fc.forecast[enlist .sf.seasonal_es[`season_length`alpha!(3; 0.5)]; .ex.tsf8; 3; ()!()])`seasonal_es)-4.5 5.5 6.5; 1b];
.ex.check["sf.seasonal_es_opt";
  all 1e-12>abs ((.fc.forecast[enlist .sf.seasonal_es_opt[(enlist `season_length)!enlist 3]; .ex.tsf8; 3; ()!()])`seasonal_es_opt)-4.5 5.5 6.5; 1b];

.ex.parts:([] id:7#`item; ds:2020.01.01+til 7; y:0 4 0 0 8 0 0f);
.ex.parts_models:(.sf.croston[()!()]; .sf.croston_opt[()!()]; .sf.croston_sba[()!()];
  .sf.adida[()!()]; .sf.imapa[()!()]; .sf.tsb[`alpha_d`alpha_p!0.2 0.3]);
.ex.parts_fc:.fc.forecast[.ex.parts_models;.ex.parts;2;()!()];
.ex.demand:{[nm;expected]
  .ex.check["sf.",string nm;.ex.approx[.ex.parts_fc nm;2#expected;1e-9];1b]
 };
.ex.demand[`croston;2.0952380952380953];
.ex.demand[`croston_opt;2.181818181818182];
.ex.demand[`croston_sba;1.9904761904761905];
.ex.demand[`adida;1.98];
.ex.demand[`imapa;1.432098];
.ex.demand[`tsb;0.9476208];

.ex.returns:([] id:8#`asset;ds:2020.01.01+til 8;y:1 -2 0.5 1 -1 0.2 -0.4 1.2);
.ex.shocks:`fitted`forecast!(7#0f;1 -1f);
.ex.volatility:{[m]
  f:m[`fit][(enlist `y)!enlist .ex.returns`y;m`opts];
  r:m[`predict][f;2;()!();()];
  expected:$[m[`name]~`garch;.ex.approx[r`sigma2;0.6407148 0.6014493;1e-6];
    .ex.approx[r`mean;1.067697 -1.067697;1e-6]];
  expected and (all 0f<r`sigma2) and .ex.approx[r`mean;1 -1f*sqrt r`sigma2;1e-10]
 };
.ex.check["sf.garch";@[{.ex.volatility .sf.garch x};(enlist `draws)!enlist .ex.shocks;{x}];1b];
.ex.check["sf.arch";@[{.ex.volatility .sf.arch x};(enlist `draws)!enlist .ex.shocks;{x}];1b];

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
.ex.sf_mix_pi:.fc.forecast[
  (.sf.rwd[()!()]; .sf.window_average[`window_size`prediction_intervals!(4; .ex.sf_ci)]);
  .ex.t6; 2; (enlist `level)!enlist 80 95];
.ex.check["sf mixed analytic + model prediction_intervals cols";
  cols .ex.sf_mix_pi;
  `id`ds`rwd`rwd_lo_80`rwd_lo_95`rwd_hi_80`rwd_hi_95`window_average`window_average_lo_95`window_average_lo_80`window_average_hi_80`window_average_hi_95];
.ex.check["sf mixed analytic rwd_lo_80 matches standalone";
  .ex.approx[.ex.sf_mix_pi`rwd_lo_80; (.ex.sf_res`forecast)`rwd_lo_80; 1e-12]; 1b];
.ex.check["sf mixed conformal window_average_lo_80 matches standalone";
  .ex.approx[.ex.sf_mix_pi`window_average_lo_80; .ex.sf_wa_ci`window_average_lo_80; 1e-12]; 1b];

/ Forecast metrics (.fcm.*) and .fc.evaluate
.ex.check["fcm.mae"; .fcm.mae[10 12 14f; 9 13 15f]; 1f];
.ex.check["fcm.mse"; .fcm.mse[10 12f; 8 14f]; 4f];
.ex.check["fcm.rmse"; .fcm.rmse[10 12f; 8 14f]; 2f];
.ex.check["fcm.bias"; .fcm.bias[10 20f; 12 24f]; 3f];
.ex.check["fcm.cfe"; .fcm.cfe[10 20f; 12 24f]; 6f];
.ex.check["fcm.pis"; .fcm.pis[10 20f; 12 17f]; 5f];
.ex.check["fcm.spis"; .fcm.spis[10 20f; 12 17f; 2 4 6 8f]; 1f];
.ex.check["fcm.linex"; .fcm.linex[10 10f; 10 10f; 0.5]; 0f];
.ex.check["fcm.mape"; .fcm.mape[0 1 2f; 1 1 3f]; 0.25];
.ex.check["fcm.smape"; .fcm.smape[0 1f; 0 0f]; 0.5];
.ex.check["fcm.nd"; .fcm.nd[1 3f; 2 2f]; 0.5];
.ex.check["fcm.wape"; .fcm.wape[1 3f; 2 2f]; 0.5];
.ex.check["fcm.mase"; .fcm.mase[10 12f; 11 11f; 6 8 10f; 1]; 0.5];
.ex.check["fcm.rmae"; .fcm.rmae[10 12f; 11 11f; 8 10f]; 0.5];
.ex.check["fcm.msse"; .fcm.msse[10 12f; 11 11f; 6 8 10f; 1]; 0.25];
.ex.check["fcm.rmsse"; .fcm.rmsse[10 12f; 11 11f; 6 8 10f; 1]; 0.5];
.ex.check["fcm.quantile_loss"; .fcm.quantile_loss[10 14f; 12 12f; 0.5]; 1f];
.ex.check["fcm.scaled_quantile_loss"; .fcm.scaled_quantile_loss[10 14f; 12 12f; 0.5; 6 8 10f; 1]; 0.5];
.ex.check["fcm.mqloss"; .ex.approx[.fcm.mqloss[10 12f; (8 10f; 12 14f); 0.1 0.9]; 0.2; 1e-12]; 1b];
.ex.check["fcm.scaled_mqloss"; .ex.approx[.fcm.scaled_mqloss[10 12f; (8 10f; 12 14f); 0.1 0.9; 6 8 10f; 1]; 0.1; 1e-12]; 1b];
.ex.check["fcm.scaled_crps"; .ex.approx[.fcm.scaled_crps[10 10f; (8 8f; 12 12f); 0.1 0.9]; 0.04; 1e-12]; 1b];
.ex.check["fcm.coverage"; .fcm.coverage[10 15f; 8 12f; 12 14f]; 0.5];
.ex.check["fcm.calibration"; .fcm.calibration[10 15f; 12 14f]; 0.5];
.ex.check["fcm.winkler"; .ex.approx[.fcm.winkler[10 15f; 8 12f; 12 14f; 80]; 8f; 1e-12]; 1b];
.ex.check["fcm.tweedie_deviance"; .fcm.tweedie_deviance[1 3f; 2 2f; 0f]; 1f];
.ex.tev:([] id:`a`a`b`b; ds:1 2 1 2; y:10 12 20 24f; m1:9 13 19 25f; m2:11 11 21 23f;
  m1_lo_80:7 10 16 21f; m1_hi_80:11 16 22 29f; m2_lo_80:8 8 18 20f; m2_hi_80:14 14 24 26f);
.ex.ttr:([] id:`a`a`a`b`b`b; ds:-2 -1 0 -2 -1 0; y:6 8 9 15 18 19f);
.ex.check["evaluate mean";
  .fc.evaluate[.ex.tev; `mae`bias; (enlist `agg)!enlist `mean];
  ([] metric:`mae`bias; m1:1 0f; m2:1 0f)];
.ex.check["evaluate full cols";
  cols .fc.evaluate[.ex.tev; (`mae; `name`seasonality!(`mase; 1); `coverage; `winkler); `train`level`agg!(.ex.ttr; 80; `mean)];
  `metric`m1`m2];
/ qforecast.hts aggregation and summing structure: .hts.aggregate, .hts.smatrix,
/ .hts.from_dense, .hts.is_strictly_hierarchical
.ex.thts:([]
  Country:`US`US`US`US;
  Region:`East`East`West`West;
  City:`BOS`NYC`LAX`SFO;
  ds:4#2021.01.01;
  y:10 20 30 40f);
.ex.hts_r:.hts.aggregate[.ex.thts; (enlist `Country; `Country`Region; `Country`Region`City); ()!()];
.ex.check["hts.aggregate keys"; key .ex.hts_r; `Y`S`tags];
.ex.check["hts.aggregate Y total"; exec y from .ex.hts_r`Y where id=`US; enlist 100f];
.ex.check["hts.aggregate tags levels"; key .ex.hts_r`tags; `$("Country";"Country/Region";"Country/Region/City")];
.ex.hts_m:.hts.smatrix .ex.hts_r`S;
.ex.check["hts.smatrix shape"; (count .ex.hts_m; count first .ex.hts_m); 7 4];
.ex.check["hts.from_dense round-trip"; .hts.from_dense[.ex.hts_m; (.ex.hts_r`S)`ids]; .ex.hts_r`S];
.ex.check["hts.is_strictly_hierarchical strict"; .hts.is_strictly_hierarchical[.ex.hts_r`S; .ex.hts_r`tags]; 1b];
.ex.thts_g:([]
  Total:4#`All;
  GroupA:`A1`A1`A2`A2;
  GroupB:`B1`B2`B1`B2;
  ds:4#2021.01.01;
  y:1 2 3 4f);
.ex.hts_gr:.hts.aggregate[.ex.thts_g; (enlist `Total; `Total`GroupA; `Total`GroupB; `Total`GroupA`GroupB); ()!()];
.ex.check["hts.is_strictly_hierarchical grouped"; .hts.is_strictly_hierarchical[.ex.hts_gr`S; .ex.hts_gr`tags]; 0b];

/ qforecast.mlf lags and 19 lag transforms
.ex.mctx:(enlist `y)!enlist 10 20 30 40 50f;
.ex.mctx2:(enlist `y)!enlist 30 10 20 40 5f;
.ex.mconst:(enlist `y)!enlist 5 5 5 5 5f;
.ex.check["mlf.lag"; (.mlf._apply_lag_tfm[.mlf.lag[]; 2; (enlist `y)!enlist 10 20 30 40f])`values; 0n 0n 10 20f];
.ex.check["mlf.rolling_mean"; (.mlf._apply_lag_tfm[.mlf.rolling_mean[3; ()!()]; 1; .ex.mctx])`values; 0n 0n 0n 20 30f];
.ex.check["mlf.rolling_std"; (.mlf._apply_lag_tfm[.mlf.rolling_std[3; ()!()]; 1; .ex.mconst])`values; 0n 0n 0n 0 0f];
.ex.check["mlf.rolling_min"; (.mlf._apply_lag_tfm[.mlf.rolling_min[3; ()!()]; 1; .ex.mctx2])`values; 0n 0n 0n 10 10f];
.ex.check["mlf.rolling_max"; (.mlf._apply_lag_tfm[.mlf.rolling_max[3; ()!()]; 1; .ex.mctx2])`values; 0n 0n 0n 30 40f];
.ex.check["mlf.rolling_quantile"; (.mlf._apply_lag_tfm[.mlf.rolling_quantile[0.5; 3; ()!()]; 1; .ex.mctx2])`values; 0n 0n 0n 20 20f];
.ex.check["mlf.seasonal_rolling_mean"; (.mlf._apply_lag_tfm[.mlf.seasonal_rolling_mean[2; 2; ()!()]; 1; .ex.mctx])`values; 0n 0n 0n 20 30f];
.ex.check["mlf.seasonal_rolling_std"; (.mlf._apply_lag_tfm[.mlf.seasonal_rolling_std[2; 2; ()!()]; 1; .ex.mconst])`values; 0n 0n 0n 0 0f];
.ex.check["mlf.seasonal_rolling_min"; (.mlf._apply_lag_tfm[.mlf.seasonal_rolling_min[2; 2; ()!()]; 1; (enlist `y)!enlist 30 40 10 20 50f])`values; 0n 0n 0n 10 20f];
.ex.check["mlf.seasonal_rolling_max"; (.mlf._apply_lag_tfm[.mlf.seasonal_rolling_max[2; 2; ()!()]; 1; (enlist `y)!enlist 30 40 10 20 50f])`values; 0n 0n 0n 30 40f];
.ex.check["mlf.seasonal_rolling_quantile"; (.mlf._apply_lag_tfm[.mlf.seasonal_rolling_quantile[0.5; 2; 2; ()!()]; 1; .ex.mctx])`values; 0n 0n 0n 20 30f];
.ex.check["mlf.expanding_mean"; (.mlf._apply_lag_tfm[.mlf.expanding_mean[]; 1; (enlist `y)!enlist 10 20 30 40f])`values; 0n 10 15 20f];
.ex.check["mlf.expanding_std"; (.mlf._apply_lag_tfm[.mlf.expanding_std[]; 1; (enlist `y)!enlist 5 5 5 5f])`values; 0n 0n 0 0f];
.ex.check["mlf.expanding_min"; (.mlf._apply_lag_tfm[.mlf.expanding_min[]; 1; (enlist `y)!enlist 20 10 30 5f])`values; 0n 20 10 10f];
.ex.check["mlf.expanding_max"; (.mlf._apply_lag_tfm[.mlf.expanding_max[]; 1; (enlist `y)!enlist 20 10 30 5f])`values; 0n 20 20 30f];
.ex.check["mlf.expanding_quantile"; (.mlf._apply_lag_tfm[.mlf.expanding_quantile 0.5; 1; (enlist `y)!enlist 10 30 20 40f])`values; 0n 10 20 20f];
.ex.check["mlf.ewm"; (.mlf._apply_lag_tfm[.mlf.ewm 0.5; 1; (enlist `y)!enlist 10 20 30 40f])`values; 0n 10 15 22.5f];
.ex.moff:.mlf._apply_lag_tfm[.mlf.offset[.mlf.rolling_mean[2; ()!()]; 2]; 1; .ex.mctx];
.ex.check["mlf.offset"; (.ex.moff`name; .ex.moff`values); (`rolling_mean_lag3_window_size2; 0n 0n 0n 0n 15f)];
.ex.mcmb:.mlf.combine[.mlf.rolling_max[3; ()!()]; .mlf.rolling_min[3; ()!()]; `sub];
.ex.check["mlf.combine"; (.mlf._apply_lag_tfm[.ex.mcmb; 1; (enlist `y)!enlist 10 30 20 50 40f])`values; 0n 0n 0n 20 30f];
.ex.mlu_ctx:`y`X!(10 20 30 40f; (enlist `p)!enlist `A`B`A`B);
.ex.mlu_b:.mlf._apply_lag_tfm[.mlf.lookup_lag `p; 1; .ex.mlu_ctx];
.ex.mlu_u:.mlf._update_lag_tfm[.mlf.lookup_lag `p; .ex.mlu_b`state; 50f; (enlist `X)!enlist (enlist `p)!enlist `A];
.ex.check["mlf.lookup_lag"; (.ex.mlu_b`values; .ex.mlu_u`value); (0n 0n 10 20f; 30f)];
.ex.check["mlf.feature_name"; .mlf.feature_name[.mlf.rolling_mean[7; ()!()]; 1]; `rolling_mean_lag1_window_size7];

/ qforecast.mlf preprocessing table and fixed target transforms:
/ .mlf.forecaster, .mlf.preprocess, .mlf.differences, .mlf.local_standard,
/ .mlf.local_minmax, .mlf.local_robust, .mlf.global_transform
.ex.check["mlf.differences"; (.mlf.differences 1 4)`step; `diff];
.ex.check["mlf.local_standard"; (.mlf.local_standard[])`step; `standard];
.ex.check["mlf.local_minmax"; (.mlf.local_minmax[])`step; `minmax];
.ex.check["mlf.local_robust"; (.mlf.local_robust[`mad])`scale; `mad];
.ex.mlf_gt:.mlf.global_transform[{[y] `m`s!(avg y; dev y)}; {[st;y] (y-st`m)%st`s}; {[st;y] (st`m)+y*st`s}];
.ex.check["mlf.global_transform"; .ex.mlf_gt`step; `global];
.ex.mlf_t:([] id:5#`a; ds:2020.01.01+til 5; y:10 12 15 19 24f; st:5#100f);
.ex.mlf_fc:.mlf.forecaster[();
  `freq`lags`lag_transforms`date_features`target_transforms!(
    1D00:00:00;
    enlist 1;
    (enlist 1)!enlist enlist .mlf.rolling_mean[2; ()!()];
    `dayofweek`daysinmonth;
    enlist .mlf.differences 1)];
.ex.check["mlf.forecaster lags"; .ex.mlf_fc`lags; enlist 1];
.ex.mlf_pp:.mlf.preprocess[.ex.mlf_fc; .ex.mlf_t; `static_features`dropna!(enlist `st; 1b)];
.ex.check["mlf.preprocess cols";
  cols .ex.mlf_pp; `id`ds`y`st`lag1`rolling_mean_lag1_window_size2`dayofweek`daysinmonth];
.ex.check["mlf.preprocess diff y"; .ex.mlf_pp`y; 4 5f];
.ex.check["mlf.preprocess lag1"; .ex.mlf_pp`lag1; 3 4f];
.ex.mlf_st:.mlf.preprocess[.ex.mlf_fc; .ex.mlf_t; `static_features`dropna`keep_last_n`return_state!(enlist `st; 0b; 3; 1b)];
.ex.check["mlf.preprocess keep_last_n history"; (.ex.mlf_st`history)`a; 3 4 5f];
.ex.check["mlf.preprocess target_tf inverse";
  (.fc.tfm_inverse[.ex.mlf_st`target_tf; ([] id:2#`a; ds:2020.01.06 2020.01.07; y:5 5f); ()!()])`y;
  29 34f];
/ qforecast.hts single-level reconciliation and driver: .hts.bottom_up, .hts.top_down,
/ .hts.middle_out, .hts.reconcile
.ex.hts_bu:.hts.bottom_up[];
.ex.hts_td_fp:.hts.top_down[(enlist `method)!enlist `forecast_proportions];
.ex.hts_td_ap:.hts.top_down[(enlist `method)!enlist `average_proportions];
.ex.hts_td_pa:.hts.top_down[(enlist `method)!enlist `proportion_averages];
.ex.hts_mo:.hts.middle_out[`middle_level`top_down_method!(`$"Country/Region"; `forecast_proportions)];
.ex.check["hts.bottom_up spec"; .ex.hts_bu`name; `bottom_up];
.ex.check["hts.top_down spec"; .ex.hts_td_fp`name; `top_down_forecast_proportions];
.ex.check["hts.middle_out spec"; .ex.hts_mo`name; `middle_out_Country_Region_forecast_proportions];
.ex.hts_yh:([]
  id:(.ex.hts_r`S)`ids;
  ds:7#2021.02.01;
  naive:120 40 90 15 25 35 45f);
.ex.mt:.hts.min_trace[(enlist `method)!enlist `ols];
.ex.oc:.hts.optimal_combination[(enlist `method)!enlist `wls_struct];
.ex.combined:.hts.reconcile[.ex.hts_yh;.ex.hts_r`S;.ex.hts_r`tags;(.ex.mt;.ex.oc);()!()];
.ex.check["hts.min_trace total";abs[(first .ex.combined`naive_min_trace_ols)-860f%7]<1e-9;1b];
.ex.check["hts.optimal_combination total";abs[(first .ex.combined`naive_optimal_combination_wls_struct)-370f%3]<1e-9;1b];
.ex.hts_rec:.hts.reconcile[
  .ex.hts_yh;
  .ex.hts_r`S;
  .ex.hts_r`tags;
  (.ex.hts_bu; .ex.hts_td_fp; .ex.hts_td_ap; .ex.hts_td_pa; .ex.hts_mo);
  (enlist `fitted)!enlist .ex.hts_r`Y];
.ex.check["hts.reconcile bottom_up total"; first .ex.hts_rec`naive_bottom_up; 120f];
.ex.check["hts.reconcile top_down_ap bottom";
  .ex.approx[3_.ex.hts_rec`naive_top_down_average_proportions; 12 24 36 48f; 1e-12]; 1b];
.ex.check["hts.reconcile top_down_pa bottom";
  .ex.approx[3_.ex.hts_rec`naive_top_down_proportion_averages; 12 24 36 48f; 1e-12]; 1b];
.ex.check["hts.reconcile middle_out total";
  first .ex.hts_rec`naive_middle_out_Country_Region_forecast_proportions; 130f];
.ex.check["hts.reconcile middle_out coherent";
  .ex.approx[.ex.hts_rec`naive_middle_out_Country_Region_forecast_proportions;
    .hts._sum_up[.ex.hts_r`S; 3_.ex.hts_rec`naive_middle_out_Country_Region_forecast_proportions]; 1e-9]; 1b];

.ex.monthly:([] id:3#`A;ds:2024.01.01 2024.02.01 2024.03.01;y:2 3 5f);
.ex.check["hts.future_frame";.hts.future_frame[.ex.monthly;`month;2]`ds;2024.04.01 2024.05.01];
.ex.te:.hts.aggregate_temporal[.ex.monthly;`quarter`month!3 1;()!()];
.ex.check["hts.aggregate_temporal";(.ex.te`Y)`y;10 2 3 5f];
.ex.cs:(enlist `store)!enlist enlist `A;
.ex.ct:.hts.cross_temporal_tags[.ex.te`Y;.ex.cs;.ex.te`tags];
.ex.check["hts.cross_temporal_tags";first (.ex.ct`Y)`cross_temporal_id;`$"A//quarter-1"];
.ex.pred:.fc.forecast[enlist .fc.naive[()!()];.ex.monthly;3;(enlist `freq)!enlist `month];
.ex.blocks:.hts.aggregate_temporal[.ex.pred;`quarter`month!3 1;(enlist `target_cols)!enlist `naive];
.ex.tr:.hts.reconcile[.ex.blocks`Y;.ex.blocks`S;.ex.blocks`tags;.hts.bottom_up[];(enlist `temporal)!enlist 1b];
.ex.check["hts.reconcile temporal";.ex.tr`naive_bottom_up;15 5 5 5f];

/ qforecast.prophet scaling, changepoints, and trend functions: .prophet.model,
/ .prophet.piecewise_linear, .prophet.piecewise_logistic, .prophet.flat_trend, .prophet.predict_trend
.ex.pm:.prophet.model[`growth`scaling`n_changepoints!(`linear; `minmax; 10)];
.ex.check["prophet.model opts"; .ex.pm`growth`scaling`n_changepoints; (`linear; `minmax; 10)];
.ex.check["prophet.piecewise_linear";
  .prophet.piecewise_linear[0 0.5 1f; enlist 1f; 2f; 1f; enlist 0.5]; 1 2 3.5];
.ex.check["prophet.piecewise_logistic";
  .ex.approx[.prophet.piecewise_logistic[0 0.5 1f; 10 10 10f; 0#0f; 2f; 0.5; 0#0f]; 10f%1f+exp neg 2f*(0 0.5 1f)-0.5; 1e-12]; 1b];
.ex.check["prophet.flat_trend"; .prophet.flat_trend[0 0.5 1f; 4f]; 4 4 4f];
.ex.pt:([] ds:2020.01.01+til 10; y:10f+2f*til 10);
.ex.psr:.prophet._setup[.prophet.model[(enlist `n_changepoints)!enlist 3]; .ex.pt; 1b];
.ex.pfm:.prophet._changepoints[.ex.psr`model];
.ex.pig:.prophet._init_growth[.ex.pfm; .ex.psr`df];
.ex.pfm[`params]:`k`m`delta!(.ex.pig`k; .ex.pig`m; (count .ex.pfm`changepoints_t)#0f);
.ex.check["prophet.predict_trend linear";
  .ex.approx[.prophet.predict_trend[.ex.pfm; ([] ds:2020.01.11 2020.01.12)]; 30 32f; 1e-10]; 1b];
.ex.ptl:flip `ds`y`cap`floor!(2020.01.01+til 10; 12f+1.5*til 10; 40f+0.5*til 10; 5f+0.2*til 10);
.ex.psrl:.prophet._setup[.prophet.model[`growth`scaling!(`logistic;`absmax)]; .ex.ptl; 1b];
.ex.pfml:.prophet._changepoints[.ex.psrl`model];
.ex.pigl:.prophet._init_growth[.ex.pfml; .ex.psrl`df];
.ex.pfml[`params]:`k`m`delta!(.ex.pigl`k; .ex.pigl`m; (count .ex.pfml`changepoints_t)#0f);
.ex.pl_out:.prophet.predict_trend[.ex.pfml; flip `ds`cap`floor!(2020.01.01 2020.01.10; 40 44.5; 5 6.8)];
.ex.check["prophet.predict_trend logistic bounds";
  $[2=count .ex.pl_out; (not any null .ex.pl_out) and all (.ex.pl_out>5 6.8) and .ex.pl_out<40 44.5; 0b]; 1b];

/ qforecast.prophet seasonality, holiday, and regressor features: .prophet.fourier_series,
/ .prophet.add_seasonality, .prophet.add_regressor
.ex.pfs:.prophet.fourier_series[2020.01.01+til 5; 7f; 3];
.ex.check["prophet.fourier_series shape"; (count .ex.pfs; count first .ex.pfs); 5 6];
.ex.phol:([] holiday:enlist `promo; ds:enlist 2020.01.10; lower_window:enlist -1; upper_window:enlist 1; prior_scale:enlist 5f);
.ex.pm2:.prophet.model[`holidays`weekly_seasonality!(.ex.phol; 0b)];
.ex.pm2:.prophet.add_seasonality[.ex.pm2; `monthly; 30.5; 2; `prior_scale`mode`condition_name!(6f; `multiplicative; `active)];
.ex.pm2:.prophet.add_regressor[.ex.pm2; `x1; `prior_scale`standardize`mode!(4f; `auto; `additive)];
.ex.pt2:([] ds:2020.01.01+til 20; y:10f+til 20; x1:100f+2f*til 20; active:20#10b);
.ex.psr2:.prophet._setup[.ex.pm2; .ex.pt2; 1b];
.ex.pfm2:.prophet._auto_seasonalities[.ex.psr2`model];
.ex.pfeat:.prophet._features[.ex.pfm2; .ex.psr2`df];
.ex.check["prophet features cols";
  .ex.pfeat`cols;
  `monthly_delim_1`monthly_delim_2`monthly_delim_3`monthly_delim_4,(`$"promo_delim_",/:("+0";"+1";"-1")),`x1];
.ex.check["prophet features prior_scales"; .ex.pfeat`prior_scales; 6 6 6 6 5 5 5 4f];
.ex.check["prophet features component_cols names";
  cols .ex.pfeat`component_cols;
  `additive_terms`extra_regressors_additive`holidays`monthly`multiplicative_terms`promo`x1];

/ qforecast.prophet Stan log posterior and analytic gradient: .prophet.logpost, .prophet.logpost_grad
.ex.pdat:.prophet._data[.prophet.model[(enlist `n_changepoints)!enlist 3]; .ex.pt];
.ex.ppar:.prophet._init_par[.ex.pdat`model; .ex.pdat];
.ex.plp:.prophet.logpost[.ex.pdat; .ex.ppar];
.ex.pgrad:.prophet.logpost_grad[.ex.pdat; .ex.ppar];
.ex.check["prophet.logpost exact linear zero-residual";
  1e-12>abs .ex.plp-neg (0.02*(.ex.ppar`k)*.ex.ppar`k)+(0.02*(.ex.ppar`m)*.ex.ppar`m)+2f; 1b];
.ex.check["prophet.logpost_grad keys"; key .ex.pgrad; `k`m`delta`sigma_obs`beta];
.ex.check["prophet.logpost_grad sigma_obs at residual 0";
  1e-12>abs (.ex.pgrad`sigma_obs)+14f; 1b];

/ qforecast.prophet MAP fit and deterministic prediction: .prophet.fit, .prophet.make_future,
/ .prophet.predict, .prophet.predict_components
.ex.pft:([] ds:2021.01.01+til 12; y:5 7 6 9 8 10 11 10 12 14 12 15f);
.ex.pfit:.prophet.fit[.prophet.model[`uncertainty_samples`n_changepoints!(0;2)]; .ex.pft; ()!()];
.ex.pfut:.prophet.make_future[.ex.pfit; 3; ()!()];
.ex.pfc:.prophet.predict[.ex.pfit; .ex.pfut; ()!()];
.ex.check["prophet.fit algorithm"; (.ex.pfit`opt)`algorithm; `Newton];
.ex.check["prophet.make_future steps";
  .prophet.make_future[.ex.pfit; 2; `freq`include_history!(2D00:00:00; 0b)]; ([] ds:2021.01.14 2021.01.16)];
.ex.check["prophet.predict shape";
  (count .ex.pfc; cols .ex.pfc); (15; `ds`trend`additive_terms`multiplicative_terms`yhat)];
.ex.check["prophet.predict yhat extrapolates the fitted trend";
  .ex.approx[-3#.ex.pfc`yhat; 15.21159 16.02621 16.84082; 1e-4]; 1b];
.ex.check["prophet.predict_components columns";
  cols .prophet.predict_components[.ex.pfit; .ex.pfut]; `additive_terms`multiplicative_terms];

/ Prophet model interchange and panel forecasts
.ex.regt:update temp:12 11 12 13 14 15 13 18 17 16 13 12f from .ex.pft;
.ex.regm:.prophet.add_regressor[.prophet.model[`n_changepoints`uncertainty_samples!(0;0)];`temp;()!()];
.ex.regfit:.prophet.fit[.ex.regm;.ex.regt;()!()];
.ex.check["prophet.regressor_coefficients";(.prophet.regressor_coefficients .ex.regfit)`regressor;enlist `temp];
.ex.warm:.prophet.warm_start_params .ex.regfit;
.ex.check["prophet.warm_start_params";.ex.warm;.ex.regfit`params];
.ex.regjson:.prophet.to_json .ex.regfit;
.ex.check["prophet.to_json";type .ex.regjson;10h];
.ex.saved:.prophet.from_json .ex.regjson;
.ex.regfut:([] ds:2021.01.13 2021.01.14;temp:18 11f);
.ex.check["prophet.from_json";
  .prophet.predict[.ex.saved;.ex.regfut;(enlist `uncertainty_samples)!enlist 0];
  .prophet.predict[.ex.regfit;.ex.regfut;()!()]];
.ex.pspec:.prophet.spec[`uncertainty_samples`n_changepoints!(0;2)];
.ex.ptbl:update id:`a from .ex.pft;
.ex.check["prophet.spec";(.fc.forecast[.ex.pspec;.ex.ptbl;3;()!()])`prophet;-3#.ex.pfc`yhat];

/ README quick start
.ex.sales:([] shop:4#`A; item:`tea`coffee`tea`coffee; ds:1 1 2 2; y:3 6 4 8f);
.ex.tree:.hts.aggregate[.ex.sales;(enlist `shop;`shop`item);()!()];
.ex.base:.fc.forecast[enlist .sf.naive[()!()];.ex.tree`Y;1;()!()];
.ex.check["shop forecast";.ex.base`naive;12 8 4f];
.ex.adjusted:update naive:15f from .ex.base where id=`A;
.ex.result:.hts.reconcile[.ex.adjusted;.ex.tree`S;.ex.tree`tags;.hts.bottom_up[];()!()];
.ex.check["shop reconciliation";.ex.result`naive_bottom_up;12 8 4f];

.ex.expected:193;
.ex.ok:.ex.ok and .ex.cnt=.ex.expected;
-1 $[.ex.ok; "EXAMPLES OK ("; "EXAMPLES FAILED ("],string[.ex.cnt],"/",string[.ex.expected],")";
exit $[.ex.ok; 0; 1];
