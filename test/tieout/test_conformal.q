/ Tie-out tests for Wave C5 (conformal prediction intervals)
/ Compares .fc.conformal, .fc._quantile, .fc._conformity_scores,
/ .fc._conformal_distribution, .fc._conformal_error, and driver integration
/ (.fc.fit, .fc.predict, .fc.forecast, .fc.cross_validation) against
/ statsforecast 2.1.1 fixtures in test/reference/conformal.json.

-1 "\ntieout: conformal prediction intervals";

.tcf._parse_ds:{[vals;kind]
  $[kind~"int"; `long$vals;
    kind~"date"; "D"$vals;
    "P"$vals]
 };

.tcf._parse_float:{[vals]
  {$[(::)~x; 0n; `float$x]} each vals
 };

.tcf._make_input:{[obj;kind]
  ([] id:`$obj`id; ds:.tcf._parse_ds[obj`ds;kind]; y:.tcf._parse_float obj`y)
 };

.tcf._make_ref_df:{[obj;kind]
  cs:`$obj`cols;
  dat:obj`data;
  vals:{[dat;kind;c]
    raw:dat c;
    $[c~`unique_id; `$raw;
      c in `ds`cutoff; .tcf._parse_ds[raw;kind];
      .tcf._parse_float raw]
   }[dat;kind] each cs;
  .fc.from_ref_names flip cs!vals
 };

.tcf._strip_panel:{[m] (`panel_fit`panel_predict) _ m};

.tcf._make_drift_stub:{[]
  .fc.spec[`LinearDriftStub;
    {[ctx;o]
      y:ctx`y; n:count y;
      sl:$[n>1; ((last y)-first y)%n-1; 0f];
      `last`slope!(last y; sl)};
    {[f;h;fctx;lvl]
      enlist[`mean]!enlist (f`last)+(f`slope)*1f+til h};
    (enlist `intervals)!enlist `none]
 };

.tcf._check_tbl:{[lbl;got;exp_t;exact_cols;tol]
  .tst.assert_equal[lbl," cols"; cols got; cols exp_t];
  {[lbl;got;exp_t;c]
    .tst.assert_equal[lbl," ",string c; got c; exp_t c];
   }[lbl;got;exp_t] each exact_cols;
  val_cols:(cols exp_t) except exact_cols;
  {[lbl;got;exp_t;tol;c]
    .tst.assert_approx[lbl," ",string c; got c; exp_t c; tol];
   }[lbl;got;exp_t;tol] each val_cols;
 };

