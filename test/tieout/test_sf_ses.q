/ Tie-out tests for Wave S2 (qforecast.sf simple exponential smoothing family)
/ Compares .sf.ses, .sf.ses_opt, .sf.seasonal_es, .sf.seasonal_es_opt, and .sf._ses_opt_alpha
/ against statsforecast 2.1.1 fixtures in test/reference/sf_ses.json.

-1 "\ntieout: sf SES family (ses, ses_opt, seasonal_es, seasonal_es_opt, _ses_opt_alpha)";

.tsfs._parse_ds:{[vals;kind]
  $[kind~"int"; `long$vals;
    kind~"date"; "D"$vals;
    "P"$vals]
 };

.tsfs._parse_float:{[vals]
  {$[(::)~x; 0n; `float$x]} each vals
 };

.tsfs._make_input:{[obj;kind]
  ([] id:`$obj`id; ds:.tsfs._parse_ds[obj`ds;kind]; y:.tsfs._parse_float obj`y)
 };

.tsfs._make_ref_df:{[obj;kind]
  cs:`$obj`cols;
  dat:obj`data;
  vals:{[dat;kind;c]
    raw:dat c;
    $[c~`unique_id; `$raw;
      c in `ds`cutoff; .tsfs._parse_ds[raw;kind];
      .tsfs._parse_float raw]
   }[dat;kind] each cs;
  .fc.from_ref_names flip cs!vals
 };

.tsfs._parse_freq:{[qf]
  if[10h=type qf;
    if[qf in ("month";"quarter";"year"); :`$qf];
    :"N"$qf];
  `long$qf
 };

.tsfs._strip_panel:{[m] (`panel_fit`panel_predict) _ m};

.tsfs._check_tbl_exact:{[lbl;got;exp_t;tol]
  .tst.assert_equal[lbl," cols"; cols got; cols exp_t];
  .tst.assert_equal[lbl," id"; got`id; exp_t`id];
  .tst.assert_equal[lbl," ds"; got`ds; exp_t`ds];
  val_cols:(cols exp_t) except `id`ds;
  {[lbl;got;exp_t;tol;c]
    .tst.assert_approx[lbl," ",string c; got c; exp_t c; tol];
   }[lbl;got;exp_t;tol] each val_cols;
 };

.tsfs.ref:.j.k raze read0 `:test/reference/sf_ses.json;

