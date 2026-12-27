/ Unit tests and edge-case guards for Wave H2 (qforecast.hts single-level methods & driver)

-1 "\nunit: hts single-level constructors, coherence, edge cases, and reconcile validation";

/ Build a small 3-level strict hierarchy: US -> East/West -> BOS/NYC/LAX/SFO (4 dates)
.thts2u.base_raw:([]
  Country:16#`US;
  Region:raze 4#enlist `East`East`West`West;
  City:raze 4#enlist `BOS`NYC`LAX`SFO;
  ds:raze {[d] 4#d} each 2021.01.01 2021.02.01 2021.03.01 2021.04.01;
  y:10 20 30 40 12 24 36 48 15 25 35 45 14 26 34 46f);
.thts2u.agg:.hts.aggregate[.thts2u.base_raw; (`Country; `Country`Region; `Country`Region`City); ()!()];
.thts2u.Y:.thts2u.agg`Y;
.thts2u.S:.thts2u.agg`S;
.thts2u.tags:.thts2u.agg`tags;

/ Base forecasts (intentionally incoherent, h=2)
.thts2u.yhat:([]
  id:raze {[u] 2#u} each (.thts2u.S)`ids;
  ds:raze 7#enlist 2021.05.01 2021.06.01;
  m1:120 130 45 50 85 95 16 18 28 30 38 42 52 58f;
  m1_lo_80:110 120 40 45 80 90 12 14 24 26 34 38 48 54f;
  m1_hi_80:130 140 50 55 90 100 20 22 32 34 42 46 56 62f;
  m2:105 115 35 40 75 80 15 16 25 26 35 36 45 48f);

/ Grouped hierarchy (non-strict): All -> A1/A2 x B1/B2
.thts2u.grp_raw:([]
  Total:8#`All;
  GroupA:raze 2#enlist `A1`A1`A2`A2;
  GroupB:raze 2#enlist `B1`B2`B1`B2;
  ds:raze {[d] 4#d} each 2021.01.01 2021.02.01;
  y:10 20 30 40 12 22 32 42f);
.thts2u.gagg:.hts.aggregate[.thts2u.grp_raw; (`Total; `Total`GroupA; `Total`GroupB; `Total`GroupA`GroupB); ()!()];
.thts2u.gY:.thts2u.gagg`Y;
.thts2u.gS:.thts2u.gagg`S;
.thts2u.gtags:.thts2u.gagg`tags;
.thts2u.gyhat:([]
  id:(.thts2u.gS)`ids;
  ds:9#2021.03.01;
  m1:110 35 75 45 65 11 21 31 41f);

.thts2u._check_coh:{[nm;tbl;s;col]
  ns:count s`ids;
  nb:count s`bottom;
  v:`float$tbl col;
  h:(`long$count v) div ns;
  mat:h cut v;
  imp:.hts._sum_up[s; (ns-nb)_mat];
  ok:(not any null v) and .tst._approx_ok[mat; imp; 1e-9];
  .tst.assert[nm; ok];
 };

