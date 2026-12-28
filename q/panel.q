/ panel.q — Data contract, frequency stepping, gap filling, and time-major panel

.fc._TIME_TYPES:6 7 12 13 14 16 17 18 19h;
.fc._CAL_MULT:`month`quarter`year!1 3 12;
.fc._DAY_NS:86400000000000;
.fc._MIN_NS:60000000000;
.fc._SEC_NS:1000000000;
.fc._MS_NS:1000000;

.fc._opts:{[opts;allowed]
  .fc.validate[99h=type opts; "opts must be a dictionary"];
  if[0=count opts; :(0#`)!()];
  ks:key opts;
  .fc.validate[11h=type ks; "opts keys must be symbols"];
  bad:ks where not ks in allowed;
  .fc.validate[0=count bad; "unknown option: ",", " sv string bad];
  opts
 };

.fc._check_freq:{[freq]
  tf:type freq;
  if[-16h=tf;
    .fc.validate[(not null freq) and freq>0D00:00:00; "freq timespan must be positive"];
    :`timespan];
  if[-11h=tf;
    .fc.validate[freq in `month`quarter`year; "unsupported freq: ",string freq];
    :`calendar];
  if[-7h=tf;
    .fc.validate[(not null freq) and freq>0; "freq integer step must be positive"];
    :`long];
  .fc.validate[0b; "freq must be a positive timespan, positive long, or `month/`quarter/`year"];
  `
 };

.fc._check_time_compat:{[td;freq]
  fk:.fc._check_freq freq;
  if[fk~`long;
    .fc.validate[td in 6 7h; "integer freq requires int or long timestamps"]];
  if[fk~`timespan;
    .fc.validate[td in 12 14 16 17 18 19h; "timespan freq requires temporal timestamps"]];
  if[fk~`calendar;
    .fc.validate[td in 12 13 14h; "calendar freq requires date, month, or timestamp"]];
  fk
 };

.fc._add_months_date:{[d;dm]
  m0:`month$d;
  is_eom:(d+1i)=`date$m0+1i;
  dom:d-`date$m0;
  m1:m0+dm;
  ms:`date$m1;
  me:-1i+`date$m1+1i;
  $[-1h=type is_eom;
    $[is_eom; me; me&ms+dom];
    ?[is_eom; me; me&ms+dom]]
 };

.fc.step:{[ds;freq;k]
  td:abs type ds;
  tk:abs type k;
  .fc.validate[td in .fc._TIME_TYPES; "ds must be a temporal or integer atom or vector"];
  .fc.validate[tk in 6 7h; "k must be an integer atom or vector"];
  .fc.validate[not any null k; "k must not contain nulls"];
  if[(0<type ds) and 0<type k;
    .fc.validate[(count ds)=count k; "ds and k length mismatch"]];
  fk:.fc._check_time_compat[td;freq];
  if[fk~`long; :$[6h=td; `int$ds+k*freq; ds+k*freq]];
  if[fk~`calendar;
    dm:`int$k*.fc._CAL_MULT freq;
    if[13h=td; :ds+dm];
    if[14h=td; :.fc._add_months_date[ds;dm]];
    d:`date$ds;
    tod:ds-`timestamp$d;
    :(`timestamp$.fc._add_months_date[d;dm])+tod];
  ns:`long$freq;
  if[td in 12 16h; :ds+k*freq];
  if[14h=td;
    :$[0=ns mod .fc._DAY_NS;
      ds+`int$k*ns div .fc._DAY_NS;
      (`timestamp$ds)+k*freq]];
  if[17h=td;
    .fc.validate[0=ns mod .fc._MIN_NS; "freq finer than minute"];
    :ds+`int$k*ns div .fc._MIN_NS];
  if[18h=td;
    .fc.validate[0=ns mod .fc._SEC_NS; "freq finer than second"];
    :ds+`int$k*ns div .fc._SEC_NS];
  .fc.validate[0=ns mod .fc._MS_NS; "freq finer than time"];
  ds+`int$k*ns div .fc._MS_NS
 };

