-1 "\nunit: prophet MAP fitting and prediction";

.tfit.m:.prophet.model[`uncertainty_samples`n_changepoints!(0;2)];
.tfit.t:([] ds:2021.01.01+til 12; y:5 7 6 9 8 10 11 10 12 14 12 15f);

.tst.assert_throws_like["prophet fit needs two non-null observations";
  {.prophet.fit[.tfit.m; ([] ds:2021.01.01+til 3; y:0n 1 0n); ()!()]}; "*less than 2*"];
.tst.assert_throws["prophet fit rejects unknown algorithm";
  {.prophet.fit[.tfit.m; .tfit.t; (enlist `algorithm)!enlist `other]}];
.tst.assert_throws["prophet fit rejects nonpositive initial sigma_obs";
  {.prophet.fit[.tfit.m; .tfit.t; (enlist `init)!enlist (enlist `sigma_obs)!enlist 0f]}];
.tst.assert_throws["prophet predict requires fitted parameters";
  {.prophet.predict[.tfit.m; .tfit.t; ()!()]}];
.tst.assert_throws["prophet make_future requires history";
  {.prophet.make_future[.tfit.m;2;()!()]}];
.tst.assert_throws["prophet fit rejects nonpositive iter";
  {.prophet.fit[.tfit.m; .tfit.t; (enlist `iter)!enlist 0]}];
.tst.assert_throws["prophet fit rejects unknown option";
  {.prophet.fit[.tfit.m; .tfit.t; (enlist `seed)!enlist 1]}];
.tst.assert_throws["prophet fit rejects unknown init key";
  {.prophet.fit[.tfit.m; .tfit.t; (enlist `init)!enlist (enlist `zeta)!enlist 1f]}];

.tst.assert["prophet manifest requires qstats";
  "qstats" in (.j.k raze read0 `:qpkg.json)[`packages;`qforecast.prophet;`requires]];

.tfit._check:{[nm;fn;arg]
  res:@[fn;arg;{x}];
  .tst._record["prophet ",nm; 1b~res; $[1b~res;"";-3!res]]
 };

.tfit._check["empty initial parameters use defaults"; {[t]
  plain:.prophet.fit[.tfit.m;t;()!()];
  empty:.prophet.fit[.tfit.m;t;(enlist `init)!enlist ()!()];
  plain[`params]~empty`params
 }; .tfit.t];

.tfit._check["null targets retained for prediction"; {[t]
  t[`y]:@[t`y;3 11;:;0n];
  fm:.prophet.fit[.tfit.m; reverse t; ()!()];
  future:.prophet.make_future[fm; 1; ()!()];
  fc:.prophet.predict[fm;future;()!()];
  (10=count fm`history) and (future[`ds]~2021.01.01+til 13) and
    (13=count fc) and not any null fc`yhat
 }; .tfit.t];

.tfit._fit:.prophet.fit[.tfit.m; .tfit.t; ()!()];

.tst.assert_throws["prophet predict rejects options";
  {.prophet.predict[.tfit._fit; .tfit.t; (enlist `seed)!enlist 1]}];
.tst.assert_throws["prophet predict rejects a vector of uncertainty samples";
  {.prophet.predict[.tfit._fit; .tfit.t; (enlist `uncertainty_samples)!enlist 0 1]}];
.tst.assert_throws["prophet make_future rejects negative periods";
  {.prophet.make_future[.tfit._fit; -1; ()!()]}];
.tst.assert_throws["prophet make_future rejects date steps shorter than a day";
  {.prophet.make_future[.tfit._fit; 2; (enlist `freq)!enlist 0D12:00:00]}];
.tst.assert_throws["prophet make_future rejects unknown freq";
  {.prophet.make_future[.tfit._fit; 2; (enlist `freq)!enlist `week]}];

.tfit._check["make_future steps, month starts, and history switch"; {[fm]
  a:.prophet.make_future[fm; 2; `freq`include_history!(2D00:00:00;0b)];
  b:.prophet.make_future[fm; 3; `freq`include_history!(`month;0b)];
  c:.prophet.make_future[fm; 0; ()!()];
  (a~([] ds:2021.01.14 2021.01.16)) and (b~([] ds:2021.02.01 2021.03.01 2021.04.01)) and c~([] ds:fm`history_dates)
 }; .tfit._fit];

.tfit._check["make_future keeps the time of day on month starts"; {[fm]
  fm[`history_dates]:2021.01.15D05:30:00 2021.01.16D05:30:00;
  (.prophet.make_future[fm; 2; `freq`include_history!(`month;0b)])~([] ds:2021.02.01D05:30:00 2021.03.01D05:30:00)
 }; .tfit._fit];

.tfit._check["predict orders rows by ds and follows the fitted trend"; {[a]
  fm:a 0; t:a 1;
  fc:.prophet.predict[fm; reverse t; ()!()];
  cc:.prophet.predict_components[fm; reverse t];
  all (
    fc[`ds]~t`ds;
    (cols fc)~`ds`trend`additive_terms`multiplicative_terms`yhat;
    (cols cc)~`additive_terms`multiplicative_terms;
    .tst._approx_ok[fc`yhat; (fc`trend)+cc`additive_terms; 1e-12])
 }; (.tfit._fit; .tfit.t)];

.tfit._check["zero changepoints folded into slope"; {[t]
  m:.prophet.model[`uncertainty_samples`n_changepoints!(0;0)];
  fm:.prophet.fit[m;t;()!()];
  (enlist 0f)~fm[`params;`delta]
 }; .tfit.t];

.tfit._check["tiny range on a huge level is not a constant series"; {[t]
  m:.prophet.model[`uncertainty_samples`n_changepoints`scaling!(0;2;`minmax)];
  fm:.prophet.fit[m;t;()!()];
  (not "constant series"~fm[`opt;`reason]) and 0<fm[`opt;`iterations]
 }; ([] ds:2021.01.01+til 12; y:1e14+0.1*0 1 0 1 0 1 0 1 0 1 0 1f)];

.tfit._check["zero changepoints fold a warm-start delta into the slope"; {[t]
  m:.prophet.model[`uncertainty_samples`n_changepoints!(0;0)];
  a:.prophet.fit[m;t;()!()];
  p:a`params;
  p[`k]:p[`k]-1f;
  p[`delta]:enlist 1f;
  w:.prophet.fit[m;t;(enlist `init)!enlist p];
  (w[`lp]>=a[`lp]-1e-6) and ((enlist 0f)~w[`params;`delta]) and .tst._approx_ok[w[`params;`k]; a[`params;`k]; 1e-6]
 }; .tfit.t];

/ Count both entry points so a shortcut cannot hide an optimiser call behind diagnostics.
.tfit.newton:.opt.newton;
.tfit.lbfgs:.opt.lbfgs;
.tfit.calls:0#`;
.opt.newton:{[f;g;h;x0;opts]
  .tfit.calls,:`Newton;
  .tfit.newton[f;g;h;x0;opts]
 };
.opt.lbfgs:{[f;g;x0;opts]
  .tfit.calls,:`LBFGS;
  .tfit.lbfgs[f;g;x0;opts]
 };

.tfit._constant:{[growth]
  .tfit.calls:0#`;
  t:([] ds:2021.01.01+til 12; y:12#5f; cap:12#15f);
  m:.prophet.model[`growth`uncertainty_samples!(growth;0)];
  fm:.prophet.fit[m;t;(enlist `iter)!enlist 3];
  if[growth~`logistic; :0<count .tfit.calls];
  d:.prophet._data[m;t];
  p:.prophet._init_par[d`model;d];
  p[`sigma_obs]:1e-9;
  (0=count .tfit.calls) and (p~fm`params) and 0=fm[`opt;`iterations]
 };
{.tfit._check["constant ",string x; .tfit._constant; x]} each `linear`flat`logistic;

.tfit._check["default Newton under 100 observations"; {[t]
  .tfit.calls:0#`;
  fm:.prophet.fit[.tfit.m;t;(enlist `iter)!enlist 2];
  (`Newton~first .tfit.calls) and 2>=fm[`opt;`iterations]
 }; .tfit.t];
.tfit._check["default LBFGS at 100 observations"; {[t]
  .tfit.calls:0#`;
  longt:([] ds:2021.01.01+til 100; y:100#t`y);
  fm:.prophet.fit[.tfit.m;longt;(enlist `iter)!enlist 2];
  (`LBFGS~first .tfit.calls) and 2>=fm[`opt;`iterations]
 }; .tfit.t];
.tfit._check["algorithm override and warm start"; {[t]
  .tfit.calls:0#`;
  fm:.prophet.fit[.tfit.m;t;`algorithm`iter!(`LBFGS;10)];
  if[not `LBFGS~first .tfit.calls; :0b];
  warm:.prophet.fit[.tfit.m;t;`algorithm`iter`init!(`LBFGS;1;fm`params)];
  (warm[`lp]>=fm[`lp]-1e-9) and 1>=warm[`opt;`iterations]
 }; .tfit.t];

.tfit._check["solver failures are not reported as convergence"; {[t]
  m:.prophet.model[`uncertainty_samples`n_changepoints!(0;2)];
  ini:(enlist `init)!enlist (enlist `sigma_obs)!enlist 1e-170;
  r:{[m;t;ini;alg] .prophet.fit[m;t;`algorithm`init!(alg;ini`init)]}[m;t;ini] each `Newton`LBFGS;
  all {(x[`opt;`reason] like "solver failed*") and 0=x[`opt;`iterations]} each r
 }; .tfit.t];

.tfit._check["a failed Newton line search stops the solve"; {[u]
  w:.opt.newton;
  `.opt.newton set {[f;g;h;x0;o] `x`fval`converged`iterations`message`gopt!(x0;f x0;0b;0;"line search failed to find descent step";g x0)};
  st:@[{.prophet._newton[{sum x*x}; {2f*x}; 1 2f; 5]}; ::; {x}];
  `.opt.newton set w;
  all ((st[`message] like "solver failed*"); (st[`message] like "*line search*"); 0=st[`iterations])
 }; ::];

.tfit._stage:{[alg;iter;t]
  m:.prophet.model[`uncertainty_samples`n_changepoints!(0;2)];
  fm:.prophet.fit[m;t;`algorithm`iter!(alg;iter)];
  d:.prophet._validate_data .prophet._data[m;t];
  ns:d`S;
  rs:" " vs fm[`opt;`reason];
  k:"I"$rs 6;
  g:max abs (.prophet._obj_grad[d;ns;.prophet._SMOOTHING k-1;.prophet._pack fm`params]) til 3+ns+d`K;
  all ((fm[`opt;`reason] like "maximum iterations reached at smoothing stage*"); k within 1,count .prophet._SMOOTHING; .tst._approx_ok[fm[`opt;`gradient_norm]; g; 1e-12])
 };
{.tfit._check["unfinished smoothing continuation reports its active stage ",string x 0; {.tfit._stage[x 0;x 1;.tfit.t]}; x]} each (`Newton,12; `LBFGS,3);

.opt.newton:.tfit.newton;
.opt.lbfgs:.tfit.lbfgs;
