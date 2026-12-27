/ Tie-out tests for Wave M2 (qforecast.mlf preprocessing table & fixed target transforms)
/ Compares .mlf.forecaster, .mlf.preprocess, .mlf._date_features, and target-transform
/ constructors against mlforecast 1.1.0 fixtures in test/reference/mlf_preprocess.json.

-1 "\ntieout: mlf preprocess table and fixed target transforms";

.tmlf2._parse_ds:{[vals;kind]
  $[kind~"int"; `long$vals;
    kind~"date"; "D"$vals;
    "P"$vals]
 };

.tmlf2._parse_float:{[vals]
  if[9h=type vals; :vals];
  {$[(::)~x; 0n; `float$x]} each vals
 };

.tmlf2._make_tbl:{[obj]
  cs:`$obj`cols;
  tps:obj`types;
  d:obj`data;
  vals:{[d;tps;c]
    tp:tps c;
    v:d c;
    $[tp~"sym"; `$v;
      tp~"int"; `long$v;
      tp~"float"; .tmlf2._parse_float v;
      .tmlf2._parse_ds[v; tp]]
   }[d;tps] each cs;
  nc:{$[x~`unique_id; `id; x]} each cs;
  flip nc!vals
 };

.tmlf2._sample_tbl:{[tbl;edge]
  g:group tbl`id;
  uids:distinct tbl`id;
  keep:(count tbl)#0b;
  i:0;
  while[i<count uids;
    ix:g uids i;
    n:count ix;
    pick:$[n<=2*edge; ix; ix (til edge),(n-edge)+til edge];
    keep[pick]:1b;
    i+:1];
  tbl where keep
 };

.tmlf2._tol_for:{[c;base_tol]
  s:string c;
  $[0<count ss[s;"_std_"]; 1e-9; base_tol]
 };

.tmlf2._check_tbl:{[lbl;got;exp_t;base_tol]
  .tst.assert_equal[lbl," cols"; cols got; cols exp_t];
  .tst.assert_equal[lbl," nrows"; count got; count exp_t];
  if[(not (cols got)~cols exp_t) or (count got)<>count exp_t; :0b];
  {[lbl;got;exp_t;base_tol;c]
    gv:got c; ev:exp_t c;
    te:type ev;
    $[te in 11 12 13 14 16h; .tst.assert_equal[lbl," ",string c; gv; ev];
      te in 6 7h; .tst.assert_equal[lbl," ",string c; gv; ev];
      .tst.assert_approx[lbl," ",string c; `float$gv; `float$ev; .tmlf2._tol_for[c; base_tol]]]
   }[lbl;got;exp_t;base_tol] each cols exp_t;
  1b
 };

.tmlf2._std_global_step:{[cnt_sym]
  .mlf.global_transform[
    {[cnt_sym;y]
      cnt_sym set (value cnt_sym)+1;
      s:dev y;
      `m`s!(avg y; $[s=0f; 1f; s])
     }[cnt_sym];
    {[st;y] (y-st`m)%st`s};
    {[st;y] (st`m)+y*st`s}]
 };

.tmlf2._stub_future:{[t;h;val]
  fut:.fc.future_frame[t; h; (enlist `freq)!enlist 1D00:00:00];
  update stub:(count fut)#`float$val from fut
 };

.tmlf2.ref:.j.k raze read0 `:test/reference/mlf_preprocess.json;
.tmlf2.tbls:.tmlf2.ref`tables;
.tmlf2.tt:.tmlf2.ref`target_transforms;

/ ---------------------------------------------------------------------------
/ 1. Preprocessing tables: daily full (dropna=1b), daily keep_last_n (dropna=0b),
/    hourly timestamps, unsorted monthly, auto-detected static features
/ ---------------------------------------------------------------------------
.tmlf2.daily_in:.tmlf2._make_tbl .tmlf2.tbls`daily_input;

/ 1a. daily_full_dropna_true
.tmlf2.dfull:.tmlf2.tbls`daily_full_dropna_true;
.tmlf2.fc_full:.mlf.forecaster[();
  `freq`lags`lag_transforms`date_features!(
    1D00:00:00;
    `long$.tmlf2.dfull`lags;
    (1 7)!((.mlf.rolling_mean[7; ()!()]; .mlf.expanding_mean[]; .mlf.lookup_lag `p1);
           enlist .mlf.rolling_std[7; ()!()]);
    `$.tmlf2.dfull`date_features)];
