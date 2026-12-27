/ Unit tests for Wave S1 (qforecast.sf baselines and analytic intervals)

-1 "\nunit: sf baselines, _sigma, _normal_intervals, edge cases, panel parity";

/ ---------------------------------------------------------------------------
/ 1. Shared helpers: .sf._sigma and .sf._normal_intervals
/ ---------------------------------------------------------------------------
.tst.assert_approx["_sigma basic dof=n-1"; .sf._sigma[0n 1 -1 2 -2f; 1]; sqrt 10f%4f; 1e-14];
.tst.assert_approx["_sigma ignores interior nulls in nansum"; .sf._sigma[1 0n 3 0n 5f; 1]; sqrt 35f%4f; 1e-14];
.tst.assert_approx["_sigma k=0 uses full length"; .sf._sigma[3 4f; 0]; sqrt 12.5; 1e-14];
.tst.assert_approx["_sigma dof<=0 returns 0f"; .sf._sigma[1 2f; 2]; 0f; 1e-14];
.tst.assert_approx["_sigma k>n returns 0f"; .sf._sigma[1 2f; 5]; 0f; 1e-14];
.tst.assert_approx["_sigma all-null returns 0f"; .sf._sigma[0n 0n 0nf; 1]; 0f; 1e-14];
.tst.assert_approx["_sigma empty returns 0f"; .sf._sigma[0#0f; 0]; 0f; 1e-14];
.tst.assert_throws["_sigma rejects negative k"; {.sf._sigma[1 2 3f; -1]}];
.tst.assert_throws["_sigma rejects non-int k"; {.sf._sigma[1 2 3f; 1.5]}];
.tst.assert_throws["_sigma rejects non-numeric resid"; {.sf._sigma["abc"; 1]}];

.tsfu.ni:.sf._normal_intervals[10 20 30f; 1 2 3f; 80 95f];
.tst.assert_equal["_normal_intervals keys"; key .tsfu.ni; `mean`lo`hi];
.tst.assert_approx["_normal_intervals mean"; .tsfu.ni`mean; 10 20 30f; 1e-14];
.tst.assert_equal["_normal_intervals level count"; count .tsfu.ni`lo; 2];
.tsfu.z95:1.959963984540054;
.tst.assert_approx["_normal_intervals hi_95 exact z"; (.tsfu.ni`hi) 1; 10 20 30f+.tsfu.z95*1 2 3f; 1e-12];
.tst.assert_approx["_normal_intervals lo_95 exact z"; (.tsfu.ni`lo) 1; 10 20 30f-.tsfu.z95*1 2 3f; 1e-12];
/ Scalar sigmah broadcasts across mean
.tsfu.ni_sc:.sf._normal_intervals[10 20f; 2f; enlist 95f];
.tst.assert_approx["_normal_intervals scalar sigmah broadcasts";
  (.tsfu.ni_sc`hi) 0; 10 20f+2f*.tsfu.z95; 1e-12];
/ Empty level returns empty lo/hi
.tsfu.ni_empty:.sf._normal_intervals[10 20f; 2f; 0#0f];
.tst.assert_equal["_normal_intervals empty level lo/hi"; (.tsfu.ni_empty`lo; .tsfu.ni_empty`hi); (();())];
/ Null mean propagates null bounds
.tsfu.ni_nan:.sf._normal_intervals[0n 5f; 1 1f; enlist 80f];
.tst.assert["_normal_intervals null mean propagates null"; null first (.tsfu.ni_nan`lo) 0];
.tst.assert_throws["_normal_intervals rejects negative sigmah"; {.sf._normal_intervals[1 2f; -1f; enlist 80f]}];
.tst.assert_throws["_normal_intervals rejects mismatched sigmah length"; {.sf._normal_intervals[1 2 3f; 1 2f; enlist 80f]}];
.tst.assert_throws["_normal_intervals rejects invalid level"; {.sf._normal_intervals[1 2f; 1f; enlist 100f]}];

/ ---------------------------------------------------------------------------
/ 2. Constructor defaults, options, and validation
/ ---------------------------------------------------------------------------
.tst.assert_equal["sf.naive default alias"; (.sf.naive[()!()])`alias; `naive];
.tst.assert_equal["sf.seasonal_naive default alias"; (.sf.seasonal_naive[(enlist `season_length)!enlist 4])`alias; `seasonal_naive];
.tst.assert_equal["sf.rwd default alias"; (.sf.rwd[()!()])`alias; `rwd];
.tst.assert_equal["sf.historic_average default alias"; (.sf.historic_average[()!()])`alias; `historic_average];
.tst.assert_equal["sf.window_average default alias"; (.sf.window_average[(enlist `window_size)!enlist 3])`alias; `window_average];
.tst.assert_equal["sf.seasonal_window_average default alias";
  (.sf.seasonal_window_average[`season_length`window_size!(4;2)])`alias; `seasonal_window_average];
.tst.assert_equal["sf.constant default alias"; (.sf.constant[(enlist `constant)!enlist 5f])`alias; `constant];
.tst.assert_equal["sf.zero default alias"; (.sf.zero[()!()])`alias; `zero];
.tst.assert_equal["sf.nan default alias"; (.sf.nan[()!()])`alias; `nan];

