/ aggregate.q — Hierarchical aggregation and summing structure (.hts)

/ Compensated Neumaier summation for accurate float totals across wide hierarchies.
.hts._kahan:{[v]
  r:{[st;x]
    s:st 0; c:st 1; t:s+x;
    nc:c+$[(abs s)>=abs x; (s-t)+x; (x-t)+s];
    (t; nc)
   }/[(0f; 0f); v];
  (r 0)+r 1
 };

.hts._sum_vec:{[v]
  if[0=count v; :0f];
  if[(type v) in 1 5 6 7h; :`float$sum `long$v];
  .hts._kahan `float$v
 };

.hts._AGG_FNS:`sum`mean`min`max`median`first`last`count`std`var`prod!(
  .hts._sum_vec;
  avg;
  min;
  max;
  med;
  first;
  last;
  count;
  {[x] n:count x; $[1>=n; 0n; [d:x-avg x; sqrt (sum d*d)%n-1f]]};
  {[x] n:count x; $[1>=n; 0n; [d:x-avg x; (sum d*d)%n-1f]]};
  prd);

.hts._unenum_vec:{[v]
  $[(type v) within 20 76h; value v; v]
 };

.hts._check_no_nulls:{[t;cs;num_cs]
  {[t;num_cs;c]
    v:.hts._unenum_vec t c;
    tv:type v;
    if[tv in 1 4 5 6 7 8 9 10 11 12 13 14 16 17 18 19h;
      .fc.validate[not any null v; "column contains nulls: ",string c];
      if[c in num_cs;
        .fc.validate[not any 0w=abs `float$v; "column contains infinities: ",string c]];
      :()];
    if[0h=tv;
      .fc.validate[all {$[-10h=type x; not null x; 10h=type x; 0<count x; 0b]} each v;
        "column contains empty or null values: ",string c];
      :()];
    .fc.validate[0b; "unsupported column type: ",string c];
   }[t;num_cs] each cs;
 };

.hts._check_key_col:{[t;c]
  .fc.validate[c in cols t; "missing key column in table: ",string c];
  v:.hts._unenum_vec t c;
  tv:type v;
  ok:$[tv in 5 6 7 10 11h; 1b;
       0h=tv; all {$[-10h=type x; not null x; 10h=type x; 0<count x; 0b]} each v;
       0b];
  .fc.validate[ok; "key column must be symbol, string, or integer: ",string c];
 };

.hts._col_str:{[v]
  uv:.hts._unenum_vec v;
  tv:type uv;
  if[10h=tv; :enlist each uv];
  if[0h=tv; :{$[-10h=type x; enlist x; x]} each uv];
  string uv
 };

.hts._level_ids:{[t;lvl]
  if[1=count lvl;
    v:.hts._unenum_vec t first lvl;
    :$[11h=type v; v; `$.hts._col_str v]];
  `$ {"/" sv x} each flip .hts._col_str each t lvl
 };

.hts._norm_spec:{[spec]
  .fc.validate[(0h=type spec) and 0<count spec; "spec must be a non-empty list of column lists"];
  sp:{[lv]
    c:$[-11h=type lv; enlist lv;
        11h=type lv; lv;
        [.fc.validate[0b; "each spec level must be a symbol or symbol list"]; 0#`]];
    .fc.validate[0<count c; "spec level must be non-empty"];
    .fc.validate[not any null c; "spec level contains null column name"];
    .fc.validate[(count c)=count distinct c; "duplicate column in spec level"];
    c
   } each spec;
  lnames:{`$"/" sv string x} each sp;
  .fc.validate[(count lnames)=count distinct lnames; "duplicate level in spec"];
  all_cols:distinct raze sp;
  .fc.validate[all all_cols in last sp; "last level of spec must contain all hierarchy columns"];
  sp iasc count each sp
 };

.hts._norm_exog:{[t;ex]
  .fc.validate[99h=type ex; "exog_vars must be a dictionary"];
  if[0=count ex; :()];
  ks:key ex;
  .fc.validate[11h=type ks; "exog_vars keys must be column symbols"];
  .fc.validate[not any null ks; "exog_vars contains null key"];
  raze {[t;ex;k]
    .fc.validate[k in cols t; "missing exog_vars column: ",string k];
    .fc.validate[(type t k) in 1 5 6 7 8 9h; "exog_vars column must be numeric: ",string k];
    raw:ex k;
    aggs:$[-11h=type raw; enlist raw;
           11h=type raw; raw;
           [.fc.validate[0b; "exog_vars aggregations must be symbol or symbol list"]; 0#`]];
    .fc.validate[0<count aggs; "exog_vars aggregation list must be non-empty"];
    {[k;a]
      .fc.validate[a in key .hts._AGG_FNS; "unsupported exog_vars aggregation: ",string a];
      (`$(string k),"_",string a; k; a)
     }[k] each aggs
   }[t;ex] each ks
 };

.hts._agg_level:{[t;lvl;ic;tc;tcols;ex_specs]
  sids:.hts._level_ids[t;lvl];
  if[1<count lvl;
    raw_k:flip {[t;c] .hts._col_str t c}[t] each lvl;
    .fc.validate[(count distinct raw_k)=count distinct sids;
      "delimiter '/' collision in hierarchy level: ","/" sv string lvl]];
  ds:t tc;
  g:group flip `k`d!(sids; ds);
  klist:key g;
  idx_list:value g;
  uids:klist`k;
  uds:klist`d;
  ecols:$[0=count ex_specs; 0#`; ex_specs[;0]];
  out:flip (ic,tc,tcols,ecols)!(uids;uds),.hts._group_values[t;idx_list;tcols;ex_specs];
  (ic,tc) xasc out
 };

