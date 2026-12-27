/ features.q — Prophet seasonality, holiday, and regressor feature matrices

.prophet._EPOCH_OFFSET:10957;
.prophet._DAY_NS:86400000000000;
.prophet._PI2:2f*acos -1f;
.prophet._ADD_SEAS_OPTS:`prior_scale`mode`condition_name;
.prophet._ADD_REG_OPTS:`prior_scale`standardize`mode;

.prophet._sym_col:{[v]
  $[11h=type v; v; `$v]
 };

.prophet._norm_name:{[nm]
  s:$[-11h=type nm; $[null nm; ""; string nm]; 10h=type nm; nm; ""];
  .fc.validate[0<count s; "component name must be a non-empty symbol or string"];
  `$s
 };

.prophet._put_seas:{[d;k;v]
  ks:key d;
  if[0=count ks; :(enlist k)!enlist v];
  t:value d;
  ix:ks?k;
  $[ix<count ks;
    ks!@[t; ix; :; v];
    (ks,k)!(t,enlist v)]
 };

.prophet._validate_col_name:{[m;nm;chk_hol;chk_seas;chk_reg]
  s:string nm;
  .prophet._check_name s;
  if[chk_hol and 98h=type m`holidays;
    hnames:distinct .prophet._sym_col (m`holidays)`holiday;
    .fc.validate[not nm in hnames; "name already used for a holiday: ",s]];
  if[chk_seas and nm in key m`seasonalities;
    .fc.validate[0b; "name already used for a seasonality: ",s]];
  if[chk_reg and nm in key m`extra_regressors;
    .fc.validate[0b; "name already used for an added regressor: ",s]];
  1b
 };

/ Days since 1970-01-01 matching pandas (dates - Timestamp('1970-01-01')).dt.total_seconds() / 86400.
.prophet._days_since_epoch:{[ds]
  if[14h=type ds; :`float$.prophet._EPOCH_OFFSET+`int$ds];
  d:`date$ds;
  tod:`long$ds-`timestamp$d;
  (((`float$.prophet._EPOCH_OFFSET+`int$d)*86400f)+(`float$tod)%1e9)%86400f
 };

.prophet._is_pos_num:{[x] $[.prophet._is_num_atom x; 0f<`float$x; 0b]};
.prophet._is_pos_int:{[x] $[.prophet._is_int_atom x; 0<`long$x; 0b]};
.prophet._is_mode:{[x] $[-11h=type x; x in `additive`multiplicative; 0b]};

.prophet.fourier_series:{[t;period;order]
  .fc.validate[$[.prophet._is_time_vec t; 0<count t; 0b]; "t must be a non-empty date or timestamp vector"];
  .fc.validate[not any null t; "t must not contain nulls"];
  .fc.validate[.prophet._is_pos_num period; "period must be a positive finite number"];
  .fc.validate[.prophet._is_pos_int order; "order must be a positive integer"];
  pf:`float$period;
  ord:`long$order;
  x_t:.prophet._PI2*.prophet._days_since_epoch t;
  cols_f:raze {[xt;pf;i] c:((`float$i)%pf)*xt; (sin c; cos c)}[x_t;pf] each 1+til ord;
  flip cols_f
 };

