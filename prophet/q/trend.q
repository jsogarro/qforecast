/ trend.q — Prophet model spec, scaling, changepoints, growth init, and trend functions

.prophet._MODEL_OPTS:`growth`changepoints`n_changepoints`changepoint_range`yearly_seasonality`weekly_seasonality`daily_seasonality`holidays`seasonality_mode`seasonality_prior_scale`holidays_prior_scale`changepoint_prior_scale`mcmc_samples`interval_width`uncertainty_samples`scaling`holidays_mode;

.prophet._BASE_RESERVED:`trend`additive_terms`daily`weekly`yearly`holidays`zeros`extra_regressors_additive`yhat`extra_regressors_multiplicative`multiplicative_terms;
.prophet._RESERVED_NAMES:.prophet._BASE_RESERVED,(`$(string .prophet._BASE_RESERVED),\:"_lower"),(`$(string .prophet._BASE_RESERVED),\:"_upper"),`ds`y`cap`floor`y_scaled`cap_scaled;

.prophet._is_num_atom:{[x]
  if[not (type x) in -5 -6 -7 -8 -9h; :0b];
  (not null x) and 0w>abs `float$x
 };

.prophet._is_int_atom:{[x]
  ((type x) in -5 -6 -7h) and not null x
 };

.prophet._is_num_vec:{[x]
  (type x) in 5 6 7 8 9h
 };

.prophet._is_time_vec:{[x]
  (type x) in 12 14h
 };

/ Round non-negative floats half-to-even to match numpy.round on linspace indices.
.prophet._round_even:{[x]
  f:floor x;
  d:x-f;
  f+?[d>0.5; 1; ?[d<0.5; 0; `long$1=f mod 2]]
 };

.prophet._set_cols:{[t;d]
  flip (flip t),d
 };

