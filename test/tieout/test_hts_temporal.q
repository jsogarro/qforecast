-1 "\ntieout: temporal aggregation and cross-temporal reconciliation";
.th6.ref:.j.k raze read0 `:test/reference/hts_temporal.json;
.th6.spec:(key .th6.ref`spec)!`long$value .th6.ref`spec;
.th6.opts:(enlist `temporal)!enlist 1b;
.th6.frame:{.thts._make_input[x;`id`temporal_id]};
.th6.tags:{(key x)!{`$x} each value x};
.th6.check:{[label;f]
  result:@[{x[]};f;{x}];
  .tst._record["hts6 ",label;1b~result;$[10h=type result;result;-3!result]]
 };
.th6.match:{[t;obj]
  expected:.th6.frame obj;
  if[not (cols t)~cols expected; :0b];
  ks:(cols t) inter `temporal_id`id`ds;
  if[not (t ks)~expected ks; :0b];
  all {[t;expected;c] .tst._approx_ok[t c;expected c;1e-9]}[t;expected] each (cols t) except ks
 };
.th6.aggregation:{[name;o;unused]
  c:.th6.ref name;
  r:.hts.aggregate_temporal[reverse .th6.frame c`input;.th6.spec;o];
  if[not `Y`S`tags~key r; :"wrong result keys"];
  if[not (r`S)~.thts2._make_s c`S; :"wrong summing structure"];
  if[not (r`tags)~.th6.tags c`tags; :"wrong temporal tags"];
  .th6.match[r`Y;c`Y]
 };
.th6.check["monthly quarters and years";.th6.aggregation[`monthly;()!();]];
.th6.ex:(enlist `price)!enlist `mean`last;
.th6.check["incomplete first period and exogenous values";
  .th6.aggregation[`partial;(enlist `exog_vars)!enlist .th6.ex;]];
.th6.global:(enlist `aggregation_type)!enlist `global;
.th6.grid_error:"invalid_arg: put all series on a common date grid or use local aggregation";
.tst.assert_throws_like["hts6 global rejects ragged series";{
  t:.th6.frame .th6.ref[`global;`input];
  .hts.aggregate_temporal[reverse t;.th6.spec;.th6.global]
 };.th6.grid_error];
.tst.assert_throws_like["hts6 global rejects equal counts on different dates";{
  t:([] id:`a`a`b`b;ds:1 2 1 3;y:1 2 3 4f);
  .hts.aggregate_temporal[t;`pair`step!2 1;.th6.global]
 };.th6.grid_error];
.th6.check["global common grid";.th6.aggregation[`future;.th6.global;]];
.th6.check["future grid without targets";.th6.aggregation[`future;()!();]];

.th6.strict:first .thts.ref`cases;
.th6.history:.thts._make_ref_y .th6.strict`Y;
.th6.future:.th6.ref`future;
.th6.s:.thts2._make_s .th6.future`S;
.th6.tt:.th6.tags .th6.future`tags;
.th6.cs:.th6.tags .th6.strict`tags;
.th6.check["strict_3level future";{
  .th6.match[.hts.future_frame[reverse .th6.history;`month;12];.th6.future`input]
 }];
.th6.check["strict_3level cross-temporal tags";{
  t:.th6.frame .th6.ref`reconciled;
  ct:.hts.cross_temporal_tags[t;.th6.cs;.th6.tt];
  (`Y`tags~key ct) and ((ct`Y)~update cross_temporal_id:`$.th6.ref`cross_ids from t) and
    (ct`tags)~.th6.tags .th6.ref`cross_tags
 }];
.th6.reconcile:{[t]
  recs:(.hts.bottom_up[];.hts.min_trace[(enlist `method)!enlist `ols]);
  .hts.reconcile[t;.th6.s;.th6.tt;recs;.th6.opts]
 };
.th6.check["strict_3level temporal BottomUp and MinTrace";{
  result:.th6.reconcile .th6.frame .th6.ref`forecasts;
  .th6.match[result;.th6.ref`reconciled]
 }];
.th6.check["strict_3level naive cross-sectional then temporal pipeline";{
  base:.fc.forecast[enlist .fc.naive[()!()];.th6.history;12;(enlist `freq)!enlist `month];
  spatial:.hts.reconcile[base;.thts2._make_s .th6.strict`S;.th6.cs;.hts.bottom_up[];()!()];
  if[not .th6.match[spatial;.th6.ref`pipeline]; :"cross-sectional pipeline mismatch"];
  a:.hts.aggregate_temporal[spatial;.th6.spec;(enlist `target_cols)!enlist `naive_bottom_up];
  yh:update adjusted:naive_bottom_up+7f*not temporal_id in .th6.tt`month from a`Y;
  if[not .th6.match[yh;.th6.ref`forecasts]; :"aggregated forecast mismatch"];
  out:.th6.reconcile reverse yh;
  if[not .th6.match[out;.th6.ref`reconciled]; :"reconciliation mismatch"];
  all {[out;c]
    mat:13 cut out c;
    .tst._approx_ok[mat;.hts._sum_up[.th6.s;-12#mat];1e-9]
   }[out] each 5_cols out
 }];
