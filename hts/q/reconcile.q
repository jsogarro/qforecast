/ reconcile.q — Hierarchical reconciliation driver (.hts.reconcile)

.hts._INTERVAL_METHODS:`normality`bootstrap`permbu`conformal;
.hts._REC_SPEC_KEYS:`name`method`opts;

.hts._validate_s_reconcile:{[s]
  sn:.hts._norm_s s;
  ns:count sn`ids;
  nb:count sn`bottom;
  .fc.validate[ns>=nb; "S`ids length must be at least count S`bottom"];
  .fc.validate[((ns-nb)_sn`ids)~sn`bottom; "bottom rows of S`ids must match S`bottom"];
  .fc.validate[((ns-nb)_sn`idx)~enlist each til nb; "bottom block of S must be the identity matrix"];
  sn
 };

.hts._is_interval_col:{[c]
  if[.fc._is_interval_col c; :1b];
  s:string c;
  lo:ss[s;"-lo-"]; hi:ss[s;"-hi-"];
  p:($[count lo; last lo; -1])|$[count hi; last hi; -1];
  if[p>0; if[.fc._is_level (p+4)_s; :1b]];
  (7<count s) and (s like "*_median") or s like "*-median"
 };

.hts._norm_reconcilers:{[recs]
  rs:$[99h=type recs; enlist recs;
       ((type recs) in 0 98h) and 0<count recs; recs;
       [.fc.validate[0b; "reconcilers must be a reconciler spec or non-empty list of specs"]; ()]];
  rs:{[r]
    .fc.validate[99h=type r; "each reconciler must be a dictionary"];
    ks:key r;
    .fc.validate[(11h=type ks) and (asc ks)~asc .hts._REC_SPEC_KEYS;
      "reconciler spec must have keys `name`method`opts"];
    .fc.validate[$[-11h=type r`name; not null r`name; 0b]; "reconciler name must be a non-null symbol atom"];
    .fc.validate[$[-11h=type r`method; (r`method) in key .hts._RECONCILERS; 0b];
      "unknown reconciler method: ",-3!r`method];
    .fc.validate[99h=type r`opts; "reconciler opts must be a dictionary"];
    ro:(r`opts),(enlist `name)!enlist r`name;
    $[r[`method]~`bottom_up; .hts._bottom_up ro;
      r[`method]~`top_down; .hts._top_down ro;
      r[`method]~`middle_out; .hts._middle_out ro;
      r[`method]~`min_trace; .hts.min_trace ro;
      .hts.optimal_combination ro]
   } each rs;
  nms:{x`name} each rs;
  .fc.validate[(count nms)=count distinct nms; "duplicate reconciler name"];
  rs
 };

