/ Tie-out tests for Wave C7a (local & global target transforms, exogenous features)
/ Compares .fc.* against mlforecast 1.1.0 / coreforecast 0.0.20 / utilsforecast 0.2.17
/ fixtures in test/reference/transform.json.

-1 "\ntieout: target transforms and exogenous features";

.tt._parse_ds:{[vals;kind]
  $[kind~"int"; `long$vals;
    kind~"date"; "D"$vals;
    "P"$vals]
 };

.tt._parse_freq:{[val;kind]
  if[kind~"int"; :`long$val];
  if[val in ("month";"quarter";"year"); :`$val];
  "N"$val
 };

.tt._parse_float:{[vals]
  {$[(::)~x; 0n; `float$x]} each vals
 };

.tt._make_tbl:{[obj;kind]
  t:([] id:`$obj`id; ds:.tt._parse_ds[obj`ds;kind]; y:.tt._parse_float obj`y);
  if[`x1 in key obj; t:update x1:.tt._parse_float obj`x1 from t];
  if[`x2 in key obj; t:update x2:.tt._parse_float obj`x2 from t];
  t
 };

.tt._make_any_tbl:{[obj;kind]
  cs:`$obj`cols;
  d:obj`data;
  vals:{[d;kind;c]
    v:d c;
    $[c~`unique_id; `$v;
      c~`ds; .tt._parse_ds[v;kind];
      .tt._parse_float v]
   }[d;kind] each cs;
  nc:{$[x~`unique_id; `id; x]} each cs;
  flip nc!vals
 };

.tt._check_tbl:{[lbl;got;exp_t;tol;int_cols]
  .tst.assert_equal[lbl," cols"; cols got; cols exp_t];
  if[not (cols got)~cols exp_t; :0b];
  {[lbl;got;exp_t;tol;int_cols;c]
    gv:got c; ev:exp_t c;
    $[c in `id`ds; .tst.assert_equal[lbl," ",string c; gv; ev];
      c in int_cols; .tst.assert_equal[lbl," ",string c; `long$gv; `long$ev];
      .tst.assert_approx[lbl," ",string c; `float$gv; `float$ev; tol]]
   }[lbl;got;exp_t;tol;int_cols] each cols exp_t;
  1b
 };

