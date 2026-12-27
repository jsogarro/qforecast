/ preprocess.q — Forecaster spec, date features, and training-table preprocessing (.mlf)

.mlf._DATE_FEATS:.fc._TIME_FEATS,`day_of_week`day_of_year`daysinmonth;

/ ---------------------------------------------------------------------------
/ Date feature normalization and evaluation
/ ---------------------------------------------------------------------------
.mlf._norm_date_features:{[features]
  if[(::)~features; :()];
  if[99h=type features;
    ks:key features; fns:value features;
    .fc.validate[(11h=type ks) and (not any null ks) and all .fc._is_callable each fns;
      "date_features dict must map non-null symbols to callables"];
    if[0=count ks; :()];
    :{[k;v] (`fn; k; v)}'[ks; fns]];
  raw:$[-11h=type features; enlist features;
        (type features) in 0 11h; features;
        [.fc.validate[0b; "date_features must be a symbol, list, or dictionary"]; ()]];
  if[0=count raw; :()];
  parsed:{[item]
    if[-11h=type item;
      .fc.validate[item in .mlf._DATE_FEATS; "unknown date feature: ",string item];
      :(`builtin; item; (::))];
    if[(0h=type item) and (2=count item) and (-11h=type item 0) and (not null item 0) and .fc._is_callable item 1;
      :(`fn; item 0; item 1)];
    .fc.validate[0b; "each date feature must be a known symbol or (`name; fn) pair"];
    ()
   } each raw;
  dedup:(); seen:0#`;
  i:0;
  while[i<count parsed;
    it:parsed i; nm:it 1;
    if[not nm in seen; seen,:nm; dedup,:enlist it];
    i+:1];
  dedup
 };

.mlf._eval_date_feat:{[u;feat]
  if[feat~`day_of_week; :.fc._eval_builtin_tf[u; `dayofweek]];
  if[feat~`day_of_year; :.fc._eval_builtin_tf[u; `dayofyear]];
  if[feat~`daysinmonth;
    .fc.validate[(type u) in 12 13 14h; "date feature daysinmonth requires date, month, or timestamp ds"];
    m:`month$`date$u;
    :`long$(`date$m+1i)-`date$m];
  .fc._eval_builtin_tf[u; feat]
 };

