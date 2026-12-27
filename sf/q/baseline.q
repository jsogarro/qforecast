/ baseline.q — statsforecast baseline models and analytic normal intervals (.sf)

.sf._nan_mean:{[v] $[any null v; 0n; avg v]};

/ ---------------------------------------------------------------------------
/ Shared helpers: residual standard error and analytic normal intervals
/ ---------------------------------------------------------------------------
.sf._sigma:{[resid;k]
  .fc.validate[type[resid] in 5 6 7 8 9h; "resid must be a numeric vector"];
  .fc.validate[$[type[k] in -6 -7h; (not null k) and k>=0; 0b];
    "k must be a non-negative integer"];
  r:`float$resid;
  dof:(count r)-`long$k;
  $[dof>0; sqrt (sum 0f^r*r)%dof; 0f]
 };

.sf._normal_intervals:{[mean;sigmah;level]
  .fc.validate[abs[type mean] in 5 6 7 8 9h; "mean must be numeric"];
  mn:$[0>type mean; enlist `float$mean; `float$mean];
  .fc.validate[abs[type sigmah] in 5 6 7 8 9h; "sigmah must be numeric"];
  sh:$[0>type sigmah; `float$sigmah;
    [.fc.validate[(count sigmah)=count mn; "sigmah length must match mean"]; `float$sigmah]];
  .fc.validate[all (null sh) or sh>=0f; "sigmah must be non-negative"];
  lvls:.fc._norm_levels level;
  if[0=count lvls; :`mean`lo`hi!(mn;();())];
  z:.fc._z_scores lvls;
  `mean`lo`hi!(mn; {[mn;sh;zv] mn-zv*sh}[mn;sh] each z; {[mn;sh;zv] mn+zv*sh}[mn;sh] each z)
 };

/ ---------------------------------------------------------------------------
/ RandomWalkWithDrift (.sf.rwd)
/ ---------------------------------------------------------------------------
.sf._rwd_fit:{[ctx;o]
  y:`float$ctx`y; n:count y;
  sl:$[n>1; ((last y)-first y)%n-1; 0n];
  ly:last y;
  fv:0n,(-1_y)+sl;
  r:y-fv;
  sig:.sf._sigma[r;1];
  `model`params`last_y`slope`n`fitted`resid`sigma!(
    `rwd; `slope`last_y`n!(sl;ly;n); ly; sl; n; fv; r; sig)
 };