.fc.freq_infer:{[ds]
  tu:type ds;
  .fc.validate[tu in .fc._TIME_TYPES; "ds must be a temporal or integer vector"];
  .fc.validate[0<count ds; "ds must be non-empty"];
  .fc.validate[not any null ds; "ds must not contain nulls"];
  u:asc distinct ds;
  .fc.validate[1<count u; "cannot infer freq from fewer than 2 distinct timestamps"];
  if[tu in 6 7h; :min 1_deltas `long$u];
  df:1_deltas u;
  if[16h=tu; :min df];
  if[tu in 17 18 19h; :`timespan$min df];
  if[13h=tu;
    mm:min df;
    if[(12i=mm) and all 0i=df mod 12i; :`year];
    if[(3i=mm) and all 0i=df mod 3i; :`quarter];
    if[1i=mm; :`month];
    .fc.validate[0b; "cannot infer calendar freq from month deltas"]];
  d:$[14h=tu; u; `date$u];
  same_tod:$[14h=tu; 1b; 1=count distinct u-`timestamp$d];
  if[same_tod;
    is_ms:all d=`date$`month$d;
    is_me:all (d+1i)=`date$1i+`month$d;
    if[is_ms or is_me;
      md:1_deltas `month$d;
      if[all 0i<md;
        mm:min md;
        if[(12i=mm) and all 0i=md mod 12i; :`year];
        if[(3i=mm) and all 0i=md mod 3i; :`quarter];
        if[1i=mm; :`month]]]];
  $[14h=tu; 1D00:00:00*min df; min df]
 };

.fc._range:{[s;e;freq]
  if[e<s; :0#s];
  td:abs type s;
  fk:.fc._check_time_compat[td;freq];
  if[fk~`long;
    cnt:1+((`long$e)-`long$s) div freq;
    :.fc.step[s;freq;til cnt]];
  if[fk~`timespan;
    if[14h=td;
      .fc.validate[0=(`long$freq) mod .fc._DAY_NS; "freq finer than date"]];
    span_ns:$[td in 12 16h; `long$e-s;
              14h=td; .fc._DAY_NS*`long$e-s;
              `long$`timespan$e-s];
    cnt:1+span_ns div `long$freq;
    :.fc.step[s;freq;til cnt]];
  md:`long$(`month$e)-`month$s;
  cnt:1+md div .fc._CAL_MULT freq;
  ts:.fc.step[s;freq;til cnt];
  ts where ts<=e
 };

.fc._check_table:{[t;ic;tc]
  .fc.validate[98h=type t; "input must be an unkeyed table"];
  .fc.validate[0<count t; "input table must be non-empty"];
  .fc.validate[(-11h=type ic) and -11h=type tc; "column names must be symbol atoms"];
  .fc.validate[ic in cols t; "missing id_col: ",string ic];
  .fc.validate[tc in cols t; "missing time_col: ",string tc];
  .fc.validate[11h=type t ic; "id column must be symbols"];
  .fc.validate[not any null t ic; "id column must not contain nulls"];
  .fc.validate[(type t tc) in .fc._TIME_TYPES; "time column must be temporal or integer"];
  .fc.validate[not any null t tc; "time column must not contain nulls"];
 };

.fc._check_no_dups:{[ids;ds]
  ok:all {(count x)=count distinct x} each ds group ids;
  .fc.validate[ok; "duplicate (id, ds) pairs"];
 };

.fc._check_bound:{[val;td;nm]
  if[-11h=type val;
    .fc.validate[val in `per_serie`global; nm," must be `per_serie, `global, or a timestamp"];
    :val];
  tv:type val;
  ok:(tv=neg td) or (td in 6 7h) and tv in -6 -7h;
  .fc.validate[ok and not null val; nm," type does not match time column"];
  $[td=7h; `long$val; td=6h; `int$val; val]
 };

.fc._unenum_id:{[t;ic]
  if[(98h=type t) and -11h=type ic;
    if[ic in cols t;
      if[(type t ic) within 20 76h;
        d:flip t; d[ic]:value d ic; :flip d]]];
  t
 };

.fc.id_time_grid:{[t;freq;opts]
  o:.fc._opts[opts;`id_col`time_col`start`end];
  ic:$[`id_col in key o; o`id_col; `id];
  tc:$[`time_col in key o; o`time_col; `ds];
  t:.fc._unenum_id[t;ic];
  .fc._check_table[t;ic;tc];
  ids:t ic; ds:t tc; td:type ds;
  .fc._check_time_compat[td;freq];
  st:.fc._check_bound[$[`start in key o; o`start; `per_serie];td;"start"];
  en:.fc._check_bound[$[`end in key o; o`end; `global];td;"end"];
  g:group ids;
  uids:asc key g;
  gmin:min ds; gmax:max ds;
  rngs:{[ds;freq;st;en;gmin;gmax;idx]
    du:ds idx;
    su:$[st~`per_serie; min du; st~`global; gmin; st];
    eu:$[en~`per_serie; max du; en~`global; gmax; en];
    .fc._range[su;eu;freq]
   }[ds;freq;st;en;gmin;gmax] each g uids;
  cnts:count each rngs;
  out_ids:$[0=sum cnts; 0#`; raze {y#x}'[uids;cnts]];
  out_ds:$[0=sum cnts; 0#first ds; raze rngs];
  flip (ic;tc)!(out_ids;out_ds)
 };

.fc.fill_gaps:{[t;freq;opts]
  o:.fc._opts[opts;`id_col`time_col`start`end];
  ic:$[`id_col in key o; o`id_col; `id];
  tc:$[`time_col in key o; o`time_col; `ds];
  t:.fc._unenum_id[t;ic];
  .fc._check_table[t;ic;tc];
  .fc._check_no_dups[t ic;t tc];
  grid:.fc.id_time_grid[t;freq;o];
  ec:(cols t) except ic,tc;
  if[0=count ec; :grid];
  grid lj (ic,tc) xkey t
 };

.fc.future_frame:{[t;h;opts]
  o:.fc._opts[opts;`id_col`time_col`freq];
  ic:$[`id_col in key o; o`id_col; `id];
  tc:$[`time_col in key o; o`time_col; `ds];
  t:.fc._unenum_id[t;ic];
  .fc._check_table[t;ic;tc];
  .fc.validate[((-7h=type h) or -6h=type h) and (not null h) and h>0; "h must be a positive integer"];
  ids:t ic; ds:t tc;
  freq:$[`freq in key o; o`freq; .fc.freq_infer ds];
  .fc._check_time_compat[type ds;freq];
  g:group ids;
  uids:asc key g;
  hl:`long$h;
  ks:1+til hl;
  out_ids:raze hl#/:uids;
  out_ds:raze {[ds;freq;ks;idx] .fc.step[max ds idx;freq;ks]}[ds;freq;ks] each g uids;
  flip (ic;tc)!(out_ids;out_ds)
 };

.fc._to_mat:{[nt;g;uids;pos;vals]
  cols_f:{[nt;pos;vals;idx] @[nt#0n;pos idx;:;vals idx]}[nt;pos;vals] each g uids;
  flip cols_f
 };

.fc._resolve_source:{[t]
  if[98h=type t; :t];
  if[-11h=type t;
    s:string t;
    if[(0<count s) and ":"=first s;
      p:$["/"=last s; t; `$s,"/"];
      ks:@[{key x};p;{()}];
      .fc.validate[(11h=type ks) and `.d in ks; "splayed table not found: ",s];
      :p];
    v:@[{value x};t;{(::)}];
    .fc.validate[98h=type v; "input must be an unkeyed table or splayed/partitioned table"];
    :v];
  .fc.validate[0b; "input must be an unkeyed table or splayed/partitioned table"];
  t
 };

.fc._materialize_table:{[t;ic;tc;yc;o]
  src:.fc._resolve_source t;
  has_rng:`id_range in key o;
  has_ids:`ids in key o;
  .fc.validate[not has_rng and has_ids; "id_range cannot be combined with ids"];
  wc:();
  if[has_rng;
    rng:o`id_range;
    .fc.validate[$[11h=type rng; (2=count rng) and not any null rng; 0b];
      "id_range must be a 2-element symbol list without nulls"];
    .fc.validate[rng[0]<=rng 1; "id_range start must be <= end"];
    wc:enlist (within; ic; enlist rng)];
  if[has_ids;
    iv:.fc._norm_syms[o`ids;"ids"];
    .fc.validate[(0<count iv) and not any null iv; "ids must be a non-empty symbol list without nulls"];
    wc:enlist (in; ic; enlist iv)];
  cs:cols src;
  .fc.validate[(-11h=type ic) and (-11h=type tc) and -11h=type yc; "column names must be symbol atoms"];
  .fc.validate[ic in cs; "missing id_col: ",string ic];
  .fc.validate[tc in cs; "missing time_col: ",string tc];
  .fc.validate[yc in cs; "missing target_col: ",string yc];
  qp:@[{.Q.qp x};src;{0}];
  is_mem:(98h=type src) and 0~qp;
  is_par:1b~qp;
  sel_cols:$[is_par and not (first cs) in (ic;tc;yc); cs except first cs; cs];
  proj:$[is_par; sel_cols!sel_cols; ()];
  mt:$[is_mem and 0=count wc; src; ?[src; wc; 0b; proj]];
  .fc._unenum_id[mt; ic]
 };

/ A plain float cast turns integer infinities into finite observations.
.fc._float_values:{[v]
  if[8h<=type v; :`float$v];
  ix:where abs[v] in (0Wh;0Wi;0W);
  @[`float$v;ix;:;0w*signum v ix]
 };

.fc.panel:{[t;opts]
  o:.fc._opts[opts;`id_col`time_col`target_col`freq`id_range`ids];
  ic:$[`id_col in key o; o`id_col; `id];
  tc:$[`time_col in key o; o`time_col; `ds];
  yc:$[`target_col in key o; o`target_col; `y];
  mt:.fc._materialize_table[t;ic;tc;yc;o];
  .fc._check_table[mt;ic;tc];
  .fc.validate[(-11h=type yc) and yc in cols mt; "missing target_col: ",string yc];
  .fc.validate[(type mt yc) in 5 6 7 8 9h; "target column must be numeric"];
  ids:mt ic; ds:mt tc; yv:.fc._float_values mt yc;
  .fc._check_no_dups[ids;ds];
  freq:$[`freq in key o; o`freq; .fc.freq_infer ds];
  .fc._check_time_compat[type ds;freq];
  gds:.fc._range[min ds;max ds;freq];
  nt:count gds;
  pos:gds?ds;
  .fc.validate[all pos<nt; "timestamps do not align with freq"];
  g:group ids;
  uids:asc key g;
  stv:{[pos;idx] min pos idx}[pos] each g uids;
  env:{[pos;idx] max pos idx}[pos] each g uids;
  nv:1+env-stv;
  ym:.fc._to_mat[nt;g;uids;pos;yv];
  xc:(cols mt) except ic,tc,yc;
  xmap:$[0=count xc;
    (0#`)!();
    [
      {[mt;c] .fc.validate[(type mt c) in 1 5 6 7 8 9h; "exogenous column must be numeric: ",string c]}[mt] each xc;
      xc!{[nt;g;uids;pos;mt;c] .fc._to_mat[nt;g;uids;pos;`float$mt c]}[nt;g;uids;pos;mt] each xc
    ]];
  `ids`ds`freq`Y`n`start`X!(uids;gds;freq;ym;nv;stv;xmap)
 };

.fc.unpanel:{[p;m;names]
  .fc.validate[$[99h=type p; all `ids`ds`freq`Y`n`start`X in key p; 0b]; "P must be a panel dictionary"];
  uids:p`ids; gds:p`ds; stv:p`start; nv:p`n;
  ni:count uids; nt:count gds;
  nms:$[-11h=type names; enlist names;
        11h=type names; names;
        [.fc.validate[0b; "names must be a symbol or symbol list"]; 0#`]];
  .fc.validate[0<count nms; "names must be non-empty"];
  .fc.validate[(count nms)=count distinct nms; "names must be unique"];
  .fc.validate[not any nms in `id`ds; "names must not collide with id or ds"];
  .fc.validate[(0h=type m) and 0<count m; "M must be a non-empty matrix or list of matrices"];
  is_single:(1=count nms) and (nt=count m) and all 9h=type each m;
  mats:$[is_single; enlist m; m];
  .fc.validate[(count mats)=count nms; "M and names length mismatch"];
  {[nt;ni;mat]
    ok:(0h=type mat) and (nt=count mat) and all {(9h=type x) and y=count x}[;ni] each mat;
    .fc.validate[ok; "each matrix in M must be T x N float"];
   }[nt;ni] each mats;
  idxs:{x+til y}'[stv;nv];
  out_ids:raze {[u;ix] (count ix)#u}'[uids;idxs];
  out_ds:raze gds each idxs;
  cols_v:{[idxs;ni;mat] raze {[mat;i;ix] mat[ix;i]}[mat]'[til ni;idxs]}[idxs;ni] each mats;
  flip (`id`ds,nms)!(out_ids;out_ds),cols_v
 };

.fc._is_level:{[s]
  if[0=count s; :0b];
  ep:where s in "eE";
  if[1<count ep; :0b];
  if[1=count ep;
    i:first ep;
    exp_s:(i+1)_s;
    if[(0<count exp_s) and (first exp_s) in "+-"; exp_s:1_exp_s];
    if[(0=count exp_s) or not all exp_s in "0123456789"; :0b];
    s:i#s];
  if[(0=count s) or not all s in "0123456789."; :0b];
  if[(not any s in "0123456789") or 1<sum s="."; :0b];
  not ("."=first s) or "."=last s
 };

.fc._conv_name:{[dir;sym]
  cfg:$[dir~`to;
    (`id;`unique_id;"_lo_";"_hi_";"-lo-";"-hi-");
    (`unique_id;`id;"-lo-";"-hi-";"_lo_";"_hi_")];
  if[sym~cfg 0; :cfg 1];
  s:string sym;
  lo:ss[s;cfg 2]; hi:ss[s;cfg 3];
  pl:$[count lo; last lo; -1];
  ph:$[count hi; last hi; -1];
  p:pl|ph;
  if[p>0;
    if[.fc._is_level (p+4)_s;
      sep:$[p=pl; cfg 4; cfg 5];
      :`$(p#s),sep,(p+4)_s]];
  sym
 };

.fc._rename_ref:{[dir;x]
  tx:type x;
  if[-11h=tx; :.fc._conv_name[dir;x]];
  if[11h=tx; :.fc._conv_name[dir] each x];
  if[98h=tx;
    nc:.fc._conv_name[dir] each cols x;
    .fc.validate[(count nc)=count distinct nc; "column name collision"];
    :nc xcol x];
  .fc.validate[0b; "expected table, symbol, or symbol list"];
  x
 };

.fc.to_ref_names:{[x] .fc._rename_ref[`to;x]};
.fc.from_ref_names:{[x] .fc._rename_ref[`from;x]};
