/ model.q — Model contract, built-in baselines, and many-series forecasting driver

.fc._SPEC_REQ:`name`alias`fit`predict`opts;
.fc._SPEC_ALLOWED:`name`alias`fit`predict`opts`panel_fit`panel_predict`forward`fitted`sample`needs`intervals;
.fc._SPEC_OPT_ALLOWED:`alias`opts`panel_fit`panel_predict`forward`fitted`sample`needs`intervals;
.fc._RESERVED_ALIAS:`id`ds`y`cutoff;
.fc._INTERVAL_MODES:`analytic`conformal`none;

.fc._check_spec:{[m]
  .fc.validate[99h=type m; "model spec must be a dictionary"];
  ks:key m;
  .fc.validate[11h=type ks; "model spec keys must be symbols"];
  bad:ks where not ks in .fc._SPEC_ALLOWED;
  .fc.validate[0=count bad; "unknown model key: ",", " sv string bad];
  miss:.fc._SPEC_REQ where not .fc._SPEC_REQ in ks;
  .fc.validate[0=count miss; "missing model key: ",", " sv string miss];
  .fc.validate[$[-11h=type m`name; not null m`name; 0b]; "model name must be a symbol atom"];
  .fc.validate[$[-11h=type m`alias; not null m`alias; 0b]; "model alias must be a symbol atom"];
  .fc.validate[not (m`alias) in .fc._RESERVED_ALIAS; "model alias collides with reserved column: ",string m`alias];
  .fc.validate[.fc._is_callable m`fit; "model fit must be callable"];
  .fc.validate[.fc._is_callable m`predict; "model predict must be callable"];
  .fc.validate[99h=type m`opts; "model opts must be a dictionary"];
  has_pf:`panel_fit in ks;
  has_pp:`panel_predict in ks;
  .fc.validate[has_pf=has_pp; "panel_fit and panel_predict must be provided together"];
  if[has_pf;
    .fc.validate[.fc._is_callable m`panel_fit; "model panel_fit must be callable"];
    .fc.validate[.fc._is_callable m`panel_predict; "model panel_predict must be callable"]];
  if[`forward in ks; .fc.validate[.fc._is_callable m`forward; "model forward must be callable"]];
  if[`fitted in ks; .fc.validate[.fc._is_callable m`fitted; "model fitted must be callable"]];
  if[`sample in ks; .fc.validate[.fc._is_callable m`sample; "model sample must be callable"]];
  if[`intervals in ks;
    .fc.validate[$[-11h=type m`intervals; (m`intervals) in .fc._INTERVAL_MODES; 0b];
      "model intervals must be `analytic, `conformal, or `none"]];
  if[`needs in ks;
    m[`needs]:.fc._norm_syms[m`needs;"needs"]];
  m
 };

.fc.spec:{[name;fit;predict;opts]
  o:.fc._opts[opts;.fc._SPEC_OPT_ALLOWED];
  al:$[`alias in key o; o`alias; name];
  mo:$[`opts in key o; o`opts; ()!()];
  base:.fc._SPEC_REQ!(name;al;fit;predict;mo);
  extra:(`alias`opts) _ o;
  .fc._check_spec base,extra
 };

.fc._with_model_pi:{[mo;o;def_im]
  if[not `prediction_intervals in key o; :`opts`intervals!(mo;def_im)];
  pi:o`prediction_intervals;
  if[(::)~pi; :`opts`intervals!(mo;def_im)];
  ci:.fc._check_conformal pi;
  `opts`intervals!(mo,(enlist `prediction_intervals)!enlist ci; `conformal)
 };

.fc._eff_ci:{[m;has_ci;ci]
  if[has_ci; :ci];
  mo:m`opts;
  $[`prediction_intervals in key mo; mo`prediction_intervals; ()!()]
 };