.hts._align_yhat:{[yhat;sids;ic;tc]
  yhat:.fc._unenum_id[yhat; ic];
  .fc.validate[$[98h=type yhat; 0<count yhat; 0b]; "yhat must be a non-empty unkeyed table"];
  .fc.validate[ic in cols yhat; "missing id_col in yhat: ",string ic];
  .fc.validate[tc in cols yhat; "missing time_col in yhat: ",string tc];
  ids:yhat ic;
  ds:yhat tc;
  .fc.validate[(11h=type ids) and not any null ids; "yhat id_col must be a non-null symbol vector"];
  .fc.validate[((type ds) in .fc._TIME_TYPES) and not any null ds;
    "yhat time_col must be a non-null temporal or integer vector"];
  uids:distinct ids;
  .fc.validate[(count uids)=count sids; "yhat series ids must match S`ids"];
  .fc.validate[all sids in uids; "yhat is missing series present in S`ids"];
  .fc.validate[all uids in sids; "yhat contains series not present in S`ids"];
  / Two-pass stable sort aligns by (S`ids order, ds ascending) across all temporal types.
  ord:iasc ds;
  ord:ord iasc (sids?ids) ord;
  aligned:yhat ord;
  ns:count sids;
  nr:count aligned;
  .fc.validate[0=nr mod ns; "all series in yhat must have the same horizon length"];
  h:nr div ns;
  .fc.validate[aligned[ic]~raze {[u;h] h#u}[;h] each sids;
    "all series in yhat must have the same horizon length"];
  grid:h cut aligned tc;
  .fc.validate[all {[v] (count v)=count distinct v} each grid;
    "duplicate (id, ds) rows in yhat"];
  .fc.validate[all (first grid)~/:grid;
    "all series in yhat must share identical timestamps"];
  `tbl`h!(aligned; h)
 };

.hts._pivot_fitted:{[fit;sids;ic;tc;yc]
  fit:.fc._unenum_id[fit; ic];
  .fc.validate[$[98h=type fit; 0<count fit; 0b]; "fitted must be a non-empty unkeyed table"];
  .fc.validate[ic in cols fit; "missing id_col in fitted: ",string ic];
  .fc.validate[tc in cols fit; "missing time_col in fitted: ",string tc];
  .fc.validate[yc in cols fit; "missing target_col in fitted: ",string yc];
  ids:fit ic;
  ds:fit tc;
  yv:fit yc;
  .fc.validate[(11h=type ids) and not any null ids; "fitted id_col must be a non-null symbol vector"];
  .fc.validate[((type ds) in .fc._TIME_TYPES) and not any null ds;
    "fitted time_col must be a non-null temporal or integer vector"];
  .fc.validate[(type yv) in 5 6 7 8 9h; "fitted target_col must be numeric"];
  yf:.fc._float_values yv;
  .fc.validate[not any 0w=abs yf; "fitted target_col contains infinities"];
  uids:distinct ids;
  .fc.validate[(count uids)=count sids; "fitted series ids must match S`ids"];
  .fc.validate[all sids in uids; "fitted is missing series present in S`ids"];
  .fc.validate[all uids in sids; "fitted contains series not present in S`ids"];
  uds:asc distinct ds;
  nt:count uds;
  ns:count sids;
  ridx:sids?ids;
  cidx:uds?ds;
  ck:(ridx*nt)+cidx;
  .fc.validate[(count ck)=count distinct ck; "duplicate (id, ds) rows in fitted"];
  gr:group ridx;
  {[cidx;yf;nt;gr;i]
    ix:gr i;
    @[nt#0n; cidx ix; :; yf ix]
   }[cidx;yf;nt;gr] each til ns
 };

.hts.reconcile:{[yhat;s;tags;reconcilers;opts]
  s:.hts._validate_s_reconcile s;
  .hts._norm_tags[s; tags];
  recs:.hts._norm_reconcilers reconcilers;
  o:.fc._opts[opts;`fitted`level`intervals_method`temporal`id_col`time_col`id_time_col`target_col`models];
  ic:$[`id_col in key o; o`id_col; `id];
  tc:$[`time_col in key o; o`time_col; `ds];
  yc:$[`target_col in key o; o`target_col; `y];
  .fc.validate[(-11h=type ic) and not null ic; "id_col must be a non-null symbol atom"];
  .fc.validate[(-11h=type tc) and not null tc; "time_col must be a non-null symbol atom"];
  .fc.validate[(-11h=type yc) and not null yc; "target_col must be a non-null symbol atom"];

  if[`intervals_method in key o;
    im:o`intervals_method;
    .fc.validate[(-11h=type im) and im in .hts._INTERVAL_METHODS;
      "unknown intervals_method: ",-3!im]];
  temporal:$[`temporal in key o;o`temporal;0b];
  .fc.validate[-1h=type temporal; "temporal must be a boolean atom"];
  needs_fit:any {[r] ((.hts._RECONCILERS r`method)`insample)[r`opts]} each recs;
  has_fit:(`fitted in key o) and not (::)~o`fitted;
  if[temporal;
    .fc.validate[not has_fit;"temporal reconciliation does not accept fitted"];
    .fc.validate[not needs_fit;"temporal reconciliation requires methods without history"];
    if[`intervals_method in key o;
      .fc.validate[im~`normality;"intervals_method requires history for temporal reconciliation"]]];
  if[`level in key o;
    lv:o`level;
    if[not (::)~lv;
      lvls:.fc._norm_levels lv;
      if[0<count lvls; '"nyi: probabilistic reconciliation intervals"]]];

  pc:$[`id_time_col in key o;o`id_time_col;`temporal_id];
  al:$[temporal;.hts._align_temporal[yhat;s;ic;tc;pc];.hts._align_yhat[yhat; s`ids; ic; tc]];
  aligned:al`tbl;
  h:al`h;
  resv:ic,tc,yc;
  if[temporal;resv,:pc];

  mnames:$[`models in key o;
    [ms:.fc._norm_syms[o`models; "models"];
     .fc.validate[(0<count ms) and (count ms)=count distinct ms; "models must be non-empty distinct symbols"];
     .fc.validate[not any null ms; "models contains null"];
     .fc.validate[all ms in cols aligned; "missing model column in yhat"];
     .fc.validate[not any ms in resv; "models must not include id, time, or target column"];
     ms];
    [cand:(cols aligned) except resv;
     ms:cand where not .hts._is_interval_col each cand;
     .fc.validate[0<count ms; "no model columns found in yhat"];
     ms]];

  {[aligned;c]
    v:aligned c;
    .fc.validate[(type v) in 5 6 7 8 9h; "model column must be numeric: ",string c];
    fv:.fc._float_values v;
    .fc.validate[not any null fv; "model column contains nulls: ",string c];
    .fc.validate[not any 0w=abs fv; "model column contains infinities: ",string c];
   }[aligned] each mnames;

  if[any {[r] (.hts._RECONCILERS r`method)`strict} each recs;
    .fc.validate[.hts.is_strictly_hierarchical[s; tags];
      "strictly hierarchical structure required for selected reconciler"]];

  if[needs_fit;
    .fc.validate[has_fit; "fitted table is required for selected reconcilers"]];
  yi:$[needs_fit; .hts._pivot_fitted[o`fitted; s`ids; ic; tc; yc]; ::];
  history:mnames!(count mnames)#enlist yi;
  residuals:history;
  if[any .hts._needs_residuals each recs;
    residuals:mnames!{[fit;sids;ic;tc;yi;m]
      .fc.validate[m in cols fit;"missing model column in fitted: ",string m];
      yi-.hts._pivot_fitted[fit;sids;ic;tc;m]
     }[o`fitted;s`ids;ic;tc;yi] each mnames];

  new_cols:raze {[mnames;r] {[rn;m] `$(string m),"_",rn}[string r`name] each mnames}[mnames] each recs;
  .fc.validate[(count new_cols)=count distinct new_cols; "duplicate reconciled column names"];
  .fc.validate[not any new_cols in cols aligned; "reconciled column collides with existing column in yhat"];

  yh_mats:mnames!{[aligned;h;m] h cut `float$aligned m}[aligned;h] each mnames;
  new_vals:raze {[s;tags;history;residuals;mnames;yh_mats;r]
    fn:(.hts._RECONCILERS r`method)`fn;
    ro:r`opts;
    inputs:$[.hts._needs_residuals r;residuals;history];
    {[fn;s;tags;inputs;ro;yh_mats;m]
      rv:raze fn[s; yh_mats m; inputs m; tags; ro];
      .fc.validate[not any (null rv) or 0w=abs rv; "non-finite reconciled forecast"];
      rv
     }[fn;s;tags;inputs;ro;yh_mats] each mnames
   }[s;tags;history;residuals;mnames;yh_mats] each recs;

  flip (cols[aligned],new_cols)!(value flip aligned),new_vals
 };