.prophet._check_name:{[nm]
  s:$[-11h=type nm; string nm; 10h=type nm; nm; ""];
  .fc.validate[0<count s; "component name must be a non-empty symbol or string"];
  .fc.validate[not s like "*_delim_*"; "name cannot contain _delim_: ",s];
  .fc.validate[not (`$s) in .prophet._RESERVED_NAMES; "name is reserved: ",s];
  1b
 };

.prophet._check_seasonality_arg:{[v;lbl]
  if[`auto~v; :`auto];
  if[-1h=type v; :v];
  if[.prophet._is_int_atom v;
    .fc.validate[0<=`long$v; lbl," must be non-negative"];
    :`long$v];
  .fc.validate[0b; lbl," must be `auto, boolean, or non-negative integer"];
  `auto
 };

.prophet._check_changepoint_range:{[cr]
  if[.prophet._is_num_atom cr;
    f:`float$cr;
    .fc.validate[(f>=0f) and f<=1f; "changepoint_range must be in [0, 1]"];
    :f];
  ok:$[(type cr) in 12 14h;
    2=count cr;
    (0h=type cr) and (2=count cr) and all (type each cr) in -12 -14h];
  .fc.validate[ok; "changepoint_range must be a number in [0, 1] or a 2-element date/timestamp pair"];
  p0:cr 0; p1:cr 1;
  .fc.validate[(not null p0) and not null p1; "changepoint_range dates must not be null"];
  .fc.validate[(`timestamp$p0)<`timestamp$p1; "changepoint_range start must be before end"];
  $[(type cr) in 12 14h; cr; (`timestamp$p0; `timestamp$p1)]
 };

.prophet._norm_changepoints:{[cp]
  if[(::)~cp; :(::)];
  if[()~cp; :0#0Np];
  if[(type cp) in -12 -14h;
    .fc.validate[not null cp; "changepoints must not contain nulls"];
    :enlist cp];
  if[(type cp) in 12 14h;
    .fc.validate[not any null cp; "changepoints must not contain nulls"];
    :cp];
  .fc.validate[0b; "changepoints must be a date or timestamp vector"];
  0#0Np
 };

.prophet._check_holidays:{[h]
  if[(::)~h; :(::)];
  .fc.validate[98h=type h; "holidays must be an unkeyed table"];
  .fc.validate[all `holiday`ds in cols h; "holidays must contain holiday and ds columns"];
  .fc.validate[.prophet._is_time_vec h`ds; "holidays ds column must be date or timestamp"];
  .fc.validate[not any null h`ds; "holidays ds must not contain nulls"];
  hc:h`holiday;
  .fc.validate[$[11h=type hc; not any null hc;
    (0h=type hc) and all {(10h=type x) and 0<count x} each hc];
    "holidays holiday column must be non-null symbols or non-empty strings"];
  .prophet._check_name each distinct hc;
  has_lo:`lower_window in cols h;
  has_hi:`upper_window in cols h;
  .fc.validate[has_lo=has_hi; "holidays must have both lower_window and upper_window, or neither"];
  if[has_lo;
    lw:h`lower_window; uw:h`upper_window;
    .fc.validate[((type lw) in 5 6 7h) and (type uw) in 5 6 7h; "holiday windows must be integer vectors"];
    .fc.validate[(not any null lw) and not any null uw; "holiday windows must not contain nulls"];
    if[0<count h;
      .fc.validate[0>=max lw; "holiday lower_window must be <= 0"];
      .fc.validate[0<=min uw; "holiday upper_window must be >= 0"]]];
  if[`prior_scale in cols h;
    ps:h`prior_scale;
    .fc.validate[.prophet._is_num_vec ps; "holidays prior_scale must be numeric"];
    pf:`float$ps;
    nn:pf where not null pf;
    .fc.validate[all (nn>0f) and 0w>nn; "holidays prior_scale must be positive and finite"]];
  h
 };

.prophet._put_reg:{[d;k;v]
  ks:key d;
  if[0=count ks;
    t:flip `prior_scale`standardize`mu`std`mode!(
      enlist v`prior_scale; 1_((::); v`standardize); enlist v`mu; enlist v`std; enlist v`mode);
    :(enlist k)!t];
  t:value d;
  ps_c:t`prior_scale; st_c:t`standardize; mu_c:t`mu; sd_c:t`std; md_c:t`mode;
  ix:ks?k;
  $[ix<count ks;
    [ps_c[ix]:v`prior_scale; st_c:1_@[((::),st_c); 1+ix; :; v`standardize];
     mu_c[ix]:v`mu; sd_c[ix]:v`std; md_c[ix]:v`mode;
     ks!flip `prior_scale`standardize`mu`std`mode!(ps_c; st_c; mu_c; sd_c; md_c)];
    (ks,k)!flip `prior_scale`standardize`mu`std`mode!(
      ps_c,v`prior_scale; 1_((::),st_c,enlist v`standardize); mu_c,v`mu; sd_c,v`std; md_c,v`mode)]
 };

.prophet.model:{[opts]
  o:.fc._opts[opts;.prophet._MODEL_OPTS];
  ks:key o;
  g:$[`growth in ks; o`growth; `linear];
  .fc.validate[(-11h=type g) and g in `linear`logistic`flat; "growth must be `linear, `logistic, or `flat"];
  sc:$[`scaling in ks; o`scaling; `absmax];
  .fc.validate[(-11h=type sc) and sc in `absmax`minmax; "scaling must be `absmax or `minmax"];
  sm:$[`seasonality_mode in ks; o`seasonality_mode; `additive];
  .fc.validate[(-11h=type sm) and sm in `additive`multiplicative; "seasonality_mode must be `additive or `multiplicative"];
  hm:$[`holidays_mode in ks; $[(::)~o`holidays_mode; sm; o`holidays_mode]; sm];
  .fc.validate[(-11h=type hm) and hm in `additive`multiplicative; "holidays_mode must be `additive or `multiplicative"];
  mcmc:$[`mcmc_samples in ks; o`mcmc_samples; 0];
  .fc.validate[.prophet._is_int_atom[mcmc] and 0=`long$mcmc; "mcmc_samples must be 0"];
  sps:$[`seasonality_prior_scale in ks; o`seasonality_prior_scale; 10f];
  .fc.validate[.prophet._is_num_atom[sps] and 0f<`float$sps; "seasonality_prior_scale must be positive"];
  hps:$[`holidays_prior_scale in ks; o`holidays_prior_scale; 10f];
  .fc.validate[.prophet._is_num_atom[hps] and 0f<`float$hps; "holidays_prior_scale must be positive"];
  cps:$[`changepoint_prior_scale in ks; o`changepoint_prior_scale; 0.05];
  .fc.validate[.prophet._is_num_atom[cps] and 0f<`float$cps; "changepoint_prior_scale must be positive"];
  iw:$[`interval_width in ks; o`interval_width; 0.8];
  .fc.validate[.prophet._is_num_atom[iw] and (0f<`float$iw) and 1f>`float$iw; "interval_width must be in (0, 1)"];
  us_raw:$[`uncertainty_samples in ks; o`uncertainty_samples; 1000];
  us:$[0b~us_raw; 0;
    [.fc.validate[.prophet._is_int_atom[us_raw] and 0<=`long$us_raw; "uncertainty_samples must be a non-negative integer"];
     `long$us_raw]];
  ys:.prophet._check_seasonality_arg[$[`yearly_seasonality in ks; o`yearly_seasonality; `auto]; "yearly_seasonality"];
  ws:.prophet._check_seasonality_arg[$[`weekly_seasonality in ks; o`weekly_seasonality; `auto]; "weekly_seasonality"];
  ds_s:.prophet._check_seasonality_arg[$[`daily_seasonality in ks; o`daily_seasonality; `auto]; "daily_seasonality"];
  cr:.prophet._check_changepoint_range[$[`changepoint_range in ks; o`changepoint_range; 0.8]];
  hol:.prophet._check_holidays[$[`holidays in ks; o`holidays; (::)]];
  cp:.prophet._norm_changepoints[$[`changepoints in ks; o`changepoints; (::)]];
  spec_cp:not (::)~cp;
  ncp:$[spec_cp;
    count cp;
    [nv:$[`n_changepoints in ks; o`n_changepoints; 25];
     .fc.validate[.prophet._is_int_atom[nv] and 0<=`long$nv; "n_changepoints must be a non-negative integer"];
     `long$nv]];
  (`growth`changepoints`n_changepoints`specified_changepoints`changepoint_range,
   `yearly_seasonality`weekly_seasonality`daily_seasonality`holidays,
   `seasonality_mode`holidays_mode`seasonality_prior_scale`holidays_prior_scale`changepoint_prior_scale,
   `mcmc_samples`interval_width`uncertainty_samples`scaling,
   `start`t_scale`y_min`y_scale`logistic_floor`changepoints_t`seasonalities`extra_regressors,
   `train_holiday_names`train_component_cols`component_cols`component_modes`history`params)!(
    g; cp; ncp; spec_cp; cr;
    ys; ws; ds_s; hol;
    sm; hm; `float$sps; `float$hps; `float$cps;
    0; `float$iw; us; sc;
    0Np; 0Nn; 0n; 0n; 0b; 0#0f; (0#`)!(); (0#`)!();
    (::); (::); (::); (::); (::); (0#`)!())
 };

.prophet._check_model_dict:{[m]
  .fc.validate[(99h=type m) and all `growth`scaling`changepoint_range`n_changepoints`specified_changepoints in key m;
    "m must be a Prophet model dictionary"];
  1b
 };

.prophet._check_finite_col:{[t;col]
  v:t col;
  .fc.validate[.prophet._is_num_vec v; (string col)," column must be numeric"];
  fv:`float$v;
  .fc.validate[(not any null fv) and not any 0w=abs fv; (string col)," must not contain nulls or infinities"];
  fv
 };

.prophet._setup:{[m;t;init_scales]
  .prophet._check_model_dict m;
  .fc.validate[-1h=type init_scales; "init_scales must be a boolean atom"];
  .fc.validate[(98h=type t) and 0<count t; "t must be a non-empty unkeyed table"];
  .fc.validate[`ds in cols t; "input table must contain ds column"];
  .fc.validate[.prophet._is_time_vec t`ds; "ds column must be date or timestamp"];
  .fc.validate[not any null t`ds; "ds column must not contain nulls"];
  has_y:`y in cols t;
  if[has_y;
    yv_chk:t`y;
    .fc.validate[.prophet._is_num_vec yv_chk; "y column must be numeric"];
    .fc.validate[not any 0w=abs `float$yv_chk; "y column must not contain infinities"]];
  if[init_scales;
    .fc.validate[has_y; "y column required when initializing scales"];
    .fc.validate[not all null t`y; "y column must have non-null values"]];
  rnames:key m`extra_regressors;
  {[t;rn]
    .fc.validate[rn in cols t; "regressor ",string[rn]," missing from table"];
    .prophet._check_finite_col[t; rn];
   }[t] each rnames;
  snames:key m`seasonalities;
  {[m;t;sn]
    cn:(m[`seasonalities; sn])`condition_name;
    if[(-11h=type cn) and not null cn;
      .fc.validate[cn in cols t; "condition ",string[cn]," missing from table"];
      .fc.validate[1h=type t cn; "condition column ",string[cn]," must be boolean"]];
   }[m;t] each snames;
  df:t iasc t`ds;
  if[init_scales;
    yf:`float$df`y;
    if[(m[`growth]~`logistic) and `floor in cols df;
      .fc.validate[`cap in cols df; "cap column required for logistic growth"];
      fl_init:.prophet._check_finite_col[df;`floor];
      cap_init:.prophet._check_finite_col[df;`cap];
      m[`logistic_floor]:1b;
      $[m[`scaling]~`absmax;
        [d_yf:abs yf-fl_init; m[`y_min]:min d_yf; m[`y_scale]:max d_yf];
        [m[`y_min]:min fl_init; m[`y_scale]:(max cap_init)-m`y_min]]];
    if[not (m[`growth]~`logistic) and `floor in cols df;
      m[`logistic_floor]:0b;
      $[m[`scaling]~`absmax;
        [m[`y_min]:0f; m[`y_scale]:max abs yf];
        [m[`y_min]:min yf; m[`y_scale]:(max yf)-m`y_min]]];
    if[(0f=m`y_scale) or null m`y_scale; m[`y_scale]:1f];
    m[`start]:min df`ds;
    ts_all:`timestamp$df`ds;
    t_sc:(max ts_all)-min ts_all;
    .fc.validate[t_sc>0D00:00:00; "ds must span a positive time range"];
    m[`t_scale]:t_sc;
    i:0;
    while[i<count rnames;
      rn:rnames i;
      rp:m[`extra_regressors; rn];
      rv:`float$df rn;
      uv:distinct rv;
      stdz:rp`standardize;
      do_std:$[2>count uv; 0b; stdz~`auto; not all uv in 0 1f; 1b~stdz];
      if[do_std;
        rp[`mu]:avg rv;
        rp[`std]:sdev rv;
        m[`extra_regressors]:.prophet._put_reg[m`extra_regressors; rn; rp]];
      i+:1]];
  if[not init_scales;
    .fc.validate[(not null m`y_scale) and (not null m`t_scale) and not null m`start;
      "model scales are not initialized"]];
  n:count df;
  fl:$[m`logistic_floor;
    [.fc.validate[`floor in cols df; "expected column floor"];
     .prophet._check_finite_col[df;`floor]];
    n#$[m[`scaling]~`absmax; 0f; m`y_min]];
  upd:(enlist `floor)!enlist fl;
  if[m[`growth]~`logistic;
    .fc.validate[`cap in cols df; "cap column required for logistic growth"];
    cap_f:.prophet._check_finite_col[df;`cap];
    .fc.validate[all cap_f>fl; "cap must be greater than floor (which defaults to 0)"];
    upd[`cap]:cap_f;
    upd[`cap_scaled]:(cap_f-fl)%m`y_scale];
  t_vec:(`float$`long$(`timestamp$df`ds)-`timestamp$m`start)%`float$`long$m`t_scale;
  upd[`t]:t_vec;
  if[has_y;
    yf:`float$df`y;
    upd[`y]:yf;
    upd[`y_scaled]:(yf-fl)%m`y_scale];
  j:0;
  while[j<count rnames;
    rn:rnames j;
    rp:m[`extra_regressors; rn];
    upd[rn]:((`float$df rn)-rp`mu)%rp`std;
    j+:1];
  df:.prophet._set_cols[df;upd];
  if[init_scales; m[`history]:df];
  `model`df!(m;df)
 };

