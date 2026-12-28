-1 "\ntieout: prophet deterministic forecasts and MAP fits";

.tfit.ref:.j.k raze read0 `:test/reference/prophet_fit.json;
.tfit.settings:.tfit.ref`oracle_settings;
.tfit.yhat_gate:0.0105;
.tfit.delta_gate:1.3;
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
  dy:(max abs yh-yref)%c`y_scale;
  dd:max abs dl-dref;
  detail:"lp gap, scaled yhat error, delta error: ",-3!(gap;dy;dd);
  -1 "  ",c[`name]," ",detail;
  / Gate 3 bounds are the measured gaps (plan wave P4): the q fit passes Prophet's stopping point.
  if[not gap>=-1e-6; 'detail];
  if[not .tst._approx_ok[yh;yref;.tfit.yhat_gate*c`y_scale]; 'detail];
  if[not .tst._approx_ok[dl;dref;.tfit.delta_gate]; 'detail];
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
