/ Tie-out tests for Wave C4 (temporal cross-validation and backtesting)
/ Compares .fc.cv_splits, .fc.cross_validation, and .fc.cv_fitted_values against
/ statsforecast 2.1.1, utilsforecast 0.2.17, pmdarima 2.1.1, and sktime 1.3.0
/ fixtures in test/reference/cv.json.

-1 "\ntieout: cv_splits, cross_validation, cv_fitted_values, start-anchored splitters";

.tc._parse_ds:{[vals;kind]
  $[kind~"int"; `long$vals;
    kind~"date"; "D"$vals;
    "P"$vals]
 };

.tc._parse_float:{[vals]
  {$[(::)~x; 0n; `float$x]} each vals
 };

.tc._make_input:{[obj;kind]
  ([] id:`$obj`id; ds:.tc._parse_ds[obj`ds;kind]; y:.tc._parse_float obj`y)
 };

.tc._make_ref_df:{[obj;kind]
  cs:`$obj`cols;
  dat:obj`data;
  vals:{[dat;kind;c]
    raw:dat c;
    $[c~`unique_id; `$raw;
      c in `ds`cutoff; .tc._parse_ds[raw;kind];
      .tc._parse_float raw]
   }[dat;kind] each cs;
  .fc.from_ref_names flip cs!vals
 };

.tc._make_ref_splits:{[obj;kind]
  ([]
    id:`$obj`id;
    window:`long$obj`window;
    train_start:`long$obj`train_start;
    train_end:`long$obj`train_end;
    test_start:`long$obj`test_start;
    test_end:`long$obj`test_end;
    cutoff_idx:`long$obj`cutoff_idx;
    cutoff:.tc._parse_ds[obj`cutoff;kind])
 };

.tc._is_null:{[v] $[(::)~v; 1b; 0>type v; null v; 0b]};

.tc._strip_panel:{[m] (`panel_fit`panel_predict) _ m};

