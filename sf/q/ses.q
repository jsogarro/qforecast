/ ses.q — statsforecast simple exponential smoothing family (.sf)

.sf._PHI:0.5*1f+sqrt 5f;
.sf._OPT_BOUNDS:0.01 0.99;
.sf._DEF_BOUNDS:0.1 0.3;

.sf._check_alpha:{[a;nm]
  ok:$[(0>type a) and abs[type a] in 5 6 7 8 9h;
    [af:`float$a; (not null af) and (0w>abs af) and (0f<af) and 0f<1f-af];
    0b];
  .fc.validate[ok; nm," must be a finite scalar in (0, 1)"];
  `float$a
 };

.sf._check_bounds:{[b]
  if[(b~()) or b~(::); :.sf._DEF_BOUNDS];
  ok:$[(type[b] in 5 6 7 8 9h) and 2=count b;
    [bf:`float$b; (not any null bf) and (all 0w>abs bf) and (0f<bf 0) and (0f<bf[1]-bf 0) and 0f<1f-bf 1];
    0b];
  .fc.validate[ok; "bounds must be a 2-element numeric vector (lo; hi) with 0 < lo < hi < 1"];
  `float$b
 };

/ ---------------------------------------------------------------------------
/ Core SES recursion on native ema and golden-section alpha search
/ ---------------------------------------------------------------------------
.sf._ses_run:{[y;a]
  n:count y;
  if[0=n; :`fc`fitted!(0n; 0#0f)];
  k:first where null y;
  e:$[null k; ema[a; y];
      0=k; n#0n;
      (ema[a; k#y]),(n-k)#0n];
  `fc`fitted!(last e; 0n,-1_e)
 };

.sf._ses_sse:{[a;y]
  n:count y;
  if[n<=1; :0f];
  if[any null y; :0n];
  e:ema[a; y];
  r:(1_y)--1_e;
  sum r*r
 };

/ Exact reproduction of statsforecast._lib.ses.golden_section_ses using IEEE-754
/ comparisons (0f > fc - fd) so q's 2^-43 tolerance never halts the search early.
.sf._ses_opt_alpha:{[y;bounds]
  .fc.validate[(type[y] in 5 6 7 8 9h) and 0<count y; "y must be a non-empty numeric vector"];
  yf:`float$y;
  bnds:.sf._check_bounds bounds;
  a:bnds 0; b:bnds 1;
  / Constant series has zero SSE identically; avoid chasing 1e-30 float dust
  if[(not any null yf) and all 0f=yf-first yf; :0.5*a+b];
  phi:.sf._PHI;
  c:b-(b-a)%phi;
  d:a+(b-a)%phi;
  fc:.sf._ses_sse[c;yf];
  fd:.sf._ses_sse[d;yf];
  it:0;
  while[(it<1000) and (0f<(abs b-a)-1e-12) and (not null fc) and (not null fd) and not 0f=fc-fd;
    $[0f>fc-fd;
      [b:d; d:c; fd:fc; c:b-(b-a)%phi; fc:.sf._ses_sse[c;yf]];
      [a:c; c:d; fc:fd; d:a+(b-a)%phi; fd:.sf._ses_sse[d;yf]]];
    it+:1];
  0.5*a+b
 };

.sf._ses_fitted:{[f;lvl]
  .fc.validate[0=count lvl; "model ",(string f`model)," does not provide fitted intervals"];
  enlist[`fitted]!enlist f`fitted
 };

/ ---------------------------------------------------------------------------
/ SimpleExponentialSmoothing (.sf.ses)
/ ---------------------------------------------------------------------------
.sf._ses_fit:{[ctx;o]
  y:ctx`y; n:count y; a:o`alpha;
  res:.sf._ses_run[y; a];
  lv:res`fc; fv:res`fitted;
  r:y-fv;
  sig:.sf._sigma[r; 1];
  `model`params`level`alpha`n`fitted`resid`sigma!(
    `ses; `alpha`level`n!(a; lv; n); lv; a; n; fv; r; sig)
 };

.sf._ses_predict:{[f;h;fctx;lvl]
  .fc.validate[0=count lvl; "model ",(string f`model)," does not support analytic intervals"];
  `mean`lo`hi!(h#f`level; (); ())
 };

.sf._ses_panel_fit:{[p;o]
  a:o`alpha; Y:p`Y; stv:p`start; nv:p`n; env:stv+nv-1; ni:count p`ids; nt:count p`ds;
  em:.fc._ema_panel[a; p];
  / Propagate 0n from the first observed null inside each series' span to match _ses_run
  cols_e:{[Y;em;stv;nv;nt;i]
    st:stv i; n:nv i; ix:st+til n;
    k:first where null Y[ix;i];
    if[null k; :em[;i]];
    @[em[;i]; st+k+til n-k; :; 0n]
   }[Y;em;stv;nv;nt] each til ni;
  em2:flip cols_e;
  lv:{[em2;e;i] em2[e;i]}[em2]'[env;til ni];
  sh:(enlist ni#0n),-1_em2;
  fm:{[stv;env;t;r] ?[(t>stv) and t<=env; r; 0n]}[stv;env]'[til nt;sh];
  `model`ids`n`start`level`alpha`fitted!(`ses; p`ids; nv; stv; lv; a; fm)
 };

.sf._ses_panel_predict:{[st;h;fctx;lvl]
  .fc.validate[0=count lvl; "model ",(string st`model)," does not support analytic intervals"];
  `mean`lo`hi!(h#enlist st`level; (); ())
 };

.sf._ses:{[opts]
  o:.fc._opts[opts;`alpha`alias];
  .fc.validate[`alpha in key o; "alpha is required"];
  af:.sf._check_alpha[o`alpha; "alpha"];
  al:$[`alias in key o; o`alias; `ses];
  .fc.spec[`ses; .sf._ses_fit; .sf._ses_predict;
    `alias`opts`panel_fit`panel_predict`fitted`intervals!(
      al; (enlist `alpha)!enlist af;
      .sf._ses_panel_fit; .sf._ses_panel_predict; .sf._ses_fitted; `none)]
 };

/ ---------------------------------------------------------------------------
/ SimpleExponentialSmoothingOptimized (.sf.ses_opt)
/ ---------------------------------------------------------------------------
.sf._ses_opt_fit:{[ctx;o]
  y:ctx`y; n:count y;
  a:.sf._ses_opt_alpha[y; .sf._OPT_BOUNDS];
  res:.sf._ses_run[y; a];
  lv:res`fc; fv:res`fitted;
  r:y-fv;
  sig:.sf._sigma[r; 1];
  `model`params`level`alpha`n`fitted`resid`sigma!(
    `ses_opt; `alpha`level`n!(a; lv; n); lv; a; n; fv; r; sig)
 };

.sf._ses_opt_panel_fit:{[p;o]
  Y:p`Y; stv:p`start; nv:p`n; ni:count p`ids; nt:count p`ds;
  fits:{[Y;stv;nv;i]
    y:Y[(stv i)+til nv i;i];
    a:.sf._ses_opt_alpha[y; .sf._OPT_BOUNDS];
    r:.sf._ses_run[y; a];
    (r`fc; a; r`fitted)
   }[Y;stv;nv] each til ni;
  lv:`float${x 0} each fits;
  av:`float${x 1} each fits;
  fm:flip {[fits;stv;nv;nt;i]
    @[nt#0n; (stv i)+til nv i; :; (fits i) 2]
   }[fits;stv;nv;nt] each til ni;
  `model`ids`n`start`level`alpha`fitted!(`ses_opt; p`ids; nv; stv; lv; av; fm)
 };

.sf._ses_opt:{[opts]
  o:.fc._opts[opts;enlist `alias];
  al:$[`alias in key o; o`alias; `ses_opt];
  .fc.spec[`ses_opt; .sf._ses_opt_fit; .sf._ses_predict;
    `alias`panel_fit`panel_predict`fitted`intervals!(
      al; .sf._ses_opt_panel_fit; .sf._ses_panel_predict; .sf._ses_fitted; `none)]
 };

/ ---------------------------------------------------------------------------
/ SeasonalExponentialSmoothing & SeasonalExponentialSmoothingOptimized
/ ---------------------------------------------------------------------------
.sf._seas_es_run:{[y;m;a]
  n:count y;
  if[n<m;
    :`season_vals`alphas`fitted!(m#0n; $[null a; m#0n; m#a]; n#0n)];
  rem:n mod m;
  subs:flip m cut rem _ y;
  opt:null a;
  res:{[opt;a;s]
    ai:$[opt; .sf._ses_opt_alpha[s; .sf._OPT_BOUNDS]; a];
    r:.sf._ses_run[s; ai];
    (r`fc; ai; r`fitted)
   }[opt;a] each subs;
  svs:`float${x 0} each res;
  als:`float${x 1} each res;
  fv:`float$(rem#0n),raze flip {x 2} each res;
  `season_vals`alphas`fitted!(svs; als; fv)
 };

.sf._seas_es_fit:{[nm;ctx;o]
  y:ctx`y; n:count y; m:o`season_length;
  a:$[`alpha in key o; o`alpha; 0n];
  res:.sf._seas_es_run[y; m; a];
  svs:res`season_vals; als:res`alphas; fv:res`fitted;
  r:y-fv;
  sig:.sf._sigma[r; m];
  `model`params`season_vals`season_length`alpha`n`fitted`resid`sigma!(
    nm; `season_length`alpha`season_vals!(m; als; svs); svs; m; als; n; fv; r; sig)
 };

.sf._seas_es_predict:{[f;h;fctx;lvl]
  .fc.validate[0=count lvl; "model ",(string f`model)," does not support analytic intervals"];
  `mean`lo`hi!(h#f`season_vals; (); ())
 };

.sf._seas_es_panel_fit:{[nm;p;o]
  m:o`season_length;
  a:$[`alpha in key o; o`alpha; 0n];
  Y:p`Y; stv:p`start; nv:p`n; ni:count p`ids; nt:count p`ds;
  fits:{[Y;stv;nv;m;a;i]
    .sf._seas_es_run[Y[(stv i)+til nv i;i]; m; a]
   }[Y;stv;nv;m;a] each til ni;
  smat:flip {x`season_vals} each fits;
  fm:flip {[fits;stv;nv;nt;i]
    @[nt#0n; (stv i)+til nv i; :; (fits i)`fitted]
   }[fits;stv;nv;nt] each til ni;
  `model`ids`n`start`season_mat`season_length`alpha`fitted!(
    nm; p`ids; nv; stv; smat; m; {x`alphas} each fits; fm)
 };

.sf._seas_es_panel_predict:{[st;h;fctx;lvl]
  .fc.validate[0=count lvl; "model ",(string st`model)," does not support analytic intervals"];
  `mean`lo`hi!(h#st`season_mat; (); ())
 };

.sf._seasonal_es:{[opts]
  o:.fc._opts[opts;`season_length`alpha`alias];
  .fc.validate[`season_length in key o; "season_length is required"];
  .fc.validate[`alpha in key o; "alpha is required"];
  m:.fc._pos_int[o`season_length; "season_length"];
  af:.sf._check_alpha[o`alpha; "alpha"];
  al:$[`alias in key o; o`alias; `seasonal_es];
  .fc.spec[`seasonal_es; .sf._seas_es_fit `seasonal_es; .sf._seas_es_predict;
    `alias`opts`panel_fit`panel_predict`fitted`intervals!(
      al; `season_length`alpha!(m; af);
      .sf._seas_es_panel_fit `seasonal_es; .sf._seas_es_panel_predict; .sf._ses_fitted; `none)]
 };

.sf._seasonal_es_opt:{[opts]
  o:.fc._opts[opts;`season_length`alias];
  .fc.validate[`season_length in key o; "season_length is required"];
  m:.fc._pos_int[o`season_length; "season_length"];
  al:$[`alias in key o; o`alias; `seasonal_es_opt];
  .fc.spec[`seasonal_es_opt; .sf._seas_es_fit `seasonal_es_opt; .sf._seas_es_predict;
    `alias`opts`panel_fit`panel_predict`fitted`intervals!(
      al; (enlist `season_length)!enlist m;
      .sf._seas_es_panel_fit `seasonal_es_opt; .sf._seas_es_panel_predict; .sf._ses_fitted; `none)]
 };
