/ Unit tests and edge-case guards for Wave P3 (qforecast.prophet log posterior & gradient)

-1 "\nunit: prophet log posterior, analytic gradient, and _data/_init_par guards";

.tplu._pack:{[par]
  (par`k; par`m),par[`delta],(enlist par`sigma_obs),par`beta
 };

.tplu._unpack:{[v;ns;nk]
  `k`m`delta`sigma_obs`beta!(v 0; v 1; ns#2_v; v 2+ns; nk#(3+ns)_v)
 };

.tplu._check_numgrad:{[lbl;d;par;tol]
  ns:d`S; nk:d`K;
  v:.tplu._pack par;
  f:{[d;ns;nk;x] .prophet.logpost[d; .tplu._unpack[x;ns;nk]]}[d;ns;nk];
  ng:.opt.grad[f; v];
  ag:.tplu._pack .prophet.logpost_grad[d; par];
  .tst.assert_approx[lbl; ag; ng; tol];
 };

/ Ensure qstats .opt.grad is available for the numerical gradient tests
.tst.assert["qstats .opt.grad available for logpost gradient check"; .fc.has `.opt.grad];

/ ---------------------------------------------------------------------------
/ 1. Numerical gradient check (.opt.grad of .prophet.logpost == .prophet.logpost_grad)
/    across linear, logistic, flat, additive, multiplicative, mixed, and S=1/K=1
/ ---------------------------------------------------------------------------
.tplu.n:30;
.tplu.idx:`float$til .tplu.n;
.tplu.tlin:([]
  ds:2020.01.01+til .tplu.n;
  y:20f+(0.5*.tplu.idx)+3f*sin 0.9*.tplu.idx;
  x1:10f+0.2*.tplu.idx);

/ Linear additive with holidays and regressor
.tplu.hol:([] holiday:enlist `promo; ds:enlist 2020.01.15; lower_window:enlist -1; upper_window:enlist 1; prior_scale:enlist 4f);
.tplu.mlin:.prophet.model[`n_changepoints`holidays!(4; .tplu.hol)];
.tplu.mlin:.prophet.add_regressor[.tplu.mlin; `x1; `prior_scale`mode!(3f; `multiplicative)];
.tplu.dlin:.prophet._data[.tplu.mlin; .tplu.tlin];
.tplu.plin:.prophet._init_par[.tplu.dlin`model; .tplu.dlin];
.tplu.plin_p:`k`m`delta`sigma_obs`beta!(
  0.42; 0.35; 0.06 -0.04 0.08 -0.05; 0.28;
  ((count .tplu.dlin`sigmas)#0.07 -0.05 0.03 -0.04 0.06 -0.02 0.05 -0.03 0.04 0.02));
.tplu._check_numgrad["numgrad linear additive+mult perturbed"; .tplu.dlin; .tplu.plin_p; 1e-6];
.tplu._check_numgrad["numgrad linear at initial (delta=0)"; .tplu.dlin; .tplu.plin; 1e-6];

/ Linear multiplicative
.tplu.mmul:.prophet.model[`n_changepoints`seasonality_mode!(3; `multiplicative)];
.tplu.dmul:.prophet._data[.tplu.mmul; ([] ds:.tplu.tlin`ds; y:.tplu.tlin`y)];
.tplu.pmul:`k`m`delta`sigma_obs`beta!(0.5; 0.3; 0.05 -0.07 0.04; 0.22; 0.08 -0.06 0.04 -0.05 0.03 -0.02);
.tplu._check_numgrad["numgrad linear multiplicative"; .tplu.dmul; .tplu.pmul; 1e-6];

/ Logistic with cap and floor
.tplu.tlog:flip `ds`y`cap`floor!(
  2020.01.01+til .tplu.n;
  15f+(0.6*.tplu.idx)+1.5*sin 0.9*.tplu.idx;
  50f+0.3*.tplu.idx;
  5f+0.1*.tplu.idx);
.tplu.mlog:.prophet.model[`growth`n_changepoints`seasonality_mode!(`logistic; 4; `multiplicative)];
.tplu.dlog:.prophet._data[.tplu.mlog; .tplu.tlog];
.tplu.plog:`k`m`delta`sigma_obs`beta!(1.6; 0.45; 0.12 -0.08 0.09 -0.06; 0.31; 0.05 -0.04 0.06 -0.03 0.02 -0.05);
.tplu._check_numgrad["numgrad logistic multiplicative"; .tplu.dlog; .tplu.plog; 1e-6];
.tplu._check_numgrad["numgrad logistic at initial (delta=0)"; .tplu.dlog; .prophet._init_par[.tplu.dlog`model; .tplu.dlog]; 1e-6];

/ Flat growth
.tplu.mflt:.prophet.model[`growth`n_changepoints!(`flat; 3)];
.tplu.dflt:.prophet._data[.tplu.mflt; ([] ds:.tplu.tlin`ds; y:.tplu.tlin`y)];
.tplu.pflt:`k`m`delta`sigma_obs`beta!(0.3; 0.65; 0.05 -0.04 0.06; 0.25; 0.04 -0.03 0.02 -0.05 0.06 -0.01);
.tplu._check_numgrad["numgrad flat growth"; .tplu.dflt; .tplu.pflt; 1e-6];

/ Zero changepoints (dummy S=1) and no seasonalities (dummy K=1)
.tplu.mmin:.prophet.model[`n_changepoints`yearly_seasonality`weekly_seasonality`daily_seasonality!(0; 0b; 0b; 0b)];
.tplu.dmin:.prophet._data[.tplu.mmin; ([] ds:.tplu.tlin`ds; y:.tplu.tlin`y)];
.tplu.pmin:`k`m`delta`sigma_obs`beta!(0.4; 0.5; enlist 0.04; 0.3; enlist -0.07);
.tplu._check_numgrad["numgrad minimal S=1 K=1"; .tplu.dmin; .tplu.pmin; 1e-6];

/ ---------------------------------------------------------------------------
/ 2. Flat and logistic structural properties
/ ---------------------------------------------------------------------------
/ Flat growth: k and delta enter only via priors
.tplu.gflt:.prophet.logpost_grad[.tplu.dflt; .tplu.pflt];
.tst.assert_approx["flat grad k is prior only (-k/25)"; .tplu.gflt`k; neg .tplu.pflt[`k]%25f; 1e-12];
.tst.assert_approx["flat grad delta is prior only (-sign/tau)";
  .tplu.gflt`delta; (neg `float$signum .tplu.pflt`delta)%.tplu.dflt`tau; 1e-12];

.tplu.pflt2:.tplu.pflt;
.tplu.pflt2[`k]:1.7;
.tst.assert_approx["flat lp change in k equals prior delta";
  .prophet.logpost[.tplu.dflt; .tplu.pflt2]-.prophet.logpost[.tplu.dflt; .tplu.pflt];
  (neg 0.5*1.7*1.7%25f)+0.5*0.3*0.3%25f; 1e-12];

/ Logistic extreme z values remain finite (no overflow NaN)
.tplu.plog_ext:`k`m`delta`sigma_obs`beta!(800f; 0.5; 4#0.1; 0.5; 6#0f);
.tplu.lp_ext:.prophet.logpost[.tplu.dlog; .tplu.plog_ext];
.tplu.g_ext:.prophet.logpost_grad[.tplu.dlog; .tplu.plog_ext];
.tst.assert["logistic extreme z logpost finite"; (not null .tplu.lp_ext) and 0w>abs .tplu.lp_ext];
.tst.assert["logistic extreme z grad finite";
  all (not null .tplu._pack .tplu.g_ext) and 0w>abs .tplu._pack .tplu.g_ext];

/ ---------------------------------------------------------------------------
/ 3. Minimal Stan data dictionary without cached A, X_sa, X_sm, model
/ ---------------------------------------------------------------------------
.tplu.raw_keys:`T`S`K`tau`trend_indicator`y`t`cap`t_change`X`sigmas`s_a`s_m;
.tplu.dlin_raw:.tplu.raw_keys#.tplu.dlin;
.tplu.dlog_raw:.tplu.raw_keys#.tplu.dlog;
.tst.assert_approx["logpost works without cached matrices (linear)";
  .prophet.logpost[.tplu.dlin_raw; .tplu.plin_p]; .prophet.logpost[.tplu.dlin; .tplu.plin_p]; 1e-12];
.tst.assert_approx["logpost_grad works without cached matrices (linear)";
  .tplu._pack .prophet.logpost_grad[.tplu.dlin_raw; .tplu.plin_p];
  .tplu._pack .prophet.logpost_grad[.tplu.dlin; .tplu.plin_p]; 1e-12];
.tst.assert_approx["logpost works without cached matrices (logistic)";
  .prophet.logpost[.tplu.dlog_raw; .tplu.plog]; .prophet.logpost[.tplu.dlog; .tplu.plog]; 1e-12];
.tst.assert_approx["logpost_grad works without cached matrices (logistic)";
  .tplu._pack .prophet.logpost_grad[.tplu.dlog_raw; .tplu.plog];
  .tplu._pack .prophet.logpost_grad[.tplu.dlog; .tplu.plog]; 1e-12];

/ ---------------------------------------------------------------------------
/ 4. _data handling of null y rows and insufficient non-null rows
/ ---------------------------------------------------------------------------
.tplu.tnull:([] ds:2020.01.01+til 6; y:10 0n 12 14 0n 18f);
.tplu.dnull:.prophet._data[.prophet.model[(enlist `n_changepoints)!enlist 2]; .tplu.tnull];
.tst.assert_equal["_data drops null y rows"; .tplu.dnull`T; 4];

.tst.assert_throws["_data rejects fewer than 2 non-null y rows (1 row)";
  {.prophet._data[.prophet.model[()!()]; ([] ds:2020.01.01 2020.01.02; y:10 0nf)]}];
.tst.assert_throws["_data rejects all-null y rows";
  {.prophet._data[.prophet.model[()!()]; ([] ds:2020.01.01 2020.01.02; y:0n 0nf)]}];
.tst.assert_throws["_data rejects missing y column";
  {.prophet._data[.prophet.model[()!()]; ([] ds:2020.01.01 2020.01.02)]}];

/ ---------------------------------------------------------------------------
/ 5. sigma_obs <= 0 and input validation guards
/ ---------------------------------------------------------------------------
.tplu.bad_sig0:@[.tplu.plin_p; `sigma_obs; :; 0f];
.tplu.bad_sign:@[.tplu.plin_p; `sigma_obs; :; -0.5];
.tplu.bad_sigu:@[.tplu.plin_p; `sigma_obs; :; 0nf];
.tplu.bad_sigi:@[.tplu.plin_p; `sigma_obs; :; 0w];

.tst.assert_throws["logpost rejects sigma_obs = 0"; {.prophet.logpost[.tplu.dlin; .tplu.bad_sig0]}];
.tst.assert_throws["logpost rejects sigma_obs < 0"; {.prophet.logpost[.tplu.dlin; .tplu.bad_sign]}];
.tst.assert_throws["logpost rejects null sigma_obs"; {.prophet.logpost[.tplu.dlin; .tplu.bad_sigu]}];
.tst.assert_throws["logpost rejects inf sigma_obs"; {.prophet.logpost[.tplu.dlin; .tplu.bad_sigi]}];

.tst.assert_throws["logpost_grad rejects sigma_obs = 0"; {.prophet.logpost_grad[.tplu.dlin; .tplu.bad_sig0]}];
.tst.assert_throws["logpost_grad rejects sigma_obs < 0"; {.prophet.logpost_grad[.tplu.dlin; .tplu.bad_sign]}];
.tst.assert_throws["logpost_grad rejects null sigma_obs"; {.prophet.logpost_grad[.tplu.dlin; .tplu.bad_sigu]}];
.tst.assert_throws["logpost_grad rejects inf sigma_obs"; {.prophet.logpost_grad[.tplu.dlin; .tplu.bad_sigi]}];

/ Mismatched lengths, bad trend_indicator, non-positive tau/sigmas, missing keys
.tst.assert_throws["logpost rejects mismatched delta length";
  {.prophet.logpost[.tplu.dlin; @[.tplu.plin_p; `delta; :; 0.1 0.2]]}];