/ ---------------------------------------------------------------------------
/ 1. Constructor contracts and validation
/ ---------------------------------------------------------------------------
.thts2u.bu:.hts.bottom_up[];
.tst.assert_equal["bottom_up[] keys"; key .thts2u.bu; `name`method`opts];
.tst.assert_equal["bottom_up[] name"; .thts2u.bu`name; `bottom_up];
.tst.assert_equal["bottom_up[] method"; .thts2u.bu`method; `bottom_up];
.tst.assert_equal["bottom_up[()!()] equals bottom_up[]"; .hts.bottom_up[()!()]; .thts2u.bu];
.tst.assert_equal["bottom_up custom name"; (.hts.bottom_up[(enlist `name)!enlist `bu])`name; `bu];
.tst.assert_throws["bottom_up rejects unknown opt"; {.hts.bottom_up[(enlist `bogus)!enlist 1]}];
.tst.assert_throws["bottom_up rejects null name"; {.hts.bottom_up[(enlist `name)!enlist `]}];
.tst.assert_throws["bottom_up rejects non-dict arg"; {.hts.bottom_up 123}];

.thts2u.td_fp:.hts.top_down[(enlist `method)!enlist `forecast_proportions];
.thts2u.td_ap:.hts.top_down[(enlist `method)!enlist `average_proportions];
.thts2u.td_pa:.hts.top_down[(enlist `method)!enlist `proportion_averages];
.tst.assert_equal["top_down keys"; key .thts2u.td_fp; `name`method`opts];
.tst.assert_equal["top_down default name fp"; .thts2u.td_fp`name; `top_down_forecast_proportions];
.tst.assert_equal["top_down default name ap"; .thts2u.td_ap`name; `top_down_average_proportions];
.tst.assert_equal["top_down default name pa"; .thts2u.td_pa`name; `top_down_proportion_averages];
.tst.assert_equal["top_down custom name";
  (.hts.top_down[`method`name!(`forecast_proportions; `td_custom)])`name; `td_custom];
.tst.assert_throws["top_down rejects missing method"; {.hts.top_down[()!()]}];
.tst.assert_throws["top_down rejects unknown method"; {.hts.top_down[(enlist `method)!enlist `bad_method]}];
.tst.assert_throws["top_down rejects unknown opt"; {.hts.top_down[`method`extra!(`forecast_proportions; 1)]}];
.tst.assert_throws["top_down rejects non-dict"; {.hts.top_down `forecast_proportions}];

.thts2u.ml:`$"Country/Region";
.thts2u.mo_fp:.hts.middle_out[`middle_level`top_down_method!(.thts2u.ml; `forecast_proportions)];
.thts2u.mo_ap:.hts.middle_out[`middle_level`top_down_method!(.thts2u.ml; `average_proportions)];
.thts2u.mo_pa:.hts.middle_out[`middle_level`top_down_method!(.thts2u.ml; `proportion_averages)];
.tst.assert_equal["middle_out keys"; key .thts2u.mo_fp; `name`method`opts];
.tst.assert_equal["middle_out sanitized default name"; .thts2u.mo_fp`name; `middle_out_Country_Region_forecast_proportions];
.tst.assert_equal["middle_out custom name";
  (.hts.middle_out[`middle_level`top_down_method`name!(.thts2u.ml; `forecast_proportions; `mo1)])`name; `mo1];
.tst.assert_throws["middle_out rejects missing middle_level";
  {.hts.middle_out[(enlist `top_down_method)!enlist `forecast_proportions]}];
.tst.assert_throws["middle_out rejects missing top_down_method";
  {.hts.middle_out[(enlist `middle_level)!enlist .thts2u.ml]}];
.tst.assert_throws["middle_out rejects null middle_level";
  {.hts.middle_out[`middle_level`top_down_method!(`; `forecast_proportions)]}];
.tst.assert_throws["middle_out rejects unknown top_down_method";
  {.hts.middle_out[`middle_level`top_down_method!(.thts2u.ml; `bogus)]}];
.tst.assert_throws["middle_out rejects unknown opt";
  {.hts.middle_out[`middle_level`top_down_method`extra!(.thts2u.ml; `forecast_proportions; 1)]}];

/ ---------------------------------------------------------------------------
/ 2. Coherence invariant across all methods and MiddleOut boundary levels
/ ---------------------------------------------------------------------------
.thts2u.all_recs:(.thts2u.bu; .thts2u.td_fp; .thts2u.td_ap; .thts2u.td_pa;
  .thts2u.mo_fp; .thts2u.mo_ap; .thts2u.mo_pa);
.thts2u.res_all:.hts.reconcile[.thts2u.yhat; .thts2u.S; .thts2u.tags; .thts2u.all_recs;
  (enlist `fitted)!enlist .thts2u.Y];

/ Interval columns preserved and not treated as base models
.tst.assert["interval cols preserved"; all `m1_lo_80`m1_hi_80 in cols .thts2u.res_all];
.tst.assert["interval cols not reconciled"; not `m1_lo_80_bottom_up in cols .thts2u.res_all];

{[r]
  c1:`$"m1_",string r`name;
  c2:`$"m2_",string r`name;
  .thts2u._check_coh["coherence m1 ",string r`name; .thts2u.res_all; .thts2u.S; c1];
  .thts2u._check_coh["coherence m2 ",string r`name; .thts2u.res_all; .thts2u.S; c2];
 } each .thts2u.all_recs;

/ MiddleOut at top level equals TopDown; at bottom level equals BottomUp
.thts2u.mo_top:.hts.middle_out[`middle_level`top_down_method`name!(`Country; `average_proportions; `mo_top)];
.thts2u.mo_bot:.hts.middle_out[`middle_level`top_down_method`name!(`$"Country/Region/City"; `forecast_proportions; `mo_bot)];
.thts2u.res_bnd:.hts.reconcile[.thts2u.yhat; .thts2u.S; .thts2u.tags; (.thts2u.mo_top; .thts2u.mo_bot);
  (enlist `fitted)!enlist .thts2u.Y];
.tst.assert_approx["middle_out at top level equals top_down";
  .thts2u.res_bnd`m1_mo_top; .thts2u.res_all`m1_top_down_average_proportions; 1e-12];
.tst.assert_approx["middle_out at bottom level equals bottom_up";
  .thts2u.res_bnd`m1_mo_bot; .thts2u.res_all`m1_bottom_up; 1e-12];
.thts2u._check_coh["coherence middle_out top"; .thts2u.res_bnd; .thts2u.S; `m1_mo_top];
.thts2u._check_coh["coherence middle_out bottom"; .thts2u.res_bnd; .thts2u.S; `m1_mo_bot];

/ Already-coherent base forecasts stay unchanged under BU, TD(fp), MO(fp)
.thts2u.coh_yh:([] id:.thts2u.res_all`id; ds:.thts2u.res_all`ds; m1:.thts2u.res_all`m1_bottom_up);
.thts2u.res_coh:.hts.reconcile[.thts2u.coh_yh; .thts2u.S; .thts2u.tags;
  (.thts2u.bu; .thts2u.td_fp; .thts2u.mo_fp); ()!()];
.tst.assert_approx["already coherent unchanged: bottom_up";
  .thts2u.res_coh`m1_bottom_up; .thts2u.coh_yh`m1; 1e-12];
.tst.assert_approx["already coherent unchanged: top_down fp";
  .thts2u.res_coh`m1_top_down_forecast_proportions; .thts2u.coh_yh`m1; 1e-12];
.tst.assert_approx["already coherent unchanged: middle_out fp";
  .thts2u.res_coh`m1_middle_out_Country_Region_forecast_proportions; .thts2u.coh_yh`m1; 1e-12];

/ ---------------------------------------------------------------------------
/ 3. Grouped (non-strict) hierarchy guards
/ ---------------------------------------------------------------------------
.thts2u.res_gbu:.hts.reconcile[.thts2u.gyhat; .thts2u.gS; .thts2u.gtags; .thts2u.bu; ()!()];
.thts2u._check_coh["grouped bottom_up coherent"; .thts2u.res_gbu; .thts2u.gS; `m1_bottom_up];
.tst.assert_approx["grouped bottom_up total sums bottom";
  first .thts2u.res_gbu`m1_bottom_up; 104f; 1e-12];

.tst.assert_throws["top_down fp rejects grouped hierarchy";
  {.hts.reconcile[.thts2u.gyhat; .thts2u.gS; .thts2u.gtags; .thts2u.td_fp; ()!()]}];
.tst.assert_throws["top_down ap rejects grouped hierarchy";
  {.hts.reconcile[.thts2u.gyhat; .thts2u.gS; .thts2u.gtags; .thts2u.td_ap; (enlist `fitted)!enlist .thts2u.gY]}];
.tst.assert_throws["top_down pa rejects grouped hierarchy";
  {.hts.reconcile[.thts2u.gyhat; .thts2u.gS; .thts2u.gtags; .thts2u.td_pa; (enlist `fitted)!enlist .thts2u.gY]}];
.tst.assert_throws["middle_out rejects grouped hierarchy";
  {.hts.reconcile[.thts2u.gyhat; .thts2u.gS; .thts2u.gtags;
    .hts.middle_out[`middle_level`top_down_method!(`$"Total/GroupA"; `forecast_proportions)]; ()!()]}];

/ ---------------------------------------------------------------------------
/ 4. Zero historical total for proportions
/ ---------------------------------------------------------------------------
.thts2u.Y_zero:update y:0f from .thts2u.Y;
.tst.assert_throws["top_down average_proportions rejects all-zero historical total";
  {.hts.reconcile[.thts2u.yhat; .thts2u.S; .thts2u.tags; .thts2u.td_ap; (enlist `fitted)!enlist .thts2u.Y_zero]}];
.tst.assert_throws["top_down proportion_averages rejects all-zero historical total";
  {.hts.reconcile[.thts2u.yhat; .thts2u.S; .thts2u.tags; .thts2u.td_pa; (enlist `fitted)!enlist .thts2u.Y_zero]}];

/ Cancelling historical totals summing to 0 -> proportion_averages denominator is 0
.thts2u.raw_cancel:([]
  Country:8#`US;
  Region:raze 2#enlist `East`East`West`West;
  City:raze 2#enlist `BOS`NYC`LAX`SFO;
  ds:raze {[d] 4#d} each 2021.01.01 2021.02.01;
  y:10 20 30 40 -10 -20 -30 -40f);
.thts2u.Y_cancel:(.hts.aggregate[.thts2u.raw_cancel; (`Country; `Country`Region; `Country`Region`City); ()!()])`Y;
.tst.assert_throws["top_down proportion_averages rejects zero-mean historical total";
  {.hts.reconcile[.thts2u.yhat; .thts2u.S; .thts2u.tags; .thts2u.td_pa; (enlist `fitted)!enlist .thts2u.Y_cancel]}];

/ Zero total period with non-zero bottom observation -> infinite ratio in average_proportions
.thts2u.raw_inf:([]
  Country:8#`US;
  Region:raze 2#enlist `East`East`West`West;
  City:raze 2#enlist `BOS`NYC`LAX`SFO;
  ds:raze {[d] 4#d} each 2021.01.01 2021.02.01;
  y:10 -10 5 -5 10 20 30 40f);
.thts2u.Y_inf:(.hts.aggregate[.thts2u.raw_inf; (`Country; `Country`Region; `Country`Region`City); ()!()])`Y;
.tst.assert_throws["top_down average_proportions rejects zero total with non-zero bottom";
  {.hts.reconcile[.thts2u.yhat; .thts2u.S; .thts2u.tags; .thts2u.td_ap; (enlist `fitted)!enlist .thts2u.Y_inf]}];

