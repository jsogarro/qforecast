/ Unit tests for Wave C8 (simulation validation, chunked peach, splayed/partitioned panel)

-1 "\nunit: simulate validation, chunked peach, splayed/partitioned panel";

.tsc.tbase:([]
  id:`s0`s0`s0`s0`s0`s0, `s1`s1`s1`s1`s1`s1, `s2`s2`s2`s2`s2`s2, `s3`s3`s3`s3`s3`s3;
  ds:raze 4#enlist 2020.01.01+til 6;
  y:(10 12 11 14 13 16f), (20 22 25 23 27 30f), (5 4 6 5 7 6f), (100 102 101 105 104 108f);
  x1:(1 2 3 4 5 6f), (2 3 4 5 6 7f), (3 4 5 6 7 8f), (4 5 6 7 8 9f));

/ ---------------------------------------------------------------------------
/ 1. .fc.simulate validation & custom sample hook
/ ---------------------------------------------------------------------------
.tsc.m_nv:.fc.naive[()!()];
.tsc.m_sn:.fc.seasonal_naive[(enlist `season_length)!enlist 3];
.tsc.t1:select from .tsc.tbase where id=`s0;

/ n_paths < 1 and invalid n_paths
.tst.assert_throws["simulate rejects n_paths = 0";
  {.fc.simulate[.tsc.m_nv; .tsc.t1; 2; (enlist `n_paths)!enlist 0]}];
.tst.assert_throws["simulate rejects negative n_paths";
  {.fc.simulate[.tsc.m_nv; .tsc.t1; 2; (enlist `n_paths)!enlist -3]}];
.tst.assert_throws["simulate rejects float n_paths";
  {.fc.simulate[.tsc.m_nv; .tsc.t1; 2; (enlist `n_paths)!enlist 2.5]}];
.tst.assert_throws["simulate rejects null n_paths";
  {.fc.simulate[.tsc.m_nv; .tsc.t1; 2; (enlist `n_paths)!enlist 0N]}];

/ Invalid h and unknown options
.tst.assert_throws["simulate rejects h = 0";
  {.fc.simulate[.tsc.m_nv; .tsc.t1; 0; ()!()]}];
.tst.assert_throws["simulate rejects negative h";
  {.fc.simulate[.tsc.m_nv; .tsc.t1; -2; ()!()]}];
.tst.assert_throws["simulate rejects unknown option";
  {.fc.simulate[.tsc.m_nv; .tsc.t1; 2; (enlist `bogus)!enlist 1]}];
.tst.assert_throws["simulate rejects unknown error_distribution";
  {.fc.simulate[.tsc.m_nv; .tsc.t1; 2; (enlist `error_distribution)!enlist `cauchy]}];
.tst.assert_throws["simulate rejects non-dict error_params";
  {.fc.simulate[.tsc.m_nv; .tsc.t1; 2; (enlist `error_params)!enlist 1 2]}];

/ Wrong-shape draws signal invalid_arg
.tst.assert_throws["simulate rejects draws with wrong n_paths (too few)";
  {.fc.simulate[.tsc.m_nv; .tsc.t1; 3; `n_paths`draws!(2; enlist 0.1 0.2 0.3f)]}];
.tst.assert_throws["simulate rejects draws with wrong n_paths (too many)";
  {.fc.simulate[.tsc.m_nv; .tsc.t1; 2; `n_paths`draws!(2; (0.1 0.2f; 0.3 0.4f; 0.5 0.6f))]}];
.tst.assert_throws["simulate rejects draws with wrong h";
  {.fc.simulate[.tsc.m_nv; .tsc.t1; 3; `n_paths`draws!(2; (0.1 0.2f; 0.3 0.4f))]}];
.tst.assert_throws["simulate rejects draws with ragged row lengths";
  {.fc.simulate[.tsc.m_nv; .tsc.t1; 3; `n_paths`draws!(2; (0.1 0.2 0.3f; 0.4 0.5f))]}];
.tst.assert_throws["simulate rejects flat vector draws";
  {.fc.simulate[.tsc.m_nv; .tsc.t1; 2; `n_paths`draws!(2; 0.1 0.2 0.3 0.4f)]}];
.tst.assert_throws["simulate rejects single matrix draws for multi-series input";
  {.fc.simulate[.tsc.m_nv; .tsc.tbase; 2; `n_paths`draws!(2; (0.1 0.2f; 0.3 0.4f))]}];
.tst.assert_throws["simulate rejects draws dict missing series id";
  {.fc.simulate[.tsc.m_nv; .tsc.tbase; 2;
    `n_paths`draws!(2; `s0`s1!((0.1 0.2f; 0.3 0.4f); (0.1 0.2f; 0.3 0.4f)))]}];
.tst.assert_throws["simulate rejects draws dict with extra unknown id";
  {.fc.simulate[.tsc.m_nv; .tsc.t1; 2;
    `n_paths`draws!(2; `s0`s9!((0.1 0.2f; 0.3 0.4f); (0.1 0.2f; 0.3 0.4f)))]}];
.tst.assert_throws["simulate rejects multi-model draws not keyed by alias";
  {.fc.simulate[(.tsc.m_nv; .tsc.m_sn); .tsc.t1; 2;
    `n_paths`draws!(2; (0.1 0.2f; 0.3 0.4f))]}];
.tst.assert_throws["simulate rejects multi-model draws missing model alias";
  {.fc.simulate[(.tsc.m_nv; .tsc.m_sn); .tsc.t1; 2;
    `n_paths`draws!(2; (enlist `naive)!enlist (enlist `s0)!enlist (0.1 0.2f; 0.3 0.4f))]}];
.tst.assert_throws["simulate rejects non-numeric draws";
  {.fc.simulate[.tsc.m_nv; .tsc.t1; 2; `n_paths`draws!(1; enlist `a`b)]}];

/ Model without `sample` key signals nyi: simulate (<alias>)
.tsc.m_nosamp:.fc.spec[`no_samp;
  {[ctx;o] enlist[`last]!enlist last ctx`y};
  {[f;h;fc;l] enlist[`mean]!enlist h#f`last};
  ()!()];
