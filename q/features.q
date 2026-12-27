/ features.q — Exogenous feature engineering (fourier, trend, time_features, future_exog_to_historic, features)

.fc._TIME_FEATS:`year`month`day`dayofweek`weekday`dayofyear`quarter`week`weekofyear`hour`minute`second`is_month_start`is_month_end`is_quarter_start`is_quarter_end`is_year_start`is_year_end;

.fc._check_nonneg_h:{[h]
  .fc.validate[$[type[h] in -6 -7h; (not null h) and h>=0; 0b];
    "h must be a non-negative integer"];
  `long$h
 };

.fc._empty_future:{[t]
  flip `id`ds!(0#`; 0#first t`ds)
 };

/ Shared grid-slicing helper for .fc.fourier and .fc.trend:
/ Series i takes [N - n_i; N) from the shared (N + h) grid and future takes [N; N + h).
.fc._add_grid_features:{[t;freq;hl;cnames;cols_g;ix_by_i;sizes]
  ni:count sizes;
  max_n:max sizes;
  all_ix:raze ix_by_i;
  src_ix:raze {[mn;sz] (mn-sz)+til sz}[max_n] each sizes;
  nt:count t;
  hist_cols:{[nt;all_ix;src_ix;gv] @[nt#0f; all_ix; :; gv src_ix]}[nt;all_ix;src_ix] each cols_g;
  d_tr:(cols t)!value flip t;
  tr_tbl:flip d_tr,cnames!hist_cols;
  if[0=hl; :`df`future!(tr_tbl; .fc._empty_future t)];
  fut_base:.fc.future_frame[t; hl; (enlist `freq)!enlist freq];
  fut_ix:max_n+til hl;
  fut_cols:{[ni;fut_ix;gv] raze ni#enlist gv fut_ix}[ni;fut_ix] each cols_g;
  fut_tbl:flip (`id`ds,cnames)!(fut_base`id; fut_base`ds),fut_cols;
  `df`future!(tr_tbl; fut_tbl)
 };

.fc._sorted_groups:{[t]
  g:group t`id;
  uids:asc key g;
  ds:t`ds;
  {[ds;ix] ix iasc ds ix}[ds] each g uids
 };

.fc.fourier:{[t;freq;season_length;k;h]
  t:.fc._unenum_id[t; `id];
  .fc._check_table[t;`id;`ds];
  .fc._check_time_compat[type t`ds; freq];
  .fc._check_no_dups[t`id; t`ds];
  ml:.fc._pos_int[season_length;"season_length"];
  kl:.fc._pos_int[k;"k"];
  hl:.fc._check_nonneg_h h;
  ix_by_i:.fc._sorted_groups t;
  sizes:count each ix_by_i;
  n_grid:(max sizes)+hl;

  / Reproduce float32 intermediates (utilsforecast/feature_engineering.py:86-97)
  ang:`real$(2f*acos[-1f]*1f+til kl)%`float$ml;
  ts:`real$1+til n_grid;
  prod:ts*\:ang;
  smat:`float$`real$sin prod;
  cmat:`float$`real$cos prod;
  cols_g:flip smat,'cmat;
  ks:1+til kl;
  cnames:({`$"sin",string[x],"_",string y}[;ml] each ks),({`$"cos",string[x],"_",string y}[;ml] each ks);
  .fc._add_grid_features[t; freq; hl; cnames; cols_g; ix_by_i; sizes]
 };

.fc.trend:{[t;freq;h]
  t:.fc._unenum_id[t; `id];
  .fc._check_table[t;`id;`ds];
  .fc._check_time_compat[type t`ds; freq];
  .fc._check_no_dups[t`id; t`ds];
  hl:.fc._check_nonneg_h h;
  ix_by_i:.fc._sorted_groups t;
  sizes:count each ix_by_i;
  n_grid:(max sizes)+hl;
  gv:`float$`real$1+til n_grid;
  .fc._add_grid_features[t; freq; hl; enlist `trend; enlist gv; ix_by_i; sizes]
 };

/ ---------------------------------------------------------------------------
/ Calendar and timestamp features (.fc.time_features)
/ ---------------------------------------------------------------------------
.fc._iso_week:{[d]
  dow:`long$((`int$d)-2i) mod 7i;
  thu:d+`int$3-dow;
  iy:`year$thu;
  jan1:`date$`month$12i*iy-2000i;
  1+(`long$thu-jan1) div 7
 };

.fc._eval_builtin_tf:{[u;feat]
  tu:type u;
  .fc.validate[tu in 12 13 14 16 17 18 19h; "calendar time_features require temporal ds"];
  if[feat in `hour`minute`second;
    if[feat~`hour; :$[tu in 13 14h; (count u)#0; `long$`hh$u]];
    if[feat~`minute; :$[tu in 13 14h; (count u)#0; `long$`uu$u]];
    :$[tu in 13 14 17h; (count u)#0; `long$`ss$u]];
  .fc.validate[tu in 12 13 14h; "date feature ",string[feat]," requires date, month, or timestamp ds"];
  d:`date$u;
  if[feat~`year; :`long$`year$d];
  if[feat~`month; :`long$`mm$d];
  if[feat~`day; :`long$`dd$d];
  if[feat in `dayofweek`weekday; :`long$((`int$d)-2i) mod 7i];
  if[feat~`dayofyear; :1+`long$d-`date$`month$12i*(`year$d)-2000i];
  if[feat~`quarter; :`long$1i+((`mm$d)-1i) div 3i];
  if[feat in `week`weekofyear; :.fc._iso_week d];
  if[feat~`is_month_start; :`long$d=`date$`month$d];
  if[feat~`is_month_end; :`long$(d+1i)=`date$1i+`month$d];
  if[feat~`is_quarter_start; :`long$(d=`date$`month$d) and (`mm$d) in 1 4 7 10i];
  if[feat~`is_quarter_end; :`long$((d+1i)=`date$1i+`month$d) and (`mm$d) in 3 6 9 12i];
  if[feat~`is_year_start; :`long$(1i=`mm$d) and 1i=`dd$d];
  `long$(12i=`mm$d) and 31i=`dd$d
 };

.fc._norm_tf_specs:{[features]
  if[99h=type features;
    ks:key features; fns:value features;
    .fc.validate[(11h=type ks) and (0<count ks) and all .fc._is_callable each fns;
      "time_features dict must map symbols to callables"];
    :{[k;v] (`fn; k; v)}'[ks; fns]];
  raw:$[-11h=type features; enlist features;
        (type features) in 0 11h; features;
        [.fc.validate[0b; "features must be a symbol, list, or dictionary"]; ()]];
  .fc.validate[0<count raw; "features must be non-empty"];
  {[item]
    if[-11h=type item;
      .fc.validate[item in .fc._TIME_FEATS; "unknown time feature: ",string item];
      :(`builtin; item; (::))];
    if[(0h=type item) and (2=count item) and (-11h=type item 0) and .fc._is_callable item 1;
      :(`fn; item 0; item 1)];
    .fc.validate[0b; "each time feature must be a known symbol or (`name; fn) pair"];
    ()
   } each raw
 };

.fc._apply_tf_specs:{[tbl;specs]
  ds:tbl`ds;
  u:distinct ds;
  pos:u?ds;
  cnames:{x 1} each specs;
  fvals:{[u;pos;sp]
    v:$[`builtin~sp 0; .fc._eval_builtin_tf[u; sp 1]; (sp 2) u];
    .fc.validate[(count v)=count u; "custom time feature returned wrong length"];
    v pos
   }[u;pos] each specs;
  d:(cols tbl)!value flip tbl;
  flip d,cnames!fvals
 };

.fc.time_features:{[t;freq;features;h]
  t:.fc._unenum_id[t; `id];
  .fc._check_table[t;`id;`ds];
  .fc._check_time_compat[type t`ds; freq];
  hl:.fc._check_nonneg_h h;
  specs:.fc._norm_tf_specs features;
  tr_tbl:.fc._apply_tf_specs[t; specs];
  if[0=hl; :`df`future!(tr_tbl; .fc._empty_future t)];
  fut_base:.fc.future_frame[t; hl; (enlist `freq)!enlist freq];
  fut_tbl:.fc._apply_tf_specs[fut_base; specs];
  `df`future!(tr_tbl; fut_tbl)
 };

/ ---------------------------------------------------------------------------
/ .fc.future_exog_to_historic and .fc.features
/ ---------------------------------------------------------------------------
.fc._shift_ds_anchored:{[t;freq;hl]
  ds:t`ds;
  if[not (-11h=type freq) and (type ds) in 12 14h;
    :.fc.step[ds; freq; hl]];
  mult:.fc._CAL_MULT freq;
  ix_by_i:.fc._sorted_groups t;
  sh_list:{[ds;freq;hl;mult;ix]
    du:ds ix;
    d0:first du;
    mo:(`long$(`month$du)-`month$d0) div mult;
    $[du~.fc.step[d0; freq; mo]; .fc.step[d0; freq; mo+hl]; .fc.step[du; freq; hl]]
   }[ds;freq;hl;mult] each ix_by_i;
  @[ds; raze ix_by_i; :; raze sh_list]
 };

.fc.future_exog_to_historic:{[t;freq;features;h]
  t:.fc._unenum_id[t; `id];
  .fc._check_table[t;`id;`ds];
  .fc._check_time_compat[type t`ds; freq];
  if[(14h=type t`ds) and -16h=type freq;
    .fc.validate[0=(`long$freq) mod .fc._DAY_NS; "freq finer than date"]];
  .fc._check_no_dups[t`id; t`ds];
  hl:.fc._check_nonneg_h h;
  fs:.fc._norm_syms[features;"features"];
  .fc.validate[0<count fs; "features must be non-empty"];
  .fc.validate[not any fs in `id`ds; "features must not contain id or ds"];
  miss:fs where not fs in cols t;
  .fc.validate[0=count miss; "missing feature column(s): ",", " sv string miss];
  if[0=hl; :`df`future!(t; .fc._empty_future t)];

  sh_ds:.fc._shift_ds_anchored[t; freq; hl];
  fvals:{[t;c] v:t c; $[1h=type v; `float$v; v]}[t] each fs;
  sh_k:`id`ds xkey flip (`id`ds,fs)!(t`id; sh_ds),fvals;
  keep:(cols t) except fs;
  t_drop:flip keep!t each keep;
  tr_tbl:t_drop lj sh_k;
  fut_base:.fc.future_frame[t; hl; (enlist `freq)!enlist freq];
  fut_tbl:fut_base lj sh_k;
  `df`future!(tr_tbl; fut_tbl)
 };

.fc._fn_arity:{[f]
  tf:type f;
  if[100h=tf; :count (value f) 1];
  if[101h=tf; :1];
  if[104h=tf;
    pv:value f;
    f0:first pv;
    args:1_pv;
    a0:.fc._fn_arity f0;
    :(a0-count args)+sum (::)~/:args];
  2
 };

.fc._run_feat_step:{[t;hl;step]
  if[(not (::)~step) and .fc._is_callable step;
    ar:.fc._fn_arity step;
    .fc.validate[ar in 2 3; "callable feature step must take 2 ([t;h]) or 3 ([t;freq;h]) arguments"];
    r:$[ar=2; step[t; hl]; step[t; .fc.freq_infer t`ds; hl]];
    .fc.validate[$[99h=type r; all `df`future in key r; 0b];
      "callable feature step must return `df`future dictionary"];
    :r];
  if[step~`trend; :.fc.trend[t; .fc.freq_infer t`ds; hl]];
  .fc.validate[$[99h=type step; `step in key step; 0b];
    "each feature step must be a callable, `trend, or a step dictionary"];
  nm:step`step;
  freq:$[`freq in key step; step`freq; .fc.freq_infer t`ds];
  if[nm~`trend;
    .fc._opts[step; `step`freq];
    :.fc.trend[t; freq; hl]];
  if[nm~`fourier;
    .fc._opts[step; `step`freq`season_length`k];
    .fc.validate[all `season_length`k in key step; "fourier step requires season_length and k"];
    :.fc.fourier[t; freq; step`season_length; step`k; hl]];
  if[nm~`time_features;
    .fc._opts[step; `step`freq`features];
    .fc.validate[`features in key step; "time_features step requires features"];
    :.fc.time_features[t; freq; step`features; hl]];
  if[nm~`future_exog_to_historic;
    .fc._opts[step; `step`freq`features];
    .fc.validate[`features in key step; "future_exog_to_historic step requires features"];
    :.fc.future_exog_to_historic[t; freq; step`features; hl]];
  .fc.validate[0b; "unknown feature step: ",string nm];
  ()!()
 };

.fc.features:{[t;steps;h]
  t:.fc._unenum_id[t; `id];
  .fc._check_table[t;`id;`ds];
  hl:.fc._check_nonneg_h h;
  st_list:$[(.fc._is_callable steps) or (-11h=type steps) or 99h=type steps;
    enlist steps;
    ((type steps) in 0 11 98h) and 0<count steps; steps;
    [.fc.validate[0b; "steps must be a non-empty feature step or list of steps"]; ()]];
  r0:.fc._run_feat_step[t; hl; first st_list];
  acc_df:r0`df;
  acc_fut:r0`future;
  i:1;
  while[i<count st_list;
    ri:.fc._run_feat_step[acc_df; hl; st_list i];
    acc_df:ri`df;
    if[0<hl;
      rf:ri`future;
      .fc.validate[$[98h=type rf; (all `id`ds in cols rf) and (count rf)=count acc_fut; 0b];
        "feature step future table shape mismatch"];
      fcols:(cols rf) except `id`ds;
      if[0<count fcols;
        .fc._check_no_dups[rf`id; rf`ds];
        aligned:`id`ds xkey rf;
        lkp:flip `id`ds!(acc_fut`id; acc_fut`ds);
        got:aligned lkp;
        .fc.validate[all (key aligned) in lkp; "feature step future (id, ds) rows do not match future_frame"];
        d_fut:(cols acc_fut)!value flip acc_fut;
        acc_fut:flip d_fut,fcols!got each fcols]];
    i+:1];
  `df`future!(acc_df; acc_fut)
 };