.prophet._changepoints:{[m]
  .prophet._check_model_dict m;
  .fc.validate[(98h=type m`history) and 0<count m`history; "model history must be initialized before _changepoints"];
  .fc.validate[(not null m`start) and not null m`t_scale; "model time scale must be initialized before _changepoints"];
  h:m`history;
  hds:h`ds;
  hts:`timestamp$hds;
  cp:$[m`specified_changepoints;
    [c:m`changepoints;
     if[0<count c;
       cts:`timestamp$c;
       .fc.validate[((min cts)>=min hts) and (max cts)<=max hts;
         "changepoints must fall within training data"]];
     c];
    [cr:m`changepoint_range;
     sub_ds:$[-9h=type cr;
       hds;
       [rs:`timestamp$cr 0; re:`timestamp$cr 1;
        sel:hds where (hts>=rs) and hts<=re;
        .fc.validate[0<count sel; "changepoint_range must overlap the training data"];
        sel]];
     hs:$[-9h=type cr; `long$floor (count sub_ds)*cr; count sub_ds];
     ncp:m`n_changepoints;
     if[(ncp+1)>hs; ncp:hs-1];
     m[`n_changepoints]:ncp;
     $[ncp>0;
       [step:(`float$hs-1)%ncp;
        raw:(til ncp+1)*step;
        raw[ncp]:`float$hs-1;
        sub_ds 1_.prophet._round_even raw];
       0#m`start]]];
  m[`changepoints]:cp;
  m[`changepoints_t]:$[0<count cp;
    asc (`float$`long$(`timestamp$cp)-`timestamp$m`start)%`float$`long$m`t_scale;
    enlist 0f];
  m
 };

.prophet._init_growth:{[m;df]
  g:$[99h=type m; m`growth; m];
  .fc.validate[(-11h=type g) and g in `linear`logistic`flat; "growth must be `linear, `logistic, or `flat"];
  .fc.validate[(98h=type df) and 0<count df; "df must be a non-empty unkeyed table"];
  .fc.validate[all `ds`t`y_scaled in cols df; "df must contain ds, t, and y_scaled columns"];
  if[g~`flat; :`k`m!(0f; avg `float$df`y_scaled)];
  ds:df`ds; tv:`float$df`t; ys:`float$df`y_scaled;
  i0:first where ds=min ds;
  i1:first where ds=max ds;
  span:tv[i1]-tv i0;
  .fc.validate[span>0f; "time span must be positive for growth initialization"];
  if[g~`linear;
    k:(ys[i1]-ys i0)%span;
    :`k`m!(k; ys[i0]-k*tv i0)];
  .fc.validate[`cap_scaled in cols df; "df must contain cap_scaled for logistic growth initialization"];
  cs:`float$df`cap_scaled;
  c0:cs i0; c1:cs i1;
  y0:(0.01*c0)|(0.99*c0)&ys i0;
  y1:(0.01*c1)|(0.99*c1)&ys i1;
  r0:c0%y0; r1:c1%y1;
  if[0.01>=abs r0-r1; r0:1.05*r0];
  l0:log r0-1f; l1:log r1-1f;
  `k`m!((l0-l1)%span; (l0*span)%l0-l1)
 };

.prophet._norm_float_vec:{[x;lbl;allow_empty]
  if[()~x;
    .fc.validate[allow_empty; lbl," must be non-empty"];
    :0#0f];
  v:$[(type x) in -5 -6 -7 -8 -9h; enlist `float$x;
    .prophet._is_num_vec x; `float$x;
    [.fc.validate[0b; lbl," must be numeric"]; 0#0f]];
  .fc.validate[allow_empty or 0<count v; lbl," must be non-empty"];
  .fc.validate[(not any null v) and not any 0w=abs v; lbl," must not contain nulls or infinities"];
  v
 };

.prophet.piecewise_linear:{[t;dlts;k;m;changepoints_t]
  .fc.validate[.prophet._is_num_vec[t] and 0<count t; "t must be a non-empty numeric vector"];
  tv:`float$t;
  .fc.validate[.prophet._is_num_atom k; "k must be a finite numeric scalar"];
  .fc.validate[.prophet._is_num_atom m; "m must be a finite numeric scalar"];
  dv:.prophet._norm_float_vec[dlts;"deltas";1b];
  cp:.prophet._norm_float_vec[changepoints_t;"changepoints_t";1b];
  .fc.validate[(count dv)=count cp; "deltas and changepoints_t must have the same length"];
  kf:`float$k; mf:`float$m;
  if[0=count cp; :(kf*tv)+mf];
  if[not cp~asc cp; p:iasc cp; cp:cp p; dv:dv p];
  ix:1+cp bin tv;
  ck:kf,kf+sums dv;
  cm:mf,mf+sums dv*neg cp;
  ((ck ix)*tv)+cm ix
 };

.prophet.piecewise_logistic:{[t;cap;dlts;k;m;changepoints_t]
  .fc.validate[.prophet._is_num_vec[t] and 0<count t; "t must be a non-empty numeric vector"];
  tv:`float$t;
  cv:$[.prophet._is_num_atom cap;
    (count tv)#`float$cap;
    [c:.prophet._norm_float_vec[cap;"cap";0b];
     .fc.validate[(count c)=count tv; "cap length must match t"];
     c]];
  .fc.validate[.prophet._is_num_atom k; "k must be a finite numeric scalar"];
  .fc.validate[.prophet._is_num_atom m; "m must be a finite numeric scalar"];
  dv:.prophet._norm_float_vec[dlts;"deltas";1b];
  cp:.prophet._norm_float_vec[changepoints_t;"changepoints_t";1b];
  .fc.validate[(count dv)=count cp; "deltas and changepoints_t must have the same length"];
  kf:`float$k; mf:`float$m;
  if[0=count cp; :cv%1f+exp neg kf*tv-mf];
  k_cum:kf,kf+sums dv;
  r:1f-(-1_k_cum)%1_k_cum;
  gsum:{[mf;s;tr] s+(tr[0]-mf+s)*tr 1}[mf]\[0f; flip (cp;r)];
  gammas:(cp-mf+0f,-1_gsum)*r;
  if[not cp~asc cp; p:iasc cp; cp:cp p; dv:dv p; gammas:gammas p];
  ix:1+cp bin tv;
  ck:kf,kf+sums dv;
  cm:mf,mf+sums gammas;
  cv%1f+exp neg (ck ix)*tv-cm ix
 };

.prophet.flat_trend:{[t;m]
  .fc.validate[.prophet._is_num_vec[t] and 0<count t; "t must be a non-empty numeric vector"];
  .fc.validate[.prophet._is_num_atom m; "m must be a finite numeric scalar"];
  (count t)#`float$m
 };

.prophet._param_scalar:{[p;nm]
  v:p nm;
  .fc.validate[$[.prophet._is_num_atom v; 1b; .prophet._is_num_vec[v] and 0<count v];
    "params ",(string nm)," must be numeric"];
  avg `float$v
 };

.prophet._param_deltas:{[p]
  d:p`delta;
  if[0h=type d;
    .fc.validate[(0<count d) and all .prophet._is_num_vec each d; "params delta must be numeric"];
    :avg each flip `float$d];
  .prophet._norm_float_vec[d;"params delta";1b]
 };

.prophet.predict_trend:{[fm;future]
  .prophet._check_model_dict fm;
  .fc.validate[(99h=type fm`params) and all `k`m`delta in key fm`params;
    "fm must contain fitted params with k, m, and delta"];
  .fc.validate[(98h=type future) and 0<count future; "future must be a non-empty unkeyed table"];
  g:fm`growth;
  need_setup:not (all `t`floor in cols future) and ($[g~`logistic; `cap_scaled in cols future; 1b]);
  df:$[need_setup; (.prophet._setup[fm;future;0b])`df; future];
  par:fm`params;
  kv:.prophet._param_scalar[par;`k];
  mv:.prophet._param_scalar[par;`m];
  dv:.prophet._param_deltas par;
  cpt:fm`changepoints_t;
  tv:`float$df`t;
  tr:$[g~`linear;
    .prophet.piecewise_linear[tv;dv;kv;mv;cpt];
    g~`logistic;
    .prophet.piecewise_logistic[tv;`float$df`cap_scaled;dv;kv;mv;cpt];
    .prophet.flat_trend[tv;mv]];
  (tr*`float$fm`y_scale)+`float$df`floor
 };
