/ Unit tests for Wave C2 (25 .fcm.* losses and .fc.evaluate)

-1 "\nunit: .fcm losses and .fc.evaluate";

/ ---------------------------------------------------------------------------
/ 1. Empty input and length/shape mismatch
/ ---------------------------------------------------------------------------
.tst.assert_throws["mae rejects empty vector"; {.fcm.mae[0#0f; 0#0f]}];
.tst.assert_throws["mae rejects length mismatch"; {.fcm.mae[1 2f; 1 2 3f]}];
.tst.assert_throws["mae rejects mismatched panel cols"; {.fcm.mae[(1 2f;3 4f); (1 2 3f;4 5 6f)]}];
.tst.assert_throws["mae rejects mismatched panel rows"; {.fcm.mae[(1 2f;3 4f); enlist 1 2f]}];
.tst.assert_throws["mae rejects non-numeric input"; {.fcm.mae[`a`b; `c`d]}];
.tst.assert_throws["mae rejects scalar input"; {.fcm.mae[1f; 2f]}];
.tst.assert_throws["mse rejects empty"; {.fcm.mse[0#0f; 0#0f]}];
.tst.assert_throws["rmse rejects length mismatch"; {.fcm.rmse[1 2f; enlist 1f]}];
.tst.assert_throws["spis rejects empty ytrain"; {.fcm.spis[1 2f; 1 2f; 0#0f]}];
.tst.assert_throws["mase rejects empty ytrain"; {.fcm.mase[1 2f; 1 2f; 0#0f; 1]}];
.tst.assert_throws["mase rejects non-positive m"; {.fcm.mase[1 2f; 1 2f; 1 2 3f; 0]}];
.tst.assert_throws["mase rejects non-integer m"; {.fcm.mase[1 2f; 1 2f; 1 2 3f; 1.5]}];
.tst.assert_throws["rmae rejects length mismatch on ybase"; {.fcm.rmae[1 2f; 1 2f; enlist 1f]}];
.tst.assert_throws["rmae rejects null in ybase"; {.fcm.rmae[1 2f; 1 2f; 1 0nf]}];
.tst.assert_throws["coverage rejects length mismatch"; {.fcm.coverage[1 2f; 0 1f; enlist 3f]}];
.tst.assert_throws["calibration rejects empty"; {.fcm.calibration[0#0f; 0#0f]}];

/ ---------------------------------------------------------------------------
/ 2. Zero denominators, constant train series, smape 0/0, mape zeros, wape=nd
/ ---------------------------------------------------------------------------
.tst.assert_equal["mase constant train positive error gives 0w";
  .fcm.mase[2 4f; 2.5 3.5; 5 5 5f; 1]; 0w];
.tst.assert_equal["mase constant train zero error gives 0n";
  .fcm.mase[5 5f; 5 5f; 5 5 5f; 1]; 0n];
.tst.assert_equal["mase train length <= m gives 0n";
  .fcm.mase[2 4f; 2.5 3.5; 1 2f; 2]; 0n];
.tst.assert_equal["msse constant train positive error gives 0w";
  .fcm.msse[2 4f; 2.5 3.5; 5 5 5f; 1]; 0w];
.tst.assert_equal["rmsse constant train positive error gives 0w";
  .fcm.rmsse[2 4f; 2.5 3.5; 5 5 5f; 1]; 0w];
.tst.assert_equal["spis zero-mean train positive error gives 0w";
  .fcm.spis[2 4f; 2.5 3.5; 0 0 0f]; 0w];
.tst.assert_equal["spis zero-mean train zero error gives 0n";
  .fcm.spis[2 4f; 2 4f; 0 0 0f]; 0n];
.tst.assert_equal["rmae zero baseline error gives 0n";
  .fcm.rmae[1 2f; 2 3f; 1 2f]; 0n];

/ mape drops zero actuals (utilsforecast convention, plan 00-index section 6)
.tst.assert_approx["mape drops zero actuals";
  .fcm.mape[0 1f; 1 1f]; 0f; 1e-15];
.tst.assert_equal["mape all-zero actuals gives 0n";
  .fcm.mape[0 0f; 1 2f]; 0n];

/ smape returns 0 when both y and yhat are 0, bounded in [0, 1]
.tst.assert_approx["smape both zero returns 0 for that entry";
  .fcm.smape[0 2f; 0 1f]; (1f%3f)%2f; 1e-15];
.tst.assert_approx["smape all zeros returns 0";
  .fcm.smape[0 0f; 0 0f]; 0f; 1e-15];
.tst.assert_approx["smape actual 1 pred 0 returns 1.0 (scaled to [0, 1])";
  .fcm.smape[enlist 1f; enlist 0f]; 1f; 1e-15];

/ nd and wape
.tst.assert_equal["wape equals nd";
  .fcm.wape[1 2 3f; 1.5 1.5 3.5]; .fcm.nd[1 2 3f; 1.5 1.5 3.5]];
.tst.assert_equal["nd all-zero actuals gives 0n";
  .fcm.nd[0 0f; 1 2f]; 0n];
.tst.assert_equal["wape all-zero actuals gives 0n";
  .fcm.wape[0 0f; 1 2f]; 0n];

/ bias and cfe sign convention: prediction - actual
.tst.assert_approx["bias is prediction minus actual";
  .fcm.bias[10 20f; 12 24f]; 3f; 1e-15];
.tst.assert_approx["cfe is sum of prediction minus actual";
  .fcm.cfe[10 20f; 12 24f]; 6f; 1e-15];
.tst.assert_approx["pis is sum of absolute errors";
  .fcm.pis[10 20f; 12 17f]; 5f; 1e-15];

/ ---------------------------------------------------------------------------
/ 3. linex, tweedie_deviance, quantile/interval losses, scaled_crps
/ ---------------------------------------------------------------------------
.tst.assert_throws["linex rejects a=0"; {.fcm.linex[1 2f; 1 2f; 0f]}];
.tst.assert_throws["linex rejects a near 0"; {.fcm.linex[1 2f; 1 2f; 1e-10]}];
.tst.assert["linex a>0 penalizes under-forecast more than over-forecast";
  .fcm.linex[enlist 10f; enlist 8f; 0.5] > .fcm.linex[enlist 10f; enlist 12f; 0.5]];
.tst.assert["linex a<0 penalizes over-forecast more than under-forecast";
  .fcm.linex[enlist 10f; enlist 12f; -0.5] > .fcm.linex[enlist 10f; enlist 8f; -0.5]];

.tst.assert_throws["tweedie rejects negative power"; {.fcm.tweedie_deviance[1 2f; 1 2f; -0.1]}];
.tst.assert_throws["tweedie rejects non-positive yhat"; {.fcm.tweedie_deviance[1 2f; 0 2f; 1.5]}];
.tst.assert_throws["tweedie rejects non-positive y for p>=2"; {.fcm.tweedie_deviance[0 2f; 1 2f; 2f]}];
.tst.assert_approx["tweedie p=0 equals mse";
  .fcm.tweedie_deviance[1 3f; 2 2f; 0f]; .fcm.mse[1 3f; 2 2f]; 1e-15];

.tst.assert_throws["quantile_loss rejects q<0"; {.fcm.quantile_loss[1 2f; 1 2f; -0.1]}];
.tst.assert_throws["quantile_loss rejects q>1"; {.fcm.quantile_loss[1 2f; 1 2f; 1.1]}];
.tst.assert_approx["quantile_loss q=0.5 equals 0.5*mae";
  .fcm.quantile_loss[1 4f; 2 2f; 0.5]; 0.5*.fcm.mae[1 4f; 2 2f]; 1e-15];

.tst.assert_throws["mqloss rejects empty qs"; {.fcm.mqloss[1 2f; (); 0#0f]}];
.tst.assert_throws["mqloss rejects YQ/qs length mismatch"; {.fcm.mqloss[1 2f; enlist 1 2f; 0.1 0.9]}];
.tst.assert_approx["mqloss invariant to quantile ordering";
  .fcm.mqloss[1 4f; (0 2f; 2 6f); 0.1 0.9];
  .fcm.mqloss[1 4f; (2 6f; 0 2f); 0.9 0.1]; 1e-15];

/ scaled_crps all-zero actuals gives 2 * mql * count / eps
.tu.crps_y:0 0f;
.tu.crps_yq:(-1 -2f; 1 2f);
.tu.crps_qs:0.1 0.9;
.tu.crps_exp:(2f*.fcm.mqloss[.tu.crps_y;.tu.crps_yq;.tu.crps_qs]*2f)%2.220446049250313e-16;
.tu.crps_got:.fcm.scaled_crps[.tu.crps_y;.tu.crps_yq;.tu.crps_qs];
.tst.assert["scaled_crps all-zero actuals matches 2*mql*n/eps";
  (not null .tu.crps_got) and 1e-12>=abs (.tu.crps_got-.tu.crps_exp)%.tu.crps_exp];

/ winkler crossing quantiles and invalid level
.tst.assert_approx["winkler crossing quantiles matches utilsforecast";
  .fcm.winkler[5 5f; 8 6f; 2 4f; 80]; 16f; 1e-12];
.tst.assert_throws["winkler rejects level<=0"; {.fcm.winkler[1 2f; 0 1f; 2 3f; 0]}];
.tst.assert_throws["winkler rejects level>=100"; {.fcm.winkler[1 2f; 0 1f; 2 3f; 100]}];
.tst.assert_approx["coverage crossing bounds returns 0";
  .fcm.coverage[5 5f; 8 6f; 2 4f]; 0f; 1e-15];
.tst.assert_approx["coverage inclusive at boundary";
  .fcm.coverage[2 4f; 2 3f; 3 4f]; 1f; 1e-15];

/ ---------------------------------------------------------------------------
/ 4. Ragged 0n-front-padded panel matrices match unpadded per-series vectors
/ ---------------------------------------------------------------------------
.tu.py:(10 0nf; 12 20f; 15 25f; 14 22f);
.tu.pyh:(9 0nf; 13 19f; 14 27f; 15 21f);
.tu.pyb:(11 0nf; 11 21f; 14 24f; 14 23f);
.tu.plo:(8 0nf; 11 17f; 12 24f; 13 19f);
.tu.phi:(11 0nf; 15 22f; 16 29f; 17 24f);
.tu.ptr:(5 0nf; 7 0nf; 9 15f; 10 18f; 11 19f);
.tu.y0:10 12 15 14f; .tu.y1:20 25 22f;
.tu.h0:9 13 14 15f;  .tu.h1:19 27 21f;
.tu.b0:11 11 14 14f; .tu.b1:21 24 23f;
.tu.l0:8 11 12 13f;  .tu.l1:17 24 19f;
.tu.u0:11 15 16 17f; .tu.u1:22 29 24f;
.tu.t0:5 7 9 10 11f; .tu.t1:15 18 19f;

.tst.assert_approx["ragged panel mae matches per-series";
  .fcm.mae[.tu.py;.tu.pyh]; (.fcm.mae[.tu.y0;.tu.h0]; .fcm.mae[.tu.y1;.tu.h1]); 1e-14];
.tst.assert_approx["ragged panel mase matches per-series";
  .fcm.mase[.tu.py;.tu.pyh;.tu.ptr;1]; (.fcm.mase[.tu.y0;.tu.h0;.tu.t0;1]; .fcm.mase[.tu.y1;.tu.h1;.tu.t1;1]); 1e-14];
.tst.assert_approx["ragged panel spis matches per-series";
  .fcm.spis[.tu.py;.tu.pyh;.tu.ptr]; (.fcm.spis[.tu.y0;.tu.h0;.tu.t0]; .fcm.spis[.tu.y1;.tu.h1;.tu.t1]); 1e-14];
.tst.assert_approx["ragged panel rmae matches per-series";
  .fcm.rmae[.tu.py;.tu.pyh;.tu.pyb]; (.fcm.rmae[.tu.y0;.tu.h0;.tu.b0]; .fcm.rmae[.tu.y1;.tu.h1;.tu.b1]); 1e-14];
.tst.assert_approx["ragged panel coverage matches per-series";
  .fcm.coverage[.tu.py;.tu.plo;.tu.phi]; (.fcm.coverage[.tu.y0;.tu.l0;.tu.u0]; .fcm.coverage[.tu.y1;.tu.l1;.tu.u1]); 1e-14];
.tst.assert_approx["ragged panel calibration matches per-series";
  .fcm.calibration[.tu.py;.tu.plo]; (.fcm.calibration[.tu.y0;.tu.l0]; .fcm.calibration[.tu.y1;.tu.l1]); 1e-14];
.tst.assert_approx["ragged panel winkler matches per-series";
  .fcm.winkler[.tu.py;.tu.plo;.tu.phi;80]; (.fcm.winkler[.tu.y0;.tu.l0;.tu.u0;80]; .fcm.winkler[.tu.y1;.tu.l1;.tu.u1;80]); 1e-14];
.tst.assert_approx["ragged panel scaled_crps matches per-series";
  .fcm.scaled_crps[.tu.py;(.tu.plo;.tu.phi);0.1 0.9];
  (.fcm.scaled_crps[.tu.y0;(.tu.l0;.tu.u0);0.1 0.9]; .fcm.scaled_crps[.tu.y1;(.tu.l1;.tu.u1);0.1 0.9]); 1e-14];
.tst.assert_approx["ragged panel tweedie matches per-series";
  .fcm.tweedie_deviance[.tu.py;.tu.pyh;1.5];
  (.fcm.tweedie_deviance[.tu.y0;.tu.h0;1.5]; .fcm.tweedie_deviance[.tu.y1;.tu.h1;1.5]); 1e-14];

/ ---------------------------------------------------------------------------
/ 5. .fc.evaluate unit tests and error validation
/ ---------------------------------------------------------------------------
.tu.et:([]
  id:`a`a`b`b;
  ds:1 2 1 2;
  y:10 12 20 24f;
  m1:9 13 19 25f;
  m2:11 11 21 23f;
  m1_lo_80:7 10 16 21f;
  m1_hi_80:11 16 22 29f;
  m2_lo_80:8 8 18 20f;
  m2_hi_80:14 14 24 26f);
.tu.etr:([] id:`a`a`a`b`b`b; ds:-2 -1 0 -2 -1 0; y:6 8 9 15 18 19f);

/ Single symbol metric
.tu.r1:.fc.evaluate[.tu.et; `mae; ()!()];
.tst.assert_equal["evaluate single symbol metric cols"; cols .tu.r1; `id`metric`m1`m2];
.tst.assert_approx["evaluate single symbol metric m1"; .tu.r1`m1; 1 1f; 1e-15];

/ Single dict metric with alias
.tu.r2:.fc.evaluate[.tu.et; `name`seasonality`alias!(`mase; 1; `mase_s1); (enlist `train)!enlist .tu.etr];
.tst.assert_equal["evaluate dict alias"; .tu.r2`metric; `mase_s1`mase_s1];

/ Custom callable metric via dict fn
.tu.r3:.fc.evaluate[.tu.et; enlist `name`fn!(`max_ae; {[y;yh] max abs y-yh}); ()!()];
.tst.assert_approx["evaluate custom fn metric"; .tu.r3`m1; 1 1f; 1e-15];

/ Custom column names
.tu.ec:(`sid`t`val`m1`m2) xcol select id,ds,y,m1,m2 from .tu.et;
.tu.rc:.fc.evaluate[.tu.ec; `mae; `id_col`time_col`target_col!`sid`t`val];
.tst.assert_equal["evaluate custom column names"; cols .tu.rc; `sid`metric`m1`m2];
.tst.assert_approx["evaluate custom column values"; .tu.rc`m1; 1 1f; 1e-15];

/ Built-in agg modes and custom callable agg
.tu.rs:.fc.evaluate[.tu.et; `mae; (enlist `agg)!enlist `sum];
.tst.assert_approx["evaluate agg sum"; .tu.rs`m1; enlist 2f; 1e-15];
.tu.rf:.fc.evaluate[.tu.et; `mae; (enlist `agg)!enlist {[x] max x}];
.tst.assert_approx["evaluate custom agg callable"; .tu.rf`m1; enlist 1f; 1e-15];

/ opts-level seasonality, baseline, a, p defaults
.tu.ro:.fc.evaluate[.tu.et; `mase`rmae`linex`tweedie_deviance; `train`seasonality`baseline`a`p!(.tu.etr; 1; `m2; 0.5; 1.5)];
.tst.assert_equal["evaluate opts-level defaults metrics"; distinct .tu.ro`metric; `mase`rmae_m2`linex`tweedie_deviance];

/ Error validation
.tst.assert_throws["evaluate rejects unknown opt"; {.fc.evaluate[.tu.et; `mae; (enlist `bogus)!enlist 1]}];
.tst.assert_throws["evaluate rejects empty metrics"; {.fc.evaluate[.tu.et; 0#`; ()!()]}];
.tst.assert_throws["evaluate rejects unknown metric"; {.fc.evaluate[.tu.et; `nope; ()!()]}];
.tst.assert_throws["evaluate rejects scaled metric without train"; {.fc.evaluate[.tu.et; `mase; (enlist `seasonality)!enlist 1]}];
.tst.assert_throws["evaluate rejects mase without seasonality"; {.fc.evaluate[.tu.et; `mase; (enlist `train)!enlist .tu.etr]}];
.tst.assert_throws["evaluate rejects rmae without baseline"; {.fc.evaluate[.tu.et; `rmae; ()!()]}];
.tst.assert_throws["evaluate rejects train missing series";
  {.fc.evaluate[.tu.et; `mase; `train`seasonality!(select from .tu.etr where id=`a; 1)]}];
.tst.assert_throws["evaluate rejects quantile metric without level"; {.fc.evaluate[.tu.et; `quantile_loss; ()!()]}];
.tst.assert_throws["evaluate rejects winkler without level"; {.fc.evaluate[.tu.et; `winkler; ()!()]}];
.tst.assert_throws["evaluate rejects level with missing interval cols";
  {.fc.evaluate[.tu.et; `coverage; (enlist `level)!enlist 95]}];
.tst.assert_throws["evaluate rejects weights without weighted_mean";
  {.fc.evaluate[.tu.et; `mae; (enlist `weights)!enlist `auto]}];
.tst.assert_throws["evaluate rejects weighted_mean without weights";
  {.fc.evaluate[.tu.et; `mae; (enlist `agg)!enlist `weighted_mean]}];
.tst.assert_throws["evaluate rejects weights missing id";
  {.fc.evaluate[.tu.et; `mae; `agg`weights!(`weighted_mean; ([] id:enlist `a; weight:enlist 1f))]}];
.tst.assert_throws["evaluate rejects duplicate weights";
  {.fc.evaluate[.tu.et; `mae; `agg`weights!(`weighted_mean; ([] id:`a`a`b; weight:1 2 3f))]}];
.tst.assert_throws["evaluate rejects zero sum of weights";
  {.fc.evaluate[.tu.et; `mae; `agg`weights!(`weighted_mean; ([] id:`a`b; weight:1 -1f))]}];
.tst.assert_throws["evaluate rejects unknown agg";
  {.fc.evaluate[.tu.et; `mae; (enlist `agg)!enlist `bogus]}];

/ Multi-cutoff unsorted evaluate with train slicing and weighted_mean aggregation
.tu.ecv:([]
  id:`b`a`b`a`b`a`b`a;
  ds:4 4 3 3 2 2 1 1;
  cutoff:2 2 2 2 0 0 0 0;
  y:24 12 22 10 20 8 18 6f;
  m1:23 13 21 9 19 9 19 5f);
.tu.ecv_tr:([]
  id:`b`b`b`b`b`a`a`a`a`a;
  ds:2 1 0 -1 -2 2 1 0 -1 -2;
  y:20 18 16 14 12 8 6 4 2 0f);
.tu.ecv_res:.fc.evaluate[.tu.ecv; (`mae; `name`seasonality!(`mase; 1)); (enlist `train)!enlist .tu.ecv_tr];
.tst.assert_equal["evaluate multi-cutoff unsorted order (cutoff, id)";
  .tu.ecv_res`id; `a`b`a`b`a`b`a`b];
.tst.assert_equal["evaluate multi-cutoff cutoffs sorted";
  .tu.ecv_res`cutoff; 0 0 2 2 0 0 2 2];
.tst.assert_approx["evaluate multi-cutoff mase values";
  (.tu.ecv_res`m1) where (.tu.ecv_res`metric)=`mase; 0.5 0.5 0.5 0.5; 1e-12];
.tu.ecv_w:.fc.evaluate[.tu.ecv; `mae; `agg`weights!(`weighted_mean; `auto)];
.tst.assert_equal["evaluate multi-cutoff weighted_mean cutoffs"; .tu.ecv_w`cutoff; 0 2];
.tst.assert_approx["evaluate multi-cutoff weighted_mean mae"; .tu.ecv_w`m1; 1 1f; 1e-12];

/ tweedie_deviance allows 0n predictions without throwing
.tst.assert_approx["tweedie_deviance allows 0n prediction";
  .fcm.tweedie_deviance[1 2f; 0n 2f; 1.5]; .fcm.tweedie_deviance[enlist 2f; enlist 2f; 1.5]; 1e-12];

/ evaluate validates cutoff_col, promotes compatible int/long & date/timestamp, and guards empty train slice
.tst.assert_throws["evaluate rejects null cutoff_col";
  {.fc.evaluate[([] id:`a`a; ds:1 2; cutoff:0 0N; y:1 2f; m1:1 2f); `mae; ()!()]}];
.tst.assert_throws["evaluate rejects symbol cutoff_col";
  {.fc.evaluate[([] id:`a`a; ds:1 2; cutoff:`c1`c1; y:1 2f; m1:1 2f); `mae; ()!()]}];
.tu.ev_i32:([] id:`a`a; ds:3 4; cutoff:2 2i; y:10 12f; m1:9 13f);
.tu.tr_i64:([] id:`a`a`a; ds:0 1 2; y:4 6 8f);
.tst.assert_approx["evaluate promotes int cutoff vs long train ds";
  (.fc.evaluate[.tu.ev_i32; `name`seasonality!(`mase; 1); (enlist `train)!enlist .tu.tr_i64])`m1; enlist 0.5; 1e-12];
.tu.ev_dt:([] id:`a`a; ds:2020.01.04 2020.01.05; cutoff:2020.01.03 2020.01.03; y:10 12f; m1:9 13f);
.tu.tr_ts:([] id:`a`a`a; ds:`timestamp$2020.01.01 2020.01.02 2020.01.03; y:4 6 8f);
.tst.assert_approx["evaluate promotes date cutoff vs timestamp train ds";
  (.fc.evaluate[.tu.ev_dt; `name`seasonality!(`mase; 1); (enlist `train)!enlist .tu.tr_ts])`m1; enlist 0.5; 1e-12];
.tst.assert_throws["evaluate rejects incompatible cutoff vs train ds types";
  {.fc.evaluate[([] id:`a`a; ds:3 4; cutoff:2020.01.01 2020.01.01; y:10 12f; m1:9 13f);
    `name`seasonality!(`mase; 1); (enlist `train)!enlist .tu.tr_i64]}];
.tu.tr_late:([] id:`a`a; ds:3 4; y:10 12f);
.tst.assert["evaluate returns 0n for scaled metric when cutoff precedes all train rows";
  all null (.fc.evaluate[.tu.ev_i32; `name`seasonality!(`mase; 1); (enlist `train)!enlist .tu.tr_late])`m1];
.tst.assert["evaluate returns 0n for spis when cutoff precedes all train rows";
  all null (.fc.evaluate[.tu.ev_i32; `spis; (enlist `train)!enlist .tu.tr_late])`m1];

/ Phase 3 edge cases: \P-independent quantile label, enumerated id in evaluate, scaled_crps long-table null-y
.tu._test_eval_p3:{[]
  p0:system "P";
  t99:flip (`id`ds`y`m1,(`$"m1_lo_99.5"),`$"m1_hi_99.5")!(`a`a; 1 2; 10 12f; 9 13f; 7 10f; 11 16f);
  system "P 2";
  r:.fc.evaluate[t99; `quantile_loss; (enlist `level)!enlist enlist 99.5];
  system "P ",string p0;
  .tst.assert_equal["evaluate quantile_loss label is \\P-independent";
    distinct r`metric; `quantile_loss_q0.0025`quantile_loss_q0.9975];
  qfc_ev_sym::`a`b;
  t_en:update id:`qfc_ev_sym$id from .tu.et;
  tr_en:update id:`qfc_ev_sym$id from .tu.etr;
  re:@[{.fc.evaluate[x; `mae`mase; `train`seasonality!(y; 1)]}[t_en]; tr_en; {(`err; x)}];
  ![`.; (); 0b; enlist `qfc_ev_sym];
  .tst.assert["evaluate accepts enumerated id in df and train"; 98h=type re];
  / Long-table scaled_crps with a null y row uses total group length (matching utilsforecast 0.2.17)
  t_crps:([] id:3#`a; ds:1 2 3; y:10 0n 20f; m1:10 15 20f; m1_lo_80:9 14 19f; m1_hi_80:11 16 21f);
  r_crps:.fc.evaluate[t_crps; `scaled_crps; (enlist `level)!enlist enlist 80f];
  exp_crps:(2f*(.fcm.mqloss[10 0n 20f; (9 14 19f; 11 16 21f); 0.1 0.9])*3f)%(30f+.fcm._EPS);
  .tst.assert_approx["evaluate scaled_crps long-table uses count y matching utilsforecast";
    first r_crps`m1; exp_crps; 1e-12];
 };
.tu._test_eval_p3[];