/ ---------------------------------------------------------------------------
/ Per-series native ema on unpadded panel slices (never matrix or null-led)
/ ---------------------------------------------------------------------------
.fc._ema_panel:{[a;p]
  .fc.validate[$[(0>type a) and abs[type a] in 5 6 7 8 9h; not null a; 0b];
    "alpha must be a numeric scalar"];
  af:`float$a;
  .fc.validate[(af>=0f) and af<=1f; "alpha must be in [0, 1]"];
  .fc.validate[(99h=type p) and all `ids`ds`freq`Y`n`start`X in key p;
    "P must be a panel dictionary"];
  nt:count p`ds; ni:count p`ids;
  Y:p`Y; stv:p`start; nv:p`n;
  cols_e:{[af;Y;stv;nv;nt;i]
    st:stv i; n:nv i;
    ix:st+til n;
    y:Y[ix;i];
    fn:first where not null y;
    ev:$[null fn; n#0n; (fn#0n),ema[af;fn _ y]];
    @[nt#0n;ix;:;ev]
   }[af;Y;stv;nv;nt] each til ni;
  flip cols_e
 };

/ ---------------------------------------------------------------------------
/ Internal helpers: levels, z-scores, column naming, map/peach
/ ---------------------------------------------------------------------------
.fc._norm_levels:{[lvl]
  if[()~lvl; :0#0f];
  .fc.validate[abs[type lvl] in 5 6 7 8 9h; "level must be numeric"];
  if[0=count lvl; :0#0f];
  lv:$[0>type lvl; enlist `float$lvl; `float$lvl];
  .fc.validate[not any null lv; "level must not contain nulls"];
  .fc.validate[all (lv>0f) and (100f-lv)>0f; "level values must be in (0, 100)"];
  out:asc distinct lv;
  ls:.fc._lvl_str each out;
  .fc.validate[(count ls)=count distinct ls; "level values collide after formatting"];
  .fc.validate[not any ls~\:"100"; "level values must not format to 100"];
  out
 };

.fc._fmt_mant_e:{[sg;m;e]
  ds:string m;
  k:count ds; while[(k>1) and "0"=ds k-1; k-:1]; ds:k#ds;
  if[(e<-4) or e>=15;
    es:string abs e; if[1=count es; es:"0",es];
    :sg,(1#ds),($[1<count ds; ".",1_ds; ""]),"e",($[e<0; "-"; "+"]),es];
  if[e<0; :sg,"0.",((neg e+1)#"0"),ds];
  p:e+1;
  $[p>=count ds; sg,ds,((p-count ds)#"0"); sg,(p#ds),".",p _ ds]
 };

.fc._fmt_sig15:{[v]
  x:`float$v;
  if[(null x) or 0w=abs x; :string x];
  if[0f=x; :"0"];
  sg:$[x<0f; "-"; ""]; ax:abs x;
  xb:0x0 vs ax;
  e:`long$floor 10 xlog ax;
  sh:14-e;
  sc:$[sh>300; (ax*10f xexp 200)*10f xexp sh-200;
       sh<-300; (ax*10f xexp -200)*10f xexp sh+200;
       ax*10f xexp sh];
  m:`long$floor 0.5+sc;
  if[m>=1000000000000000; m:m div 10; e+:1];
  if[m<100000000000000; m:`long$floor 0.5+sc*10f; e-:1];
  s:.fc._fmt_mant_e[""; m; e];
  if[xb~0x0 vs "F"$s; :sg,s];
  / Try 16-digit then 17-digit shortest round-trip via exact integer search around m
  lo:(10*m)-5; hi:(10*m)+5;
  if[lo<1000000000000000; lo:1000000000000000];
  while[lo<=hi;
    mid:(lo+hi) div 2;
    e16:e; c16:mid;
    if[c16>=10000000000000000; c16:c16 div 10; e16+:1];
    s16:.fc._fmt_mant_e[""; c16; e16];
    fx:"F"$s16;
    if[xb~0x0 vs fx; :sg,s16];
    $[0f<ax-fx; lo:mid+1; hi:mid-1]];
  if[m=100000000000000;
    lo:9999999999999990; hi:9999999999999999;
    while[lo<=hi;
      mid:(lo+hi) div 2;
      s16:.fc._fmt_mant_e[""; mid; e-1];
      fx:"F"$s16;
      if[xb~0x0 vs fx; :sg,s16];
      $[0f<ax-fx; lo:mid+1; hi:mid-1]]];
  lo:(100*m)-55; hi:(100*m)+55;
  if[lo<10000000000000000; lo:10000000000000000];
  while[lo<=hi;
    mid:(lo+hi) div 2;
    e17:e; c17:mid;
    if[c17>=100000000000000000; c17:c17 div 10; e17+:1];
    s17:.fc._fmt_mant_e[""; c17; e17];
    fx:"F"$s17;
    if[xb~0x0 vs fx; :sg,s17];
    $[0f<ax-fx; lo:mid+1; hi:mid-1]];
  if[m=100000000000000;
    lo:99999999999999900; hi:99999999999999999;
    while[lo<=hi;
      mid:(lo+hi) div 2;
      s17:.fc._fmt_mant_e[""; mid; e-1];
      fx:"F"$s17;
      if[xb~0x0 vs fx; :sg,s17];
      $[0f<ax-fx; lo:mid+1; hi:mid-1]]];
  sg,s
 };

.fc._lvl_str:{[l] .fc._fmt_sig15 l};
.fc._col_lo:{[al;l] `$(string al),"_lo_",.fc._lvl_str l};
.fc._col_hi:{[al;l] `$(string al),"_hi_",.fc._lvl_str l};

.fc._z_scores:{[lvls]
  .fc.need[enlist `.dist.qnorm;"analytic intervals"];
  lv:$[0>type lvls; enlist `float$lvls; `float$lvls];
  if[0=count lv; :0#0f];
  small:lv<1e-2;
  t:(sqrt 2f*acos -1f)*lv%200f;
  t2:t*t;
  z_sm:t*1f+(t2%6f)+(7f*t2*t2)%120f;
  q:?[small; 0.25f; ?[lv>=50f; (100f-lv)%200f; 0.5f-lv%200f]];
  z:neg `float$.dist.qnorm[q;0f;1f];
  if[0>type z; z:enlist z];
  / Gate Halley refinement on .special.erfc so Abramowitz-Stegun .dist.pnorm cannot degrade Acklam qnorm.
  if[.fc.has `.special.erfc`.dist.pnorm`.dist.dnorm;
    d:`float$.dist.dnorm[z;0f;1f];
    ok:(not small) and d>0f;
    u:?[ok; ((`float$.dist.pnorm[neg z;0f;1f])-q)%?[ok;d;1f]; 0f];
    z:z+u%1f-0.5*z*u];
  ?[small; z_sm; z]
 };