.prophet.add_seasonality:{[m;name;period;fourier_order;opts]
  .prophet._check_model_dict m;
  .fc.validate[(::)~m`history; "seasonality must be added prior to model fitting"];
  nm:.prophet._norm_name name;
  if[not nm in `daily`weekly`yearly;
    .prophet._validate_col_name[m; nm; 1b; 0b; 1b]];
  .fc.validate[.prophet._is_pos_num period; "period must be a positive finite number"];
  .fc.validate[.prophet._is_pos_int fourier_order; "fourier_order must be a positive integer"];
  o:.fc._opts[opts;.prophet._ADD_SEAS_OPTS];
  ks:key o;
  ps:$[`prior_scale in ks; $[(::)~o`prior_scale; m`seasonality_prior_scale; o`prior_scale]; m`seasonality_prior_scale];
  .fc.validate[.prophet._is_pos_num ps; "prior_scale must be positive"];
  md:$[`mode in ks; $[(::)~o`mode; m`seasonality_mode; o`mode]; m`seasonality_mode];
  .fc.validate[.prophet._is_mode md; "mode must be `additive or `multiplicative"];
  cond:$[`condition_name in ks;
    $[(::)~o`condition_name; `;
      [cn:.prophet._norm_name o`condition_name;
       .prophet._validate_col_name[m; cn; 1b; 1b; 1b];
       cn]];
    `];
  entry:`period`fourier_order`prior_scale`mode`condition_name!(`float$period; `long$fourier_order; `float$ps; md; cond);
  m[`seasonalities]:.prophet._put_seas[m`seasonalities; nm; entry];
  m
 };

.prophet.add_regressor:{[m;name;opts]
  .prophet._check_model_dict m;
  .fc.validate[(::)~m`history; "regressors must be added prior to model fitting"];
  nm:.prophet._norm_name name;
  .prophet._validate_col_name[m; nm; 1b; 1b; 0b];
  o:.fc._opts[opts;.prophet._ADD_REG_OPTS];
  ks:key o;
  ps:$[`prior_scale in ks; $[(::)~o`prior_scale; m`holidays_prior_scale; o`prior_scale]; m`holidays_prior_scale];
  .fc.validate[.prophet._is_pos_num ps; "prior_scale must be positive"];
  stdz:$[`standardize in ks; o`standardize; `auto];
  .fc.validate[(`auto~stdz) or -1h=type stdz; "standardize must be `auto, 1b, or 0b"];
  md:$[`mode in ks; $[(::)~o`mode; m`seasonality_mode; o`mode]; m`seasonality_mode];
  .fc.validate[.prophet._is_mode md; "mode must be `additive or `multiplicative"];
  entry:`prior_scale`standardize`mu`std`mode!(`float$ps; stdz; 0f; 1f; md);
  m[`extra_regressors]:.prophet._put_reg[m`extra_regressors; nm; entry];
  m
 };

.prophet._parse_seas_arg:{[m;nm;arg;auto_disable;def_ord]
  if[`auto~arg;
    if[nm in key m`seasonalities; :0];
    if[auto_disable; :0];
    :`long$def_ord];
  if[1b~arg; :`long$def_ord];
  if[0b~arg; :0];
  `long$arg
 };

.prophet._auto_seasonalities:{[m]
  .prophet._check_model_dict m;
  .fc.validate[(98h=type m`history) and 0<count m`history; "model history must be initialized before _auto_seasonalities"];
  ts:`timestamp$(m`history)`ds;
  span:`long$(max ts)-min ts;
  dt:1_deltas `long$ts;
  nz:dt where dt>0;
  min_dt:$[0<count nz; min nz; 0N];
  yr_dis:span<730*.prophet._DAY_NS;
  def_yr:10;
  if[(not null min_dt) and min_dt>0;
    def_yr:def_yr&`long$floor 365.25%2f*(`float$min_dt)%`float$.prophet._DAY_NS];
  yr_ord:.prophet._parse_seas_arg[m; `yearly; m`yearly_seasonality; yr_dis; def_yr];
  if[yr_ord>0;
    m[`seasonalities]:.prophet._put_seas[m`seasonalities; `yearly;
      `period`fourier_order`prior_scale`mode`condition_name!(365.25; yr_ord; m`seasonality_prior_scale; m`seasonality_mode; `)]];
  wk_dis:(span<14*.prophet._DAY_NS) or (not null min_dt) and min_dt>=7*.prophet._DAY_NS;
  wk_ord:.prophet._parse_seas_arg[m; `weekly; m`weekly_seasonality; wk_dis; 3];
  if[wk_ord>0;
    m[`seasonalities]:.prophet._put_seas[m`seasonalities; `weekly;
      `period`fourier_order`prior_scale`mode`condition_name!(7f; wk_ord; m`seasonality_prior_scale; m`seasonality_mode; `)]];
  dy_dis:(span<2*.prophet._DAY_NS) or (not null min_dt) and min_dt>=.prophet._DAY_NS;
  dy_ord:.prophet._parse_seas_arg[m; `daily; m`daily_seasonality; dy_dis; 4];
  if[dy_ord>0;
    m[`seasonalities]:.prophet._put_seas[m`seasonalities; `daily;
      `period`fourier_order`prior_scale`mode`condition_name!(1f; dy_ord; m`seasonality_prior_scale; m`seasonality_mode; `)]];
  m
 };

.prophet._construct_holidays:{[m;dates]
  h:$[(::)~m`holidays; ([] holiday:0#`; ds:0#2000.01.01); m`holidays];
  if[(::)~m`train_holiday_names; :h];
  thn:m`train_holiday_names;
  hn:.prophet._sym_col h`holiday;
  keep:where hn in thn;
  h:h keep;
  present:distinct .prophet._sym_col h`holiday;
  miss:thn where not thn in present;
  if[0<count miss;
    n_m:count miss;
    extra:`holiday`ds!(miss; n_m#0Nd);
    if[`lower_window in cols h;
      extra[`lower_window]:n_m#0;
      extra[`upper_window]:n_m#0];
    if[`prior_scale in cols h;
      extra[`prior_scale]:n_m#0nf];
    h:h,flip extra];
  h
 };

.prophet._holiday_features:{[m;dates;holidays]
  .prophet._check_model_dict m;
  .fc.validate[$[.prophet._is_time_vec dates; 0<count dates; 0b]; "dates must be a non-empty date or timestamp vector"];
  .fc.validate[not any null dates; "dates must not contain nulls"];
  h:$[(::)~holidays; .prophet._construct_holidays[m; dates]; holidays];
  .fc.validate[98h=type h; "holidays must be an unkeyed table"];
  n:count dates;
  if[0=count h;
    :`X`cols`prior_scales`holiday_names`model!(n#enlist 0#0f; 0#`; 0#0f; 0#`; m)];
  .fc.validate[all `holiday`ds in cols h; "holidays must contain holiday and ds columns"];
  row_dates:`date$dates;
  date_grp:group row_dates;
  hn_col:.prophet._sym_col h`holiday;
  hds_col:`date$h`ds;
  has_win:`lower_window in cols h;
  lw_col:$[has_win; `long$h`lower_window; (count h)#0];
  uw_col:$[has_win; `long$h`upper_window; (count h)#0];
  has_ps:`prior_scale in cols h;
  hps_def:m`holidays_prior_scale;
  ps_col:$[has_ps;
    {[def;v] vf:`float$v; $[null vf; def; vf]}[hps_def] each h`prior_scale;
    (count h)#hps_def];
  .fc.validate[all (ps_col>0f) and 0w>ps_col; "holiday prior_scale must be positive and finite"];
  h_names:distinct hn_col;
  ps_vals:{[hn_col;ps_col;hn]
    pvals:distinct ps_col where hn_col=hn;
    .fc.validate[1=count pvals; "holiday ",string[hn]," does not have consistent prior_scale"];
    first pvals
   }[hn_col;ps_col] each h_names;
  ps_map:h_names!ps_vals;
  col_dict:(0#`)!();
  i:0;
  while[i<count h;
    hn:hn_col i; dt:hds_col i; lw:lw_col i; uw:uw_col i;
    offs:lw+til 1+uw-lw;
    j:0;
    while[j<count offs;
      off:offs j;
      cn:`$(string hn),"_delim_",($[off>=0; "+"; "-"]),string abs off;
      if[not cn in key col_dict; col_dict[cn]:n#0f];
      if[not null dt;
        occ:dt+`int$off;
        if[occ in key date_grp;
          vec:col_dict cn;
          vec[date_grp occ]:1f;
          col_dict[cn]:vec]];
      j+:1];
    i+:1];
  sorted_cols:`#asc key col_dict;
  xmat:flip col_dict sorted_cols;
  ps_list:ps_map `${first "_delim_" vs string x} each sorted_cols;
  if[(::)~m`train_holiday_names; m[`train_holiday_names]:h_names];
  `X`cols`prior_scales`holiday_names`model!(xmat; sorted_cols; ps_list; h_names; m)
 };

.prophet._regressor_column_matrix:{[m;col_syms;modes]
  k_cnt:count col_syms;
  base:`${first "_delim_" vs string x} each col_syms;
  cmap:(0#`)!();
  ubs:(distinct base) except `zeros;
  i:0;
  while[i<count ubs;
    bc:ubs i;
    cmap[bc]:`long$base=bc;
    i+:1];
  if[not (::)~m`train_holiday_names;
    hm:`long$base in distinct m`train_holiday_names;
    if[any 1=hm; cmap[`holidays]:hm]];
  rnames:key m`extra_regressors;
  mds:`additive`multiplicative;
  j:0;
  while[j<count mds;
    md:mds j;
    tnm:`$(string md),"_terms";
    tm:`long$base in modes md;
    if[any 1=tm; cmap[tnm]:tm];
    rmd:rnames where {[m;md;rn] md~(m[`extra_regressors; rn])`mode}[m;md] each rnames;
    enm:`$"extra_regressors_",string md;
    em:`long$base in rmd;
    if[any 1=em; cmap[enm]:em];
    modes[md]:(modes md),tnm,enm;
    j+:1];
  hmd:m`holidays_mode;
  modes[hmd]:(modes hmd),`holidays;
  ord:`#asc key cmap;
  if[not `additive_terms in ord;
    cmap[`additive_terms]:k_cnt#0;
    ord,:`additive_terms];
  if[not `multiplicative_terms in ord;
    cmap[`multiplicative_terms]:k_cnt#0;
    ord,:`multiplicative_terms];
  cc:flip ord!cmap ord;
  .fc.validate[1>=max (cc`additive_terms)+cc`multiplicative_terms; "seasonal component mode overlap"];
  if[98h=type m`train_component_cols;
    tcols:cols m`train_component_cols;
    .fc.validate[all tcols in cols cc; "component_cols missing training components"];
    cc:flip tcols!cc each tcols;
    .fc.validate[cc~m`train_component_cols; "component_cols mismatch against training components"]];
  `component_cols`modes!(cc; modes)
 };

.prophet._features:{[m;df]
  .prophet._check_model_dict m;
  .fc.validate[(98h=type df) and 0<count df; "df must be a non-empty unkeyed table"];
  .fc.validate[`ds in cols df; "df must contain ds column"];
  .fc.validate[.prophet._is_time_vec df`ds; "ds column must be date or timestamp"];
  .fc.validate[not any null df`ds; "ds column must not contain nulls"];
  n:count df;
  cvecs:();
  cnames:0#`;
  ps_all:0#0f;
  modes:`additive`multiplicative!(0#`; 0#`);
  snames:key m`seasonalities;
  i:0;
  while[i<count snames;
    sn:snames i;
    sp:m[`seasonalities; sn];
    fmat:.prophet.fourier_series[df`ds; sp`period; sp`fourier_order];
    fcols:flip fmat;
    cn:sp`condition_name;
    if[(-11h=type cn) and not null cn;
      .fc.validate[cn in cols df; "condition ",string[cn]," missing from table"];
      .fc.validate[1h=type df cn; "condition column ",string[cn]," must be boolean"];
      mask:`float$df cn;
      fcols:fcols*\:mask];
    nc:count fcols;
    cvecs,:fcols;
    cnames,:`$((string sn),"_delim_"),/:string 1+til nc;
    ps_all,:nc#sp`prior_scale;
    modes[sp`mode]:(modes sp`mode),sn;
    i+:1];
  h_tbl:.prophet._construct_holidays[m; df`ds];
  if[0<count h_tbl;
    hr:.prophet._holiday_features[m; df`ds; h_tbl];
    m:hr`model;
    cvecs,:flip hr`X;
    cnames,:hr`cols;
    ps_all,:hr`prior_scales;
    modes[m`holidays_mode]:(modes m`holidays_mode),hr`holiday_names];
  rnames:key m`extra_regressors;
  j:0;
  while[j<count rnames;
    rn:rnames j;
    .fc.validate[rn in cols df; "regressor ",string[rn]," missing from table"];
    rv:.prophet._check_finite_col[df; rn];
    rp:m[`extra_regressors; rn];
    cvecs,:enlist rv;
    cnames,:rn;
    ps_all,:rp`prior_scale;
    modes[rp`mode]:(modes rp`mode),rn;
    j+:1];
  if[0=count cnames;
    cvecs:enlist n#0f;
    cnames:enlist `zeros;
    ps_all:enlist 1f];
  xmat:flip cvecs;
  rcm:.prophet._regressor_column_matrix[m; cnames; modes];
  cc:rcm`component_cols;
  if[(::)~m`train_component_cols; m[`train_component_cols]:cc];
  m[`component_cols]:cc;
  m[`component_modes]:rcm`modes;
  `X`cols`prior_scales`component_cols`modes`model!(xmat; cnames; ps_all; cc; rcm`modes; m)
 };
