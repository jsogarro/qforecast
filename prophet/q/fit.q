/ fit.q — Prophet MAP fit, deterministic prediction, and future dates

.prophet._FIT_OPTS:`algorithm`iter`init;
.prophet._FUTURE_OPTS:`freq`include_history;
.prophet._FIT_ITER:10000;

/ Unconstrained layout: k, m, delta (S), log sigma_obs, beta (K).
.prophet._pack:{[p] (p`k),(p`m),(p`delta),(log p`sigma_obs),p`beta};

.prophet._unpack:{[ns;x]
  `k`m`delta`sigma_obs`beta!(x 0; x 1; x 2+til ns; exp x 2+ns; (3+ns)_x)
 };

/ Gradient of the log posterior with respect to the unconstrained vector.
.prophet._unc_grad:{[d;ns;x]
  g:.prophet._lp_grad[d; .prophet._unpack[ns;x]];
  (g`k),(g`m),(g`delta),((g`sigma_obs)*exp x 2+ns),g`beta
 };

/ Negative log posterior with |delta| replaced by sqrt(delta^2+eps^2), so the objective is smooth.
.prophet._obj:{[d;ns;eps2;x]
  dv:x 2+til ns;
  (neg .prophet._lp[d; .prophet._unpack[ns;x]])+((sum sqrt eps2+dv*dv)-sum abs dv)%d`tau
 };

.prophet._obj_grad:{[d;ns;eps2;x]
  dv:x 2+til ns;
  c:(2#0f),(((dv%sqrt eps2+dv*dv)-signum dv)%d`tau),(count[x]-2+ns)#0f;
  (neg .prophet._unc_grad[d;ns;x])+c
 };

/ Central difference of the analytic gradient, symmetrised.
.prophet._fd_hess:{[gf;x]
  j:.opt.approx_fprime[gf; x; `epsilon`centered!(2f*1e-6*1f|abs x; 1b)];
  0.5*j+flip j
 };

.prophet._NEWTON_GAIN:1e-8;
.prophet._SMOOTHING:1e-2 1e-6 1e-10 1e-14 1e-18;

/ A solver call that took no step and did not converge failed (non-finite start, line search, Hessian).
.prophet._failed:{[r] (not r`converged) and 0=r`iterations};

/ Damped Newton steps until a step gains no more than Stan's 1e-8 on the objective.
.prophet._newton:{[fobj;gobj;x0;iter]
  hf:.prophet._fd_hess[gobj;];
  st:`x`fval`iterations`message`converged`failed!(x0; fobj x0; 0; "maximum iterations reached"; 0b; 0b);
  if[not .dist._is_finite_scalar st`fval; st[`message]:"solver failed: non-finite objective at the start"; st[`failed]:1b; :st];
  while[st[`iterations]<iter;
    r:.opt.newton[fobj; gobj; hf; st`x; `maxiter`tol!(1; 1e-10)];
    if[.prophet._failed r; st[`message]:"solver failed: ",r`message; st[`failed]:1b; :st];
    gain:st[`fval]-r`fval;
    st[`iterations]+:1;
    if[gain>0f; st[`x]:r`x; st[`fval]:r`fval];
    if[gain<=.prophet._NEWTON_GAIN; st[`message]:"converged"; st[`converged]:1b; :st]];
  st
 };

/ Minimises the smoothed objective for each smoothing level in turn, each stage starting at the last.
.prophet._solve:{[d;ns;fb;free;alg;iter;x0]
  st:`x`iterations`message`stage!(x0 free; 0; ""; 0);
  n:count .prophet._SMOOTHING;
  i:0;
  conv:0b;
  while[(i<n) and st[`iterations]<iter;
    eps2:.prophet._SMOOTHING i;
    fo:{[d;ns;e2;fb;xf] .prophet._obj[d;ns;e2;fb xf]}[d;ns;eps2;fb];
    go:{[d;ns;e2;fr;fb;xf] (.prophet._obj_grad[d;ns;e2;fb xf]) fr}[d;ns;eps2;free;fb];
    left:iter-st`iterations;
    r:$[alg~`Newton;
      .prophet._newton[fo; go; st`x; left];
      .opt.lbfgs[fo; go; st`x; `maxiter`m`pgtol`factr!(left; 10; 1e-8; 1e3)]];
    st[`stage]:i;
    if[$[alg~`Newton; r`failed; .prophet._failed r];
      st[`message]:$[alg~`Newton; r`message; "solver failed: ",r`message];
      :st];
    st[`x]:r`x;
    st[`iterations]+:`long$r`iterations;
    conv:r`converged;
    i+:1];
  / Converging at an early smoothing stage, or running out of budget, leaves the continuation unfinished.
  st[`message]:$[conv and st[`stage]=n-1; "converged";
    "maximum iterations reached at smoothing stage ",string[1+st`stage]," of ",string n];
  st
 };

.prophet._check_init:{[init]
  .fc.validate[$[99h=type init; (0=count init) or 11h=type key init; 0b]; "init must be a dictionary with symbol keys"];
  .fc.validate[all (key init) in .prophet._PAR_REQ_KEYS; "init keys must be k, m, delta, sigma_obs, or beta"];
  init
 };

.prophet._grad_norm:{[d;ns;free;stage;x] max abs (.prophet._obj_grad[d;ns;.prophet._SMOOTHING stage;x]) free};