.tcf.ref:.j.k raze read0 `:test/reference/conformal.json;

/ ---------------------------------------------------------------------------
/ 1. Empirical quantile parity against numpy.quantile (linear interpolation)
/ ---------------------------------------------------------------------------
.tcf._run_quantile:{[qc]
  x:`float$qc`x;
  ps:`float$qc`ps;
  ex:`float$qc`expected;
  .tst.assert_approx["tieout _quantile matches numpy linear"; .fc._quantile[x;ps]; ex; 1e-14];
  if[.fc.has `.desc.quantile;
    .tst.assert_approx["tieout .desc.quantile matches numpy linear";
      `float$.desc.quantile[x;ps]; ex; 1e-14]];
  .tst.assert["tieout _quantile propagates null"; all null .fc._quantile[0n,x;ps]];
 };
.tcf._run_quantile .tcf.ref`quantile_check;

/ ---------------------------------------------------------------------------
/ 2. Forecast & fit+predict cases (2 methods x 2 n_windows x 3 core models)
/ ---------------------------------------------------------------------------
.tcf._run_forecast_cases:{[ref]
  pan:ref`panel;
  kind:pan`kind;
  m_len:`long$pan`season_length;
  t:.tcf._make_input[pan`input;kind];
  p:.fc.panel[t;()!()];
  ctxs:.fc._extract_ctxs p;
  uids:p`ids;

  m_nv:.fc.naive[(enlist `alias)!enlist `Naive];
  m_sn:.fc.seasonal_naive[`season_length`alias!(m_len;`SeasonalNaive)];
  m_dr:.tcf._make_drift_stub[];
  models:(m_nv; m_sn; m_dr);
  models_ps:.tcf._strip_panel each models;

  cases:ref`forecast_cases;
  .tst.assert_equal["conformal.json has 4 forecast cases"; count cases; 4];

  {[t;ctxs;uids;models;models_ps;kind;c]
    nm:c`name;
    lbl:"tieout conformal[",nm,"]";
    h:`long$c`h;
    nw:`long$c`n_windows;
    meth:`$c`method;
    lvls:`float$c`levels;
    ci:.fc.conformal[`n_windows`h`method!(nw;h;meth)];

    / 2a. Direct conformity scores tie-out per model and series
    cs_ref:c`conformity_scores;
    {[ctxs;uids;ci;cs_ref;lbl;m]
      al:m`alias;
      mref:cs_ref al;
      {[ctxs;uids;ci;mref;lbl;m;al;i]
        uid:uids i;
        got_cs:.fc._conformity_scores[m; ctxs i; ci];
        exp_cs:.tcf._parse_float each mref uid;
        .tst.assert_equal[lbl," cs shape ",(string al)," ",string uid;
          (count got_cs; count first got_cs); (count exp_cs; count first exp_cs)];
        .tst.assert_approx[lbl," cs values ",(string al)," ",string uid;
          raze got_cs; raze exp_cs; 1e-12];
       }[ctxs;uids;ci;mref;lbl;m;al] each til count uids;
     }[ctxs;uids;ci;cs_ref;lbl] each models;

    / 2b. .fc.forecast tie-out against statsforecast
    exp_fc:.tcf._make_ref_df[c`forecast;kind];
    got_fc:.fc.forecast[models; t; h; `level`intervals!(lvls; ci)];
    .tcf._check_tbl[lbl," forecast"; got_fc; exp_fc; `id`ds; 1e-10];

    / 2c. .fc.fit + .fc.predict equals .fc.forecast
    fs:.fc.fit[models; t; (enlist `intervals)!enlist ci];
    got_pr:.fc.predict[fs; h; (enlist `level)!enlist lvls];
    .tcf._check_tbl[lbl," fit+predict equals forecast"; got_pr; got_fc; `id`ds; 1e-15];

    / 2d. Per-series path equals panel path and threads:1b equals sequential
    got_ps:.fc.forecast[models_ps; t; h; `level`intervals!(lvls; ci)];
    .tcf._check_tbl[lbl," per-series equals panel"; got_ps; got_fc; `id`ds; 1e-15];

    got_th:.fc.forecast[models_ps; t; h; `level`intervals`threads!(lvls; ci; 1b)];
    .tcf._check_tbl[lbl," threads:1b equals sequential"; got_th; got_ps; `id`ds; 1e-15];
   }[t;ctxs;uids;models;models_ps;kind] each cases;
 };
.tcf._run_forecast_cases .tcf.ref;

/ ---------------------------------------------------------------------------
/ 3. Short-series warning fixture (n=8, h=3, n_windows=5 -> warns, uses 2)
/ ---------------------------------------------------------------------------
.tcf._run_short_warning:{[sw]
  .tst.assert["tieout conformal short_warning cases non-empty"; 0<count sw`cases];
  kind:sw`kind;
  t:.tcf._make_input[sw`input;kind];
  models:(.fc.naive[(enlist `alias)!enlist `Naive]; .tcf._make_drift_stub[]);
  {[t;models;kind;c]
    nm:c`name;
    lbl:"tieout conformal[",nm,"]";
    h:`long$c`h;
    nw:`long$c`n_windows;
    meth:`$c`method;
    lvls:`float$c`levels;
    ci:.fc.conformal[`n_windows`h`method!(nw;h;meth)];
    .fc._warnings:();
    got:.fc.forecast[models; t; h; `level`intervals!(lvls; ci)];
    .tst.assert[lbl," emits warning mentioning 16"; any .fc._warnings like "*16*"];
    exp_fc:.tcf._make_ref_df[c`forecast;kind];
    .tcf._check_tbl[lbl," forecast"; got; exp_fc; `id`ds; 1e-10];
   }[t;models;kind] each sw`cases;
 };
.tcf._run_short_warning .tcf.ref`short_warning;

/ ---------------------------------------------------------------------------
/ 4. Cross-validation conformal fixtures on 40-point series
/ ---------------------------------------------------------------------------
.tcf._run_cv_cases:{[cv40]
  .tst.assert["tieout conformal cv40 cases non-empty"; 0<count cv40`cases];
  kind:cv40`kind;
  m_len:`long$cv40`season_length;
  t:.tcf._make_input[cv40`input;kind];
  m_map:`Naive`SeasonalNaive`LinearDriftStub!(
    .fc.naive[(enlist `alias)!enlist `Naive];
    .fc.seasonal_naive[`season_length`alias!(m_len;`SeasonalNaive)];
    .tcf._make_drift_stub[]);
  {[t;m_map;kind;c]
    nm:c`name;
    lbl:"tieout conformal[",nm,"]";
    h:`long$c`h;
    nw:`long$c`n_windows;
    st:`long$c`step_size;
    rf:c`refit;
    rf_val:$[-1h=type rf; rf; `long$rf];
    cnw:`long$c`conformal_n_windows;
    ch:`long$c`conformal_h;
    meth:`$c`method;
    lvls:`float$c`levels;
    ms:m_map `$c`models;
    ms_ps:.tcf._strip_panel each ms;
    ci:.fc.conformal[`n_windows`h`method!(cnw;ch;meth)];
    co:`h`n_windows`step_size`refit`level`intervals!(h;nw;st;rf_val;lvls;ci);
    exp_cv:.tcf._make_ref_df[c`cv;kind];
    got_cv:.fc.cross_validation[ms; t; co];
    .tcf._check_tbl[lbl," cv"; got_cv; exp_cv; `id`ds`cutoff; 1e-10];
    got_ps:.fc.cross_validation[ms_ps; t; co];
    .tcf._check_tbl[lbl," per-series equals panel"; got_ps; got_cv; `id`ds`cutoff; 1e-15];
   }[t;m_map;kind] each cv40`cases;
 };
.tcf._run_cv_cases .tcf.ref`cv40;

/ ---------------------------------------------------------------------------
/ 5. Exception fixtures (short CV=10, CV no level, short forecast=6, etc.)
/ ---------------------------------------------------------------------------
.tcf._run_exceptions:{[ref]
  exs:ref`exceptions;
  m_nv:.fc.naive[(enlist `alias)!enlist `Naive];
  t40:.tcf._make_input[ref[`cv40;`input]; ref[`cv40;`kind]];

  / 5a. CV too short (n=10, h=3, n_windows=2 -> test_size=4 -> min=2*3+1+4=11)
  e_cv10:exs`cv_too_short_10;
  t10:.tcf._make_input[e_cv10`input; "date"];
  ci_cv:.fc.conformal[`n_windows`h!(`long$e_cv10`conformal_n_windows; `long$e_cv10`conformal_h)];
  msg_cv10:@[{[m;t;ci;u] .fc.cross_validation[enlist m; t; `h`n_windows`level`intervals!(3;2;enlist 80f;ci)]; ""}[m_nv;t10;ci_cv]; ::; {x}];
  .tst.assert["tieout exception cv_too_short_10 signals invalid_arg"; msg_cv10 like "invalid_arg:*"];
  .tst.assert["tieout exception cv_too_short_10 mentions min 11"; msg_cv10 like "*11*"];

  / 5b. CV without level
  msg_cvnl:@[{[m;t;ci;u] .fc.cross_validation[enlist m; t; `h`n_windows`intervals!(3;2;ci)]; ""}[m_nv;t40;ci_cv]; ::; {x}];
  .tst.assert["tieout exception cv_no_level signals invalid_arg"; msg_cvnl like "invalid_arg:*"];
  .tst.assert["tieout exception cv_no_level mentions level"; msg_cvnl like "*level*"];

  / 5c. Forecast too short (n=6, h=3 -> min=2*3+1=7)
  e_fc6:exs`forecast_too_short_6;
  t6:.tcf._make_input[e_fc6`input; "date"];
  msg_fc6:@[{[m;t;ci;u] .fc.forecast[enlist m; t; 3; `level`intervals!(enlist 80f;ci)]; ""}[m_nv;t6;ci_cv]; ::; {x}];
  .tst.assert["tieout exception forecast_too_short_6 signals invalid_arg"; msg_fc6 like "invalid_arg:*"];
  .tst.assert["tieout exception forecast_too_short_6 mentions min 7"; msg_fc6 like "*7*"];

  / 5d. Forecast without level
  msg_fcnl:@[{[m;t;ci;u] .fc.forecast[enlist m; t; 3; (enlist `intervals)!enlist ci]; ""}[m_nv;t40;ci_cv]; ::; {x}];
  .tst.assert["tieout exception forecast_no_level signals invalid_arg"; msg_fcnl like "invalid_arg:*"];
  .tst.assert["tieout exception forecast_no_level mentions level"; msg_fcnl like "*level*"];

  / 5e. n_windows < 2
  .tst.assert_throws["tieout exception n_windows < 2"; {.fc.conformal[`n_windows`h!(1;3)]}];
 };
.tcf._run_exceptions .tcf.ref;
