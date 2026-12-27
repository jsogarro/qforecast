/ Tie-out tests for Wave P1 (qforecast.prophet scaling, changepoints, trend functions)
/ Compares .prophet.model, .prophet._setup, .prophet._changepoints, .prophet._init_growth,
/ .prophet.piecewise_linear, .prophet.piecewise_logistic, .prophet.flat_trend, and
/ .prophet.predict_trend against prophet 1.6.0 fixtures in test/reference/prophet_trend.json.

-1 "\ntieout: prophet scaling, changepoints, growth init, and trend functions";

.tpt._parse_time:{[vals;kind]
  if[0=count vals; :$[kind~"timestamp"; 0#0Np; 0#2000.01.01]];
  $[kind~"timestamp";
    {"P"$ssr[x;"T";"D"]} each vals;
    "D"$vals]
 };

.tpt._parse_time_atom:{[val;kind]
  $[kind~"timestamp"; "P"$ssr[val;"T";"D"]; "D"$val]
 };

.tpt._parse_float:{[vals]
  if[0=count vals; :0#0f];
  `float$vals
 };

.tpt._build_opts:{[co;kind]
  o:`growth`scaling`n_changepoints!(`$co`growth; `$co`scaling; `long$co`n_changepoints_in);
  cr:co`changepoint_range;
  o[`changepoint_range]:$[0h=type cr; .tpt._parse_time[cr;kind]; `float$cr];
  cp:co`changepoints;
  if[0h=type cp;
    o[`changepoints]:.tpt._parse_time[cp;kind]];
  o
 };

.tpt._make_input_table:{[inp;kind;drop_floor]
  d:`ds`y!(.tpt._parse_time[inp`ds;kind]; .tpt._parse_float inp`y);
  if[`cap in key inp; d[`cap]:.tpt._parse_float inp`cap];
  if[(not drop_floor) and `floor in key inp; d[`floor]:.tpt._parse_float inp`floor];
  flip d
 };

.tpt.ref:.j.k raze read0 `:test/reference/prophet_trend.json;

.tpt._run_model:{[inp;kind;mc]
  lbl:"tieout prophet[",mc[`config_name],"]";
  co:mc`opts;
  drop_fl:`boolean$co`drop_floor;
  t:.tpt._make_input_table[inp;kind;drop_fl];
  opts:.tpt._build_opts[co;kind];

  / 1. Model creation + _setup + _changepoints
  m0:.prophet.model[opts];
  sr:.prophet._setup[m0; t; 1b];
  m1:.prophet._changepoints[sr`model];
  hist:sr`df;

  .tst.assert_equal[lbl," start"; m1`start; .tpt._parse_time_atom[mc`start;kind]];
  .tst.assert_equal[lbl," t_scale"; `long$m1`t_scale; `long$mc`t_scale_ns];
  .tst.assert_approx[lbl," y_min"; m1`y_min; `float$mc`y_min; 1e-12];
  .tst.assert_approx[lbl," y_scale"; m1`y_scale; `float$mc`y_scale; 1e-12];
  .tst.assert_equal[lbl," logistic_floor"; m1`logistic_floor; `boolean$mc`logistic_floor];
  .tst.assert_equal[lbl," n_changepoints"; m1`n_changepoints; `long$mc`n_changepoints];
  .tst.assert_equal[lbl," changepoints exact"; m1`changepoints; .tpt._parse_time[mc`changepoints;kind]];
  .tst.assert_approx[lbl," changepoints_t"; m1`changepoints_t; .tpt._parse_float mc`changepoints_t; 1e-12];

  / Scaled history columns at sample indices
  hidx:`long$mc`history_sample_idx;
  .tst.assert_approx[lbl," history t"; (hist`t) hidx; .tpt._parse_float mc`history_t; 1e-12];
  .tst.assert_approx[lbl," history y_scaled"; (hist`y_scaled) hidx; .tpt._parse_float mc`history_y_scaled; 1e-12];
  .tst.assert_approx[lbl," history floor"; (hist`floor) hidx; .tpt._parse_float mc`history_floor; 1e-12];
  if[(`$co`growth)~`logistic;
    .tst.assert_approx[lbl," history cap_scaled"; (hist`cap_scaled) hidx; .tpt._parse_float mc`history_cap_scaled; 1e-12]];

  / 2. Growth initialization
  ig:.prophet._init_growth[m1; hist];
  exp_ig:mc`init_growth;
  .tst.assert_approx[lbl," init_growth k"; ig`k; `float$exp_ig`k; 1e-12];
  .tst.assert_approx[lbl," init_growth m"; ig`m; `float$exp_ig`m; 1e-12];

  / 3. Static trend functions on future_t with fitted parameters
  par:mc`params;
  kv:`float$par`k;
  mv:`float$par`m;
  dv:.tpt._parse_float par`delta;
  cpt:m1`changepoints_t;
  fut_t:.tpt._parse_float mc`future_t;
  exp_st:.tpt._parse_float mc`static_trend;
  exp_pt:.tpt._parse_float mc`predict_trend;
  g:`$co`growth;

  got_st:$[g~`linear;
    .prophet.piecewise_linear[fut_t; dv; kv; mv; cpt];
    g~`logistic;
    .prophet.piecewise_logistic[fut_t; .tpt._parse_float mc`future_cap_scaled; dv; kv; mv; cpt];
    .prophet.flat_trend[fut_t; mv]];
  .tst.assert_approx[lbl," static trend"; got_st; exp_st; 1e-10];

  / 4. predict_trend on raw future table (auto-calls _setup) and pre-scaled future table
  fm:m1;
  fm[`params]:`k`m`delta!(kv; mv; dv);
  fd:(enlist `ds)!enlist .tpt._parse_time[mc`future_ds;kind];
  if[g~`logistic;
    fd[`cap]:.tpt._parse_float mc`future_cap;
    if[m1`logistic_floor; fd[`floor]:.tpt._parse_float mc`future_floor]];
  fut_raw:flip fd;
  fut_sc:(.prophet._setup[fm; fut_raw; 0b])`df;

  .tst.assert_approx[lbl," future_t via _setup"; fut_sc`t; fut_t; 1e-12];
  .tst.assert_approx[lbl," future_floor via _setup"; fut_sc`floor; .tpt._parse_float mc`future_floor; 1e-12];
  if[g~`logistic;
    .tst.assert_approx[lbl," future_cap_scaled via _setup"; fut_sc`cap_scaled; .tpt._parse_float mc`future_cap_scaled; 1e-12]];

  .tst.assert_approx[lbl," predict_trend raw future"; .prophet.predict_trend[fm; fut_raw]; exp_pt; 1e-10];
  .tst.assert_approx[lbl," predict_trend scaled future"; .prophet.predict_trend[fm; fut_sc]; exp_pt; 1e-10];
 };

.tpt._run_series:{[s]
  .tst.assert["tieout prophet series models non-empty"; 0<count s`models];
  .tpt._run_model[s`input; s`ds_kind] each s`models;
 };

.tst.assert["tieout prophet series non-empty"; 0<count .tpt.ref`series];
.tpt._run_series each .tpt.ref`series;

.tpt._run_edge:{[ec]
  lbl:"tieout prophet edge[",ec[`name],"]";
  kind:ec`ds_kind;
  co:ec`opts;
  t:.tpt._make_input_table[ec`input;kind;0b];
  opts:.tpt._build_opts[co;kind];

  m0:.prophet.model[opts];
  sr:.prophet._setup[m0; t; 1b];
  m1:.prophet._changepoints[sr`model];
  hist:sr`df;

  .tst.assert_equal[lbl," start"; m1`start; .tpt._parse_time_atom[ec`start;kind]];
  .tst.assert_equal[lbl," t_scale"; `long$m1`t_scale; `long$ec`t_scale_ns];
  .tst.assert_approx[lbl," y_min"; m1`y_min; `float$ec`y_min; 1e-12];
  .tst.assert_approx[lbl," y_scale"; m1`y_scale; `float$ec`y_scale; 1e-12];
  .tst.assert_equal[lbl," logistic_floor"; m1`logistic_floor; `boolean$ec`logistic_floor];
  .tst.assert_equal[lbl," n_changepoints"; m1`n_changepoints; `long$ec`n_changepoints];
  .tst.assert_equal[lbl," changepoints exact"; m1`changepoints; .tpt._parse_time[ec`changepoints;kind]];
  .tst.assert_approx[lbl," changepoints_t"; m1`changepoints_t; .tpt._parse_float ec`changepoints_t; 1e-12];
  .tst.assert_approx[lbl," history t"; hist`t; .tpt._parse_float ec`history_t; 1e-12];
  .tst.assert_approx[lbl," history y_scaled"; hist`y_scaled; .tpt._parse_float ec`history_y_scaled; 1e-12];
  .tst.assert_approx[lbl," history floor"; hist`floor; .tpt._parse_float ec`history_floor; 1e-12];
  if[(`$co`growth)~`logistic;
    .tst.assert_approx[lbl," history cap_scaled"; hist`cap_scaled; .tpt._parse_float ec`history_cap_scaled; 1e-12]];

  ig:.prophet._init_growth[m1; hist];
  exp_ig:ec`init_growth;
  .tst.assert_approx[lbl," init_growth k"; ig`k; `float$exp_ig`k; 1e-12];
  .tst.assert_approx[lbl," init_growth m"; ig`m; `float$exp_ig`m; 1e-12];
 };

.tst.assert["tieout prophet edge_cases non-empty"; 0<count .tpt.ref`edge_cases];
.tpt._run_edge each .tpt.ref`edge_cases;