.tt._fc_tbl_from_dict:{[d]
  uids:asc key d;
  ids:raze {[u;v] (count v)#u}'[uids; d uids];
  ds:raze {[v] 2020.02.01+til count v} each d uids;
  yv:raze {.tt._parse_float x} each d uids;
  ([] id:ids; ds:ds; y:yv)
 };

/ Load fixture JSON
.tt.fx:.j.k "\n" sv read0 `:test/reference/transform.json;

/ ---------------------------------------------------------------------------
/ 1. Local scalers: standard, minmax, robust (iqr, mad)
/ ---------------------------------------------------------------------------
.tt.lt:.tt.fx`local_transforms;
.tt.tr_tbl:.tt._make_tbl[.tt.lt`train;.tt.lt`kind];
.tt.upd_tbl:.tt._make_tbl[.tt.lt`update;.tt.lt`kind];

.tt._step_for_scaler:{[nm]
  $[nm~"standard"; .fc.standard[()!()];
    nm~"minmax"; .fc.minmax[()!()];
    nm~"robust_iqr"; .fc.robust[(enlist `scale)!enlist `iqr];
    .fc.robust[(enlist `scale)!enlist `mad]]
 };

.tst.assert["tieout transform scalers non-empty"; 0<count .tt.lt`scalers];
{[sc]
  nm:sc`name;
  step:.tt._step_for_scaler nm;
  tf:.fc.tfm_fit_transform[enlist step; .tt.tr_tbl; ()!()];
  .tst.assert_approx["tieout local ",nm," transformed"; (tf`data)`y; .tt._parse_float sc`transformed; 1e-12];

  / Verify stored per-series (offset, scale) statistics
  st0:first tf`state;
  uids:tf`ids;
  {[nm;st0;stats;u]
    es:.tt._parse_float stats u;
    gs:st0[u];
    .tst.assert_approx["tieout local ",nm," stat[",string[u],"]"; (gs`offset; gs`scale); es; 1e-12];
   }[nm;st0;sc`stats] each uids;

  / Round-trip inverse recovers original y
  inv_t:.fc.tfm_inverse[tf; tf`data; ()!()];
  .tst.assert_approx["tieout local ",nm," inverse"; inv_t`y; .tt._parse_float sc`inverse; 1e-12];

  / Update transforms new rows with stored stats
  tf_u:.fc.tfm_update[tf; .tt.upd_tbl];
  .tst.assert_approx["tieout local ",nm," update"; (tf_u`data)`y; .tt._parse_float sc`updated; 1e-12];
 } each .tt.lt`scalers;

/ ---------------------------------------------------------------------------
/ 2. Local Differences: [1] and [1, 4], multi-step inverse (h=6), update
/ ---------------------------------------------------------------------------
.tt.dtr_tbl:.tt._make_tbl[.tt.lt`diff_train;.tt.lt`kind];
.tt.dupd_tbl:.tt._make_tbl[.tt.lt`diff_update;.tt.lt`kind];

.tst.assert["tieout transform diffs non-empty"; 0<count .tt.lt`diffs];
{[dc]
  nm:dc`name;
  lags:`long$dc`lags;
  step:.fc.diff lags;
  tf:.fc.tfm_fit_transform[enlist step; .tt.dtr_tbl; ()!()];
  .tst.assert_approx["tieout ",nm," transformed"; (tf`data)`y; .tt._parse_float dc`transformed; 1e-12];

  / In-sample inverse_fitted
  inv_f:.fc.tfm_inverse[tf; tf`data; (enlist `fitted)!enlist 1b];
  .tst.assert_approx["tieout ",nm," inverse_fitted"; inv_f`y; .tt._parse_float dc`inverse_fitted; 1e-12];

  / Multi-step forecast inverse (h=6 > max lag)
  fc_in:.tt._fc_tbl_from_dict dc`forecast_in;
  fc_inv:.fc.tfm_inverse[tf; fc_in; ()!()];
  .tst.assert_approx["tieout ",nm," forecast_inverse"; fc_inv`y; .tt._parse_float dc`forecast_inverse; 1e-12];

  / Update advances tails and produces differenced new rows
  tf_u:.fc.tfm_update[tf; .tt.dupd_tbl];
  .tst.assert_approx["tieout ",nm," update"; (tf_u`data)`y; .tt._parse_float dc`updated; 1e-12];

  / Forecast inverse after update uses updated tails
  fc_inv2:.fc.tfm_inverse[tf_u; fc_in; ()!()];
  .tst.assert_approx["tieout ",nm," forecast_inverse_after_update";
    fc_inv2`y; .tt._parse_float dc`forecast_inverse_after_update; 1e-12];
 } each .tt.lt`diffs;

/ Compound: diff [1, 4] followed by standard
.tt.cmp:.tt.lt`compound_diff_standard;
.tt.cmp_steps:(.fc.diff `long$.tt.cmp`lags; .fc.standard[()!()]);
.tt.cmp_tf:.fc.tfm_fit_transform[.tt.cmp_steps; .tt.dtr_tbl; ()!()];
.tst.assert_approx["tieout compound diff+standard transformed";
  (.tt.cmp_tf`data)`y; .tt._parse_float .tt.cmp`transformed; 1e-12];
.tt.cmp_fc_in:.tt._fc_tbl_from_dict .tt.cmp`forecast_in;
.tt.cmp_fc_inv:.fc.tfm_inverse[.tt.cmp_tf; .tt.cmp_fc_in; ()!()];
.tst.assert_approx["tieout compound diff+standard forecast_inverse";
  .tt.cmp_fc_inv`y; .tt._parse_float .tt.cmp`forecast_inverse; 1e-12];

/ ---------------------------------------------------------------------------
/ 3. Global transform: pooled StandardScaler across scales 1, 10, 1000
/ ---------------------------------------------------------------------------
.tt.gt:.tt.fx`global_transform;
.tt.g_tr:.tt._make_tbl[.tt.gt`train;.tt.gt`kind];
.tt.g_upd:.tt._make_tbl[.tt.gt`update;.tt.gt`kind];
.tt.g_fc_in:.tt._make_any_tbl[.tt.gt`forecast_in;.tt.gt`kind];
.tt.g_fc_exp:.tt._make_any_tbl[.tt.gt`forecast_inverse;.tt.gt`kind];

.tt.g_fit_calls:0;
.tt.g_step:.fc.global[
  {[y] .tt.g_fit_calls+:1; s:dev y; `m`s!(avg y; $[s=0f; 1f; s])};
  {[st;y] (y-st`m)%st`s};
  {[st;y] (st`m)+y*st`s}];

.tt.g_tf:.fc.tfm_fit_transform[enlist .tt.g_step; .tt.g_tr; ()!()];
.tst.assert_equal["tieout global fit called exactly once"; .tt.g_fit_calls; 1];
.tt.g_st:first .tt.g_tf`state;
.tst.assert_approx["tieout global pooled mean"; .tt.g_st`m; `float$.tt.gt`pooled_mean; 1e-12];
.tst.assert_approx["tieout global pooled scale"; .tt.g_st`s; `float$.tt.gt`pooled_scale; 1e-12];
.tst.assert_approx["tieout global transformed";
  (.tt.g_tf`data)`y; (.tt._make_tbl[.tt.gt`transformed;.tt.gt`kind])`y; 1e-12];

.tt.g_upd_tf:.fc.tfm_update[.tt.g_tf; .tt.g_upd];
.tst.assert_equal["tieout global update does not refit"; .tt.g_fit_calls; 1];
.tst.assert_approx["tieout global updated";
  (.tt.g_upd_tf`data)`y; (.tt._make_tbl[.tt.gt`updated;.tt.gt`kind])`y; 1e-12];

