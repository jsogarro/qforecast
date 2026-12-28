-1 "\ntieout: prophet deterministic forecasts and MAP fits";

.tfit.ref:.j.k raze read0 `:test/reference/prophet_fit.json;
.tfit.settings:.tfit.ref`oracle_settings;
.tfit.yhat_gate:0.01;
.tfit.delta_gate:0.3;
/ Only fitted history can exceed the global yhat gate. All future rows use 1%.
/ Comments give measured scaled yhat and delta errors.
/ Reason: q's fit has a higher posterior than Prophet's stopping point, which the test asserts (lp gap > 1e-3) for these cases.
.tfit.exceptions:flip `name`history`delta!flip (
  (`daily_731_logistic;      0.01;   0.80);   / measured 0.0024, 0.797
  (`daily_730_default;       0.01;   0.39);   / measured 0.0051, 0.388
  (`daily_730_multiplicative;0.01;   0.41);   / measured 0.0047, 0.400
  (`daily_730_logistic;      0.01;   1.26);   / measured 0.0076, 1.253
  (`daily_730_holidays;      0.01;   0.40);   / measured 0.0051, 0.399
  (`hourly_1440_logistic;    0.0104; 0.83);   / measured 0.01027, 0.828
  (`monthly_120_logistic;    0.01;   0.50);   / measured 0.0032, 0.499
  (`holiday_730_logistic;    0.01;   0.32));  / measured 0.0032, 0.312
.tst.assert["prophet fit oracle settings";
  (0b~.tfit.settings`jacobian) and (17=.tfit.settings`sig_figs) and "constrained"~.tfit.settings`params_scale];
.tst.assert["prophet fit seven series x four configurations"; 28=count distinct {x`name} each .tfit.ref`cases];

.tfit._case:{[c]
  kind:c`ds_kind;
  hol:.tpl._build_holidays[c`holidays; kind];
  mo:$[99h=type c`model_opts; c`model_opts; (0#`)!()];
  o:.tpl._build_model_opts[mo; hol];
  o:o,(enlist `uncertainty_samples)!enlist 0;
  m:.prophet.model o;
  if[count c`added_regressors; m:.tpl._apply_added_reg/[m; c`added_regressors]];
  t:.tpl._build_table[c`input; kind; ()];
  fut:.tpl._build_table[c`future; kind; ()];
  expected:.tpl._build_table[c`forecast; kind; ()];
  d:.prophet._data[m;t];
  `m`t`d`fut`expected`params!(m;t;d;fut;expected;.tpl._parse_par c`params)
 };

.tfit._fixed:{[case]
  a:case 1;
  fm:(a`d)`model;
  fm[`params]:a`params;
  actual:.prophet.predict[fm; a`fut; ()!()];
  e:a`expected;
  if[not (cols actual)~cols e; '"forecast columns"];
  if[not actual[`ds]~e`ds; '"forecast dates"];
  {[actual;e;k]
    if[not .tst._approx_ok[actual k;e k;1e-9]; '("forecast ",string k)]
   }[actual;e] each (cols e) except `ds;
  `ok
 };

.tfit._components:{[case]
  a:case 1;
  fm:(a`d)`model;
  fm[`params]:a`params;
  cc:.prophet.predict_components[fm; a`fut];
  e:a`expected;
  if[not (cols cc)~(cols e) except `ds`trend`cap`floor`yhat; '"component columns"];
  {[cc;e;k]
    if[not .tst._approx_ok[cc k;e k;1e-9]; '("component ",string k)]
   }[cc;e] each cols cc;
  `ok
 };

.tfit._future:{[case]
  c:case 0; a:case 1;
  fm:(a`d)`model;
  fm[`params]:a`params;
  fr:first c`freq;
  freq:$[fr in "M"; `month; fr in "h"; 0D01:00:00; 1D00:00:00];
  n:`long$c`periods;
  ds:(a`fut)`ds;
  full:.prophet.make_future[fm; n; (enlist `freq)!enlist freq];
  tail:.prophet.make_future[fm; n; `freq`include_history!(freq;0b)];
  if[not full~([] ds:ds); '"history or future dates"];
  if[not tail~([] ds:(neg n)#ds); '"future only dates"];
  `ok
 };

.tfit._yhat_ok:{[yh;yref;n;scale;history_gate]
  cut_at:count[yh]-n;
  .tst._approx_ok[cut_at#yh;cut_at#yref;history_gate*scale] and
    .tst._approx_ok[cut_at _ yh;cut_at _ yref;.tfit.yhat_gate*scale]
 };
.tst.assert["prophet hourly logistic rejects 1.02% future error";
  not .tfit._yhat_ok[0 0.0102;0 0f;1;1f;first (select from .tfit.exceptions where name=`hourly_1440_logistic)`history]];

.tfit._refit:{[case]
  c:case 0; a:case 1;
  fm:.prophet.fit[a`m; a`t; ()!()];
  if[not all `iterations`gradient_norm`reason in key fm`opt; '"missing optimiser diagnostics"];
  lp:.prophet.logpost[a`d; fm`params];
  if[not .tst._approx_ok[fm`lp;lp;1e-9]; '"reported posterior differs from recomputed value"];
  if[not .tst._approx_ok[fm`y_scale;c`y_scale;1e-12]; '"scale"];
  yh:(.prophet.predict[fm; a`fut; ()!()])`yhat;
  dl:(fm`params)`delta;
  yref:(a`expected)`yhat;
  dref:(a`params)`delta;
  gap:lp-c`lp__;
  n:`long$c`periods;
  err:(abs yh-yref)%c`y_scale;
  dy:max (neg n) _ err;
  future_err:max (neg n)#err;
  dd:max abs dl-dref;
  detail:"lp gap, scaled history and future errors, delta error: ",-3!(gap;dy;future_err;dd);
  -1 "  ",c[`name]," ",detail;
  / Gate 3: the q fit passes Prophet's stopping point; global bounds yhat 0.01 and delta 0.3, exceptions listed above.
  ex:select from .tfit.exceptions where name=`$c`name;
  yg:$[count ex; first ex`history; .tfit.yhat_gate];
  dg:$[count ex; first ex`delta; .tfit.delta_gate];
  if[not gap>=-1e-6; 'detail];
  if[count[ex] and not gap>1e-3; 'detail];
  if[not .tfit._yhat_ok[yh;yref;n;c`y_scale;yg]; 'detail];
  if[not .tst._approx_ok[dl;dref;dg]; 'detail];
  `ok
 };

.tfit._run:{[c]
  a:@[.tfit._case;c;{(`err;x)}];
  if[`err~first a; :.tst._record["prophet setup ",c`name; 0b; last a]];
  {[c;a;nm;fn]
    res:@[fn;(c;a);{x}];
    .tst._record["prophet ",nm," ",c`name; res~`ok; $[res~`ok;"";res]]
   }[c;a;;]'[("fixed";"components";"future";"MAP");(.tfit._fixed;.tfit._components;.tfit._future;.tfit._refit)];
 };
.tfit._run each .tfit.ref`cases;
