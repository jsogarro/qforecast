/ conformal.q — Distribution-free conformal prediction intervals

.fc._CONF_OPTS:`n_windows`h`method;
.fc._CONF_METHODS:`conformal_distribution`conformal_error;
.fc._warnings:();

.fc._warn:{[msg]
  .fc._warnings,:enlist msg;
  -2 "WARNING: ",msg;
 };

.fc.conformal:{[opts]
  o:.fc._opts[opts;.fc._CONF_OPTS];
  nw:$[`n_windows in key o; o`n_windows; 2];
  .fc.validate[$[type[nw] in -6 -7h; (not null nw) and nw>=2; 0b];
    "n_windows must be an integer >= 2 (need at least two windows for conformal intervals)"];
  h:$[`h in key o; .fc._pos_int[o`h;"h"]; 1];
  meth:$[`method in key o; o`method; `conformal_distribution];
  .fc.validate[$[-11h=type meth; meth in .fc._CONF_METHODS; 0b];
    "method must be `conformal_distribution or `conformal_error"];
  `n_windows`h`method!(`long$nw; h; meth)
 };

.fc._check_conformal:{[ci]
  .fc.validate[99h=type ci; "intervals must be a conformal spec dictionary"];
  .fc.conformal ci
 };

/ ---------------------------------------------------------------------------
/ Empirical quantile matching numpy's default linear interpolation (R type 7)
/ Propagates 0n like np.quantile; delegates to .desc.quantile when loaded.
/ ---------------------------------------------------------------------------
.fc._quantile_one:{[s;n;p]
  if[n=1; :first s];
  if[p<=0f; :first s];
  if[(p-1f)>=0f; :s n-1];
  pos:(n-1)*p;
  lo:0|(n-2)&`long$floor pos;
  fr:0f|1f&pos-lo;
  if[0f=fr; :s lo];
  if[0f=fr-1f; :s lo+1];
  d:s[lo+1]-s lo;
  $[0w=abs d; ((1f-fr)*s lo)+fr*s lo+1; s[lo]+fr*d]
 };

.fc._quantile:{[x;ps]
  .fc.validate[abs[type x] in 5 6 7 8 9h; "x must be numeric"];
  xv:$[0>type x; enlist `float$x; `float$x];
  .fc.validate[0<count xv; "x must be non-empty"];
  .fc.validate[abs[type ps] in 5 6 7 8 9h; "ps must be numeric"];
  pv:$[0>type ps; enlist `float$ps; `float$ps];
  .fc.validate[(not any null pv) and all (pv>=0f) and (pv-1f)<=0f;
    "probabilities must be in [0, 1]"];
  if[any null xv; :(count pv)#0n];
  near_end:any ((pv>0f) and pv<1e-12) or ((pv-1f)<0f) and (1f-pv)<1e-12;
  huge_span:0w=abs (max xv)-min xv;
  if[.fc.has[enlist `.desc.quantile] and (not near_end) and not huge_span;
    :`float$.desc.quantile[xv;pv]];
  s:asc xv;
  `float$.fc._quantile_one[s;count s] each pv
 };

/ ---------------------------------------------------------------------------
/ Panel/series size checks and conformity score computation
/ ---------------------------------------------------------------------------
.fc._validate_conformal_sizes:{[sizes;uids;ci;offset]
  ch:ci`h; nw:ci`n_windows;
  min_s:1+2*ch;
  short:where sizes<min_s;
  if[0<count short;
    .fc.validate[0b;
      "Minimum samples for computing prediction intervals are ",string[min_s+offset],
      " (2h + 1",($[offset>0;" + test_size";""]),"), series too short: ",", " sv string uids short]];
  req_s:1+nw*ch;
  if[any sizes<req_s;
    .fc._warn "Prediction intervals settings require at least ",string[req_s+offset],
      " samples, some series have less and will use fewer windows."];
  1b
 };