.tt.g_fc_got:.fc.tfm_inverse[.tt.g_tf; .tt.g_fc_in; ()!()];
.tt._check_tbl["tieout global forecast_inverse"; .tt.g_fc_got; .tt.g_fc_exp; 1e-12; 0#`];

/ ---------------------------------------------------------------------------
/ 4. Exogenous features: fourier, trend, time_features, future_exog_to_historic, features
/ ---------------------------------------------------------------------------
.tt.fe:.tt.fx`features;

/ 4a. Ragged daily panel
.tt.rd:.tt.fe`ragged_daily;
.tt.rd_t:.tt._make_tbl[.tt.rd`input; .tt.rd`kind];
.tt.rd_un:.tt._make_tbl[.tt.rd`unsorted_input; .tt.rd`kind];
.tt.rd_f:.tt._parse_freq[.tt.rd`q_freq; .tt.rd`kind];

/ fourier h=2
.tt.f2:.tt.rd`fourier_h2;
.tt.rf2:.fc.fourier[.tt.rd_t; .tt.rd_f; `long$.tt.f2`season_length; `long$.tt.f2`k; `long$.tt.f2`h];
.tt._check_tbl["tieout fourier ragged h=2 df"; .tt.rf2`df; .tt._make_any_tbl[.tt.f2`df;.tt.rd`kind]; 1e-7; 0#`];
.tt._check_tbl["tieout fourier ragged h=2 future"; .tt.rf2`future; .tt._make_any_tbl[.tt.f2`future;.tt.rd`kind]; 1e-7; 0#`];

/ fourier h=0
.tt.f0:.tt.rd`fourier_h0;
.tt.rf0:.fc.fourier[.tt.rd_t; .tt.rd_f; `long$.tt.f0`season_length; `long$.tt.f0`k; 0];
.tt._check_tbl["tieout fourier ragged h=0 df"; .tt.rf0`df; .tt._make_any_tbl[.tt.f0`df;.tt.rd`kind]; 1e-7; 0#`];
.tst.assert_equal["tieout fourier ragged h=0 future empty"; count .tt.rf0`future; 0];

/ fourier unsorted input preserves row order
.tt.fu:.tt.rd`fourier_unsorted_h2;
.tt.rfu:.fc.fourier[.tt.rd_un; .tt.rd_f; `long$.tt.fu`season_length; `long$.tt.fu`k; `long$.tt.fu`h];
.tt._check_tbl["tieout fourier unsorted df"; .tt.rfu`df; .tt._make_any_tbl[.tt.fu`df;.tt.rd`kind]; 1e-7; 0#`];
.tt._check_tbl["tieout fourier unsorted future"; .tt.rfu`future; .tt._make_any_tbl[.tt.fu`future;.tt.rd`kind]; 1e-7; 0#`];

/ fourier 144-row + 50-row float32 precision
.tt.f144:.tt.fe`fourier_144;
.tt.f144_t:.tt._make_tbl[.tt.f144`input; .tt.f144`kind];
.tt.f144_r:.fc.fourier[.tt.f144_t; .tt._parse_freq[.tt.f144`q_freq;.tt.f144`kind];
  `long$.tt.f144`season_length; `long$.tt.f144`k; `long$.tt.f144`h];
.tt._check_tbl["tieout fourier 144 df"; .tt.f144_r`df; .tt._make_any_tbl[.tt.f144`df;.tt.f144`kind]; 1e-7; 0#`];
.tt._check_tbl["tieout fourier 144 future"; .tt.f144_r`future; .tt._make_any_tbl[.tt.f144`future;.tt.f144`kind]; 1e-7; 0#`];

/ trend h=2, h=0, unsorted
.tt.tr2:.fc.trend[.tt.rd_t; .tt.rd_f; 2];
.tt._check_tbl["tieout trend ragged h=2 df"; .tt.tr2`df; .tt._make_any_tbl[(.tt.rd`trend_h2)`df;.tt.rd`kind]; 1e-12; 0#`];
.tt._check_tbl["tieout trend ragged h=2 future"; .tt.tr2`future; .tt._make_any_tbl[(.tt.rd`trend_h2)`future;.tt.rd`kind]; 1e-12; 0#`];
.tt.tr0:.fc.trend[.tt.rd_t; .tt.rd_f; 0];
.tt._check_tbl["tieout trend ragged h=0 df"; .tt.tr0`df; .tt._make_any_tbl[(.tt.rd`trend_h0)`df;.tt.rd`kind]; 1e-12; 0#`];
.tst.assert_equal["tieout trend ragged h=0 future empty"; count .tt.tr0`future; 0];
.tt.tru:.fc.trend[.tt.rd_un; .tt.rd_f; 2];
.tt._check_tbl["tieout trend unsorted df"; .tt.tru`df; .tt._make_any_tbl[(.tt.rd`trend_unsorted_h2)`df;.tt.rd`kind]; 1e-12; 0#`];
.tt._check_tbl["tieout trend unsorted future"; .tt.tru`future; .tt._make_any_tbl[(.tt.rd`trend_unsorted_h2)`future;.tt.rd`kind]; 1e-12; 0#`];

/ time_features date h=2
.tt.tfd:.tt.rd`time_features_date_h2;
.tt.tfd_fs:`$.tt.tfd`features;
.tt.tfd_r:.fc.time_features[.tt.rd_t; .tt.rd_f; .tt.tfd_fs; `long$.tt.tfd`h];
.tt._check_tbl["tieout time_features date df"; .tt.tfd_r`df; .tt._make_any_tbl[.tt.tfd`df;.tt.rd`kind]; 1e-12; .tt.tfd_fs];
.tt._check_tbl["tieout time_features date future"; .tt.tfd_r`future; .tt._make_any_tbl[.tt.tfd`future;.tt.rd`kind]; 1e-12; .tt.tfd_fs];

/ time_features tricky timestamps (leap day, ISO week boundaries, hourly)
.tt.tfts:.tt.fe`time_features_ts;
.tt.tfts_t:.tt._make_tbl[.tt.tfts`input; .tt.tfts`kind];
.tt.tfts_fs:`$.tt.tfts`features;
.tt.tfts_r:.fc.time_features[.tt.tfts_t; .tt._parse_freq[.tt.tfts`q_freq;.tt.tfts`kind];
  .tt.tfts_fs; `long$.tt.tfts`h];
.tt._check_tbl["tieout time_features ts df"; .tt.tfts_r`df; .tt._make_any_tbl[.tt.tfts`df;.tt.tfts`kind]; 1e-12; .tt.tfts_fs];
.tt._check_tbl["tieout time_features ts future"; .tt.tfts_r`future; .tt._make_any_tbl[.tt.tfts`future;.tt.tfts`kind]; 1e-12; .tt.tfts_fs];

/ future_exog_to_historic: daily with gap, month-end, integer
.tt.feg:.tt.fe`future_exog_gap;
.tt.feg_t:.tt._make_tbl[.tt.feg`input; .tt.feg`kind];
.tt.feg_r:.fc.future_exog_to_historic[.tt.feg_t; .tt._parse_freq[.tt.feg`q_freq;.tt.feg`kind];
  `$.tt.feg`features; `long$.tt.feg`h];
.tt._check_tbl["tieout future_exog gap df"; .tt.feg_r`df; .tt._make_any_tbl[.tt.feg`df;.tt.feg`kind]; 1e-12; 0#`];
.tt._check_tbl["tieout future_exog gap future"; .tt.feg_r`future; .tt._make_any_tbl[.tt.feg`future;.tt.feg`kind]; 1e-12; 0#`];

.tt.feme:.tt.fe`future_exog_month_end;
.tt.feme_t:.tt._make_tbl[.tt.feme`input; .tt.feme`kind];
.tt.feme_r:.fc.future_exog_to_historic[.tt.feme_t; .tt._parse_freq[.tt.feme`q_freq;.tt.feme`kind];
  `$.tt.feme`features; `long$.tt.feme`h];
.tt._check_tbl["tieout future_exog month_end df"; .tt.feme_r`df; .tt._make_any_tbl[.tt.feme`df;.tt.feme`kind]; 1e-12; 0#`];
.tt._check_tbl["tieout future_exog month_end future"; .tt.feme_r`future; .tt._make_any_tbl[.tt.feme`future;.tt.feme`kind]; 1e-12; 0#`];

/ integer panel: fourier and future_exog_to_historic
.tt.fi:.tt.fe`integer;
.tt.fi_t:.tt._make_tbl[.tt.fi`input; .tt.fi`kind];
.tt.fi_f:.tt._parse_freq[.tt.fi`q_freq; .tt.fi`kind];
.tt.fi_fc:.tt.fi`fourier_h3;
.tt.fi_fr:.fc.fourier[.tt.fi_t; .tt.fi_f; `long$.tt.fi_fc`season_length; `long$.tt.fi_fc`k; `long$.tt.fi_fc`h];
.tt._check_tbl["tieout fourier int df"; .tt.fi_fr`df; .tt._make_any_tbl[.tt.fi_fc`df;.tt.fi`kind]; 1e-7; 0#`];
.tt._check_tbl["tieout fourier int future"; .tt.fi_fr`future; .tt._make_any_tbl[.tt.fi_fc`future;.tt.fi`kind]; 1e-7; 0#`];
.tt.fi_ec:.tt.fi`future_exog_h2;
.tt.fi_er:.fc.future_exog_to_historic[.tt.fi_t; .tt.fi_f; `$.tt.fi_ec`features; `long$.tt.fi_ec`h];
.tt._check_tbl["tieout future_exog int df"; .tt.fi_er`df; .tt._make_any_tbl[.tt.fi_ec`df;.tt.fi`kind]; 1e-12; 0#`];
.tt._check_tbl["tieout future_exog int future"; .tt.fi_er`future; .tt._make_any_tbl[.tt.fi_ec`future;.tt.fi`kind]; 1e-12; 0#`];

/ features pipeline h=2 and h=0
.tt.p2_steps:(
  .fc.future_exog_to_historic[; .tt.rd_f; enlist `x1;];
  .fc.fourier[; .tt.rd_f; 7; 2;];
  .fc.trend[; .tt.rd_f;];
  .fc.time_features[; .tt.rd_f; `dayofweek`month;]
 );
.tt.p2_r:.fc.features[.tt.rd_t; .tt.p2_steps; 2];
.tt._check_tbl["tieout features pipeline h=2 df";
  .tt.p2_r`df; .tt._make_any_tbl[(.tt.rd`pipeline_h2)`df;.tt.rd`kind]; 1e-7; `dayofweek`month];
.tt._check_tbl["tieout features pipeline h=2 future";
  .tt.p2_r`future; .tt._make_any_tbl[(.tt.rd`pipeline_h2)`future;.tt.rd`kind]; 1e-7; `dayofweek`month];

.tt.p0_steps:(
  .fc.fourier[; .tt.rd_f; 7; 1;];
  .fc.trend[; .tt.rd_f;];
  .fc.time_features[; .tt.rd_f; enlist `dayofweek;]
 );
.tt.p0_r:.fc.features[.tt.rd_t; .tt.p0_steps; 0];
.tt._check_tbl["tieout features pipeline h=0 df";
  .tt.p0_r`df; .tt._make_any_tbl[(.tt.rd`pipeline_h0)`df;.tt.rd`kind]; 1e-7; enlist `dayofweek];
.tst.assert_equal["tieout features pipeline h=0 future empty"; count .tt.p0_r`future; 0];
