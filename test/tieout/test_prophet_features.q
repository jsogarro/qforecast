/ Tie-out tests for Wave P2 (qforecast.prophet seasonality, holiday, and regressor features)
/ Compares .prophet.fourier_series, .prophet.add_seasonality, .prophet.add_regressor,
/ .prophet._auto_seasonalities, .prophet._holiday_features, and .prophet._features
/ against prophet 1.6.0 fixtures in test/reference/prophet_features.json.

-1 "\ntieout: prophet seasonality, holiday, and regressor features";

.tpf._is_jnull:{[x]
  if[(::)~x; :1b];
  if[-9h=type x; :null x];
  0b
 };

.tpf._parse_time:{[vals;kind]
  if[0=count vals; :$[kind~"timestamp"; 0#0Np; 0#2000.01.01]];
  $[kind~"timestamp";
    {"P"$ssr[x;"T";"D"]} each vals;
    "D"$vals]
 };

.tpf._parse_float:{[vals]
  if[0=count vals; :0#0f];
  `float$vals
 };

.tpf._parse_syms:{[vals]
  if[0=count vals; :0#`];
  `$vals
 };

.tpf._parse_mat:{[rows]
  if[0=count rows; :()];
  {`float$x} each rows
 };

.tpf._assert_mat_approx:{[lbl;actual;expected;tol]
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

.tpf._parse_seas_arg:{[v]
  if[10h=type v; :`$v];
  if[-1h=type v; :v];
  `long$v
 };

.tpf._build_holidays:{[hrows;kind]
  if[.tpf._is_jnull hrows; :(::)];
  if[0=count hrows; :(::)];
  r0:first hrows;
  ks:key r0;
  d:`holiday`ds!(`${x`holiday} each hrows; .tpf._parse_time[{x`ds} each hrows; kind]);
  if[`lower_window in ks;
    d[`lower_window]:`long${x`lower_window} each hrows;
    d[`upper_window]:`long${x`upper_window} each hrows];
  if[`prior_scale in ks;
    d[`prior_scale]:{v:x`prior_scale; $[.tpf._is_jnull v; 0nf; `float$v]} each hrows];
  flip d
 };

.tpf._build_table:{[inp;kind;bcols]
  ks:key inp;
  bs:.tpf._parse_syms bcols;
  vals:{[inp;kind;bs;k]
    v:inp k;
    $[k~`ds; .tpf._parse_time[v; kind];
      k in bs; `boolean$v;
      .tpf._parse_float v]
   }[inp;kind;bs] each ks;
  flip ks!vals
 };

.tpf._build_model_opts:{[mo;hol]
  o:(enlist `)!enlist (::);
  ks:key mo;
  if[`growth in ks; o[`growth]:`$mo`growth];
  if[`scaling in ks; o[`scaling]:`$mo`scaling];
  if[`yearly_seasonality in ks; o[`yearly_seasonality]:.tpf._parse_seas_arg mo`yearly_seasonality];
  if[`weekly_seasonality in ks; o[`weekly_seasonality]:.tpf._parse_seas_arg mo`weekly_seasonality];
  if[`daily_seasonality in ks; o[`daily_seasonality]:.tpf._parse_seas_arg mo`daily_seasonality];
  if[`seasonality_mode in ks; o[`seasonality_mode]:`$mo`seasonality_mode];
  if[`holidays_mode in ks; o[`holidays_mode]:`$mo`holidays_mode];
  if[`seasonality_prior_scale in ks; o[`seasonality_prior_scale]:`float$mo`seasonality_prior_scale];
  if[`holidays_prior_scale in ks; o[`holidays_prior_scale]:`float$mo`holidays_prior_scale];
  if[not (::)~hol; o[`holidays]:hol];
  1_o
 };

.tpf._apply_added_seas:{[m;sp]
  o:(enlist `)!enlist (::);
  ks:key sp;
  if[`prior_scale in ks; o[`prior_scale]:`float$sp`prior_scale];
  if[`mode in ks; o[`mode]:`$sp`mode];
  if[`condition_name in ks;
    if[not .tpf._is_jnull sp`condition_name; o[`condition_name]:`$sp`condition_name]];
  .prophet.add_seasonality[m; `$sp`name; `float$sp`period; `long$sp`fourier_order; 1_o]
 };

.tpf._apply_added_reg:{[m;rp]
  o:(enlist `)!enlist (::);
  ks:key rp;
  if[`prior_scale in ks; o[`prior_scale]:`float$rp`prior_scale];
  if[`standardize in ks;
    stdv:rp`standardize;
    o[`standardize]:$[10h=type stdv; `$stdv; `boolean$stdv]];
  if[`mode in ks; o[`mode]:`$rp`mode];
  .prophet.add_regressor[m; `$rp`name; 1_o]
 };

.tpf._check_feature_block:{[lbl;res;fb]
  idx:`long$fb`sample_idx;
  .tst.assert_equal[lbl," cols"; res`cols; .tpf._parse_syms fb`cols];
  .tpf._assert_mat_approx[lbl," X"; (res`X) idx; .tpf._parse_mat fb`X; 1e-12];
  .tst.assert_approx[lbl," prior_scales"; res`prior_scales; .tpf._parse_float fb`prior_scales; 1e-12];
  exp_cnames:.tpf._parse_syms fb`component_col_names;
  cc:res`component_cols;
  .tst.assert_equal[lbl," component_cols names"; cols cc; exp_cnames];
  exp_cc:fb`component_cols;
  {[lbl;cc;exp_cc;cn]
    .tst.assert_equal[lbl," component_cols[",string[cn],"]"; `long$cc cn; `long$exp_cc cn];
   }[lbl;cc;exp_cc] each exp_cnames;
  exp_m:fb`modes;
  .tst.assert_equal[lbl," modes additive"; (res`modes)`additive; .tpf._parse_syms exp_m`additive];
  .tst.assert_equal[lbl," modes multiplicative"; (res`modes)`multiplicative; .tpf._parse_syms exp_m`multiplicative];
 };

.tpf.ref:.j.k raze read0 `:test/reference/prophet_features.json;

/ 1. Standalone .prophet.fourier_series tie-out
.tpf._run_fourier:{[fc]
  lbl:"tieout fourier[",fc[`name],"]";
  ds:.tpf._parse_time[fc`ds; fc`ds_kind];
  got:.prophet.fourier_series[ds; `float$fc`period; `long$fc`order];
  .tpf._assert_mat_approx[lbl; got; .tpf._parse_mat fc`matrix; 1e-12];
 };

.tpf._run_fourier each .tpf.ref`fourier_cases;

/ 2. Full feature pipeline tie-out
.tpf._run_case:{[c]
  lbl:"tieout prophet features[",c[`name],"]";
  kind:c`ds_kind;
  hol:.tpf._build_holidays[c`holidays; kind];
  t:.tpf._build_table[c`input; kind; c`bool_cols];
  mo:$[99h=type c`model_opts; c`model_opts; (0#`)!()];
  m:.prophet.model[.tpf._build_model_opts[mo; hol]];
  if[0<count c`added_seasonalities;
    m:.tpf._apply_added_seas/[m; c`added_seasonalities]];
  if[0<count c`added_regressors;
    m:.tpf._apply_added_reg/[m; c`added_regressors]];

  sr:.prophet._setup[m; t; 1b];
  m1:.prophet._auto_seasonalities[sr`model];
  hist:sr`df;

  / Check auto + custom seasonalities order and properties
  exp_sord:.tpf._parse_syms c`expected_seasonalities_order;
  .tst.assert_equal[lbl," seasonalities keys"; key m1`seasonalities; exp_sord];
  exp_s:c`expected_seasonalities;
  {[lbl;ms;exp_s;sk]
    g:ms sk; e:exp_s sk;
    .tst.assert_approx[lbl," seas[",string[sk],"] period"; g`period; `float$e`period; 1e-12];
    .tst.assert_equal[lbl," seas[",string[sk],"] order"; g`fourier_order; `long$e`fourier_order];
    .tst.assert_approx[lbl," seas[",string[sk],"] prior_scale"; g`prior_scale; `float$e`prior_scale; 1e-12];
    .tst.assert_equal[lbl," seas[",string[sk],"] mode"; g`mode; `$e`mode];
    ec:$[.tpf._is_jnull e`condition_name; `; `$e`condition_name];
    gc:$[(::)~g`condition_name; `; g`condition_name];
    .tst.assert_equal[lbl," seas[",string[sk],"] condition_name"; gc; ec];
   }[lbl;m1`seasonalities;exp_s] each exp_sord;

  / Check regressor mu/std after _setup
  if[99h=type c`expected_regressors;
    exp_r:c`expected_regressors;
    {[lbl;mr;exp_r;rk]
      g:mr rk; e:exp_r rk;
      .tst.assert_approx[lbl," reg[",string[rk],"] mu"; g`mu; `float$e`mu; 1e-12];
      .tst.assert_approx[lbl," reg[",string[rk],"] std"; g`std; `float$e`std; 1e-12];
      .tst.assert_approx[lbl," reg[",string[rk],"] prior_scale"; g`prior_scale; `float$e`prior_scale; 1e-12];
      .tst.assert_equal[lbl," reg[",string[rk],"] mode"; g`mode; `$e`mode];
     }[lbl;m1`extra_regressors;exp_r] each key exp_r];

  / Check _features on training history
  res:.prophet._features[m1; hist];
  m2:res`model;
  .tpf._check_feature_block[lbl; res; c`features];

  / Check train_holiday_names
  exp_thn:c`train_holiday_names;
  $[.tpf._is_jnull exp_thn;
    .tst.assert[lbl," train_holiday_names unset"; (::)~m2`train_holiday_names];
    .tst.assert_equal[lbl," train_holiday_names"; m2`train_holiday_names; .tpf._parse_syms exp_thn]];

  / Check _features on future table when present
  if[`future_input in key c;
    ft:.tpf._build_table[c`future_input; kind; c`bool_cols];
    fsr:.prophet._setup[m2; ft; 0b];
    fres:.prophet._features[m2; fsr`df];
    .tpf._check_feature_block[lbl," future"; fres; c`future_features]];
 };

.tpf._run_case each .tpf.ref`feature_cases;
