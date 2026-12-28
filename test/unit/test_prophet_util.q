-1 "\nunit: Prophet utilities and driver";

.tput.check:.tpu.check;
.tput.o:`n_changepoints`uncertainty_samples!(0;0);
.tput.m:.prophet.model .tput.o;
.tput.t:([] ds:2021.01.01+til 12; y:5 7 6 9 8 10 11 10 12 14 12 15f);
.tput.fm:.prophet.fit[.tput.m;.tput.t;()!()];

.tst.assert_throws_like["prophet JSON rejects unsupported country holidays";{
  d:.j.k .prophet.to_json .tput.fm;
  d[`country_holidays]:"US";
  .prophet.from_json .j.j d
 };"*country_holidays*"];

.tst.assert_throws_like["prophet minmax JSON requires y_min";{
  m:.prophet.model .tput.o,(enlist `scaling)!enlist `minmax;
  d:.j.k .prophet.to_json .prophet.fit[m;.tput.t;()!()];
  .prophet.from_json .j.j (enlist `y_min) _ d
 };"*y_min*"];
.tput.check["legacy absmax JSON defaults y_min to zero";{[fm]
  d:.j.k .prophet.to_json fm;
  0f~(.prophet.from_json .j.j (enlist `y_min) _ d)`y_min
 };.tput.fm];

.tput.check["fractional timestamp start and fixed forecast survive JSON";{[t]
  t[`ds]:2021.01.01D03:15:00.001+0D00:00:01*til count t;
  fm:.prophet.fit[.tput.m;t;()!()];
  g:.prophet.from_json .prophet.to_json fm;
  a:(.prophet.predict[fm;t;()!()])`yhat;
  b:(.prophet.predict[g;t;()!()])`yhat;
  if[not fm[`start]~g`start; '-3!(fm`start;g`start;max abs a-b)];
  .tst._approx_ok[a;b;1e-9]
 };.tput.t];

.tput.check["minimal JSON recovers regressor coefficients";{[r]
  (.prophet.regressor_coefficients .prophet.from_json r`model)~.prophet.regressor_coefficients .prophet.from_json r`minimal
 };.tpu.ref];
.tput.check["minimal JSON survives re-export without history";{[r]
  fm:.prophet.from_json r`minimal;
  s:.prophet.to_json fm;
  g:.prophet.from_json s;
  all (0n~(.j.k s)`history_dates; (::)~g`history; fm[`params]~g`params;
    (.prophet.regressor_coefficients fm)~.prophet.regressor_coefficients g)
 };.tpu.ref];

.tst.assert_throws_like["prophet JSON checks beta against feature count";{
  d:.j.k .prophet.to_json .tput.fm;
  d[`params;`beta]:enlist 1 2 3f;
  .prophet.from_json .j.j d
 };"*beta*"];
.tst.assert_throws_like["prophet JSON rejects multiple values in a scalar draw";{
  d:.j.k .prophet.to_json .tput.fm;
  d[`params;`k]:enlist 1 2f;
  .prophet.from_json .j.j d
 };"*k must*"];
.tst.assert_throws_like["prophet JSON rejects multiple MAP draws";{
  d:.j.k .prophet.to_json .tput.fm;
  d[`params;`k]:enlist each 1 2f;
  .prophet.from_json .j.j d
 };"*MAP draw*"];

.tput.check["Python export of a q fit";{[t]
  t[`temp]:12 11 12 13 14 15 13 18 17 16 13 12f;
  m:.prophet.add_regressor[.tput.m;`temp;()!()];
  fm:.prophet.fit[m;t;()!()];
  s:.prophet.to_json fm;
  fut:([] ds:2021.01.13 2021.01.14;temp:18 11f);
  fc:.prophet.predict[fm;fut;()!()];
  case:`model`bits`future`forecast!(s;.tpu.hex each fm`params;flip fut;.tpu.hex each (enlist `ds) _ flip fc);
  -1 "PROPHET_EXPORT ",.j.j case;
  0<count s
 };.tput.t];

.tput.check["q JSON bit-exact parameters, dates and precision";{[fm]
  before:system "P";
  s:.prophet.to_json fm;
  g:.prophet.from_json s;
  all (before~system "P"; (-8!fm`params)~(-8!g`params);
    fm[`history_dates]~g`history_dates; 0=count g`changepoints;
    (.prophet.predict[fm;.tput.t;()!()])~.prophet.predict[g;.tput.t;()!()])
 };.tput.fm];

.tput.solve:.prophet._solve;
.prophet._solve:{[d;ns;fb;free;alg;iter;x0]
  .tput.x0:x0;
  .tput.solve[d;ns;fb;free;alg;iter;x0]
 };
.tput.check["warm start supplies the optimizer initial vector";{[fm]
  p:.prophet.warm_start_params fm;
  w:.prophet.fit[.tput.m;.tput.t;(enlist `init)!enlist p];
  if[not ((p`k),(p`m),(p`delta),(log p`sigma_obs),p`beta)~.tput.x0; '"initial vector differs from warm parameters"];
  (p~fm`params) and w[`lp]>=fm[`lp]-1e-8
 };.tput.fm];
.prophet._solve:.tput.solve;

.tput.check["timestamp and conditional regressor round trip";{[t]
  t[`ds]:2021.01.01D03:15:00+0D02:00:00*til count t;
  t[`active]:12#101b;
  t[`temp]:12 11 12 13 14 15 13 18 17 16 13 12f;
  m:.prophet.add_regressor[.tput.m;`temp;()!()];
  m:.prophet.add_seasonality[m;`cycle;1f;1;(enlist `condition_name)!enlist `active];
  fm:.prophet.fit[m;t;()!()];
  g:.prophet.from_json .prophet.to_json fm;
  all ((-8!fm`params)~(-8!g`params); fm[`history_dates]~g`history_dates;
    (fm[`history]`active)~g[`history]`active;
    (.prophet.predict[fm;t;()!()])~.prophet.predict[g;t;()!()];
    (.prophet.regressor_coefficients fm)~.prophet.regressor_coefficients g)
 };.tput.t];

.tst.assert_throws["prophet coefficients require regressors";{.prophet.regressor_coefficients .tput.fm}];
.tst.assert_throws["prophet warm start requires fitted model";{.prophet.warm_start_params .tput.m}];
.tst.assert_throws["prophet JSON requires fitted model";{.prophet.to_json .tput.m}];
.tst.assert_throws["prophet JSON requires parameters";{.prophet.from_json "{}"}];
.tst.assert_throws["prophet JSON rejects malformed input";{.prophet.from_json "{"}];
.tst.assert_throws["prophet spec validates options";{.prophet.spec (enlist `bogus)!enlist 1}];
.tput.check["explicit deterministic scoring matches the default";{[fm]
  (.prophet.predict[fm;.tput.t;()!()])~.prophet.predict[fm;.tput.t;(enlist `uncertainty_samples)!enlist 0]
 };.tput.fm];

.tput.one:{[t]
  fm:.prophet.fit[.tput.m;t;()!()];
  fut:.prophet.make_future[fm;2;(enlist `include_history)!enlist 0b];
  (.prophet.predict[fm;fut;()!()])`yhat
 };

.tput.check["50 threaded series match individual predictions exactly";{[t]
  spec:.prophet.spec .tput.o;
  ids:asc `$("series",/:string til 50);
  ts:{[t;i] ([] id:(count t)#i; ds:t`ds; y:t[`y]+0.2*"J"$6_string i)}[t] each ids;
  a:.fc.forecast[spec;raze ts;2;(enlist `threads)!enlist 1b];
  e:raze .tput.one each ts;
  all (a[`id]~raze 2#/:ids; a[`ds]~100#2021.01.13 2021.01.14;
    (-8!a`prophet)~(-8!e); `.prophet.spec in key .fc._registry)
 };.tput.t];

.tput.check["driver alias, fitted values and refit cross-validation";{[t]
  spec:.prophet.spec .tput.o,(enlist `alias)!enlist `custom;
  t[`id]:12#`a;
  a:.fc.forecast[spec;t;2;(enlist `fitted)!enlist 1b];
  cv:.fc.cross_validation[spec;t;`h`n_windows`step_size!(2;2;2)];
  fm:.prophet.fit[.tput.m;t;()!()];
  all ((a[`forecast]`custom)~.tput.one t;
    (a[`fitted]`custom)~(.prophet.predict[fm;t;()!()])`yhat;
    cv[`custom]~raze .tput.one each (8#t;10#t))
 };.tput.t];

.tput.check["driver uses aligned future regressors";{[t]
  t[`id]:12#`a;
  t[`temp]:12 11 12 13 14 15 13 18 17 16 13 12f;
  fut:([] id:2#`a;ds:2021.01.13 2021.01.14;temp:18 11f);
  m:.prophet.add_regressor[.tput.m;`temp;()!()];
  spec:.prophet.spec (enlist `model)!enlist m;
  a:.fc.forecast[spec;t;2;(enlist `X)!enlist reverse fut];
  fm:.prophet.fit[m;t;()!()];
  (spec[`needs]~enlist `temp) and a[`prophet]~(.prophet.predict[fm;fut;()!()])`yhat
 };.tput.t];

.tput.check["driver scores only observed rows with a regressor gap";{[t]
  t[`id]:12#`a;
  t[`temp]:12 11 12 13 14 15 13 18 17 16 13 12f;
  t:t (til count t) except 4;
  fut:([] id:2#`a;ds:2021.01.13 2021.01.14;temp:18 11f);
  m:.prophet.add_regressor[.tput.m;`temp;()!()];
  fm:.prophet.fit[m;t;()!()];
  expected:(.prophet.predict[fm;t;()!()])`yhat;
  spec:.prophet.spec (enlist `model)!enlist m;
  a:.fc.forecast[spec;t;2;`X`fitted!(fut;1b)];
  fv:a[`fitted]`prophet;
  cv:.fc.cross_validation[spec;t;`h`n_windows`step_size`refit`fitted!(2;2;2;0b;1b)];
  all ((a[`forecast]`prophet)~(.prophet.predict[fm;fut;()!()])`yhat;
    4 12~where null cv[`fitted]`prophet;
    (where null fv)~enlist 4; expected~fv where not null fv)
 };.tput.t];

.tput.check["driver forwards the first fit without refitting";{[t]
  t[`id]:12#`a;
  spec:.prophet.spec .tput.o;
  cv:.fc.cross_validation[spec;t;`h`n_windows`step_size`refit!(2;2;2;0b)];
  fm:.prophet.fit[.tput.m;8#t;()!()];
  cv[`prophet]~(.prophet.predict[fm;8_t;()!()])`yhat
 };.tput.t];
