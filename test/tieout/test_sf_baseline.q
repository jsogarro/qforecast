/ Tie-out tests and blocker guard for Wave S1 (qforecast.sf baselines and analytic intervals)
/ Compares .sf.naive, .sf.seasonal_naive, .sf.rwd, .sf.historic_average,
/ .sf.window_average, .sf.seasonal_window_average, .sf.constant, .sf.zero, .sf.nan
/ against statsforecast 2.1.1 fixtures in test/reference/sf_baseline.json.

-1 "\ntieout: sf baselines, analytic intervals, conformal integration, fitted guard";

.tsfb._parse_ds:{[vals;kind]
  $[kind~"int"; `long$vals;
    kind~"date"; "D"$vals;
    "P"$vals]
 };

.tsfb._parse_float:{[vals]
  {$[(::)~x; 0n; `float$x]} each vals
 };

.tsfb._make_input:{[obj;kind]
  ([] id:`$obj`id; ds:.tsfb._parse_ds[obj`ds;kind]; y:.tsfb._parse_float obj`y)
 };

.tsfb._make_ref_df:{[obj;kind]
  cs:`$obj`cols;
  dat:obj`data;
  vals:{[dat;kind;c]
    raw:dat c;
    $[c~`unique_id; `$raw;
      c in `ds`cutoff; .tsfb._parse_ds[raw;kind];
      .tsfb._parse_float raw]
   }[dat;kind] each cs;
  .fc.from_ref_names flip cs!vals
 };

.tsfb._parse_freq:{[qf]
  if[10h=type qf;
    if[qf in ("month";"quarter";"year"); :`$qf];
    :"N"$qf];
  `long$qf
 };

.tsfb._strip_panel:{[m] (`panel_fit`panel_predict) _ m};

.tsfb._check_tbl_exact:{[lbl;got;exp_t;mean_cols;tol_mean;tol_int]
  .tst.assert_equal[lbl," cols"; cols got; cols exp_t];
  .tst.assert_equal[lbl," id"; got`id; exp_t`id];
  .tst.assert_equal[lbl," ds"; got`ds; exp_t`ds];
  val_cols:(cols exp_t) except `id`ds;
  {[lbl;got;exp_t;mean_cols;tol_mean;tol_int;c]
    tol:$[c in mean_cols; tol_mean; tol_int];
    .tst.assert_approx[lbl," ",string c; got c; exp_t c; tol];
   }[lbl;got;exp_t;mean_cols;tol_mean;tol_int] each val_cols;
 };

.tsfb._check_tbl_set:{[lbl;got;exp_t;mean_cols;tol_mean;tol_int]
  .tst.assert_equal[lbl," col set"; asc cols got; asc cols exp_t];
  .tst.assert_equal[lbl," id"; got`id; exp_t`id];
  .tst.assert_equal[lbl," ds"; got`ds; exp_t`ds];
  val_cols:(cols exp_t) except `id`ds;
  {[lbl;got;exp_t;mean_cols;tol_mean;tol_int;c]
    tol:$[c in mean_cols; tol_mean; tol_int];
    .tst.assert_approx[lbl," ",string c; got c; exp_t c; tol];
   }[lbl;got;exp_t;mean_cols;tol_mean;tol_int] each val_cols;
 };

.tsfb.ref:.j.k raze read0 `:test/reference/sf_baseline.json;