.mlf._eval_date_specs:{[ds;specs]
  .fc.validate[(type ds) in .fc._TIME_TYPES; "ds must be a temporal or integer vector"];
  .fc.validate[not any null ds; "ds must not contain nulls"];
  if[0=count specs; :(0#`)!()];
  cnames:{x 1} each specs;
  if[0=count ds;
    fvals:{[ds;sp]
      if[`builtin~sp 0;
        .mlf._eval_date_feat[ds; sp 1];
        :0#0];
      (sp 2) ds
     }[ds] each specs;
    :cnames!fvals];
  u:distinct ds;
  pos:u?ds;
  fvals:{[u;pos;sp]
    v:$[`builtin~sp 0; .mlf._eval_date_feat[u; sp 1]; (sp 2) u];
    .fc.validate[(count v)=count u; "custom date feature returned wrong length"];
    v pos
   }[u;pos] each specs;
  cnames!fvals
 };

.mlf._date_features:{[ds;features]
  specs:.mlf._norm_date_features features;
  .mlf._eval_date_specs[ds; specs]
 };

/ ---------------------------------------------------------------------------
/ Forecaster spec normalization and constructor
/ ---------------------------------------------------------------------------
.mlf._norm_lags:{[lags]
  if[(::)~lags; :0#0];
  tl:type lags;
  if[(tl in 0 6 7h) and 0=count lags; :0#0];
  ls:$[tl in -6 -7h; enlist `long$lags;
       tl in 6 7h; `long$lags;
       [.fc.validate[0b; "lags must be a positive integer or list of positive integers"]; 0#0]];
  .fc.validate[(not any null ls) and all ls>0; "lags must contain positive integers without nulls"];
  distinct ls
 };

.mlf._norm_lt_list:{[v]
  tv:type v;
  if[99h=tv; :enlist .mlf._check_spec[v; "lag_transform"]];
  .fc.validate[(tv in 0 98h) and 0<count v; "lag_transforms values must be non-empty lag transform spec(s)"];
  .mlf._check_spec[; "lag_transform"] each v
 };

.mlf._norm_lag_transforms:{[lt]
  if[(::)~lt; :(0#0)!()];
  .fc.validate[99h=type lt; "lag_transforms must be a dictionary mapping lag -> transform spec(s)"];
  if[0=count lt; :(0#0)!()];
  ks:key lt;
  .fc.validate[((type ks) in 6 7h) and (not any null ks) and all ks>0;
    "lag_transforms keys must be positive integers"];
  lk:`long$ks;
  vals:{[lt;k] .mlf._norm_lt_list lt k}[lt] each ks;
  lk!vals
 };

.mlf._norm_static_opt:{[sf]
  if[(::)~sf; :(::)];
  ts:type sf;
  if[(ts in 0 11h) and 0=count sf; :0#`];
  cs:.fc._norm_syms[sf; "static_features"];
  .fc.validate[not any null cs; "static_features must not contain nulls"];
  distinct cs
 };

.mlf._norm_target_tfms:{[tt]
  if[(::)~tt; :()];
  if[(not 99h=type tt) and (not -11h=type tt) and 0=count tt; :()];
  .fc._norm_steps tt
 };

.mlf.forecaster:{[models;opts]
  m:$[(::)~models; (); models];
  .fc.validate[(type m) in 0 99h; "models must be a list or dictionary"];
  o:.fc._opts[opts; `freq`lags`lag_transforms`date_features`target_transforms`static_features`drop_auxiliary_columns];
  freq:$[`freq in key o; $[((::)~o`freq); (::); [.fc._check_freq o`freq; o`freq]]; (::)];
  lags:$[`lags in key o; .mlf._norm_lags o`lags; 0#0];
  lt:$[`lag_transforms in key o; .mlf._norm_lag_transforms o`lag_transforms; (0#0)!()];
  df:$[`date_features in key o; .mlf._norm_date_features o`date_features; ()];
  tt:$[`target_transforms in key o; .mlf._norm_target_tfms o`target_transforms; ()];
  sf:$[`static_features in key o; .mlf._norm_static_opt o`static_features; (::)];
  drop_aux:.fc._opt_bool[o; `drop_auxiliary_columns; 1b];
  `models`freq`lags`lag_transforms`date_features`target_transforms`static_features`drop_auxiliary_columns!(
    m; freq; lags; lt; df; tt; sf; drop_aux)
 };

/ ---------------------------------------------------------------------------
/ Lag-task planning, partition column extraction, and leading-null handling
/ ---------------------------------------------------------------------------
.mlf._check_fc:{[fc]
  req:`models`freq`lags`lag_transforms`date_features`target_transforms`static_features`drop_auxiliary_columns;
  .fc.validate[(99h=type fc) and all req in key fc;
    "fc must be a forecaster dictionary from .mlf.forecaster"];
  fc
 };

.mlf._part_cols_spec:{[s]
  k:s`kind;
  if[k~`lookup_lag; :s`partition_by];
  if[k~`offset; :.mlf._part_cols_spec s`tfm];
  if[k~`combine; :distinct (.mlf._part_cols_spec s`tfm1),.mlf._part_cols_spec s`tfm2];
  0#`
 };

.mlf._update_samples:{[s;l]
  k:s`kind;
  if[k in `lag`lookup_lag; :l];
  if[k in `expanding_mean`expanding_std`expanding_min`expanding_max`ewm; :1];
  if[k in `rolling_mean`rolling_std`rolling_min`rolling_max`rolling_quantile;
    :l+(s`window_size)-1];
  if[k in `seasonal_rolling_mean`seasonal_rolling_std`seasonal_rolling_min`seasonal_rolling_max`seasonal_rolling_quantile;
    :(l-1)+(s`season_length)*s`window_size];
  if[k~`offset; :.mlf._update_samples[s`tfm; l+s`n]];
  if[k~`combine;
    u1:.mlf._update_samples[s`tfm1; l];
    u2:.mlf._update_samples[s`tfm2; l];
    :$[(null u1) or null u2; 0N; u1|u2]];
  0N
 };

.mlf._build_lag_tasks:{[fc]
  tasks:();
  seen:0#`;
  ls:fc`lags;
  i:0;
  while[i<count ls;
    sp:.mlf.lag[];
    l:ls i;
    nm:.mlf.feature_name[sp; l];
    if[not nm in seen; seen,:nm; tasks,:enlist (sp; l; nm)];
    i+:1];
  lt:fc`lag_transforms;
  lks:key lt;
  i:0;
  while[i<count lks;
    l:lks i;
    sps:lt l;
    j:0;
    while[j<count sps;
      sp:sps j;
      nm:.mlf.feature_name[sp; l];
      $[nm in seen;
        [pt:tasks seen?nm;
         .fc.validate[(-8!(sp; l))~(-8!(pt 0; pt 1));
           "distinct lag transforms share feature name: ",string nm]];
        [seen,:nm; tasks,:enlist (sp; l; nm)]];
      j+:1];
    i+:1];
  tasks
 };

/ Apply a lag transform skipping any leading 0n prefix (e.g. from Differences),
/ matching coreforecast's leading-NaN handling while preserving series length.
.mlf._apply_lag_tfm_lead:{[spec;lag;ctx]
  y:ctx`y;
  n:count y;
  fn:first where not null y;
  if[0~fn; :.mlf._apply_lag_tfm[spec; lag; ctx]];
  xdict:$[`X in key ctx; ctx`X; (0#`)!()];
  xks:key xdict;
  oks:(key ctx) except `y`X;
  if[null fn;
    ex:$[0=count xks; (0#`)!(); xks!{[xd;c] 0#xd c}[xdict] each xks];
    ectx:`y`X!(0#0f; ex);
    if[0<count oks; ectx:ectx,oks!{[ctx;c] v:ctx c; $[0<=type v; 0#v; v]}[ctx] each oks];
    r:.mlf._apply_lag_tfm[spec; lag; ectx];
    :`values`state`name!(n#0n; r`state; r`name)];
  tx:$[0=count xks; (0#`)!(); xks!{[xd;fn;c] fn _ xd c}[xdict;fn] each xks];
  tctx:`y`X!(fn _ y; tx);
  if[0<count oks; tctx:tctx,oks!{[ctx;fn;c] v:ctx c; $[(0<=type v) and (count v)=count ctx`y; fn _ v; v]}[ctx;fn] each oks];
  r:.mlf._apply_lag_tfm[spec; lag; tctx];
  `values`state`name!((fn#0n),r`values; r`state; r`name)
 };

/ ---------------------------------------------------------------------------
/ Preprocessing pipeline: .mlf._preprocess and .mlf.preprocess
/ ---------------------------------------------------------------------------
.mlf._preprocess:{[fc;t;opts]
  .mlf._check_fc fc;
  o:.fc._opts[opts; `dropna`keep_last_n`static_features`id_col`time_col`target_col`return_state];
  ic:$[`id_col in key o; o`id_col; `id];
  tc:$[`time_col in key o; o`time_col; `ds];
  yc:$[`target_col in key o; o`target_col; `y];
  dropna:.fc._opt_bool[o; `dropna; 1b];
  kln:$[`keep_last_n in key o;
    [kv:o`keep_last_n;
     $[(::)~kv; 0N;
       ((type kv) in -6 -7h) and null kv; 0N;
       .mlf._check_pos_int[kv; "keep_last_n"]]];
    0N];
  sf_opt:$[`static_features in key o;
    .mlf._norm_static_opt o`static_features;
    fc`static_features];

  .fc._check_table[t; ic; tc];
  .fc.validate[(-11h=type yc) and yc in cols t; "missing target_col: ",string yc];
  .fc.validate[(type t yc) in 5 6 7 8 9h; "target column must be numeric"];
  .fc.validate[not any null t yc; (string yc)," column contains null values"];
  .fc._check_no_dups[t ic; t tc];

  freq:$[(::)~fc`freq; .fc.freq_infer t tc; fc`freq];
  .fc._check_time_compat[type t tc; freq];

  nt:count t;
  t_cols:cols t;
  g:group t ic;
  uids:asc key g;
  ni:count uids;
  ds_col:t tc;
  ix_by_i:{[ds;ix] ix iasc ds ix}[ds_col] each g uids;
  ends:last each ix_by_i;
  last_ds:uids!ds_col ends;

  all_tasks:.mlf._build_lag_tasks fc;
  all_tnames:$[0=count all_tasks; 0#`; {x 2} each all_tasks];
  .fc.validate[not any all_tnames in (ic;tc;yc);
    "generated lag feature collides with id, time, or target column"];
  df_all_names:$[0=count fc`date_features; 0#`; {x 1} each fc`date_features];
  .fc.validate[not any df_all_names in (ic;tc;yc);
    "date feature collides with id, time, or target column"];
  tasks:all_tasks where not all_tnames in t_cols;
  pcols:$[0=count tasks; 0#`; distinct raze {.mlf._part_cols_spec x 0} each tasks];
  miss_p:pcols where not pcols in t_cols;
  .fc.validate[0=count miss_p; "missing partition column(s): ",", " sv string miss_p];

  / Apply target transforms left to right via core C7a
  tt_steps:fc`target_transforms;
  tf:(::);
  yt_all:`float$t yc;
  if[0<count tt_steps;
    tf:.fc.tfm_fit_transform[tt_steps; t; `id_col`time_col`target_col!(ic; tc; yc)];
    yt_all:`float$(tf`data) yc];

  / Validate static features (constancy across all observations of each series)
  sf_has_ic:$[(::)~sf_opt; 0b; ic in sf_opt];
  sf_cols:$[(::)~sf_opt;
    t_cols except ic,tc,yc,pcols;
    [miss_s:sf_opt where not sf_opt in t_cols;
     .fc.validate[0=count miss_s; "missing static feature(s): ",", " sv string miss_s];
     sf_opt except ic]];
  {[t;ix_by_i;c]
    v:t c;
    .fc.validate[all {[v;ix] 1>=count distinct v ix}[v] each ix_by_i;
      (string c)," is declared as a static feature but its values change over time"];
   }[t;ix_by_i] each sf_cols;
  st_cols:ic,sf_cols;
  static_tbl:flip st_cols!{[t;ends;c] (t c) ends}[t;ends] each st_cols;

  / Compute lag and lag-transform features per series with O(N*T*F) single scatter per column
  n_tasks:count tasks;
  task_names:$[0=n_tasks; 0#`; {x 2} each tasks];
  vals_by_i:enlist (::);
  st_list:enlist (::);
  i:0;
  while[i<ni;
    ix:ix_by_i i;
    xi:$[0=count pcols; (0#`)!(); pcols!{[t;ix;c] (t c) ix}[t;ix] each pcols];
    ctx_i:`y`X!(yt_all ix; xi);
    sv_i:enlist (::);
    nv_i:enlist (::);
    k:0;
    while[k<n_tasks;
      tk:tasks k;
      res:.mlf._apply_lag_tfm_lead[tk 0; tk 1; ctx_i];
      sv_i,:enlist res`state;
      nv_i,:enlist res`values;
      k+:1];
    if[0<n_tasks; vals_by_i,:enlist 1_nv_i];
    smap:$[0=n_tasks; (0#`)!(); task_names!(1_sv_i)];
    st_list,:enlist smap;
    i+:1];
  all_ix:raze ix_by_i;
  lag_cols:$[0=n_tasks; ();
    {[nt;all_ix;vlist] @[nt#0n; all_ix; :; raze vlist]}[nt;all_ix] each flip 1_vals_by_i];
  lag_states:uids!(1_st_list);

  / Row retention mask: drop null target rows always; drop null lag features when dropna=1b
  keep_rows:not null yt_all;
  if[dropna and 0<count lag_cols;
    k:0;
    while[k<count lag_cols;
      keep_rows:keep_rows and not null lag_cols k;
      k+:1]];
  dropped_ids:uids where not keep_rows ends;

  / Infer or apply keep_last_n to per-series history tail
  if[(null kln) and 0<n_tasks;
    us:{.mlf._update_samples[x 0; x 1]} each tasks;
    if[not any null us; kln:max us]];
  hist_vals:{[yt;kln;ix]
    yv:yt ix;
    $[null kln; yv; (neg kln) sublist yv]
   }[yt_all;kln] each ix_by_i;
  history:uids!hist_vals;

  / Build filtered output table preserving input row order and pre-existing columns
  keep_ix:where keep_rows;
  base_vals:{[t;yt;yc;keep_ix;c]
    $[c~yc; yt keep_ix; (t c) keep_ix]
   }[t;yt_all;yc;keep_ix] each t_cols;
  out_cols:t_cols,task_names;
  out_vals:base_vals,{[keep_ix;v] v keep_ix}[keep_ix] each lag_cols;

  / Append date features not already present in output table
  df_specs:fc`date_features;
  if[0<count df_specs;
    df_specs:df_specs where not ({x 1} each df_specs) in out_cols;
    if[0<count df_specs;
      df_map:.mlf._eval_date_specs[ds_col keep_ix; df_specs];
      out_cols,:key df_map;
      out_vals,:value df_map]];
  out_tbl:flip out_cols!out_vals;

  / Canonical feature column ordering (mlforecast features_order_)
  to_drop:$[sf_has_ic; tc,yc; ic,tc,yc];
  f_order:distinct (t_cols except to_drop),(task_names except t_cols),(df_all_names except t_cols);
  if[fc`drop_auxiliary_columns; f_order:f_order except pcols];

  `data`features`static_features`target_tf`lag_states`history`ids`last_ds`keep_last_n`dropped_ids`id_col`time_col`target_col!(
    out_tbl; f_order; static_tbl; tf; lag_states; history; uids; last_ds; kln; dropped_ids; ic; tc; yc)
 };

.mlf.preprocess:{[fc;t;opts]
  o:.fc._opts[opts; `dropna`keep_last_n`static_features`id_col`time_col`target_col`return_state];
  res:.mlf._preprocess[fc; t; o];
  $[.fc._opt_bool[o; `return_state; 0b]; res; res`data]
 };
