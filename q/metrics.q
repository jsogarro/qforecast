/ metrics.q — Forecast accuracy metrics (.fcm.*) and evaluation driver (.fc.evaluate)
/ Matches utilsforecast 0.2.17 losses and evaluation conventions.

.fcm._EPS:2.220446049250313e-16;
.fcm._NUM_VEC:5 6 7 8 9h;

/ ---------------------------------------------------------------------------
/ Input validation and vector / panel-matrix dispatch
/ ---------------------------------------------------------------------------
.fcm._is_vec:{[x] (type x) in .fcm._NUM_VEC};

.fcm._is_mat:{[x]
  if[not 0h=type x; :0b];
  if[0=count x; :0b];
  if[not all .fcm._is_vec each x; :0b];
  (1=count distinct count each x) and 0<count first x
 };

.fcm._as_kind:{[x;nm]
  if[.fcm._is_vec x;
    .fc.validate[0<count x; nm," must be non-empty"];
    :(`vec;`float$x)];
  if[.fcm._is_mat x;
    :(`mat;{`float$x} each x)];
  .fc.validate[0b; nm," must be a non-empty numeric vector or panel matrix"];
  (`vec;0#0f)
 };

.fcm._check_same:{[kind;yv;other;nm]
  ko:.fcm._as_kind[other;nm];
  .fc.validate[kind~ko 0; "y and ",nm," must both be vectors or both be panel matrices"];
  ov:ko 1;
  .fc.validate[(count yv)=count ov; "y and ",nm," length mismatch"];
  if[`mat~kind;
    .fc.validate[(count first yv)=count first ov; "y and ",nm," column count mismatch"]];
  ov
 };

.fcm._check_pair:{[y;yhat]
  ky:.fcm._as_kind[y;"y"];
  hv:.fcm._check_same[ky 0;ky 1;yhat;"yhat"];
  (ky 0;ky 1;hv)
 };

