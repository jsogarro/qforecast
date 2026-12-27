/ Tie-out tests for Wave C1 (panel, id_time_grid, fill_gaps, future_frame, freq_infer, unpanel)
/ Compares .fc.* against utilsforecast 0.2.17 fixtures in test/reference/panel.json.

-1 "\ntieout: panel, id_time_grid, fill_gaps, future_frame";

.tp._parse_ds:{[vals;kind]
  $[kind~"int"; `long$vals;
    kind~"date"; "D"$vals;
    "P"$vals]
 };

.tp._parse_bound:{[val;kind]
  if[(10h=type val) and val in ("per_serie";"global"); :`$val];
  $[kind~"int"; `long$val;
    kind~"date"; "D"$val;
    "P"$val]
 };

.tp._parse_freq:{[val;kind]
  if[kind~"int"; :`long$val];
  if[val in ("month";"quarter";"year"); :`$val];
  "N"$val
 };

.tp._parse_float:{[vals]
  {$[(::)~x; 0n; `float$x]} each vals
 };

.tp._make_table:{[obj;kind]
  t:([] id:`$obj`id; ds:.tp._parse_ds[obj`ds;kind]; y:.tp._parse_float obj`y);
  if[`x1 in key obj; t:update x1:.tp._parse_float obj`x1 from t];
  t
 };

.tp._make_grid:{[obj;kind]
  ([] id:`$obj`id; ds:.tp._parse_ds[obj`ds;kind])
 };

.tp._run_case:{[c]
  nm:c`name;
  kind:c`kind;
  freq:.tp._parse_freq[c`q_freq;kind];
  t:.tp._make_table[c`input;kind];
  has_x:`x1 in cols t;

  / 1. freq_infer
  .tst.assert_equal["tieout ",nm," freq_infer"; .fc.freq_infer t`ds; freq];

  / 2. id_time_grid across all 5 bound modes
  gdict:c`id_time_grid;
  modes:key gdict;
  {[nm;kind;freq;t;gdict;m]
    spec:gdict m;
    st:.tp._parse_bound[spec`start;kind];
    en:.tp._parse_bound[spec`end;kind];
    exp_g:.tp._make_grid[spec`expected;kind];
    got_g:.fc.id_time_grid[t;freq;`start`end!(st;en)];
    lbl:"tieout ",nm," id_time_grid[",string[m],"]";
    .tst.assert_equal[lbl," cols"; cols got_g; cols exp_g];
    .tst.assert_equal[lbl," id"; got_g`id; exp_g`id];
    .tst.assert_equal[lbl," ds"; got_g`ds; exp_g`ds];
    if[m~`per_serie_global;
      got_def:.fc.id_time_grid[t;freq;()!()];
      .tst.assert_equal[lbl," default opts"; got_def; got_g]];
   }[nm;kind;freq;t;gdict] each modes;

  / 3. fill_gaps across all 5 bound modes
  fdict:c`fill_gaps;
  {[nm;kind;freq;t;has_x;fdict;m]
    spec:fdict m;
    st:.tp._parse_bound[spec`start;kind];
    en:.tp._parse_bound[spec`end;kind];
    exp_t:.tp._make_table[spec`expected;kind];
    got_t:.fc.fill_gaps[t;freq;`start`end!(st;en)];
    lbl:"tieout ",nm," fill_gaps[",string[m],"]";
    .tst.assert_equal[lbl," cols"; cols got_t; cols exp_t];
    .tst.assert_equal[lbl," id"; got_t`id; exp_t`id];
    .tst.assert_equal[lbl," ds"; got_t`ds; exp_t`ds];
    .tst.assert_approx[lbl," y"; got_t`y; exp_t`y; 1e-15];
    if[has_x; .tst.assert_approx[lbl," x1"; got_t`x1; exp_t`x1; 1e-15]];
    if[m~`per_serie_global;
      got_def:.fc.fill_gaps[t;freq;()!()];
      .tst.assert_equal[lbl," default opts"; got_def; got_t]];
   }[nm;kind;freq;t;has_x;fdict] each key fdict;

  / 4. future_frame for h=1 and h=4 (explicit freq and inferred freq)
  futdict:c`future_frame;
  {[nm;kind;freq;t;futdict;hk]
    spec:futdict hk;
    h:`long$spec`h;
    exp_f:.tp._make_grid[spec`expected;kind];
    got_f:.fc.future_frame[t;h;(enlist `freq)!enlist freq];
    got_inf:.fc.future_frame[t;h;()!()];
    lbl:"tieout ",nm," future_frame[h=",string[h],"]";
    .tst.assert_equal[lbl," id"; got_f`id; exp_f`id];
    .tst.assert_equal[lbl," ds"; got_f`ds; exp_f`ds];
    .tst.assert_equal[lbl," inferred freq"; got_inf; got_f];
   }[nm;kind;freq;t;futdict] each key futdict;

  / 5. panel & unpanel tied against global_global and per_serie_per_serie filled fixtures
  p:.fc.panel[t;()!()];
  p2:.fc.panel[t;(enlist `freq)!enlist freq];
  .tst.assert_equal["tieout ",nm," panel inferred equals explicit freq"; p; p2];
  .tst.assert_equal["tieout ",nm," panel keys"; key p; `ids`ds`freq`Y`n`start`X];

  fg_gg:.tp._make_table[fdict[`global_global]`expected;kind];
  fg_pp:.tp._make_table[fdict[`per_serie_per_serie]`expected;kind];
  uids:asc distinct t`id;
  gds:asc distinct fg_gg`ds;
  nt:count gds;
  ni:count uids;

  .tst.assert_equal["tieout ",nm," panel ids"; p`ids; uids];
  .tst.assert_equal["tieout ",nm," panel ds"; p`ds; gds];
  .tst.assert_equal["tieout ",nm," panel freq"; p`freq; freq];
  .tst.assert_equal["tieout ",nm," panel Y row count"; count p`Y; nt];
  .tst.assert["tieout ",nm," panel Y rows are float N-vectors";
    all {(9h=type x) and y=count x}[;ni] each p`Y];

  / Check each series column in Y matches global_global filled y
  {[nm;p;fg_gg;uids;i]
    u:uids i;
    ey:fg_gg[`y] where fg_gg[`id]=u;
    ay:p[`Y][;i];
    .tst.assert_approx["tieout ",nm," panel Y[",string[u],"]"; ay; ey; 1e-15];
   }[nm;p;fg_gg;uids] each til ni;

  / Check start and n match per_serie_per_serie bounds
  exp_st:{[gds;t;u] gds?min t[`ds] where t[`id]=u}[gds;t] each uids;
  exp_en:{[gds;t;u] gds?max t[`ds] where t[`id]=u}[gds;t] each uids;
  .tst.assert_equal["tieout ",nm," panel start"; p`start; exp_st];
  .tst.assert_equal["tieout ",nm," panel n"; p`n; 1+exp_en-exp_st];

  / Check exogenous matrix in X
  $[has_x;
    [.tst.assert_equal["tieout ",nm," panel X keys"; key p`X; enlist `x1];
     {[nm;p;fg_gg;uids;i]
       u:uids i;
       ex:fg_gg[`x1] where fg_gg[`id]=u;
       ax:p[`X;`x1][;i];
       .tst.assert_approx["tieout ",nm," panel X.x1[",string[u],"]"; ax; ex; 1e-15];
      }[nm;p;fg_gg;uids] each til ni];
    .tst.assert_equal["tieout ",nm," panel X empty"; count p`X; 0]];

  / Check unpanel round-trip against per_serie_per_serie filled table
  up:$[has_x;
    .fc.unpanel[p;(p`Y;p[`X;`x1]);`y`x1];
    .fc.unpanel[p;enlist p`Y;enlist `y]];
  .tst.assert_equal["tieout ",nm," unpanel cols"; cols up; cols fg_pp];
  .tst.assert_equal["tieout ",nm," unpanel id"; up`id; fg_pp`id];
  .tst.assert_equal["tieout ",nm," unpanel ds"; up`ds; fg_pp`ds];
  .tst.assert_approx["tieout ",nm," unpanel y"; up`y; fg_pp`y; 1e-15];
  if[has_x; .tst.assert_approx["tieout ",nm," unpanel x1"; up`x1; fg_pp`x1; 1e-15]];
 };

.tp.ref:.j.k raze read0 `:test/reference/panel.json;
.tst.assert["tieout panel cases non-empty"; 0<count .tp.ref`cases];
.tp._run_case each .tp.ref`cases;