.fc._use_threads:{[o]
  if[not `threads in key o; :0b];
  th:o`threads;
  if[-1h=type th; :th];
  .fc.validate[$[type[th] in -6 -7h; (not null th) and th>0; 0b];
    "threads must be boolean or positive integer"];
  th>1
 };

.fc._map:{[fn;xs;use_p] $[use_p; fn peach xs; fn each xs]};

.fc._norm_models:{[models]
  ms:$[99h=type models; enlist models;
       ((type models) in 0 98h) and 0<count models; models;
       [.fc.validate[0b;"models must be a model spec or non-empty list of model specs"]; ()]];
  ms:.fc._check_spec each ms;
  als:{x`alias} each ms;
  .fc.validate[(count als)=count distinct als; "duplicate model alias"];
  ms
 };

.fc._check_h:{[h]
  .fc.validate[$[type[h] in -6 -7h; (not null h) and h>0; 0b]; "h must be a positive integer"];
  `long$h
 };

/ ---------------------------------------------------------------------------
/ Built-in models: .fc.naive and .fc.seasonal_naive
/ ---------------------------------------------------------------------------
.fc._naive_fit:{[ctx;o]
  y:`float$ctx`y; n:count y;
  fv:prev y;
  r:y-fv;
  sig:$[n>1; sqrt (sum r*r)%n-1; 0f];
  ly:last y;
  `model`params`last`sigma`fitted`resid`n!(`naive; `last`n!(ly;n); ly; sig; fv; r; n)
 };

.fc._naive_predict:{[f;h;fctx;lvl]
  lvls:.fc._norm_levels lvl;
  mn:h#f`last;
  if[0=count lvls; :`mean`lo`hi!(mn;();())];
  z:.fc._z_scores lvls;
  sh:(f`sigma)*sqrt 1f+til h;
  `mean`lo`hi!(mn; {[mn;sh;zv] mn-zv*sh}[mn;sh] each z; {[mn;sh;zv] mn+zv*sh}[mn;sh] each z)
 };

.fc._naive_forward:{[f;ctx;h;fctx;lvl]
  fn:.fc._naive_fit[ctx;()!()];
  .fc._naive_predict[fn;h;fctx;lvl],enlist[`fitted]!enlist fn`fitted
 };

.fc._naive_fitted:{[f;lvl]
  lvls:.fc._norm_levels lvl;
  fv:f`fitted;
  if[0=count lvls; :enlist[`fitted]!enlist fv];
  if[`ids in key f;
    if[any (f`n)<=1; '"nyi: fitted intervals (naive, n <= 1)"];
    z:.fc._z_scores lvls;
    sig:f`sigma;
    :`fitted`lo`hi!(fv;
      {[fv;s;zv] {[r;d] r-d}[;zv*s] each fv}[fv;sig] each z;
      {[fv;s;zv] {[r;d] r+d}[;zv*s] each fv}[fv;sig] each z)];
  if[(f`n)<=1; '"nyi: fitted intervals (naive, n <= 1)"];
  z:.fc._z_scores lvls;
  sig:f`sigma;
  `fitted`lo`hi!(fv; {[fv;s;zv] fv-zv*s}[fv;sig] each z; {[fv;s;zv] fv+zv*s}[fv;sig] each z)
 };

.fc._naive_panel_fit:{[p;o]
  Y:p`Y; stv:p`start; nv:p`n; env:stv+nv-1; ni:count p`ids; nt:count p`ds;
  lv:{[Y;e;i] Y[e;i]}[Y]'[env;til ni];
  sh:(enlist ni#0n),-1 _ Y;
  fm:{[stv;env;t;r] ?[(t>stv) and t<=env; r; 0n]}[stv;env]'[til nt;sh];
  rm:Y-fm;
  sse:sum 0f^rm*rm;
  dof:nv-1;
  sig:?[dof>0; sqrt sse%dof; 0f];
  `ids`n`start`last`sigma`fitted!(p`ids;nv;stv;lv;sig;fm)
 };

.fc._naive_panel_predict:{[st;h;fctx;lvl]
  lvls:.fc._norm_levels lvl;
  mm:h#enlist st`last;
  if[0=count lvls; :`mean`lo`hi!(mm;();())];
  z:.fc._z_scores lvls;
  sh:(sqrt 1f+til h)*\:st`sigma;
  `mean`lo`hi!(mm; {[mm;sh;zv] mm-zv*sh}[mm;sh] each z; {[mm;sh;zv] mm+zv*sh}[mm;sh] each z)
 };

.fc.naive:{[opts]
  o:.fc._opts[opts;`alias`prediction_intervals];
  al:$[`alias in key o; o`alias; `naive];
  pi:.fc._with_model_pi[()!(); o; `analytic];
  .fc.spec[`naive;.fc._naive_fit;.fc._naive_predict;
    `alias`opts`panel_fit`panel_predict`forward`fitted`sample`intervals!(
      al;pi`opts;.fc._naive_panel_fit;.fc._naive_panel_predict;.fc._naive_forward;.fc._naive_fitted;.fc._naive_sample;pi`intervals)]
 };

.fc._snaive_fit:{[ctx;o]
  y:`float$ctx`y; n:count y; m:o`season_length;
  svals:$[n<m; ((m-n)#0n),y; (neg m)#y];
  fv:m xprev y;
  r:y-fv;
  dof:n-m;
  sig:$[dof>0; sqrt (sum r*r)%dof; 0f];
  `model`params`season_vals`season_length`sigma`fitted`resid`n!(
    `seasonal_naive; `season_length`season_vals`n!(m;svals;n); svals; m; sig; fv; r; n)
 };

.fc._snaive_predict:{[f;h;fctx;lvl]
  lvls:.fc._norm_levels lvl;
  mn:h#f`season_vals;
  if[0=count lvls; :`mean`lo`hi!(mn;();())];
  z:.fc._z_scores lvls;
  k:(til h) div f`season_length;
  sh:(f`sigma)*sqrt 1f+k;
  `mean`lo`hi!(mn; {[mn;sh;zv] mn-zv*sh}[mn;sh] each z; {[mn;sh;zv] mn+zv*sh}[mn;sh] each z)
 };

.fc._snaive_forward:{[f;ctx;h;fctx;lvl]
  fn:.fc._snaive_fit[ctx;(enlist `season_length)!enlist f`season_length];
  .fc._snaive_predict[fn;h;fctx;lvl],enlist[`fitted]!enlist fn`fitted
 };

.fc._snaive_fitted:{[f;lvl]
  lvls:.fc._norm_levels lvl;
  fv:f`fitted;
  if[0=count lvls; :enlist[`fitted]!enlist fv];
  if[`ids in key f;
    if[any (f`n)<=f`season_length; '"nyi: fitted intervals (seasonal_naive, n <= season_length)"];
    z:.fc._z_scores lvls;
    sig:f`sigma;
    :`fitted`lo`hi!(fv;
      {[fv;s;zv] {[r;d] r-d}[;zv*s] each fv}[fv;sig] each z;
      {[fv;s;zv] {[r;d] r+d}[;zv*s] each fv}[fv;sig] each z)];
  if[(f`n)<=f`season_length; '"nyi: fitted intervals (seasonal_naive, n <= season_length)"];
  z:.fc._z_scores lvls;
  sig:f`sigma;
  `fitted`lo`hi!(fv; {[fv;s;zv] fv-zv*s}[fv;sig] each z; {[fv;s;zv] fv+zv*s}[fv;sig] each z)
 };

.fc._snaive_panel_fit:{[p;o]
  m:o`season_length;
  Y:p`Y; stv:p`start; nv:p`n; env:stv+nv-1; ni:count p`ids; nt:count p`ds;
  pad:(m&nt)#enlist ni#0n;
  sh:$[m>=nt; nt#enlist ni#0n; pad,(neg m) _ Y];
  fm:{[stv;env;m;t;r] ?[(t>=stv+m) and t<=env; r; 0n]}[stv;env;m]'[til nt;sh];
  rm:Y-fm;
  sse:sum 0f^rm*rm;
  dof:nv-m;
  sig:?[dof>0; sqrt sse%dof; 0f];
  smat:{[Y;stv;env;ni;m;r]
    idx:(env+1+r)-m;
    ok:(idx>=stv) and idx<=env;
    {[Y;ok;idx;i] $[ok i; Y[idx i;i]; 0n]}[Y;ok;idx] each til ni
   }[Y;stv;env;ni;m] each til m;
  `ids`n`start`season_mat`season_length`sigma`fitted!(p`ids;nv;stv;smat;m;sig;fm)
 };

.fc._snaive_panel_predict:{[st;h;fctx;lvl]
  lvls:.fc._norm_levels lvl;
  mm:h#st`season_mat;
  if[0=count lvls; :`mean`lo`hi!(mm;();())];
  z:.fc._z_scores lvls;
  k:(til h) div st`season_length;
  sh:(sqrt 1f+k)*\:st`sigma;
  `mean`lo`hi!(mm; {[mm;sh;zv] mm-zv*sh}[mm;sh] each z; {[mm;sh;zv] mm+zv*sh}[mm;sh] each z)
 };

.fc.seasonal_naive:{[opts]
  o:.fc._opts[opts;`season_length`alias`prediction_intervals];
  .fc.validate[`season_length in key o; "season_length is required"];
  m:o`season_length;
  .fc.validate[$[type[m] in -6 -7h; (not null m) and m>0; 0b];
    "season_length must be a positive integer"];
  al:$[`alias in key o; o`alias; `seasonal_naive];
  pi:.fc._with_model_pi[(enlist `season_length)!enlist `long$m; o; `analytic];
  .fc.spec[`seasonal_naive;.fc._snaive_fit;.fc._snaive_predict;
    `alias`opts`panel_fit`panel_predict`forward`fitted`sample`intervals!(
      al; pi`opts;
      .fc._snaive_panel_fit; .fc._snaive_panel_predict;
      .fc._snaive_forward; .fc._snaive_fitted; .fc._snaive_sample; pi`intervals)]
 };

/ ---------------------------------------------------------------------------
/ Driver internals: context extraction, per-series fit, exogenous alignment
/ ---------------------------------------------------------------------------
.fc._extract_ctxs:{[p]
  uids:p`ids; gds:p`ds; Y:p`Y; stv:p`start; nv:p`n; X:p`X;
  xks:key X;
  {[uids;gds;Y;stv;nv;X;xks;i]
    ix:(stv i)+til nv i;
    xi:$[0=count xks; (0#`)!(); xks!{[X;ix;i;c] X[c][ix;i]}[X;ix;i] each xks];
    `y`ds`X`id!(Y[ix;i]; gds ix; xi; uids i)
   }[uids;gds;Y;stv;nv;X;xks] each til count uids
 };

.fc._fit_one_series:{[m;fb;has_fb;ctx]
  r:.[m`fit; (ctx; m`opts); {[e] (`fc_err; e)}];
  if[(0h=type r) and (2=count r) and `fc_err~first r;
    if[not has_fb; :(`fc_err; r 1; 0b)];
    rf:.[fb`fit; (ctx; fb`opts); {[e] (`fc_err; e)}];
    if[(0h=type rf) and (2=count rf) and `fc_err~first rf; :(`fc_err; rf 1; 1b)];
    :(`fc_ok; rf; 1b)];
  (`fc_ok; r; 0b)
 };

.fc._fit_per_series:{[m;fb;has_fb;ctxs;use_p;ch]
  res:.fc._map_chunked[.fc._fit_one_series[m;fb;has_fb]; ctxs; use_p; ch];
  errs:where {`fc_err~first x} each res;
  if[0<count errs; '(res first errs) 1];
  `fitted`fb_mask!({x 1} each res; {x 2} each res)
 };

.fc._needs_union:{[ms;fb;has_fb]
  ns:raze {$[`needs in key x; x`needs; 0#`]} each ms;
  if[has_fb and `needs in key fb; ns,:fb`needs];
  distinct ns
 };

.fc._has_intervals:{[m;st;is_p;fb_m;fb]
  im:$[`intervals in key m; m`intervals; `none];
  if[is_p; :(im~`analytic) or `cs in key st];
  all {[m;fb;fb_m;st;i]
    am:$[fb_m i; fb; m];
    aim:$[`intervals in key am; am`intervals; `none];
    (aim~`analytic) or `cs in key st i
   }[m;fb;fb_m;st] each til count st
 };

.fc._align_future_x:{[xt;ic;tc;out_ids;out_ds;req_x;ni;hl]
  xt:.fc._unenum_id[xt;ic];
  .fc._check_table[xt;ic;tc];
  .fc.validate[(type xt tc)=type out_ds; "X time_col type does not match fitted ds"];
  .fc._check_no_dups[xt ic; xt tc];
  miss:req_x where not req_x in cols xt;
  .fc.validate[0=count miss; "X missing required exogenous column(s): ",", " sv string miss];
  xcs:(cols xt) except ic,tc;
  {[xt;c] .fc.validate[(type xt c) in 1 5 6 7 8 9h; "future exogenous column must be numeric: ",string c]}[xt] each xcs;
  k:(ic,tc) xkey flip (ic;tc;`fc_row)!(xt ic;xt tc;til count xt);
  lkp:flip (ic;tc)!(out_ids;out_ds);
  ix:(k lkp)`fc_row;
  .fc.validate[not any null ix; "X missing required future (id, ds) rows"];
  xa:xt ix;
  if[0=count xcs; :`per_id`panel!((ni#enlist (0#`)!()); (0#`)!())];
  chunks:xcs!{[xa;hl;c] hl cut `float$xa c}[xa;hl] each xcs;
  per_id:{[xcs;chunks;i] xcs!{[chunks;i;c] chunks[c] i}[chunks;i] each xcs}[xcs;chunks] each til ni;
  pan:xcs!{flip x} each value chunks;
  `per_id`panel!(per_id;pan)
 };

.fc._panel_reorder_ix:{[st;uids]
  ni:count uids;
  if[not (99h=type st) and `ids in key st; :til ni];
  sids:st`ids;
  if[sids~uids; :til ni];
  .fc.validate[(11h=type sids) and (ni=count sids); "panel_fit st`ids length mismatch"];
  ix:sids?uids;
  .fc.validate[(all ix<ni) and ni=count distinct ix; "panel_fit st`ids must be a permutation of panel ids"];
  ix
 };

.fc._check_ps_pred:{[r;hl;nl;al]
  .fc.validate[$[99h=type r; `mean in key r; 0b];
    "model ",(string al)," predict must return dictionary with mean"];
  mn:r`mean;
  .fc.validate[((type mn) in 5 6 7 8 9h) and hl=count mn;
    "model ",(string al)," predict mean must be numeric vector of length ",string hl];
  if[0<nl;
    .fc.validate[(all `lo`hi in key r) and (nl=count r`lo) and nl=count r`hi;
      "model ",(string al)," predict lo/hi length mismatch with level"];
    .fc.validate[(all {((type x) in 5 6 7 8 9h) and y=count x}[;hl] each r`lo) and
      all {((type x) in 5 6 7 8 9h) and y=count x}[;hl] each r`hi;
      "model ",(string al)," predict lo/hi entries must have length ",string hl]];
  r
 };

/ ---------------------------------------------------------------------------
/ Public driver: .fc.fit, .fc.predict, .fc.fitted_values, .fc.forecast
/ ---------------------------------------------------------------------------
.fc.fit:{[models;t;opts]
  o:.fc._opts[opts;`id_col`time_col`target_col`freq`id_range`ids`fallback`threads`chunk`intervals];
  ms:.fc._norm_models models;
  has_fb:`fallback in key o;
  fb:$[has_fb; .fc._check_spec o`fallback; ()!()];
  use_p:.fc._use_threads o;
  ch:.fc._parse_chunk o;
  ic:$[`id_col in key o; o`id_col; `id];
  tc:$[`time_col in key o; o`time_col; `ds];
  yc:$[`target_col in key o; o`target_col; `y];
  .fc.validate[not any ({x`alias} each ms) in (ic;tc;yc); "model alias collides with id, time, or target column"];
  has_ci:`intervals in key o;
  ci:$[has_ci; .fc._check_conformal o`intervals; ()!()];
  popts:(`fallback`threads`chunk`intervals) _ o;
  p:.fc.panel[t;popts];
  req_x:.fc._needs_union[ms;fb;has_fb];
  miss_x:req_x where not req_x in key p`X;
  .fc.validate[0=count miss_x; "missing required exogenous column(s): ",", " sv string miss_x];
  eff_cis:{[has_ci;ci;m] .fc._eff_ci[m;has_ci;ci]}[has_ci;ci] each ms;
  has_cis:{0<count x} each eff_cis;
  any_ci:any has_cis;
  fb_ci:$[has_fb; .fc._eff_ci[fb;has_ci;ci]; ()!()];
  if[any_ci;
    {[pn;pids;mc] .fc._validate_conformal_sizes[pn; pids; mc; 0]}[p`n; p`ids] each distinct eff_cis where has_cis];
  ni:count p`ids;
  stv:p`start; nv:p`n; env:stv+nv-1;
  last_ds:p[`ds] env;
  idxs:{x+til y}'[stv;nv];
  y_long:raze {[Y;i;ix] Y[ix;i]}[p`Y]'[til ni;idxs];
  ctxs:();
  need_ctxs:any_ci or any {not (`panel_fit in key x) and `panel_predict in key x} each ms;
  if[need_ctxs; ctxs:.fc._extract_ctxs p];

  fitted_list:enlist (::);
  is_panel:0#0b;
  fb_masks:enlist (::);
  j:0;
  while[j<count ms;
    m:ms j;
    m_ci:eff_cis j;
    m_has_ci:has_cis j;
    can_p:(`panel_fit in key m) and `panel_predict in key m;
    done:0b;
    if[can_p;
      pr:.[m`panel_fit; (p; m`opts); {[e] (`fc_err; e)}];
      if[not (0h=type pr) and (2=count pr) and `fc_err~first pr;
        if[m_has_ci;
          cs_res:$[.fc._is_pooled_model m;
            .fc._conformity_scores_panel[m; p; m_ci; use_p; ch];
            [cr:.fc._map_chunked[
               {[m;fb;has_fb;ci;ctx]
                 .[.fc._conformity_scores_core; (m;fb;has_fb;ctx;ci;0b); {[e] (`fc_err; e)}]
                }[m;fb;has_fb;m_ci];
               ctxs; use_p; ch];
             errs:where {(0h=type x) and (2=count x) and `fc_err~first x} each cr;
             if[0<count errs; '(cr first errs) 1];
             cr]];
          pr[`cs]:cs_res];
        fitted_list,:enlist pr;
        is_panel,:1b;
        fb_masks,:enlist ni#0b;
        done:1b];
      if[(not done) and not has_fb; 'pr 1]];
    if[not done;
      if[0=count ctxs; ctxs:.fc._extract_ctxs p];
      ps:.fc._fit_per_series[m;fb;has_fb;ctxs;use_p;ch];
      fst:ps`fitted; fbm:ps`fb_mask;
      if[(any fbm) and 0<count fb_ci;
        .fc._validate_conformal_sizes[(p`n) where fbm; (p`ids) where fbm; fb_ci; 0]];
      use_ci_i:{[m_ci;fb_ci;is_fb] $[is_fb; fb_ci; m_ci]}[m_ci;fb_ci] each fbm;
      if[any {0<count x} each use_ci_i;
        cs_cfg:(m;fb;has_fb;fbm;ctxs;use_ci_i);
        cs_res:.fc._map_chunked[
          {[c;i]
            ci_i:(c 5) i;
            if[0=count ci_i; :(::)];
            am:$[(c 3) i; c 1; c 0];
            .[.fc._conformity_scores_core; (am; c 1; c 2; (c 4) i; ci_i; 0b); {[e] (`fc_err; e)}]
           }[cs_cfg];
          til ni; use_p; ch];
        errs:where {(0h=type x) and (2=count x) and `fc_err~first x} each cs_res;
        if[0<count errs; '(cs_res first errs) 1];
        fst:{[f;cs] $[(::)~cs; f; f,(enlist `cs)!enlist cs]}'[fst; cs_res]];
      fitted_list,:enlist fst;
      is_panel,:0b;
      fb_masks,:enlist fbm];
    j+:1];

  `models`ids`last_ds`freq`fitted`is_panel`fb_mask`fallback`intervals`id_col`time_col`target_col`ds_grid`n`start`y_long!(
    ms; p`ids; last_ds; p`freq; 1_fitted_list; is_panel; 1_fb_masks; fb; ci; ic; tc; yc; p`ds; nv; stv; y_long)
 };

.fc.predict:{[fs;h;opts]
  .fc.validate[$[99h=type fs; all `models`ids`last_ds`freq`fitted in key fs; 0b];
    "fs must be a fitted set from .fc.fit"];
  hl:.fc._check_h h;
  o:.fc._opts[opts;`level`X`threads`chunk];
  lvls:.fc._norm_levels $[`level in key o; o`level; 0#0f];
  use_p:.fc._use_threads o;
  ch:.fc._parse_chunk o;
  ms:fs`models; uids:fs`ids; ni:count uids;
  ic:fs`id_col; tc:fs`time_col;
  has_fb:0<count fs`fallback;
  fb:fs`fallback;
  has_ci:$[`intervals in key fs; 0<count fs`intervals; 0b];
  ci:$[has_ci; fs`intervals; ()!()];
  eff_cis:{[has_ci;ci;m] .fc._eff_ci[m;has_ci;ci]}[has_ci;ci] each ms;
  has_cis:{0<count x} each eff_cis;
  fb_ci:$[has_fb; .fc._eff_ci[fb;has_ci;ci]; ()!()];

  ks:1+til hl;
  fds_per_id:{[freq;ks;ld] .fc.step[ld;freq;ks]}[fs`freq;ks] each fs`last_ds;
  out_ids:raze hl#/:uids;
  out_ds:raze fds_per_id;

  req_x:.fc._needs_union[ms;fb;has_fb and any raze fs`fb_mask];
  if[(0<count req_x) and not `X in key o;
    .fc.validate[0b;"X table required for exogenous column(s): ",", " sv string req_x]];
  fx:$[`X in key o;
    .fc._align_future_x[o`X;ic;tc;out_ids;out_ds;req_x;ni;hl];
    `per_id`panel!((ni#enlist (0#`)!()); (0#`)!())];

  col_names:(ic;tc);
  col_vals:(out_ids;out_ds);
  j:0;
  while[j<count ms;
    m:ms j; al:m`alias;
    m_ci:eff_cis j;
    m_has_ci:has_cis j;
    st:fs[`fitted] j;
    is_p:fs[`is_panel] j;
    fb_m:fs[`fb_mask] j;
    if[0<count lvls;
      if[(is_p or any not fb_m) and m_has_ci;
        .fc.validate[hl=m_ci`h;
          "prediction horizon h (",string[hl],") must match conformal intervals h (",string[m_ci`h],")"]];
      if[(not is_p) and (any fb_m) and 0<count fb_ci;
        .fc.validate[hl=fb_ci`h;
          "prediction horizon h (",string[hl],") must match conformal intervals h (",string[fb_ci`h],")"]];
      .fc.validate[.fc._has_intervals[m;st;is_p;fb_m;fb];
        "model ",(string al)," does not support prediction intervals"]];
    $[is_p;
      [ix:.fc._panel_reorder_ix[st; uids];
       need_reord:not ix~til ni;
       pfctx:`ds`X!(flip fds_per_id; fx`panel);
       plvls:$[m_has_ci; 0#0f; lvls];
       pres:m[`panel_predict][st;hl;pfctx;plvls];
       mm:pres`mean;
       .fc.validate[(hl=count mm) and all ni=count each mm; "panel_predict mean must be h x N"];
       if[need_reord; mm:{x y}[;ix] each mm];
       col_names,:al;
       col_vals,:enlist `float$raze flip mm;
       if[0<count lvls;
         $[m_has_ci;
           [m_by_i:flip mm;
            cs_list:st`cs;
            cres:{[meth;lvls;mn;cs] .fc._conformal_apply[mn;cs;lvls;meth]}[m_ci`method;lvls]'[m_by_i;cs_list];
            rev_i:reverse til count lvls;
            col_names,:.fc._col_lo[al] each lvls rev_i;
            col_vals,:{[cr;li] `float$raze {(x`lo) y}[;li] each cr}[cres] each rev_i;
            col_names,:.fc._col_hi[al] each lvls;
            col_vals,:{[cr;li] `float$raze {(x`hi) y}[;li] each cr}[cres] each til count lvls];
           [lom:pres`lo; him:pres`hi;
            .fc.validate[(count[lvls]=count lom) and count[lvls]=count him;
              "panel_predict lo/hi length mismatch with level"];
            if[need_reord;
              lom:{[ix;mat] {x y}[;ix] each mat}[ix] each lom;
              him:{[ix;mat] {x y}[;ix] each mat}[ix] each him];
            col_names,:.fc._col_lo[al] each lvls;
            col_vals,:{`float$raze flip x} each lom;
            col_names,:.fc._col_hi[al] each lvls;
            col_vals,:{`float$raze flip x} each him]]]];
      [fidxs:til ni;
       pcfg:(m;fb;fb_m;st;fds_per_id;fx`per_id;hl;m_ci;fb_ci;lvls);
       pres_list:.fc._map_chunked[
         {[c;i]
           is_fb:(c 2) i;
           am:$[is_fb; c 1; c 0];
           fi:(c 3) i;
           fctx:`ds`X!((c 4) i; (c 5) i);
           ci_i:$[is_fb; c 8; c 7];
           use_ci:0<count ci_i;
           plvls_i:$[use_ci; 0#0f; c 9];
           r:am[`predict][fi; c 6; fctx; plvls_i];
           .fc._check_ps_pred[r; c 6; count plvls_i; (c 0)`alias];
           if[use_ci and 0<count c 9;
             civ:.fc._conformal_apply[r`mean; fi`cs; c 9; ci_i`method];
             :r,civ];
           r
          }[pcfg];
         fidxs; use_p; ch];
       col_names,:al;
       col_vals,:enlist `float$raze {x`mean} each pres_list;
       if[0<count lvls;
         use_ci_any:(m_has_ci and any not fb_m) or (0<count fb_ci) and any fb_m;
         lo_ord:$[use_ci_any; reverse til count lvls; til count lvls];
         col_names,:.fc._col_lo[al] each lvls lo_ord;
         col_vals,:{[pl;li] `float$raze {(x`lo) y}[;li] each pl}[pres_list] each lo_ord;
         col_names,:.fc._col_hi[al] each lvls;
         col_vals,:{[pl;li] `float$raze {(x`hi) y}[;li] each pl}[pres_list] each til count lvls]]];
    j+:1];
  .fc.validate[(count col_names)=count distinct col_names; "output column name collision"];
  flip col_names!col_vals
 };