.prophet.fit:{[m;t;opts]
  .fc.require[`qstats; `.opt.lbfgs`.opt.newton];
  o:.fc._opts[opts;.prophet._FIT_OPTS];
  ok:key o;
  alg:$[`algorithm in ok; o`algorithm; (::)];
  .fc.validate[$[(::)~alg; 1b; $[-11h=type alg; alg in `LBFGS`Newton; 0b]]; "algorithm must be `LBFGS or `Newton"];
  iter:$[`iter in ok; o`iter; .prophet._FIT_ITER];
  .fc.validate[.prophet._is_pos_int iter; "iter must be a positive integer"];
  dd:.prophet._data[m;t];
  d:.prophet._validate_data dd;
  fm:dd`model;
  ns:d`S; nk:d`K;
  p0:.prophet._init_par[fm; d];
  init:$[`init in ok; .prophet._check_init o`init; ()!()];
  p1:.prophet._validate_par[p0,init; ns; nk];
  / The dummy changepoint sits at t=0, so its delta is slope; free would keep it frozen.
  if[0=count fm`changepoints; p1[`k]+:sum p1`delta; p1[`delta]:ns#0f];
  yh:(fm`history)`y;
  / q `=` is tolerant, so a tiny range on a huge level would compare equal.
  const:not 0f<(max yh)-min yh;
  skip:const and fm[`growth] in `linear`flat;
  if[skip;
    p1:p0;
    p1[`sigma_obs]:1e-9];
  free:til 3+ns+nk;
  if[0=count fm`changepoints; free:free except 2+til ns];
  x0:.prophet._pack p1;
  alg:$[(::)~alg; $[100>d`T; `Newton; `LBFGS]; alg];
  fb:{[x0;fr;xf] x:x0; x[fr]:xf; x}[x0;free];
  res:$[skip;
    `x`iterations`message`stage!(x0 free; 0; "constant series"; -1+count .prophet._SMOOTHING);
    .prophet._solve[d;ns;fb;free;alg;`long$iter;x0]];
  xf:fb res`x;
  if[(not skip) and (.prophet._lp[d; .prophet._unpack[ns;x0]])>.prophet._lp[d; .prophet._unpack[ns;xf]]; xf:x0];
  p:$[skip; p1; .prophet._unpack[ns; xf]];
  fm[`params]:p;
  fm[`lp]:.prophet._lp[d; p];
  fm[`opt]:`algorithm`iterations`gradient_norm`reason!(
    $[skip; `none; alg]; res`iterations; .prophet._grad_norm[d;ns;free;res`stage;xf]; res`message);
  fm
 };

/ Seasonal and regressor components for the rows of t, in ascending ds order.
.prophet._parts:{[fm;t]
  .prophet._check_model_dict fm;
  .fc.validate[0<count fm`params; "model has not been fit"];
  .fc.validate[$[98h=type t; 0<count t; 0b]; "df must be a non-empty unkeyed table"];
  df:(.prophet._setup[fm;t;0b])`df;
  fr:.prophet._features[fm;df];
  bv:`float$(fm`params)`beta;
  .fc.validate[(count bv)=count fr`cols; "params beta length must equal the number of feature columns"];
  cc:fr`component_cols;
  adds:(fr`modes)`additive;
  comps:{[xm;bv;cc;adds;ys;c]
    v:xm mmu bv*`float$cc c;
    $[c in adds; v*ys; v]
   }[fr`X;bv;cc;adds;`float$fm`y_scale] each cols cc;
  `df`trend`comps!(df; .prophet.predict_trend[fm;df]; (cols cc)!comps)
 };

.prophet.predict_components:{[fm;df]
  flip (.prophet._parts[fm;df])`comps
 };

.prophet.predict:{[fm;df;opts]
  o:.fc._opts[opts;enlist `uncertainty_samples];
  if[`uncertainty_samples in key o;
    us:o`uncertainty_samples;
    .fc.validate[$[(type us) in -1 -5 -6 -7h; 0=us; 0b]; "only uncertainty_samples=0 is supported"]];
  r:.prophet._parts[fm;df];
  d:r`df; cp:r`comps;
  out:`ds`trend!(d`ds; r`trend);
  if[`cap in cols d; out[`cap]:`float$d`cap];
  if[fm`logistic_floor; out[`floor]:`float$d`floor];
  out,:cp;
  out[`yhat]:((r`trend)*1f+cp`multiplicative_terms)+cp`additive_terms;
  flip out
 };

.prophet.make_future:{[fm;n;opts]
  .prophet._check_model_dict fm;
  .fc.validate[`history_dates in key fm; "model has not been fit"];
  .fc.validate[$[.prophet._is_int_atom n; 0<=`long$n; 0b]; "periods must be a non-negative integer"];
  o:.fc._opts[opts;.prophet._FUTURE_OPTS];
  ok:key o;
  freq:$[`freq in ok; o`freq; 1D00:00:00];
  hist:$[`include_history in ok; o`include_history; 1b];
  .fc.validate[-1h=type hist; "include_history must be a boolean"];
  hd:fm`history_dates;
  lastd:max hd;
  steps:1+til `long$n;
  new:$[freq~`month;
    [ms:(`month$lastd)+steps;
     $[14h=type hd; `date$ms; (`timestamp$`date$ms)+lastd-`timestamp$`date$lastd]];
    -16h=type freq;
    [.fc.validate[(not null freq) and freq>0D00:00:00; "freq must be a positive timespan or `month"];
     $[14h=type hd;
       [.fc.validate[0=(`long$freq) mod .prophet._DAY_NS; "freq must be whole days for date ds"];
        lastd+steps*(`long$freq) div .prophet._DAY_NS];
       lastd+freq*steps]];
    '"invalid_arg: freq must be a positive timespan or `month"];
  ([] ds:$[hist; hd,new; new])
 };