.tst.assert_throws["logpost rejects mismatched beta length";
  {.prophet.logpost[.tplu.dlin; @[.tplu.plin_p; `beta; :; 0.1 0.2]]}];
.tst.assert_throws["logpost rejects invalid trend_indicator";
  {.prophet.logpost[@[.tplu.dlin_raw; `trend_indicator; :; 3]; .tplu.plin_p]}];
.tst.assert_throws["logpost rejects non-positive tau";
  {.prophet.logpost[@[.tplu.dlin_raw; `tau; :; 0f]; .tplu.plin_p]}];
.tst.assert_throws["logpost rejects non-positive sigmas";
  {.prophet.logpost[@[.tplu.dlin_raw; `sigmas; :; (count .tplu.dlin_raw`sigmas)#0f]; .tplu.plin_p]}];
.tst.assert_throws["logpost rejects missing par keys";
  {.prophet.logpost[.tplu.dlin; `k`m!(0f; 0f)]}];
.tst.assert_throws["logpost rejects missing data keys";
  {.prophet.logpost[`T`S!(10; 2); .tplu.plin_p]}];
.tst.assert_throws["logpost rejects null k";
  {.prophet.logpost[.tplu.dlin; @[.tplu.plin_p; `k; :; 0nf]]}];
.tst.assert_throws["logpost_grad rejects mismatched delta length";
  {.prophet.logpost_grad[.tplu.dlin; @[.tplu.plin_p; `delta; :; 0.1 0.2]]}];

/ _init_par validation
.tst.assert_throws["_init_par rejects uninitialized model";
  {.prophet._init_par[.prophet.model[()!()]; 5]}];
.tst.assert_throws["_init_par rejects K < 1";
  {.prophet._init_par[.tplu.dlin`model; 0]}];