.sf._rwd_predict:{[f;h;fctx;lvl]
  lvls:.fc._norm_levels lvl;
  steps:1f+til h;
  mn:(f`last_y)+(f`slope)*steps;
  if[0=count lvls; :`mean`lo`hi!(mn;();())];
  n:f`n;
  sh:$[n>1; (f`sigma)*sqrt steps*1f+steps%n-1; h#0f];
  .sf._normal_intervals[mn;sh;lvls]
 };

.sf._rwd_fitted:{[f;lvl]
  lvls:.fc._norm_levels lvl;
  fv:f`fitted;
  if[0=count lvls; :enlist[`fitted]!enlist fv];
  if[`ids in key f;
    if[any (f`n)<=1; '"nyi: fitted intervals (rwd, n <= 1)"];
    z:.fc._z_scores lvls;
    sig:f`sigma;
    :`fitted`lo`hi!(fv;
      {[fv;s;zv] {[r;d] r-d}[;zv*s] each fv}[fv;sig] each z;
      {[fv;s;zv] {[r;d] r+d}[;zv*s] each fv}[fv;sig] each z)];
  if[(f`n)<=1; '"nyi: fitted intervals (rwd, n <= 1)"];
  z:.fc._z_scores lvls;
  sig:f`sigma;
  `fitted`lo`hi!(fv; {[fv;s;zv] fv-zv*s}[fv;sig] each z; {[fv;s;zv] fv+zv*s}[fv;sig] each z)
 };

.sf._rwd_panel_fit:{[p;o]
  Y:p`Y; stv:p`start; nv:p`n; env:stv+nv-1; ni:count p`ids; nt:count p`ds;
  fy:{[Y;s;i] Y[s;i]}[Y]'[stv;til ni];
  ly:{[Y;e;i] Y[e;i]}[Y]'[env;til ni];
  dof:nv-1;
  den:1|dof;
  sl:?[dof>0; (ly-fy)%den; 0n];
  sh:(enlist ni#0n),-1_Y;
  fm:{[stv;env;sl;t;r] ?[(t>stv) and t<=env; r+sl; 0n]}[stv;env;sl]'[til nt;sh];
  rm:Y-fm;
  sse:{sum 0f^x*x} each flip rm;
  sig:?[dof>0; sqrt sse%dof; 0f];
  `ids`n`start`last_y`slope`sigma`fitted!(p`ids;nv;stv;ly;sl;sig;fm)
 };

.sf._rwd_panel_predict:{[st;h;fctx;lvl]
  lvls:.fc._norm_levels lvl;
  steps:1f+til h;
  mm:{[ly;sl;s] ly+sl*s}[st`last_y;st`slope] each steps;
  if[0=count lvls; :`mean`lo`hi!(mm;();())];
  z:.fc._z_scores lvls;
  dof:(st`n)-1;
  den:1|dof;
  sh:{[sig;dof;den;s] ?[dof>0; sig*sqrt s*1f+s%den; 0f]}[st`sigma;dof;den] each steps;
  `mean`lo`hi!(mm; {[mm;sh;zv] mm-zv*sh}[mm;sh] each z; {[mm;sh;zv] mm+zv*sh}[mm;sh] each z)
 };

.sf._rwd:{[opts]
  o:.fc._opts[opts;`alias`prediction_intervals];
  al:$[`alias in key o; o`alias; `rwd];
  pi:.fc._with_model_pi[()!(); o; `analytic];
  .fc.spec[`rwd;.sf._rwd_fit;.sf._rwd_predict;
    `alias`opts`panel_fit`panel_predict`fitted`intervals!(
      al; pi`opts; .sf._rwd_panel_fit; .sf._rwd_panel_predict; .sf._rwd_fitted; pi`intervals)]
 };

/ ---------------------------------------------------------------------------
/ HistoricAverage (.sf.historic_average)
/ ---------------------------------------------------------------------------
.sf._ha_fit:{[ctx;o]
  y:`float$ctx`y; n:count y;
  mv:.sf._nan_mean y;
  fv:n#mv;
  r:y-fv;
  sig:.sf._sigma[r;1];
  sh:sig*sqrt 1f+1f%n;
  `model`params`mean_val`n`fitted`resid`sigma`sigmah!(
    `historic_average; `mean`n!(mv;n); mv; n; fv; r; sig; sh)
 };

.sf._ha_predict:{[f;h;fctx;lvl]
  lvls:.fc._norm_levels lvl;
  mn:h#f`mean_val;
  if[0=count lvls; :`mean`lo`hi!(mn;();())];
  .sf._normal_intervals[mn; f`sigmah; lvls]
 };

.sf._ha_fitted:{[f;lvl]
  lvls:.fc._norm_levels lvl;
  fv:f`fitted;
  if[0=count lvls; :enlist[`fitted]!enlist fv];
  z:.fc._z_scores lvls;
  sh:f`sigmah;
  if[`ids in key f;
    :`fitted`lo`hi!(fv;
      {[fv;s;zv] {[r;d] r-d}[;zv*s] each fv}[fv;sh] each z;
      {[fv;s;zv] {[r;d] r+d}[;zv*s] each fv}[fv;sh] each z)];
  `fitted`lo`hi!(fv; {[fv;s;zv] fv-zv*s}[fv;sh] each z; {[fv;s;zv] fv+zv*s}[fv;sh] each z)
 };

.sf._ha_panel_fit:{[p;o]
  Y:p`Y; stv:p`start; nv:p`n; env:stv+nv-1; nt:count p`ds;
  mv:{[y;s;n] .sf._nan_mean (s;n) sublist y}'[flip Y; stv; nv];
  fm:{[stv;env;mv;t] ?[(t>=stv) and t<=env; mv; 0n]}[stv;env;mv] each til nt;
  rm:Y-fm;
  sse:{sum 0f^x*x} each flip rm;
  dof:nv-1;
  sig:?[dof>0; sqrt sse%dof; 0f];
  sh:sig*sqrt 1f+1f%nv;
  `ids`n`start`mean_val`sigma`sigmah`fitted!(p`ids;nv;stv;mv;sig;sh;fm)
 };

.sf._ha_panel_predict:{[st;h;fctx;lvl]
  lvls:.fc._norm_levels lvl;
  mm:h#enlist st`mean_val;
  if[0=count lvls; :`mean`lo`hi!(mm;();())];
  z:.fc._z_scores lvls;
  sh:st`sigmah;
  `mean`lo`hi!(mm;
    {[mm;sh;zv] {[r;d] r-d}[;zv*sh] each mm}[mm;sh] each z;
    {[mm;sh;zv] {[r;d] r+d}[;zv*sh] each mm}[mm;sh] each z)
 };

.sf._historic_average:{[opts]
  o:.fc._opts[opts;`alias`prediction_intervals];
  al:$[`alias in key o; o`alias; `historic_average];
  pi:.fc._with_model_pi[()!(); o; `analytic];
  .fc.spec[`historic_average;.sf._ha_fit;.sf._ha_predict;
    `alias`opts`panel_fit`panel_predict`fitted`intervals!(
      al; pi`opts; .sf._ha_panel_fit; .sf._ha_panel_predict; .sf._ha_fitted; pi`intervals)]
 };

/ ---------------------------------------------------------------------------
/ WindowAverage (.sf.window_average) — no fitted values, conformal-only intervals
/ ---------------------------------------------------------------------------
.sf._wa_fit:{[ctx;o]
  y:`float$ctx`y; n:count y; w:o`window_size;
  mv:$[n<w; 0n; .sf._nan_mean (neg w)#y];
  `model`params`mean_val`n!(`window_average; `window_size`mean!(w;mv); mv; n)
 };

.sf._wa_predict:{[f;h;fctx;lvl]
  lvls:.fc._norm_levels lvl;
  .fc.validate[0=count lvls; "model window_average does not support analytic intervals"];
  `mean`lo`hi!(h#f`mean_val;();())
 };

.sf._wa_panel_fit:{[p;o]
  w:o`window_size; Y:p`Y; stv:p`start; nv:p`n; env:stv+nv-1; ni:count p`ids;
  mv:{[Y;env;nv;w;i]
    n:nv i;
    $[n<w; 0n; .sf._nan_mean Y[((env i)+1-w)+til w;i]]
   }[Y;env;nv;w] each til ni;
  `ids`n`start`mean_val`window_size!(p`ids;nv;stv;mv;w)
 };

.sf._wa_panel_predict:{[st;h;fctx;lvl]
  lvls:.fc._norm_levels lvl;
  .fc.validate[0=count lvls; "model window_average does not support analytic intervals"];
  `mean`lo`hi!(h#enlist st`mean_val;();())
 };

.sf._window_average:{[opts]
  o:.fc._opts[opts;`window_size`alias`prediction_intervals];
  .fc.validate[`window_size in key o; "window_size is required"];
  w:.fc._pos_int[o`window_size;"window_size"];
  al:$[`alias in key o; o`alias; `window_average];
  pi:.fc._with_model_pi[(enlist `window_size)!enlist w; o; `none];
  .fc.spec[`window_average;.sf._wa_fit;.sf._wa_predict;
    `alias`opts`panel_fit`panel_predict`intervals!(
      al; pi`opts;
      .sf._wa_panel_fit; .sf._wa_panel_predict; pi`intervals)]
 };

/ ---------------------------------------------------------------------------
/ SeasonalWindowAverage (.sf.seasonal_window_average) — no fitted values, conformal-only
/ ---------------------------------------------------------------------------
.sf._swa_vals:{[y;m;w]
  if[w>(count y) div m; :enlist 0n];
  ms:m*w;
  .sf._nan_mean each flip m cut (neg ms)#y
 };

.sf._swa_fit:{[ctx;o]
  y:`float$ctx`y; n:count y; m:o`season_length; w:o`window_size;
  svs:.sf._swa_vals[y;m;w];
  `model`params`season_vals`season_length`window_size`n!(
    `seasonal_window_average; `season_length`window_size`season_vals!(m;w;svs); svs; m; w; n)
 };

.sf._swa_predict:{[f;h;fctx;lvl]
  lvls:.fc._norm_levels lvl;
  .fc.validate[0=count lvls; "model seasonal_window_average does not support analytic intervals"];
  `mean`lo`hi!(h#f`season_vals;();())
 };

.sf._swa_panel_fit:{[p;o]
  m:o`season_length; w:o`window_size;
  Y:p`Y; stv:p`start; nv:p`n; env:stv+nv-1; ni:count p`ids;
  if[w>(max nv) div m;
    :`ids`n`start`season_mat`season_length`window_size!(p`ids;nv;stv;enlist ni#0n;m;w)];
  ms:m*w;
  sby:{[Y;env;nv;m;w;ms;i]
    n:nv i;
    $[n<ms; m#0n; .sf._swa_vals[Y[((env i)+1-ms)+til ms;i];m;w]]
   }[Y;env;nv;m;w;ms] each til ni;
  `ids`n`start`season_mat`season_length`window_size!(p`ids;nv;stv;flip sby;m;w)
 };

.sf._swa_panel_predict:{[st;h;fctx;lvl]
  lvls:.fc._norm_levels lvl;
  .fc.validate[0=count lvls; "model seasonal_window_average does not support analytic intervals"];
  `mean`lo`hi!(h#st`season_mat;();())
 };

.sf._seasonal_window_average:{[opts]
  o:.fc._opts[opts;`season_length`window_size`alias`prediction_intervals];
  .fc.validate[`season_length in key o; "season_length is required"];
  .fc.validate[`window_size in key o; "window_size is required"];
  m:.fc._pos_int[o`season_length;"season_length"];
  w:.fc._pos_int[o`window_size;"window_size"];
  al:$[`alias in key o; o`alias; `seasonal_window_average];
  pi:.fc._with_model_pi[`season_length`window_size!(m;w); o; `none];
  .fc.spec[`seasonal_window_average;.sf._swa_fit;.sf._swa_predict;
    `alias`opts`panel_fit`panel_predict`intervals!(
      al; pi`opts;
      .sf._swa_panel_fit; .sf._swa_panel_predict; pi`intervals)]
 };

/ ---------------------------------------------------------------------------
/ ConstantModel, ZeroModel, NaNModel (.sf.constant, .sf.zero, .sf.nan)
/ ---------------------------------------------------------------------------
.sf._const_fit:{[nm;ctx;o]
  c:`float$o`constant; y:`float$ctx`y; n:count y;
  fv:n#c;
  `model`params`constant`n`fitted`resid`sigma!(
    nm; (enlist `constant)!enlist c; c; n; fv; y-fv; 0f)
 };

.sf._const_predict:{[f;h;fctx;lvl]
  lvls:.fc._norm_levels lvl;
  mn:h#f`constant;
  if[0=count lvls; :`mean`lo`hi!(mn;();())];
  nl:count lvls;
  `mean`lo`hi!(mn; nl#enlist mn; nl#enlist mn)
 };

.sf._const_forward:{[f;ctx;h;fctx;lvl]
  lvls:.fc._norm_levels lvl;
  c:f`constant; mn:h#c; fv:(count ctx`y)#c;
  if[0=count lvls; :`mean`lo`hi`fitted!(mn;();();fv)];
  nl:count lvls;
  `mean`lo`hi`fitted!(mn; nl#enlist mn; nl#enlist mn; fv)
 };

.sf._const_fitted:{[f;lvl]
  lvls:.fc._norm_levels lvl;
  fv:f`fitted;
  if[0=count lvls; :enlist[`fitted]!enlist fv];
  nl:count lvls;
  `fitted`lo`hi!(fv; nl#enlist fv; nl#enlist fv)
 };

.sf._const_panel_fit:{[p;o]
  c:`float$o`constant; stv:p`start; nv:p`n; env:stv+nv-1; nt:count p`ds;
  fm:{[stv;env;c;t] ?[(t>=stv) and t<=env; c; 0n]}[stv;env;c] each til nt;
  `ids`n`start`constant`fitted!(p`ids;nv;stv;c;fm)
 };

