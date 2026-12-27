/ cv.q — Temporal cross-validation splitters and backtesting driver

.fc._CV_SPLIT_OPTS:`h`n_windows`step_size`test_size`input_size`initial;
.fc._CV_OPTS:`id_col`time_col`target_col`freq`id_range`ids`h`n_windows`step_size`test_size`input_size`initial`refit`level`fitted`fallback`threads`chunk`intervals;

.fc._pos_int:{[v;nm]
  .fc.validate[$[type[v] in -6 -7h; (not null v) and v>0; 0b];
    nm," must be a positive integer"];
  `long$v
 };

.fc._opt_pos_int:{[o;k;nm]
  if[not k in key o; :0N];
  v:o k;
  if[(::)~v; :0N];
  if[$[type[v] in -6 -7h; null v; 0b]; :0N];
  .fc._pos_int[v;nm]
 };

.fc._parse_split_opts:{[o]
  .fc.validate[`h in key o; "h is required"];
  h:.fc._pos_int[o`h;"h"];
  st:$[`step_size in key o; .fc._pos_int[o`step_size;"step_size"]; 1];
  in_sz:.fc._opt_pos_int[o;`input_size;"input_size"];
  init_sz:.fc._opt_pos_int[o;`initial;"initial"];
  nw:.fc._opt_pos_int[o;`n_windows;"n_windows"];
  ts:.fc._opt_pos_int[o;`test_size;"test_size"];
  if[not null init_sz;
    .fc.validate[(null nw) and null ts; "initial cannot be combined with n_windows or test_size"];
    :`mode`h`step_size`input_size`initial`n_windows`test_size!(`initial;h;st;in_sz;init_sz;0N;0N)];
  if[not null ts;
    .fc.validate[ts>=h; "test_size must be >= h"];
    .fc.validate[0=(ts-h) mod st; "(test_size - h) must be divisible by step_size"];
    nw:1+(ts-h) div st;
    :`mode`h`step_size`input_size`initial`n_windows`test_size!(`end;h;st;in_sz;0N;nw;ts)];
  nw:$[null nw; 1; nw];
  ts:h+st*nw-1;
  `mode`h`step_size`input_size`initial`n_windows`test_size!(`end;h;st;in_sz;0N;nw;ts)
 };

