/ Prophet MAP utilities and interchange with prophet.serialize.

.prophet.warm_start_params:{[fm]
  .prophet._check_model_dict fm;
  .fc.validate[0<count fm`params; "model has not been fit"];
  fm`params
 };

.prophet.regressor_coefficients:{[fm]
  p:.prophet.warm_start_params fm;
  regs:fm`extra_regressors;
  .fc.validate[0<count regs; "no extra regressors found"];
  {[fm;p;regs;nm]
    r:regs nm;
    i:first where 1=fm[`train_component_cols;nm];
    scale:$[r[`mode]~`additive; fm`y_scale; 1f];
    b:((p[`beta] i)*scale)%r`std;
    `regressor`regressor_mode`center`coef_lower`coef`coef_upper!(nm;r`mode;r`mu;b;b;b)
   }[fm;p;regs] each key regs
 };

/ Pandas stores Series as split and DataFrames as table, both inside JSON strings.
.prophet._series_json:{[nm;v]
  $[(::)~v; (::); .j.j `name`index`data!(nm;til count v;v)]
 };

.prophet._field_type:{[v]
  t:type v;
  $[t in 12 14h; `datetime; t in 5 6 7h; `integer; t in 8 9h; `number; t=1h; `boolean; `string]
 };

.prophet._frame_json:{[t]
  if[(::)~t; :(::)];
  fields:flip `name`type!(cols t;.prophet._field_type each value flip t);
  schema:`fields`pandas_version!(fields;"1.4.0");
  .j.j `schema`data!(schema;t)
 };

.prophet._ordered_json:{[d]
  ks:key d;
  if[0=count ks; :(0#`;(0#`)!())];
  rows:{[r]
    if[`condition_name in key r;
      if[null r`condition_name; r[`condition_name]:(::)]];
    if[`standardize in key r; r[`predictor]:(::); r[`predictor_spec]:(::)];
    r
   } each value d;
  (ks;ks!rows)
 };

.prophet._json_model:{[fm]
  ks:(.prophet._MODEL_OPTS except `holidays`changepoints),`specified_changepoints`y_scale`y_min`logistic_floor`component_modes;
  d:ks#fm;
  d[`country_holidays]:(::);
  d[`start]:946684800f+(`float$`long$`timestamp$fm`start)%1e9;
  d[`t_scale]:.prophet._t_scale_f[fm]%1e9;
  d[`changepoints_t]:fm`changepoints_t;
  d[`changepoints]:.prophet._series_json[`ds;fm`changepoints];
  d[`history_dates]:$[`history_dates in key fm; .prophet._series_json[`ds;fm`history_dates]; (::)];
  d[`train_holiday_names]:.prophet._series_json[(::);fm`train_holiday_names];
  d[`holidays]:.prophet._frame_json fm`holidays;
  d[`history]:.prophet._frame_json fm`history;
  d[`train_component_cols]:.prophet._frame_json fm`train_component_cols;
  d[`seasonalities]:.prophet._ordered_json fm`seasonalities;
  d[`extra_regressors]:.prophet._ordered_json fm`extra_regressors;
  d[`fit_kwargs]:$[`fit_kwargs in key fm;fm`fit_kwargs;(0#`)!()];
  d[`params]:{enlist (),x} each fm`params;
  d[`$"__prophet_version"]:"1.6.0";
  .j.j d
 };

.prophet.to_json:{[fm]
  .prophet.warm_start_params fm;
  old:system "P";
  system "P 17";
  r:@[{(1b;.prophet._json_model x)};fm;{(0b;x)}];
  system "P ",string old;
  if[not first r; 'last r];
  last r
 };

.prophet._json_dates:{[v]
  if[0=count v; :0#0Np];
  $[10=count first v; "D"$v; {"P"$ssr[x;"T";"D"]} each v]
 };

.prophet._has_json:{[d;k] (k in key d) and 10h=type d k};

.prophet._read_frame:{[s]
  f:.j.k s;
  fields:f[`schema;`fields];
  ks:`$ {x`name} each fields;
  vectors:{[rows;field]
    k:`$field`name;
    v:{[k;r] r k}[k] each rows;
    ty:`$field`type;
    $[ty=`datetime; .prophet._json_dates v;
      ty=`integer; `long$v;
      ty=`number; `float$v;
      ty=`boolean; `boolean$v;
      `$v]
   }[f`data] each fields;
  flip ks!vectors
 };

.prophet._read_features:{[m;d]
  if[`seasonalities in key d;
    ordered:d`seasonalities;
    m:{[entries;m;nm]
      r:entries nm;
      opts:`mode`prior_scale!(`$r`mode;r`prior_scale);
      if[10h=type r`condition_name; opts[`condition_name]:`$r`condition_name];
      .prophet.add_seasonality[m;nm;r`period;`long$r`fourier_order;opts]
     }[last ordered]/[m;`$first ordered]];
  if[`extra_regressors in key d;
    ordered:d`extra_regressors;
    m:{[entries;m;nm]
      r:entries nm;
      st:r`standardize;
      opts:`mode`prior_scale`standardize!(`$r`mode;r`prior_scale;$[10h=type st;`$st;st]);
      m:.prophet.add_regressor[m;nm;opts];
      m[`extra_regressors;nm;`mu]:`float$r`mu;
      m[`extra_regressors;nm;`std]:`float$r`std;
      m
     }[last ordered]/[m;`$first ordered]];
  m
 };

.prophet._read_opts:{[d]
  ks:((key d) inter .prophet._MODEL_OPTS) except `changepoints`holidays;
  o:ks#d;
  syms:ks inter `growth`seasonality_mode`holidays_mode`scaling;
  if[count syms; o[syms]:`$o syms];
  ints:ks inter `n_changepoints`uncertainty_samples`mcmc_samples;
  if[count ints; o[ints]:`long$o ints];
  seas:ks inter `yearly_seasonality`weekly_seasonality`daily_seasonality;
  if[count seas; o[seas]:{$[10h=type x;`$x;-1h=type x;x;`long$x]} each o seas];
  if[0h=type o`changepoint_range; o[`changepoint_range]:.prophet._json_dates o`changepoint_range];
  if[.prophet._has_json[d;`holidays]; o[`holidays]:.prophet._read_frame d`holidays];
  o
 };

/ Feature names and component membership only need one row, even without history.
.prophet._restore_components:{[m]
  regs:key m`extra_regressors;
  flags:.prophet._conditions m;
  vals:(enlist m`start),((count regs)#0f),(count flags)#0b;
  (.prophet._features[m;enlist (`ds,regs,flags)!vals])`model
 };

.prophet._read_model:{[d]
  .fc.validate[99h=type d; "expected Prophet JSON object"];
  if[`country_holidays in key d;
    .fc.validate[0n~d`country_holidays; "country_holidays is not supported"]];
  .fc.validate[all `params`start`t_scale`y_scale`changepoints_t in key d; "missing fitted model fields"];
  m:.prophet._read_features[.prophet.model .prophet._read_opts d;d];
  if[`minmax~m`scaling; .fc.validate[.prophet._is_num_atom d`y_min; "minmax scaling requires y_min"]];
  m[`start]:`timestamp$`long$1e9*d[`start]-946684800f;
  m[`t_scale]:`timespan$`long$1e9*d`t_scale;
  m[`y_min]:$[`y_min in key d; `float$d`y_min; 0f];
  m[`y_scale]:`float$d`y_scale;
  m[`changepoints_t]:`float$d`changepoints_t;
  m,:((key d) inter `specified_changepoints`logistic_floor`fit_kwargs)#d;
  if[.prophet._has_json[d;`train_holiday_names]; m[`train_holiday_names]:`$(.j.k d`train_holiday_names)`data];
  if[.prophet._has_json[d;`changepoints]; m[`changepoints]:.prophet._json_dates (.j.k d`changepoints)`data];
  if[.prophet._has_json[d;`history_dates];
    hd:.prophet._json_dates (.j.k d`history_dates)`data;
    m[`history_dates]:hd;
    if[count hd; m[`start]:hd first iasc abs (`timestamp$hd)-m`start]];
  / History excludes missing targets and retains precision lost in epoch seconds.
  if[.prophet._has_json[d;`history];
    m[`history]:.prophet._read_frame d`history;
    if[count m`history; m[`start]:min m[`history]`ds]];
  if[.prophet._has_json[d;`train_component_cols];
    cc:.prophet._read_frame d`train_component_cols;
    m[`train_component_cols]:cc;
    m[`component_cols]:cc];
  m:.prophet._restore_components m;
  if[99h=type d`component_modes; m[`component_modes]:{`$x} each d`component_modes];
  p:d`params;
  .fc.validate[all .prophet._PAR_REQ_KEYS in key p; "missing MAP parameters"];
  vals:{[p;k]
    .fc.validate[1=count p k; (string k)," must have exactly one MAP draw"];
    v:first p k;
    if[k in `delta`beta; :(),v];
    .fc.validate[1=count v; (string k)," must be scalar"];
    first v
   }[p] each .prophet._PAR_REQ_KEYS;
  par:.prophet._PAR_REQ_KEYS!vals;
  m[`params]:.prophet._validate_par[par;count m`changepoints_t;count m`component_cols];
  m
 };

.prophet.from_json:{[s]
  @[{.prophet._read_model .j.k x};s;{'"invalid_arg: invalid Prophet JSON: ",x}]
 };

/ Driver contexts store all exogenous data as floats, including condition flags.
.prophet._conditions:{[m]
  s:m`seasonalities;
  if[0=count s; :0#`];
  (distinct {x`condition_name} each value s) except enlist `
 };

.prophet._driver_frame:{[m;ctx]
  d:((enlist `ds)!enlist ctx`ds),ctx`X;
  if[`y in key ctx;
    d[`y]:ctx`y;
    d:flip (flip d) where not null ctx`y];
  flip {[d;c]
    .fc.validate[all (d c) in 0 1f; "seasonality condition must be binary"];
    d[c]:`boolean$d c;
    d
   }/[d;.prophet._conditions m]
 };

.prophet._driver_fitted:{[fm;t;ds]
  pred:.prophet.predict[fm;t;()!()];
  pred[`yhat] pred[`ds]?ds
 };

.prophet._driver_fit:{[ctx;o]
  m:o`model;
  t:.prophet._driver_frame[m;ctx];
  fm:.prophet.fit[m;t;()!()];
  fm[`fitted]:.prophet._driver_fitted[fm;t;ctx`ds];
  fm
 };

.prophet._driver_predict:{[fm;h;fctx;level]
  t:.prophet._driver_frame[fm;fctx];
  (enlist `mean)!enlist (.prophet.predict[fm;t;()!()])`yhat
 };

.prophet._driver_forward:{[fm;ctx;h;fctx;level]
  r:.prophet._driver_predict[fm;h;fctx;level];
  t:.prophet._driver_frame[fm;ctx];
  r[`fitted]:.prophet._driver_fitted[fm;t;ctx`ds];
  r
 };

.prophet._spec:{[opts]
  o:.fc._opts[opts;.prophet._MODEL_OPTS,`alias`model];
  al:$[`alias in key o;o`alias;`prophet];
  mo:(`alias`model) _ o;
  if[`model in key o; .fc.validate[0=count mo; "pass model or constructor options"]];
  m:$[`model in key o;o`model;.prophet.model mo];
  .prophet._check_model_dict m;
  .fc.validate[0=count m`params; "driver requires an unfitted model"];
  needs:(key m`extra_regressors),.prophet._conditions m;
  if[m[`growth]~`logistic; needs,:`cap];
  cfg:`alias`opts`needs`intervals`forward!(al;(enlist `model)!enlist m;distinct needs;`none;.prophet._driver_forward);
  .fc.spec[`prophet;.prophet._driver_fit;.prophet._driver_predict;cfg]
 };
