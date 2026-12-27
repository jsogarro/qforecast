/ Tie-out tests for Wave C3 (model contract, registry, and many-series driver)
/ Compares .fc.fit, .fc.predict, .fc.forecast, .fc.fitted_values, .fc.naive,
/ and .fc.seasonal_naive against statsforecast 2.1.1 fixtures in
/ test/reference/driver.json.

-1 "\ntieout: driver, naive, seasonal_naive, partial-season modes";

.td._parse_ds:{[vals;kind]
  $[kind~"int"; `long$vals;
    kind~"date"; "D"$vals;
    "P"$vals]
 };

.td._parse_float:{[vals]
  {$[(::)~x; 0n; `float$x]} each vals
 };

.td._make_input:{[obj;kind]
  ([] id:`$obj`id; ds:.td._parse_ds[obj`ds;kind]; y:.td._parse_float obj`y)
 };

.td._make_ref_df:{[obj;kind]
  cs:`$obj`cols;
  dat:obj`data;
  vals:{[dat;kind;c]
    raw:dat c;
    $[c~`unique_id; `$raw;
      c~`ds; .td._parse_ds[raw;kind];
      .td._parse_float raw]
   }[dat;kind] each cs;
  .fc.from_ref_names flip cs!vals
 };

.td._strip_panel:{[m] (`panel_fit`panel_predict) _ m};

.td._check_tbl:{[lbl;got;exp_t;mean_cols;tol_mean;tol_int]
  .tst.assert_equal[lbl," cols"; cols got; cols exp_t];
  .tst.assert_equal[lbl," id"; got`id; exp_t`id];
  .tst.assert_equal[lbl," ds"; got`ds; exp_t`ds];
  val_cols:(cols exp_t) except `id`ds;
  {[lbl;got;exp_t;mean_cols;tol_mean;tol_int;c]
    tol:$[c in mean_cols; tol_mean; tol_int];
    .tst.assert_approx[lbl," ",string c; got c; exp_t c; tol];
   }[lbl;got;exp_t;mean_cols;tol_mean;tol_int] each val_cols;
 };

