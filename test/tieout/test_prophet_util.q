-1 "\ntieout: Prophet JSON and utilities";

.tpu.ref:.j.k raze read0 `:test/reference/prophet_util.json;
.tpu.check:{[nm;fn;arg]
  r:@[fn;arg;{x}];
  .tst._record["prophet ",nm;1b~r;$[1b~r;"";-3!r]]
 };

.tpu.hex:{[v] {2_-3!0x0 vs x} each (),v};
.tpu.bits:{[p]
  ks:key .tpu.ref`bits;
  ks!.tpu.hex each p ks
 };

.tpu.check["Python parameters match IEEE bytes";{[r]
  fm:.prophet.from_json r`model;
  r[`bits]~.tpu.bits fm`params
 };.tpu.ref];

.tpu.check["Python parameters survive JSON round trip";{[r]
  fm:.prophet.from_json .prophet.to_json .prophet.from_json r`model;
  r[`bits]~.tpu.bits fm`params
 };.tpu.ref];

.tpu.check["warm start matches Python";{[r]
  p:.prophet.warm_start_params .prophet.from_json r`model;
  r[`bits]~.tpu.bits p
 };.tpu.ref];

.tpu.check["original-scale regressor coefficients";{[r]
  a:.prophet.regressor_coefficients .prophet.from_json r`model;
  e:r`coefficients;
  all ((cols a)~key e; a[`regressor]~`$e`regressor; a[`regressor_mode]~`$e`regressor_mode;
    all {[a;e;k] .tst._approx_ok[a k;e k;1e-12]}[a;e] each 2_key e)
 };.tpu.ref];

.tpu.score:{[k]
  fm:.prophet.from_json .tpu.ref k;
  if[100<>fm`uncertainty_samples; '"saved uncertainty_samples"];
  f:.tpu.ref`future;
  f[`ds]:"D"$f`ds;
  got:.prophet.predict[fm;flip f;(enlist `uncertainty_samples)!enlist 0];
  e:.tpu.ref`forecast;
  if[not (cols got)~key e; '"forecast columns"];
  if[not got[`ds]~"D"$e`ds; '"forecast dates"];
  {[a;e;c] if[not .tst._approx_ok[a c;e c;1e-9]; '("forecast ",string c)]}[got;e] each 1_key e;
  1b
 };
{.tpu.check["Python deterministic forecast ",string x;.tpu.score;x]} each `model`minimal;
