/ Tie-out tests for Wave C2 (25 .fcm.* losses and .fc.evaluate)
/ Compares .fcm.* and .fc.evaluate against utilsforecast 0.2.17 in test/reference/metrics.json.

-1 "\ntieout: metrics (.fcm.*) and .fc.evaluate";

.tm._parse_float:{[vals]
  {$[(::)~x; 0n; 10h=type x; $[x~"inf"; 0w; x~"-inf"; -0w; `float$x]; `float$x]} each vals
 };

.tm._make_tbl:{[obj]
  ks:key obj;
  cs:{[obj;k]
    v:obj k;
    $[k~`id; `$v;
      k in `ds`cutoff; `long$v;
      .tm._parse_float v]
   }[obj] each ks;
  flip ks!cs
 };

.tm._norm_ref_metric:{[s]
  if[s like "winkler_score_*"; :`$"winkler_",14_s];
  `$s
 };

.tm._mat:{[t;uids;col]
  flip {[t;col;u] (t col) where (t`id)=u}[t;col] each uids
 };

.tm._check_loss_tbl:{[nm;got_by_m;exp_obj;models;tol]
  {[nm;got_by_m;exp_obj;tol;m]
    ev:.tm._parse_float exp_obj m;
    gv:got_by_m m;
    .tst.assert_approx["tieout ",nm," [",string[m],"]"; gv; ev; tol];
   }[nm;got_by_m;exp_obj;tol] each models;
 };