.fc._unpanel_vec:{[mat;idxs;ni]
  `float$raze {[mat;i;ix] mat[ix;i]}[mat]'[til ni;idxs]
 };

.fc._eval_fitted_one:{[am;f;lvls;al]
  if[`fitted in key am; :am[`fitted][f;lvls]];
  if[`fitted in key f;
    .fc.validate[0=count lvls; "model ",(string al)," does not provide fitted intervals"];
    :enlist[`fitted]!enlist f`fitted];
  '"nyi: fitted (",string[al],")";
 };

.fc._build_fitted_tbl:{[fs;lvls;fcols_by_model]
  uids:fs`ids; gds:fs`ds_grid; stv:fs`start; nv:fs`n;
  idxs:{x+til y}'[stv;nv];
  out_ids:raze {[u;ix] (count ix)#u}'[uids;idxs];
  out_ds:raze gds each idxs;
  col_names:(fs`id_col; fs`time_col; fs`target_col);
  col_vals:(out_ids; out_ds; fs`y_long);
  j:0;
  while[j<count fs`models;
    al:(fs[`models] j)`alias;
    fc:fcols_by_model j;
    col_names,:al;
    col_vals,:enlist fc`fitted;
    has_fi:$[(0<count lvls) and `lo in key fc; 0<count fc`lo; 0b];
    if[has_fi;
      / Match statsforecast _add_fitted_pi column order: lo descending, hi ascending
      rev_i:reverse til count lvls;
      col_names,:.fc._col_lo[al] each lvls rev_i;
      col_vals,:(fc`lo) rev_i;
      col_names,:.fc._col_hi[al] each lvls;
      col_vals,:fc`hi];
    j+:1];
  .fc.validate[(count col_names)=count distinct col_names; "fitted output column name collision"];
  flip col_names!col_vals
 };

.fc.fitted_values:{[x]
  .fc.validate[99h=type x; "expected fitted set or forecast result dictionary"];
  if[(`forecast in key x) and (`fitted in key x) and 98h=type x`fitted; :x`fitted];
  .fc.validate[all `models`ids`fitted`ds_grid`n`start`y_long in key x;
    "expected fitted set from .fc.fit"];
  fs:x; ms:fs`models; uids:fs`ids; ni:count uids;
  idxs:{x+til y}'[fs`start; fs`n];
  fb:fs`fallback;
  fcols:{[fs;ms;fb;uids;ni;idxs;j]
    m:ms j; al:m`alias;
    st:fs[`fitted] j;
    $[fs[`is_panel] j;
      [ix:.fc._panel_reorder_ix[st; uids];
       r:.fc._eval_fitted_one[m;st;0#0f;al];
       fmat:$[ix~til ni; r`fitted; {x y}[;ix] each r`fitted];
       enlist[`fitted]!enlist .fc._unpanel_vec[fmat;idxs;ni]];
      [fb_m:fs[`fb_mask] j;
       vals:{[m;fb;fb_m;st;al;i]
         am:$[fb_m i; fb; m];
         (.fc._eval_fitted_one[am;st i;0#0f;al])`fitted
        }[m;fb;fb_m;st;al] each til ni;
       enlist[`fitted]!enlist `float$raze vals]]
   }[fs;ms;fb;uids;ni;idxs] each til count ms;
  .fc._build_fitted_tbl[fs;0#0f;fcols]
 };

.fc._fitted_per_series_fb:{[cfg;use_p;ch]
  ctxs:cfg`ctxs; lvls:cfg`lvls;
  ni:count ctxs;
  res:.fc._map_chunked[
    {[cfg;i]
      fb_m:cfg`fb_m; fi:(cfg`st) i;
      am:$[fb_m i; cfg`fb; cfg`m];
      r:.[.fc._eval_fitted_one; (am; fi; cfg`lvls; cfg`al); {[e] (`fc_err; e)}];
      if[(0h=type r) and (2=count r) and `fc_err~first r;
        if[(not cfg`has_fb) or fb_m i; :(`fc_err; r 1; fi; fb_m i)];
        fb:cfg`fb;
        fnew:fb[`fit][(cfg`ctxs) i; fb`opts];
        rnew:.fc._eval_fitted_one[fb; fnew; cfg`lvls; cfg`al];
        :(`fc_ok; rnew; fnew; 1b)];
      (`fc_ok; r; fi; fb_m i)
     }[cfg];
    til ni; use_p; ch];
  errs:where {`fc_err~first x} each res;
  if[0<count errs; '(res first errs) 1];
  rlist:{x 1} each res;
  new_st:{x 2} each res;
  new_fb:{x 3} each res;
  fv:`float$raze {x`fitted} each rlist;
  lo:$[0=count lvls; (); {[rl;li] `float$raze {(x`lo) y}[;li] each rl}[rlist] each til count lvls];
  hi:$[0=count lvls; (); {[rl;li] `float$raze {(x`hi) y}[;li] each rl}[rlist] each til count lvls];
  `col`st`fb_mask!(`fitted`lo`hi!(fv;lo;hi); new_st; new_fb)
 };

.fc.forecast:{[models;t;h;opts]
  hl:.fc._check_h h;
  o:.fc._opts[opts;`id_col`time_col`target_col`freq`id_range`ids`fallback`threads`chunk`intervals`level`X`fitted];
  ms_in:.fc._norm_models models;
  has_fb_in:`fallback in key o;
  fb_in:$[has_fb_in; .fc._check_spec o`fallback; ()!()];
  want_f:$[`fitted in key o;
    [.fc.validate[-1h=type o`fitted; "fitted must be boolean"]; o`fitted];
    0b];
  lvls:.fc._norm_levels $[`level in key o; o`level; 0#0f];
  has_ci:`intervals in key o;
  ci:$[has_ci; .fc._check_conformal o`intervals; ()!()];
  if[has_ci;
    .fc.validate[0<count lvls; "level must be specified when using intervals"];
    .fc.validate[hl=ci`h;
      "prediction horizon h (",string[hl],") must match conformal intervals h (",string[ci`h],")"]];
  if[0<count lvls;
    eff_in:{[has_ci;ci;m] .fc._eff_ci[m;has_ci;ci]}[has_ci;ci] each ms_in;
    {[hl;mc]
      .fc.validate[hl=mc`h;
        "prediction horizon h (",string[hl],") must match conformal intervals h (",string[mc`h],")"];
     }[hl] each eff_in where {0<count x} each eff_in];
  fit_ms:ms_in;
  fit_o:(`level`X`fitted) _ o;
  if[(0=count lvls) and not has_ci;
    strip_pi:{[m]
      if[`prediction_intervals in key m`opts;
        m[`opts]:(enlist `prediction_intervals) _ m`opts];
      m};
    fit_ms:strip_pi each ms_in;
    if[has_fb_in; fit_o[`fallback]:strip_pi fb_in]];
  if[not want_f;
    fit_ms:{[m]
      if[`fc_forecast_fit in key m`opts; m[`fit]:m[`opts;`fc_forecast_fit]];
      m} each fit_ms];
  pred_o:(`id_col`time_col`target_col`freq`id_range`ids`fallback`intervals`fitted) _ o;
  fs:.fc.fit[fit_ms;t;fit_o];
  if[not want_f; :.fc.predict[fs;h;pred_o]];

  ms:fs`models; ni:count fs`ids;
  has_fb:0<count fs`fallback; fb:fs`fallback;
  fb_ci:$[has_fb; .fc._eff_ci[fb;has_ci;ci]; ()!()];
  use_p:.fc._use_threads o;
  ch:.fc._parse_chunk o;
  idxs:{x+til y}'[fs`start; fs`n];
  ctxs:();
  popts:(`fallback`threads`chunk`intervals`level`X`fitted) _ o;

  fcols:enlist (::);
  out_fitted:enlist (::);
  out_is_panel:0#0b;
  out_fb_mask:enlist (::);
  j:0;
  while[j<count ms;
    m:ms j; al:m`alias;
    m_ci:.fc._eff_ci[m;has_ci;ci];
    m_has_ci:0<count m_ci;
    flvls:$[m_has_ci; 0#0f; lvls];
    st:(fs`fitted) j;
    is_p:(fs`is_panel) j;
    fb_m:(fs`fb_mask) j;
    done:0b;
    if[is_p;
      r:.[.fc._eval_fitted_one; (m; st; flvls; al); {[e] (`fc_err; e)}];
      if[not (0h=type r) and (2=count r) and `fc_err~first r;
        ix:.fc._panel_reorder_ix[st; fs`ids];
        need_reord:not ix~til ni;
        fmat:$[need_reord; {x y}[;ix] each r`fitted; r`fitted];
        fv:.fc._unpanel_vec[fmat;idxs;ni];
        lo:$[0=count flvls; ();
          {[re;idxs;ix;ni;mat] .fc._unpanel_vec[$[re; {x y}[;ix] each mat; mat]; idxs; ni]}[need_reord;idxs;ix;ni] each r`lo];
        hi:$[0=count flvls; ();
          {[re;idxs;ix;ni;mat] .fc._unpanel_vec[$[re; {x y}[;ix] each mat; mat]; idxs; ni]}[need_reord;idxs;ix;ni] each r`hi];
        fcols,:enlist `fitted`lo`hi!(fv;lo;hi);
        out_fitted,:enlist st;
        out_is_panel,:1b;
        out_fb_mask,:enlist fb_m;
        done:1b];
      if[(not done) and not has_fb; 'r 1];
      if[not done;
        if[0=count ctxs; ctxs:.fc._extract_ctxs .fc.panel[t;popts]];
        ps:.fc._fit_per_series[m;fb;has_fb;ctxs;use_p;ch];
        st:ps`fitted; fb_m:ps`fb_mask; is_p:0b;
        if[(any fb_m) and 0<count fb_ci;
          .fc._validate_conformal_sizes[(fs`n) where fb_m; (fs`ids) where fb_m; fb_ci; 0]];
        if[m_has_ci or (any fb_m) and 0<count fb_ci;
          cs_cfg:(m;fb;has_fb;fb_m;ctxs;m_ci;fb_ci;st);
          st:{[c;i]
            is_fb:(c 3) i;
            ci_i:$[is_fb; c 6; c 5];
            if[0=count ci_i; :(c 7) i];
            am:$[is_fb; c 1; c 0];
            ((c 7) i),(enlist `cs)!enlist .fc._conformity_scores_core[am;c 1;c 2;(c 4) i;ci_i;0b]
           }[cs_cfg] each til ni]]];
    if[not done;
      if[0=count ctxs; ctxs:.fc._extract_ctxs .fc.panel[t;popts]];
      fcfg:`m`fb`has_fb`st`fb_m`ctxs`lvls`al!(m;fb;has_fb;st;fb_m;ctxs;flvls;al);
      ev:.fc._fitted_per_series_fb[fcfg;use_p;ch];
      ev_st:ev`st; ev_fb:ev`fb_mask;
      newly_fb:ev_fb and not fb_m;
      if[(any newly_fb) and 0<count fb_ci;
        .fc._validate_conformal_sizes[(fs`n) where newly_fb; (fs`ids) where newly_fb; fb_ci; 0];
        ev_st:{[fb;has_fb;newly_fb;ctxs;ci;st;i]
          if[newly_fb i;
            :(st i),(enlist `cs)!enlist .fc._conformity_scores_core[fb;fb;has_fb;ctxs i;ci;0b]];
          st i
         }[fb;has_fb;newly_fb;ctxs;fb_ci;ev_st] each til ni];
      fcols,:enlist ev`col;
      out_fitted,:enlist ev_st;
      out_is_panel,:0b;
      out_fb_mask,:enlist ev_fb];
    j+:1];

  fs[`fitted]:1_out_fitted;
  fs[`is_panel]:out_is_panel;
  fs[`fb_mask]:1_out_fb_mask;
  fc_tbl:.fc.predict[fs;h;pred_o];
  fv_tbl:.fc._build_fitted_tbl[fs;lvls;1_fcols];
  `forecast`fitted!(fc_tbl;fv_tbl)
 };
