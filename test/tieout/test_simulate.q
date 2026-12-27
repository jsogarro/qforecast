/ Tie-out tests for Wave C8 (simulation via .fc.simulate)
/ Replays statsforecast 2.1.1 innovations from test/reference/simulate.json and
/ runs a 2,000-path statistical moment check on the default normal path.

-1 "\ntieout: simulate (Naive, SeasonalNaive replay and default-path moments)";

.tsim._parse_ds:{[vals;kind]
  $[kind~"int"; `long$vals;
    kind~"date"; "D"$vals;
    "P"$vals]
 };

.tsim._parse_float:{[vals]
  {$[(::)~x; 0n; `float$x]} each vals
 };

.tsim._make_input:{[obj;kind]
  ([] id:`$obj`id; ds:.tsim._parse_ds[obj`ds;kind]; y:.tsim._parse_float obj`y)
 };

.tsim._make_ref_df:{[obj;kind]
  cs:`$obj`cols;
  dat:obj`data;
  vals:{[dat;kind;c]
    raw:dat c;
    $[c~`unique_id; `$raw;
      c~`ds; .tsim._parse_ds[raw;kind];
      c~`sample_id; `long$raw;
      .tsim._parse_float raw]
   }[dat;kind] each cs;
  .fc.from_ref_names flip cs!vals
 };

.tsim._parse_mat:{[rows]
  {.tsim._parse_float x} each rows
 };

.tsim._parse_draws:{[d]
  mks:key d;
  mks!{[d;mk]
    md:d mk;
    iks:key md;
    iks!{[md;ik] .tsim._parse_mat md ik}[md] each iks
   }[d] each mks
 };

.tsim._check_tbl:{[lbl;got;exp_t;tol]
  .tst.assert_equal[lbl," cols"; cols got; cols exp_t];
  .tst.assert_equal[lbl," id"; got`id; exp_t`id];
  .tst.assert_equal[lbl," ds"; got`ds; exp_t`ds];
  .tst.assert_equal[lbl," sample_id"; got`sample_id; exp_t`sample_id];
  val_cols:(cols exp_t) except `id`ds`sample_id;
  {[lbl;got;exp_t;tol;c]
    .tst.assert_approx[lbl," ",string c; got c; exp_t c; tol];
   }[lbl;got;exp_t;tol] each val_cols;
 };

.tsim.ref:.j.k raze read0 `:test/reference/simulate.json;

/ ---------------------------------------------------------------------------
/ 1. Replay recorded statsforecast innovations across all fixture cases
/ ---------------------------------------------------------------------------
.tsim._run_case:{[c]
  nm:c`name;
  kind:c`kind;
  m_len:`long$c`season_length;
  h:`long$c`h;
  np:`long$c`n_paths;
  t:.tsim._make_input[c`input;kind];
  exp_t:.tsim._make_ref_df[c`simulated;kind];
  draws:.tsim._parse_draws c`draws;
  m_nv:.fc.naive[(enlist `alias)!enlist `Naive];
  m_sn:.fc.seasonal_naive[`season_length`alias!(m_len;`SeasonalNaive)];
  models:(m_nv; m_sn);
  lbl:"tieout simulate[",nm,"]";

  / Multi-model replay (sequential)
  got:.fc.simulate[models; t; h; `n_paths`draws!(np; draws)];
  .tsim._check_tbl[lbl," multi-model replay"; got; exp_t; 1e-10];

  / Multi-model replay with threads:1b and chunk:2 matches sequential exactly
  got_tc:.fc.simulate[models; t; h; `n_paths`draws`threads`chunk!(np; draws; 1b; 2)];
  .tsim._check_tbl[lbl," threads+chunk replay"; got_tc; got; 1e-15];

  / Single-model replay with id-keyed dict draws
  got_nv:.fc.simulate[m_nv; t; h; `n_paths`draws!(np; draws`Naive)];
  .tst.assert_equal[lbl," single Naive cols"; cols got_nv; `id`ds`sample_id`Naive];
  .tst.assert_approx[lbl," single Naive values"; got_nv`Naive; exp_t`Naive; 1e-10];

  / Single-model replay with list-of-matrices draws in sorted id order
  uids:asc distinct t`id;
  d_list:(draws`SeasonalNaive) uids;
  got_sn:.fc.simulate[enlist m_sn; t; h; `n_paths`draws!(np; d_list)];
  .tst.assert_approx[lbl," single SeasonalNaive list draws"; got_sn`SeasonalNaive; exp_t`SeasonalNaive; 1e-10];

  / Single-series direct matrix draws
  u0:first uids;
  t0:select from t where id=u0;
  exp0:select id, ds, sample_id, Naive from exp_t where id=u0;
  got0:.fc.simulate[m_nv; t0; h; `n_paths`draws!(np; draws[`Naive; u0])];
  .tsim._check_tbl[lbl," single-series direct matrix draws"; got0; exp0; 1e-10];
 };

.tst.assert["tieout simulate cases non-empty"; 0<count .tsim.ref`cases];
.tsim._run_case each .tsim.ref`cases;

/ ---------------------------------------------------------------------------
/ 2. Statistical moment check on default normal path (2,000 paths, 4 SEs)
/ ---------------------------------------------------------------------------
.tsim._run_moments:{[sm]
  kind:sm`kind;
  m_len:`long$sm`season_length;
  h:`long$sm`h;
  np:`long$sm`n_paths;
  t:.tsim._make_input[sm`input;kind];
  m_nv:.fc.naive[(enlist `alias)!enlist `Naive];
  m_sn:.fc.seasonal_naive[`season_length`alias!(m_len;`SeasonalNaive)];
  models:(m_nv; m_sn);

  sim1:.fc.simulate[models; t; h; `n_paths`seed!(np; 2026)];
  sim2:.fc.simulate[models; t; h; `n_paths`seed!(np; 2026)];
  sim_th:.fc.simulate[models; t; h; `n_paths`seed`threads`chunk!(np; 2026; 1b; 1)];
  .tst.assert_equal["simulate default path row count"; count sim1; np*h];
  .tst.assert_equal["simulate same seed reproducible"; sim1; sim2];
  .tst.assert_equal["simulate threads+chunk same seed reproducible"; sim1; sim_th];

  / Check per-horizon mean and sample variance within 4 standard errors
  {[sim;sm;h;np;m_col]
    mc:sm m_col;
    mu_exp:`float$mc`mean;
    var_exp:`float$mc`var;
    mat:h cut sim m_col;
    / Verify np x h shape
    .tst.assert_equal["moments ",string[m_col]," path count"; count mat; np];
    by_h:flip mat;
    m_hat:avg each by_h;
    / Unbiased sample variance: svar
    v_hat:svar each by_h;
    se_m:sqrt var_exp%np;
    se_v:var_exp*sqrt 2f%np-1;
    .tst.assert["moments ",string[m_col]," simulated paths have no nulls";
      not any null sim m_col];
    .tst.assert["moments ",string[m_col]," mean within 4 SE";
      (not any null m_hat) and all (abs m_hat-mu_exp)<=4f*se_m];
    .tst.assert["moments ",string[m_col]," variance within 4 SE";
      (not any null v_hat) and all (abs v_hat-var_exp)<=4f*se_v];
   }[sim1;sm;h;np] each `Naive`SeasonalNaive;
 };

.tsim._run_moments .tsim.ref`statistical_moments;
