/ Tie-out tests for Wave P3 (qforecast.prophet Stan log posterior and gradient)
/ Compares .prophet._data, .prophet._init_par, .prophet.logpost, and .prophet.logpost_grad
/ against CmdStanModel(prophet_model.bin).log_prob(jacobian=False, sig_figs=17) fixtures
/ in test/reference/prophet_logpost.json.

-1 "\ntieout: prophet log posterior and analytic gradient";

.tpl._is_jnull:{[x]
  if[(::)~x; :1b];
  if[-9h=type x; :null x];
  0b
 };

.tpl._parse_time:{[vals;kind]
  if[0=count vals; :$[kind~"timestamp"; 0#0Np; 0#2000.01.01]];
  $[kind~"timestamp";
    {"P"$ssr[x;"T";"D"]} each vals;
    "D"$vals]
 };

.tpl._parse_float:{[vals]
  if[0=count vals; :0#0f];
  `float$vals
 };

.tpl._parse_mat:{[rows]
  if[0=count rows; :()];
  {`float$x} each rows
 };

.tpl._parse_seas_arg:{[v]
  if[10h=type v; :`$v];
  if[-1h=type v; :v];
  `long$v
 };

.tpl._assert_mat_approx:{[lbl;actual;expected;tol]
  ok:$[(count actual)=count expected;
    all {[a;e;tol]
      $[(count a)=count e;
        (not any null a) and all tol>=abs (`float$a)-`float$e;
        0b]
     }[;;tol]'[actual;expected];
    0b];
  .tst._record[lbl; ok; "shape actual=",(-3!(count actual; count first actual)),
    " expected=",(-3!(count expected; count first expected))," tol=",string tol]
 };

.tpl._build_holidays:{[hrows;kind]
  if[.tpl._is_jnull hrows; :(::)];
  if[0=count hrows; :(::)];
  r0:first hrows;
  ks:key r0;
  d:`holiday`ds!(`${x`holiday} each hrows; .tpl._parse_time[{x`ds} each hrows; kind]);
  if[`lower_window in ks;
    d[`lower_window]:`long${x`lower_window} each hrows;
    d[`upper_window]:`long${x`upper_window} each hrows];
  if[`prior_scale in ks;
    d[`prior_scale]:{v:x`prior_scale; $[.tpl._is_jnull v; 0nf; `float$v]} each hrows];
  flip d
 };

.tpl._build_table:{[inp;kind;bcols]
  ks:key inp;
  bs:$[0=count bcols; 0#`; `$bcols];
  vals:{[inp;kind;bs;k]
    v:inp k;
    $[k~`ds; .tpl._parse_time[v; kind];
      k in bs; `boolean$v;
      .tpl._parse_float v]
   }[inp;kind;bs] each ks;
  flip ks!vals
 };

.tpl._build_model_opts:{[mo;hol]
  o:(enlist `)!enlist (::);
  ks:key mo;
  if[`growth in ks; o[`growth]:`$mo`growth];
  if[`scaling in ks; o[`scaling]:`$mo`scaling];
  if[`n_changepoints in ks; o[`n_changepoints]:`long$mo`n_changepoints];
  if[`changepoint_range in ks; o[`changepoint_range]:`float$mo`changepoint_range];
  if[`changepoint_prior_scale in ks; o[`changepoint_prior_scale]:`float$mo`changepoint_prior_scale];
  if[`yearly_seasonality in ks; o[`yearly_seasonality]:.tpl._parse_seas_arg mo`yearly_seasonality];
  if[`weekly_seasonality in ks; o[`weekly_seasonality]:.tpl._parse_seas_arg mo`weekly_seasonality];
  if[`daily_seasonality in ks; o[`daily_seasonality]:.tpl._parse_seas_arg mo`daily_seasonality];
  if[`seasonality_mode in ks; o[`seasonality_mode]:`$mo`seasonality_mode];
  if[`holidays_mode in ks; o[`holidays_mode]:`$mo`holidays_mode];
  if[`seasonality_prior_scale in ks; o[`seasonality_prior_scale]:`float$mo`seasonality_prior_scale];
  if[`holidays_prior_scale in ks; o[`holidays_prior_scale]:`float$mo`holidays_prior_scale];
  if[not (::)~hol; o[`holidays]:hol];
  1_o
 };

.tpl._apply_added_seas:{[m;sp]
  o:(enlist `)!enlist (::);
  ks:key sp;
  if[`prior_scale in ks; o[`prior_scale]:`float$sp`prior_scale];
  if[`mode in ks; o[`mode]:`$sp`mode];
  if[`condition_name in ks;
    if[not .tpl._is_jnull sp`condition_name; o[`condition_name]:`$sp`condition_name]];
  .prophet.add_seasonality[m; `$sp`name; `float$sp`period; `long$sp`fourier_order; 1_o]
 };

.tpl._apply_added_reg:{[m;rp]
  o:(enlist `)!enlist (::);
  ks:key rp;
  if[`prior_scale in ks; o[`prior_scale]:`float$rp`prior_scale];
  if[`standardize in ks;
    stdv:rp`standardize;
    o[`standardize]:$[10h=type stdv; `$stdv; `boolean$stdv]];
  if[`mode in ks; o[`mode]:`$rp`mode];
  .prophet.add_regressor[m; `$rp`name; 1_o]
 };

.tpl._parse_par:{[p]
  `k`m`delta`sigma_obs`beta!(
    `float$p`k;
    `float$p`m;
    .tpl._parse_float p`delta;
    `float$p`sigma_obs;
    .tpl._parse_float p`beta)
 };

.tpl.ref:.j.k raze read0 `:test/reference/prophet_logpost.json;

/ ---------------------------------------------------------------------------
/ Blocker guard: test_prophet_logpost_oracle_settings
/ Verifies oracle metadata (jacobian=false, sig_figs=17, constrained params)
/ and asserts that default-precision / default-jacobian sentinels fail the
/ 1e-9 gate before comparing any series.
/ ---------------------------------------------------------------------------
.tpl._check_oracle_settings:{[ref]
  os:ref`oracle_settings;
  ok_jac:0b~`boolean$os`jacobian;
  ok_sf:17=`long$os`sig_figs;
  ok_sc:"constrained"~os`params_scale;
  sent:os`sentinel;
  diff_17:(`float$sent`lp_sig17_b)-`float$sent`lp_sig17_a;
  diff_def_sig:(`float$sent`lp_default_sig_figs_b)-`float$sent`lp_default_sig_figs_a;
  diff_def_jac:(`float$sent`lp_default_jacobian_b)-`float$sent`lp_default_jacobian_a;
  ok_sent_sig:1e-9<abs diff_def_sig-diff_17;
  ok_sent_jac:1e-9<abs diff_def_jac-diff_17;
  all_ok:ok_jac and ok_sf and ok_sc and ok_sent_sig and ok_sent_jac;
  .tst.assert["test_prophet_logpost_oracle_settings"; all_ok];
  all_ok
 };

.tpl.oracle_ok:.tpl._check_oracle_settings .tpl.ref;

.tpl._run_case:{[c]
  lbl:"tieout prophet logpost[",c[`name],"]";
  kind:c`ds_kind;
  hol:.tpl._build_holidays[c`holidays; kind];
  t:.tpl._build_table[c`input; kind; c`bool_cols];
  mo:$[99h=type c`model_opts; c`model_opts; (0#`)!()];
  m:.prophet.model[.tpl._build_model_opts[mo; hol]];
  if[0<count c`added_seasonalities;
    m:.tpl._apply_added_seas/[m; c`added_seasonalities]];
  if[0<count c`added_regressors;
    m:.tpl._apply_added_reg/[m; c`added_regressors]];

  / 1. Stan data dictionary tie-out via .prophet._data
  d:.prophet._data[m; t];
  ds:c`data_summary;
  .tst.assert_equal[lbl," T"; d`T; `long$ds`T];
  .tst.assert_equal[lbl," S"; d`S; `long$ds`S];
  .tst.assert_equal[lbl," K"; d`K; `long$ds`K];
  .tst.assert_equal[lbl," trend_indicator"; d`trend_indicator; `long$ds`trend_indicator];
  .tst.assert_approx[lbl," tau"; d`tau; `float$ds`tau; 1e-12];
  .tst.assert_approx[lbl," t_change"; d`t_change; .tpl._parse_float ds`t_change; 1e-12];
  .tst.assert_approx[lbl," sigmas"; d`sigmas; .tpl._parse_float ds`sigmas; 1e-12];
  .tst.assert_approx[lbl," s_a"; d`s_a; .tpl._parse_float ds`s_a; 1e-12];
  .tst.assert_approx[lbl," s_m"; d`s_m; .tpl._parse_float ds`s_m; 1e-12];
  idx:`long$ds`sample_idx;
  .tst.assert_approx[lbl," y sample"; (d`y) idx; .tpl._parse_float ds`y_sample; 1e-12];
  .tst.assert_approx[lbl," t sample"; (d`t) idx; .tpl._parse_float ds`t_sample; 1e-12];
  .tst.assert_approx[lbl," cap sample"; (d`cap) idx; .tpl._parse_float ds`cap_sample; 1e-12];
  .tpl._assert_mat_approx[lbl," X sample"; (d`X) idx; .tpl._parse_mat ds`X_sample; 1e-12];

  / 2. Initial parameters tie-out via .prophet._init_par
  ip:.prophet._init_par[d`model; d];
  ip_k:.prophet._init_par[d`model; d`K];
  .tst.assert_equal[lbl," _init_par dict equals int K"; ip; ip_k];
  exp_ip:.tpl._parse_par c`init_par;
  .tst.assert_approx[lbl," init_par k"; ip`k; exp_ip`k; 1e-12];
  .tst.assert_approx[lbl," init_par m"; ip`m; exp_ip`m; 1e-12];
  .tst.assert_approx[lbl," init_par delta"; ip`delta; exp_ip`delta; 1e-12];
  .tst.assert_approx[lbl," init_par sigma_obs"; ip`sigma_obs; exp_ip`sigma_obs; 1e-12];
  .tst.assert_approx[lbl," init_par beta"; ip`beta; exp_ip`beta; 1e-12];

  / 3. Log posterior and analytic gradient at all 6 parameter points
  pts:c`points;
  p0:.tpl._parse_par (first pts)`params;
  lp0_q:.prophet.logpost[d; p0];
  lp0_ref:`float$(first pts)`lp;

  {[lbl;d;lp0_q;lp0_ref;pt]
    plbl:lbl,"[",pt[`label],"]";
    par:.tpl._parse_par pt`params;
    lp_q:.prophet.logpost[d; par];
    lp_ref:`float$pt`lp;
    / Difference of log densities between points (1e-9 gate) and direct Stan lp__ match
    .tst.assert_approx[plbl," lp diff"; lp_q-lp0_q; lp_ref-lp0_ref; 1e-9];
    .tst.assert_approx[plbl," lp exact"; lp_q; lp_ref; 1e-9];

    / Map natural-scale gradient to Stan's unconstrained scale (sigma_obs via log transform)
    gq:.prophet.logpost_grad[d; par];
    gref:pt`grad_unconstrained;
    .tst.assert_approx[plbl," grad k"; gq`k; `float$gref`k; 1e-8];
    .tst.assert_approx[plbl," grad m"; gq`m; `float$gref`m; 1e-8];
    .tst.assert_approx[plbl," grad delta"; gq`delta; .tpl._parse_float gref`delta; 1e-8];
    .tst.assert_approx[plbl," grad sigma_obs (unconstrained)"; (par`sigma_obs)*gq`sigma_obs; `float$gref`sigma_obs; 1e-8];
    .tst.assert_approx[plbl," grad beta"; gq`beta; .tpl._parse_float gref`beta; 1e-8];
   }[lbl;d;lp0_q;lp0_ref] each pts;

  / For the sentinel series, confirm q's logpost diff rejects the default-precision sentinel
  if[c[`name]~"daily_731";
    sent:(.tpl.ref`oracle_settings)`sentinel;
    p1:.tpl._parse_par (pts 1)`params;
    lp1_q:.prophet.logpost[d; p1];
    diff_q:lp1_q-lp0_q;
    diff_def_sig:(`float$sent`lp_default_sig_figs_b)-`float$sent`lp_default_sig_figs_a;
    diff_def_jac:(`float$sent`lp_default_jacobian_b)-`float$sent`lp_default_jacobian_a;
    .tst.assert["test_prophet_logpost_oracle_settings q rejects default sig_figs"; 1e-9<abs diff_q-diff_def_sig];
    .tst.assert["test_prophet_logpost_oracle_settings q rejects default jacobian"; 1e-9<abs diff_q-diff_def_jac]];
 };

if[.tpl.oracle_ok;
  .tpl._run_case each .tpl.ref`cases];
