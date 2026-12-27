/ Tie-out tests for Wave H1 (qforecast.hts aggregation and summing structure)
/ Compares .hts.aggregate, .hts.smatrix, .hts.from_dense, .hts.is_strictly_hierarchical,
/ .hts._sum_up, and .hts._sum_down_t against hierarchicalforecast 1.5.3 fixtures in
/ test/reference/hts_aggregate.json.

-1 "\ntieout: hts aggregate, S structure, smatrix/from_dense, strict hierarchy, linear ops";

.thts._parse_float:{[vals]
  if[9h=type vals; :vals];
  {$[(::)~x; 0n; `float$x]} each vals
 };

.thts._make_input:{[obj;kcols]
  cs:`$obj`cols;
  dat:obj`data;
  vals:{[dat;kcols;c]
    raw:dat c;
    $[c in kcols; `$raw;
      c~`ds; "D"$raw;
      .thts._parse_float raw]
   }[dat;kcols] each cs;
  flip cs!vals
 };

.thts._make_ref_y:{[obj]
  cs:`$obj`cols;
  dat:obj`data;
  vals:{[dat;c]
    raw:dat c;
    $[c~`unique_id; `$raw;
      c~`ds; "D"$raw;
      (string c) like "*_count"; `long$raw;
      .thts._parse_float raw]
   }[dat] each cs;
  .fc.from_ref_names flip cs!vals
 };

.thts._parse_exog_opts:{[raw_ex]
  if[not 99h=type raw_ex; :()!()];
  ks:key raw_ex;
  vals:{[v] `$v} each value raw_ex;
  (enlist `exog_vars)!enlist ks!vals
 };

.thts._check_mat_approx:{[lbl;got;want;tol]
  .tst.assert_equal[lbl," nrows"; count got; count want];
  if[(count got)=count want;
    ok:all {[g;w;tol]
      ((count g)=count w) and all tol>=abs (`float$g)-`float$w
     }[;;tol]'[got;want];
    .tst.assert[lbl," entries"; ok]];
 };

.thts.ref:.j.k raze read0 `:test/reference/hts_aggregate.json;

.thts._run_case:{[c]
  nm:c`name;
  lbl:"tieout hts[",nm,"]";
  kcols:`$c`key_cols;
  spec:{`$x} each c`spec;
  t:.thts._make_input[c`input; kcols];
  opts:.thts._parse_exog_opts c`exog_vars;

  res:.hts.aggregate[t; spec; opts];
  .tst.assert_equal[lbl," result keys"; key res; `Y`S`tags];

  / 1. Y table: exact columns, id order, ds order, and numeric values within 1e-12
  got_y:res`Y;
  exp_y:.thts._make_ref_y c`Y;
  .tst.assert_equal[lbl," Y cols"; cols got_y; cols exp_y];
  .tst.assert_equal[lbl," Y id order"; got_y`id; exp_y`id];
  .tst.assert_equal[lbl," Y ds order"; got_y`ds; exp_y`ds];
  vcols:(cols exp_y) except `id`ds;
  {[lbl;got_y;exp_y;col]
    $[(string col) like "*_count";
      .tst.assert_equal[lbl," Y ",string col; got_y col; exp_y col];
      .tst.assert_approx[lbl," Y ",string col; got_y col; exp_y col; 1e-12]];
   }[lbl;got_y;exp_y] each vcols;

  / 2. S structure: exact keys, ids, bottom, idx
  got_s:res`S;
  exp_s:c`S;
  exp_ids:`$exp_s`ids;
  exp_bot:`$exp_s`bottom;
  exp_idx:{`long$x} each exp_s`idx;
  .tst.assert_equal[lbl," S keys"; key got_s; `ids`bottom`idx];
  .tst.assert_equal[lbl," S ids"; got_s`ids; exp_ids];
  .tst.assert_equal[lbl," S bottom"; got_s`bottom; exp_bot];
  .tst.assert_equal[lbl," S idx"; got_s`idx; exp_idx];

  / 3. tags: exact level order and series id arrays
  got_tags:res`tags;
  exp_lvls:`$c`tag_levels;
  .tst.assert_equal[lbl," tags levels order"; key got_tags; exp_lvls];
  {[lbl;got_tags;raw_tags;lv]
    .tst.assert_equal[lbl," tags[",string[lv],"]"; got_tags lv; `$raw_tags lv];
   }[lbl;got_tags;c`tags] each exp_lvls;

  / 4. smatrix and from_dense round-trip
  ns:count exp_ids;
  nb:count exp_bot;
  m:.hts.smatrix got_s;
  .tst.assert_equal[lbl," smatrix nrows"; count m; ns];
  .tst.assert[lbl," smatrix row lengths"; all (count each m)=nb];
  .tst.assert[lbl," smatrix row types float"; all 9h=type each m];
  exp_m:{[nb;ix] @[nb#0f; ix; :; 1f]}[nb] each exp_idx;
  .tst.assert_equal[lbl," smatrix values"; m; exp_m];
  .tst.assert_equal[lbl," from_dense round-trip"; .hts.from_dense[m; got_s`ids]; got_s];

  / 5. is_strictly_hierarchical
  .tst.assert_equal[lbl," is_strictly_hierarchical";
    .hts.is_strictly_hierarchical[got_s; got_tags];
    `boolean$c`is_strictly_hierarchical];

  / 6. _sum_up and _sum_down_t on vectors and matrices
  lo:c`linop;
  xbv:`float$lo`x_bot_vec;
  xbm:{`float$x} each lo`x_bot_mat;
  xav:`float$lo`x_all_vec;
  xam:{`float$x} each lo`x_all_mat;
  .tst.assert_approx[lbl," _sum_up vec"; .hts._sum_up[got_s; xbv]; `float$lo`sum_up_vec; 1e-12];
  .thts._check_mat_approx[lbl," _sum_up mat"; .hts._sum_up[got_s; xbm]; {`float$x} each lo`sum_up_mat; 1e-12];
  .tst.assert_approx[lbl," _sum_down_t vec"; .hts._sum_down_t[got_s; xav]; `float$lo`sum_down_t_vec; 1e-12];
  .thts._check_mat_approx[lbl," _sum_down_t mat"; .hts._sum_down_t[got_s; xam]; {`float$x} each lo`sum_down_t_mat; 1e-12];
 };

.thts._run_case each .thts.ref`cases;