.hts._group_values:{[t;idx_list;tcols;ex_specs]
  tvals:{[t;idx_list;c]
    v:t c;
    {[v;ix] .hts._sum_vec v ix}[v] each idx_list
   }[t;idx_list] each tcols;
  evals:$[0=count ex_specs;
    ();
    {[t;idx_list;es]
      fn:.hts._AGG_FNS es 2;
      v:$[es[2] in `count`sum; t es 1; `float$t es 1];
      {[fn;v;ix] fn v ix}[fn;v] each idx_list
     }[t;idx_list] each ex_specs];
  tvals,evals
 };

.hts._target_cols:{[t;o]
  tcols:$[`target_cols in key o;
    .fc._norm_syms[o`target_cols; "target_cols"];
    enlist `y];
  .fc.validate[(0<count tcols) and (count tcols)=count distinct tcols; "target_cols must be non-empty unique symbols"];
  .fc.validate[not any null tcols; "target_cols contains null"];
  {[t;c]
    .fc.validate[c in cols t; "missing target column: ",string c];
    .fc.validate[(type t c) in 5 6 7 8 9h; "target column must be numeric: ",string c];
   }[t] each tcols;
  tcols
 };

.hts.aggregate:{[t;spec;opts]
  .fc.validate[$[98h=type t; 0<count t; 0b]; "t must be a non-empty unkeyed table"];
  o:.fc._opts[opts;`id_col`time_col`target_cols`exog_vars];
  ic:$[`id_col in key o; o`id_col; `id];
  tc:$[`time_col in key o; o`time_col; `ds];
  .fc.validate[$[-11h=type ic; not null ic; 0b]; "id_col must be a symbol atom"];
  .fc.validate[$[-11h=type tc; not null tc; 0b]; "time_col must be a symbol atom"];
  .fc.validate[tc in cols t; "missing time_col: ",string tc];
  .fc.validate[(type t tc) in .fc._TIME_TYPES; "time_col must be temporal or integer"];
  tcols:.hts._target_cols[t;o];
  sp:.hts._norm_spec spec;
  all_kcols:distinct raze sp;
  .hts._check_key_col[t] each all_kcols;
  ex_specs:$[`exog_vars in key o; .hts._norm_exog[t; o`exog_vars]; ()];
  ex_in:$[0=count ex_specs; 0#`; distinct ex_specs[;1]];
  out_cols:ic,tc,tcols,$[0=count ex_specs; 0#`; ex_specs[;0]];
  .fc.validate[(count out_cols)=count distinct out_cols; "duplicate output column names in aggregate"];
  used_cols:distinct all_kcols,tc,tcols,ex_in;
  .hts._check_no_nulls[t; used_cols; distinct tcols,ex_in];

  lnames:{`$"/" sv string x} each sp;
  ylevels:.hts._agg_level[t;;ic;tc;tcols;ex_specs] each sp;
  tag_vals:{[ic;yt] asc distinct yt ic}[ic] each ylevels;
  all_ids:raze tag_vals;
  .fc.validate[(count all_ids)=count distinct all_ids;
    "series ID collision across hierarchy levels"];
  tags:lnames!tag_vals;
  y_all:raze ylevels;

  bot_lvl:last sp;
  bot_ids:last tag_vals;
  b_row_ids:.hts._level_ids[t; bot_lvl];
  btbl:t b_row_ids?bot_ids;
  idx_levels:{[btbl;lvl;tids]
    lids:.hts._level_ids[btbl; lvl];
    g:group lids;
    g each tids
   }[btbl]'[sp; tag_vals];
  s:`ids`bottom`idx!(all_ids; bot_ids; raze idx_levels);
  `Y`S`tags!(y_all; s; tags)
 };

.hts._validate_s:{[s]
  .fc.validate[$[99h=type s; all `ids`bottom`idx in key s; 0b];
    "S must be a summing structure dictionary (`ids`bottom`idx)"];
  ids:s`ids; bot:s`bottom; ix:s`idx;
  .fc.validate[(11h=type ids) and (0<count ids) and (not any null ids) and (count ids)=count distinct ids;
    "S`ids must be non-empty distinct non-null symbols"];
  .fc.validate[(11h=type bot) and (0<count bot) and (not any null bot) and (count bot)=count distinct bot;
    "S`bottom must be non-empty distinct non-null symbols"];
  .fc.validate[(0h=type ix) and (count ix)=count ids; "S`idx length must match S`ids"];
  nb:count bot;
  ok:all {[nb;v]
    ((type v) in 6 7h) and (0<count v) and (not any null v) and (all (v>=0) and v<nb) and (count v)=count distinct v
   }[nb] each ix;
  .fc.validate[ok; "S`idx entries must be non-empty distinct indices in [0, count S`bottom)"];
  1b
 };

.hts._norm_s:{[s]
  .hts._validate_s s;
  `ids`bottom`idx!(s`ids; s`bottom; {`long$x} each s`idx)
 };

.hts.smatrix:{[s]
  sn:.hts._norm_s s;
  nb:count sn`bottom;
  {[nb;ix] @[nb#0f; ix; :; 1f]}[nb] each sn`idx
 };

.hts.from_dense:{[m;ids]
  .fc.validate[$[0h=type m; 0<count m; 0b]; "M must be a non-empty matrix"];
  ns:count m;
  .fc.validate[all (type each m) in 1 5 6 7 8 9h; "M rows must be numeric vectors"];
  nb:count first m;
  .fc.validate[(0<nb) and all nb=count each m; "M must be rectangular with positive column count"];
  .fc.validate[ns>=nb; "M must have at least as many rows as columns"];
  .fc.validate[(11h=type ids) and (ns=count ids) and (not any null ids) and ns=count distinct ids;
    "ids must be distinct non-null symbols matching M row count"];
  mf:{`float$x} each m;
  .fc.validate[all {not any null x} each mf; "M must not contain nulls"];
  .fc.validate[all {all (0f=x) or 0f=x-1f} each mf; "M entries must be 0 or 1"];
  ix:{where 0f=x-1f} each mf;
  .fc.validate[all 0<count each ix; "each row of M must contain at least one 1"];
  .fc.validate[((ns-nb)_ix)~enlist each til nb; "bottom block of M must be the identity matrix"];
  `ids`bottom`idx!(ids; (ns-nb)_ids; ix)
 };

.hts.is_strictly_hierarchical:{[s;tags]
  sn:.hts._norm_s s;
  .fc.validate[$[99h=type tags; (0<count tags) and (11h=type key tags) and not any null key tags; 0b];
    "tags must be a non-empty dictionary with non-null symbol keys"];
  sids:sn`ids;
  ix:sn`idx;
  nb:count sn`bottom;
  tvals:{[sids;v]
    svs:$[-11h=type v; enlist v;
          11h=type v; v;
          [.fc.validate[0b; "tags values must be symbol lists"]; 0#`]];
    .fc.validate[(0<count svs) and (not any null svs) and (count svs)=count distinct svs;
      "each tags level must contain distinct non-null symbols"];
    .fc.validate[all svs in sids; "tags contains unknown series id"];
    svs
   }[sids] each value tags;
  ridxs:{[sids;v] asc sids?v}[sids] each tvals;
  all_r:raze ridxs;
  if[not ((count all_r)=count sids) and (count distinct all_r)=count sids; :0b];
  ridxs:ridxs iasc flip (count each ridxs; min each ridxs);
  hiers:();
  k:0;
  while[k<count ridxs;
    lv:ridxs k;
    b_lists:ix lv;
    fb:raze b_lists;
    if[not ((count fb)=nb) and (count distinct fb)=nb; :0b];
    fm:raze {[m;c] c#m}'[til count lv; count each b_lists];
    hiers,:enlist @[nb#0N; fb; :; fm];
    k+:1];
  if[1=count ridxs; :1b];
  all {[hiers;ridxs;j]
    (count ridxs j+1)=count distinct flip hiers (j;j+1)
   }[hiers;ridxs] each til (count ridxs)-1
 };

.hts._apply_idx:{[ix;n_in;x]
  tx:type x;
  if[tx in 1 5 6 7 8 9h;
    .fc.validate[n_in=count x; "vector length mismatch"];
    :{[x;r] $[0=count r; 0f; .hts._sum_vec x r]}[x] each ix];
  if[0h=tx;
    .fc.validate[n_in=count x; "matrix row count mismatch"];
    .fc.validate[all (type each x) in 1 5 6 7 8 9h; "matrix rows must be numeric vectors"];
    h:count first x;
    .fc.validate[(0<h) and all h=count each x; "matrix must be rectangular with positive width"];
    xf:{`float$x} each x;
    :{[xf;h;r] $[0=count r; h#0f; 1=count r; xf first r; .hts._kahan each flip xf r]}[xf;h] each ix];
  .fc.validate[0b; "x must be a numeric vector or rectangular numeric matrix"];
  ()
 };

.hts._sum_up:{[s;x]
  sn:.hts._norm_s s;
  .hts._apply_idx[sn`idx; count sn`bottom; x]
 };

.hts._sum_down_t:{[s;x]
  sn:.hts._norm_s s;
  ix:sn`idx;
  nb:count sn`bottom;
  fb:raze ix;
  fr:raze {[i;c] c#i}'[til count ix; count each ix];
  g:group fb;
  pidx:{[g;fr;j] $[j in key g; fr g j; 0#0]}[g;fr] each til nb;
  .hts._apply_idx[pidx; count sn`ids; x]
 };