.tst.assert_equal["simulate on model without sample signals nyi";
  @[{.fc.simulate[.tsc.m_nosamp; .tsc.t1; 2; ()!()];""};::;{x}];
  "nyi: simulate (no_samp)"];

/ Reserved alias `sample_id rejected in simulate
.tsc.m_sical:.fc.naive[(enlist `alias)!enlist `sample_id];
.tst.assert_throws["simulate rejects model alias sample_id";
  {.fc.simulate[.tsc.m_sical; .tsc.t1; 2; ()!()]}];

/ Seed 0 accepted on both engines and differs from seed 1
.tsc.s0:.fc.simulate[.tsc.m_nv; .tsc.t1; 4; `n_paths`seed!(5; 0)];
.tsc.s1:.fc.simulate[.tsc.m_nv; .tsc.t1; 4; `n_paths`seed!(5; 1)];
.tst.assert_equal["simulate seed:0 row count"; count .tsc.s0; 20];
.tst.assert["simulate seed:0 differs from seed:1"; not (.tsc.s0`naive)~.tsc.s1`naive];

/ Seeded calls do not rewind global PRNG so subsequent unseeded simulations stay distinct
.fc.simulate[.tsc.m_nv; .tsc.t1; 4; `n_paths`seed!(5; 42)];
.tsc.u1:.fc.simulate[.tsc.m_nv; .tsc.t1; 4; (enlist `n_paths)!enlist 5];
.fc.simulate[.tsc.m_nv; .tsc.t1; 4; `n_paths`seed!(5; 99)];
.tsc.u2:.fc.simulate[.tsc.m_nv; .tsc.t1; 4; (enlist `n_paths)!enlist 5];
.tst.assert["seeded simulate does not freeze subsequent unseeded draws";
  not (.tsc.u1`naive)~.tsc.u2`naive];

/ Bootstrap distribution default path (no draws) uses empirical residuals
.tsc.boot:.fc.simulate[.tsc.m_nv; .tsc.t1; 3; `n_paths`seed`error_distribution!(50; 42; `bootstrap)];
.tsc.r1:1_deltas .tsc.t1`y;
.tsc.bsteps:raze {1_deltas (last .tsc.t1`y),x} each 3 cut .tsc.boot`naive;
.tst.assert["bootstrap naive innovations are subset of empirical residuals";
  all .tsc.bsteps in .tsc.r1];

/ Custom model with sample hook and exogenous needs
.tsc.m_ex:.fc.spec[`ex_sim;
  {[ctx;o] enlist[`b]!enlist avg (ctx`y)-ctx[`X;`x1]};
  {[f;h;fctx;l] enlist[`mean]!enlist (f`b)+fctx[`X;`x1]};
  `needs`sample!(enlist `x1;
    {[f;h;np;fctx;sopts]
      base:(f`b)+fctx[`X;`x1];
      e:$[(::)~sopts`draws; np#enlist h#0f; sopts`draws];
      {[base;row] base+row}[base] each e})];
.tsc.xfut:([] id:`s0`s0; ds:2020.01.07 2020.01.08; x1:10 20f);
.tst.assert_throws["simulate rejects missing X when model has needs";
  {.fc.simulate[.tsc.m_ex; .tsc.t1; 2; ()!()]}];
.tsc.sim_ex:.fc.simulate[.tsc.m_ex; .tsc.t1; 2;
  `X`n_paths`draws!(.tsc.xfut; 2; (1 2f; -1 -2f))];
.tsc.b0:avg (.tsc.t1`y)-.tsc.t1`x1;
.tst.assert_approx["simulate custom sample with X and draws";
  .tsc.sim_ex`ex_sim; ((.tsc.b0+10 20f)+1 2f),((.tsc.b0+10 20f)+-1 -2f); 1e-12];

/ Custom column names preserved in .fc.simulate
.tsc.tcust:([] uid:`a`a`a`a; ts:1 2 3 4; val:10 12 11 15f);
.tsc.sim_c:.fc.simulate[.tsc.m_nv; .tsc.tcust; 2;
  `id_col`time_col`target_col`n_paths`seed!(`uid;`ts;`val;3;11)];
.tst.assert_equal["simulate preserves custom column names";
  cols .tsc.sim_c; `uid`ts`sample_id`naive];
.tst.assert_equal["simulate custom table row count"; count .tsc.sim_c; 6];

/ ---------------------------------------------------------------------------
/ 2. Chunked peach (threads + chunk) across fit, predict, forecast, cv, simulate
/ ---------------------------------------------------------------------------
.tsc.m_nv_ps:(`panel_fit`panel_predict) _ .tsc.m_nv;
.tsc.m_sn_ps:(`panel_fit`panel_predict) _ .tsc.m_sn;
.tsc.ms_ps:(.tsc.m_nv_ps; .tsc.m_sn_ps);

.tsc.fc_ref:.fc.forecast[.tsc.ms_ps; .tsc.tbase; 3; `level`fitted!(80 95; 1b)];
{[ch]
  lbl:"forecast chunk=",string ch;
  r0:.fc.forecast[.tsc.ms_ps; .tsc.tbase; 3; `level`fitted`threads`chunk!(80 95; 1b; 0b; ch)];
  r1:.fc.forecast[.tsc.ms_ps; .tsc.tbase; 3; `level`fitted`threads`chunk!(80 95; 1b; 1b; ch)];
  .tst.assert_equal[lbl," threads:0b forecast matches"; r0`forecast; .tsc.fc_ref`forecast];
  .tst.assert_equal[lbl," threads:1b forecast matches"; r1`forecast; .tsc.fc_ref`forecast];
  .tst.assert_equal[lbl," threads:1b fitted matches"; r1`fitted; .tsc.fc_ref`fitted];
  fs:.fc.fit[.tsc.ms_ps; .tsc.tbase; `threads`chunk!(1b; ch)];
  pr:.fc.predict[fs; 3; `level`threads`chunk!(80 95; 1b; ch)];
  .tst.assert_equal[lbl," fit+predict matches forecast"; pr; .tsc.fc_ref`forecast];
 } each 1 2 3 100;

/ CV with chunk across refit:1b, refit:0b, refit:2
.tsc.cv_r1:.fc.cross_validation[.tsc.ms_ps; .tsc.tbase; `h`n_windows`step_size`fitted!(1; 2; 1; 1b)];
.tsc.cv_r1c:.fc.cross_validation[.tsc.ms_ps; .tsc.tbase;
  `h`n_windows`step_size`fitted`threads`chunk!(1; 2; 1; 1b; 1b; 2)];
.tst.assert_equal["cv refit:1b chunk+threads cv matches"; .tsc.cv_r1c`cv; .tsc.cv_r1`cv];
.tst.assert_equal["cv refit:1b chunk+threads fitted matches"; .tsc.cv_r1c`fitted; .tsc.cv_r1`fitted];

.tsc.cv_r0:.fc.cross_validation[.tsc.ms_ps; .tsc.tbase; `h`n_windows`step_size`refit!(1; 2; 1; 0b)];
.tsc.cv_r0c:.fc.cross_validation[.tsc.ms_ps; .tsc.tbase;
  `h`n_windows`step_size`refit`threads`chunk!(1; 2; 1; 0b; 1b; 2)];
.tst.assert_equal["cv refit:0b chunk+threads matches"; .tsc.cv_r0c; .tsc.cv_r0];

/ Invalid chunk validation across driver functions
.tsc.fs_base:.fc.fit[.tsc.m_nv; .tsc.tbase; ()!()];
.tst.assert_throws["fit rejects chunk = 0"; {.fc.fit[.tsc.m_nv; .tsc.tbase; (enlist `chunk)!enlist 0]}];
.tst.assert_throws["fit rejects negative chunk"; {.fc.fit[.tsc.m_nv; .tsc.tbase; (enlist `chunk)!enlist -1]}];
.tst.assert_throws["fit rejects float chunk"; {.fc.fit[.tsc.m_nv; .tsc.tbase; (enlist `chunk)!enlist 1.5]}];
.tst.assert_throws["predict rejects chunk = 0"; {.fc.predict[.tsc.fs_base; 2; (enlist `chunk)!enlist 0]}];
.tst.assert_throws["forecast rejects chunk = 0"; {.fc.forecast[.tsc.m_nv; .tsc.tbase; 2; (enlist `chunk)!enlist 0]}];
.tst.assert_throws["cv rejects chunk = 0"; {.fc.cross_validation[.tsc.m_nv; .tsc.tbase; `h`chunk!(1; 0)]}];
.tst.assert_throws["simulate rejects chunk = 0"; {.fc.simulate[.tsc.m_nv; .tsc.tbase; 2; (enlist `chunk)!enlist 0]}];

/ ---------------------------------------------------------------------------
/ 3. .fc.panel on in-memory, splayed, and partitioned tables (id_range / ids)
/ ---------------------------------------------------------------------------
/ In-memory id_range and ids selection
.tsc.p_r_exp:.fc.panel[select from .tsc.tbase where id within `s1`s2; ()!()];
.tsc.p_r_got:.fc.panel[.tsc.tbase; (enlist `id_range)!enlist `s1`s2];
.tst.assert_equal["panel in-memory id_range matches filtered table"; .tsc.p_r_got; .tsc.p_r_exp];

.tsc.p_i_exp:.fc.panel[select from .tsc.tbase where id in `s0`s3; ()!()];
.tsc.p_i_got:.fc.panel[.tsc.tbase; (enlist `ids)!enlist `s0`s3];
.tst.assert_equal["panel in-memory ids matches filtered table"; .tsc.p_i_got; .tsc.p_i_exp];

.tsc.p_i1_exp:.fc.panel[select from .tsc.tbase where id=`s2; ()!()];
.tsc.p_i1_got:.fc.panel[.tsc.tbase; (enlist `ids)!enlist `s2];
.tst.assert_equal["panel in-memory single symbol ids matches"; .tsc.p_i1_got; .tsc.p_i1_exp];

/ Validation on id_range and ids
.tst.assert_throws["panel rejects id_range combined with ids";
  {.fc.panel[.tsc.tbase; `id_range`ids!(`s0`s1; `s0`s1)]}];
.tst.assert_throws["panel rejects id_range of length 1";
  {.fc.panel[.tsc.tbase; (enlist `id_range)!enlist enlist `s0]}];
.tst.assert_throws["panel rejects id_range lo > hi";
  {.fc.panel[.tsc.tbase; (enlist `id_range)!enlist `s3`s1]}];