/ MiddleOut rejects zero historical total on one middle-level subtree
.thts2u.raw_mzero:update y:0f from .thts2u.base_raw where Region=`East;
.thts2u.Y_mzero:(.hts.aggregate[.thts2u.raw_mzero; (`Country; `Country`Region; `Country`Region`City); ()!()])`Y;
.tst.assert_throws["middle_out average_proportions rejects zero subtree total";
  {.hts.reconcile[.thts2u.yhat; .thts2u.S; .thts2u.tags; .thts2u.mo_ap; (enlist `fitted)!enlist .thts2u.Y_mzero]}];
.tst.assert_throws["middle_out proportion_averages rejects zero subtree total";
  {.hts.reconcile[.thts2u.yhat; .thts2u.S; .thts2u.tags; .thts2u.mo_pa; (enlist `fitted)!enlist .thts2u.Y_mzero]}];

/ Partial zero period (all 0 on date 1, positive on dates 2-4): skips 0/0 period and stays coherent
.thts2u.raw_pzero:update y:0f from .thts2u.base_raw where ds=2021.01.01;
.thts2u.Y_pzero:(.hts.aggregate[.thts2u.raw_pzero; (`Country; `Country`Region; `Country`Region`City); ()!()])`Y;
.thts2u.res_pzero:.hts.reconcile[.thts2u.yhat; .thts2u.S; .thts2u.tags; (.thts2u.td_ap; .thts2u.td_pa);
  (enlist `fitted)!enlist .thts2u.Y_pzero];