.tmlf2.r_full:.mlf.preprocess[.tmlf2.fc_full; .tmlf2.daily_in;
  `static_features`dropna`return_state!(`$.tmlf2.dfull`static_features; 1b; 1b)];
.tmlf2.t_full_def:.mlf.preprocess[.tmlf2.fc_full; .tmlf2.daily_in;
  `static_features`dropna!(`$.tmlf2.dfull`static_features; 1b)];
.tst.assert_equal["tieout mlf daily_full default returns table matching state`data";
  .tmlf2.t_full_def; .tmlf2.r_full`data];
.tst.assert_equal["tieout mlf daily_full features_order";
  .tmlf2.r_full`features; `$.tmlf2.dfull`features_order];
.tst.assert_equal["tieout mlf daily_full dropped_ids";
  .tmlf2.r_full`dropped_ids; `$.tmlf2.dfull`dropped_ids];
.tst.assert_equal["tieout mlf daily_full total_rows";
  count .tmlf2.r_full`data; `long$.tmlf2.dfull`total_rows];
.tmlf2._rc_exp:.tmlf2.dfull`row_counts;
{[u]
  cnt:count where u=(.tmlf2.r_full`data)`id;
  .tst.assert_equal["tieout mlf daily_full row_count[",string[u],"]"; cnt; `long$.tmlf2._rc_exp u];
 } each asc key .tmlf2._rc_exp;
.tmlf2._check_tbl["tieout mlf daily_full sampled";
  .tmlf2._sample_tbl[.tmlf2.r_full`data; 10];
  .tmlf2._make_tbl .tmlf2.dfull`sampled; 1e-10];
.tmlf2._check_tbl["tieout mlf daily_full static_table";
  .tmlf2.r_full`static_features;
  .tmlf2._make_tbl .tmlf2.dfull`static_table; 1e-12];

/ 1b. daily_dropna_false_keep_last_n
.tmlf2.dkln:.tmlf2.tbls`daily_dropna_false_keep_last_n;
.tmlf2.fc_kln:.mlf.forecaster[();
  `freq`lags`lag_transforms`date_features!(
    1D00:00:00;
    `long$.tmlf2.dkln`lags;
    (enlist 1)!enlist enlist .mlf.rolling_mean[3; ()!()];
    `$.tmlf2.dkln`date_features)];
.tmlf2.r_kln:.mlf.preprocess[.tmlf2.fc_kln; .tmlf2.daily_in;
  `static_features`dropna`keep_last_n`return_state!(
    `$.tmlf2.dkln`static_features; 0b; `long$.tmlf2.dkln`keep_last_n; 1b)];
.tst.assert_equal["tieout mlf daily_kln features_order";
  .tmlf2.r_kln`features; `$.tmlf2.dkln`features_order];