/ Custom aliases
.tst.assert_equal["sf.rwd custom alias"; (.sf.rwd[(enlist `alias)!enlist `my_rwd])`alias; `my_rwd];
.tst.assert_equal["sf.zero custom alias"; (.sf.zero[(enlist `alias)!enlist `z0])`alias; `z0];
.tst.assert_equal["sf.nan custom alias"; (.sf.nan[(enlist `alias)!enlist `n0])`alias; `n0];

/ Validation errors
.tst.assert_throws["sf.rwd rejects unknown opt"; {.sf.rwd[(enlist `bogus)!enlist 1]}];
.tst.assert_throws["sf.historic_average rejects unknown opt"; {.sf.historic_average[(enlist `bogus)!enlist 1]}];
.tst.assert_throws["sf.window_average requires window_size"; {.sf.window_average[()!()]}];
.tst.assert_throws["sf.window_average rejects window_size 0"; {.sf.window_average[(enlist `window_size)!enlist 0]}];
.tst.assert_throws["sf.window_average rejects negative window_size"; {.sf.window_average[(enlist `window_size)!enlist -2]}];
.tst.assert_throws["sf.window_average rejects float window_size"; {.sf.window_average[(enlist `window_size)!enlist 2.5]}];
.tst.assert_throws["sf.seasonal_window_average requires season_length"; {.sf.seasonal_window_average[(enlist `window_size)!enlist 2]}];
.tst.assert_throws["sf.seasonal_window_average requires window_size"; {.sf.seasonal_window_average[(enlist `season_length)!enlist 4]}];
.tst.assert_throws["sf.seasonal_window_average rejects season_length 0"; {.sf.seasonal_window_average[`season_length`window_size!(0;2)]}];
.tst.assert_throws["sf.seasonal_window_average rejects window_size 0"; {.sf.seasonal_window_average[`season_length`window_size!(4;0)]}];
.tst.assert_throws["sf.constant requires constant"; {.sf.constant[()!()]}];
.tst.assert_throws["sf.constant rejects non-numeric constant"; {.sf.constant[(enlist `constant)!enlist "x"]}];
.tst.assert_throws["sf.constant rejects vector constant"; {.sf.constant[(enlist `constant)!enlist 1 2f]}];
.tst.assert_throws["sf.zero rejects unknown opt"; {.sf.zero[(enlist `constant)!enlist 1]}];
.tst.assert_throws["sf.nan rejects unknown opt"; {.sf.nan[(enlist `constant)!enlist 1]}];

/ ---------------------------------------------------------------------------
/ 3. Fitted dictionary contract keys (`model`params` + `fitted`resid`sigma` only when supported)
/ ---------------------------------------------------------------------------
.tsfu.ctx:`y`ds`X`id!(10 12 15 14 18 20f; 2020.01.01+til 6; (0#`)!(); `s0);
{[m;want_fit]
  f:m[`fit][.tsfu.ctx; m`opts];
  lbl:"contract keys ",string m`name;
  .tst.assert[lbl," has model"; `model in key f];
  .tst.assert[lbl," has params"; (`params in key f) and 99h=type f`params];
  $[want_fit;
    [.tst.assert[lbl," has fitted/resid/sigma"; all `fitted`resid`sigma in key f];
     .tst.assert_equal[lbl," fitted length"; count f`fitted; count .tsfu.ctx`y];
     .tst.assert_equal[lbl," resid length"; count f`resid; count .tsfu.ctx`y]];
    .tst.assert[lbl," has no fitted/resid/sigma"; not any `fitted`resid`sigma in key f]];
 }'[
  (.sf.rwd[()!()]; .sf.historic_average[()!()]; .sf.window_average[(enlist `window_size)!enlist 3];
   .sf.seasonal_window_average[`season_length`window_size!(2;2)];
   .sf.constant[(enlist `constant)!enlist 3.5]; .sf.zero[()!()]; .sf.nan[()!()]);
  1100111b];

/ ---------------------------------------------------------------------------
/ 4. Edge cases: window > n, season_length > n, n = 1, all-null series
/ ---------------------------------------------------------------------------
/ Window longer than series -> all 0n forecasts (panel and per-series)
.tsfu.tshort:([] id:4#`s0; ds:2020.01.01+til 4; y:1 2 3 4f);
.tsfu.fc_wlong:.fc.forecast[enlist .sf.window_average[(enlist `window_size)!enlist 10]; .tsfu.tshort; 3; ()!()];
.tst.assert["window_average window_size > n returns all 0n"; all null .tsfu.fc_wlong`window_average];
.tsfu.fc_wlong_ps:.fc.forecast[enlist (`panel_fit`panel_predict) _ .sf.window_average[(enlist `window_size)!enlist 10]; .tsfu.tshort; 3; ()!()];
.tst.assert_equal["window_average window_size > n panel equals per-series"; .tsfu.fc_wlong_ps; .tsfu.fc_wlong];

/ season_length longer than series -> SeasonalWindowAverage returns all 0n; SeasonalNaive returns partial 0n
.tsfu.fc_slong:.fc.forecast[enlist .sf.seasonal_window_average[`season_length`window_size!(12;1)]; .tsfu.tshort; 5; ()!()];
.tst.assert["seasonal_window_average season_length > n returns all 0n"; all null .tsfu.fc_slong`seasonal_window_average];
.tsfu.fc_slong_ps:.fc.forecast[enlist (`panel_fit`panel_predict) _ .sf.seasonal_window_average[`season_length`window_size!(12;1)]; .tsfu.tshort; 5; ()!()];
.tst.assert_equal["seasonal_window_average season_length > n panel equals per-series"; .tsfu.fc_slong_ps; .tsfu.fc_slong];

/ n = 1 series: RWD returns 0n, HistoricAverage returns y[0] with zero-width intervals, Constant/Zero/NaN work
.tsfu.t1:([] id:enlist `s0; ds:enlist 2020.01.01; y:enlist 5f);
.tsfu.fc1_rwd:.fc.forecast[enlist .sf.rwd[()!()]; .tsfu.t1; 3; `freq`level!(1D00:00:00; 80 95f)];
.tst.assert["rwd n=1 mean is all 0n"; all null .tsfu.fc1_rwd`rwd];
.tst.assert["rwd n=1 lo_80 is all 0n"; all null .tsfu.fc1_rwd`rwd_lo_80];
.tsfu.fc1_rwd_ps:.fc.forecast[enlist (`panel_fit`panel_predict) _ .sf.rwd[()!()]; .tsfu.t1; 3; `freq`level!(1D00:00:00; 80 95f)];
.tst.assert_equal["rwd n=1 panel equals per-series"; .tsfu.fc1_rwd_ps; .tsfu.fc1_rwd];

.tsfu.fc1_ha:.fc.forecast[enlist .sf.historic_average[()!()]; .tsfu.t1; 3; `freq`level`fitted!(1D00:00:00; 80 95f; 1b)];
.tst.assert_approx["historic_average n=1 mean is 5"; (.tsfu.fc1_ha`forecast)`historic_average; 5 5 5f; 1e-14];
.tst.assert_approx["historic_average n=1 lo_95 collapses to 5"; (.tsfu.fc1_ha`forecast)`historic_average_lo_95; 5 5 5f; 1e-14];
.tst.assert_approx["historic_average n=1 fitted is 5"; (.tsfu.fc1_ha`fitted)`historic_average; enlist 5f; 1e-14];

/ All-null series across all 7 new models (panel and per-series)
.tsfu.tnull:([] id:6#`s0; ds:2020.01.01+til 6; y:6#0n);
.tsfu.all_a:(.sf.rwd[()!()]; .sf.historic_average[()!()]; .sf.constant[(enlist `constant)!enlist 9f]; .sf.zero[()!()]; .sf.nan[()!()]);
.tsfu.fc_null_a:.fc.forecast[.tsfu.all_a; .tsfu.tnull; 3; `level`fitted!(80 95f; 1b)];
.tsfu.fc_null_a_ps:.fc.forecast[(`panel_fit`panel_predict) _/: .tsfu.all_a; .tsfu.tnull; 3; `level`fitted!(80 95f; 1b)];
.tst.assert["all-null rwd mean is 0n"; all null (.tsfu.fc_null_a`forecast)`rwd];
.tst.assert["all-null rwd lo_80 is 0n"; all null (.tsfu.fc_null_a`forecast)`rwd_lo_80];
.tst.assert["all-null historic_average mean is 0n"; all null (.tsfu.fc_null_a`forecast)`historic_average];
.tst.assert_approx["all-null constant still returns constant"; (.tsfu.fc_null_a`forecast)`constant; 9 9 9f; 1e-14];
.tst.assert_approx["all-null zero still returns 0"; (.tsfu.fc_null_a`forecast)`zero; 0 0 0f; 1e-14];
.tst.assert["all-null nan returns 0n"; all null (.tsfu.fc_null_a`forecast)`nan];
.tst.assert_equal["all-null analytic panel equals per-series forecast"; .tsfu.fc_null_a_ps`forecast; .tsfu.fc_null_a`forecast];
.tst.assert_equal["all-null analytic panel equals per-series fitted"; .tsfu.fc_null_a_ps`fitted; .tsfu.fc_null_a`fitted];

.tsfu.all_w:(.sf.window_average[(enlist `window_size)!enlist 3]; .sf.seasonal_window_average[`season_length`window_size!(2;2)]);
.tsfu.fc_null_w:.fc.forecast[.tsfu.all_w; .tsfu.tnull; 3; ()!()];
.tsfu.fc_null_w_ps:.fc.forecast[(`panel_fit`panel_predict) _/: .tsfu.all_w; .tsfu.tnull; 3; ()!()];
.tst.assert["all-null window_average returns 0n"; all null .tsfu.fc_null_w`window_average];
.tst.assert["all-null seasonal_window_average returns 0n"; all null .tsfu.fc_null_w`seasonal_window_average];
.tst.assert_equal["all-null window panel equals per-series"; .tsfu.fc_null_w_ps; .tsfu.fc_null_w];

/ ---------------------------------------------------------------------------
/ 5. Cross-validation with forward on constant/zero/nan (refit:0b) and all S1 models (refit:1b)
/ ---------------------------------------------------------------------------
.tsfu.tcv:([] id:16#`s0; ds:2020.01.01+til 16; y:10f+til 16);
.tsfu.cv_c:.fc.cross_validation[(.sf.constant[(enlist `constant)!enlist 5f]; .sf.zero[()!()]; .sf.nan[()!()]);
  .tsfu.tcv; `h`n_windows`step_size`refit`fitted!(2; 3; 2; 0b; 1b)];
.tst.assert_approx["constant CV refit:0b"; (.tsfu.cv_c`cv)`constant; 6#5f; 1e-14];
.tst.assert_approx["zero CV refit:0b"; (.tsfu.cv_c`cv)`zero; 6#0f; 1e-14];
.tst.assert["nan CV refit:0b"; all null (.tsfu.cv_c`cv)`nan];
.tst.assert_approx["constant CV refit:0b fitted"; (.tsfu.cv_c`fitted)`constant; (count .tsfu.cv_c`fitted)#5f; 1e-14];

.tsfu.cv_all:.fc.cross_validation[(.sf.rwd[()!()]; .sf.historic_average[()!()]; .sf.window_average[(enlist `window_size)!enlist 3]);
  .tsfu.tcv; `h`n_windows`step_size!(2; 2; 2)];
.tst.assert_equal["CV refit:1b all S1 models row count"; count .tsfu.cv_all; 4];
/ Linear series 10..25 (slope 1): RWD predicts next values exactly (22, 23 for cutoff 21; 24, 25 for cutoff 23)
.tst.assert_approx["CV refit:1b RWD exact on linear series"; .tsfu.cv_all`rwd; 22 23 24 25f; 1e-12];
/ WindowAverage(3) on 10..21 -> avg(19 20 21)=20; on 10..23 -> avg(21 22 23)=22
.tst.assert_approx["CV refit:1b WindowAverage(3) exact"; .tsfu.cv_all`window_average; 20 20 22 22f; 1e-12];

/ Registry entries exist for all 9 constructors
.tst.assert["all 9 sf constructors registered in .fc._registry";
  all `.sf.naive`.sf.seasonal_naive`.sf.rwd`.sf.historic_average`.sf.window_average`.sf.seasonal_window_average`.sf.constant`.sf.zero`.sf.nan in key .fc._registry];

/ ---------------------------------------------------------------------------
/ 6. prediction_intervals constructor option across all .sf baselines
/ ---------------------------------------------------------------------------
.tsfu._test_sf_pi:{[]
  ci2:.fc.conformal[`n_windows`h`method!(2; 2; `conformal_distribution)];
  ctors:(
    ("rwd"; {[ci] .sf.rwd[(enlist `prediction_intervals)!enlist ci]});
    ("historic_average"; {[ci] .sf.historic_average[(enlist `prediction_intervals)!enlist ci]});
    ("window_average"; {[ci] .sf.window_average[`window_size`prediction_intervals!(3; ci)]});
    ("seasonal_window_average"; {[ci] .sf.seasonal_window_average[`season_length`window_size`prediction_intervals!(2; 2; ci)]});
    ("constant"; {[ci] .sf.constant[`constant`prediction_intervals!(5f; ci)]});
    ("zero"; {[ci] .sf.zero[(enlist `prediction_intervals)!enlist ci]});
    ("nan"; {[ci] .sf.nan[(enlist `prediction_intervals)!enlist ci]}));
  {[ci2;item]
    m:@[item 1; ci2; {(`err; x)}];
    .tst.assert_equal["sf ",(item 0)," with prediction_intervals sets intervals:`conformal";
      $[99h=type m; m`intervals; m]; `conformal];
   }[ci2] each ctors;

  m_nil:@[{.sf.window_average[`window_size`prediction_intervals!(3; (::))]}; ::; {(`err; x)}];
  .tst.assert_equal["sf window_average prediction_intervals:: keeps intervals:`none";
    $[99h=type m_nil; m_nil`intervals; m_nil]; `none];
  .tst.assert_throws["sf window_average rejects invalid prediction_intervals";
    {.sf.window_average[`window_size`prediction_intervals!(3; 123)]}];

  wa_pi:.sf.window_average[`window_size`prediction_intervals!(4; ci2)];

  / Mixed analytic (.sf.naive) + conformal (.sf.window_average with prediction_intervals) in one call
  tmix:([] id:20#`s0; ds:2020.01.01+til 20; y:10f+(0.5*til 20)+2f*sin 0.5*til 20);
  if[.fc.has `.dist.qnorm;
    fc_mix:.fc.forecast[(.sf.naive[()!()]; wa_pi); tmix; 2; (enlist `level)!enlist 80 95];
    fc_nv_ref:.fc.forecast[enlist .sf.naive[()!()]; tmix; 2; (enlist `level)!enlist 80 95];
    fc_wa_ref:.fc.forecast[enlist .sf.window_average[(enlist `window_size)!enlist 4]; tmix; 2; `level`intervals!(80 95; ci2)];
    .tst.assert_approx["sf mixed forecast naive analytic lo_80 matches standalone";
      fc_mix`naive_lo_80; fc_nv_ref`naive_lo_80; 1e-12];
    .tst.assert_approx["sf mixed forecast wa conformal lo_80 matches standalone";
      fc_mix`window_average_lo_80; fc_wa_ref`window_average_lo_80; 1e-12];
    fs_mix:.fc.fit[(.sf.naive[()!()]; wa_pi); tmix; ()!()];
    pr_mix:.fc.predict[fs_mix; 2; (enlist `level)!enlist 80 95];
    .tst.assert_equal["sf mixed fit+predict equals forecast"; pr_mix; fc_mix];
    cv_mix:.fc.cross_validation[(.sf.naive[()!()]; wa_pi); tmix; `h`n_windows`level!(2; 2; enlist 80f)];
    cv_wa_ref:.fc.cross_validation[enlist .sf.window_average[(enlist `window_size)!enlist 4]; tmix; `h`n_windows`level`intervals!(2; 2; enlist 80f; ci2)];
    .tst.assert_approx["sf mixed CV wa conformal lo_80 matches standalone";
      cv_mix`window_average_lo_80; cv_wa_ref`window_average_lo_80; 1e-12];

    / Pipeline wrapping .sf.window_average with prediction_intervals across forecast, fit+predict, CV
    pwa:.fc.pipeline[enlist .fc.standard[()!()]; wa_pi];
    pwa_ref:.fc.pipeline[enlist .fc.standard[()!()]; .sf.window_average[(enlist `window_size)!enlist 4]];
    fc_pwa:.[{.fc.forecast[enlist x; y; 2; (enlist `level)!enlist 80 95]}; (pwa; tmix); {(`err; x)}];
    fc_pwa_ref:.fc.forecast[enlist pwa_ref; tmix; 2; `level`intervals!(80 95; ci2)];
    .tst.assert_equal["pipeline wrapping sf window_average prediction_intervals forecast"; fc_pwa; fc_pwa_ref];
    fs_pwa:.[{.fc.fit[enlist x; y; ()!()]}; (pwa; tmix); {(`err; x)}];
    pr_pwa:$[99h=type fs_pwa; @[{.fc.predict[x; 2; (enlist `level)!enlist 80 95]}; fs_pwa; {(`err; x)}]; fs_pwa];
    .tst.assert_equal["pipeline wrapping sf window_average prediction_intervals fit+predict"; pr_pwa; fc_pwa_ref];
    cv_pwa:.[{.fc.cross_validation[enlist x; y; `h`n_windows`level!(2; 2; enlist 80f)]}; (pwa; tmix); {(`err; x)}];
    cv_pwa_ref:.fc.cross_validation[enlist pwa_ref; tmix; `h`n_windows`level`intervals!(2; 2; enlist 80f; ci2)];
    .tst.assert_equal["pipeline wrapping sf window_average prediction_intervals CV"; cv_pwa; cv_pwa_ref];

    / Fallback .sf.window_average carrying prediction_intervals + fitted:1b fallback to analytic naive
    t12:([] id:12#`s0; ds:2020.01.01+til 12; y:1f+til 12);
    m_d12:.fc.pipeline[enlist .fc.diff 12; .fc.naive[()!()]];
    fb_wa:.sf.window_average[`window_size`prediction_intervals!(3; ci2)];
    fc_fbwa:.[{.fc.forecast[enlist x; y; 2; `level`fallback!(80 95; z)]}; (m_d12; t12; fb_wa); {(`err; x)}];
    fc_fbwa_ref:.fc.forecast[enlist .sf.window_average[`window_size`alias!(3; `naive)]; t12; 2; `level`intervals!(80 95; ci2)];
    .tst.assert_equal["fallback sf window_average prediction_intervals forecast"; fc_fbwa; fc_fbwa_ref];
    fc_wa_anfb:.[{.fc.forecast[enlist x; y; 2; `level`fitted`fallback!(80 95; 1b; .fc.naive[()!()])]}; (fb_wa; t12); {(`err; x)}];
    fc_nv_an:.fc.forecast[enlist .fc.naive[(enlist `alias)!enlist `window_average]; t12; 2; `level`fitted!(80 95; 1b)];
    .tst.assert_equal["sf window_average prediction_intervals fitted:1b fallback uses analytic naive";
      $[99h=type fc_wa_anfb; fc_wa_anfb`forecast; fc_wa_anfb]; fc_nv_an`forecast]];
 };
.tsfu._test_sf_pi[];

/ ---------------------------------------------------------------------------
/ 7. Phase 3 edge cases: SWA m*w overflow guard, singleton fitted intervals,
/    .sf.naive/.sf.seasonal_naive contract keys, direct-hook level normalization,
/    boundary lengths n=w, n=m*w, and partial-NaN windows
/ ---------------------------------------------------------------------------
/ SWA with huge m*w does not overflow long or allocate m nulls
.tsfu.m_swa_big:.sf.seasonal_window_average[`season_length`window_size!(1000000000000; 1000000000000)];
.tsfu.fc_swa_big:.fc.forecast[enlist .tsfu.m_swa_big; ([] id:4#`s0; ds:2020.01.01+til 4; y:1 2 3 4f); 2; ()!()];
.tst.assert["SWA huge m*w returns all-null forecast cleanly without overflow";
  (2=count .tsfu.fc_swa_big) and all null .tsfu.fc_swa_big`seasonal_window_average];
.tsfu.fc_swa_big_ps:.fc.forecast[enlist (`panel_fit`panel_predict) _ .tsfu.m_swa_big;
  ([] id:4#`s0; ds:2020.01.01+til 4; y:1 2 3 4f); 2; ()!()];
.tst.assert_equal["SWA huge m*w per-series matches panel"; .tsfu.fc_swa_big_ps; .tsfu.fc_swa_big];

/ Singleton n=1 fitted:1b + level signals nyi on naive and rwd (triggers fallback cleanly)
if[.fc.has `.dist.qnorm;
  .tsfu.sig_nv1:@[{.fc.forecast[enlist .sf.naive[()!()]; .tsfu.t1; 2; `freq`level`fitted!(1D00:00:00; enlist 80f; 1b)]; ""}; ::; {x}];
  .tst.assert["naive n=1 fitted:1b with level signals nyi"; .tsfu.sig_nv1 like "nyi:*"];
  .tsfu.sig_rwd1:@[{.fc.forecast[enlist .sf.rwd[()!()]; .tsfu.t1; 2; `freq`level`fitted!(1D00:00:00; enlist 80f; 1b)]; ""}; ::; {x}];
  .tst.assert["rwd n=1 fitted:1b with level signals nyi"; .tsfu.sig_rwd1 like "nyi:*"];
  .tsfu.fb_rwd1:.fc.forecast[enlist .sf.rwd[()!()]; .tsfu.t1; 2;
    `freq`level`fitted`fallback!(1D00:00:00; enlist 80f; 1b; .sf.historic_average[()!()])];
  .tst.assert_approx["rwd n=1 fitted:1b falls back to historic_average";
    (.tsfu.fb_rwd1`forecast)`rwd; 5 5f; 1e-12];
  / Direct hook calls normalize unsorted/scalar/duplicate levels
  .tsfu.f_rwd:(.sf.rwd[()!()])`fit;
  .tsfu.p_rwd:(.sf.rwd[()!()])`predict;
  .tsfu.st_rwd:.tsfu.f_rwd[`y`ds`X`id!(1 2 4 8f; 1 2 3 4; (0#`)!(); `s0); ()!()];
  .tsfu.pr_rwd_u:.tsfu.p_rwd[.tsfu.st_rwd; 2; ()!(); 95 80 80];
  .tsfu.pr_rwd_s:.tsfu.p_rwd[.tsfu.st_rwd; 2; ()!(); 80 95];
  .tst.assert_equal["direct rwd predict normalizes unsorted/duplicate levels"; .tsfu.pr_rwd_u; .tsfu.pr_rwd_s];
  .tst.assert_throws["direct rwd predict rejects invalid level 100";
    {.tsfu.p_rwd[.tsfu.st_rwd; 2; ()!(); enlist 100f]}]];

/ .sf.naive and .sf.seasonal_naive include model/params keys and accept integer ctx`y
.tsfu.fnv:((.sf.naive[()!()])`fit)[`y`ds`X`id!(1 2 3; 1 2 3; (0#`)!(); `a); ()!()];
.tst.assert["sf.naive fit returns model and params keys"; all `model`params in key .tsfu.fnv];
.tst.assert_equal["sf.naive predict empty level includes empty lo/hi";
  key ((.sf.naive[()!()])`predict)[.tsfu.fnv; 2; ()!(); 0#0f]; `mean`lo`hi];
.tsfu.fsn:((.sf.seasonal_naive[(enlist `season_length)!enlist 2])`fit)[`y`ds`X`id!(1 2 3 4; 1 2 3 4; (0#`)!(); `a); (enlist `season_length)!enlist 2];
.tst.assert["sf.seasonal_naive fit returns model and params keys"; all `model`params in key .tsfu.fsn];

/ Exact boundary n=w, n=m*w, and in-window partial NaN for WindowAverage / SeasonalWindowAverage
.tsfu.t_b4:([] id:4#`s0; ds:2020.01.01+til 4; y:10 20 30 40f);
.tst.assert_approx["window_average exact n=w";
  (.fc.forecast[enlist .sf.window_average[(enlist `window_size)!enlist 4]; .tsfu.t_b4; 2; ()!()])`window_average;
  25 25f; 1e-12];
.tst.assert_approx["seasonal_window_average exact n=m*w";
  (.fc.forecast[enlist .sf.seasonal_window_average[`season_length`window_size!(2;2)]; .tsfu.t_b4; 2; ()!()])`seasonal_window_average;
  20 30f; 1e-12];
.tsfu.t_pnan:([] id:4#`s0; ds:2020.01.01+til 4; y:10 0n 30 40f);
.tst.assert["window_average partial-NaN in window returns 0n";
  all null (.fc.forecast[enlist .sf.window_average[(enlist `window_size)!enlist 3]; .tsfu.t_pnan; 2; ()!()])`window_average];
.tst.assert_approx["seasonal_window_average partial-NaN only nulls affected phase";
  (.fc.forecast[enlist .sf.seasonal_window_average[`season_length`window_size!(2;2)]; .tsfu.t_pnan; 2; ()!()])`seasonal_window_average;
  20 0nf; 1e-12];
