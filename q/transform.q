/ transform.q — Invertible local and global target transforms and model pipeline

.fc._TFM_ALLOWED_SCALES:`iqr`mad;

/ ---------------------------------------------------------------------------
/ Step constructors
/ ---------------------------------------------------------------------------
.fc._opt_bool:{[o;k;def]
  if[not k in key o; :def];
  v:o k;
  .fc.validate[-1h=type v; (string k)," must be boolean"];
  v
 };

.fc.log:{[opts]
  .fc._opts[opts;0#`];
  `step`scope!(`log;`local)
 };

.fc.diff:{[lags]
  tl:type lags;
  ls:$[tl in -6 -7h; enlist `long$lags;
       tl in 6 7h; `long$lags;
       [.fc.validate[0b; "lags must be a positive integer or list of positive integers"]; 0#0]];
  .fc.validate[(0<count ls) and (not any null ls) and all ls>0;
    "lags must be a non-empty list of positive integers"];
  `step`scope`lags!(`diff;`local;ls)
 };

.fc.standard:{[opts]
  o:.fc._opts[opts;enlist `skipna];
  `step`scope`skipna!(`standard;`local;.fc._opt_bool[o;`skipna;0b])
 };

.fc.minmax:{[opts]
  o:.fc._opts[opts;enlist `skipna];
  `step`scope`skipna!(`minmax;`local;.fc._opt_bool[o;`skipna;0b])
 };

.fc.robust:{[opts]
  o:.fc._opts[opts;`scale`skipna];
  sc:$[`scale in key o; o`scale; `iqr];
  .fc.validate[$[-11h=type sc; sc in .fc._TFM_ALLOWED_SCALES; 0b];
    "scale must be `iqr or `mad"];
  `step`scope`scale`skipna!(`robust;`local;sc;.fc._opt_bool[o;`skipna;0b])
 };

.fc.global:{[fit;transform;inverse]
  .fc.validate[.fc._is_callable fit; "global fit must be callable"];
  .fc.validate[.fc._is_callable transform; "global transform must be callable"];
  .fc.validate[.fc._is_callable inverse; "global inverse must be callable"];
  `step`scope`fit`transform`inverse!(`global;`global;fit;transform;inverse)
 };

.fc._norm_step:{[s]
  if[-11h=type s;
    if[s~`log; :.fc.log[()!()]];
    if[s~`standard; :.fc.standard[()!()]];
    if[s~`minmax; :.fc.minmax[()!()]];
    if[s~`robust; :.fc.robust[()!()]];
    .fc.validate[0b; "unknown transform step: ",string s]];
  .fc.validate[(99h=type s) and all `step`scope in key s; "invalid transform step spec"];
  st:s`step;
  .fc.validate[st in `log`diff`standard`minmax`robust`global; "unknown transform step: ",string st];
  if[st~`diff; .fc.validate[`lags in key s; "diff step missing lags"]];
  if[st~`global;
    .fc.validate[(all `fit`transform`inverse in key s) and
      .fc._is_callable[s`fit] and .fc._is_callable[s`transform] and .fc._is_callable[s`inverse];
      "invalid global transform step"]];
  s
 };

.fc._norm_steps:{[steps]
  raw:$[(-11h=type steps) or 99h=type steps; enlist steps;
        ((type steps) in 0 11 98h) and 0<count steps; steps;
        [.fc.validate[0b; "steps must be a non-empty transform step or list of steps"]; ()]];
  .fc._norm_step each raw
 };

/ ---------------------------------------------------------------------------
/ Local step primitives: fit_transform, update, inverse, inverse_fitted
/ ---------------------------------------------------------------------------
.fc._valid_vals:{[yv;skipna]
  if[skipna; :yv where not null yv];
  fn:first where not null yv;
  $[null fn; 0#0f; fn _ yv]
 };

.fc._scaler_stats:{[s;yv]
  v:.fc._valid_vals[yv; s`skipna];
  if[(0=count v) or any null v; :`offset`scale!(0n;0n)];
  st:s`step;
  if[st~`standard;
    if[0f=(max v)-min v; :`offset`scale!(first v; 0f)];
    m:avg v;
    d:v-m;
    :`offset`scale!(m; sqrt avg d*d)];
  if[st~`minmax;
    mn:min v;
    :`offset`scale!(mn; (max v)-mn)];
  if[`iqr~s`scale;
    qs:.fc._quantile[v; 0.25 0.5 0.75];
    :`offset`scale!(qs 1; (qs 2)-qs 0)];
  m:med v;
  `offset`scale!(m; med abs v-m)
 };

.fc._scaler_apply:{[st;yv]
  off:st`offset; sc:st`scale;
  eff:$[sc=0f; 1f; sc];
  (yv-off)%eff
 };

.fc._scaler_inv:{[st;yv]
  off:st`offset; sc:st`scale;
  eff:$[sc=0f; 1f; sc];
  off+yv*eff
 };

/ Native sums with IEEE 0n propagation from the first null onward
.fc._sums_prop:{[s]
  r:sums s;
  fn:first where null s;
  if[null fn; :r];
  @[r; fn+til (count s)-fn; :; 0n]
 };

.fc._inv_diff_one:{[tail;yf]
  d:count tail; h:count yf;
  if[0=h; :0#0f];
  if[d=1; :1 _ .fc._sums_prop (first tail),yf];
  out:h#0f;
  r:0;
  while[r<d&h;
    ix:r+d*til 1+((h-1)-r) div d;
    out[ix]:1 _ .fc._sums_prop (tail r),yf ix;
    r+:1];
  out
 };

.fc._diff_fit_one:{[lags;yv]
  n_eff:count .fc._valid_vals[yv; 0b]; tot:sum lags;
  .fc.validate[n_eff>=tot;
    "series length (",string[n_eff],") must be >= sum of lags (",string[tot],")"];
  cur:yv;
  tails:enlist (::);
  pres:enlist (::);
  k:0;
  while[k<count lags;
    d:lags k;
    pres,:enlist cur;
    tails,:enlist (neg d)#cur;
    cur:cur-d xprev cur;
    k+:1];
  `y`st!(cur; `lags`tails`pre!(lags; 1_tails; 1_pres))
 };

.fc._diff_update_one:{[st;ynew]
  lags:st`lags; tails:st`tails; pres:st`pre;
  m:count ynew;
  cur:ynew;
  new_tails:enlist (::);
  new_pres:enlist (::);
  k:0;
  while[k<count lags;
    d:lags k; tl:tails k;
    new_pres,:enlist (pres k),cur;
    comb:tl,cur;
    new_tails,:enlist (neg d)#comb;
    cur:(neg m)#(comb-d xprev comb);
    k+:1];
  `y`st!(cur; `lags`tails`pre!(lags; 1_new_tails; 1_new_pres))
 };

.fc._diff_inv_one:{[st;yf;is_fitted;pos]
  lags:st`lags; tails:st`tails; pres:st`pre;
  cur:yf;
  k:(count lags)-1;
  while[k>=0;
    d:lags k;
    cur:$[is_fitted;
      [pr:pres k;
       adds:d xprev pr;
       adds:$[not (::)~pos; adds pos;
         (count adds)>count cur; (neg count cur)#adds;
         adds];
       cur+adds];
      .fc._inv_diff_one[tails k; cur]];
    k-:1];
  cur
 };

.fc._local_fit_one:{[s;yv]
  st:s`step;
  if[st~`log;
    obs:yv where not null yv;
    .fc.validate[all obs>0f; "log requires strictly positive values"];
    :`y`st!(log yv; ()!())];
  if[st~`diff; :.fc._diff_fit_one[s`lags; yv]];
  stats:.fc._scaler_stats[s; yv];
  `y`st!(.fc._scaler_apply[stats; yv]; stats)
 };

.fc._local_upd_one:{[s;state;ynew]
  st:s`step;
  if[st~`log;
    obs:ynew where not null ynew;
    .fc.validate[all obs>0f; "log requires strictly positive values"];
    :`y`st!(log ynew; state)];
  if[st~`diff; :.fc._diff_update_one[state; ynew]];
  `y`st!(.fc._scaler_apply[state; ynew]; state)
 };

.fc._local_inv_one:{[s;state;yv;is_fitted;pos]
  st:s`step;
  if[st~`log; :exp yv];
  if[st~`diff; :.fc._diff_inv_one[state; yv; is_fitted; pos]];
  .fc._scaler_inv[state; yv]
 };

/ ---------------------------------------------------------------------------
/ Multi-series step execution helpers (used by direct API and .fc.pipeline)
/ ---------------------------------------------------------------------------
.fc._split_by_cnts:{[v;cnts]
  offs:0,-1_sums cnts;
  {[v;o;n] (o;n) sublist v}[v]'[offs; cnts]
 };

.fc._steps_fit_panel:{[steps;uids;ys]
  cnts:count each ys;
  cur:ys;
  states:enlist (::);
  j:0;
  while[j<count steps;
    s:steps j;
    $[`global~s`scope;
      [flat:`float$raze cur;
       gs:s[`fit] flat;
       out:`float$s[`transform][gs; flat];
       .fc.validate[(count out)=count flat; "global transform returned wrong length"];
       cur:.fc._split_by_cnts[out; cnts];
       states,:enlist gs];
      [res:.fc._local_fit_one[s] each cur;
       cur:{x`y} each res;
       states,:enlist uids!{x`st} each res]];
    j+:1];
  `ys`states!(cur; 1_states)
 };

.fc._steps_inv_panel_pos:{[steps;states;uids;ys;is_fitted;pos_list]
  cnts:count each ys;
  cur:ys;
  j:(count steps)-1;
  while[j>=0;
    s:steps j; st:states j;
    $[`global~s`scope;
      [flat:`float$raze cur;
       out:`float$s[`inverse][st; flat];
       .fc.validate[(count out)=count flat; "global inverse returned wrong length"];
       cur:.fc._split_by_cnts[out; cnts]];
      [cur:{[s;st;is_f;u;v;ps] .fc._local_inv_one[s; st u; v; is_f; ps]}[s;st;is_fitted]'[uids; cur; pos_list]]];
    j-:1];
  cur
 };

.fc._steps_inv_panel:{[steps;states;uids;ys;is_fitted]
  .fc._steps_inv_panel_pos[steps; states; uids; ys; is_fitted; (count uids)#enlist (::)]
 };

/ ---------------------------------------------------------------------------
/ Public direct transform API: tfm_fit_transform, tfm_inverse, tfm_update
/ ---------------------------------------------------------------------------
.fc.tfm_fit_transform:{[steps;t;opts]
  ns:.fc._norm_steps steps;
  o:.fc._opts[opts;`id_col`time_col`target_col];
  ic:$[`id_col in key o; o`id_col; `id];
  tc:$[`time_col in key o; o`time_col; `ds];
  yc:$[`target_col in key o; o`target_col; `y];
  t:.fc._unenum_id[t; ic];
  .fc._check_table[t;ic;tc];
  .fc.validate[$[-11h=type yc; yc in cols t; 0b]; "missing target_col: ",string yc];
  .fc.validate[(type t yc) in 5 6 7 8 9h; "target column must be numeric"];
  .fc._check_no_dups[t ic; t tc];

  g:group t ic;
  uids:asc key g;
  ds:t tc; yv:`float$t yc;
  ix_by_i:{[ds;ix] ix iasc ds ix}[ds] each g uids;
  ys:{[yv;ix] yv ix}[yv] each ix_by_i;
  ds_by_i:{[ds;ix] ds ix}[ds] each ix_by_i;

  res:.fc._steps_fit_panel[ns; uids; ys];
  y_out:@[count[t]#0f; raze ix_by_i; :; raze res`ys];
  cs:cols t;
  t_out:flip cs!@[value flip t; cs?yc; :; y_out];
  `data`state`steps`ids`id_col`time_col`target_col`ds_by_id!(t_out; res`states; ns; uids; ic; tc; yc; uids!ds_by_i)
 };

.fc._check_tf:{[tf]
  .fc.validate[$[99h=type tf; all `data`state`steps`ids`id_col`time_col`target_col in key tf; 0b];
    "tf must be a fitted transform dictionary from .fc.tfm_fit_transform"];
  tf
 };

.fc.tfm_inverse:{[tf;t;opts]
  .fc._check_tf tf;
  o:.fc._opts[opts;`cols`fitted];
  is_f:.fc._opt_bool[o;`fitted;0b];
  ic:tf`id_col; tc:tf`time_col;
  t:.fc._unenum_id[t; ic];
  .fc.validate[$[98h=type t; 0<count t; 0b]; "input must be a non-empty unkeyed table"];
  .fc.validate[(ic in cols t) and 11h=type t ic; "missing or invalid id column: ",string ic];
  .fc.validate[all (t ic) in tf`ids; "unknown id in tfm_inverse"];
  inv_cols:$[`cols in key o;
    .fc._norm_syms[o`cols;"cols"];
    (cols t) except ic,tc,`cutoff,`sample_id];
  .fc.validate[(0<count inv_cols) and all inv_cols in cols t; "invalid inverse column(s)"];

  has_tc:tc in cols t;
  has_sid:`sample_id in cols t;
  uids:0#`;
  ix_by_i:();
  $[has_sid;
    [g:group flip `s`i!(t`sample_id; t ic);
     ks:asc key g;
     uids:ks`i;
     ix_by_i:$[has_tc; {[ds;ix] ix iasc ds ix}[t tc] each g ks; g ks]];
    [g:group t ic;
     uids:asc key g;
     ix_by_i:$[has_tc; {[ds;ix] ix iasc ds ix}[t tc] each g uids; g uids]]];
  all_ix:raze ix_by_i;
  pos_list:$[is_f and has_tc and `ds_by_id in key tf;
    {[ds;db;u;ix]
      hds:db u;
      ps:hds?ds ix;
      .fc.validate[all ps<count hds; "unknown ds in tfm_inverse fitted:1b"];
      ps
     }[t tc; tf`ds_by_id]'[uids; ix_by_i];
    (count uids)#enlist (::)];

  cs:cols t;
  cvals:value flip t;
  k:0;
  while[k<count inv_cols;
    cn:inv_cols k;
    cv:`float$t cn;
    .fc.validate[(type t cn) in 5 6 7 8 9h; "inverse column must be numeric: ",string cn];
    vals:{[cv;ix] cv ix}[cv] each ix_by_i;
    inv_vals:.fc._steps_inv_panel_pos[tf`steps; tf`state; uids; vals; is_f; pos_list];
    cvals[cs?cn]:@[count[t]#0f; all_ix; :; raze inv_vals];
    k+:1];
  flip cs!cvals
 };

.fc.tfm_update:{[tf;tnew]
  .fc._check_tf tf;
  ic:tf`id_col; tc:tf`time_col; yc:tf`target_col;
  tnew:.fc._unenum_id[tnew; ic];
  .fc._check_table[tnew;ic;tc];
  .fc.validate[yc in cols tnew; "missing target_col: ",string yc];
  .fc.validate[(type tnew yc) in 5 6 7 8 9h; "target column must be numeric"];
  .fc._check_no_dups[tnew ic; tnew tc];
  .fc.validate[all (tnew ic) in tf`ids; "unknown id in tfm_update"];

  g:group tnew ic;
  uids:asc key g;
  ix_by_i:{[ds;ix] ix iasc ds ix}[tnew tc] each g uids;
  ys:{[yv;ix] yv ix}[`float$tnew yc] each ix_by_i;
  ds_new:{[ds;ix] ds ix}[tnew tc] each ix_by_i;
  cnts:count each ys;

  steps:tf`steps;
  states:tf`state;
  new_states:enlist (::);
  cur:ys;
  j:0;
  while[j<count steps;
    s:steps j; st:states j;
    $[`global~s`scope;
      [flat:`float$raze cur;
       out:`float$s[`transform][st; flat];
       .fc.validate[(count out)=count flat; "global transform returned wrong length"];
       cur:.fc._split_by_cnts[out; cnts];
       new_states,:enlist st];
      [res:{[s;st;u;v] .fc._local_upd_one[s; st u; v]}[s;st]'[uids; cur];
       cur:{x`y} each res;
       upd_map:st,uids!{x`st} each res;
       new_states,:enlist upd_map]];
    j+:1];

  y_out:@[count[tnew]#0f; raze ix_by_i; :; raze cur];
  cs:cols tnew;
  t_out:flip cs!@[value flip tnew; cs?yc; :; y_out];
  out:`data`state`steps`ids`id_col`time_col`target_col!(t_out; 1_new_states; steps; tf`ids; ic; tc; yc);
  if[`ds_by_id in key tf;
    db:tf`ds_by_id;
    out[`ds_by_id]:db,uids!{[db;u;dn] (db u),dn}[db]'[uids; ds_new]];
  out
 };

/ ---------------------------------------------------------------------------
/ .fc.pipeline[steps;model] — Invertible transform wrapper around any model spec
/ ---------------------------------------------------------------------------
.fc._pipe_drop:{[yv_in;yt]
  fn:first where not null yt;
  if[null fn;
    .fc.validate[all null yv_in; "series has no non-null observations after transform"];
    :0];
  fn
 };

.fc._pipe_trim_ctx:{[ctx;yv;drop]
  if[0=drop; :`y`ds`X`id!(yv; ctx`ds; ctx`X; ctx`id)];
  xks:key ctx`X;
  nx:$[0=count xks; (0#`)!(); xks!{[X;d;c] d _ X c}[ctx`X;drop] each xks];
  `y`ds`X`id!(drop _ yv; drop _ ctx`ds; nx; ctx`id)
 };

.fc._pipe_order_bounds:{[lo_v;hi_v]
  bad:(null lo_v) or null hi_v;
  if[-1h=type bad; :$[bad; (0n;0n); (lo_v&hi_v; lo_v|hi_v)]];
  (?[bad;0n;lo_v&hi_v]; ?[bad;0n;lo_v|hi_v])
 };

.fc._pipe_fit:{[steps;m;ctx;opts]
  u:ctx`id;
  yv_in:`float$ctx`y;
  res:.fc._steps_fit_panel[steps; enlist u; enlist yv_in];
  yt:first res`ys;
  drop:.fc._pipe_drop[yv_in; yt];
  tctx:.fc._pipe_trim_ctx[ctx; yt; drop];
  inner_f:m[`fit][tctx; m`opts];
  `id`inner`tf_states`drop`n!(u; inner_f; res`states; drop; count ctx`y)
 };

.fc._pipe_predict:{[steps;m;f;h;fctx;lvls]
  u:f`id;
  pres:m[`predict][f`inner; h; fctx; lvls];
  mn:first .fc._steps_inv_panel[steps; f`tf_states; enlist u; enlist `float$pres`mean; 0b];
  if[0=count lvls; :enlist[`mean]!enlist mn];
  inv_pair:{[steps;st;u;lo;hi]
    li:first .fc._steps_inv_panel[steps; st; enlist u; enlist `float$lo; 0b];
    hi2:first .fc._steps_inv_panel[steps; st; enlist u; enlist `float$hi; 0b];
    .fc._pipe_order_bounds[li; hi2]
   }[steps; f`tf_states; u]'[pres`lo; pres`hi];
  `mean`lo`hi!(mn; inv_pair[;0]; inv_pair[;1])
 };

.fc._pipe_panel_fit:{[steps;m;p;opts]
  uids:p`ids; ni:count uids; nt:count p`ds;
  stv:p`start; nv:p`n; Y:p`Y;
  ys:{[Y;s;n;i] `float$Y[s+til n; i]}[Y]'[stv; nv; til ni];
  res:.fc._steps_fit_panel[steps; uids; ys];
  yts:res`ys;
  drops:.fc._pipe_drop'[ys; yts];
  nst:stv+drops; nn:nv-drops;
  cols_y:{[nt;st;n;d;yt]
    @[nt#0n; st+til n; :; d _ yt]
   }[nt]'[nst; nn; drops; yts];
  xks:key p`X;
  px:$[0=count xks; (0#`)!();
    xks!{[X;nt;nst;nn;ni;c]
      M:X c;
      flip {[M;nt;st;n;i] @[nt#0n; st+til n; :; M[st+til n; i]]}[M;nt]'[nst; nn; til ni]
     }[p`X;nt;nst;nn;ni] each xks];
  ptr:`ids`ds`freq`Y`n`start`X!(uids; p`ds; p`freq; flip cols_y; nn; nst; px);
  inner_p:(`panel_fit in key m) and `panel_predict in key m;
  inner_st:$[inner_p;
    m[`panel_fit][ptr; m`opts];
    {[m;ctx] m[`fit][ctx; m`opts]}[m] each .fc._extract_ctxs ptr];
  `ids`n`start`nt`inner`inner_is_panel`tf_states`drops!(uids; nv; stv; nt; inner_st; inner_p; res`states; drops)
 };

.fc._pipe_panel_predict:{[steps;m;st;h;pfctx;lvls]
  uids:st`ids; ni:count uids;
  m_by_i:(); lo_by_l:(); hi_by_l:();
  $[st`inner_is_panel;
    [pres:m[`panel_predict][st`inner; h; pfctx; lvls];
     m_by_i:flip pres`mean;
     if[0<count lvls; lo_by_l:flip each pres`lo; hi_by_l:flip each pres`hi]];
    [xks:key pfctx`X;
     fds_m:pfctx`ds;
     ps_res:{[m;inner;fds_m;fx;xks;h;lvls;i]
       xi:$[0=count xks; (0#`)!(); xks!{[fx;i;c] (fx c)[;i]}[fx;i] each xks];
       fctx:`ds`X!(fds_m[;i]; xi);
       m[`predict][inner i; h; fctx; lvls]
      }[m; st`inner; fds_m; pfctx`X; xks; h; lvls] each til ni;
     m_by_i:{`float$x`mean} each ps_res;
     if[0<count lvls;
       lo_by_l:{[pr;li] {`float$(x`lo) y}[;li] each pr}[ps_res] each til count lvls;
       hi_by_l:{[pr;li] {`float$(x`hi) y}[;li] each pr}[ps_res] each til count lvls]]];

  mm_inv:flip .fc._steps_inv_panel[steps; st`tf_states; uids; m_by_i; 0b];
  if[0=count lvls; :`mean`lo`hi!(mm_inv; (); ())];
  inv_lvls:{[steps;tfst;uids;lo_s;hi_s]
    li:.fc._steps_inv_panel[steps; tfst; uids; lo_s; 0b];
    hi:.fc._steps_inv_panel[steps; tfst; uids; hi_s; 0b];
    ord:.fc._pipe_order_bounds'[li; hi];
    (flip ord[;0]; flip ord[;1])
   }[steps; st`tf_states; uids]'[lo_by_l; hi_by_l];
  `mean`lo`hi!(mm_inv; inv_lvls[;0]; inv_lvls[;1])
 };

.fc._pipe_pad_and_inv:{[steps;tfst;uids;drops;vlist]
  padded:{[d;v] (d#0n),`float$v}'[drops; vlist];
  .fc._steps_inv_panel[steps; tfst; uids; padded; 1b]
 };

.fc._pipe_to_mat:{[nt;stv;nv;vlist]
  flip {[nt;s;n;v] @[nt#0n; s+til n; :; v]}[nt]'[stv; nv; vlist]
 };

.fc._pipe_fitted:{[steps;m;f;lvls]
  if[`ids in key f;
    uids:f`ids; ni:count uids; nt:f`nt; stv:f`start; nv:f`n; drops:f`drops;
    nst:stv+drops; nn:nv-drops;
    fv_s:(); lo_by_l:(); hi_by_l:();
    $[f`inner_is_panel;
      [ir:.fc._eval_fitted_one[m; f`inner; lvls; m`alias];
       fv_s:{[fm;s;n;i] fm[s+til n; i]}[ir`fitted]'[nst; nn; til ni];
       if[0<count lvls;
         lo_by_l:{[fm;nst;nn;ni] {[fm;s;n;i] fm[s+til n; i]}[fm]'[nst; nn; til ni]}[;nst;nn;ni] each ir`lo;
         hi_by_l:{[fm;nst;nn;ni] {[fm;s;n;i] fm[s+til n; i]}[fm]'[nst; nn; til ni]}[;nst;nn;ni] each ir`hi]];
      [irs:{[m;inner;lvls;i] .fc._eval_fitted_one[m; inner i; lvls; m`alias]}[m; f`inner; lvls] each til ni;
       fv_s:{x`fitted} each irs;
       if[0<count lvls;
         lo_by_l:{[irs;li] {(x`lo) y}[;li] each irs}[irs] each til count lvls;
         hi_by_l:{[irs;li] {(x`hi) y}[;li] each irs}[irs] each til count lvls]]];
    fm_inv:.fc._pipe_to_mat[nt; stv; nv; .fc._pipe_pad_and_inv[steps; f`tf_states; uids; drops; fv_s]];
    if[0=count lvls; :enlist[`fitted]!enlist fm_inv];
    lcfg:(steps; f`tf_states; uids; drops; nt; stv; nv);
    inv_lvls:{[c;lo_s;hi_s]
      li:.fc._pipe_pad_and_inv[c 0; c 1; c 2; c 3; lo_s];
      hi:.fc._pipe_pad_and_inv[c 0; c 1; c 2; c 3; hi_s];
      ord:.fc._pipe_order_bounds'[li; hi];
      (.fc._pipe_to_mat[c 4; c 5; c 6; ord[;0]]; .fc._pipe_to_mat[c 4; c 5; c 6; ord[;1]])
     }[lcfg]'[lo_by_l; hi_by_l];
    :`fitted`lo`hi!(fm_inv; inv_lvls[;0]; inv_lvls[;1])];

  u:f`id;
  ir:.fc._eval_fitted_one[m; f`inner; lvls; m`alias];
  fv:first .fc._pipe_pad_and_inv[steps; f`tf_states; enlist u; enlist f`drop; enlist ir`fitted];
  if[0=count lvls; :enlist[`fitted]!enlist fv];
  inv_pair:{[steps;tfst;u;drop;lo;hi]
    li:first .fc._pipe_pad_and_inv[steps; tfst; enlist u; enlist drop; enlist lo];
    hi2:first .fc._pipe_pad_and_inv[steps; tfst; enlist u; enlist drop; enlist hi];
    .fc._pipe_order_bounds[li; hi2]
   }[steps; f`tf_states; u; f`drop]'[ir`lo; ir`hi];
  `fitted`lo`hi!(fv; inv_pair[;0]; inv_pair[;1])
 };

.fc._pipe_forward:{[steps;m;f;ctx;h;fctx;lvls]
  u:ctx`id;
  fid:f`id;
  old_states:f`tf_states;
  cur:`float$ctx`y;
  new_states:enlist (::);
  j:0;
  while[j<count steps;
    s:steps j; st:old_states j;
    $[`global~s`scope;
      [cur:`float$s[`transform][st; cur];
       new_states,:enlist st];
      `diff~s`step;
      [dr:.fc._diff_fit_one[s`lags; cur];
       cur:dr`y;
       new_states,:enlist (enlist u)!enlist dr`st];
      [ur:.fc._local_upd_one[s; st fid; cur];
       cur:ur`y;
       new_states,:enlist (enlist u)!enlist ur`st]];
    j+:1];
  ns:1_new_states;
  drop:.fc._pipe_drop[`float$ctx`y; cur];
  tctx:.fc._pipe_trim_ctx[ctx; cur; drop];
  pres:m[`forward][f`inner; tctx; h; fctx; lvls];
  mn:first .fc._steps_inv_panel[steps; ns; enlist u; enlist `float$pres`mean; 0b];
  out:enlist[`mean]!enlist mn;
  if[0<count lvls;
    inv_pair:{[steps;ns;u;lo;hi]
      li:first .fc._steps_inv_panel[steps; ns; enlist u; enlist `float$lo; 0b];
      hi2:first .fc._steps_inv_panel[steps; ns; enlist u; enlist `float$hi; 0b];
      .fc._pipe_order_bounds[li; hi2]
     }[steps; ns; u]'[pres`lo; pres`hi];
    out[`lo]:inv_pair[;0];
    out[`hi]:inv_pair[;1]];
  if[`fitted in key pres;
    out[`fitted]:first .fc._pipe_pad_and_inv[steps; ns; enlist u; enlist drop; enlist pres`fitted]];
  out
 };

.fc._is_pooled_model:{[m]
  mo:m`opts;
  $[`pooled in key mo; 1b~mo`pooled; 0b]
 };

.fc.pipeline:{[steps;model]
  ns:.fc._norm_steps steps;
  m:.fc._check_spec model;
  has_global:any {`global~x`scope} each ns;
  inner_p:(`panel_fit in key m) and `panel_predict in key m;
  sp_o:`alias`fitted!(m`alias; .fc._pipe_fitted[ns;m]);
  if[inner_p or has_global;
    sp_o[`panel_fit]:.fc._pipe_panel_fit[ns;m];
    sp_o[`panel_predict]:.fc._pipe_panel_predict[ns;m]];
  po:()!();
  if[`prediction_intervals in key m`opts;
    po[`prediction_intervals]:(m`opts)`prediction_intervals];
  if[has_global; po[`pooled]:1b];
  if[0<count po; sp_o[`opts]:po];
  if[`forward in key m; sp_o[`forward]:.fc._pipe_forward[ns;m]];
  if[`needs in key m; sp_o[`needs]:m`needs];
  if[`intervals in key m; sp_o[`intervals]:m`intervals];
  .fc.spec[`pipeline; .fc._pipe_fit[ns;m]; .fc._pipe_predict[ns;m]; sp_o]
 };