.thts2u._check_coh["partial zero period ap coherent"; .thts2u.res_pzero; .thts2u.S; `m1_top_down_average_proportions];
.thts2u._check_coh["partial zero period pa coherent"; .thts2u.res_pzero; .thts2u.S; `m1_top_down_proportion_averages];
/ Expected proportions from dates 2..4 (each summing to 120): 41 75 105 139 % 360
.thts2u.pz_exp:raze {(120 130f)*x} each (1f; 116f%360f; 244f%360f; 41f%360f; 75f%360f; 105f%360f; 139f%360f);
.tst.assert_approx["partial zero period ap expected values";
  .thts2u.res_pzero`m1_top_down_average_proportions; .thts2u.pz_exp; 1e-10];
.tst.assert_approx["partial zero period pa expected values";
  .thts2u.res_pzero`m1_top_down_proportion_averages; .thts2u.pz_exp; 1e-10];

/ ---------------------------------------------------------------------------
/ 5. Required error guards: middle_level missing, model col missing, fitted absent
/ ---------------------------------------------------------------------------
.tst.assert_throws["middle_out rejects middle_level not in tags";
  {.hts.reconcile[.thts2u.yhat; .thts2u.S; .thts2u.tags;
    .hts.middle_out[`middle_level`top_down_method!(`NoSuchLevel; `forecast_proportions)]; ()!()]}];

/ Model column missing
.tst.assert_throws["reconcile rejects yhat with no model columns";
  {.hts.reconcile[select id, ds from .thts2u.yhat; .thts2u.S; .thts2u.tags; .thts2u.bu; ()!()]}];
.tst.assert_throws["reconcile rejects yhat with only interval columns";
  {.hts.reconcile[select id, ds, m1_lo_80, m1_hi_80 from .thts2u.yhat; .thts2u.S; .thts2u.tags; .thts2u.bu; ()!()]}];