.tc._check_cv_tbl:{[lbl;got;exp_t;mean_cols;tol_mean;tol_int]
  .tst.assert_equal[lbl," cols"; cols got; cols exp_t];
  .tst.assert_equal[lbl," id"; got`id; exp_t`id];
  .tst.assert_equal[lbl," ds"; got`ds; exp_t`ds];
  .tst.assert_equal[lbl," cutoff"; got`cutoff; exp_t`cutoff];
  val_cols:(cols exp_t) except `id`ds`cutoff;
  {[lbl;got;exp_t;mean_cols;tol_mean;tol_int;c]
    tol:$[c in mean_cols; tol_mean; tol_int];
    .tst.assert_approx[lbl," ",string c; got c; exp_t c; tol];
   }[lbl;got;exp_t;mean_cols;tol_mean;tol_int] each val_cols;
 };

.tc.ref:.j.k raze read0 `:test/reference/cv.json;

/ ---------------------------------------------------------------------------
/ 1. Grid of 12 combinations (StatsForecast.cross_validation & backtest_splits)
/ ---------------------------------------------------------------------------
.tc._run_grid:{[ref]
  pan:ref`panel;
  kind:pan`kind;
  m_len:`long$pan`season_length;
  t:.tc._make_input[pan`input;kind];
  p:.fc.panel[t;()!()];
  m_nv:.fc.naive[(enlist `alias)!enlist `Naive];
  m_sn:.fc.seasonal_naive[`season_length`alias!(m_len;`SeasonalNaive)];
  models:(m_nv; m_sn);
  models_ps:.tc._strip_panel each models;

  cases:ref`grid_cases;
  .tst.assert_equal["cv.json has 12 grid cases"; count cases; 12];

  {[t;p;models;models_ps;kind;c]
    nm:c`name;
    lbl:"tieout cv[",nm,"]";
    h:`long$c`h;
    step_sz:`long$c`step_size;
    so:`h`step_size!(h;step_sz);
    if[not .tc._is_null c`n_windows; so[`n_windows]:`long$c`n_windows];
    if[not .tc._is_null c`test_size; so[`test_size]:`long$c`test_size];
    if[not .tc._is_null c`input_size; so[`input_size]:`long$c`input_size];

    / 1a. .fc.cv_splits matches backtest_splits exactly
    exp_sp:.tc._make_ref_splits[c`splits;kind];
    got_sp:.fc.cv_splits[p;so];
    .tst.assert_equal[lbl," cv_splits"; got_sp; exp_sp];

    / 1b. .fc.cross_validation options
    rf:c`refit;
    rf_val:$[-1h=type rf; rf; `long$rf];
    co:so,(enlist `refit)!enlist rf_val;
    if[not .tc._is_null c`level; co:co,(enlist `level)!enlist `float$c`level];
    want_f:1b~c`fitted;
    if[want_f; co:co,(enlist `fitted)!enlist 1b];

    exp_cv:.tc._make_ref_df[c`cv;kind];
    res:.fc.cross_validation[models;t;co];
    got_cv:$[want_f; res`cv; res];
    .tc._check_cv_tbl[lbl," cv"; got_cv; exp_cv; `y`Naive`SeasonalNaive; 1e-10; 1e-8];

    if[want_f;
      exp_fv:.tc._make_ref_df[c`fitted_values;kind];
      .tst.assert_equal[lbl," cv_fitted_values accessor"; .fc.cv_fitted_values res; res`fitted];
      .tc._check_cv_tbl[lbl," fitted"; res`fitted; exp_fv; `y`Naive`SeasonalNaive; 1e-10; 1e-8];
      cv0:.fc.cross_validation[models;t;(`fitted) _ co];
      .tst.assert_equal[lbl," fitted:0b matches fitted:1b cv"; cv0; res`cv]];

    / 1c. Per-series path equals panel path and threads:1b equals sequential
    res_ps:.fc.cross_validation[models_ps;t;co];
    got_ps:$[want_f; res_ps`cv; res_ps];
    .tc._check_cv_tbl[lbl," per-series equals panel"; got_ps; got_cv; `y`Naive`SeasonalNaive; 1e-15; 1e-15];
    if[want_f;
      .tc._check_cv_tbl[lbl," per-series fitted equals panel"; res_ps`fitted; res`fitted; `y`Naive`SeasonalNaive; 1e-15; 1e-15]];

    res_th:.fc.cross_validation[models_ps;t;co,(enlist `threads)!enlist 1b];
    got_th:$[want_f; res_th`cv; res_th];
    .tc._check_cv_tbl[lbl," threads:1b equals sequential"; got_th; got_ps; `y`Naive`SeasonalNaive; 1e-15; 1e-15];
   }[t;p;models;models_ps;kind] each cases;
 };

.tc._run_grid .tc.ref;

/ ---------------------------------------------------------------------------
/ 2. Start-anchored and sktime splitter fixtures (pmdarima + sktime)
/ ---------------------------------------------------------------------------
.tc._run_start_anchored:{[cases]
  .tst.assert["cv.json has start-anchored cases"; 4<=count cases];
  {[c]
    nm:c`name;
    kind:c`kind;
    lbl:"tieout cv_splits[",nm,"]";
    t:.tc._make_input[c`input;kind];
    p:.fc.panel[t;()!()];
    so:`h`step_size!(`long$c`h; `long$c`step_size);
    if[not .tc._is_null c`initial; so[`initial]:`long$c`initial];
    if[not .tc._is_null c`input_size; so[`input_size]:`long$c`input_size];
    if[not .tc._is_null c`n_windows; so[`n_windows]:`long$c`n_windows];
    exp_sp:.tc._make_ref_splits[c`splits;kind];
    got_sp:.fc.cv_splits[p;so];
    .tst.assert_equal[lbl," exact match"; got_sp; exp_sp];
   } each cases;
 };

.tc._run_start_anchored .tc.ref`start_anchored_cases;