.fc._conformity_scores_core:{[m;fb;has_fb;ctx;ci;do_warn]
  ch:ci`h; req_nw:ci`n_windows;
  y:ctx`y; n:count y;
  eff_nw:req_nw & (n-1) div ch;
  if[eff_nw<2;
    .fc.validate[0b;
      "Prediction intervals settings require at least ",string[1+2*ch],
      " samples (2h + 1), series ",string[ctx`id]," has ",string n]];
  if[do_warn and eff_nw<req_nw;
    .fc._warn "Prediction intervals settings require at least ",string[1+req_nw*ch],
      " samples, series ",string[ctx`id]," has ",string[n]," and will use ",string[eff_nw]," windows."];
  ts:eff_nw*ch;
  {[m;fb;has_fb;ctx;n;ts;ch;w]
    te:(n-ts)+w*ch;
    tr_ctx:.fc._slice_ctx[ctx;0;te];
    fctx:.fc._slice_fctx[ctx;te;ch];
    y_te:`float$(te;ch) sublist ctx`y;
    fr:.fc._fit_one_series[m;fb;has_fb;tr_ctx];
    if[`fc_err~fr 0; 'fr 1];
    am:$[fr 2; fb; m];
    pres:am[`predict][fr 1; ch; fctx; 0#0f];
    `float$abs (`float$pres`mean)-y_te
   }[m;fb;has_fb;ctx;n;ts;ch] each til eff_nw
 };

.fc._conformity_scores_panel:{[m;p;ci;use_p;ch]
  ch_h:ci`h; req_nw:ci`n_windows;
  uids:p`ids; ni:count uids; stv:p`start; nv:p`n;
  eff_nws:req_nw & (nv-1) div ch_h;
  .fc.validate[all eff_nws>=2;
    "Prediction intervals settings require at least ",string[1+2*ch_h]," samples (2h + 1)"];
  .fc.validate[1=count distinct eff_nws;
    "pooled conformal calibration requires aligned cutoffs across series"];
  eff_nw:first eff_nws;
  ts:eff_nw*ch_h;
  end_ds:(p`ds) stv+nv-1;
  .fc.validate[1=count distinct end_ds;
    "pooled conformal calibration requires aligned cutoffs across series"];
  win_fn:{[m;p;ni;stv;nv;ts;ch_h;w]
    uids:p`ids;
    tr_e:(nv-ts)+w*ch_h;
    sw:.fc._slice_panel_win[p; ni#0; tr_e; tr_e; ch_h];
    pr:m[`panel_fit][sw`p; m`opts];
    ix:.fc._panel_reorder_ix[pr; uids];
    pres:m[`panel_predict][pr; ch_h; sw`fctx; 0#0f];
    mm:pres`mean;
    .fc.validate[(ch_h=count mm) and all ni=count each mm; "panel_predict mean must be h x N"];
    mm:$[ix~til ni; mm; {x y}[;ix] each mm];
    Y:p`Y;
    y_te:flip {[Y;st;te;h;i] `float$Y[(st+te)+til h; i]}[Y]'[stv; tr_e; ni#ch_h; til ni];
    flip abs (`float$mm)-y_te
   }[m;p;ni;stv;nv;ts;ch_h];
  by_w:.fc._map_chunked[win_fn; til eff_nw; use_p; ch];
  {[by_w;i] {[w_m;i] w_m i}[;i] each by_w}[by_w] each til ni
 };

.fc._conformity_scores:{[m;ctx;ci]
  mc:.fc._check_spec m;
  cic:.fc._check_conformal ci;
  .fc.validate[$[99h=type ctx; all `y`ds`X`id in key ctx; 0b];
    "ctx must be a series context dictionary"];
  .fc._conformity_scores_core[mc; ()!(); 0b; ctx; cic; 1b]
 };

/ ---------------------------------------------------------------------------
/ Conformal interval methods: distribution and error
/ ---------------------------------------------------------------------------
.fc._check_cs:{[mean;cs]
  .fc.validate[abs[type mean] in 5 6 7 8 9h; "mean must be numeric"];
  mn:$[0>type mean; enlist `float$mean; `float$mean];
  .fc.validate[(0h=type cs) and 2<=count cs; "cs must be a matrix with at least 2 windows"];
  h:count mn;
  ch:count first cs;
  .fc.validate[all ch=count each cs; "cs rows must have uniform length"];
  .fc.validate[h=ch;
    "prediction horizon h (",string[h],") must match conformal intervals h (",string[ch],")"];
  `mn`h!(mn;h)
 };

.fc._conformal_distribution:{[mean;cs;lvls]
  chk:.fc._check_cs[mean;cs];
  mn:chk`mn; h:chk`h;
  lv:.fc._norm_levels lvls;
  .fc.validate[0<count lv; "level must be non-empty"];
  alphas:100f-lv;
  lo_cuts:alphas%200f;
  hi_cuts:1f-alphas%200f;
  cuts:lo_cuts,hi_cuts;
  nl:count lv;
  cs_cols:flip cs;
  qmat:{[mn;cs_cols;cuts;t]
    mt:mn t; ct:`float$cs_cols t;
    .fc._quantile[(mt-ct),(mt+ct); cuts]
   }[mn;cs_cols;cuts] each til h;
  qt:flip qmat;
  `lo`hi!(nl#qt; nl _ qt)
 };

.fc._conformal_error:{[mean;cs;lvls]
  chk:.fc._check_cs[mean;cs];
  mn:chk`mn; h:chk`h;
  lv:.fc._norm_levels lvls;
  .fc.validate[0<count lv; "level must be non-empty"];
  ps:lv%100f;
  cs_cols:flip cs;
  qmat:{[cs_cols;ps;t]
    .fc._quantile[`float$cs_cols t; ps]
   }[cs_cols;ps] each til h;
  qt:flip qmat;
  `lo`hi!({[mn;qv] mn-qv}[mn] each qt; {[mn;qv] mn+qv}[mn] each qt)
 };

.fc._conformal_apply:{[mean;cs;lvls;meth]
  $[meth~`conformal_distribution;
    .fc._conformal_distribution[mean;cs;lvls];
    .fc._conformal_error[mean;cs;lvls]]
 };