.tst.assert_throws["reconcile rejects missing model in opts`models";
  {.hts.reconcile[.thts2u.yhat; .thts2u.S; .thts2u.tags; .thts2u.bu; (enlist `models)!enlist `missing_model]}];
.tst.assert_throws["reconcile rejects reserved col in opts`models";
  {.hts.reconcile[.thts2u.yhat; .thts2u.S; .thts2u.tags; .thts2u.bu; (enlist `models)!enlist `ds]}];

/ In-sample table absent when required
.tst.assert_throws["top_down ap rejects absent fitted";
  {.hts.reconcile[.thts2u.yhat; .thts2u.S; .thts2u.tags; .thts2u.td_ap; ()!()]}];
.tst.assert_throws["top_down pa rejects absent fitted";
  {.hts.reconcile[.thts2u.yhat; .thts2u.S; .thts2u.tags; .thts2u.td_pa; ()!()]}];
.tst.assert_throws["middle_out ap rejects absent fitted";
  {.hts.reconcile[.thts2u.yhat; .thts2u.S; .thts2u.tags; .thts2u.mo_ap; ()!()]}];
.tst.assert_throws["middle_out pa rejects absent fitted";
  {.hts.reconcile[.thts2u.yhat; .thts2u.S; .thts2u.tags; .thts2u.mo_pa; ()!()]}];

/ Methods that do not need fitted succeed without it
.thts2u.res_nofit:.hts.reconcile[.thts2u.yhat; .thts2u.S; .thts2u.tags; (.thts2u.bu; .thts2u.td_fp; .thts2u.mo_fp); ()!()];
.tst.assert_equal["no-fitted methods match with-fitted";
  .thts2u.res_nofit`m1_top_down_forecast_proportions;
  .thts2u.res_all`m1_top_down_forecast_proportions];

/ ---------------------------------------------------------------------------
/ 6. Driver input validation and future-wave nyi hooks
/ ---------------------------------------------------------------------------
.tst.assert_throws["reconcile rejects non-table yhat"; {.hts.reconcile[1 2 3; .thts2u.S; .thts2u.tags; .thts2u.bu; ()!()]}];
.tst.assert_throws["reconcile rejects keyed yhat"; {.hts.reconcile[`id xkey .thts2u.yhat; .thts2u.S; .thts2u.tags; .thts2u.bu; ()!()]}];
.tst.assert_throws["reconcile rejects empty yhat"; {.hts.reconcile[0#.thts2u.yhat; .thts2u.S; .thts2u.tags; .thts2u.bu; ()!()]}];
.tst.assert_throws["reconcile rejects null in model col";
  {.hts.reconcile[update m1:0n from .thts2u.yhat where i=0; .thts2u.S; .thts2u.tags; .thts2u.bu; ()!()]}];
.tst.assert_throws["reconcile rejects non-numeric model col";
  {.hts.reconcile[update bad:`x from .thts2u.yhat; .thts2u.S; .thts2u.tags; .thts2u.bu; ()!()]}];
.tst.assert_throws["reconcile rejects missing series in yhat";
  {.hts.reconcile[delete from .thts2u.yhat where id=`US; .thts2u.S; .thts2u.tags; .thts2u.bu; ()!()]}];
.tst.assert_throws["reconcile rejects extra series in yhat";
  {.hts.reconcile[.thts2u.yhat,2#update id:`extra from .thts2u.yhat; .thts2u.S; .thts2u.tags; .thts2u.bu; ()!()]}];
.tst.assert_throws["reconcile rejects unequal horizon counts";
  {.hts.reconcile[1_.thts2u.yhat; .thts2u.S; .thts2u.tags; .thts2u.bu; ()!()]}];
.tst.assert_throws["reconcile rejects duplicate (id, ds) in yhat";
  {.hts.reconcile[update ds:2021.05.01 from .thts2u.yhat; .thts2u.S; .thts2u.tags; .thts2u.bu; ()!()]}];
.tst.assert_throws["reconcile rejects missing series in fitted";
  {.hts.reconcile[.thts2u.yhat; .thts2u.S; .thts2u.tags; .thts2u.td_ap;
    (enlist `fitted)!enlist delete from .thts2u.Y where id=`US]}];
.tst.assert_throws["reconcile rejects duplicate (id, ds) in fitted";
  {.hts.reconcile[.thts2u.yhat; .thts2u.S; .thts2u.tags; .thts2u.td_ap;
    (enlist `fitted)!enlist .thts2u.Y,1#.thts2u.Y]}];
.tst.assert_throws["reconcile rejects non-identity bottom S";
  {.hts.reconcile[.thts2u.yhat; `ids`bottom`idx!((.thts2u.S)`ids; (.thts2u.S)`bottom;
    (0 1 2 3; 0 1; 2 3; enlist 1; enlist 0; enlist 2; enlist 3)); .thts2u.tags; .thts2u.bu; ()!()]}];
.tst.assert_throws["reconcile rejects empty reconcilers";
  {.hts.reconcile[.thts2u.yhat; .thts2u.S; .thts2u.tags; (); ()!()]}];
.tst.assert_throws["reconcile rejects duplicate reconciler names";
  {.hts.reconcile[.thts2u.yhat; .thts2u.S; .thts2u.tags; (.thts2u.bu; .thts2u.bu); ()!()]}];
.tst.assert_throws["reconcile rejects unknown reconciler method";
  {.hts.reconcile[.thts2u.yhat; .thts2u.S; .thts2u.tags; `name`method`opts!(`x; `unknown_method; ()!()); ()!()]}];
.tst.assert_throws["reconcile rejects column name collision";
  {.hts.reconcile[update m1_bottom_up:1f from .thts2u.yhat; .thts2u.S; .thts2u.tags; .thts2u.bu; ()!()]}];
.tst.assert_throws["reconcile rejects unknown opts key";
  {.hts.reconcile[.thts2u.yhat; .thts2u.S; .thts2u.tags; .thts2u.bu; (enlist `bogus)!enlist 1]}];
.tst.assert_throws["reconcile rejects invalid intervals_method";
  {.hts.reconcile[.thts2u.yhat; .thts2u.S; .thts2u.tags; .thts2u.bu; (enlist `intervals_method)!enlist `bogus]}];

/ level and temporal:1b signal nyi until Waves H5/H6
.thts2u.msg_lvl:.tst._throws_msg {.hts.reconcile[.thts2u.yhat; .thts2u.S; .thts2u.tags; .thts2u.bu; (enlist `level)!enlist 80 90]};
.tst.assert["reconcile level signals nyi"; .thts2u.msg_lvl like "nyi:*"];
.thts2u.msg_tmp:.tst._throws_msg {.hts.reconcile[.thts2u.yhat; .thts2u.S; .thts2u.tags; .thts2u.bu; (enlist `temporal)!enlist 1b]};
.tst.assert["reconcile temporal:1b signals nyi"; .thts2u.msg_tmp like "nyi:*"];

/ ---------------------------------------------------------------------------
/ 7. Custom columns, models subset, 1-level / 1x1 hierarchies, and multi-root forest
/ ---------------------------------------------------------------------------
.thts2u.cyh:`uid`t`m1`m2 xcol select id, ds, m1, m2 from .thts2u.yhat;
.thts2u.cfit:`uid`t`val xcol .thts2u.Y;
.thts2u.res_cust:.hts.reconcile[.thts2u.cyh; .thts2u.S; .thts2u.tags; .thts2u.td_pa;
  `id_col`time_col`target_col`models`fitted!(`uid; `t; `val; enlist `m1; .thts2u.cfit)];
.tst.assert_equal["custom cols + models subset cols";
  cols .thts2u.res_cust; `uid`t`m1`m2`m1_top_down_proportion_averages];
.tst.assert_approx["custom cols values match standard";
  .thts2u.res_cust`m1_top_down_proportion_averages;
  .thts2u.res_all`m1_top_down_proportion_averages; 1e-12];

/ 1-level hierarchy (bottom = top)
.thts2u.r1l:.hts.aggregate[([] Store:`S1`S2; ds:2#2021.01.01; y:10 30f); enlist enlist `Store; ()!()];
.thts2u.yh1l:([] id:`S1`S2; ds:2#2021.02.01; m1:15 25f);
.thts2u.res1l:.hts.reconcile[.thts2u.yh1l; .thts2u.r1l`S; .thts2u.r1l`tags;
  (.thts2u.bu; .thts2u.td_fp; .hts.middle_out[`middle_level`top_down_method!(`Store; `forecast_proportions)]); ()!()];
.tst.assert_approx["1-level bottom_up identity"; .thts2u.res1l`m1_bottom_up; 15 25f; 1e-12];
.tst.assert_approx["1-level top_down fp identity"; .thts2u.res1l`m1_top_down_forecast_proportions; 15 25f; 1e-12];
.tst.assert_approx["1-level middle_out fp identity"; .thts2u.res1l`m1_middle_out_Store_forecast_proportions; 15 25f; 1e-12];

/ Multi-root strict forest [2, 4, 8]
.thts2u.f_raw:([]
  Country:`C1`C1`C1`C1`C2`C2`C2`C2;
  State:`S1`S1`S2`S2`S3`S3`S4`S4;
  City:`X1`X2`X3`X4`X5`X6`X7`X8;
  ds:8#2021.01.01;
  y:10 20 30 40 5 15 25 35f);
.thts2u.fagg:.hts.aggregate[.thts2u.f_raw; (`Country; `Country`State; `Country`State`City); ()!()];
.thts2u.fyh:([] id:(.thts2u.fagg`S)`ids; ds:14#2021.02.01; m1:110 90 35 75 25 65 11 21 31 41 6 16 26 36f);
.thts2u.f_recs:(.thts2u.bu; .thts2u.td_fp; .thts2u.td_ap; .thts2u.td_pa;
  .hts.middle_out[`middle_level`top_down_method!(`$"Country/State"; `forecast_proportions)];
  .hts.middle_out[`middle_level`top_down_method!(`$"Country/State"; `average_proportions)];
  .hts.middle_out[`middle_level`top_down_method!(`$"Country/State"; `proportion_averages)]);
.thts2u.fres:.hts.reconcile[.thts2u.fyh; .thts2u.fagg`S; .thts2u.fagg`tags; .thts2u.f_recs;
  (enlist `fitted)!enlist .thts2u.fagg`Y];
{[r]
  .thts2u._check_coh["multi-root forest coherent ",string r`name;
    .thts2u.fres; .thts2u.fagg`S; `$"m1_",string r`name];
 } each .thts2u.f_recs;
.tst.assert_approx["multi-root forest bottom_up expected values";
  .thts2u.fres`m1_bottom_up; 104 84 32 72 22 62 11 21 31 41 6 16 26 36f; 1e-10];
.tst.assert_approx["multi-root forest top_down ap expected values";
  .thts2u.fres`m1_top_down_average_proportions;
  110 90 33 77 22.5 67.5 11 22 33 44 5.625 16.875 28.125 39.375; 1e-10];
.tst.assert_approx["multi-root forest top_down pa expected values";
  .thts2u.fres`m1_top_down_proportion_averages;
  110 90 33 77 22.5 67.5 11 22 33 44 5.625 16.875 28.125 39.375; 1e-10];
.tst.assert_approx["multi-root forest middle_out ap expected values";
  .thts2u.fres`m1_middle_out_Country_State_average_proportions;
  (110 90 35 75 25 65f),(35f*10 20%30f),(75f*30 40%70f),(25f*5 15%20f),65f*25 35%60f; 1e-10];

/ Model alias containing _lo_ or _hi_ is NOT misclassified as an interval column
.thts2u.yh_lo:([] id:(.thts2u.S)`ids; ds:7#2021.05.01; my_lo_col:120 45 85 16 28 38 52f);
.thts2u.res_lo:@[{.hts.reconcile[x; .thts2u.S; .thts2u.tags; .thts2u.bu; ()!()]}; .thts2u.yh_lo; {(`err; x)}];
.tst.assert["model named my_lo_col is reconciled as a model column";
  $[98h=type .thts2u.res_lo; `my_lo_col_bottom_up in cols .thts2u.res_lo; 0b]];
if[98h=type .thts2u.res_lo;
  .tst.assert_approx["my_lo_col bottom_up values";
    .thts2u.res_lo`my_lo_col_bottom_up; 134 44 90 16 28 38 52f; 1e-12]];

/ Unbalanced subtree middle_out (average_proportions) aggregates upward AFTER disaggregation
.thts2u.t_unb:([] Country:11#`US;
  Region:`R1`R1`R1`R1`R1`R2`R2`R2`R2`R2`R2;
  City:`C1`C1`C1`C2`C2`C3`C3`C3`C4`C4`C4;
  ds:2021.01.01 2021.02.01 2021.03.01 2021.02.01 2021.03.01 2021.01.01 2021.02.01 2021.03.01 2021.01.01 2021.02.01 2021.03.01;
  y:10 10 10 30 30 20 20 20 20 20 20f);
.thts2u.r_unb:.hts.aggregate[.thts2u.t_unb; (`Country; `Country`Region; `Country`Region`City); ()!()];
.thts2u.yh_unb:([] id:(.thts2u.r_unb`S)`ids; ds:7#2021.04.01; m1:200 100 100 25 25 25 25f);
.thts2u.mo_unb:.hts.middle_out[`middle_level`top_down_method!(`$"Country/Region"; `average_proportions)];
.thts2u.rec_unb:.hts.reconcile[.thts2u.yh_unb; .thts2u.r_unb`S; .thts2u.r_unb`tags; .thts2u.mo_unb;
  (enlist `fitted)!enlist .thts2u.r_unb`Y];
.thts2u._check_coh["unbalanced subtree middle_out ap coherent";
  .thts2u.rec_unb; .thts2u.r_unb`S; `m1_middle_out_Country_Region_average_proportions];
.tst.assert_approx["unbalanced subtree middle_out ap expected values";
  .thts2u.rec_unb`m1_middle_out_Country_Region_average_proportions; 225 125 100 50 75 50 50f; 1e-12];

/ _norm_tags rejects omitted intermediate level and tie-breaks equal-cardinality levels by S row order
.thts2u.s_omit:.hts.from_dense[(1 1 1 1f; 1 1 0 0f; 0 0 1 1f; 1 0 0 0f; 0 1 0 0f; 0 0 1 0f; 0 0 0 1f); `Tot`R1`R2`c1`c2`c3`c4];
.tst.assert_throws["reconcile rejects tags omitting intermediate level";
  {.hts.reconcile[([] id:.thts2u.s_omit`ids; ds:7#2021.01.01; m:120 40 80 15 25 35 45f);
    .thts2u.s_omit; `Top`Bot!(enlist `Tot; `c1`c2`c3`c4); .thts2u.td_fp; ()!()]}];

.thts2u.s_1to1:.hts.from_dense[(1 1 0 0f; 0 0 1 1f; 1 1 0 0f; 0 0 1 1f; 1 0 0 0f; 0 1 0 0f; 0 0 1 0f; 0 0 0 1f);
  `C1`C2`R1`R2`b1`b2`b3`b4];
.thts2u.tags_rev:`Region`Country`City!(`R1`R2; `C1`C2; `b1`b2`b3`b4);
.thts2u.yh_1to1:([] id:.thts2u.s_1to1`ids; ds:8#2021.01.01; m:100 200 50 50 10 30 20 60f);
.thts2u.rec_1to1:.hts.reconcile[.thts2u.yh_1to1; .thts2u.s_1to1; .thts2u.tags_rev; .thts2u.td_fp; ()!()];
.tst.assert_approx["equal-cardinality 1-to-1 levels tie-break by S row order (Country anchors top_down)";
  .thts2u.rec_1to1`m_top_down_forecast_proportions; 100 200 100 200 25 75 50 150f; 1e-12];

/ Invalid level in .hts.reconcile raises invalid_arg: (not nyi: or silent pass)
.tst.assert_throws["reconcile rejects negative level with invalid_arg";
  {.hts.reconcile[.thts2u.yh_lo; .thts2u.S; .thts2u.tags; .thts2u.bu; (enlist `level)!enlist -10]}];
.tst.assert_throws["reconcile rejects empty string level with invalid_arg";
  {.hts.reconcile[.thts2u.yh_lo; .thts2u.S; .thts2u.tags; .thts2u.bu; (enlist `level)!enlist ""]}];

/ _is_interval_col branches: dash syntax, median suffixes, bare _median/-median
.tst.assert_equal["_is_interval_col detects dash lo"; .hts._is_interval_col `$"m1-lo-80"; 1b];
.tst.assert_equal["_is_interval_col detects dash hi"; .hts._is_interval_col `$"m1-hi-95"; 1b];
.tst.assert_equal["_is_interval_col detects _median"; .hts._is_interval_col `m1_median; 1b];
.tst.assert_equal["_is_interval_col detects -median"; .hts._is_interval_col `$"m1-median"; 1b];
.tst.assert_equal["_is_interval_col rejects bare _median"; .hts._is_interval_col `$"_median"; 0b];
.tst.assert_equal["_is_interval_col rejects bare -median"; .hts._is_interval_col `$"-median"; 0b];

/ ---------------------------------------------------------------------------
/ 8. Phase 3 edge cases: mismatched timestamps, unordered tags, finiteness,
/    enumerated ids, raw reconciler validation, scale-invariant fp, overflow
/ ---------------------------------------------------------------------------
/ Reject mismatched timestamps across series even when horizon lengths match
.thts2u.yh_mis:update ds:ds+1 from .thts2u.yhat where id=`US;
.tst.assert_throws_like["reconcile rejects mismatched timestamps across series in yhat";
  {.hts.reconcile[.thts2u.yh_mis; .thts2u.S; .thts2u.tags; .thts2u.bu; ()!()]}; "*identical timestamps*"];

/ Unordered tags entries produce identical reconciliation results (top_down and middle_out)
.thts2u.tags_shuf:(`Country; `$"Country/Region"; `$"Country/Region/City")!(
  enlist `US;
  reverse .thts2u.tags `$"Country/Region";
  reverse .thts2u.tags `$"Country/Region/City");
.thts2u.res_shuf:.hts.reconcile[.thts2u.yhat; .thts2u.S; .thts2u.tags_shuf;
  (.thts2u.td_fp; .thts2u.td_ap; .thts2u.td_pa; .thts2u.mo_fp; .thts2u.mo_ap; .thts2u.mo_pa);
  (enlist `fitted)!enlist .thts2u.Y];
.tst.assert_approx["unordered tags top_down fp matches canonical";
  .thts2u.res_shuf`m1_top_down_forecast_proportions; .thts2u.res_all`m1_top_down_forecast_proportions; 1e-12];
.tst.assert_approx["unordered tags middle_out ap matches canonical";
  .thts2u.res_shuf`m1_middle_out_Country_Region_average_proportions;
  .thts2u.res_all`m1_middle_out_Country_Region_average_proportions; 1e-12];
.tst.assert_approx["unordered tags middle_out pa matches canonical";
  .thts2u.res_shuf`m1_middle_out_Country_Region_proportion_averages;
  .thts2u.res_all`m1_middle_out_Country_Region_proportion_averages; 1e-12];

/ Reject non-finite 0w/-0w in yhat model cols and fitted target col
.tst.assert_throws["reconcile rejects 0w in yhat model col";
  {.hts.reconcile[update m1:0w from .thts2u.yhat where i=0; .thts2u.S; .thts2u.tags; .thts2u.bu; ()!()]}];
.tst.assert_throws["reconcile rejects -0w in fitted target col";
  {.hts.reconcile[.thts2u.yhat; .thts2u.S; .thts2u.tags; .thts2u.td_pa;
    (enlist `fitted)!enlist update y:-0w from .thts2u.Y where i=0]}];

/ Accept enumerated id columns in yhat and fitted
.thts2u._test_enum_reconcile:{[]
  qfc_hts_rsym::(.thts2u.S)`ids;
  yh_e:update id:`qfc_hts_rsym$id from .thts2u.yhat;
  y_e:update id:`qfc_hts_rsym$id from .thts2u.Y;
  r:@[{.hts.reconcile[x; .thts2u.S; .thts2u.tags; .thts2u.td_ap; (enlist `fitted)!enlist y]}[yh_e]; y_e; {(`err; x)}];
  ![`.; (); 0b; enlist `qfc_hts_rsym];
  .tst.assert["reconcile accepts enumerated id cols in yhat and fitted"; 98h=type r];
  if[98h=type r;
    .tst.assert_approx["reconcile enumerated id values match plain";
      r`m1_top_down_average_proportions; .thts2u.res_all`m1_top_down_average_proportions; 1e-12]];
 };
.thts2u._test_enum_reconcile[];

/ Raw reconciler dicts validate opts through constructor validators
.tst.assert_throws["reconcile rejects raw top_down dict with invalid method";
  {.hts.reconcile[.thts2u.yhat; .thts2u.S; .thts2u.tags; `name`method`opts!(`bad_td; `top_down; (enlist `method)!enlist `bogus); ()!()]}];
.tst.assert_throws["reconcile rejects raw middle_out dict missing middle_level";
  {.hts.reconcile[.thts2u.yhat; .thts2u.S; .thts2u.tags; `name`method`opts!(`bad_mo; `middle_out; (enlist `top_down_method)!enlist `forecast_proportions); ()!()]}];
.tst.assert_throws["reconcile rejects raw bottom_up dict with extra opts";
  {.hts.reconcile[.thts2u.yhat; .thts2u.S; .thts2u.tags; `name`method`opts!(`bad_bu; `bottom_up; (enlist `extra)!enlist 1); ()!()]}];

/ Scale-invariant _td_fp_step preserves proportions on tiny positive forecasts (1e-12)
.thts2u.s_tiny:.hts.from_dense[(1 1f; 1 0f; 0 1f); `Tot`a`b];
.thts2u.yh_tiny:([] id:`Tot`a`b; ds:3#2021.05.01; m:4e-12 1e-12 3e-12);
.thts2u.rec_tiny:.hts.reconcile[.thts2u.yh_tiny; .thts2u.s_tiny; `T`B!(enlist `Tot; `a`b); .thts2u.td_fp; ()!()];
.tst.assert_approx["top_down fp preserves proportions at 1e-12 scale";
  .thts2u.rec_tiny`m_top_down_forecast_proportions; 4e-12 1e-12 3e-12; 1e-22];

/ proportion_averages rejects overflow in m_bs % m_top
.thts2u.y_ovf:([] id:`Tot`a`b; ds:3#2021.01.01; y:1e-308 1e300 -1e300);
.tst.assert_throws["top_down proportion_averages rejects infinite m_bs/m_top ratio";
  {.hts.reconcile[.thts2u.yh_tiny; .thts2u.s_tiny; `T`B!(enlist `Tot; `a`b); .thts2u.td_pa; (enlist `fitted)!enlist .thts2u.y_ovf]}];

/ Ragged fitted history uses complete historical periods so top_down preserves root anchor
.thts2u.rag_hist:([] id:`Tot`Tot`a`a`b; ds:1 2 1 2 1; y:10 10 5 10 5f);
.thts2u.rag_yh:([] id:`Tot`a`b; ds:3 3 3; m:100 50 50f);
.thts2u.rag_res:.hts.reconcile[.thts2u.rag_yh; .thts2u.s_tiny; `T`B!(enlist `Tot; `a`b);
  (.thts2u.td_ap; .thts2u.td_pa); (enlist `fitted)!enlist .thts2u.rag_hist];
.tst.assert_approx["ragged fitted average_proportions preserves root anchor";
  .thts2u.rag_res`m_top_down_average_proportions; 100 50 50f; 1e-12];
.tst.assert_approx["ragged fitted proportion_averages preserves root anchor";
  .thts2u.rag_res`m_top_down_proportion_averages; 100 50 50f; 1e-12];
.thts2u.rag_none:([] id:`Tot`Tot`a`b; ds:1 2 1 2; y:10 10 10 10f);
.tst.assert_throws["ragged fitted with no complete periods rejects top_down ap";
  {.hts.reconcile[.thts2u.rag_yh; .thts2u.s_tiny; `T`B!(enlist `Tot; `a`b); .thts2u.td_ap; (enlist `fitted)!enlist .thts2u.rag_none]}];

/ Overflowing forecast_proportions scaling rejects non-finite reconciled output
.thts2u.yh_ovf:([] id:`Tot`a`b; ds:3 3 3; m:1e308 2 -1f);
.tst.assert_throws["reconcile rejects non-finite forecast_proportions overflow";
  {.hts.reconcile[.thts2u.yh_ovf; .thts2u.s_tiny; `T`B!(enlist `Tot; `a`b); .thts2u.td_fp; ()!()]}];