.fc.cv_splits:{[p;opts]
  .fc.validate[$[99h=type p; all `ids`ds`freq`Y`n`start`X in key p; 0b];
    "P must be a panel dictionary"];
  o:.fc._opts[opts;.fc._CV_SPLIT_OPTS];
  cfg:.fc._parse_split_opts o;
  uids:p`ids; gds:p`ds; stv:p`start; nv:p`n; ni:count uids;
  h:cfg`h; st:cfg`step_size; in_sz:cfg`input_size;
  if[`end~cfg`mode;
    ts:cfg`test_size; nw:cfg`n_windows;
    short:where nv<=ts;
    .fc.validate[0=count short;
      "series too short for test_size (",string[ts],"): ",", " sv string uids short];
    ws:til nw;
    rows:{[p;cfg;ws;i]
      nv:(p`n) i; stv:(p`start) i;
      te:(nv-cfg`test_size)+ws*cfg`step_size;
      in_sz:cfg`input_size; nw:cfg`n_windows;
      tr_s:$[null in_sz; nw#0; 0|te-in_sz];
      co_i:te-1;
      (nw#(p`ids) i; ws; tr_s; te; te; te+cfg`h; co_i; (p`ds) stv+co_i)
     }[p;cfg;ws] each til ni;
    :flip `id`window`train_start`train_end`test_start`test_end`cutoff_idx`cutoff!(
      raze rows[;0]; raze rows[;1]; raze rows[;2]; raze rows[;3];
      raze rows[;4]; raze rows[;5]; raze rows[;6]; raze rows[;7])];
  init_sz:cfg`initial;
  min_n:init_sz+h;
  short:where nv<min_n;
  .fc.validate[0=count short;
    "series too short for initial + h (",string[min_n],"): ",", " sv string uids short];
  rows:{[p;cfg;min_n;i]
    nv:(p`n) i; stv:(p`start) i;
    cnt:1+(nv-min_n) div cfg`step_size;
    ws:til cnt;
    te:(cfg`initial)+ws*cfg`step_size;
    in_sz:cfg`input_size;
    tr_s:$[null in_sz; cnt#0; 0|te-in_sz];
    co_i:te-1;
    (cnt#(p`ids) i; ws; tr_s; te; te; te+cfg`h; co_i; (p`ds) stv+co_i)
   }[p;cfg;min_n] each til ni;
  flip `id`window`train_start`train_end`test_start`test_end`cutoff_idx`cutoff!(
    raze rows[;0]; raze rows[;1]; raze rows[;2]; raze rows[;3];
    raze rows[;4]; raze rows[;5]; raze rows[;6]; raze rows[;7])
 };

/ ---------------------------------------------------------------------------
/ Cross-validation internals
/ ---------------------------------------------------------------------------
.fc._parse_refit:{[o]
  if[not `refit in key o; :`is_true`freq!(1b;1)];
  rf:o`refit;
  if[-1h=type rf; :`is_true`freq!(rf;0)];
  .fc.validate[$[type[rf] in -6 -7h; (not null rf) and rf>=0; 0b];
    "refit must be boolean or non-negative integer"];
  `is_true`freq!(0b;`long$rf)
 };

.fc._slice_ctx:{[ctx;s;e]
  len:e-s;
  xks:key ctx`X;
  xi:$[0=count xks; (0#`)!(); xks!{[X;s;len;c] (s;len) sublist X c}[ctx`X;s;len] each xks];
  `y`ds`X`id!((s;len) sublist ctx`y; (s;len) sublist ctx`ds; xi; ctx`id)
 };

.fc._slice_fctx:{[ctx;s;h]
  xks:key ctx`X;
  xi:$[0=count xks; (0#`)!(); xks!{[X;s;h;c] (s;h) sublist X c}[ctx`X;s;h] each xks];
  `ds`X!((s;h) sublist ctx`ds; xi)
 };

.fc._slice_panel_win:{[p;tr_s;tr_e;te_s;h]
  ni:count p`ids; stv:p`start;
  nst:stv+tr_s; nn:tr_e-tr_s; nen:nst+nn-1;
  g0:min nst; g1:max nen;
  gix:g0+til 1+g1-g0;
  ntw:count gix;
  nst0:nst-g0; nen0:nen-g0;
  mask:{[nst0;nen0;ntw;M]
    {[nst0;nen0;t;r] ?[(t>=nst0) and t<=nen0; r; 0n]}[nst0;nen0]'[til ntw;M]
   }[nst0;nen0;ntw];
  yw:mask p[`Y] gix;
  xks:key p`X;
  xw:$[0=count xks; (0#`)!(); xks!{[X;gix;mask;c] mask X[c] gix}[p`X;gix;mask] each xks];
  pw:`ids`ds`freq`Y`n`start`X!(p`ids; p[`ds] gix; p`freq; yw; nn; nst0; xw);
  fds_per_id:{[gds;st;ts;h] gds (st+ts)+til h}[p`ds;; ;h]'[stv;te_s];
  fx:$[0=count xks; (0#`)!();
    xks!{[X;stv;te_s;h;ni;c]
      M:X c;
      flip {[M;st;ts;h;i] M[(st+ts)+til h;i]}[M]'[stv;te_s;ni#h;til ni]
     }[p`X;stv;te_s;h;ni] each xks];
  `p`fctx`start`n!(pw; `ds`X!(flip fds_per_id;fx); nst0; nn)
 };

.fc._cv_panel_win:{[cfg;w]
  m:cfg`m; lvls:cfg`lvls; h:cfg`h; want_f:cfg`want_f;
  has_ci:cfg`has_ci; ci:cfg`ci;
  ni:count (cfg`p)`ids;
  sw:.fc._slice_panel_win[cfg`p; (cfg`tr_s)[;w]; (cfg`tr_e)[;w]; (cfg`te_s)[;w]; h];
  pr:.[m`panel_fit; (sw`p; m`opts); {[e] (`fc_err; e)}];
  if[(0h=type pr) and (2=count pr) and `fc_err~first pr; :(`fc_err; pr 1)];
  if[(0<count lvls) and not has_ci;
    im:$[`intervals in key m; m`intervals; `none];
    if[not (im~`analytic) or `cs in key pr;
      :(`fc_err; "invalid_arg: model ",(string m`alias)," does not support prediction intervals")]];
  plvls:$[has_ci; 0#0f; lvls];
  pres:.[m`panel_predict; (pr; h; sw`fctx; plvls); {[e] (`fc_err; e)}];
  if[(0h=type pres) and (2=count pres) and `fc_err~first pres; :(`fc_err; pres 1)];
  ix:.fc._panel_reorder_ix[pr; (cfg`p)`ids];
  need_reord:not ix~til ni;
  mm:pres`mean;
  if[not (h=count mm) and all ni=count each mm;
    :(`fc_err; "invalid_arg: panel_predict mean must be h x N")];
  if[need_reord; mm:{x y}[;ix] each mm];
  lo_out:(); hi_out:();
  if[0<count lvls;
    $[has_ci;
      [m_by_i:flip mm;
       $[(.fc._is_pooled_model m);
         [csp:.[.fc._conformity_scores_panel; (m; sw`p; ci; 0b; 0N); {[e] (`fc_err; e)}];
          if[(0h=type csp) and (2=count csp) and `fc_err~first csp; :(`fc_err; csp 1)];
          cvals:{[meth;lvls;mn;cs] .fc._conformal_apply[mn; cs; lvls; meth]}[ci`method; lvls]'[m_by_i; csp]];
         [tr_sv:(cfg`tr_s)[;w]; tr_ev:(cfg`tr_e)[;w];
          cres:{[cfg;tr_sv;tr_ev;m_by_i;i]
            tr_c:.fc._slice_ctx[(cfg`ctxs) i; tr_sv i; tr_ev i];
            ci:cfg`ci;
            cs:.[.fc._conformity_scores_core; (cfg`m; cfg`fb; cfg`has_fb; tr_c; ci; 0b); {[e] (`fc_err; e)}];
            if[(0h=type cs) and (2=count cs) and `fc_err~first cs; :(`fc_err; cs 1)];
            (`fc_ok; .fc._conformal_apply[m_by_i i; cs; cfg`lvls; ci`method])
           }[cfg;tr_sv;tr_ev;m_by_i] each til ni;
          cerrs:where {`fc_err~first x} each cres;
          if[0<count cerrs; :(`fc_err; (cres first cerrs) 1)];
          cvals:{x 1} each cres]];
       lo_out:{[cv;li] {(x`lo) y}[;li] each cv}[cvals] each til count lvls;
       hi_out:{[cv;li] {(x`hi) y}[;li] each cv}[cvals] each til count lvls];
      [lom:$[need_reord; {[ix;mat] {x y}[;ix] each mat}[ix] each pres`lo; pres`lo];
       him:$[need_reord; {[ix;mat] {x y}[;ix] each mat}[ix] each pres`hi; pres`hi];
       lo_out:flip each lom;
       hi_out:flip each him]]];
  fv:();
  if[want_f;
    fr:.[.fc._eval_fitted_one; (m; pr; 0#0f; m`alias); {[e] (`fc_err; e)}];
    if[(0h=type fr) and (2=count fr) and `fc_err~first fr; :(`fc_err; fr 1)];
    fmat:$[need_reord; {x y}[;ix] each fr`fitted; fr`fitted];
    fv:{[fm;s;n;i] `float$fm[s+til n;i]}[fmat]'[sw`start; sw`n; til ni]];
  (`fc_ok; `mean`lo`hi`fitted!(flip mm; lo_out; hi_out; fv))
 };

.fc._cv_run_panel:{[cfg;nw;use_p;ch]
  wres:.fc._map_chunked[.fc._cv_panel_win[cfg]; til nw; use_p; ch];
  errs:where {`fc_err~first x} each wres;
  if[0<count errs; :(`fc_err; (wres first errs) 1)];
  res:{x 1} each wres;
  ni:count (cfg`p)`ids;
  nl:count cfg`lvls;
  means:`float$raze {[res;nw;i] raze {[res;i;w] (res[w;`mean]) i}[res;i] each til nw}[res;nw] each til ni;
  lo:$[0=nl; ();
    {[res;nw;ni;li]
      `float$raze {[res;nw;li;i] raze {[res;li;i;w] (res[w;`lo])[li;i]}[res;li;i] each til nw}[res;nw;li] each til ni
     }[res;nw;ni] each til nl];
  hi:$[0=nl; ();
    {[res;nw;ni;li]
      `float$raze {[res;nw;li;i] raze {[res;li;i;w] (res[w;`hi])[li;i]}[res;li;i] each til nw}[res;nw;li] each til ni
     }[res;nw;ni] each til nl];
  fvs:$[cfg`want_f; `float$raze raze {x`fitted} each res; 0#0f];
  (`fc_ok; `mean`lo`hi`fitted!(means;lo;hi;fvs))
 };

.fc._cv_one_refit_job:{[cfg;job]
  i:job 0; w:job 1;
  ctx:(cfg`ctxs) i;
  tr_s:((cfg`tr_s) i) w; tr_e:((cfg`tr_e) i) w; te_s:((cfg`te_s) i) w;
  tr_ctx:.fc._slice_ctx[ctx;tr_s;tr_e];
  fctx:.fc._slice_fctx[ctx;te_s;cfg`h];
  m:cfg`m; fb:cfg`fb; has_fb:cfg`has_fb; lvls:cfg`lvls; al:m`alias;
  fr:.fc._fit_one_series[m;fb;has_fb;tr_ctx];
  if[`fc_err~fr 0; :(`fc_err; fr 1)];
  f:fr 1; is_fb:fr 2; am:$[is_fb; fb; m];
  am_ci:$[is_fb; cfg`fb_ci; cfg`m_ci];
  am_has_ci:0<count am_ci;
  if[(0<count lvls) and not am_has_ci;
    aim:$[`intervals in key am; am`intervals; `none];
    if[not (aim~`analytic) or `cs in key f;
      :(`fc_err; "invalid_arg: model ",(string al)," does not support prediction intervals")]];
  if[(0<count lvls) and am_has_ci;
    if[(cfg`h)<>am_ci`h;
      :(`fc_err; "invalid_arg: cross_validation horizon h (",string[cfg`h],") must match conformal intervals h (",string[am_ci`h],")")]];
  plvls:$[am_has_ci; 0#0f; lvls];
  pres:.[am`predict; (f; cfg`h; fctx; plvls); {[e] (`fc_err; e)}];
  if[(0h=type pres) and (2=count pres) and `fc_err~first pres;
    if[(not has_fb) or is_fb; :(`fc_err; pres 1)];
    f:fb[`fit][tr_ctx; fb`opts];
    am:fb; is_fb:1b;
    am_ci:cfg`fb_ci; am_has_ci:0<count am_ci;
    if[(0<count lvls) and not am_has_ci;
      aim:$[`intervals in key am; am`intervals; `none];
      if[not (aim~`analytic) or `cs in key f;
        :(`fc_err; "invalid_arg: model ",(string al)," does not support prediction intervals")]];
    if[(0<count lvls) and am_has_ci;
      if[(cfg`h)<>am_ci`h;
        :(`fc_err; "invalid_arg: cross_validation horizon h (",string[cfg`h],") must match conformal intervals h (",string[am_ci`h],")")]];
    plvls:$[am_has_ci; 0#0f; lvls];
    pres:fb[`predict][f; cfg`h; fctx; plvls]];
  chk:.[.fc._check_ps_pred; (pres; cfg`h; count plvls; al); {[e] (`fc_err; e)}];
  if[(0h=type chk) and (2=count chk) and `fc_err~first chk; :(`fc_err; chk 1)];
  fv:0#0f;
  if[cfg`want_f;
    ev:.[.fc._eval_fitted_one; (am; f; 0#0f; al); {[e] (`fc_err; e)}];
    if[(0h=type ev) and (2=count ev) and `fc_err~first ev;
      if[(not has_fb) or is_fb; :(`fc_err; ev 1)];
      fnew:fb[`fit][tr_ctx; fb`opts];
      am:fb; is_fb:1b;
      am_ci:cfg`fb_ci; am_has_ci:0<count am_ci;
      if[(0<count lvls) and not am_has_ci;
        aim:$[`intervals in key am; am`intervals; `none];
        if[not (aim~`analytic) or `cs in key fnew;
          :(`fc_err; "invalid_arg: model ",(string al)," does not support prediction intervals")]];
      if[(0<count lvls) and am_has_ci;
        if[(cfg`h)<>am_ci`h;
          :(`fc_err; "invalid_arg: cross_validation horizon h (",string[cfg`h],") must match conformal intervals h (",string[am_ci`h],")")]];
      plvls:$[am_has_ci; 0#0f; lvls];
      pres:fb[`predict][fnew; cfg`h; fctx; plvls];
      ev:.fc._eval_fitted_one[fb; fnew; 0#0f; al]];
    fv:`float$ev`fitted];
  lo_out:$[0<count lvls; $[am_has_ci; (); pres`lo]; ()];
  hi_out:$[0<count lvls; $[am_has_ci; (); pres`hi]; ()];
  if[am_has_ci and 0<count lvls;
    cs:.[.fc._conformity_scores_core; (am;fb;has_fb;tr_ctx;am_ci;0b); {[e] (`fc_err; e)}];
    if[(0h=type cs) and (2=count cs) and `fc_err~first cs; :(`fc_err; cs 1)];
    civ:.fc._conformal_apply[pres`mean; cs; lvls; am_ci`method];
    lo_out:civ`lo; hi_out:civ`hi];
  (`fc_ok; `mean`lo`hi`fitted`used_ci!(pres`mean; lo_out; hi_out; fv; am_has_ci))
 };

.fc._cv_series_fwd:{[cfg;i]
  ctx:(cfg`ctxs) i;
  tr_sv:(cfg`tr_s) i; tr_ev:(cfg`tr_e) i; te_sv:(cfg`te_s) i;
  nw:count tr_sv;
  m:cfg`m; fb:cfg`fb; has_fb:cfg`has_fb; lvls:cfg`lvls; al:m`alias;
  rf_freq:cfg`rf_freq; want_f:cfg`want_f; h:cfg`h;
  cur_f:()!(); cur_am:m; cur_fb:0b;
  outs:enlist (::);
  w:0;
  while[w<nw;
    tr_ctx:.fc._slice_ctx[ctx; tr_sv w; tr_ev w];
    fctx:.fc._slice_fctx[ctx; te_sv w; h];
    if[(w=0) or (rf_freq>0) and 0=w mod rf_freq;
      fr:.fc._fit_one_series[m;fb;has_fb;tr_ctx];
      if[`fc_err~fr 0; :(`fc_err; fr 1)];
      cur_f:fr 1; cur_fb:fr 2; cur_am:$[cur_fb; fb; m]];
    am_ci:$[cur_fb; cfg`fb_ci; cfg`m_ci];
    am_has_ci:0<count am_ci;
    if[(0<count lvls) and not am_has_ci;
      aim:$[`intervals in key cur_am; cur_am`intervals; `none];
      if[not (aim~`analytic) or `cs in key cur_f;
        :(`fc_err; "invalid_arg: model ",(string al)," does not support prediction intervals")]];
    if[(0<count lvls) and am_has_ci;
      if[h<>am_ci`h;
        :(`fc_err; "invalid_arg: cross_validation horizon h (",string[h],") must match conformal intervals h (",string[am_ci`h],")")]];
    plvls:$[am_has_ci; 0#0f; lvls];
    pres:.[cur_am`forward; (cur_f; tr_ctx; h; fctx; plvls); {[e] (`fc_err; e)}];
    if[(0h=type pres) and (2=count pres) and `fc_err~first pres;
      if[(not has_fb) or cur_fb; :(`fc_err; pres 1)];
      cur_f:fb[`fit][tr_ctx; fb`opts];
      cur_am:fb; cur_fb:1b;
      am_ci:cfg`fb_ci; am_has_ci:0<count am_ci;
      if[(0<count lvls) and not am_has_ci;
        aim:$[`intervals in key cur_am; cur_am`intervals; `none];
        if[not (aim~`analytic) or `cs in key cur_f;
          :(`fc_err; "invalid_arg: model ",(string al)," does not support prediction intervals")]];
      if[(0<count lvls) and am_has_ci;
        if[h<>am_ci`h;
          :(`fc_err; "invalid_arg: cross_validation horizon h (",string[h],") must match conformal intervals h (",string[am_ci`h],")")]];
      plvls:$[am_has_ci; 0#0f; lvls];
      pres:fb[`forward][cur_f; tr_ctx; h; fctx; plvls]];
    chk:.[.fc._check_ps_pred; (pres; h; count plvls; al); {[e] (`fc_err; e)}];
    if[(0h=type chk) and (2=count chk) and `fc_err~first chk; :(`fc_err; chk 1)];
    fv:0#0f;
    if[want_f;
      if[not `fitted in key pres;
        :(`fc_err; "invalid_arg: model ",(string al)," forward does not provide fitted values")];
      fv:`float$pres`fitted;
      if[(count tr_ctx`y)<>count fv;
        :(`fc_err; "invalid_arg: model ",(string al)," forward fitted length mismatch")]];
    lo_out:$[0<count lvls; $[am_has_ci; (); pres`lo]; ()];
    hi_out:$[0<count lvls; $[am_has_ci; (); pres`hi]; ()];
    if[am_has_ci and 0<count lvls;
      cs:.[.fc._conformity_scores_core; (cur_am;fb;has_fb;tr_ctx;am_ci;0b); {[e] (`fc_err; e)}];
      if[(0h=type cs) and (2=count cs) and `fc_err~first cs; :(`fc_err; cs 1)];
      civ:.fc._conformal_apply[pres`mean; cs; lvls; am_ci`method];
      lo_out:civ`lo; hi_out:civ`hi];
    outs,:enlist `mean`lo`hi`fitted`used_ci!(pres`mean; lo_out; hi_out; fv; am_has_ci);
    w+:1];
  (`fc_ok; 1_outs)
 };

.fc._cv_collect_per_series:{[by_i;nw_by_i;nl;want_f]
  ni:count by_i;
  flat:raze by_i;
  means:`float$raze {x`mean} each flat;
  lo:$[0=nl; (); {[fl;li] `float$raze {(x`lo) y}[;li] each fl}[flat] each til nl];
  hi:$[0=nl; (); {[fl;li] `float$raze {(x`hi) y}[;li] each fl}[flat] each til nl];
  fvs:0#0f;
  if[want_f;
    max_w:max nw_by_i;
    fvs:`float$raze {[by_i;nw_by_i;ni;w]
      raze {[by_i;nw_by_i;w;i] $[w<nw_by_i i; (by_i[i;w])`fitted; 0#0f]}[by_i;nw_by_i;w] each til ni
     }[by_i;nw_by_i;ni] each til max_w];
  `mean`lo`hi`fitted`used_ci!(means;lo;hi;fvs;any {x`used_ci} each flat)
 };

.fc._cv_run_refit_ps:{[cfg;nw_by_i;use_p;ch]
  ni:count nw_by_i;
  jobs:raze {[i;nw] (i,) each til nw}'[til ni; nw_by_i];
  res:.fc._map_chunked[.fc._cv_one_refit_job[cfg]; jobs; use_p; ch];
  errs:where {`fc_err~first x} each res;
  if[0<count errs; '(res first errs) 1];
  vals:{x 1} each res;
  offs:0,-1_sums nw_by_i;
  by_i:{[vals;o;n] (o;n) sublist vals}[vals]'[offs; nw_by_i];
  .fc._cv_collect_per_series[by_i; nw_by_i; count cfg`lvls; cfg`want_f]
 };

.fc._cv_run_fwd_ps:{[cfg;nw_by_i;use_p;ch]
  ni:count nw_by_i;
  res:.fc._map_chunked[.fc._cv_series_fwd[cfg]; til ni; use_p; ch];
  errs:where {`fc_err~first x} each res;
  if[0<count errs; '(res first errs) 1];
  by_i:{x 1} each res;
  .fc._cv_collect_per_series[by_i; nw_by_i; count cfg`lvls; cfg`want_f]
 };

/ ---------------------------------------------------------------------------
/ Public API: .fc.cross_validation and .fc.cv_fitted_values
/ ---------------------------------------------------------------------------
.fc.cross_validation:{[models;t;opts]
  o:.fc._opts[opts;.fc._CV_OPTS];
  ms:.fc._norm_models models;
  has_fb:`fallback in key o;
  fb:$[has_fb; .fc._check_spec o`fallback; ()!()];
  use_p:.fc._use_threads o;
  ch:.fc._parse_chunk o;
  lvls:.fc._norm_levels $[`level in key o; o`level; 0#0f];
  want_f:$[`fitted in key o;
    [.fc.validate[-1h=type o`fitted; "fitted must be boolean"]; o`fitted];
    0b];
  has_ci:`intervals in key o;
  ci:$[has_ci; .fc._check_conformal o`intervals; ()!()];
  if[has_ci;
    .fc.validate[0<count lvls; "level must be specified when using intervals"]];
  rf:.fc._parse_refit o;
  if[not rf`is_true;
    no_fwd:ms where not {`forward in key x} each ms;
    .fc.validate[0=count no_fwd;
      "refit=0b or integer refit requires forward on: ",", " sv string {x`alias} each no_fwd];
    if[has_fb;
      .fc.validate[`forward in key fb;
        "refit=0b or integer refit requires forward on fallback model"]]];

  ic:$[`id_col in key o; o`id_col; `id];
  tc:$[`time_col in key o; o`time_col; `ds];
  yc:$[`target_col in key o; o`target_col; `y];
  .fc.validate[not any ({x`alias} each ms) in (ic;tc;`cutoff;yc);
    "model alias collides with id, time, cutoff, or target column"];
  popts:(`h`n_windows`step_size`test_size`input_size`initial`refit`level`fitted`fallback`threads`chunk`intervals) _ o;
  p:.fc.panel[t;popts];
  req_x:.fc._needs_union[ms;fb;has_fb];
  miss_x:req_x where not req_x in key p`X;
  .fc.validate[0=count miss_x; "missing required exogenous column(s): ",", " sv string miss_x];

  sopts:(`id_col`time_col`target_col`freq`id_range`ids`refit`level`fitted`fallback`threads`chunk`intervals) _ o;
  sp:.fc.cv_splits[p;sopts];
  scfg:.fc._parse_split_opts sopts;
  h:scfg`h;

  uids:p`ids; ni:count uids;
  gsp:group sp`id;
  idx_by_i:gsp uids;
  nw_by_i:count each idx_by_i;
  tr_s:{[sp;ix] sp[`train_start] ix}[sp] each idx_by_i;
  tr_e:{[sp;ix] sp[`train_end] ix}[sp] each idx_by_i;
  te_s:{[sp;ix] sp[`test_start] ix}[sp] each idx_by_i;
  co_by_i:{[sp;ix] sp[`cutoff] ix}[sp] each idx_by_i;
  eq_nw:1=count distinct nw_by_i;
  nw_common:first nw_by_i;

  eff_cis:{[has_ci;ci;m] .fc._eff_ci[m;has_ci;ci]}[has_ci;ci] each ms;
  has_cis:{0<count x} each eff_cis;
  fb_ci:$[has_fb; .fc._eff_ci[fb;has_ci;ci]; ()!()];
  if[0<count lvls;
    {[h;scfg;pn;uids;tr_s;tr_e;mc]
      .fc.validate[h=mc`h;
        "cross_validation horizon h (",string[h],") must match conformal intervals h (",string[mc`h],")"];
      $[`end~scfg`mode;
        [ts:scfg`test_size;
         $[not null scfg`input_size;
           [min_tr:min each tr_e-tr_s;
            $[all min_tr=pn-ts;
              .fc._validate_conformal_sizes[pn-ts; uids; mc; ts];
              [short_e:where (pn-ts)<1+2*mc`h;
               if[0<count short_e;
                 .fc.validate[0b;
                   "Minimum samples for computing prediction intervals are ",string[(1+2*mc`h)+ts],
                   " (2h + 1 + test_size), series too short: ",", " sv string uids short_e]];
               .fc._validate_conformal_sizes[min_tr; uids; mc; 0]]]];
           .fc._validate_conformal_sizes[pn-ts; uids; mc; ts]]];
        [min_tr:min each tr_e-tr_s;
         .fc._validate_conformal_sizes[min_tr; uids; mc; 0]]];
     }[h;scfg;p`n;uids;tr_s;tr_e] each distinct eff_cis where has_cis];

  ctxs:.fc._extract_ctxs p;

  / Base CV columns in (id, cutoff, ds) order
  cv_ids:raze {[u;nw;h] (nw*h)#u}'[uids; nw_by_i; ni#h];
  cv_ds:raze {[ctx;tsv;h] raze {[d;h;s] (s;h) sublist d}[ctx`ds;h] each tsv}'[ctxs; te_s; ni#h];
  cv_co:raze {[co_v;h] raze h#/:co_v}'[co_by_i; ni#h];
  cv_y:`float$raze {[ctx;tsv;h] raze {[y;h;s] (s;h) sublist y}[ctx`y;h] each tsv}'[ctxs; te_s; ni#h];

  col_names:(ic;tc;`cutoff;yc);
  col_vals:(cv_ids;cv_ds;cv_co;cv_y);
  fv_cols:enlist (::);

  j:0;
  while[j<count ms;
    m:ms j; al:m`alias;
    m_ci:eff_cis j;
    m_has_ci:has_cis j;
    is_pooled:.fc._is_pooled_model m;
    can_p:((rf`is_true) or (is_pooled and 1=rf`freq)) and eq_nw and (`panel_fit in key m) and `panel_predict in key m;
    if[is_pooled;
      w_cos:sp[`cutoff] group sp`window;
      .fc.validate[eq_nw and all {1=count distinct x} each value w_cos;
        "pooled CV requires aligned cutoffs across series"];
      .fc.validate[can_p; "pooled pipeline requires panel CV with refit:1b or refit:1"]];
    mres:()!();
    done:0b;
    if[can_p;
      pcfg:`p`ctxs`m`fb`has_fb`tr_s`tr_e`te_s`h`lvls`want_f`has_ci`ci!(p;ctxs;m;fb;has_fb;tr_s;tr_e;te_s;h;lvls;want_f;m_has_ci;m_ci);
      pr:.fc._cv_run_panel[pcfg; nw_common; use_p; ch];
      if[`fc_ok~pr 0; mres:pr 1; done:1b];
      if[(not done) and (is_pooled or not has_fb); 'pr 1]];
    if[not done;
      pscfg:`ctxs`m`fb`has_fb`tr_s`tr_e`te_s`h`lvls`want_f`rf_freq`m_ci`fb_ci!(
        ctxs;m;fb;has_fb;tr_s;tr_e;te_s;h;lvls;want_f;rf`freq;m_ci;fb_ci);
      mres:$[rf`is_true;
        .fc._cv_run_refit_ps[pscfg; nw_by_i; use_p; ch];
        .fc._cv_run_fwd_ps[pscfg; nw_by_i; use_p; ch]]];
    col_names,:al;
    col_vals,:enlist mres`mean;
    if[0<count lvls;
      used_ci:$[`used_ci in key mres; mres`used_ci; m_has_ci];
      lo_ord:$[used_ci; reverse til count lvls; til count lvls];
      col_names,:.fc._col_lo[al] each lvls lo_ord;
      col_vals,:(mres`lo) lo_ord;
      col_names,:.fc._col_hi[al] each lvls;
      col_vals,:mres`hi];
    if[want_f; fv_cols,:enlist mres`fitted];
    j+:1];

  .fc.validate[(count col_names)=count distinct col_names; "CV output column name collision"];
  cv_tbl:flip col_names!col_vals;
  if[not want_f; :cv_tbl];

  / Build CV fitted table in (window, id, ds) order matching statsforecast
  max_w:max nw_by_i;
  fv_ids:raze {[uids;nw_by_i;tr_s;tr_e;ni;w]
    raze {[uids;nw_by_i;tr_s;tr_e;w;i]
      $[w<nw_by_i i; ((tr_e[i;w])-tr_s[i;w])#uids i; 0#`]
     }[uids;nw_by_i;tr_s;tr_e;w] each til ni
   }[uids;nw_by_i;tr_s;tr_e;ni] each til max_w;
  fv_ds:raze {[ctxs;nw_by_i;tr_s;tr_e;ni;w]
    raze {[ctxs;nw_by_i;tr_s;tr_e;w;i]
      $[w<nw_by_i i; (tr_s[i;w];(tr_e[i;w])-tr_s[i;w]) sublist (ctxs i)`ds; 0#(first ctxs)`ds]
     }[ctxs;nw_by_i;tr_s;tr_e;w] each til ni
   }[ctxs;nw_by_i;tr_s;tr_e;ni] each til max_w;
  fv_co:raze {[co_by_i;nw_by_i;tr_s;tr_e;ni;w]
    raze {[co_by_i;nw_by_i;tr_s;tr_e;w;i]
      $[w<nw_by_i i; ((tr_e[i;w])-tr_s[i;w])#co_by_i[i;w]; 0#first first co_by_i]
     }[co_by_i;nw_by_i;tr_s;tr_e;w] each til ni
   }[co_by_i;nw_by_i;tr_s;tr_e;ni] each til max_w;
  fv_y:`float$raze {[ctxs;nw_by_i;tr_s;tr_e;ni;w]
    raze {[ctxs;nw_by_i;tr_s;tr_e;w;i]
      $[w<nw_by_i i; (tr_s[i;w];(tr_e[i;w])-tr_s[i;w]) sublist (ctxs i)`y; 0#0f]
     }[ctxs;nw_by_i;tr_s;tr_e;w] each til ni
   }[ctxs;nw_by_i;tr_s;tr_e;ni] each til max_w;

  fv_names:(ic;tc;`cutoff;yc),{x`alias} each ms;
  fv_vals:(fv_ids;fv_ds;fv_co;fv_y),1_fv_cols;
  `cv`fitted!(cv_tbl; flip fv_names!fv_vals)
 };

.fc.cv_fitted_values:{[x]
  ok:$[99h=type x;
    $[all `cv`fitted in key x; 98h=type x`fitted; 0b];
    0b];
  .fc.validate[ok; "expected cross_validation result dictionary with fitted:1b"];
  x`fitted
 };
