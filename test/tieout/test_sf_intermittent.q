-1 "\ntieout: sf intermittent demand";
.tsi.ref:.j.k raze read0 `:test/reference/sf_intermittent.json;

.tsi.compare:{[actual;expected;tol]
  if[not .tst._approx_ok[actual;expected;tol];
    '"actual=",(-3!actual)," expected=",-3!expected];
  1b
 };
.tsi.series:{[c;nm]
  o:$[nm~`tsb;c`tsb;()!()];
  m:.tsi.ctor[nm] o;
  t:.tsi.table c`y;
  h:`long$c`h;
  want:(c`models)nm;
  r:.fc.forecast[enlist m;t;h;(enlist `fitted)!enlist 1b];
  tol:$[nm in `croston`croston_sba`tsb;1e-10;1e-8];
  .tsi.compare[(r`forecast)nm;want`mean;tol];
  .tsi.compare[(r`fitted)nm;.tsfs._parse_float want`fitted;tol];
  fs:.fc.fit[enlist m;t;()!()];
  ((r`forecast)~.fc.predict[fs;h;()!()]) and (r`fitted)~.fc.fitted_values fs
 };

/ Compare the optimised SES components with the same objectives as the oracle.
.tsi.component:{[y;c]
  nm:c`name;
  v:$[nm~"demand";.sf._demand y;
      nm~"intervals";.sf._intervals y;
      [k:"J"$6_nm;.sf._chunk_sums[((count y) mod k)_y;k]]];
  a:.sf._ses_opt_alpha[v;0.1 0.3];
  .tsi.compare[a;c`alpha;1e-6];
  sse:.sf._ses_sse[a;v];
  (not null sse) and sse<=(1f+1e-8)*c`sse
 };
{[c]
  {[c;nm] .tsi.check[c[`name]," ",string nm;.tsi.series[c;];nm]}[c] each .tsi.models;
  {[c;part] .tsi.check[c[`name]," SSE ",part`name;.tsi.component[c`y;];part]}[c] each c`components;
 } each .tsi.ref`series_cases;

.tsi.conformal:{[c]
  t:.tsfs._make_input[c`input;"date"];
  h:`long$c`h;
  ci:.fc.conformal[`n_windows`h`method!(`long$c`n_windows;h;`$c`method)];
  m:.sf.croston[(enlist `prediction_intervals)!enlist ci];
  fs:.fc.fit[enlist m;t;()!()];
  pr:.fc.predict[fs;h;(enlist `level)!enlist c`levels];
  fc:.fc.forecast[enlist .sf.croston[()!()];t;h;`level`intervals!(c`levels;ci)];
  exp_t:.tsfs._make_ref_df[c`forecast;"date"];
  if[not (cols fc)~cols exp_t;'"conformal columns"];
  {[fc;exp_t;col] .tsi.compare[fc col;exp_t col;1e-10]}[fc;exp_t] each (cols fc) except `id`ds;
  (pr~fc) and (`id`ds#fc)~`id`ds#exp_t
 };
{.tsi.check["Croston ",x`method;.tsi.conformal;x]} each .tsi.ref`conformal_cases;