.sf._const_panel_predict:{[st;h;fctx;lvl]
  lvls:.fc._norm_levels lvl;
  mm:h#enlist (count st`ids)#st`constant;
  if[0=count lvls; :`mean`lo`hi!(mm;();())];
  nl:count lvls;
  `mean`lo`hi!(mm; nl#enlist mm; nl#enlist mm)
 };

.sf._const_spec:{[nm;al;c;o]
  pi:.fc._with_model_pi[(enlist `constant)!enlist `float$c; o; `analytic];
  .fc.spec[nm;.sf._const_fit nm;.sf._const_predict;
    `alias`opts`panel_fit`panel_predict`forward`fitted`intervals!(
      al; pi`opts;
      .sf._const_panel_fit; .sf._const_panel_predict;
      .sf._const_forward; .sf._const_fitted; pi`intervals)]
 };

.sf._constant:{[opts]
  o:.fc._opts[opts;`constant`alias`prediction_intervals];
  .fc.validate[`constant in key o; "constant is required"];
  c:o`constant;
  .fc.validate[(0>type c) and abs[type c] in 5 6 7 8 9h; "constant must be a numeric scalar"];
  al:$[`alias in key o; o`alias; `constant];
  .sf._const_spec[`constant; al; c; o]
 };

.sf._zero:{[opts]
  o:.fc._opts[opts;`alias`prediction_intervals];
  al:$[`alias in key o; o`alias; `zero];
  .sf._const_spec[`zero; al; 0f; o]
 };

.sf._nan:{[opts]
  o:.fc._opts[opts;`alias`prediction_intervals];
  al:$[`alias in key o; o`alias; `nan];
  .sf._const_spec[`nan; al; 0n; o]
 };
