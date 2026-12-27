/ lag_transforms.q — Lag and 19 lag-transform specs in batch and update form (.mlf)

.mlf._SEP:enlist "c"$31;

.mlf._KINDS:`lag`rolling_mean`rolling_std`rolling_min`rolling_max`rolling_quantile,
  `seasonal_rolling_mean`seasonal_rolling_std`seasonal_rolling_min`seasonal_rolling_max,
  `seasonal_rolling_quantile`expanding_mean`expanding_std`expanding_min`expanding_max,
  `expanding_quantile`ewm`offset`combine`lookup_lag;

.mlf._check_pos_int:{[v;nm]
  ok:$[(type v) in -6 -7h; (not null v) and v>0; 0b];
  .fc.validate[ok; nm," must be a positive integer"];
  `long$v
 };

.mlf._check_int:{[v;nm]
  ok:$[(type v) in -6 -7h; not null v; 0b];
  .fc.validate[ok; nm," must be an integer"];
  `long$v
 };

.mlf._check_unit_float:{[v;nm]
  ok:$[(type v) in -5 -6 -7 -8 -9h; not null v; 0b];
  .fc.validate[ok; nm," must be numeric"];
  fv:`float$v;
  .fc.validate[(not 0w=abs fv) and (fv>=0f) and (fv-1f)<=0f; nm," must be in [0, 1]"];
  fv
 };

.mlf._check_roll_opts:{[opts]
  if[(::)~opts; :0N];
  o:.fc._opts[opts; enlist `min_samples];
  if[not `min_samples in key o; :0N];
  ms:o`min_samples;
  if[(::)~ms; :0N];
  if[(type ms) in -6 -7h; if[null ms; :0N]];
  .mlf._check_pos_int[ms; "min_samples"]
 };