/ ---------------------------------------------------------------------------
/ 1. Direct golden-section alpha search tie-out (.sf._ses_opt_alpha)
/ ---------------------------------------------------------------------------
.tsfs._run_opt_alpha_cases:{[cases]
  {[c]
    nm:c`name;
    y:.tsfs._parse_float c`y;
    b:`float$c`bounds;
    exp_a:`float$c`alpha;
    exp_sse:$[(::)~c`sse; 0n; `float$c`sse];
    got_a:.sf._ses_opt_alpha[y; b];
    got_sse:.sf._ses_sse[got_a; y];
    / Measured sqrt(eps) gap on interior golden-section optima across kdb+ and PeachQ is <= 3e-8;
    / objective matches statsforecast to <= 2.2e-15 relative (tightened T3 gate per decision D6).
    .tst.assert_approx["tieout _ses_opt_alpha ",nm; got_a; exp_a; 1e-6];
    .tst.assert["tieout _ses_opt_alpha ",nm," in bounds"; (got_a>=b 0) and got_a<=b 1];
    $[null exp_sse;
      .tst.assert["tieout _ses_opt_alpha ",nm," sse null"; null got_sse];
      .tst.assert["tieout _ses_opt_alpha ",nm," sse objective"; got_sse<=exp_sse+1e-12*1f|abs exp_sse]];
    if[(0.1=b 0) and 0.3=b 1;
      .tst.assert_approx["tieout _ses_opt_alpha default bounds ",nm; .sf._ses_opt_alpha[y; ()]; exp_a; 1e-6]];
   } each cases;
 };
.tsfs._run_opt_alpha_cases .tsfs.ref`opt_alpha_cases;

/ ---------------------------------------------------------------------------
/ 2. Per-series tie-out across all 4 SES models
/ ---------------------------------------------------------------------------
.tsfs._check_one:{[lbl;m;t;h;freq;exp_m;tol]
  m_ps:.tsfs._strip_panel m;
  al:m`alias;
  has_fit:`fitted in key exp_m;
  exp_mean:.tsfs._parse_float exp_m`mean;

  res:.fc.forecast[enlist m; t; h; `freq`fitted!(freq; 1b)];
  fc:res`forecast;
  fv:res`fitted;

  .tst.assert_approx[lbl," mean"; fc al; exp_mean; tol];
  $[has_fit;
    .tst.assert_approx[lbl," fitted"; fv al; .tsfs._parse_float exp_m`fitted; tol];
    .tst.assert[lbl," fitted all 0n when n < m"; all null fv al]];

  / fit + predict matches forecast; fitted_values matches forecast fitted
  fs:.fc.fit[enlist m; t; (enlist `freq)!enlist freq];
  pr:.fc.predict[fs; h; ()!()];
  .tsfs._check_tbl_exact[lbl," fit+predict equals forecast"; pr; fc; 1e-14];
  .tsfs._check_tbl_exact[lbl," fitted_values equals forecast fitted"; .fc.fitted_values fs; fv; 1e-14];

  / Per-series path equals panel path
  res_ps:.fc.forecast[enlist m_ps; t; h; `freq`fitted!(freq; 1b)];
  .tsfs._check_tbl_exact[lbl," per-series equals panel forecast"; res_ps`forecast; fc; 1e-14];
  .tsfs._check_tbl_exact[lbl," per-series equals panel fitted"; res_ps`fitted; fv; 1e-14];

  / Check optimised alpha against reference when present
  if[`alpha in key exp_m;
    fs_ps:.fc.fit[enlist m_ps; t; (enlist `freq)!enlist freq];
    got_a:(fs_ps[`fitted][0;0])`alpha;
    raw_a:exp_m`alpha;
    exp_a:$[0h=type raw_a; .tsfs._parse_float raw_a; `float$raw_a];
    .tst.assert_approx[lbl," alpha"; got_a; exp_a; tol]];

  / Requesting analytic intervals without conformal spec signals invalid_arg
  msg_lv:.[{[m;t;h;freq] .fc.forecast[enlist m; t; h; `freq`level!(freq; 80 95f)]; ""}; (m;t;h;freq); {x}];
  .tst.assert[lbl," level without conformal signals invalid_arg"; msg_lv like "invalid_arg:*"];
 };

.tsfs._run_series_cases:{[cases]
  {[c]
    nm:c`name;
    kind:c`kind;
    freq:.tsfs._parse_freq c`q_freq;
    h:`long$c`h;
    m_len:`long$c`season_length;
    alphas:`float$c`alphas;
    t:.tsfs._make_input[c`input; kind];
    mods:c`models;

    {[nm;t;h;freq;m_len;mods;a]
      ak:`$string a;
      .tsfs._check_one["tieout ",nm," ses(",(string a),")";
        .sf.ses[(enlist `alpha)!enlist a]; t; h; freq; mods[`ses; ak]; 1e-10];
      .tsfs._check_one["tieout ",nm," seasonal_es(",(string m_len),",",(string a),")";
        .sf.seasonal_es[`season_length`alpha!(m_len; a)]; t; h; freq; mods[`seasonal_es; ak]; 1e-10];
     }[nm;t;h;freq;m_len;mods] each alphas;

    .tsfs._check_one["tieout ",nm," ses_opt";
      .sf.ses_opt[()!()]; t; h; freq; mods`ses_opt; 1e-6];
    .tsfs._check_one["tieout ",nm," seasonal_es_opt(",(string m_len),")";
      .sf.seasonal_es_opt[(enlist `season_length)!enlist m_len]; t; h; freq; mods`seasonal_es_opt; 1e-6];
   } each cases;
 };
.tsfs._run_series_cases .tsfs.ref`series_cases;

/ Explicit check: incomplete first season dropped makes r=1 and r=2 match r=0 on forecasts
.tsfs._check_remainder_invariance:{[cases]
  by_nm:(`${x`name} each cases)!cases;
  t0:.tsfs._make_input[(by_nm`seas_m3_r0)`input; "date"];
  t1:.tsfs._make_input[(by_nm`seas_m3_r1)`input; "date"];
  t2:.tsfs._make_input[(by_nm`seas_m3_r2)`input; "date"];
  ms:(.sf.seasonal_es[`season_length`alpha!(3; 0.5)]; .sf.seasonal_es_opt[(enlist `season_length)!enlist 3]);
  f0:.fc.forecast[ms; t0; 5; (enlist `freq)!enlist 1D00:00:00];
  f1:.fc.forecast[ms; t1; 5; (enlist `freq)!enlist 1D00:00:00];
  f2:.fc.forecast[ms; t2; 5; (enlist `freq)!enlist 1D00:00:00];
  .tst.assert_approx["tieout incomplete first season r=1 matches r=0 seasonal_es"; f1`seasonal_es; f0`seasonal_es; 1e-14];
  .tst.assert_approx["tieout incomplete first season r=2 matches r=0 seasonal_es"; f2`seasonal_es; f0`seasonal_es; 1e-14];
  .tst.assert_approx["tieout incomplete first season r=1 matches r=0 seasonal_es_opt"; f1`seasonal_es_opt; f0`seasonal_es_opt; 1e-14];
  .tst.assert_approx["tieout incomplete first season r=2 matches r=0 seasonal_es_opt"; f2`seasonal_es_opt; f0`seasonal_es_opt; 1e-14];
 };
.tsfs._check_remainder_invariance .tsfs.ref`series_cases;

/ ---------------------------------------------------------------------------
/ 3. Multi-series ragged panel tie-out across all 4 SES models
/ ---------------------------------------------------------------------------
.tsfs._run_panel_case:{[pc]
  kind:pc`kind;
  freq:.tsfs._parse_freq pc`q_freq;
  h:`long$pc`h;
  m_len:`long$pc`season_length;
  af:`float$pc`alpha;
  t:.tsfs._make_input[pc`input; kind];

  ms:(
    .sf.ses[(enlist `alpha)!enlist af];
    .sf.ses_opt[()!()];
    .sf.seasonal_es[`season_length`alpha!(m_len; af)];
    .sf.seasonal_es_opt[(enlist `season_length)!enlist m_len]);
  ms_ps:.tsfs._strip_panel each ms;

  exp_fc:.tsfs._make_ref_df[pc`forecast; kind];
  exp_fv:.tsfs._make_ref_df[pc`fitted; kind];

  res:.fc.forecast[ms; t; h; `freq`fitted!(freq; 1b)];
  .tsfs._sel:{[t;cs] flip cs#flip t};
  .tsfs._check_tbl_exact["tieout ragged panel SES forecast (fixed)";
    .tsfs._sel[res`forecast;`id`ds`ses`seasonal_es]; .tsfs._sel[exp_fc;`id`ds`ses`seasonal_es]; 1e-10];
  .tsfs._check_tbl_exact["tieout ragged panel SES forecast (opt)";
    .tsfs._sel[res`forecast;`id`ds`ses_opt`seasonal_es_opt]; .tsfs._sel[exp_fc;`id`ds`ses_opt`seasonal_es_opt]; 1e-6];
  .tsfs._check_tbl_exact["tieout ragged panel SES fitted (fixed)";
    .tsfs._sel[res`fitted;`id`ds`y`ses`seasonal_es]; .tsfs._sel[exp_fv;`id`ds`y`ses`seasonal_es]; 1e-10];
  .tsfs._check_tbl_exact["tieout ragged panel SES fitted (opt)";
    .tsfs._sel[res`fitted;`id`ds`y`ses_opt`seasonal_es_opt]; .tsfs._sel[exp_fv;`id`ds`y`ses_opt`seasonal_es_opt]; 1e-6];

  res_ps:.fc.forecast[ms_ps; t; h; `freq`fitted!(freq; 1b)];
  .tsfs._check_tbl_exact["tieout ragged panel SES per-series equals panel fc"; res_ps`forecast; res`forecast; 1e-14];
  .tsfs._check_tbl_exact["tieout ragged panel SES per-series equals panel fv"; res_ps`fitted; res`fitted; 1e-14];

  fs:.fc.fit[ms; t; (enlist `freq)!enlist freq];
  pr:.fc.predict[fs; h; ()!()];
  .tsfs._check_tbl_exact["tieout ragged panel SES fit+predict equals forecast"; pr; res`forecast; 1e-14];
  .tsfs._check_tbl_exact["tieout ragged panel SES fitted_values equals forecast fitted"; .fc.fitted_values fs; res`fitted; 1e-14];
 };
.tsfs._run_panel_case .tsfs.ref`panel_case;

/ ---------------------------------------------------------------------------
/ 4. Conformal-interval integration tie-out for all 4 SES models
/ ---------------------------------------------------------------------------
.tsfs._run_conformal_cases:{[cases]
  {[c]
    nm:c`name;
    lbl:"tieout sf SES conformal[",nm,"]";
    kind:c`kind;
    freq:.tsfs._parse_freq c`q_freq;
    h:`long$c`h;
    nw:`long$c`n_windows;
    meth:`$c`method;
    lvls:`float$c`levels;
    t:.tsfs._make_input[c`input; kind];
    ci:.fc.conformal[`n_windows`h`method!(nw; h; meth)];
    ms:(
      .sf.ses[(enlist `alpha)!enlist `float$c`alpha];
      .sf.ses_opt[()!()];
      .sf.seasonal_es[`season_length`alpha!(`long$c`season_length; `float$c`seas_alpha)];
      .sf.seasonal_es_opt[(enlist `season_length)!enlist `long$c`season_length]);
    ms_ps:.tsfs._strip_panel each ms;
    exp_fc:.tsfs._make_ref_df[c`forecast; kind];

    got_fc:.fc.forecast[ms; t; h; `freq`level`intervals!(freq; lvls; ci)];
    .tsfs._check_tbl_exact[lbl," forecast"; got_fc; exp_fc; 1e-10];

    fs:.fc.fit[ms; t; `freq`intervals!(freq; ci)];
    got_pr:.fc.predict[fs; h; (enlist `level)!enlist lvls];
    .tsfs._check_tbl_exact[lbl," fit+predict equals forecast"; got_pr; got_fc; 1e-14];

    got_ps:.fc.forecast[ms_ps; t; h; `freq`level`intervals!(freq; lvls; ci)];
    .tsfs._check_tbl_exact[lbl," per-series equals panel"; got_ps; got_fc; 1e-14];
   } each cases;
 };
.tsfs._run_conformal_cases .tsfs.ref`conformal_cases;