.tst.assert_throws["panel rejects id_range matching no rows";
  {.fc.panel[.tsc.tbase; (enlist `id_range)!enlist `z0`z9]}];
.tst.assert_throws["panel rejects ids matching no rows";
  {.fc.panel[.tsc.tbase; (enlist `ids)!enlist `z0`z1]}];
.tst.assert_throws["panel rejects non-symbol id_range";
  {.fc.panel[.tsc.tbase; (enlist `id_range)!enlist 1 2]}];
.tst.assert_throws["panel rejects non-existent disk path";
  {.fc.panel[`:nonexistent_qfc_path_xyz/; ()!()]}];

/ Build temporary splayed + date-partitioned HDB under /tmp (never in repo)
.tsc._test_disk_tables:{[]
  orig_cwd:system "cd";
  root:"/tmp/qfc_c8_hdb_",string .z.i;
  hroot:hsym `$root;
  sp_path:hsym `$root,"/splay/";
  sp_noslash:hsym `$root,"/splay";
  t:.tsc.tbase;

  / Write splayed table and date-partitioned tables (with ds col and with date-as-time col)
  sp_path set .Q.en[hroot; t];
  ds_u:asc distinct t`ds;
  {[root;hroot;t;d]
    sub:select from t where ds=d;
    (hsym `$root,"/",(string d),"/series/") set .Q.en[hroot; sub];
    sub_d:delete ds from sub;
    (hsym `$root,"/",(string d),"/bydate/") set .Q.en[hroot; sub_d];
   }[root;hroot;t] each ds_u;

  p_full_exp:.fc.panel[t; ()!()];
  p_rng_exp:.fc.panel[select from t where id within `s1`s2; ()!()];
  p_ids_exp:.fc.panel[select from t where id in `s0`s3; ()!()];

  / Load HDB into current session; keep cwd in HDB while querying relative mapped tables
  system "l ",root;
  run_res:.[{[t;sp_path;sp_noslash;p_full_exp;p_rng_exp;p_ids_exp]
    / 1. Mapped splayed table (via global `splay`)
    p_sp_full:.fc.panel[splay; ()!()];
    p_sp_rng:.fc.panel[splay; (enlist `id_range)!enlist `s1`s2];
    p_sp_ids:.fc.panel[splay; (enlist `ids)!enlist `s0`s3];
    .tst.assert_equal["panel mapped splayed full matches in-memory"; p_sp_full; p_full_exp];
    .tst.assert_equal["panel mapped splayed id_range matches"; p_sp_rng; p_rng_exp];
    .tst.assert_equal["panel mapped splayed ids matches"; p_sp_ids; p_ids_exp];
    .tst.assert_equal["panel splayed ids un-enumerated type 11h"; type p_sp_rng`ids; 11h];

    / 2. Splayed table passed by hsym path (with and without trailing slash)
    p_hp1:.fc.panel[sp_path; (enlist `id_range)!enlist `s1`s2];
    p_hp2:.fc.panel[sp_noslash; (enlist `id_range)!enlist `s1`s2];
    .tst.assert_equal["panel hsym splayed (trailing slash) id_range"; p_hp1; p_rng_exp];
    .tst.assert_equal["panel hsym splayed (no trailing slash) id_range"; p_hp2; p_rng_exp];

    / 3. Mapped partitioned table where `date` is virtual and `ds` is time_col
    p_par_full:.fc.panel[series; ()!()];
    p_par_rng:.fc.panel[series; (enlist `id_range)!enlist `s1`s2];
    p_par_ids:.fc.panel[series; (enlist `ids)!enlist `s0`s3];
    .tst.assert_equal["panel partitioned full matches in-memory"; p_par_full; p_full_exp];
    .tst.assert_equal["panel partitioned id_range matches"; p_par_rng; p_rng_exp];
    .tst.assert_equal["panel partitioned ids matches"; p_par_ids; p_ids_exp];
    .tst.assert_equal["panel partitioned by symbol name matches";
      .fc.panel[`series; (enlist `id_range)!enlist `s1`s2]; p_rng_exp];
    .tst.assert_equal["panel partitioned ids un-enumerated type 11h"; type p_par_rng`ids; 11h];

    / 4. Mapped partitioned table where virtual `date` IS time_col (full scan and id_range)
    t_dt:select date:ds, id, y, x1 from t;
    p_dt_full_exp:.fc.panel[t_dt; (enlist `time_col)!enlist `date];
    p_dt_full_got:.fc.panel[bydate; (enlist `time_col)!enlist `date];
    .tst.assert_equal["panel partitioned time_col:`date full scan matches"; p_dt_full_got; p_dt_full_exp];
    p_dt_exp:.fc.panel[select from t_dt where id within `s1`s2; (enlist `time_col)!enlist `date];
    p_dt_got:.fc.panel[bydate; `time_col`id_range!(`date; `s1`s2)];
    .tst.assert_equal["panel partitioned time_col:`date matches"; p_dt_got; p_dt_exp];

    / 5. Driver (.fc.forecast and .fc.simulate) works directly on partitioned table with id_range
    fc_par:.fc.forecast[.tsc.m_nv; series; 2; (enlist `id_range)!enlist `s1`s2];
    fc_mem:.fc.forecast[.tsc.m_nv; select from t where id within `s1`s2; 2; ()!()];
    .tst.assert_equal["forecast on partitioned table with id_range matches"; fc_par; fc_mem];

    sim_par:.fc.simulate[.tsc.m_nv; series; 2; `id_range`n_paths`seed!(`s1`s2; 3; 77)];
    sim_mem:.fc.simulate[.tsc.m_nv; select from t where id within `s1`s2; 2; `n_paths`seed!(3; 77)];
    .tst.assert_equal["simulate on partitioned table with id_range matches"; sim_par; sim_mem];
    `ok
   }; (t;sp_path;sp_noslash;p_full_exp;p_rng_exp;p_ids_exp); {[e] (`err; e)}];

  / Restore working directory and clean up temporary HDB and root globals
  system "cd ",orig_cwd;
  system "rm -rf ",root;
  hdb_syms:`sym`date`splay`series`bydate inter key `.;
  if[0<count hdb_syms; ![`.; (); 0b; hdb_syms]];
  if[not `ok~run_res; 'run_res 1];
 };
.tsc._test_disk_tables[];
.tst.assert["disk HDB test cleans up root globals";
  not any `sym`date`splay`series`bydate in key `.];