/ ---------------------------------------------------------------------------
/ 1. Per-series tie-out across all 9 baseline models
/ ---------------------------------------------------------------------------
.tsfb._check_analytic_one:{[lbl;m;t;h;freq;lvls;exp_m]
  m_ps:.tsfb._strip_panel m;
  al:m`alias;
  has_fit:`fitted in key exp_m;
  exp_mean:.tsfb._parse_float exp_m`mean;

  / Forecast with level (and fitted:1b when reference supports it)
  opts:$[has_fit;
    `freq`level`fitted!(freq;lvls;1b);
    `freq`level!(freq;lvls)];
  res:.fc.forecast[enlist m; t; h; opts];
  fc:$[has_fit; res`forecast; res];

  .tst.assert_approx[lbl," mean"; fc al; exp_mean; 1e-10];
  {[lbl;fc;al;exp_m;lv]
    lk:`$string `long$lv;
    .tst.assert_approx[lbl," lo_",string lk; fc .fc._col_lo[al;lv]; .tsfb._parse_float exp_m[`lo;lk]; 1e-8];
    .tst.assert_approx[lbl," hi_",string lk; fc .fc._col_hi[al;lv]; .tsfb._parse_float exp_m[`hi;lk]; 1e-8];
   }[lbl;fc;al;exp_m] each lvls;

  if[has_fit;
    fv:res`fitted;
    .tst.assert_approx[lbl," fitted"; fv al; .tsfb._parse_float exp_m`fitted; 1e-10];
    {[lbl;fv;al;exp_m;lv]
      lk:`$string `long$lv;
      .tst.assert_approx[lbl," fitted_lo_",string lk; fv .fc._col_lo[al;lv]; .tsfb._parse_float exp_m[`fitted_lo;lk]; 1e-8];
      .tst.assert_approx[lbl," fitted_hi_",string lk; fv .fc._col_hi[al;lv]; .tsfb._parse_float exp_m[`fitted_hi;lk]; 1e-8];
     }[lbl;fv;al;exp_m] each lvls];

  / fit + predict matches forecast
  fs:.fc.fit[enlist m; t; (enlist `freq)!enlist freq];
  pr:.fc.predict[fs; h; (enlist `level)!enlist lvls];
  .tsfb._check_tbl_exact[lbl," fit+predict equals forecast"; pr; fc; enlist al; 1e-14; 1e-14];

  / Per-series path equals panel path
  res_ps:.fc.forecast[enlist m_ps; t; h; opts];
  fc_ps:$[has_fit; res_ps`forecast; res_ps];
  .tsfb._check_tbl_exact[lbl," per-series equals panel forecast"; fc_ps; fc; enlist al; 1e-14; 1e-14];
  if[has_fit;
    .tsfb._check_tbl_exact[lbl," per-series equals panel fitted"; res_ps`fitted; res`fitted; (`y;al); 1e-14; 1e-14]];
 };

.tsfb._check_window_one:{[lbl;m;t;h;freq;exp_m]
  m_ps:.tsfb._strip_panel m;
  al:m`alias;
  exp_mean:.tsfb._parse_float exp_m`mean;

  fc:.fc.forecast[enlist m; t; h; (enlist `freq)!enlist freq];
  .tst.assert_approx[lbl," mean"; fc al; exp_mean; 1e-10];

  fs:.fc.fit[enlist m; t; (enlist `freq)!enlist freq];
  pr:.fc.predict[fs; h; ()!()];
  .tst.assert_approx[lbl," fit+predict equals forecast"; pr al; fc al; 1e-14];

  fc_ps:.fc.forecast[enlist m_ps; t; h; (enlist `freq)!enlist freq];
  .tst.assert_approx[lbl," per-series equals panel"; fc_ps al; fc al; 1e-14];

  / Requesting analytic intervals without conformal spec signals invalid_arg
  msg_lv:.[{[m;t;h;freq] .fc.forecast[enlist m; t; h; `freq`level!(freq; 80 95f)]; ""}; (m;t;h;freq); {x}];
  .tst.assert[lbl," level without conformal signals invalid_arg"; msg_lv like "invalid_arg:*"];
 };

.tsfb._run_series_cases:{[cases]
  .tst.assert["tieout sf_baseline series_cases non-empty"; 0<count cases];
  {[c]
    nm:c`name;
    kind:c`kind;
    freq:.tsfb._parse_freq c`q_freq;
    h:`long$c`h;
    m_len:`long$c`season_length;
    win_sz:`long$c`window_size;
    swa_w:`long$c`swa_window_size;
    cval:`float$c`constant;
    lvls:`float$c`levels;
    t:.tsfb._make_input[c`input; kind];
    mods:c`models;

    .tsfb._check_analytic_one["tieout ",nm," naive"; .sf.naive[()!()]; t; h; freq; lvls; mods`naive];
    .tsfb._check_analytic_one["tieout ",nm," seasonal_naive";
      .sf.seasonal_naive[(enlist `season_length)!enlist m_len]; t; h; freq; lvls; mods`seasonal_naive];
    .tsfb._check_analytic_one["tieout ",nm," rwd"; .sf.rwd[()!()]; t; h; freq; lvls; mods`rwd];
    .tsfb._check_analytic_one["tieout ",nm," historic_average"; .sf.historic_average[()!()]; t; h; freq; lvls; mods`historic_average];
    .tsfb._check_analytic_one["tieout ",nm," constant"; .sf.constant[(enlist `constant)!enlist cval]; t; h; freq; lvls; mods`constant];
    .tsfb._check_analytic_one["tieout ",nm," zero"; .sf.zero[()!()]; t; h; freq; lvls; mods`zero];
    .tsfb._check_analytic_one["tieout ",nm," nan"; .sf.nan[()!()]; t; h; freq; lvls; mods`nan];
    .tsfb._check_window_one["tieout ",nm," window_average";
      .sf.window_average[(enlist `window_size)!enlist win_sz]; t; h; freq; mods`window_average];
    .tsfb._check_window_one["tieout ",nm," seasonal_window_average";
      .sf.seasonal_window_average[`season_length`window_size!(m_len;swa_w)]; t; h; freq; mods`seasonal_window_average];
   } each cases;
 };
.tsfb._run_series_cases .tsfb.ref`series_cases;

/ ---------------------------------------------------------------------------
/ 2. Blocker guard: test_sf_fitted_unsupported
/    WindowAverage and SeasonalWindowAverage store NotImplementedError("return fitted")
/    in sf_baseline.json, define no `fitted` key, and signal `nyi: fitted (<alias>)`.
/ ---------------------------------------------------------------------------
.tsfb._test_sf_fitted_unsupported:{[cases]
  c:first cases;
  t:.tsfb._make_input[c`input; c`kind];
  freq:.tsfb._parse_freq c`q_freq;
  h:`long$c`h;
  m_wa:.sf.window_average[(enlist `window_size)!enlist `long$c`window_size];
  m_swa:.sf.seasonal_window_average[`season_length`window_size!(`long$c`season_length;`long$c`swa_window_size)];

  / Structural check on reference fixture exception records across all series cases
  {[sc]
    nm:sc`name;
    ew:sc[`models;`window_average;`fitted_error];
    es:sc[`models;`seasonal_window_average;`fitted_error];
    .tst.assert_equal["test_sf_fitted_unsupported[",nm,"] ref WA type"; ew`type; "NotImplementedError"];
    .tst.assert_equal["test_sf_fitted_unsupported[",nm,"] ref WA msg"; ew`message; "return fitted"];
    .tst.assert_equal["test_sf_fitted_unsupported[",nm,"] ref SWA type"; es`type; "NotImplementedError"];
    .tst.assert_equal["test_sf_fitted_unsupported[",nm,"] ref SWA msg"; es`message; "return fitted"];
   } each cases;

  / Model specs and fitted dicts must not carry a `fitted` key
  .tst.assert["test_sf_fitted_unsupported WA spec has no fitted key"; not `fitted in key m_wa];
  .tst.assert["test_sf_fitted_unsupported SWA spec has no fitted key"; not `fitted in key m_swa];

  {[m;t;h;freq]
    al:m`alias;
    want:"nyi: fitted (",string[al],")";
    m_ps:.tsfb._strip_panel m;
    lbl:"test_sf_fitted_unsupported[",string[al],"]";

    / Panel fit -> fitted_values signals nyi: fitted (<alias>)
    fs_p:.fc.fit[enlist m; t; (enlist `freq)!enlist freq];
    .tst.assert[lbl," panel state has no fitted key"; not `fitted in key fs_p[`fitted] 0];
    sig_fp:@[{.fc.fitted_values x; ""}; fs_p; {x}];
    .tst.assert_equal[lbl," fitted_values panel signals nyi"; sig_fp; want];

    / Per-series fit -> fitted_values signals nyi: fitted (<alias>)
    fs_s:.fc.fit[enlist m_ps; t; (enlist `freq)!enlist freq];
    .tst.assert[lbl," per-series state has no fitted key"; not `fitted in key fs_s[`fitted][0;0]];
    sig_fs:@[{.fc.fitted_values x; ""}; fs_s; {x}];
    .tst.assert_equal[lbl," fitted_values per-series signals nyi"; sig_fs; want];

    / .fc.forecast[..., fitted:1b] signals nyi: fitted (<alias>) on both paths
    sig_fc_p:.[{[m;t;h;freq] .fc.forecast[enlist m; t; h; `freq`fitted!(freq;1b)]; ""}; (m;t;h;freq); {x}];
    .tst.assert_equal[lbl," forecast fitted:1b panel signals nyi"; sig_fc_p; want];
    sig_fc_s:.[{[m;t;h;freq] .fc.forecast[enlist m; t; h; `freq`fitted!(freq;1b)]; ""}; (m_ps;t;h;freq); {x}];
    .tst.assert_equal[lbl," forecast fitted:1b per-series signals nyi"; sig_fc_s; want];
   }[;t;h;freq] each (m_wa; m_swa);
 };
.tsfb._test_sf_fitted_unsupported .tsfb.ref`series_cases;

/ ---------------------------------------------------------------------------
/ 3. Multi-series ragged panel tie-out (analytic + window models)
/ ---------------------------------------------------------------------------
.tsfb._run_panel_case:{[pc]
  kind:pc`kind;
  freq:.tsfb._parse_freq pc`q_freq;
  h:`long$pc`h;
  lvls:`float$pc`levels;
  t:.tsfb._make_input[pc`input; kind];

  ms_a:(
    .sf.naive[()!()];
    .sf.seasonal_naive[(enlist `season_length)!enlist `long$pc`season_length];
    .sf.rwd[()!()];
    .sf.historic_average[()!()];
    .sf.constant[(enlist `constant)!enlist `float$pc`constant];
    .sf.zero[()!()];
    .sf.nan[()!()]);
  ms_a_ps:.tsfb._strip_panel each ms_a;
  mean_cols:`naive`seasonal_naive`rwd`historic_average`constant`zero`nan;

  exp_fc:.tsfb._make_ref_df[pc`analytic_forecast; kind];
  exp_fv:.tsfb._make_ref_df[pc`analytic_fitted; kind];

  res:.fc.forecast[ms_a; t; h; `freq`level`fitted!(freq;lvls;1b)];
  .tsfb._check_tbl_set["tieout ragged panel analytic forecast"; res`forecast; exp_fc; mean_cols; 1e-10; 1e-8];
  .tst.assert_equal["tieout ragged panel analytic forecast canonical col order";
    cols res`forecast;
    `id`ds,raze {[m;ls] m,(.fc._col_lo[m] each ls),.fc._col_hi[m] each ls}[;lvls] each mean_cols];
  .tsfb._check_tbl_set["tieout ragged panel analytic fitted"; res`fitted; exp_fv; (`y,mean_cols); 1e-10; 1e-8];
  .tst.assert_equal["tieout ragged panel analytic fitted canonical col order";
    cols res`fitted;
    `id`ds`y,raze {[m;ls] m,(.fc._col_lo[m] each reverse ls),.fc._col_hi[m] each ls}[;lvls] each mean_cols];

  res_ps:.fc.forecast[ms_a_ps; t; h; `freq`level`fitted!(freq;lvls;1b)];
  .tsfb._check_tbl_exact["tieout ragged panel analytic per-series equals panel fc";
    res_ps`forecast; res`forecast; mean_cols; 1e-14; 1e-14];
  .tsfb._check_tbl_exact["tieout ragged panel analytic per-series equals panel fv";
    res_ps`fitted; res`fitted; (`y,mean_cols); 1e-14; 1e-14];

  fs_a:.fc.fit[ms_a; t; (enlist `freq)!enlist freq];
  pr_a:.fc.predict[fs_a; h; (enlist `level)!enlist lvls];
  .tsfb._check_tbl_exact["tieout ragged panel analytic fit+predict equals forecast";
    pr_a; res`forecast; mean_cols; 1e-14; 1e-14];

  ms_w:(
    .sf.window_average[(enlist `window_size)!enlist `long$pc`window_size];
    .sf.seasonal_window_average[`season_length`window_size!(`long$pc`swa_season_length;`long$pc`swa_window_size)]);
  ms_w_ps:.tsfb._strip_panel each ms_w;
  exp_w:.tsfb._make_ref_df[pc`window_forecast; kind];
  got_w:.fc.forecast[ms_w; t; h; (enlist `freq)!enlist freq];
  .tsfb._check_tbl_exact["tieout ragged panel window forecast";
    got_w; exp_w; `window_average`seasonal_window_average; 1e-10; 1e-10];
  got_w_ps:.fc.forecast[ms_w_ps; t; h; (enlist `freq)!enlist freq];
  .tsfb._check_tbl_exact["tieout ragged panel window per-series equals panel";
    got_w_ps; got_w; `window_average`seasonal_window_average; 1e-14; 1e-14];
 };
.tsfb._run_panel_case .tsfb.ref`panel_case;

/ ---------------------------------------------------------------------------
/ 4. Conformal-interval integration fixtures for WindowAverage & SeasonalWindowAverage
/ ---------------------------------------------------------------------------
.tsfb._run_conformal_cases:{[cases]
  {[c]
    nm:c`name;
    lbl:"tieout sf conformal[",nm,"]";
    kind:c`kind;
    freq:.tsfb._parse_freq c`q_freq;
    h:`long$c`h;
    nw:`long$c`n_windows;
    meth:`$c`method;
    lvls:`float$c`levels;
    t:.tsfb._make_input[c`input; kind];
    ci:.fc.conformal[`n_windows`h`method!(nw;h;meth)];
    ms:(
      .sf.window_average[(enlist `window_size)!enlist `long$c`window_size];
      .sf.seasonal_window_average[`season_length`window_size!(`long$c`season_length;`long$c`swa_window_size)]);
    ms_ps:.tsfb._strip_panel each ms;
    exp_fc:.tsfb._make_ref_df[c`forecast; kind];

    got_fc:.fc.forecast[ms; t; h; `freq`level`intervals!(freq;lvls;ci)];
    .tsfb._check_tbl_exact[lbl," forecast"; got_fc; exp_fc; `window_average`seasonal_window_average; 1e-10; 1e-10];

    fs:.fc.fit[ms; t; `freq`intervals!(freq;ci)];
    got_pr:.fc.predict[fs; h; (enlist `level)!enlist lvls];
    .tsfb._check_tbl_exact[lbl," fit+predict equals forecast";
      got_pr; got_fc; `window_average`seasonal_window_average; 1e-14; 1e-14];

    got_ps:.fc.forecast[ms_ps; t; h; `freq`level`intervals!(freq;lvls;ci)];
    .tsfb._check_tbl_exact[lbl," per-series equals panel";
      got_ps; got_fc; `window_average`seasonal_window_average; 1e-14; 1e-14];
   } each cases;
 };
.tsfb._run_conformal_cases .tsfb.ref`conformal_cases;