.fcm._check_train:{[kind;yv;ytrain]
  kt:.fcm._as_kind[ytrain;"ytrain"];
  .fc.validate[kind~kt 0; "ytrain must match y shape kind"];
  tv:kt 1;
  if[`mat~kind;
    .fc.validate[(count first yv)=count first tv; "ytrain column count mismatch"]];
  tv
 };

.fcm._check_m:{[m]
  .fc.validate[$[(type m) in -6 -7h; (not null m) and m>0; 0b]; "m must be a positive integer"];
  `long$m
 };

.fcm._check_scalar:{[v;nm]
  .fc.validate[$[(0>type v) and (abs type v) in 5 6 7 8 9h; not null v; 0b];
    nm," must be a numeric scalar"];
  fv:`float$v;
  .fc.validate[not fv in (-0w;0w); nm," must be finite"];
  fv
 };

.fcm._check_q:{[q]
  qv:.fcm._check_scalar[q;"q"];
  .fc.validate[(qv>=0f) and qv<=1f; "q must be in [0, 1]"];
  qv
 };

.fcm._check_level:{[lvl]
  lv:.fcm._check_scalar[lvl;"level"];
  .fc.validate[(lv>0f) and (100f-lv)>0f; "level must satisfy 0 < level < 100"];
  lv
 };

.fcm._check_yq:{[kind;yv;YQ;qs]
  .fc.validate[.fcm._is_vec qs; "qs must be a numeric vector"];
  qsf:`float$qs;
  .fc.validate[0<count qsf; "qs must be non-empty"];
  .fc.validate[not any null qsf; "qs must not contain nulls"];
  .fc.validate[all (qsf>=0f) and qsf<=1f; "qs values must be in [0, 1]"];
  .fc.validate[(0h=type YQ) and (count YQ)=count qsf; "YQ must be a list matching qs length"];
  yqs:{[kind;yv;q] .fcm._check_same[kind;yv;q;"YQ entry"]}[kind;yv] each YQ;
  ix:iasc qsf;
  (qsf ix; yqs ix)
 };

.fcm._apply2:{[fn;y;yhat]
  p:.fcm._check_pair[y;yhat];
  if[`vec~p 0; :fn[p 1;p 2]];
  `float$fn'[flip p 1; flip p 2]
 };

.fcm._apply3:{[fn;y;a;b;anm;bnm]
  ky:.fcm._as_kind[y;"y"];
  av:.fcm._check_same[ky 0;ky 1;a;anm];
  bv:.fcm._check_same[ky 0;ky 1;b;bnm];
  if[`vec~ky 0; :fn[ky 1;av;bv]];
  `float$fn'[flip ky 1; flip av; flip bv]
 };

.fcm._apply_tr:{[fn;y;yhat;ytrain]
  p:.fcm._check_pair[y;yhat];
  tv:.fcm._check_train[p 0;p 1;ytrain];
  if[`vec~p 0; :fn[p 1;p 2;tv]];
  `float$fn'[flip p 1; flip p 2; flip tv]
 };

.fcm._apply_mq:{[fn;y;YQ;qs]
  ky:.fcm._as_kind[y;"y"];
  pq:.fcm._check_yq[ky 0;ky 1;YQ;qs];
  qsf:pq 0; yqs:pq 1;
  if[`vec~ky 0; :fn[qsf;ky 1;yqs]];
  ycols:flip ky 1;
  qcols:flip each yqs;
  `float${[fn;qsf;ycols;qcols;i] fn[qsf;ycols i;qcols[;i]]}[fn;qsf;ycols;qcols] each til count ycols
 };

/ ---------------------------------------------------------------------------
/ Vector kernels (pure q native compositions)
/ ---------------------------------------------------------------------------
.fcm._maev:{[y;yh] avg abs y-yh};
.fcm._msev:{[y;yh] e:y-yh; avg e*e};
.fcm._rmsev:{[y;yh] sqrt .fcm._msev[y;yh]};
.fcm._biasv:{[y;yh] avg yh-y};
.fcm._cfev:{[y;yh] sum yh-y};
.fcm._pisv:{[y;yh] sum abs yh-y};
.fcm._spisv:{[y;yh;yt] (.fcm._pisv[y;yh])%avg yt};
.fcm._linexv:{[a;y;yh] ae:a*y-yh; avg ((exp ae)-ae)-1f};
.fcm._mapev:{[y;yh] ay:abs y; avg (abs y-yh)%?[0f=ay;0n;ay]};
.fcm._smapev:{[y;yh] d:(abs yh)+abs y; avg ?[0f=d;0f;(abs yh-y)%d]};
.fcm._ndv:{[y;yh] s:sum abs y; $[0f=s;0n;(sum abs y-yh)%s]};
.fcm._mase_scale:{[yt;m] avg abs yt-m xprev yt};
.fcm._msse_scale:{[yt;m] d:yt-m xprev yt; avg d*d};
.fcm._masev:{[m;y;yh;yt] (.fcm._maev[y;yh])%.fcm._mase_scale[yt;m]};
.fcm._mssev:{[m;y;yh;yt] (.fcm._msev[y;yh])%.fcm._msse_scale[yt;m]};
.fcm._rmssev:{[m;y;yh;yt] sqrt .fcm._mssev[m;y;yh;yt]};

.fcm._rmaev:{[y;yh;yb]
  ix:where not null y;
  .fc.validate[not any null yb ix; "baseline contains nulls"];
  s:.fcm._maev[y;yb];
  $[0f=s; 0n; (.fcm._maev[y;yh])%s]
 };

.fcm._qlv:{[q;y;yq] d:y-yq; avg (q*d)|(q-1f)*d};
.fcm._sqlv:{[q;m;y;yq;yt] (.fcm._qlv[q;y;yq])%.fcm._mase_scale[yt;m]};
.fcm._mqlv:{[qs;y;yqs] avg {.fcm._qlv[z;x;y]}[y]'[yqs;qs]};
.fcm._smqlv:{[qs;m;y;yqs;yt] (.fcm._mqlv[qs;y;yqs])%.fcm._mase_scale[yt;m]};

.fcm._scrpsv:{[qs;y;yqs]
  cnt:`float$sum not null y;
  (2f*(.fcm._mqlv[qs;y;yqs])*cnt)%(sum abs y)+.fcm._EPS
 };

.fcm._covv:{[y;lo;hi]
  ix:where not null y;
  if[0=count ix; :0n];
  yv:y ix; lov:lo ix; hiv:hi ix;
  avg (not null lov) and (not null hiv) and (yv>=lov) and yv<=hiv
 };

.fcm._calv:{[y;yq]
  ix:where not null y;
  if[0=count ix; :0n];
  yv:y ix; yqv:yq ix;
  avg (not null yqv) and yv<=yqv
 };

.fcm._winkv:{[lv;y;lo;hi]
  ix:where not null y;
  if[0=count ix; :0n];
  yv:y ix; lov:lo ix; hiv:hi ix;
  c:2f%(100f-lv)%100f;
  pen:?[yv<lov; c*lov-yv; ?[yv>hiv; c*yv-hiv; 0f]];
  avg (hiv-lov)+pen
 };

.fcm._tweediev:{[p;y;yh]
  ix:where not null y;
  if[0=count ix; :0n];
  yv:y ix; hv:yh ix;
  .fc.validate[all (null hv) or hv>0f; "all predictions must be strictly positive for tweedie_deviance"];
  if[p>=2f; .fc.validate[all yv>0f; "power >= 2 requires strictly positive targets"]];
  if[0f=p; e:yv-hv; :avg e*e];
  if[1f=p; t:?[yv>0f; yv*log yv%hv; 0f]; :avg 2f*((t-yv)+hv)];
  if[2f=p; r:yv%hv; :avg 2f*(r-log r)-1f];
  t1:((0f|yv) xexp 2f-p)%((1f-p)*2f-p);
  t2:(hv xexp 2f-p)%(2f-p);
  t3:(yv*hv xexp 1f-p)%(1f-p);
  avg 2f*((t1+t2)-t3)
 };

/ ---------------------------------------------------------------------------
/ Public 25 .fcm.* loss functions
/ ---------------------------------------------------------------------------
.fcm.mae:{[y;yhat] .fcm._apply2[.fcm._maev;y;yhat]};
.fcm.mse:{[y;yhat] .fcm._apply2[.fcm._msev;y;yhat]};
.fcm.rmse:{[y;yhat] .fcm._apply2[.fcm._rmsev;y;yhat]};
.fcm.bias:{[y;yhat] .fcm._apply2[.fcm._biasv;y;yhat]};
.fcm.cfe:{[y;yhat] .fcm._apply2[.fcm._cfev;y;yhat]};
.fcm.pis:{[y;yhat] .fcm._apply2[.fcm._pisv;y;yhat]};
.fcm.spis:{[y;yhat;ytrain] .fcm._apply_tr[.fcm._spisv;y;yhat;ytrain]};

.fcm.linex:{[y;yhat;a]
  av:.fcm._check_scalar[a;"a"];
  .fc.validate[(abs av)>1e-8; "linex parameter a must be non-zero"];
  .fcm._apply2[.fcm._linexv av;y;yhat]
 };

.fcm.mape:{[y;yhat] .fcm._apply2[.fcm._mapev;y;yhat]};
.fcm.smape:{[y;yhat] .fcm._apply2[.fcm._smapev;y;yhat]};
.fcm.nd:{[y;yhat] .fcm._apply2[.fcm._ndv;y;yhat]};
.fcm.wape:{[y;yhat] .fcm.nd[y;yhat]};

.fcm.mase:{[y;yhat;ytrain;m]
  mv:.fcm._check_m m;
  .fcm._apply_tr[.fcm._masev mv;y;yhat;ytrain]
 };

.fcm.rmae:{[y;yhat;ybase] .fcm._apply3[.fcm._rmaev;y;yhat;ybase;"yhat";"ybase"]};

.fcm.msse:{[y;yhat;ytrain;m]
  mv:.fcm._check_m m;
  .fcm._apply_tr[.fcm._mssev mv;y;yhat;ytrain]
 };

.fcm.rmsse:{[y;yhat;ytrain;m]
  mv:.fcm._check_m m;
  .fcm._apply_tr[.fcm._rmssev mv;y;yhat;ytrain]
 };

.fcm.quantile_loss:{[y;yq;q]
  qv:.fcm._check_q q;
  .fcm._apply2[.fcm._qlv qv;y;yq]
 };

.fcm.scaled_quantile_loss:{[y;yq;q;ytrain;m]
  qv:.fcm._check_q q;
  mv:.fcm._check_m m;
  .fcm._apply_tr[.fcm._sqlv[qv;mv];y;yq;ytrain]
 };

.fcm.mqloss:{[y;YQ;qs] .fcm._apply_mq[.fcm._mqlv;y;YQ;qs]};

.fcm.scaled_mqloss:{[y;YQ;qs;ytrain;m]
  mv:.fcm._check_m m;
  ky:.fcm._as_kind[y;"y"];
  pq:.fcm._check_yq[ky 0;ky 1;YQ;qs];
  tv:.fcm._check_train[ky 0;ky 1;ytrain];
  qsf:pq 0; yqs:pq 1;
  if[`vec~ky 0; :.fcm._smqlv[qsf;mv;ky 1;yqs;tv]];
  ycols:flip ky 1;
  qcols:flip each yqs;
  tcols:flip tv;
  `float${[qsf;mv;ycols;qcols;tcols;i]
    .fcm._smqlv[qsf;mv;ycols i;qcols[;i];tcols i]
   }[qsf;mv;ycols;qcols;tcols] each til count ycols
 };

.fcm.scaled_crps:{[y;YQ;qs] .fcm._apply_mq[.fcm._scrpsv;y;YQ;qs]};
.fcm.coverage:{[y;lo;hi] .fcm._apply3[.fcm._covv;y;lo;hi;"lo";"hi"]};
.fcm.calibration:{[y;yq] .fcm._apply2[.fcm._calv;y;yq]};

.fcm.winkler:{[y;lo;hi;level]
  lv:.fcm._check_level level;
  .fcm._apply3[.fcm._winkv lv;y;lo;hi;"lo";"hi"]
 };

.fcm.tweedie_deviance:{[y;yhat;p]
  pv:.fcm._check_scalar[p;"p"];
  .fc.validate[pv>=0f; "tweedie_deviance power p must be non-negative"];
  .fcm._apply2[.fcm._tweediev pv;y;yhat]
 };

/ ---------------------------------------------------------------------------
/ .fc.evaluate — utilsforecast.evaluation.evaluate driver
/ ---------------------------------------------------------------------------
.fc._EVAL_OPTS:`models`train`level`agg`weights`id_col`time_col`target_col`cutoff_col`seasonality`baseline`a`p;
.fc._EVAL_POINT:`mae`mse`rmse`bias`cfe`pis`mape`smape`nd`wape;
.fc._EVAL_TRAIN_M:`mase`msse`rmsse`scaled_quantile_loss`scaled_mqloss;
.fc._EVAL_TRAIN:`spis`mase`msse`rmsse`scaled_quantile_loss`scaled_mqloss;
.fc._EVAL_LVL_Q:`quantile_loss`scaled_quantile_loss`calibration;
.fc._EVAL_LVL_MQ:`mqloss`scaled_mqloss`scaled_crps;
.fc._EVAL_LVL_INT:`coverage`winkler;
.fc._EVAL_ALL:`mae`mse`rmse`bias`cfe`pis`spis`linex`mape`smape`nd`wape`mase`rmae`msse`rmsse`quantile_loss`scaled_quantile_loss`mqloss`scaled_mqloss`scaled_crps`coverage`calibration`winkler`tweedie_deviance;
.fc._EVAL_SPEC_KEYS:`name`seasonality`baseline`a`p`fn`alias;

.fc._is_interval_col:{[c]
  s:string c;
  lo:ss[s;"_lo_"]; hi:ss[s;"_hi_"];
  pl:$[count lo; last lo; -1];
  ph:$[count hi; last hi; -1];
  p:pl|ph;
  if[p>0; :.fc._is_level (p+4)_s];
  0b
 };

.fc._eval_levels:{[lvl]
  .fc.validate[abs[type lvl] in 5 6 7 8 9h; "level must be numeric"];
  lv:$[0>type lvl; enlist `float$lvl; `float$lvl];
  .fc.validate[0<count lv; "level must be non-empty"];
  .fc.validate[not any null lv; "level must not contain nulls"];
  .fc.validate[all (lv>0f) and (100f-lv)>0f; "level values must be in (0, 100)"];
  distinct lv
 };

.fc._dset:{[d;k;v] (key[d],k)!(value[d],enlist v)};

.fc._eval_norm_metric:{[m;o]
  if[-11h=type m;
    .fc.validate[m in .fc._EVAL_ALL; "unknown metric: ",string m];
    d:(enlist `name)!enlist m;
    if[(m in .fc._EVAL_TRAIN_M) and `seasonality in key o; d:.fc._dset[d;`seasonality;o`seasonality]];
    if[(m~`rmae) and `baseline in key o; d:.fc._dset[d;`baseline;o`baseline]];
    if[(m~`linex) and `a in key o; d:.fc._dset[d;`a;o`a]];
    if[(m~`tweedie_deviance) and `p in key o; d:.fc._dset[d;`p;o`p]];
    :d];
  .fc.validate[99h=type m; "each metric must be a symbol or specification dictionary"];
  ks:key m;
  .fc.validate[11h=type ks; "metric spec keys must be symbols"];
  bad:ks where not ks in .fc._EVAL_SPEC_KEYS;
  .fc.validate[0=count bad; "unknown metric spec key: ",", " sv string bad];
  .fc.validate[`name in ks; "metric spec missing `name"];
  nm:m`name;
  .fc.validate[$[-11h=type nm; not null nm; 0b]; "metric name must be a symbol atom"];
  if[`alias in ks;
    .fc.validate[$[-11h=type m`alias; not null m`alias; 0b]; "metric alias must be a symbol atom"]];
  if[`fn in ks;
    .fc.validate[.fc._is_callable m`fn; "metric fn must be callable"];
    :m];
  .fc.validate[nm in .fc._EVAL_ALL; "unknown metric: ",string nm];
  d:m;
  if[(nm in .fc._EVAL_TRAIN_M) and (not `seasonality in ks) and `seasonality in key o;
    d:.fc._dset[d;`seasonality;o`seasonality]];
  if[(nm~`rmae) and (not `baseline in ks) and `baseline in key o;
    d:.fc._dset[d;`baseline;o`baseline]];
  if[(nm~`linex) and (not `a in ks) and `a in key o;
    d:.fc._dset[d;`a;o`a]];
  if[(nm~`tweedie_deviance) and (not `p in ks) and `p in key o;
    d:.fc._dset[d;`p;o`p]];
  d
 };

.fc._eval_norm_metrics:{[metrics;o]
  ms:$[-11h=type metrics; enlist metrics;
       99h=type metrics; enlist metrics;
       (type metrics) in 0 11 98h; metrics;
       [.fc.validate[0b;"metrics must be a symbol, dict, or non-empty list"]; ()]];
  .fc.validate[0<count ms; "metrics must be non-empty"];
  .fc._eval_norm_metric[;o] each ms
 };

.fc._eval_groups:{[t;ic;cc;has_co]
  if[not has_co;
    g:group t ic;
    uids:asc key g;
    :`ids`cos`ixs!(uids;0#0;g uids)];
  kt:flip `co`id!(t cc; t ic);
  g:group kt;
  uk:asc key g;
  `ids`cos`ixs!(uk`id; uk`co; g uk)
 };

.fc._eval_train_slices:{[tr;ic;tc;yc;grps;has_co]
  trs:(ic,tc) xasc tr;
  gtr:group trs ic;
  yv:`float$trs yc;
  uids:grps`ids;
  if[not has_co;
    :{[yv;gtr;u] yv gtr u}[yv;gtr] each uids];
  dv:trs tc; cosv:grps`cos;
  td:type dv; tco:type cosv;
  if[(td in 6 7h) and tco in 6 7h; dv:`long$dv; cosv:`long$cosv];
  if[(td in 12 14h) and tco in 12 14h; dv:`timestamp$dv; cosv:`timestamp$cosv];
  .fc.validate[(type dv)=type cosv; "cutoff column type does not match train time_col"];
  {[yv;dv;gtr;u;co]
    ix:gtr u;
    k:1+(dv ix) bin co;
    $[k<=0; 0#0f; k#yv ix]
   }[yv;dv;gtr]'[uids; cosv]
 };

.fc._eval_mk_tbl:{[ctx;mlbl;vals]
  grps:ctx`grps; n:count grps`ixs;
  base:$[ctx`has_co;
    (ctx`ic;ctx`cc;`metric)!(grps`ids;grps`cos;n#mlbl);
    (ctx`ic;`metric)!(grps`ids;n#mlbl)];
  flip base,vals
 };

.fc._eval_rows:{[ctx;lbl;fn]
  t:ctx`t; yc:ctx`yc; ixs:(ctx`grps)`ixs; tr:ctx`tr_s;
  vals:(ctx`models)!{[fn;t;yc;ixs;tr;m]
    `float${[fn;t;yc;m;ix;yt] fn[(t yc) ix; (t m) ix; yt]}[fn;t;yc;m]'[ixs;tr]
   }[fn;t;yc;ixs;tr] each ctx`models;
  .fc._eval_mk_tbl[ctx;lbl;vals]
 };

.fc._eval_run_q:{[ctx;nm;lbl;mv;lv]
  ql:(100f-lv)%200f; qh:1f-ql; ls:.fc._lvl_str lv;
  {[ctx;nm;lbl;mv;ls;q;sd]
    t:ctx`t; yc:ctx`yc; ixs:(ctx`grps)`ixs; tr:ctx`tr_s;
    fn:$[nm~`quantile_loss; {[q;y;yh;yt] .fcm.quantile_loss[y;yh;q]} q;
         nm~`scaled_quantile_loss; {[q;mv;y;yh;yt] $[0=count yt; 0n; .fcm.scaled_quantile_loss[y;yh;q;yt;mv]]}[q;mv];
         {[y;yh;yt] .fcm.calibration[y;yh]}];
    vals:(ctx`models)!{[fn;t;yc;ixs;tr;sd;ls;m]
      pc:`$(string m),sd,ls;
      `float${[fn;t;yc;pc;ix;yt] fn[(t yc) ix; (t pc) ix; yt]}[fn;t;yc;pc]'[ixs;tr]
     }[fn;t;yc;ixs;tr;sd;ls] each ctx`models;
    .fc._eval_mk_tbl[ctx;`$(string lbl),"_q",.fc._fmt_sig15 q;vals]
   }[ctx;nm;lbl;mv;ls]'[(ql;qh);("_lo_";"_hi_")]
 };

.fc._eval_run_mq:{[ctx;nm;lbl;mv]
  sl:asc ctx`lvls;
  qs:(reverse (100f-sl)%200f),1f-(100f-sl)%200f;
  sds:("_lo_",/:.fc._lvl_str each reverse sl),"_hi_",/:.fc._lvl_str each sl;
  fn:$[nm~`mqloss; {[qs;y;yqs;yt] .fcm.mqloss[y;yqs;qs]} qs;
       nm~`scaled_mqloss; {[qs;mv;y;yqs;yt] $[0=count yt; 0n; .fcm.scaled_mqloss[y;yqs;qs;yt;mv]]}[qs;mv];
       {[qs;y;yqs;yt] (2f*(.fcm.mqloss[y;yqs;qs])*`float$count y)%(sum abs y)+.fcm._EPS} qs];
  t:ctx`t; yc:ctx`yc; ixs:(ctx`grps)`ixs; tr:ctx`tr_s;
  vals:(ctx`models)!{[fn;sds;t;yc;ixs;tr;m]
    pcs:`$((string m),/:sds);
    `float${[fn;t;yc;pcs;ix;yt]
      fn[(t yc) ix; {[t;ix;c] (t c) ix}[t;ix] each pcs; yt]
     }[fn;t;yc;pcs]'[ixs;tr]
   }[fn;sds;t;yc;ixs;tr] each ctx`models;
  enlist .fc._eval_mk_tbl[ctx;lbl;vals]
 };

.fc._eval_run_int:{[ctx;nm;lbl;lv]
  ls:.fc._lvl_str lv; t:ctx`t; yc:ctx`yc; ixs:(ctx`grps)`ixs;
  fn:$[nm~`coverage; .fcm.coverage; {[lv;y;lo;hi] .fcm.winkler[y;lo;hi;lv]} lv];
  vals:(ctx`models)!{[fn;ls;t;yc;ixs;m]
    lc:`$(string m),"_lo_",ls; hc:`$(string m),"_hi_",ls;
    `float${[fn;t;yc;lc;hc;ix] fn[(t yc) ix; (t lc) ix; (t hc) ix]}[fn;t;yc;lc;hc] each ixs
   }[fn;ls;t;yc;ixs] each ctx`models;
  .fc._eval_mk_tbl[ctx;`$(string lbl),"_level",ls;vals]
 };

.fc._eval_run_prob:{[ctx;sp;lbl]
  nm:sp`name;
  if[nm in .fc._EVAL_LVL_Q;
    mv:$[nm~`scaled_quantile_loss;
      [.fc.validate[`seasonality in key sp; "scaled_quantile_loss requires seasonality"]; .fcm._check_m sp`seasonality]; 0N];
    :raze .fc._eval_run_q[ctx;nm;lbl;mv] each ctx`lvls];
  if[nm in .fc._EVAL_LVL_MQ;
    mv:$[nm~`scaled_mqloss;
      [.fc.validate[`seasonality in key sp; "scaled_mqloss requires seasonality"]; .fcm._check_m sp`seasonality]; 0N];
    :.fc._eval_run_mq[ctx;nm;lbl;mv]];
  .fc._eval_run_int[ctx;nm;lbl] each ctx`lvls
 };

.fc._eval_run_metric:{[ctx;sp]
  nm:sp`name;
  lbl:$[`alias in key sp; sp`alias; nm];
  if[`fn in key sp;
    f:sp`fn;
    :enlist .fc._eval_rows[ctx;lbl;{[f;y;yh;yt] f[y;yh]} f]];
  if[nm in .fc._EVAL_POINT;
    f:.fcm nm;
    :enlist .fc._eval_rows[ctx;lbl;{[f;y;yh;yt] f[y;yh]} f]];
  if[nm~`spis;
    :enlist .fc._eval_rows[ctx;lbl;{[y;yh;yt] $[0=count yt; 0n; .fcm.spis[y;yh;yt]]}]];
  if[nm in `mase`msse`rmsse;
    .fc.validate[`seasonality in key sp; (string nm)," requires seasonality"];
    mv:.fcm._check_m sp`seasonality;
    f:.fcm nm;
    :enlist .fc._eval_rows[ctx;lbl;{[f;mv;y;yh;yt] $[0=count yt; 0n; f[y;yh;yt;mv]]}[f;mv]]];
  if[nm~`linex;
    av:$[`a in key sp; sp`a; 1f];
    :enlist .fc._eval_rows[ctx;lbl;{[av;y;yh;yt] .fcm.linex[y;yh;av]} av]];
  if[nm~`tweedie_deviance;
    pv:$[`p in key sp; sp`p; 1.5];
    :enlist .fc._eval_rows[ctx;lbl;{[pv;y;yh;yt] .fcm.tweedie_deviance[y;yh;pv]} pv]];
  if[nm~`rmae;
    .fc.validate[`baseline in key sp; "rmae requires baseline"];
    bc:sp`baseline;
    .fc.validate[$[-11h=type bc; bc in cols ctx`t; 0b]; "rmae baseline column missing: ",string bc];
    rlbl:$[`alias in key sp; sp`alias; `$(string nm),"_",string bc];
    t:ctx`t; yc:ctx`yc; ixs:(ctx`grps)`ixs;
    vals:(ctx`models)!{[t;yc;bc;ixs;m]
      `float${[t;yc;bc;m;ix] .fcm.rmae[(t yc) ix; (t m) ix; (t bc) ix]}[t;yc;bc;m] each ixs
     }[t;yc;bc;ixs] each ctx`models;
    :enlist .fc._eval_mk_tbl[ctx;rlbl;vals]];
  .fc._eval_run_prob[ctx;sp;lbl]
 };

.fc._eval_agg_vec:{[af;v]
  vv:v where not null v;
  if[-11h=type af;
    if[af in `mean`avg; :$[count vv; avg vv; 0n]];
    if[af in `median`med; :$[count vv; med vv; 0n]];
    if[af~`sum; :$[count vv; sum vv; 0f]];
    if[af~`min; :$[count vv; min vv; 0n]];
    if[af~`max; :$[count vv; max vv; 0n]]];
  `float$af vv
 };

.fc._eval_weights:{[ctx;w]
  t:ctx`t; ic:ctx`ic; yc:ctx`yc; cc:ctx`cc; has_co:ctx`has_co;
  if[`auto~w;
    grps:ctx`grps;
    wv:`float${[y;ix] sum y ix}[t yc] each grps`ixs;
    .fc.validate[all (not null wv) and not wv in (-0w;0w); "weights must contain only finite values"];
    :flip $[has_co; (cc;ic;`weight)!(grps`cos;grps`ids;wv); (ic;`weight)!(grps`ids;wv)]];
  .fc.validate[98h=type w; "weights must be `auto or an unkeyed table"];
  .fc.validate[`weight in cols w; "weights table must contain `weight column"];
  .fc.validate[ic in cols w; "weights table missing id_col: ",string ic];
  w_has_co:cc in cols w;
  if[w_has_co; .fc.validate[has_co; "weights contains cutoff_col but input table does not"]];
  jcols:$[w_has_co; (cc;ic); enlist ic];
  ks:flip jcols!(w each jcols);
  .fc.validate[(count ks)=count distinct ks; "weights contains duplicate entries"];
  wv:`float$w`weight;
  .fc.validate[all (not null wv) and not wv in (-0w;0w); "weights must contain only finite values"];
  flip (jcols,`weight)!(w each jcols),enlist wv
 };

.fc._eval_weighted_agg:{[ctx;res;w]
  ic:ctx`ic; cc:ctx`cc; has_co:ctx`has_co;
  wt:.fc._eval_weights[ctx;w];
  w_has_co:cc in cols wt;
  rkeys:$[w_has_co; flip (cc;ic)!(res cc; res ic); res ic];
  wkeys:$[w_has_co; flip (cc;ic)!(wt cc; wt ic); wt ic];
  pos:wkeys?rkeys;
  .fc.validate[all pos<count wt; "weights is missing entries for some evaluation rows"];
  rw:(wt`weight) pos;
  gcols:$[has_co; (cc;`metric); enlist `metric];
  g:group flip gcols!(res each gcols);
  ug:asc key g;
  gixs:g ug;
  mvals:(ctx`models)!{[res;rw;gixs;m]
    mv:res m;
    `float${[mv;rw;ix]
      v:mv ix; wv:rw ix; ok:where not null v;
      if[0=count ok; :0n];
      sw:sum wv ok;
      .fc.validate[not 0f=sw; "sum of weights for non-missing metric values must be non-zero"];
      (wv ok) wavg v ok
     }[mv;rw] each gixs
   }[res;rw;gixs] each ctx`models;
  flip (gcols!ug each gcols),mvals
 };

.fc._eval_agg:{[ctx;res;o]
  af:o`agg;
  if[af~`weighted_mean; :.fc._eval_weighted_agg[ctx;res;o`weights]];
  ok_sym:$[-11h=type af; af in `mean`avg`median`med`sum`min`max; 0b];
  .fc.validate[ok_sym or .fc._is_callable af; "unknown agg: ",-3!af];
  gcols:$[ctx`has_co; (ctx`cc;`metric); enlist `metric];
  g:group flip gcols!(res each gcols);
  ug:key g;
  gixs:value g;
  mvals:(ctx`models)!{[af;res;gixs;m]
    mv:res m;
    `float${[af;mv;ix] .fc._eval_agg_vec[af;mv ix]}[af;mv] each gixs
   }[af;res;gixs] each ctx`models;
  flip (gcols!ug each gcols),mvals
 };

.fc._eval_setup:{[t;metrics;opts]
  o:.fc._opts[opts;.fc._EVAL_OPTS];
  ic:$[`id_col in key o; o`id_col; `id];
  tc:$[`time_col in key o; o`time_col; `ds];
  yc:$[`target_col in key o; o`target_col; `y];
  cc:$[`cutoff_col in key o; o`cutoff_col; `cutoff];
  t:.fc._unenum_id[t; ic];
  .fc._check_table[t;ic;tc];
  .fc.validate[$[-11h=type yc; yc in cols t; 0b]; "missing target_col: ",string yc];
  .fc.validate[(type t yc) in .fcm._NUM_VEC; "target column must be numeric"];
  .fc.validate[-11h=type cc; "cutoff_col must be a symbol atom"];
  has_co:cc in cols t;
  if[has_co;
    .fc.validate[((type t cc) in .fc._TIME_TYPES) and not any null t cc;
      "cutoff column must be non-null temporal or integer"]];
  models:$[`models in key o;
    .fc._norm_syms[o`models;"models"];
    (cols t) where not ((cols t) in (ic;tc;yc;cc)) or .fc._is_interval_col each cols t];
  .fc.validate[0<count models; "no model columns to evaluate"];
  .fc.validate[all models in cols t; "missing model column(s)"];
  .fc.validate[all {(type x) in .fcm._NUM_VEC} each t each models; "model columns must be numeric"];
  specs:.fc._eval_norm_metrics[metrics;o];
  `t`o`ic`tc`yc`cc`has_co`models`specs!(t;o;ic;tc;yc;cc;has_co;models;specs)
 };

.fc._eval_check_lvls:{[t;o;models;specs]
  need_lvl:any {[s] (not `fn in key s) and (s`name) in .fc._EVAL_LVL_Q,.fc._EVAL_LVL_MQ,.fc._EVAL_LVL_INT} each specs;
  lvls:0#0f;
  if[`level in key o;
    lvls:.fc._eval_levels o`level;
    req:raze {[models;lv]
      ls:.fc._lvl_str lv;
      raze {[ls;m] (`$(string m),"_lo_",ls; `$(string m),"_hi_",ls)}[ls] each models
     }[models] each lvls;
    miss:req where not req in cols t;
    .fc.validate[0=count miss; "missing interval columns for level: ",", " sv string miss]];
  if[need_lvl; .fc.validate[0<count lvls; "quantile/interval metrics require level"]];
  lvls
 };

.fc._eval_check_train:{[t;o;cfg;grps]
  need_tr:any {[s] (not `fn in key s) and (s`name) in .fc._EVAL_TRAIN} each cfg`specs;
  if[not need_tr; :(count grps`ixs)#enlist 0#0f];
  .fc.validate[`train in key o; "scaled metrics require train"];
  ic:cfg`ic; tc:cfg`tc; yc:cfg`yc;
  tr:.fc._unenum_id[o`train; ic];
  .fc._check_table[tr;ic;tc];
  .fc.validate[yc in cols tr; "train missing target_col: ",string yc];
  .fc.validate[(type tr yc) in .fcm._NUM_VEC; "train target column must be numeric"];
  miss_id:(distinct t ic) except distinct tr ic;
  .fc.validate[0=count miss_id; "series missing from train: ",", " sv string miss_id];
  .fc._eval_train_slices[tr;ic;tc;yc;grps;cfg`has_co]
 };

.fc.evaluate:{[t;metrics;opts]
  cfg:.fc._eval_setup[t;metrics;opts];
  t:cfg`t;
  o:cfg`o;
  has_agg:$[`agg in key o; $[(::)~o`agg; 0b; -11h=type o`agg; not null o`agg; 1b]; 0b];
  has_w:(`weights in key o) and not (::)~o`weights;
  if[has_w; .fc.validate[has_agg and (o`agg)~`weighted_mean; "weights requires agg:`weighted_mean"]];
  if[has_agg and (o`agg)~`weighted_mean; .fc.validate[has_w; "agg:`weighted_mean requires weights"]];
  lvls:.fc._eval_check_lvls[t;o;cfg`models;cfg`specs];
  grps:.fc._eval_groups[t;cfg`ic;cfg`cc;cfg`has_co];
  tr_s:.fc._eval_check_train[t;o;cfg;grps];
  ctx:`t`ic`cc`yc`has_co`models`lvls`grps`tr_s!(t;cfg`ic;cfg`cc;cfg`yc;cfg`has_co;cfg`models;lvls;grps;tr_s);
  tbls:raze .fc._eval_run_metric[ctx] each cfg`specs;
  res:(,) over tbls;
  if[has_agg; :.fc._eval_agg[ctx;res;o]];
  res
 };
