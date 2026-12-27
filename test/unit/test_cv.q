/ Unit tests for Wave C4 (temporal cross-validation and backtesting)

-1 "\nunit: cv_splits, cross_validation, refit scheduling, start-anchored, edge cases";

.tcv.tbase:([]
  id:(12#`a),(10#`b);
  ds:(2020.01.01+til 12),(2020.01.03+til 10);
  y:(1f+til 12),(100f+2f*til 10));
.tcv.pbase:.fc.panel[.tcv.tbase;()!()];

/ ---------------------------------------------------------------------------
/ 1. .fc.cv_splits validation and edge cases
/ ---------------------------------------------------------------------------
.tst.assert_throws["cv_splits rejects non-panel"; {.fc.cv_splits[()!(); (enlist `h)!enlist 2]}];
.tst.assert_throws["cv_splits rejects missing h"; {.fc.cv_splits[.tcv.pbase; ()!()]}];
.tst.assert_throws["cv_splits rejects h = 0"; {.fc.cv_splits[.tcv.pbase; (enlist `h)!enlist 0]}];
.tst.assert_throws["cv_splits rejects negative h"; {.fc.cv_splits[.tcv.pbase; (enlist `h)!enlist -1]}];
.tst.assert_throws["cv_splits rejects n_windows = 0"; {.fc.cv_splits[.tcv.pbase; `h`n_windows!(2;0)]}];
.tst.assert_throws["cv_splits rejects step_size = 0"; {.fc.cv_splits[.tcv.pbase; `h`step_size!(2;0)]}];
.tst.assert_throws["cv_splits rejects input_size = 0"; {.fc.cv_splits[.tcv.pbase; `h`input_size!(2;0)]}];
.tst.assert_throws["cv_splits rejects unknown option"; {.fc.cv_splits[.tcv.pbase; `h`bogus!(2;1)]}];

/ Series of length exactly test_size signals and names offending id
.tcv.msg_exact:@[{.fc.cv_splits[.tcv.pbase; `h`test_size`step_size!(2;10;2)];""};::;{x}];
.tst.assert["cv_splits length == test_size signals invalid_arg"; .tcv.msg_exact like "invalid_arg:*"];
.tst.assert["cv_splits length == test_size lists offending id b"; .tcv.msg_exact like "*b*"];

/ Both series too short lists both ids
.tcv.msg_both:@[{.fc.cv_splits[.tcv.pbase; `h`test_size`step_size!(2;12;2)];""};::;{x}];
.tst.assert["cv_splits both short lists a and b"; (.tcv.msg_both like "*a*") and .tcv.msg_both like "*b*"];

/ (test_size - h) not divisible by step_size signals
.tst.assert_throws["cv_splits rejects (test_size - h) mod step_size <> 0";
  {.fc.cv_splits[.tcv.pbase; `h`test_size`step_size!(2;7;2)]}];
.tst.assert_throws["cv_splits rejects test_size < h";
  {.fc.cv_splits[.tcv.pbase; `h`test_size`step_size!(4;2;1)]}];

/ step_size > h works (gapped windows)
.tcv.sp_gap:.fc.cv_splits[.tcv.pbase; `h`n_windows`step_size!(2;2;4)];
/ test_size = 2 + 4*1 = 6; a(n=12): train_end=6,10; b(n=10): train_end=4,8
.tst.assert_equal["cv_splits step_size > h train_end"; .tcv.sp_gap`train_end; 6 10 4 8];
.tst.assert_equal["cv_splits step_size > h test_end"; .tcv.sp_gap`test_end; 8 12 6 10];

/ Start-anchored initial: n=14, h=2, initial=5, step_size=3 -> lengths 5, 8, 11
.tcv.t14:([] id:14#`s0; ds:2020.01.01+til 14; y:1f+til 14);
.tcv.p14:.fc.panel[.tcv.t14;()!()];
.tcv.sp_init:.fc.cv_splits[.tcv.p14; `h`initial`step_size!(2;5;3)];
.tst.assert_equal["cv_splits initial=5 expanding train lengths";
  (.tcv.sp_init`train_end)-.tcv.sp_init`train_start; 5 8 11];
.tst.assert_equal["cv_splits initial=5 expanding train_start"; .tcv.sp_init`train_start; 0 0 0];
.tst.assert_equal["cv_splits initial=5 expanding test_start"; .tcv.sp_init`test_start; 5 8 11];
.tst.assert_equal["cv_splits initial=5 expanding test_end"; .tcv.sp_init`test_end; 7 10 13];
.tst.assert_equal["cv_splits initial=5 expanding cutoff_idx"; .tcv.sp_init`cutoff_idx; 4 7 10];

/ Start-anchored sliding: input_size=5 -> starts 0, 3, 6
.tcv.sp_init_sl:.fc.cv_splits[.tcv.p14; `h`initial`step_size`input_size!(2;5;3;5)];
.tst.assert_equal["cv_splits initial=5 sliding train_start"; .tcv.sp_init_sl`train_start; 0 3 6];
.tst.assert_equal["cv_splits initial=5 sliding train_end"; .tcv.sp_init_sl`train_end; 5 8 11];
.tst.assert_equal["cv_splits initial=5 sliding train lengths";
  (.tcv.sp_init_sl`train_end)-.tcv.sp_init_sl`train_start; 5 5 5];

/ initial combined with n_windows or test_size signals
.tst.assert_throws["cv_splits rejects initial with n_windows";
  {.fc.cv_splits[.tcv.p14; `h`initial`n_windows!(2;5;2)]}];
.tst.assert_throws["cv_splits rejects initial with test_size";
  {.fc.cv_splits[.tcv.p14; `h`initial`test_size!(2;5;6)]}];
.tst.assert_throws["cv_splits rejects initial < 1";
  {.fc.cv_splits[.tcv.p14; `h`initial!(2;0)]}];
.tst.assert_throws["cv_splits rejects initial + h > n";
  {.fc.cv_splits[.tcv.p14; `h`initial!(5;10)]}];

/ ---------------------------------------------------------------------------
/ 2. Refit scheduling and state forwarding (counting stub)
/ ---------------------------------------------------------------------------
.tcv.t18:([] id:18#`s0; ds:2020.01.01+til 18; y:1f+til 18);

/ Counting stub: fit records window training length as `fit_tag` (increments fit_cnt),
/ forward records (fit_tag, last y) and forecasts last(y) + 0.01*fit_tag + (1..h).
/ Because fit_tag changes only on refit windows while last(y) changes on every window,
/ we verify BOTH the exact fit count/windows AND carried state across windows!
.tcv._make_cnt_stub:{[]
  .tcv._fit_cnt:0;
  .tcv._fwd_cnt:0;
  .tcv._fit_lens:0#0;
  .tcv._fwd_tags:0#0;
  .fc.spec[`cnt_stub;
    {[ctx;o]
      .tcv._fit_cnt+:1;
      n:count ctx`y;
      .tcv._fit_lens,:n;
      `fit_tag`last`fitted!(n; last ctx`y; prev ctx`y)};
    {[f;h;fctx;lvl]
      enlist[`mean]!enlist (f`last)+(0.01*f`fit_tag)+1f+til h};
    `forward`intervals!(
      {[f;ctx;h;fctx;lvl]
        .tcv._fwd_cnt+:1;
        .tcv._fwd_tags,:f`fit_tag;
        `mean`fitted!((last ctx`y)+(0.01*f`fit_tag)+1f+til h; prev ctx`y)};
      `none)]
 };

/ 2a. refit:0b with 5 windows (h=2, step_size=2 -> test_size=10; train_ends: 8 10 12 14 16)
/ Fits ONCE at window 0 (len=8), calls forward 5 times, forecasts change across cutoffs
.tcv.m0:.tcv._make_cnt_stub[];
.tcv.cv_r0:.fc.cross_validation[enlist .tcv.m0; .tcv.t18; `h`n_windows`step_size`refit!(2;5;2;0b)];
.tst.assert_equal["refit:0b fits once"; .tcv._fit_cnt; 1];
.tst.assert_equal["refit:0b calls forward 5 times"; .tcv._fwd_cnt; 5];
.tst.assert_equal["refit:0b fit only on window 0 (len 8)"; .tcv._fit_lens; enlist 8];
.tst.assert_equal["refit:0b carries window-0 state to all 5 windows"; .tcv._fwd_tags; 8 8 8 8 8];
/ Expected forecasts for windows 0..4 (last y = 8, 10, 12, 14, 16; fit_tag = 8 -> +0.08):
.tcv.exp_r0:raze {x+0.08+1 2f} each 8 10 12 14 16f;
.tst.assert_approx["refit:0b forecasts change across cutoffs with carried state";
  .tcv.cv_r0`cnt_stub; .tcv.exp_r0; 1e-12];

/ refit:0 (integer 0) behaves identically to refit:0b
.tcv.m0i:.tcv._make_cnt_stub[];
.tcv.cv_r0i:.fc.cross_validation[enlist .tcv.m0i; .tcv.t18; `h`n_windows`step_size`refit!(2;5;2;0)];
.tst.assert_equal["refit:0 fits once"; .tcv._fit_cnt; 1];
.tst.assert_equal["refit:0 calls forward 5 times"; .tcv._fwd_cnt; 5];
.tst.assert_equal["refit:0 equals refit:0b"; .tcv.cv_r0i; .tcv.cv_r0];

/ 2b. refit:2 with 5 windows -> fits 3 times (windows 0, 2, 4 -> lens 8, 12, 16)
/ and calls forward 5 times with state tags 8, 8, 12, 12, 16!
.tcv.m2:.tcv._make_cnt_stub[];
.tcv.cv_r2:.fc.cross_validation[enlist .tcv.m2; .tcv.t18; `h`n_windows`step_size`refit!(2;5;2;2)];
.tst.assert_equal["refit:2 with 5 windows fits 3 times"; .tcv._fit_cnt; 3];
.tst.assert_equal["refit:2 with 5 windows calls forward 5 times"; .tcv._fwd_cnt; 5];
.tst.assert_equal["refit:2 fits at windows 0, 2, 4 (lens 8, 12, 16)"; .tcv._fit_lens; 8 12 16];
.tst.assert_equal["refit:2 carries state tags 8 8 12 12 16"; .tcv._fwd_tags; 8 8 12 12 16];
.tcv.exp_r2:raze {[ly;tg] ly+(0.01*tg)+1 2f}'[8 10 12 14 16f; 8 8 12 12 16f];
.tst.assert_approx["refit:2 forecasts match carried state per window";
  .tcv.cv_r2`cnt_stub; .tcv.exp_r2; 1e-12];

/ 2c. refit:1b fits every window (5 times) and never calls forward
.tcv.mt:.tcv._make_cnt_stub[];
.tcv.cv_rt:.fc.cross_validation[enlist .tcv.mt; .tcv.t18; `h`n_windows`step_size`refit!(2;5;2;1b)];
.tst.assert_equal["refit:1b fits 5 times"; .tcv._fit_cnt; 5];
.tst.assert_equal["refit:1b never calls forward"; .tcv._fwd_cnt; 0];
.tst.assert_equal["refit:1b fit lens all 5 windows"; .tcv._fit_lens; 8 10 12 14 16];

/ 2d. Model without forward rejected under refit:0b and refit:2, accepted under refit:1b
.tcv.m_nofwd:.fc.spec[`no_fwd;
  {[ctx;o] enlist[`last]!enlist last ctx`y};
  {[f;h;fctx;lvl] enlist[`mean]!enlist h#f`last};
  ()!()];
.tst.assert_throws["model without forward rejected under refit:0b";
  {.fc.cross_validation[enlist .tcv.m_nofwd; .tcv.t18; `h`n_windows`refit!(2;3;0b)]}];
.tst.assert_throws["model without forward rejected under refit:2";
  {.fc.cross_validation[enlist .tcv.m_nofwd; .tcv.t18; `h`n_windows`refit!(2;3;2)]}];
.tcv.cv_nf_ok:.fc.cross_validation[enlist .tcv.m_nofwd; .tcv.t18; `h`n_windows`refit!(2;2;1b)];
.tst.assert_equal["model without forward succeeds under refit:1b"; count .tcv.cv_nf_ok; 4];

/ Fallback without forward rejected under refit:0b
.tst.assert_throws["fallback without forward rejected under refit:0b";
  {.fc.cross_validation[enlist .fc.naive[()!()]; .tcv.t18; `h`n_windows`refit`fallback!(2;3;0b;.tcv.m_nofwd)]}];

/ Invalid refit values rejected
.tst.assert_throws["negative refit rejected";
  {.fc.cross_validation[enlist .fc.naive[()!()]; .tcv.t18; `h`n_windows`refit!(2;2;-1)]}];
.tst.assert_throws["float refit rejected";
  {.fc.cross_validation[enlist .fc.naive[()!()]; .tcv.t18; `h`n_windows`refit!(2;2;1.5)]}];

/ ---------------------------------------------------------------------------
/ 3. test_size with fitted:1b, start-anchored CV on ragged panel, exogenous, fallback
/ ---------------------------------------------------------------------------
/ test_size with fitted:1b recomputes n_windows cleanly
.tcv.res_ts:.fc.cross_validation[enlist .fc.naive[()!()]; .tcv.tbase; `h`test_size`step_size`fitted!(2;6;2;1b)];
.tst.assert_equal["test_size + fitted:1b cv row count (2 series * 3 win * h=2)"; count .tcv.res_ts`cv; 12];
.tst.assert_equal["test_size + fitted:1b cv_fitted_values matches";
  .fc.cv_fitted_values .tcv.res_ts; .tcv.res_ts`fitted];
/ Expected fitted rows: a(6+8+10=24) + b(4+6+8=18) = 42
.tst.assert_equal["test_size + fitted:1b fitted row count"; count .tcv.res_ts`fitted; 42];

/ Start-anchored initial in cross_validation on ragged panel (a has n=12 -> 3 windows; b has n=10 -> 2 windows)
.tcv.res_init:.fc.cross_validation[enlist .fc.naive[()!()]; .tcv.tbase; `h`initial`step_size`fitted!(2;4;3;1b)];
/ a(n=12): train_ends 4, 7, 10 (3 windows -> 6 cv rows, 4+7+10=21 fitted rows)
/ b(n=10): train_ends 4, 7 (2 windows -> 4 cv rows, 4+7=11 fitted rows)
.tst.assert_equal["start-anchored CV ragged row count"; count .tcv.res_init`cv; 10];
.tst.assert_equal["start-anchored CV ragged fitted row count"; count .tcv.res_init`fitted; 32];
.tst.assert_approx["start-anchored CV ragged Naive forecasts";
  (.tcv.res_init`cv)`naive; 4 4 7 7 10 10 106 106 112 112f; 1e-12];

/ Exogenous columns sliced per window into ctx`X and fctx`X
.tcv.texog:update x1:10f*y from .tcv.tbase;
.tcv.m_exog:.fc.spec[`ex_m;
  {[ctx;o] enlist[`ratio]!enlist (last ctx`y)%last ctx[`X;`x1]};
  {[f;h;fctx;lvl] enlist[`mean]!enlist (f`ratio)*fctx[`X;`x1]};
  `needs`forward`intervals!(
    enlist `x1;
    {[f;ctx;h;fctx;lvl] enlist[`mean]!enlist (f`ratio)*fctx[`X;`x1]};
    `none)];
.tcv.cv_ex:.fc.cross_validation[enlist .tcv.m_exog; .tcv.texog; `h`n_windows`step_size!(2;2;2)];
.tst.assert_approx["exogenous CV forecasts match actual y exactly";
  .tcv.cv_ex`ex_m; .tcv.cv_ex`y; 1e-12];
.tcv.cv_ex0:.fc.cross_validation[enlist .tcv.m_exog; .tcv.texog; `h`n_windows`step_size`refit!(2;2;2;0b)];
.tst.assert_approx["exogenous CV refit:0b forecasts match actual y";
  .tcv.cv_ex0`ex_m; .tcv.cv_ex0`y; 1e-12];
.tst.assert_throws["CV rejects missing required exogenous column";
  {.fc.cross_validation[enlist .tcv.m_exog; .tcv.tbase; `h`n_windows!(2;2)]}];

/ Fallback model in cross_validation (both refit:1b and refit:0b)
.tcv.m_boom:.fc.spec[`boom;
  {[ctx;o] if[`a~ctx`id; '"boom_a"]; `v`fitted!(999f;(count ctx`y)#999f)};
  {[f;h;fctx;lvl] enlist[`mean]!enlist h#f`v};
  `forward`intervals!(
    {[f;ctx;h;fctx;lvl] `mean`fitted!(h#f`v;(count ctx`y)#999f)};
    `none)];
.tcv.cv_fb1:.fc.cross_validation[enlist .tcv.m_boom; .tcv.tbase;
  `h`n_windows`step_size`fallback!(2;2;2;.fc.naive[()!()])];
.tst.assert_approx["CV fallback refit:1b replaces failing series a with Naive";
  .tcv.cv_fb1[`boom] where .tcv.cv_fb1[`id]=`a; 8 8 10 10f; 1e-12];
.tst.assert_approx["CV fallback refit:1b keeps primary on series b";
  .tcv.cv_fb1[`boom] where .tcv.cv_fb1[`id]=`b; 999 999 999 999f; 1e-12];

.tcv.cv_fb0:.fc.cross_validation[enlist .tcv.m_boom; .tcv.tbase;
  `h`n_windows`step_size`refit`fallback!(2;2;2;0b;.fc.naive[()!()])];
.tst.assert_approx["CV fallback refit:0b replaces failing series a with Naive";
  .tcv.cv_fb0[`boom] where .tcv.cv_fb0[`id]=`a; 8 8 10 10f; 1e-12];
.tst.assert_approx["CV fallback refit:0b keeps primary on series b";
  .tcv.cv_fb0[`boom] where .tcv.cv_fb0[`id]=`b; 999 999 999 999f; 1e-12];

/ Global panel model (panel_fit/panel_predict) fits once per window across panel
.tcv._gfits:0;
.tcv.m_glob:.fc.spec[`glob_cv;
  {[ctx;o] enlist[`last]!enlist last ctx`y};
  {[f;h;fctx;lvl] enlist[`mean]!enlist h#f`last};
  `panel_fit`panel_predict`intervals!(
    {[p;o]
      .tcv._gfits+:1;
      Y:p`Y; stv:p`start; nv:p`n; env:stv+nv-1; ni:count p`ids;
      lv:{[Y;e;i] Y[e;i]}[Y]'[env;til ni];
      coef:avg raze {[Y;s;n;i] 1_deltas Y[s+til n;i]}[Y]'[stv;nv;til ni];
      `ids`n`coef`last!(p`ids; nv; coef; lv)};
    {[st;h;fctx;lvl]
      mm:{[lv;c;s] lv+c*s}[st`last;st`coef] each 1f+til h;
      `mean`lo`hi!(mm;();())};
    `none)];
.tcv.cv_g:.fc.cross_validation[enlist .tcv.m_glob; .tcv.tbase; `h`n_windows`step_size!(2;3;2)];
.tst.assert_equal["global panel_fit called once per window (3 windows)"; .tcv._gfits; 3];
.tst.assert_equal["global panel_fit CV row count"; count .tcv.cv_g; 12];

/ Custom column names and integer timestamps propagate cleanly
.tcv.tcust:([] uid:(8#`u1),(8#`u2); ts:(til 8),(til 8); val:(1f+til 8),(10f+til 8));
.tcv.res_cust:.fc.cross_validation[.fc.naive[()!()]; .tcv.tcust;
  `id_col`time_col`target_col`h`n_windows`fitted!(`uid;`ts;`val;2;2;1b)];
.tst.assert_equal["custom col names in CV table"; cols .tcv.res_cust`cv; `uid`ts`cutoff`val`naive];
.tst.assert_equal["custom col names in CV fitted table"; cols .tcv.res_cust`fitted; `uid`ts`cutoff`val`naive];

/ .fc.cv_fitted_values validation and intervals-without-level guard
.tst.assert_throws["cv_fitted_values rejects non-dict"; {.fc.cv_fitted_values 42}];
.tst.assert_throws["cv_fitted_values rejects dict missing fitted"; {.fc.cv_fitted_values (enlist `cv)!enlist ()}];
.tst.assert_throws["CV rejects intervals without level";
  {.fc.cross_validation[enlist .fc.naive[()!()]; .tcv.tbase;
    `h`n_windows`intervals!(2;2;`n_windows`h!(2;2))]}];
.tst.assert_throws["CV rejects level on model without intervals";
  {.fc.cross_validation[enlist .tcv.m_nofwd; .tcv.tbase; `h`n_windows`level!(2;2;80 95)]}];
.tst.assert_throws["CV rejects unknown option";
  {.fc.cross_validation[enlist .fc.naive[()!()]; .tcv.tbase; `h`bogus!(2;1)]}];

/ ---------------------------------------------------------------------------
/ Phase 3 edge cases: predict/forward failure triggers fallback; bad predict shape
/ ---------------------------------------------------------------------------
.tcv.m_pboom:.fc.spec[`pboom;
  {[ctx;o] enlist[`v]!enlist last ctx`y};
  {[f;h;fctx;lvl] '"predict_boom"};
  `forward`intervals!({[f;ctx;h;fctx;lvl] '"forward_boom"}; `none)];
.tcv.cv_pfb:.fc.cross_validation[enlist .tcv.m_pboom; .tcv.tbase;
  `h`n_windows`step_size`fallback!(2; 2; 2; .fc.naive[()!()])];
.tst.assert_approx["CV refit:1b predict failure falls back to naive";
  .tcv.cv_pfb[`pboom] where .tcv.cv_pfb[`id]=`a; 8 8 10 10f; 1e-12];
.tcv.cv_ffb:.fc.cross_validation[enlist .tcv.m_pboom; .tcv.tbase;
  `h`n_windows`step_size`refit`fallback!(2; 2; 2; 0b; .fc.naive[()!()])];
.tst.assert_approx["CV refit:0b forward failure falls back to naive";
  .tcv.cv_ffb[`pboom] where .tcv.cv_ffb[`id]=`a; 8 8 10 10f; 1e-12];

.tcv.m_badlen:.fc.spec[`badlen;
  {[ctx;o] enlist[`v]!enlist last ctx`y};
  {[f;h;fctx;lvl] enlist[`mean]!enlist (h+1)#f`v};
  ()!()];
.tst.assert_throws["CV rejects per-series predict returning wrong mean length";
  {.fc.cross_validation[enlist .tcv.m_badlen; .tcv.tbase; `h`n_windows!(2; 2)]}];