.tst.assert_equal["tieout mlf daily_kln total_rows";
  count .tmlf2.r_kln`data; `long$.tmlf2.dkln`total_rows];
.tmlf2._check_tbl["tieout mlf daily_kln sampled";
  .tmlf2._sample_tbl[.tmlf2.r_kln`data; 8];
  .tmlf2._make_tbl .tmlf2.dkln`sampled; 1e-10];
.tmlf2._hist_exp:.tmlf2.dkln`history;
{[u]
  .tst.assert_approx["tieout mlf daily_kln history[",string[u],"]";
    (.tmlf2.r_kln`history) u; .tmlf2._parse_float .tmlf2._hist_exp u; 1e-12];
 } each asc key .tmlf2._hist_exp;

/ 1c. hourly timestamps
.tmlf2.hr:.tmlf2.tbls`hourly;
.tmlf2.hr_in:.tmlf2._make_tbl .tmlf2.hr`input;
.tmlf2.fc_hr:.mlf.forecaster[();
  `freq`lags`date_features!(0D01:00:00; `long$.tmlf2.hr`lags; `$.tmlf2.hr`date_features)];
.tmlf2.r_hr:.mlf.preprocess[.tmlf2.fc_hr; .tmlf2.hr_in;
  `static_features`dropna`return_state!(0#`; 1b; 1b)];
.tst.assert_equal["tieout mlf hourly features_order";
  .tmlf2.r_hr`features; `$.tmlf2.hr`features_order];
.tmlf2._check_tbl["tieout mlf hourly output";
  .tmlf2.r_hr`data; .tmlf2._make_tbl .tmlf2.hr`output; 1e-10];

/ 1d. monthly unsorted row order preservation
.tmlf2.mo:.tmlf2.tbls`monthly_unsorted;
.tmlf2.mo_in:.tmlf2._make_tbl .tmlf2.mo`input;
.tmlf2.fc_mo:.mlf.forecaster[();
  `freq`lags`date_features!(`month; `long$.tmlf2.mo`lags; `$.tmlf2.mo`date_features)];
.tmlf2.r_mo:.mlf.preprocess[.tmlf2.fc_mo; .tmlf2.mo_in;
  `static_features`dropna`return_state!(0#`; 0b; 1b)];
.tst.assert_equal["tieout mlf monthly_unsorted features_order";
  .tmlf2.r_mo`features; `$.tmlf2.mo`features_order];
.tmlf2._check_tbl["tieout mlf monthly_unsorted output";
  .tmlf2.r_mo`data; .tmlf2._make_tbl .tmlf2.mo`output; 1e-10];

/ 1e. static_features auto-detection (static_features omitted)
.tmlf2.sa:.tmlf2.tbls`static_auto_detect;
.tmlf2.sa_in:.tmlf2._make_tbl .tmlf2.sa`input;
.tmlf2.fc_sa:.mlf.forecaster[();
  `freq`lags`date_features!(1D00:00:00; `long$.tmlf2.sa`lags; `$.tmlf2.sa`date_features)];
.tmlf2.r_sa:.mlf.preprocess[.tmlf2.fc_sa; .tmlf2.sa_in; `dropna`return_state!(1b; 1b)];
.tst.assert_equal["tieout mlf static_auto features_order";
  .tmlf2.r_sa`features; `$.tmlf2.sa`features_order];
.tmlf2._check_tbl["tieout mlf static_auto static_table";
  .tmlf2.r_sa`static_features; .tmlf2._make_tbl .tmlf2.sa`static_table; 1e-12];
.tmlf2._check_tbl["tieout mlf static_auto output";
  .tmlf2.r_sa`data; .tmlf2._make_tbl .tmlf2.sa`output; 1e-10];

/ ---------------------------------------------------------------------------
/ 2. Fixed target transforms: scalers, differences + lag transforms, compounds,
/    and GlobalSklearnTransformer (pooled stats, update reuse, round-trips)
/ ---------------------------------------------------------------------------
.tmlf2.tt_full:.tmlf2._make_tbl .tmlf2.tt`input_full;
.tmlf2.tt_base:.tmlf2._make_tbl .tmlf2.tt`input_base;

.tmlf2._scaler_spec:{[nm]
  $[nm~"local_standard"; .mlf.local_standard[];
    nm~"local_minmax"; .mlf.local_minmax[];
    nm~"local_robust_iqr"; .mlf.local_robust[`iqr];
    .mlf.local_robust[`mad]]
 };

/ 2a. Local scalers
{[sc]
  nm:sc`name;
  sp:.tmlf2._scaler_spec nm;
  fc:.mlf.forecaster[(); `freq`lags`target_transforms!(1D00:00:00; 1 2; enlist sp)];
  r:.mlf.preprocess[fc; .tmlf2.tt_base; `static_features`dropna`return_state!(0#`; 0b; 1b)];
  .tmlf2._check_tbl["tieout mlf ",nm," preprocessed";
    r`data; .tmlf2._make_tbl sc`preprocessed; 1e-10];

  / Per-series transform stats
  st0:first (r`target_tf)`state;
  stats_exp:sc`stats;
  {[nm;st0;stats_exp;u]
    gs:st0 u;
    .tst.assert_approx["tieout mlf ",nm," stats[",string[u],"]";
      (gs`offset; gs`scale); .tmlf2._parse_float stats_exp u; 1e-12];
   }[nm;st0;stats_exp] each asc key stats_exp;

  / Round-trip inverse recovers original y to 1e-12
  rt:.fc.tfm_inverse[r`target_tf; (r`target_tf)`data; ()!()];
  .tst.assert_approx["tieout mlf ",nm," round-trip"; rt`y; .tmlf2.tt_base`y; 1e-12];

  / Stub forecast inverse matches MLForecast.predict(h=4)
  pf:.tmlf2._stub_future[.tmlf2.tt_base; `long$sc`h; `float$sc`stub_value];
  pinv:.fc.tfm_inverse[r`target_tf; pf; ()!()];
  .tmlf2._check_tbl["tieout mlf ",nm," pred_inverse";
    pinv; .tmlf2._make_tbl sc`pred_inverse; 1e-12];
 } each .tmlf2.tt`scalers;

/ 2b. Differences([1]) + 5 lag transforms (leading-NaN handling, dropna=0b and 1b)
.tmlf2.d1:.tmlf2.tt`diff_single_lagtfms;
.tmlf2.fc_d1:.mlf.forecaster[();
  `freq`lags`lag_transforms`target_transforms!(
    1D00:00:00;
    `long$.tmlf2.d1`lags;
    (enlist 1)!enlist (
      .mlf.rolling_mean[3; ()!()];
      .mlf.rolling_mean[3; (enlist `min_samples)!enlist 1];
      .mlf.expanding_mean[];
      .mlf.ewm 0.3;
      .mlf.lookup_lag `p1);
    enlist .mlf.differences 1)];
.tmlf2._check_tbl["tieout mlf diff1+lagtfms dropna=0b";
  .mlf.preprocess[.tmlf2.fc_d1; .tmlf2.tt_full; `static_features`dropna!(0#`; 0b)];
  .tmlf2._make_tbl .tmlf2.d1`dropna_false; 1e-10];
.tmlf2._check_tbl["tieout mlf diff1+lagtfms dropna=1b";
  .mlf.preprocess[.tmlf2.fc_d1; .tmlf2.tt_full; `static_features`dropna!(0#`; 1b)];
  .tmlf2._make_tbl .tmlf2.d1`dropna_true; 1e-10];

/ 2c. Differences([1, 4]) + multi-step inverse (h=6 > max lag)
.tmlf2.d14:.tmlf2.tt`diff_seasonal;
.tmlf2.fc_d14:.mlf.forecaster[();
  `freq`lags`target_transforms!(1D00:00:00; enlist 1; enlist .mlf.differences `long$.tmlf2.d14`lags)];
.tmlf2.r_d14:.mlf.preprocess[.tmlf2.fc_d14; .tmlf2.tt_base; `static_features`dropna`return_state!(0#`; 0b; 1b)];
.tmlf2._check_tbl["tieout mlf diff14 preprocessed";
  .tmlf2.r_d14`data; .tmlf2._make_tbl .tmlf2.d14`preprocessed; 1e-10];
.tmlf2.pf_d14:.tmlf2._stub_future[.tmlf2.tt_base; `long$.tmlf2.d14`h; `float$.tmlf2.d14`stub_value];
.tmlf2._check_tbl["tieout mlf diff14 pred_inverse";
  .fc.tfm_inverse[.tmlf2.r_d14`target_tf; .tmlf2.pf_d14; ()!()];
  .tmlf2._make_tbl .tmlf2.d14`pred_inverse; 1e-12];

/ 2d. Compound transform ordering: diff_then_std vs std_then_diff
{[cc]
  nm:cc`name;
  steps:$[nm~"diff_then_std";
    (.mlf.differences 1 4; .mlf.local_standard[]);
    (.mlf.local_standard[]; .mlf.differences 1 4)];
  fc:.mlf.forecaster[(); `freq`lags`target_transforms!(1D00:00:00; 1 2; steps)];
  r:.mlf.preprocess[fc; .tmlf2.tt_base; `static_features`dropna`return_state!(0#`; 0b; 1b)];
  .tmlf2._check_tbl["tieout mlf ",nm," preprocessed";
    r`data; .tmlf2._make_tbl cc`preprocessed; 1e-10];
  pf:.tmlf2._stub_future[.tmlf2.tt_base; `long$cc`h; `float$cc`stub_value];
  .tmlf2._check_tbl["tieout mlf ",nm," pred_inverse";
    .fc.tfm_inverse[r`target_tf; pf; ()!()];
    .tmlf2._make_tbl cc`pred_inverse; 1e-12];
 } each .tmlf2.tt`compounds;

/ 2e. GlobalSklearnTransformer(StandardScaler()) on widely different scales + update reuse
.tmlf2.gs:.tmlf2.tt`global_standard;
.tmlf2.g_tr:.tmlf2._make_tbl .tmlf2.gs`train;
.tmlf2.g_upd:.tmlf2._make_tbl .tmlf2.gs`update;
.tmlf2.g_fit_cnt:0;
.tmlf2.g_step:.tmlf2._std_global_step `.tmlf2.g_fit_cnt;
.tmlf2.fc_g:.mlf.forecaster[(); `freq`lags`target_transforms!(1D00:00:00; enlist 1; enlist .tmlf2.g_step)];
.tmlf2.r_g:.mlf.preprocess[.tmlf2.fc_g; .tmlf2.g_tr; `static_features`dropna`return_state!(0#`; 0b; 1b)];
.tst.assert_equal["tieout mlf global_standard fit called once"; .tmlf2.g_fit_cnt; 1];
.tmlf2.g_st:first (.tmlf2.r_g`target_tf)`state;
.tst.assert_approx["tieout mlf global_standard pooled_mean";
  .tmlf2.g_st`m; `float$.tmlf2.gs`pooled_mean; 1e-12];
.tst.assert_approx["tieout mlf global_standard pooled_scale";
  .tmlf2.g_st`s; `float$.tmlf2.gs`pooled_scale; 1e-12];
.tmlf2._check_tbl["tieout mlf global_standard preprocessed";
  .tmlf2.r_g`data; .tmlf2._make_tbl .tmlf2.gs`preprocessed; 1e-12];

/ Round-trip inverse
.tst.assert_approx["tieout mlf global_standard round-trip";
  (.fc.tfm_inverse[.tmlf2.r_g`target_tf; (.tmlf2.r_g`target_tf)`data; ()!()])`y;
  .tmlf2.g_tr`y; 1e-12];

/ Update reuses pooled mean & scale without refitting
.tmlf2.g_upd_tf:.fc.tfm_update[.tmlf2.r_g`target_tf; .tmlf2.g_upd];
.tst.assert_equal["tieout mlf global_standard update does not refit"; .tmlf2.g_fit_cnt; 1];
.tmlf2._check_tbl["tieout mlf global_standard updated";
  .tmlf2.g_upd_tf`data; .tmlf2._make_tbl .tmlf2.gs`updated; 1e-12];

/ Stub forecast inverse
.tmlf2.pf_g:.tmlf2._stub_future[.tmlf2.g_tr; `long$.tmlf2.gs`h; `float$.tmlf2.gs`stub_value];
.tmlf2._check_tbl["tieout mlf global_standard pred_inverse";
  .fc.tfm_inverse[.tmlf2.r_g`target_tf; .tmlf2.pf_g; ()!()];
  .tmlf2._make_tbl .tmlf2.gs`pred_inverse; 1e-12];

/ 2f. Compound: Differences([1]) then GlobalSklearnTransformer(StandardScaler())
.tmlf2.dg:.tmlf2.tt`compound_diff_global;
.tmlf2.dg_fit_cnt:0;
.tmlf2.dg_step:.tmlf2._std_global_step `.tmlf2.dg_fit_cnt;
.tmlf2.fc_dg:.mlf.forecaster[();
  `freq`lags`target_transforms!(1D00:00:00; enlist 1; (.mlf.differences 1; .tmlf2.dg_step))];
.tmlf2.r_dg:.mlf.preprocess[.tmlf2.fc_dg; .tmlf2.g_tr; `static_features`dropna`return_state!(0#`; 0b; 1b)];
.tst.assert_equal["tieout mlf diff+global fit called once"; .tmlf2.dg_fit_cnt; 1];
.tmlf2.dg_st:(.tmlf2.r_dg`target_tf)[`state] 1;
.tst.assert_approx["tieout mlf diff+global pooled_mean";
  .tmlf2.dg_st`m; `float$.tmlf2.dg`pooled_mean; 1e-12];
.tst.assert_approx["tieout mlf diff+global pooled_scale";
  .tmlf2.dg_st`s; `float$.tmlf2.dg`pooled_scale; 1e-12];
.tmlf2._check_tbl["tieout mlf diff+global preprocessed";
  .tmlf2.r_dg`data; .tmlf2._make_tbl .tmlf2.dg`preprocessed; 1e-12];
.tmlf2.pf_dg:.tmlf2._stub_future[.tmlf2.g_tr; `long$.tmlf2.dg`h; `float$.tmlf2.dg`stub_value];
.tmlf2._check_tbl["tieout mlf diff+global pred_inverse";
  .fc.tfm_inverse[.tmlf2.r_dg`target_tf; .tmlf2.pf_dg; ()!()];
  .tmlf2._make_tbl .tmlf2.dg`pred_inverse; 1e-12];