.mlf._check_empty_opts:{[opts]
  if[(::)~opts; :(0#`)!()];
  .fc._opts[opts; 0#`]
 };

.mlf._check_ms_field:{[ms]
  if[(type ms) in -6 -7h;
    if[null ms; :1b];
    .fc.validate[ms>0; "min_samples must be a positive integer"];
    :1b];
  .fc.validate[0b; "min_samples must be null or a positive integer"];
  0b
 };

.mlf._check_spec:{[spec;nm]
  ok:$[99h=type spec;
    $[`kind in key spec;
      $[-11h=type spec`kind; (spec`kind) in .mlf._KINDS; 0b];
      0b];
    0b];
  .fc.validate[ok; nm," must be a valid lag transform spec"];
  k:spec`kind;
  ks:key spec;
  if[k in `rolling_mean`rolling_std`rolling_min`rolling_max`rolling_quantile;
    .fc.validate[all `window_size`min_samples in ks; nm," missing rolling parameters"];
    .mlf._check_pos_int[spec`window_size; "window_size"];
    .mlf._check_ms_field spec`min_samples;
    if[k~`rolling_quantile;
      .fc.validate[`p in ks; nm," missing p"];
      .mlf._check_unit_float[spec`p; "p"]]];
  if[k in `seasonal_rolling_mean`seasonal_rolling_std`seasonal_rolling_min`seasonal_rolling_max`seasonal_rolling_quantile;
    .fc.validate[all `season_length`window_size`min_samples in ks; nm," missing seasonal rolling parameters"];
    .mlf._check_pos_int[spec`season_length; "season_length"];
    .mlf._check_pos_int[spec`window_size; "window_size"];
    .mlf._check_ms_field spec`min_samples;
    if[k~`seasonal_rolling_quantile;
      .fc.validate[`p in ks; nm," missing p"];
      .mlf._check_unit_float[spec`p; "p"]]];
  if[k~`expanding_quantile;
    .fc.validate[`p in ks; nm," missing p"];
    .mlf._check_unit_float[spec`p; "p"]];
  if[k~`ewm;
    .fc.validate[`alpha in ks; nm," missing alpha"];
    .mlf._check_unit_float[spec`alpha; "alpha"]];
  if[k~`offset;
    .fc.validate[all `tfm`n in ks; nm," missing offset parameters"];
    .mlf._check_spec[spec`tfm; nm];
    .mlf._check_int[spec`n; "n"]];
  if[k~`combine;
    .fc.validate[all `tfm1`tfm2`op`op_name in ks; nm," missing combine parameters"];
    .mlf._check_spec[spec`tfm1; nm];
    .mlf._check_spec[spec`tfm2; nm];
    .fc.validate[.fc._is_callable spec`op; nm," combine op must be callable"];
    .fc.validate[(10h=type spec`op_name) and 0<count spec`op_name; nm," combine op_name must be a non-empty string"]];
  if[k~`lookup_lag;
    .fc.validate[`partition_by in ks; nm," missing partition_by"];
    pb:spec`partition_by;
    .fc.validate[(11h=type pb) and (0<count pb) and not any null pb; nm," invalid partition_by"]];
  spec
 };

.mlf._fmt_num:{[v]
  s:.fc._fmt_sig15 `float$v;
  if[not any s in ".eE"; s:s,".0"];
  s
 };

.mlf._resolve_op:{[op]
  if[-11h=type op;
    if[op~`add; :(`fn`name!(+; "add"))];
    if[op~`sub; :(`fn`name!(-; "sub"))];
    if[op~`mul; :(`fn`name!(*; "mul"))];
    if[op~`truediv; :(`fn`name!(%; "truediv"))];
    .fc.validate[0b; "unknown combine operator symbol: ",string op]];
  .fc.validate[.fc._is_callable op; "op must be a binary operator or one of add, sub, mul, truediv"];
  if[op~(+); :(`fn`name!(+; "add"))];
  if[op~(-); :(`fn`name!(-; "sub"))];
  if[op~(*); :(`fn`name!(*; "mul"))];
  if[op~(%); :(`fn`name!(%; "truediv"))];
  `fn`name!(op; "custom")
 };

/ ---------------------------------------------------------------------------
/ Public constructors (plain lag + 19 lag transforms)
/ ---------------------------------------------------------------------------

.mlf.lag:{[opts]
  .mlf._check_empty_opts opts;
  (enlist `kind)!enlist `lag
 };

.mlf.rolling_mean:{[window;opts]
  w:.mlf._check_pos_int[window; "window"];
  ms:.mlf._check_roll_opts opts;
  `kind`window_size`min_samples!(`rolling_mean; w; ms)
 };

.mlf.rolling_std:{[window;opts]
  w:.mlf._check_pos_int[window; "window"];
  ms:.mlf._check_roll_opts opts;
  `kind`window_size`min_samples!(`rolling_std; w; ms)
 };

.mlf.rolling_min:{[window;opts]
  w:.mlf._check_pos_int[window; "window"];
  ms:.mlf._check_roll_opts opts;
  `kind`window_size`min_samples!(`rolling_min; w; ms)
 };

.mlf.rolling_max:{[window;opts]
  w:.mlf._check_pos_int[window; "window"];
  ms:.mlf._check_roll_opts opts;
  `kind`window_size`min_samples!(`rolling_max; w; ms)
 };

.mlf.rolling_quantile:{[p;window;opts]
  pf:.mlf._check_unit_float[p; "p"];
  w:.mlf._check_pos_int[window; "window"];
  ms:.mlf._check_roll_opts opts;
  `kind`p`window_size`min_samples!(`rolling_quantile; pf; w; ms)
 };

.mlf.seasonal_rolling_mean:{[season_length;window;opts]
  sl:.mlf._check_pos_int[season_length; "season_length"];
  w:.mlf._check_pos_int[window; "window"];
  ms:.mlf._check_roll_opts opts;
  `kind`season_length`window_size`min_samples!(`seasonal_rolling_mean; sl; w; ms)
 };

.mlf.seasonal_rolling_std:{[season_length;window;opts]
  sl:.mlf._check_pos_int[season_length; "season_length"];
  w:.mlf._check_pos_int[window; "window"];
  ms:.mlf._check_roll_opts opts;
  `kind`season_length`window_size`min_samples!(`seasonal_rolling_std; sl; w; ms)
 };

.mlf.seasonal_rolling_min:{[season_length;window;opts]
  sl:.mlf._check_pos_int[season_length; "season_length"];
  w:.mlf._check_pos_int[window; "window"];
  ms:.mlf._check_roll_opts opts;
  `kind`season_length`window_size`min_samples!(`seasonal_rolling_min; sl; w; ms)
 };

.mlf.seasonal_rolling_max:{[season_length;window;opts]
  sl:.mlf._check_pos_int[season_length; "season_length"];
  w:.mlf._check_pos_int[window; "window"];
  ms:.mlf._check_roll_opts opts;
  `kind`season_length`window_size`min_samples!(`seasonal_rolling_max; sl; w; ms)
 };

.mlf.seasonal_rolling_quantile:{[p;season_length;window;opts]
  pf:.mlf._check_unit_float[p; "p"];
  sl:.mlf._check_pos_int[season_length; "season_length"];
  w:.mlf._check_pos_int[window; "window"];
  ms:.mlf._check_roll_opts opts;
  `kind`p`season_length`window_size`min_samples!(`seasonal_rolling_quantile; pf; sl; w; ms)
 };

.mlf.expanding_mean:{[opts]
  .mlf._check_empty_opts opts;
  (enlist `kind)!enlist `expanding_mean
 };

.mlf.expanding_std:{[opts]
  .mlf._check_empty_opts opts;
  (enlist `kind)!enlist `expanding_std
 };

.mlf.expanding_min:{[opts]
  .mlf._check_empty_opts opts;
  (enlist `kind)!enlist `expanding_min
 };

.mlf.expanding_max:{[opts]
  .mlf._check_empty_opts opts;
  (enlist `kind)!enlist `expanding_max
 };

.mlf.expanding_quantile:{[p]
  pf:.mlf._check_unit_float[p; "p"];
  `kind`p!(`expanding_quantile; pf)
 };

.mlf.ewm:{[alpha]
  af:.mlf._check_unit_float[alpha; "alpha"];
  `kind`alpha!(`ewm; af)
 };

.mlf.offset:{[spec;n]
  s:.mlf._check_spec[spec; "spec"];
  nl:.mlf._check_int[n; "n"];
  `kind`tfm`n!(`offset; s; nl)
 };

.mlf.combine:{[spec1;spec2;op]
  s1:.mlf._check_spec[spec1; "spec1"];
  s2:.mlf._check_spec[spec2; "spec2"];
  ro:.mlf._resolve_op op;
  `kind`tfm1`tfm2`op`op_name!(`combine; s1; s2; ro`fn; ro`name)
 };

.mlf.lookup_lag:{[partition_by]
  .fc.validate[not (::)~partition_by; "LookupLag requires partition_by"];
  raw:$[99h=type partition_by;
    [o:.fc._opts[partition_by; enlist `partition_by];
     .fc.validate[`partition_by in key o; "LookupLag requires partition_by"];
     o`partition_by];
    partition_by];
  cols_p:.fc._norm_syms[raw; "partition_by"];
  .fc.validate[(0<count cols_p) and not any null cols_p; "LookupLag requires non-empty partition_by without nulls"];
  `kind`partition_by!(`lookup_lag; distinct cols_p)
 };

/ ---------------------------------------------------------------------------
/ Feature naming (matches mlforecast 1.1.0 _get_name)
/ ---------------------------------------------------------------------------

.mlf._ms_sfx:{[ms] $[null ms; ""; "_min_samples",string ms]};

.mlf.feature_name:{[spec;lag]
  s:.mlf._check_spec[spec; "spec"];
  l:.mlf._check_pos_int[lag; "lag"];
  k:s`kind;
  if[k~`lag; :`$"lag",string l];
  if[k~`offset;
    el:l+s`n;
    .fc.validate[el>=1; "Offset effective lag must be >= 1"];
    :.mlf.feature_name[s`tfm; el]];
  if[k~`combine;
    n1:string .mlf.feature_name[s`tfm1; l];
    n2:string .mlf.feature_name[s`tfm2; l];
    :`$n1,"_",(s`op_name),"_",n2];
  if[k~`lookup_lag;
    :`$"partby_",("__" sv string s`partition_by),"_lookup_lag",string l];
  if[k~`ewm;
    :`$"exponentially_weighted_mean_lag",string[l],"_alpha",.mlf._fmt_num s`alpha];
  if[k~`expanding_quantile;
    :`$"expanding_quantile_lag",string[l],"_p",.mlf._fmt_num s`p];
  if[k in `expanding_mean`expanding_std`expanding_min`expanding_max;
    :`$(string k),"_lag",string l];
  if[k~`rolling_quantile;
    :`$"rolling_quantile_lag",string[l],"_p",.mlf._fmt_num[s`p],"_window_size",string[s`window_size],.mlf._ms_sfx s`min_samples];
  if[k in `rolling_mean`rolling_std`rolling_min`rolling_max;
    :`$(string k),"_lag",string[l],"_window_size",string[s`window_size],.mlf._ms_sfx s`min_samples];
  if[k~`seasonal_rolling_quantile;
    :`$"seasonal_rolling_quantile_lag",string[l],"_p",.mlf._fmt_num[s`p],
      "_season_length",string[s`season_length],"_window_size",string[s`window_size],.mlf._ms_sfx s`min_samples];
  `$(string k),"_lag",string[l],"_season_length",string[s`season_length],
    "_window_size",string[s`window_size],.mlf._ms_sfx s`min_samples
 };

/ ---------------------------------------------------------------------------
/ Sorted-window helpers (O(n*w) rolling, O(n^2) expanding_quantile; heap replaces only if a benchmark asks)
/ ---------------------------------------------------------------------------

.mlf._sw_ins:{[s;v]
  if[0=count s; :enlist v];
  i:1+s bin v;
  (i#s),v,i _ s
 };

.mlf._sw_del:{[s;v]
  i:s?v;
  (i#s),(i+1)_ s
 };

.mlf._rolling_quantile_vec:{[y;p;w;eff_ms]
  n:count y;
  if[0=n; :0#0f];
  out:n#0n;
  sw:0#0f;
  nc:0;
  i:0;
  while[i<n;
    v:y i;
    $[null v; nc+:1; sw:.mlf._sw_ins[sw; v]];
    if[i>=w;
      ov:y i-w;
      $[null ov; nc-:1; sw:.mlf._sw_del[sw; ov]]];
    if[(0=nc) and eff_ms<=count sw;
      out[i]:.fc._quantile_one[sw; count sw; p]];
    i+:1];
  out
 };

/ ---------------------------------------------------------------------------
/ Lag-0 rolling helpers over q natives (mavg, mdev, mmin, mmax, msum)
/ ---------------------------------------------------------------------------

.mlf._eff_ms:{[w;ms] $[null ms; w; w&ms]};

.mlf._mask_roll_nan:{[out;y;w]
  if[any null y; out[where 0<msum[w; null y]]:0n];
  out
 };

.mlf._roll_vec:{[k;y;w;ms;p]
  n:count y;
  if[0=n; :0#0f];
  ems:.mlf._eff_ms[w; ms];
  if[k~`rolling_quantile; :.mlf._rolling_quantile_vec[y; p; w; ems]];
  if[k~`rolling_std;
    sms:2|ems;
    if[(w<2) or n<sms; :n#0n];
    fi:first where not null y;
    if[null fi; :n#0n];
    ys:y-y fi;
    cnt:w&1+til n;
    corr:sqrt (`float$cnt)%`float$1|cnt-1;
    out:(mdev[w; ys])*corr;
    out[til (sms-1)&n]:0n;
    out:.mlf._mask_roll_nan[out; y; w];
    rng:(mmax[w; ys])-mmin[w; ys];
    mag:maxs abs ys;
    has_nan:$[any null y; 0<msum[w; null y]; n#0b];
    bad:where (not has_nan) and ((til n)>=sms-1) and (null out) or mag>1e2*rng;
    if[0<count bad;
      out[bad]:{[y;w;sms;i]
        si:0|1+i-w;
        .mlf._stat_slice[`rolling_std; y si+til 1+i-si; sms; 0f]
       }[y;w;sms] each bad];
    :out];
  out:$[k~`rolling_mean; mavg[w; y];
        k~`rolling_min; mmin[w; y];
        mmax[w; y]];
  out[til (ems-1)&n]:0n;
  out:.mlf._mask_roll_nan[out; y; w];
  if[k~`rolling_mean;
    has_nan:$[any null y; 0<msum[w; null y]; n#0b];
    risk:(maxs abs y)>1e8*1e-300|abs out;
    bad_m:where (not has_nan) and ((til n)>=ems-1) and (null out) or risk;
    if[0<count bad_m;
      out[bad_m]:{[y;w;ems;i]
        si:0|1+i-w;
        .mlf._stat_slice[`rolling_mean; y si+til 1+i-si; ems; 0f]
       }[y;w;ems] each bad_m]];
  out
 };

