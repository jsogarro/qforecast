-1 "\nunit: temporal hierarchy";
.th6.t:([] id:4#`a;ds:1 2 3 4;y:1 2 4 8f);
.th6.check["local positions restart for each id";{
  t:.th6.t,([] id:2#`b;ds:3 4;y:5 6f);
  r:.hts.aggregate_temporal[t;`pair`step!2 1;()!()];
  (3#(r`Y)`y)~3 12 11f
 }];
.th6.check["local ragged blocks use the published bottom order";{
  t:.th6.t,([] id:2#`b;ds:3 4;y:5 6f);
  r:.hts.aggregate_temporal[t;`pair`step!2 1;()!()];
  (.hts._sum_up[r`S;.th6.t`y])~exec y from r`Y where id=`a
 }];
.th6.check["integer future from per-id maxima";{
  t:([] id:`b`a`b;ds:6 3 2);
  .hts.future_frame[t;2;2]~([] id:`a`a`b`b;ds:5 7 8 10)
 }];
.tst.assert_throws_like["hts6 positive horizon";{.hts.future_frame[.th6.t;1;0]};"*positive*"];
.tst.assert_throws_like["hts6 requires unit level";
  {.hts.aggregate_temporal[.th6.t;`year`quarter!12 3;()!()]};"*1*"];
.tst.assert_throws_like["hts6 duplicate factors";
  {.hts.aggregate_temporal[.th6.t;`a`b`c!2 2 1;()!()]};"*unique*"];
.tst.assert_throws_like["hts6 duplicate level names";
  {.hts.aggregate_temporal[.th6.t;`a`a!2 1;()!()]};"*unique*"];
.tst.assert_throws_like["hts6 nonpositive factor";
  {.hts.aggregate_temporal[.th6.t;`a`b!0 1;()!()]};"*positive*"];
.tst.assert_throws_like["hts6 infinite factor";
  {.hts.aggregate_temporal[.th6.t;`a`b!0W 1;()!()]};"*positive*"];
.tst.assert_throws_like["hts6 unknown aggregation_type";
  {.hts.aggregate_temporal[.th6.t;`a`b!2 1;(enlist `aggregation_type)!enlist `bad]};
  "*aggregation_type*"];
.tst.assert_throws_like["hts6 aggregation_type is scalar";
  {.hts.aggregate_temporal[.th6.t;`a`b!2 1;(enlist `aggregation_type)!enlist `local`global]};
  "*aggregation_type*"];
.tst.assert_throws_like["hts6 empty explicit target_cols";
  {.hts.aggregate_temporal[.th6.t;`a`b!2 1;(enlist `target_cols)!enlist ()]};
  "*target_cols*"];
.tst.assert_throws_like["hts6 temporal column name is scalar";
  {.hts.aggregate_temporal[.th6.t;`a`b!2 1;(enlist `id_time_col)!enlist `a`b]};
  "*id_time_col*"];
.tst.assert_throws_like["hts6 cross tags require temporal_id";
  {.hts.cross_temporal_tags[.th6.t;.th6.cs;.th6.tt]};"*temporal_id*"];

.th6.small:`ids`bottom`idx!(`p`u`v;`u`v;(0 1;enlist 0;enlist 1));
.th6.levels:`pair`step!(enlist `p;`u`v);
.th6.yh:([] temporal_id:`p`u`v`v`p`u;id:`a`a`a`b`b`b;ds:2 1 2 2 2 1;m:90 3 4 6 80 5f);
.th6.run:{[t;r;o] .hts.reconcile[t;.th6.small;.th6.levels;r;.th6.opts,o]};
.th6.check["shuffled temporal keys align each series independently";{
  got:.th6.run[.th6.yh;.hts.bottom_up[];()!()];
  ((got`id)~`a`b`a`b`a`b) and (got`m_bottom_up)~7 11 3 5 4 6f
 }];
.th6.check["custom columns and forecast proportions";{
  t:`period`series`date`m xcol .th6.yh;
  r:.hts.top_down[(enlist `method)!enlist `forecast_proportions];
  got:.th6.run[t;r;`id_time_col`id_col`time_col!`period`series`date];
  .tst._approx_ok[got`m_top_down_forecast_proportions;90 80 270 400 360 480f%1 1 7 11 7 11;1e-9]
 }];
.tst.assert_throws_like["hts6 rejects fitted";
  {.th6.run[.th6.yh;.hts.bottom_up[];(enlist `fitted)!enlist .th6.t]};"*fitted*"];
.tst.assert_throws_like["hts6 rejects historical methods";
  {.th6.run[.th6.yh;.hts.top_down[(enlist `method)!enlist `average_proportions];()!()]};
  "*temporal*"];
{[method]
  .tst.assert_throws_like["hts6 rejects ",string method;
    {[m;unused] .th6.run[.th6.yh;.hts.bottom_up[];(enlist `intervals_method)!enlist m]}[method;];
    "*intervals_method*"]
 } each `bootstrap`permbu`conformal;
.tst.assert_throws_like["hts6 short horizon";
  {.th6.run[update ds:1 from .th6.yh;.hts.bottom_up[];()!()]};"*horizon*"];
.tst.assert_throws_like["hts6 one short series in a complete temporal grid";
  {.th6.run[update ds:1 from .th6.yh where id=`b;.hts.bottom_up[];()!()]};"*horizon*"];
.tst.assert_throws_like["hts6 missing temporal row";
  {.th6.run[1_.th6.yh;.hts.bottom_up[];()!()]};"*temporal*"];
.tst.assert_throws_like["hts6 duplicate temporal key";
  {.th6.run[update id:`a from .th6.yh where i=4;.hts.bottom_up[];()!()]};"*temporal*"];