.tm._check_eval_tbl:{[nm;got;exp_obj;models;tol]
  has_id:`id in key exp_obj;
  has_co:`cutoff in key exp_obj;
  exp_cols:($[has_id; enlist `id; 0#`]),($[has_co; enlist `cutoff; 0#`]),(enlist `metric),models;
  .tst.assert_equal["tieout evaluate ",nm," cols"; cols got; exp_cols];
  if[has_id; .tst.assert_equal["tieout evaluate ",nm," id"; got`id; `$exp_obj`id]];
  if[has_co; .tst.assert_equal["tieout evaluate ",nm," cutoff"; got`cutoff; `long$exp_obj`cutoff]];
  .tst.assert_equal["tieout evaluate ",nm," metric"; got`metric; .tm._norm_ref_metric each exp_obj`metric];
  {[nm;got;exp_obj;tol;m]
    .tst.assert_approx["tieout evaluate ",nm," [",string[m],"]"; got m; .tm._parse_float exp_obj m; tol];
   }[nm;got;exp_obj;tol] each models;
 };

.tm._chk_pair:{[ctx;nm;fn]
  ev:ctx`ev; uids:ctx`uids; ys:ctx`ys; Y:ctx`Y; models:ctx`models;
  ps:models!{[fn;ev;uids;ys;m]
    {[fn;ev;m;u;y] fn[y; (ev m) where (ev`id)=u]}[fn;ev;m]'[uids;ys]
   }[fn;ev;uids;ys] each models;
  pn:models!{[fn;ev;uids;Y;m] fn[Y; .tm._mat[ev;uids;m]]}[fn;ev;uids;Y] each models;
  .tm._check_loss_tbl[nm," vec"; ps; (ctx`L) `$nm; models; ctx`tol];
  .tm._check_loss_tbl[nm," panel"; pn; (ctx`L) `$nm; models; ctx`tol];
 };

.tm._chk_scaled:{[ctx;nm;fn;seas]
  ev:ctx`ev; uids:ctx`uids; ys:ctx`ys; ytrs:ctx`ytrs; models:ctx`models;
  ps:models!{[fn;seas;ev;uids;ys;ytrs;m]
    {[fn;seas;ev;m;u;y;yt] fn[y; (ev m) where (ev`id)=u; yt; seas]}[fn;seas;ev;m]'[uids;ys;ytrs]
   }[fn;seas;ev;uids;ys;ytrs] each models;
  pn:models!{[fn;seas;ev;uids;Y;Ytr;m]
    fn[Y; .tm._mat[ev;uids;m]; Ytr; seas]
   }[fn;seas;ev;uids;ctx`Y;ctx`Ytr] each models;
  .tm._check_loss_tbl[nm," vec"; ps; (ctx`L) `$nm; models; ctx`tol];
  .tm._check_loss_tbl[nm," panel"; pn; (ctx`L) `$nm; models; ctx`tol];
 };

.tm._chk_q:{[ctx;nm;sfx;qv]
  ev:ctx`ev; uids:ctx`uids; ys:ctx`ys; Y:ctx`Y; models:ctx`models;
  ps:models!{[sfx;qv;ev;uids;ys;m]
    qc:`$(string m),sfx;
    {[qv;ev;qc;u;y] .fcm.quantile_loss[y; (ev qc) where (ev`id)=u; qv]}[qv;ev;qc]'[uids;ys]
   }[sfx;qv;ev;uids;ys] each models;
  pn:models!{[sfx;qv;ev;uids;Y;m]
    .fcm.quantile_loss[Y; .tm._mat[ev;uids;`$(string m),sfx]; qv]
   }[sfx;qv;ev;uids;Y] each models;
  .tm._check_loss_tbl[nm," vec"; ps; (ctx`L) `$nm; models; ctx`tol];
  .tm._check_loss_tbl[nm," panel"; pn; (ctx`L) `$nm; models; ctx`tol];
 };

.tm._chk_sq:{[ctx;nm;sfx;qv;seas]
  ev:ctx`ev; uids:ctx`uids; ys:ctx`ys; ytrs:ctx`ytrs; models:ctx`models;
  ps:models!{[sfx;qv;seas;ev;uids;ys;ytrs;m]
    qc:`$(string m),sfx;
    {[qv;seas;ev;qc;u;y;yt] .fcm.scaled_quantile_loss[y; (ev qc) where (ev`id)=u; qv; yt; seas]}[qv;seas;ev;qc]'[uids;ys;ytrs]
   }[sfx;qv;seas;ev;uids;ys;ytrs] each models;
  pn:models!{[sfx;qv;seas;ev;uids;Y;Ytr;m]
    .fcm.scaled_quantile_loss[Y; .tm._mat[ev;uids;`$(string m),sfx]; qv; Ytr; seas]
   }[sfx;qv;seas;ev;uids;ctx`Y;ctx`Ytr] each models;
  .tm._check_loss_tbl[nm," vec"; ps; (ctx`L) `$nm; models; ctx`tol];
  .tm._check_loss_tbl[nm," panel"; pn; (ctx`L) `$nm; models; ctx`tol];
 };

.tm._chk_smql:{[ctx;nm;seas;qsfxs]
  ev:ctx`ev; uids:ctx`uids; ys:ctx`ys; ytrs:ctx`ytrs; qs:ctx`qs; models:ctx`models;
  ps:models!{[seas;qsfxs;qs;ev;uids;ys;ytrs;m]
    qcs:{[m;s] `$(string m),s}[m] each qsfxs;
    {[seas;qs;ev;qcs;u;y;yt] .fcm.scaled_mqloss[y; {[ev;u;c] (ev c) where (ev`id)=u}[ev;u] each qcs; qs; yt; seas]}[seas;qs;ev;qcs]'[uids;ys;ytrs]
   }[seas;qsfxs;qs;ev;uids;ys;ytrs] each models;
  pn:models!{[seas;qsfxs;qs;ev;uids;Y;Ytr;m]
    .fcm.scaled_mqloss[Y; {[ev;uids;m;s] .tm._mat[ev;uids;`$(string m),s]}[ev;uids;m] each qsfxs; qs; Ytr; seas]
   }[seas;qsfxs;qs;ev;uids;ctx`Y;ctx`Ytr] each models;
  .tm._check_loss_tbl[nm," vec"; ps; (ctx`L) `$nm; models; ctx`tol];
  .tm._check_loss_tbl[nm," panel"; pn; (ctx`L) `$nm; models; ctx`tol];
 };

.tm._chk_int:{[ctx;nm;fn;lvl]
  ev:ctx`ev; uids:ctx`uids; ys:ctx`ys; Y:ctx`Y; models:ctx`models;
  ls:"_lo_",string lvl; hs:"_hi_",string lvl;
  ps:models!{[fn;ls;hs;ev;uids;ys;m]
    lc:`$(string m),ls; hc:`$(string m),hs;
    {[fn;ev;lc;hc;u;y] fn[y; (ev lc) where (ev`id)=u; (ev hc) where (ev`id)=u]}[fn;ev;lc;hc]'[uids;ys]
   }[fn;ls;hs;ev;uids;ys] each models;
  pn:models!{[fn;ls;hs;ev;uids;Y;m]
    fn[Y; .tm._mat[ev;uids;`$(string m),ls]; .tm._mat[ev;uids;`$(string m),hs]]
   }[fn;ls;hs;ev;uids;Y] each models;
  .tm._check_loss_tbl[nm," vec"; ps; (ctx`L) `$nm; models; ctx`tol];
  .tm._check_loss_tbl[nm," panel"; pn; (ctx`L) `$nm; models; ctx`tol];
 };

.tm._chk_cal:{[ctx;nm;sfx]
  ev:ctx`ev; uids:ctx`uids; ys:ctx`ys; Y:ctx`Y; models:ctx`models;
  ps:models!{[sfx;ev;uids;ys;m]
    qc:`$(string m),sfx;
    {[ev;qc;u;y] .fcm.calibration[y; (ev qc) where (ev`id)=u]}[ev;qc]'[uids;ys]
   }[sfx;ev;uids;ys] each models;
  pn:models!{[sfx;ev;uids;Y;m]
    .fcm.calibration[Y; .tm._mat[ev;uids;`$(string m),sfx]]
   }[sfx;ev;uids;Y] each models;
  .tm._check_loss_tbl[nm," vec"; ps; (ctx`L) `$nm; models; ctx`tol];
  .tm._check_loss_tbl[nm," panel"; pn; (ctx`L) `$nm; models; ctx`tol];
 };

.tm._run_point_losses:{[ctx]
  .tm._chk_pair[ctx;"mae";.fcm.mae];
  .tm._chk_pair[ctx;"mse";.fcm.mse];
  .tm._chk_pair[ctx;"rmse";.fcm.rmse];
  .tm._chk_pair[ctx;"bias";.fcm.bias];
  .tm._chk_pair[ctx;"cfe";.fcm.cfe];
  .tm._chk_pair[ctx;"pis";.fcm.pis];
  .tm._chk_pair[ctx;"mape";.fcm.mape];
  .tm._chk_pair[ctx;"smape";.fcm.smape];
  .tm._chk_pair[ctx;"nd";.fcm.nd];
  .tm._chk_pair[ctx;"wape";.fcm.wape];
  .tm._chk_pair[ctx;"linex_pos";{[y;yh] .fcm.linex[y;yh;0.5]}];
  .tm._chk_pair[ctx;"linex_neg";{[y;yh] .fcm.linex[y;yh;-0.3]}];

  ev:ctx`ev; uids:ctx`uids; ys:ctx`ys; ytrs:ctx`ytrs; models:ctx`models; L:ctx`L; tol:ctx`tol;
  ps_spis:models!{[ev;uids;ys;ytrs;m]
    {[ev;m;u;y;yt] .fcm.spis[y; (ev m) where (ev`id)=u; yt]}[ev;m]'[uids;ys;ytrs]
   }[ev;uids;ys;ytrs] each models;
  pn_spis:models!{[ev;uids;Y;Ytr;m] .fcm.spis[Y; .tm._mat[ev;uids;m]; Ytr]}[ev;uids;ctx`Y;ctx`Ytr] each models;
  .tm._check_loss_tbl["spis vec"; ps_spis; L`spis; models; tol];
  .tm._check_loss_tbl["spis panel"; pn_spis; L`spis; models; tol];

  ybs:{[ev;u] (ev`m0) where (ev`id)=u}[ev] each uids;
  ps_rmae:models!{[ev;uids;ys;ybs;m]
    {[ev;m;u;y;yb] .fcm.rmae[y; (ev m) where (ev`id)=u; yb]}[ev;m]'[uids;ys;ybs]
   }[ev;uids;ys;ybs] each models;
  pn_rmae:models!{[ev;uids;Y;Yb;m] .fcm.rmae[Y; .tm._mat[ev;uids;m]; Yb]}[ev;uids;ctx`Y;.tm._mat[ev;uids;`m0]] each models;
  .tm._check_loss_tbl["rmae_m0 vec"; ps_rmae; L`rmae_m0; models; tol];
  .tm._check_loss_tbl["rmae_m0 panel"; pn_rmae; L`rmae_m0; models; tol];

  .tm._chk_scaled[ctx;"mase_1";.fcm.mase;1];
  .tm._chk_scaled[ctx;"mase_12";.fcm.mase;12];
  .tm._chk_scaled[ctx;"msse_1";.fcm.msse;1];
  .tm._chk_scaled[ctx;"msse_12";.fcm.msse;12];
  .tm._chk_scaled[ctx;"rmsse_1";.fcm.rmsse;1];
  .tm._chk_scaled[ctx;"rmsse_12";.fcm.rmsse;12];
 };

.tm._run_prob_losses:{[ctx;raw]
  .tm._chk_q[ctx;"quantile_loss_01";"_q10";0.1];
  .tm._chk_q[ctx;"quantile_loss_05";"_q50";0.5];
  .tm._chk_q[ctx;"quantile_loss_09";"_q90";0.9];
  .tm._chk_sq[ctx;"scaled_quantile_loss_01_m1";"_q10";0.1;1];
  .tm._chk_sq[ctx;"scaled_quantile_loss_09_m12";"_q90";0.9;12];

  ev:ctx`ev; uids:ctx`uids; ys:ctx`ys; Y:ctx`Y; qs:ctx`qs; models:ctx`models; L:ctx`L; tol:ctx`tol;
  qsfxs:("_q10";"_q50";"_q90");
  ps_mql:models!{[qsfxs;qs;ev;uids;ys;m]
    qcs:{[m;s] `$(string m),s}[m] each qsfxs;
    {[qs;ev;qcs;u;y] .fcm.mqloss[y; {[ev;u;c] (ev c) where (ev`id)=u}[ev;u] each qcs; qs]}[qs;ev;qcs]'[uids;ys]
   }[qsfxs;qs;ev;uids;ys] each models;
  pn_mql:models!{[qsfxs;qs;ev;uids;Y;m]
    .fcm.mqloss[Y; {[ev;uids;m;s] .tm._mat[ev;uids;`$(string m),s]}[ev;uids;m] each qsfxs; qs]
   }[qsfxs;qs;ev;uids;Y] each models;
  .tm._check_loss_tbl["mqloss vec"; ps_mql; L`mqloss; models; tol];
  .tm._check_loss_tbl["mqloss panel"; pn_mql; L`mqloss; models; tol];

  .tm._chk_smql[ctx;"scaled_mqloss_1";1;qsfxs];
  .tm._chk_smql[ctx;"scaled_mqloss_12";12;qsfxs];

  ps_crps:models!{[qsfxs;qs;ev;uids;ys;m]
    qcs:{[m;s] `$(string m),s}[m] each qsfxs;
    {[qs;ev;qcs;u;y] .fcm.scaled_crps[y; {[ev;u;c] (ev c) where (ev`id)=u}[ev;u] each qcs; qs]}[qs;ev;qcs]'[uids;ys]
   }[qsfxs;qs;ev;uids;ys] each models;
  pn_crps:models!{[qsfxs;qs;ev;uids;Y;m]
    .fcm.scaled_crps[Y; {[ev;uids;m;s] .tm._mat[ev;uids;`$(string m),s]}[ev;uids;m] each qsfxs; qs]
   }[qsfxs;qs;ev;uids;Y] each models;
  .tm._check_loss_tbl["scaled_crps vec"; ps_crps; L`scaled_crps; models; tol];
  .tm._check_loss_tbl["scaled_crps panel"; pn_crps; L`scaled_crps; models; tol];

  .tm._chk_int[ctx;"coverage_80";.fcm.coverage;80];
  .tm._chk_int[ctx;"coverage_95";.fcm.coverage;95];
  .tm._chk_int[ctx;"winkler_80";{[y;lo;hi] .fcm.winkler[y;lo;hi;80]};80];
  .tm._chk_int[ctx;"winkler_95";{[y;lo;hi] .fcm.winkler[y;lo;hi;95]};95];
  .tm._chk_cal[ctx;"calibration_01";"_q10"];
  .tm._chk_cal[ctx;"calibration_09";"_q90"];

  cv:.fc.from_ref_names .tm._make_tbl raw`cv;
  ce:raw`cv_scaled_crps;
  ps_cv:models!{[cv;ce;m]
    qcs:`$((string m),/:("_lo_95";"_lo_80";"_hi_80";"_hi_95"));
    {[cv;qcs;u;co]
      ix:where ((cv`id)=u) and (cv`cutoff)=co;
      .fcm.scaled_crps[(cv`y) ix; {[cv;ix;c] (cv c) ix}[cv;ix] each qcs; 0.025 0.1 0.9 0.975]
     }[cv;qcs]'[`$ce`id; `long$ce`cutoff]
   }[cv;ce] each models;
  .tm._check_loss_tbl["scaled_crps with cutoff"; ps_cv; ce; models; tol];
 };

.tm._run_tweedie_and_edges:{[ctx;raw]
  uids:ctx`uids; tol:ctx`tol;
  tw:.tm._make_tbl raw`tweedie;
  twp:.tm._make_tbl raw`tweedie_pos;
  ctx_tw:ctx,`ev`ys`Y!(tw; {[tw;u] (tw`y) where (tw`id)=u}[tw] each uids; .tm._mat[tw;uids;`y]);
  ctx_twp:ctx,`ev`ys`Y!(twp; {[twp;u] (twp`y) where (twp`id)=u}[twp] each uids; .tm._mat[twp;uids;`y]);
  .tm._chk_pair[ctx_tw;"tweedie_0";{[y;yh] .fcm.tweedie_deviance[y;yh;0f]}];
  .tm._chk_pair[ctx_tw;"tweedie_05";{[y;yh] .fcm.tweedie_deviance[y;yh;0.5]}];
  .tm._chk_pair[ctx_tw;"tweedie_1";{[y;yh] .fcm.tweedie_deviance[y;yh;1f]}];
  .tm._chk_pair[ctx_tw;"tweedie_15";{[y;yh] .fcm.tweedie_deviance[y;yh;1.5]}];
  .tm._chk_pair[ctx_twp;"tweedie_2";{[y;yh] .fcm.tweedie_deviance[y;yh;2f]}];
  .tm._chk_pair[ctx_twp;"tweedie_25";{[y;yh] .fcm.tweedie_deviance[y;yh;2.5]}];

  wc:(raw`edges)`winkler_crossing;
  .tst.assert_approx["tieout edge winkler crossing";
    .fcm.winkler[`float$wc`y; `float$wc`lo; `float$wc`hi; `long$wc`level];
    `float$wc`expected; tol];

  cz:(raw`edges)`scaled_crps_all_zero;
  got_cz:.fcm.scaled_crps[`float$cz`y; `float$cz`YQ; `float$cz`quantiles];
  exp_cz:`float$cz`expected;
  .tst.assert["tieout edge scaled_crps all-zero actuals";
    (not null got_cz) and tol>=abs (got_cz-exp_cz)%exp_cz];
 };

.tm._run_eval:{[ctx;raw;tr]
  ev:ctx`ev; models:ctx`models; tol:ctx`tol; lvls:`long$raw`levels; E:raw`evaluate;
  ev_cols:`id`ds`y,models,raze {[m;lvls] raze {[m;l] (`$(string m),"_lo_",string l;`$(string m),"_hi_",string l)}[m] each lvls}[;lvls] each models;
  ev_drv:flip ev_cols!ev each ev_cols;
  drv_ms:(
    `mae; `rmse; `smape; `spis;
    `name`seasonality!(`mase; 12);
    `name`baseline!(`rmae; `m0);
    `quantile_loss;
    `name`seasonality!(`scaled_quantile_loss; 12);
    `mqloss;
    `name`seasonality!(`scaled_mqloss; 12);
    `scaled_crps; `coverage; `calibration; `winkler);

  got_pid:.fc.evaluate[ev_drv; drv_ms; `models`train`level!(models; tr; lvls)];
  .tm._check_eval_tbl["per_id"; got_pid; E`per_id; models; tol];

  got_def:.fc.evaluate[ev_drv; drv_ms; `train`level!(tr; lvls)];
  .tst.assert_equal["tieout evaluate inferred models matches explicit"; got_def; got_pid];

  .tm._check_eval_tbl["agg_mean";
    .fc.evaluate[ev_drv; drv_ms; `models`train`level`agg!(models; tr; lvls; `mean)]; E`agg_mean; models; tol];
  .tm._check_eval_tbl["agg_median";
    .fc.evaluate[ev_drv; drv_ms; `models`train`level`agg!(models; tr; lvls; `median)]; E`agg_median; models; tol];
  .tm._check_eval_tbl["agg_weighted_auto";
    .fc.evaluate[ev_drv; `mae`smape`scaled_crps; `models`level`agg`weights!(models; lvls; `weighted_mean; `auto)];
    E`agg_weighted_auto; models; tol];

  cw:([] id:`$(raw`custom_weights)`id; weight:`float$(raw`custom_weights)`weight);
  .tm._check_eval_tbl["agg_weighted_custom";
    .fc.evaluate[ev_drv; `mae`smape`scaled_crps; `models`level`agg`weights!(models; lvls; `weighted_mean; cw)];
    E`agg_weighted_custom; models; tol];

  cv:.fc.from_ref_names .tm._make_tbl raw`cv;
  cv_tr:.tm._make_tbl raw`cv_train;
  cv_ms:(`mae; `spis; `name`seasonality!(`mase; 12); `scaled_crps; `winkler);
  .tm._check_eval_tbl["cv_per_id";
    .fc.evaluate[cv; cv_ms; `models`train`level!(models; cv_tr; lvls)]; E`cv_per_id; models; tol];
  .tm._check_eval_tbl["cv_agg_mean";
    .fc.evaluate[cv; cv_ms; `models`train`level`agg!(models; cv_tr; lvls; `mean)]; E`cv_agg_mean; models; tol];
 };

.tm._run:{[]
  raw:.j.k "\n" sv read0 hsym `$"test/reference/metrics.json";
  models:`$raw`models;
  .tst.assert["tieout metrics models non-empty"; 0<count models];
  tr:.tm._make_tbl raw`train;
  ev:.fc.from_ref_names .tm._make_tbl raw`eval;
  uids:asc distinct ev`id;
  ys:{[ev;u] (ev`y) where (ev`id)=u}[ev] each uids;
  ytrs:{[tr;u] (tr`y) where (tr`id)=u}[tr] each uids;
  ctx:`ev`uids`ys`ytrs`Y`Ytr`qs`models`L`tol!(
    ev; uids; ys; ytrs; .tm._mat[ev;uids;`y]; .tm._mat[tr;uids;`y];
    `float$raw`quantiles; models; raw`losses; 1e-12);
  .tm._run_point_losses ctx;
  .tm._run_prob_losses[ctx;raw];
  .tm._run_tweedie_and_edges[ctx;raw];
  .tm._run_eval[ctx;raw;tr];
 };

.tm._run[];