.mlf._seasonal_roll_vec:{[rk;y;sl;w;ms;p]
  n:count y;
  if[0=n; :0#0f];
  out:n#0n;
  ph:0;
  lim:sl&n;
  while[ph<lim;
    cnt:1+((n-1)-ph) div sl;
    ix:ph+sl*til cnt;
    out[ix]:.mlf._roll_vec[rk; y ix; w; ms; p];
    ph+:1];
  out
 };

.mlf._stat_slice:{[rk;vals;ems;p]
  k:count vals;
  if[rk~`rolling_std;
    if[(k<2|ems) or any null vals; :0n];
    z:vals-first vals;
    d:z-avg z;
    :sqrt (sum d*d)%`float$k-1];
  if[(k<ems) or (0=k) or any null vals; :0n];
  if[rk~`rolling_mean; :avg vals];
  if[rk~`rolling_min; :min vals];
  if[rk~`rolling_max; :max vals];
  s:asc vals;
  .fc._quantile_one[s; k; p]
 };

.mlf._roll_kind:{[k]
  if[k~`seasonal_rolling_mean; :`rolling_mean];
  if[k~`seasonal_rolling_std; :`rolling_std];
  if[k~`seasonal_rolling_min; :`rolling_min];
  if[k~`seasonal_rolling_max; :`rolling_max];
  if[k~`seasonal_rolling_quantile; :`rolling_quantile];
  k
 };

/ ---------------------------------------------------------------------------
/ Context and LookupLag key helpers
/ ---------------------------------------------------------------------------

.mlf._extract_y:{[ctx]
  .fc.validate[$[99h=type ctx; `y in key ctx; 0b]; "ctx must be a dictionary with key y"];
  yv:ctx`y;
  .fc.validate[(type yv) in 5 6 7 8 9h; "ctx`y must be a numeric vector"];
  `float$yv
 };

.mlf._get_part_col:{[ctx;col;n]
  if[`X in key ctx;
    if[99h=type ctx`X;
      if[col in key ctx`X;
        v:(ctx`X) col;
        .fc.validate[(0<=type v) and n=count v; "partition column length mismatch: ",string col];
        :v]]];
  if[col in key ctx;
    v:ctx col;
    .fc.validate[(0<=type v) and n=count v; "partition column length mismatch: ",string col];
    :v];
  .fc.validate[0b; "missing partition column: ",string col];
  ()
 };

.mlf._get_fut_part_val:{[fctx;col]
  .fc.validate[99h=type fctx; "missing partition column: ",string col];
  if[`X in key fctx;
    if[99h=type fctx`X;
      if[col in key fctx`X; :(fctx`X) col]]];
  if[col in key fctx; :fctx col];
  .fc.validate[0b; "missing partition column: ",string col];
  (::)
 };

.mlf._lkp_is_null:{[v]
  $[(type v)<0; null v; 0b]
 };

.mlf._lkp_norm_atom:{[v]
  tv:type v;
  if[tv in -5 -6 -7h; :`long$v];
  if[tv in -8 -9h;
    f:`float$v;
    if[(not null f) and (0w>abs f) and (9e15>abs f) and f=`float$`long$f; :`long$f];
    :0x0 vs f];
  if[-10h=tv; :enlist v];
  v
 };

.mlf._lkp_encode_col:{[v]
  tv:type v;
  if[tv in 5 6 7h;
    :(null v; {`$"i:",string `long$x} each v)];
  if[tv=11h;
    :(null v; {`$"y:",-3!x} each v)];
  if[tv=10h;
    :(null v; {`$"s:",-3!enlist x} each v)];
  if[tv in 8 9h;
    nm:null v;
    enc:{[x]
      f:`float$x;
      if[(not null f) and (0w>abs f) and (9e15>abs f) and f=`float$`long$f; :`$"i:",string `long$f];
      `$"f:",raze string 0x0 vs f
     } each v;
    :(nm; enc)];
  nm:$[tv=0h; .mlf._lkp_is_null each v; null v];
  enc:{[x]
    nv:.mlf._lkp_norm_atom x;
    `$"g:",-3!nv
   } each v;
  (nm; enc)
 };

.mlf._lkp_encode_atom:{[v]
  if[.mlf._lkp_is_null v; :(1b; `)];
  tv:type v;
  if[tv in -5 -6 -7h; :(0b; `$"i:",string `long$v)];
  if[tv=-11h; :(0b; `$"y:",-3!v)];
  if[tv in -8 -9h;
    f:`float$v;
    if[(0w>abs f) and (9e15>abs f) and f=`float$`long$f; :(0b; `$"i:",string `long$f)];
    :(0b; `$"f:",raze string 0x0 vs f)];
  if[tv in -10 10h; :(0b; `$"s:",-3!$[-10h=tv; enlist v; v])];
  (0b; `$"g:",-3!.mlf._lkp_norm_atom v)
 };

.mlf._batch_keys:{[ctx;pcols;n]
  if[0=n; :`keys`nulls!(0#`; 0#0b)];
  if[1=count pcols;
    e:.mlf._lkp_encode_col .mlf._get_part_col[ctx; first pcols; n];
    :`keys`nulls!(e 1; e 0)];
  es:{[ctx;n;c] .mlf._lkp_encode_col .mlf._get_part_col[ctx; c; n]}[ctx;n] each pcols;
  nm:(|) over es[;0];
  ks:{`$-3!x} each flip es[;1];
  `keys`nulls!(ks; nm)
 };

.mlf._fut_key:{[fctx;pcols]
  if[1=count pcols;
    e:.mlf._lkp_encode_atom .mlf._get_fut_part_val[fctx; first pcols];
    :`key`is_null!(e 1; e 0)];
  es:{[fctx;c] .mlf._lkp_encode_atom .mlf._get_fut_part_val[fctx; c]}[fctx] each pcols;
  if[any es[;0]; :`key`is_null!(`; 1b)];
  `key`is_null!(`$-3!es[;1]; 0b)
 };

/ ---------------------------------------------------------------------------
/ Expanding and EWM batch + state helpers
/ ---------------------------------------------------------------------------

.mlf._mask_exp_nan:{[out;y]
  if[any null y;
    fn:first where null y;
    out[fn+til (count y)-fn]:0n];
  out
 };

.mlf._apply_exp_std:{[y;lag]
  n:count y;
  out:n#0n;
  m:0|1+n-lag;
  cnt:0; mn:0f; m2:0f; hn:0b;
  scnt:0; smn:0f; sm2:0f; shn:0b;
  i:0;
  while[i<n;
    v:y i;
    $[hn or (null v) or 0w=abs v;
      [hn:1b; cnt+:1; mn:0n; m2:0n];
      [cnt+:1; d:v-mn; nmn:mn+d%`float$cnt; nm2:m2+d*(v-nmn);
       $[(null nmn) or (null nm2) or (0w=abs d) or (0w=abs nmn) or 0w=abs nm2;
         [hn:1b; mn:0n; m2:0n];
         [mn:nmn; m2:0f|nm2; if[cnt>1; out[i]:sqrt m2%`float$cnt-1]]]]];
    if[i=m-1; scnt:cnt; smn:mn; sm2:m2; shn:hn];
    i+:1];
  vals:lag xprev out;
  st:`lag`cnt`mean`m2`has_null`qbuf!(lag; scnt; smn; sm2; shn; m _ y);
  `values`state!(vals; st)
 };

.mlf._apply_exp_quantile:{[y;lag;p]
  n:count y;
  out:n#0n;
  m:0|1+n-lag;
  sw:0#0f; hn:0b;
  ssw:0#0f; shn:0b;
  i:0;
  while[i<n;
    v:y i;
    $[hn or null v;
      hn:1b;
      [sw:.mlf._sw_ins[sw; v];
       out[i]:.fc._quantile_one[sw; count sw; p]]];
    if[i=m-1; ssw:sw; shn:hn];
    i+:1];
  vals:lag xprev out;
  st:`lag`sorted`has_null`qbuf!(lag; ssw; shn; m _ y);
  `values`state!(vals; st)
 };

/ ---------------------------------------------------------------------------
/ Core dispatch: .mlf._apply_lag_tfm[spec;lag;ctx]
/ ---------------------------------------------------------------------------

.mlf._apply_lag_tfm:{[spec;lag;ctx]
  s:.mlf._check_spec[spec; "spec"];
  l:.mlf._check_pos_int[lag; "lag"];
  k:s`kind;
  if[k~`offset;
    el:l+s`n;
    .fc.validate[el>=1; "Offset effective lag must be >= 1"];
    :.mlf._apply_lag_tfm[s`tfm; el; ctx]];
  if[k~`combine;
    r1:.mlf._apply_lag_tfm[s`tfm1; l; ctx];
    r2:.mlf._apply_lag_tfm[s`tfm2; l; ctx];
    nm:`$(string r1`name),"_",(s`op_name),"_",string r2`name;
    op:s`op;
    out:$[op in (+;-;*;%); op[r1`values; r2`values]; op'[r1`values; r2`values]];
    .fc.validate[((type out) in 1 5 6 7 8 9h) and (count out)=count r1`values;
      "combine operator must return a numeric vector of matching length"];
    :`values`state`name!(`float$out; `s1`s2!(r1`state; r2`state); nm)];
  y:.mlf._extract_y ctx;
  n:count y;
  nm:.mlf.feature_name[s; l];
  if[k~`lag;
    vals:l xprev y;
    st:`lag`buf!(l; (neg l) sublist y);
    :`values`state`name!(vals; st; nm)];
  if[k~`lookup_lag;
    bk_info:.mlf._batch_keys[ctx; s`partition_by; n];
    ks:bk_info`keys; nm_k:bk_info`nulls;
    vals:n#0n;
    bks:(0#`)!();
    ok_ix:where not nm_k;
    if[0<count ok_ix;
      g:group ks ok_ix;
      gks:key g;
      i:0;
      while[i<count gks;
        bk:gks i;
        ix:ok_ix g bk;
        yv:y ix;
        vals[ix]:l xprev yv;
        bks[bk]:(neg l) sublist yv;
        i+:1]];
    st:`lag`buckets!(l; bks);
    :`values`state`name!(vals; st; nm)];
  if[k in `rolling_mean`rolling_std`rolling_min`rolling_max`rolling_quantile;
    w:s`window_size;
    ms:s`min_samples;
    p:$[k~`rolling_quantile; s`p; 0f];
    vals:l xprev .mlf._roll_vec[k; y; w; ms; p];
    cap:l+w-1;
    st:`lag`buf!(l; (neg cap) sublist y);
    :`values`state`name!(vals; st; nm)];
  if[k in `seasonal_rolling_mean`seasonal_rolling_std`seasonal_rolling_min`seasonal_rolling_max`seasonal_rolling_quantile;
    sl:s`season_length;
    w:s`window_size;
    ms:s`min_samples;
    p:$[k~`seasonal_rolling_quantile; s`p; 0f];
    rk:.mlf._roll_kind k;
    vals:l xprev .mlf._seasonal_roll_vec[rk; y; sl; w; ms; p];
    cap:l+(w-1)*sl;
    st:`lag`buf!(l; (neg cap) sublist y);
    :`values`state`name!(vals; st; nm)];
  if[k~`expanding_mean;
    out:$[0=n; 0#0f; .mlf._mask_exp_nan[avgs y; y]];
    m:0|1+n-l;
    pref:m#y;
    hn:any null pref;
    st:`lag`cnt`tot`has_null`qbuf!(l; m; $[hn; 0n; sum pref]; hn; m _ y);
    :`values`state`name!(l xprev out; st; nm)];
  if[k~`expanding_std;
    res:.mlf._apply_exp_std[y; l];
    :`values`state`name!(res`values; res`state; nm)];
  if[k in `expanding_min`expanding_max;
    fn:$[k~`expanding_min; mins; maxs];
    ag:$[k~`expanding_min; min; max];
    out:$[0=n; 0#0f; .mlf._mask_exp_nan[fn y; y]];
    m:0|1+n-l;
    pref:m#y;
    hn:any null pref;
    hv:0<m;
    st:`lag`has_val`has_null`val`qbuf!(l; hv; hn; $[hv and not hn; ag pref; 0n]; m _ y);
    :`values`state`name!(l xprev out; st; nm)];
  if[k~`expanding_quantile;
    res:.mlf._apply_exp_quantile[y; l; s`p];
    :`values`state`name!(res`values; res`state; nm)];
  / ewm
  em:$[0=n; 0#0f;
       null first y; n#0n;
       any null y; [fn:first where null y; ema[s`alpha; fn#y],(n-fn)#0n];
       ema[s`alpha; y]];
  m:0|1+n-l;
  hv:0<m;
  st:`lag`has_val`val`qbuf!(l; hv; $[hv; em m-1; 0n]; m _ y);
  `values`state`name!(l xprev em; st; nm)
 };

/ ---------------------------------------------------------------------------
/ Core dispatch: .mlf._update_lag_tfm[spec;state;ynew;fctx]
/ Evaluates feature for the next step from current state + fctx, then advances
/ state with (ynew, fctx). Returns `value`state!(val; new_state).
/ ---------------------------------------------------------------------------

.mlf._update_lag_tfm:{[spec;state;ynew;fctx]
  s:.mlf._check_spec[spec; "spec"];
  k:s`kind;
  if[k~`offset; :.mlf._update_lag_tfm[s`tfm; state; ynew; fctx]];
  if[k~`combine;
    u1:.mlf._update_lag_tfm[s`tfm1; state`s1; ynew; fctx];
    u2:.mlf._update_lag_tfm[s`tfm2; state`s2; ynew; fctx];
    val:(s`op)[u1`value; u2`value];
    .fc.validate[(0>type val) and abs[type val] in 1 5 6 7 8 9h;
      "combine operator must return a numeric scalar"];
    :`value`state!(`float$val; `s1`s2!(u1`state; u2`state))];
  yn:`float$ynew;
  l:state`lag;
  if[k~`lag;
    buf:state`buf;
    val:$[l<=count buf; buf (count buf)-l; 0n];
    nbuf:(neg l) sublist buf,yn;
    :`value`state!(val; `lag`buf!(l; nbuf))];
  if[k~`lookup_lag;
    fk:.mlf._fut_key[fctx; s`partition_by];
    bks:state`buckets;
    if[fk`is_null; :`value`state!(0n; `lag`buckets!(l; bks))];
    bk:fk`key;
    hist:$[bk in key bks; bks bk; 0#0f];
    val:$[l<=count hist; hist (count hist)-l; 0n];
    bks[bk]:(neg l) sublist hist,yn;
    :`value`state!(val; `lag`buckets!(l; bks))];
  if[k in `rolling_mean`rolling_std`rolling_min`rolling_max`rolling_quantile;
    w:s`window_size;
    ems:.mlf._eff_ms[w; s`min_samples];
    p:$[k~`rolling_quantile; s`p; 0f];
    buf:state`buf;
    bl:count buf;
    ei:bl-l;
    val:$[ei<0; 0n;
      [si:0|1+ei-w;
       .mlf._stat_slice[k; buf si+til 1+ei-si; ems; p]]];
    cap:l+w-1;
    nbuf:(neg cap) sublist buf,yn;
    :`value`state!(val; `lag`buf!(l; nbuf))];
  if[k in `seasonal_rolling_mean`seasonal_rolling_std`seasonal_rolling_min`seasonal_rolling_max`seasonal_rolling_quantile;
    sl:s`season_length;
    w:s`window_size;
    ems:.mlf._eff_ms[w; s`min_samples];
    p:$[k~`seasonal_rolling_quantile; s`p; 0f];
    rk:.mlf._roll_kind k;
    buf:state`buf;
    bl:count buf;
    cnt:$[bl<l; 0; w&1+(bl-l) div sl];
    ix:$[0=cnt; 0#0; reverse (bl-l)-sl*til cnt];
    val:$[0=count ix; 0n; .mlf._stat_slice[rk; buf ix; ems; p]];
    cap:l+(w-1)*sl;
    nbuf:(neg cap) sublist buf,yn;
    :`value`state!(val; `lag`buf!(l; nbuf))];
  if[k~`expanding_mean;
    cnt:state`cnt; tot:state`tot; hn:state`has_null;
    val:$[hn or 0=cnt; 0n; tot%`float$cnt];
    qb:(state`qbuf),yn;
    if[l<=count qb;
      v:first qb; qb:1_qb;
      cnt+:1;
      $[hn or null v; [hn:1b; tot:0n]; tot+:v]];
    :`value`state!(val; `lag`cnt`tot`has_null`qbuf!(l; cnt; tot; hn; qb))];
  if[k~`expanding_std;
    cnt:state`cnt; mn:state`mean; m2:state`m2; hn:state`has_null;
    val:$[hn or cnt<2; 0n; sqrt m2%`float$cnt-1];
    qb:(state`qbuf),yn;
    if[l<=count qb;
      v:first qb; qb:1_qb;
      $[hn or (null v) or 0w=abs v;
        [hn:1b; cnt+:1; mn:0n; m2:0n];
        [cnt+:1; d:v-mn; nmn:mn+d%`float$cnt; nm2:m2+d*(v-nmn);
         $[(null nmn) or (null nm2) or (0w=abs d) or (0w=abs nmn) or 0w=abs nm2;
           [hn:1b; mn:0n; m2:0n];
           [mn:nmn; m2:0f|nm2]]]]];
    :`value`state!(val; `lag`cnt`mean`m2`has_null`qbuf!(l; cnt; mn; m2; hn; qb))];
  if[k in `expanding_min`expanding_max;
    hv:state`has_val; hn:state`has_null; cv:state`val;
    val:$[hn or not hv; 0n; cv];
    qb:(state`qbuf),yn;
    if[l<=count qb;
      v:first qb; qb:1_qb;
      $[hn or null v;
        [hn:1b; hv:1b; cv:0n];
        [cv:$[hv; $[k~`expanding_min; cv&v; cv|v]; v]; hv:1b]]];
    :`value`state!(val; `lag`has_val`has_null`val`qbuf!(l; hv; hn; cv; qb))];
  if[k~`expanding_quantile;
    sw:state`sorted; hn:state`has_null;
    val:$[hn or 0=count sw; 0n; .fc._quantile_one[sw; count sw; s`p]];
    qb:(state`qbuf),yn;
    if[l<=count qb;
      v:first qb; qb:1_qb;
      $[hn or null v; hn:1b; sw:.mlf._sw_ins[sw; v]]];
    :`value`state!(val; `lag`sorted`has_null`qbuf!(l; sw; hn; qb))];
  / ewm
  hv:state`has_val; cv:state`val;
  val:$[hv; cv; 0n];
  qb:(state`qbuf),yn;
  if[l<=count qb;
    v:first qb; qb:1_qb;
    cv:$[hv; ((s`alpha)*v)+(1f-s`alpha)*cv; v];
    hv:1b];
  `value`state!(val; `lag`has_val`val`qbuf!(l; hv; cv; qb))
 };