.td.ref:.j.k raze read0 `:test/reference/driver.json;

/ ---------------------------------------------------------------------------
/ 1. Full panel: 8 ragged series (including n = m + 1 = 13), h = 1, 6, 24
/ ---------------------------------------------------------------------------
.td._run_full:{[fp]
  kind:fp`kind;
  m_len:`long$fp`season_length;
  lvls:`float$fp`levels;
  t:.td._make_input[fp`input;kind];
  m_nv:.fc.naive[(enlist `alias)!enlist `Naive];
  m_sn:.fc.seasonal_naive[`season_length`alias!(m_len;`SeasonalNaive)];
  models:(m_nv; m_sn);
  models_ps:.td._strip_panel each models;

  / Confirm boundary series s7 has length exactly m + 1 = 13
  .tst.assert_equal["full_panel boundary series s7 has n = m + 1 = 13";
    count where t[`id]=`s7; m_len+1];

  hz:fp`horizons;
  .tst.assert["tieout driver full_panel horizons non-empty"; 0<count key hz];
  {[t;models;models_ps;lvls;kind;hz;hk]
    spec:hz hk;
    h:`long$spec`h;
    exp_fc:.td._make_ref_df[spec`forecast;kind];
    exp_fv:.td._make_ref_df[spec`fitted_values;kind];
    lbl:"tieout full_panel h=",string h;

    / forecast with fitted:1b and level:80 95
    res:.fc.forecast[models;t;h;`level`fitted!(lvls;1b)];
    .td._check_tbl[lbl," forecast"; res`forecast; exp_fc; `Naive`SeasonalNaive; 1e-10; 1e-8];
    .td._check_tbl[lbl," fitted"; res`fitted; exp_fv; `y`Naive`SeasonalNaive; 1e-10; 1e-8];
    .tst.assert_equal[lbl," fitted_values accessor on forecast result";
      .fc.fitted_values res; res`fitted];

    / forecast with fitted:0b returns table directly and equals res`forecast
    fc0:.fc.forecast[models;t;h;(enlist `level)!enlist lvls];
    .tst.assert_equal[lbl," forecast fitted:0b matches fitted:1b forecast";
      fc0; res`forecast];

    / fit then predict equals forecast (asserted for n > season_length)
    fs:.fc.fit[models;t;()!()];
    pr:.fc.predict[fs;h;(enlist `level)!enlist lvls];
    .td._check_tbl[lbl," fit+predict equals forecast"; pr; res`forecast; `Naive`SeasonalNaive; 1e-15; 1e-15];

    / fitted_values on fitted set matches fitted point columns
    fv_fs:.fc.fitted_values fs;
    .tst.assert_equal[lbl," fitted_values[fs] id"; fv_fs`id; exp_fv`id];
    .tst.assert_equal[lbl," fitted_values[fs] ds"; fv_fs`ds; exp_fv`ds];
    .tst.assert_approx[lbl," fitted_values[fs] y"; fv_fs`y; exp_fv`y; 1e-15];
    .tst.assert_approx[lbl," fitted_values[fs] Naive"; fv_fs`Naive; exp_fv`Naive; 1e-10];
    .tst.assert_approx[lbl," fitted_values[fs] SeasonalNaive"; fv_fs`SeasonalNaive; exp_fv`SeasonalNaive; 1e-10];

    / panel path equals per-series path on every fixture
    res_ps:.fc.forecast[models_ps;t;h;`level`fitted!(lvls;1b)];
    .td._check_tbl[lbl," per-series forecast equals panel"; res_ps`forecast; res`forecast; `Naive`SeasonalNaive; 1e-15; 1e-15];
    .td._check_tbl[lbl," per-series fitted equals panel"; res_ps`fitted; res`fitted; `y`Naive`SeasonalNaive; 1e-15; 1e-15];

    fs_ps:.fc.fit[models_ps;t;()!()];
    pr_ps:.fc.predict[fs_ps;h;(enlist `level)!enlist lvls];
    .td._check_tbl[lbl," per-series fit+predict equals panel"; pr_ps; pr; `Naive`SeasonalNaive; 1e-15; 1e-15];

    / threads:1b produces identical output
    res_th:.fc.forecast[models_ps;t;h;`level`fitted`threads!(lvls;1b;1b)];
    .td._check_tbl[lbl," threads:1b equals sequential"; res_th`forecast; res_ps`forecast; `Naive`SeasonalNaive; 1e-15; 1e-15];
   }[t;models;models_ps;lvls;kind;hz] each key hz;
 };

.td._run_full .td.ref`full_panel;

/ ---------------------------------------------------------------------------
/ 2. Blocker guard: test_driver_partial_season_modes
/    Verifies both n=5 (< m) and n=12 (= m) across modes (a), (b), (c).
/ ---------------------------------------------------------------------------
.td._test_driver_partial_season_modes:{[cases]
  .tst.assert["tieout driver partial_season_cases non-empty"; 0<count cases];
  nms:`${x`name} each cases;
  .tst.assert["test_driver_partial_season_modes: partial_5 fixture present"; `partial_5 in nms];
  .tst.assert["test_driver_partial_season_modes: exact_12 fixture present"; `exact_12 in nms];

  {[c]
    nm:c`name;
    kind:c`kind;
    n_obs:`long$c`n;
    m_len:`long$c`season_length;
    h:`long$c`h;
    lvls:`float$c`levels;
    t:.td._make_input[c`input;kind];
    m_sn:.fc.seasonal_naive[`season_length`alias!(m_len;`SeasonalNaive)];
    m_sn_ps:.td._strip_panel m_sn;
    m_fb:.fc.naive[(enlist `alias)!enlist `Naive];
    lbl:"test_driver_partial_season_modes[",nm,"]";

    .tst.assert[lbl," n <= season_length"; n_obs<=m_len];

    / Structural fixture guards
    ma:c`mode_a; mb:c`mode_b; mc:c`mode_c;
    .tst.assert_equal[lbl," mode_a generated with fitted=false"; ma`fitted; 0b];
    .tst.assert_equal[lbl," mode_a fit_predict_equal recorded"; ma`fit_predict_equal; 1b];
    .tst.assert_equal[lbl," mode_b generated with fitted=true"; mb`fitted; 1b];
    .tst.assert[lbl," mode_b stored as exception not values";
      (`expected_error in key mb) and not `forecast in key mb];
    .tst.assert_equal[lbl," mode_b reference error is AttributeError";
      mb[`expected_error;`type]; "AttributeError"];
    .tst.assert_equal[lbl," mode_c generated with fitted=true"; mc`fitted; 1b];
    .tst.assert_equal[lbl," mode_c fallback is Naive"; mc`fallback; "Naive"];

    / Mode (a): fitted=0b, no fallback -> sigma=0, bounds equal mean; fit+predict == forecast
    exp_a:.td._make_ref_df[ma`forecast;kind];
    fc_a:.fc.forecast[enlist m_sn;t;h;(enlist `level)!enlist lvls];
    .td._check_tbl[lbl," mode_a forecast"; fc_a; exp_a; enlist `SeasonalNaive; 1e-10; 1e-8];
    .tst.assert_approx[lbl," mode_a lo_80 equals mean"; fc_a`SeasonalNaive_lo_80; fc_a`SeasonalNaive; 1e-15];
    .tst.assert_approx[lbl," mode_a hi_95 equals mean"; fc_a`SeasonalNaive_hi_95; fc_a`SeasonalNaive; 1e-15];

    fs_a:.fc.fit[enlist m_sn;t;()!()];
    pr_a:.fc.predict[fs_a;h;(enlist `level)!enlist lvls];
    .td._check_tbl[lbl," mode_a fit+predict equals forecast"; pr_a; fc_a; enlist `SeasonalNaive; 1e-15; 1e-15];

    fc_a_ps:.fc.forecast[enlist m_sn_ps;t;h;(enlist `level)!enlist lvls];
    .td._check_tbl[lbl," mode_a per-series equals panel"; fc_a_ps; fc_a; enlist `SeasonalNaive; 1e-15; 1e-15];

    / Mode (b): fitted=1b with levels, no fallback -> signals nyi (panel and per-series)
    want_sig:mb`q_signal;
    sig_b:.[{[m;t;h;l] .fc.forecast[enlist m;t;h;`level`fitted!(l;1b)];""};(m_sn;t;h;lvls);{x}];
    .tst.assert_equal[lbl," mode_b signals exact nyi (panel)"; sig_b; want_sig];
    sig_b_ps:.[{[m;t;h;l] .fc.forecast[enlist m;t;h;`level`fitted!(l;1b)];""};(m_sn_ps;t;h;lvls);{x}];
    .tst.assert_equal[lbl," mode_b signals exact nyi (per-series)"; sig_b_ps; want_sig];

    / Mode (c): fitted=1b with levels and fallback=Naive -> fallback replaces model
    exp_c_fc:.td._make_ref_df[mc`forecast;kind];
    exp_c_fv:.td._make_ref_df[mc`fitted_values;kind];
    res_c:.fc.forecast[enlist m_sn;t;h;`level`fitted`fallback!(lvls;1b;m_fb)];
    .td._check_tbl[lbl," mode_c forecast"; res_c`forecast; exp_c_fc; enlist `SeasonalNaive; 1e-10; 1e-8];
    .td._check_tbl[lbl," mode_c fitted"; res_c`fitted; exp_c_fv; `y`SeasonalNaive; 1e-10; 1e-8];

    res_c_ps:.fc.forecast[enlist m_sn_ps;t;h;`level`fitted`fallback!(lvls;1b;m_fb)];
    .td._check_tbl[lbl," mode_c per-series equals panel forecast"; res_c_ps`forecast; res_c`forecast; enlist `SeasonalNaive; 1e-15; 1e-15];
    .td._check_tbl[lbl," mode_c per-series equals panel fitted"; res_c_ps`fitted; res_c`fitted; `y`SeasonalNaive; 1e-15; 1e-15];
   } each cases;
 };

.td._test_driver_partial_season_modes .td.ref`partial_season_cases;
