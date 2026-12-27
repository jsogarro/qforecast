/ Unit tests and blocker guards for Wave C3 (model contract, registry, driver)

-1 "\nunit: registry, _ema_panel, contract stubs, panel state, driver edge cases";

/ ---------------------------------------------------------------------------
/ 1. Capability registry: .fc.has, .fc.need, .fc.register
/ ---------------------------------------------------------------------------
.tst.assert_equal["has empty generic list returns 1b"; .fc.has (); 1b];
.tst.assert_equal["has empty symbol list returns 1b"; .fc.has 0#`; 1b];
.tst.assert_equal["has existing atom returns 1b"; .fc.has `.fc.validate; 1b];
.tst.assert_equal["has existing list returns 1b"; .fc.has `.fc.validate`.fc.panel; 1b];
.tst.assert_equal["has missing atom returns 0b"; .fc.has `.no_such_ns.fn; 0b];
.tst.assert_equal["has mixed existing and missing returns 0b";
  .fc.has `.fc.validate`.no_such_ns.fn; 0b];
.tst.assert_throws["has rejects non-symbol"; {.fc.has 1 2}];

.tst.assert_equal["need satisfied returns 1b"; .fc.need[`.fc.validate; "unit test"]; 1b];
.tst.assert_equal["need empty returns 1b"; .fc.need[0#`; "unit test"]; 1b];
.tm.need_pmd:@[{.fc.need[`.pmd.auto_arima; "qforecast.sf.auto_arima"];""};::;{x}];
.tst.assert_equal["need missing .pmd formats package hint";
  .tm.need_pmd; "qforecast.sf.auto_arima needs: .pmd.auto_arima (load qforecast.pmd)"];
.tm.need_ql:@[{.fc.need[`.ql.linear.lasso; "MFLES changepoints"];""};::;{x}];
.tst.assert_equal["need missing .ql formats qlearn hint";
  .tm.need_ql; "MFLES changepoints needs: .ql.linear.lasso (load qlearn)"];
.tm.need_qs:@[{.fc.need[`.ts.ets_filter; "qforecast.sf.auto_ets"];""};::;{x}];
.tst.assert_equal["need missing .ts formats qstats hint";
  .tm.need_qs; "qforecast.sf.auto_ets needs: .ts.ets_filter (load qstats)"];
.tst.assert_throws["need rejects non-string why"; {.fc.need[`.fc.validate; 123]}];

/ .fc.register: available constructor vs missing-dependency stub + late load
.tm._ctor_ok:{[o] `tag`o!(`real;o)};
.tst.assert_equal["register with satisfied needs returns 1b";
  .fc.register[`tm;`reg_ok;`.fc.validate;.tm._ctor_ok]; 1b];
.tst.assert_equal["registered available ctor invokes real function";
  .tm.reg_ok[()!()]; `tag`o!(`real;()!())];

.tst.assert_equal["register with missing needs returns 0b";
  .fc.register[`tm;`reg_stub;`.pmd.no_such_fn;.tm._ctor_ok]; 0b];
.tm.stub_msg:@[{.tm.reg_stub[()!()];""};::;{x}];
.tst.assert_equal["registered stub signals exact missing message";
  .tm.stub_msg; "qforecast.tm.reg_stub needs: .pmd.no_such_fn (load qforecast.pmd)"];

/ Late load: once dependency exists, re-registering binds real ctor
.tm._late_dep:{x};
.tst.assert_equal["register initially missing .tm._late_missing returns 0b";
  .fc.register[`tm;`reg_late;`.tm._late_missing;.tm._ctor_ok]; 0b];
.tm._late_missing:{x};
.tst.assert_equal["re-register after late load returns 1b";
  .fc.register[`tm;`reg_late;`.tm._late_missing;.tm._ctor_ok]; 1b];
.tst.assert_equal["re-registered ctor now runs";
  .tm.reg_late[(enlist `a)!enlist 1]; `tag`o!(`real;(enlist `a)!enlist 1)];

.tst.assert_throws["register rejects non-symbol pkg"; {.fc.register["sf";`a;0#`;.tm._ctor_ok]}];
.tst.assert_throws["register rejects non-symbol name"; {.fc.register[`tm;"a";0#`;.tm._ctor_ok]}];
.tst.assert_throws["register rejects non-callable ctor"; {.fc.register[`tm;`bad;0#`;42]}];
.fc._registry:(`.tm.reg_ok`.tm.reg_stub`.tm.reg_late) _ .fc._registry;
![`.tm; (); 0b; `reg_ok`reg_stub`reg_late inter key `.tm];
.tst.assert["register tests do not pollute .fc._registry with .tm.reg_*";
  not any `.tm.reg_ok`.tm.reg_stub`.tm.reg_late in key .fc._registry];

/ ---------------------------------------------------------------------------
/ 2. Blocker guard: test_panel_ema_ragged
/ ---------------------------------------------------------------------------
.tm._test_panel_ema_ragged:{[]
  / 4 ragged series with leading padding, trailing padding, single point, full span
  t:([]
    id:`s0`s0`s0`s0`s0`s0, `s1`s1`s1`s1, `s2`s2`s2, enlist `s3;
    ds:2020.01.01 2020.01.02 2020.01.03 2020.01.04 2020.01.05 2020.01.06,
       2020.01.03 2020.01.04 2020.01.05 2020.01.06,
       2020.01.01 2020.01.02 2020.01.03,
       enlist 2020.01.04;
    y:10 12 15 11 18 20f, 5 8 6 9f, 100 110 105f, enlist 42f);
  p:.fc.panel[t;()!()];
  nt:count p`ds; ni:count p`ids;

  {[p;nt;ni;a]
    em:.fc._ema_panel[a;p];
    lbl:"test_panel_ema_ragged a=",string a;
    .tst.assert_equal[lbl," row count"; count em; nt];
    .tst.assert[lbl," each row float N-vec"; all {(9h=type x) and y=count x}[;ni] each em];
    {[p;em;nt;a;lbl;i]
      st:p[`start][i]; nv:p[`n][i];
      y_unpad:p[`Y][st+til nv;i];
      exp_col:@[nt#0n;st+til nv;:;ema[a;y_unpad]];
      .tst.assert_approx[lbl," series ",string p[`ids][i]; em[;i]; exp_col; 1e-14];
     }[p;em;nt;a;lbl] each til ni;
   }[p;nt;ni] each 0.3 0.5 1.0;

  / Observed leading null and all-null series: never call raw ema on null-led vector
  tn:([]
    id:`a`a`a`a, `b`b`b;
    ds:2020.01.01 2020.01.02 2020.01.03 2020.01.04, 2020.01.02 2020.01.03 2020.01.04;
    y:0n 2 3 4f, 0n 0n 0nf);
  pn:.fc.panel[tn;()!()];
  emn:.fc._ema_panel[0.3;pn];
  .tst.assert_approx["test_panel_ema_ragged leading-null series";
    emn[;0]; 0n,ema[0.3;2 3 4f]; 1e-14];
  .tst.assert_approx["test_panel_ema_ragged all-null series";
    emn[;1]; 0n 0n 0n 0nf; 1e-14];

  .tst.assert_throws["test_panel_ema_ragged rejects alpha < 0"; {[p;u] .fc._ema_panel[-0.1;p]}[p]];
  .tst.assert_throws["test_panel_ema_ragged rejects alpha > 1"; {[p;u] .fc._ema_panel[1.5;p]}[p]];
  .tst.assert_throws["test_panel_ema_ragged rejects bad panel"; {.fc._ema_panel[0.3;()!()]}];
 };
.tm._test_panel_ema_ragged[];

/ ---------------------------------------------------------------------------
/ 3. Blocker guard: test_contract_stubs
/    Exercises every optional key of the model spec contract:
/    (a) ctx`ds`X and fctx`ds`X with `needs`
/    (b) `forward` with a fit counter
/    (c) calibration state `cs` stored at fit time and read in predict
/    (d) `panel_fit` / `panel_predict` with `fitted`
/ ---------------------------------------------------------------------------
.tm._test_contract_stubs:{[]
  t:([]
    id:`a`a`a`a`a, `b`b`b`b;
    ds:2020.01.01 2020.01.02 2020.01.03 2020.01.04 2020.01.05,
       2020.01.02 2020.01.03 2020.01.04 2020.01.05;
    y:10 12 14 16 18f, 100 105 110 115f;
    cap:20 22 24 26 28f, 200 205 210 215f);
  xfut:([]
    id:`a`a`a, `b`b`b;
    ds:2020.01.06 2020.01.07 2020.01.08, 2020.01.06 2020.01.07 2020.01.08;
    cap:30 32 34f, 220 225 230f);

  / (a) Stub reading ctx`ds and context column `cap` + future fctx`ds and fctx`X`cap
  m_ctx:.fc.spec[`ctx_stub;
    {[ctx;o]
      / offset = avg(cap - y), last_ds = last ctx`ds
      `offset`last_ds`fitted!(avg (ctx[`X;`cap])-ctx`y; last ctx`ds; ctx[`X;`cap]-avg (ctx[`X;`cap])-ctx`y)};
    {[f;h;fctx;lvl]
      / predict = fctx`X`cap - offset + 0.01 * day_diff_from_last_ds
      dt:`float$(fctx`ds)-f`last_ds;
      enlist[`mean]!enlist ((fctx[`X;`cap])-f`offset)+0.01*dt};
    `needs`intervals!(enlist `cap; `none)];

  fs_ctx:.fc.fit[enlist m_ctx;t;()!()];
  pr_ctx:.fc.predict[fs_ctx;3;(enlist `X)!enlist xfut];
  fc_ctx:.fc.forecast[enlist m_ctx;t;3;(enlist `X)!enlist xfut];
  / For series a: offset=10, cap_fut=30 32 34, dt=1 2 3 -> 20.01 22.02 24.03
  / For series b: offset=100, cap_fut=220 225 230, dt=1 2 3 -> 120.01 125.02 130.03
  exp_ctx:20.01 22.02 24.03 120.01 125.02 130.03;
  .tst.assert_approx["test_contract_stubs ctx_stub predict"; pr_ctx`ctx_stub; exp_ctx; 1e-12];
  .tst.assert_approx["test_contract_stubs ctx_stub forecast"; fc_ctx`ctx_stub; exp_ctx; 1e-12];

  / (b) Stub implementing `forward` and counting fits
  .tm._fit_cnt:0;
  .tm._fwd_cnt:0;
  m_fwd:.fc.spec[`fwd_stub;
    {[ctx;o]
      .tm._fit_cnt+:1;
      d:avg 1_deltas ctx`y;
      `drift`last`fitted!(d; last ctx`y; (0n,(-1_ctx`y)+d))};
    {[f;h;fctx;lvl]
      enlist[`mean]!enlist (f`last)+(f`drift)*1f+til h};
    `forward`intervals!(
      {[f;ctx;h;fctx;lvl]
        .tm._fwd_cnt+:1;
        enlist[`mean]!enlist (last ctx`y)+(f`drift)*1f+til h};
      `none)];

  fs_fwd:.fc.fit[enlist m_fwd;t;()!()];
  .tst.assert_equal["test_contract_stubs forward_stub fit count after fit"; .tm._fit_cnt; 2];
  pr_fwd:.fc.predict[fs_fwd;2;()!()];
  .tst.assert_equal["test_contract_stubs forward_stub predict does not refit"; .tm._fit_cnt; 2];
  .tst.assert_approx["test_contract_stubs forward_stub predict values";
    pr_fwd`fwd_stub; 20 22 120 125f; 1e-12];
  / Apply forward to new history for series a (last=50) without refitting
  f_a:fs_fwd[`fitted][0;0];
  new_ctx:`y`ds`X`id!(46 48 50f; 2020.01.06 2020.01.07 2020.01.08; (0#`)!(); `a);
  new_fctx:`ds`X!(2020.01.09 2020.01.10; (0#`)!());
  fwd_res:m_fwd[`forward][f_a;new_ctx;2;new_fctx;0#0f];
  .tst.assert_equal["test_contract_stubs forward_stub fit count unchanged after forward"; .tm._fit_cnt; 2];
  .tst.assert_equal["test_contract_stubs forward_stub forward count incremented"; .tm._fwd_cnt; 1];
  .tst.assert_approx["test_contract_stubs forward_stub forward mean"; fwd_res`mean; 52 54f; 1e-12];

  / (c) Stub storing calibration state `cs` at fit time and reading it in predict without history
  m_cs:.fc.spec[`cs_stub;
    {[ctx;o]
      y:ctx`y;
      / store absolute one-step diffs as calibration scores under `cs
      scores:abs 1_deltas y;
      `last`cs`fitted!(last y; scores; prev y)};
    {[f;h;fctx;lvl]
      mn:h#f`last;
      if[0=count lvl; :enlist[`mean]!enlist mn];
      q:{[cs;l] (max cs)*l%100f}[f`cs] each lvl;
      lo:{[mn;qv] mn-qv}[mn] each q;
      hi:{[mn;qv] mn+qv}[mn] each q;
      `mean`lo`hi!(mn;lo;hi)};
    (enlist `intervals)!enlist `conformal];

  fs_cs:.fc.fit[enlist m_cs;t;()!()];
  .tst.assert["test_contract_stubs cs_stub stores cs in fitted dict";
    `cs in key fs_cs[`fitted][0;0]];
  pr_cs:.fc.predict[fs_cs;2;(enlist `level)!enlist 80 95];
  fc_cs:.fc.forecast[enlist m_cs;t;2;(enlist `level)!enlist 80 95];
  / Series a: last=18, max cs=2 -> lo_80=16.4, hi_95=19.9; Series b: last=115, max cs=5 -> lo_80=111, hi_95=119.75
  .tst.assert_approx["test_contract_stubs cs_stub predict lo_80"; pr_cs`cs_stub_lo_80; 16.4 16.4 111 111f; 1e-12];
  .tst.assert_approx["test_contract_stubs cs_stub predict hi_95"; pr_cs`cs_stub_hi_95; 19.9 19.9 119.75 119.75f; 1e-12];
  .tst.assert_equal["test_contract_stubs cs_stub forecast equals predict"; fc_cs; pr_cs];

  / (d) Stub with panel_fit / panel_predict and fitted
  m_pan:.fc.spec[`pan_stub;
    {[ctx;o] `last`fitted!(last ctx`y; prev ctx`y)};
    {[f;h;fctx;lvl] enlist[`mean]!enlist h#f`last};
    `panel_fit`panel_predict`fitted`intervals!(
      {[p;o]
        Y:p`Y; stv:p`start; nv:p`n; env:stv+nv-1; ni:count p`ids; nt:count p`ds;
        lv:{[Y;e;i] Y[e;i]}[Y]'[env;til ni];
        sh:(enlist ni#0n),-1_Y;
        fm:{[stv;env;t;r] ?[(t>stv) and t<=env; r; 0n]}[stv;env]'[til nt;sh];
        `ids`n`last`fitted!(p`ids; nv; lv; fm)};
      {[st;h;fctx;lvl]
        mm:h#enlist st`last;
        if[0=count lvl; :`mean`lo`hi!(mm;();())];
        lo:{[mm;l] mm-(l%100f)}[mm] each lvl;
        hi:{[mm;l] mm+(l%100f)}[mm] each lvl;
        `mean`lo`hi!(mm;lo;hi)};
      {[st;lvl]
        fm:st`fitted;
        if[0=count lvl; :enlist[`fitted]!enlist fm];
        `fitted`lo`hi!(fm; {[fm;l] fm-(l%100f)}[fm] each lvl; {[fm;l] fm+(l%100f)}[fm] each lvl)};
      `analytic)];

  fs_pan:.fc.fit[enlist m_pan;t;()!()];
  pr_pan:.fc.predict[fs_pan;2;(enlist `level)!enlist 80 95];
  fc_pan:.fc.forecast[enlist m_pan;t;2;`level`fitted!(80 95;1b)];
  .tst.assert_approx["test_contract_stubs panel_stub mean"; pr_pan`pan_stub; 18 18 115 115f; 1e-12];
  .tst.assert_approx["test_contract_stubs panel_stub lo_80"; pr_pan`pan_stub_lo_80; 17.2 17.2 114.2 114.2f; 1e-12];
  .tst.assert_equal["test_contract_stubs panel_stub forecast equals predict"; fc_pan`forecast; pr_pan];
  .tst.assert_approx["test_contract_stubs panel_stub fitted_values";
    (.fc.fitted_values fs_pan)`pan_stub; 0n 10 12 14 16 0n 100 105 110f; 1e-12];
 };
.tm._test_contract_stubs[];

/ ---------------------------------------------------------------------------
/ 4. Blocker guard: test_contract_panel_state
/    Stateful global stub, unequal lengths 7 and 4, horizons h=3 and h=9.
/ ---------------------------------------------------------------------------
.tm._test_contract_panel_state:{[]
  / Series a: length 7 (1..7, step +1); Series b: length 4 (20, 23, 26, 29, step +3)
  / Shared coefficient = pooled mean step diff = (6*1 + 3*3) / 9 = 15/9 = 5/3
  t:([]
    id:`a`a`a`a`a`a`a, `b`b`b`b;
    ds:2020.01.01 2020.01.02 2020.01.03 2020.01.04 2020.01.05 2020.01.06 2020.01.07,
       2020.01.04 2020.01.05 2020.01.06 2020.01.07;
    y:1 2 3 4 5 6 7f, 20 23 26 29f);

  .tm._pstate_fits:0;
  m_glob:.fc.spec[`global_stub;
    {[ctx;o] enlist[`last]!enlist last ctx`y};
    {[f;h;fctx;lvl] enlist[`mean]!enlist h#f`last};
    `panel_fit`panel_predict`intervals!(
      {[p;o]
        .tm._pstate_fits+:1;
        Y:p`Y; stv:p`start; nv:p`n; env:stv+nv-1; ni:count p`ids; nt:count p`ds;
        lv:{[Y;e;i] Y[e;i]}[Y]'[env;til ni];
        diffs:raze {[Y;s;n;i] 1_deltas Y[s+til n;i]}[Y]'[stv;nv;til ni];
        coef:avg diffs;
        sh:(enlist ni#0n),-1_Y;
        fm:{[stv;env;c;t;r] ?[(t>stv) and t<=env; r+c; 0n]}[stv;env;coef]'[til nt;sh];
        `ids`n`coef`last`fitted!(p`ids; nv; coef; lv; fm)};
      {[st;h;fctx;lvl]
        steps:1f+til h;
        mm:{[lv;c;s] lv+c*s}[st`last;st`coef] each steps;
        if[0=count lvl; :`mean`lo`hi!(mm;();())];
        lo:{[mm;steps;l] {[r;s;w] r-w*s}[;;l%100f]'[mm;steps]}[mm;steps] each lvl;
        hi:{[mm;steps;l] {[r;s;w] r+w*s}[;;l%100f]'[mm;steps]}[mm;steps] each lvl;
        `mean`lo`hi!(mm;lo;hi)};
      `analytic)];

  fs:.fc.fit[enlist m_glob;t;()!()];
  .tst.assert_equal["test_contract_panel_state panel_fit called once"; .tm._pstate_fits; 1];

  / Inspect raw panel_predict output shapes directly at h=3 and h=9 (never training shape 7x2)
  st:fs[`fitted] 0;
  fctx3:`ds`X!(flip (2020.01.08+til 3; 2020.01.08+til 3); (0#`)!());
  raw3:m_glob[`panel_predict][st;3;fctx3;80 95f];
  .tst.assert_equal["test_contract_panel_state raw h=3 mean rows"; count raw3`mean; 3];
  .tst.assert["test_contract_panel_state raw h=3 mean cols = 2"; all 2=count each raw3`mean];
  .tst.assert_equal["test_contract_panel_state raw h=3 lo count"; count raw3`lo; 2];
  .tst.assert["test_contract_panel_state raw h=3 lo shapes 3x2";
    all {(3=count x) and all 2=count each x} each raw3`lo];

  fctx9:`ds`X!(flip (2020.01.08+til 9; 2020.01.08+til 9); (0#`)!());
  raw9:m_glob[`panel_predict][st;9;fctx9;80 95f];
  .tst.assert_equal["test_contract_panel_state raw h=9 mean rows"; count raw9`mean; 9];
  .tst.assert["test_contract_panel_state raw h=9 mean cols = 2"; all 2=count each raw9`mean];
  .tst.assert["test_contract_panel_state raw h=9 hi shapes 9x2";
    all {(9=count x) and all 2=count each x} each raw9`hi];

  / Reuse the same fitted state through .fc.predict at h=3 and h=9 without refitting
  pr3:.fc.predict[fs;3;(enlist `level)!enlist 80 95];
  pr9:.fc.predict[fs;9;(enlist `level)!enlist 80 95];
  .tst.assert_equal["test_contract_panel_state no refit on predict"; .tm._pstate_fits; 1];
  .tst.assert_equal["test_contract_panel_state pr3 row count"; count pr3; 6];
  .tst.assert_equal["test_contract_panel_state pr9 row count"; count pr9; 18];
  coef:15f%9f;
  .tst.assert_approx["test_contract_panel_state pr3 values";
    pr3`global_stub; (7f+coef*1 2 3f), (29f+coef*1 2 3f); 1e-12];
  .tst.assert_approx["test_contract_panel_state pr9 values";
    pr9`global_stub; (7f+coef*1f+til 9), (29f+coef*1f+til 9); 1e-12];
  .tst.assert_approx["test_contract_panel_state pr3 lo_80";
    pr3`global_stub_lo_80; (7f+(coef-0.8)*1 2 3f), (29f+(coef-0.8)*1 2 3f); 1e-12];
 };
.tm._test_contract_panel_state[];

/ ---------------------------------------------------------------------------
/ 5. Model spec, fallback, exogenous, intervals, and driver validation tests
/ ---------------------------------------------------------------------------
.tm.tbase:([]
  id:`a`a`a`a`a`b`b`b`b`b;
  ds:(2020.01.01+til 5),2020.01.01+til 5;
  y:1 2 3 4 5f, 10 12 14 16 18f);

/ Unknown model key (via .fc.spec and via manual dict)
.tst.assert_throws["spec rejects unknown option key";
  {.fc.spec[`m;{[c;o] ()!()};{[f;h;fc;l] enlist[`mean]!enlist h#0f};(enlist `bogus)!enlist 1]}];
.tst.assert_throws["spec rejects panel_fit without panel_predict";
  {.fc.spec[`m;{[c;o] ()!()};{[f;h;fc;l] enlist[`mean]!enlist h#0f};(enlist `panel_fit)!enlist {[p;o] ()!()}]}];
.tst.assert_throws["spec rejects invalid intervals value";
  {.fc.spec[`m;{[c;o] ()!()};{[f;h;fc;l] enlist[`mean]!enlist h#0f};(enlist `intervals)!enlist `bogus]}];
.tst.assert_throws["spec rejects reserved alias id";
  {.fc.spec[`m;{[c;o] ()!()};{[f;h;fc;l] enlist[`mean]!enlist h#0f};(enlist `alias)!enlist `id]}];

.tm.bad_spec:`name`alias`fit`predict`opts`bogus!(`m;`m;{[c;o] ()!()};{[f;h;fc;l] enlist[`mean]!enlist h#0f};()!();1);
.tst.assert_throws["fit rejects manual model dict with unknown key";
  {.fc.fit[enlist .tm.bad_spec;.tm.tbase;()!()]}];
.tst.assert_throws["forecast rejects manual model dict with unknown key";
  {.fc.forecast[enlist .tm.bad_spec;.tm.tbase;2;()!()]}];

/ Default aliases and constructor validation
.tst.assert_equal["naive default alias is `naive"; (.fc.naive[()!()])`alias; `naive];
.tst.assert_equal["seasonal_naive default alias is `seasonal_naive";
  (.fc.seasonal_naive[(enlist `season_length)!enlist 4])`alias; `seasonal_naive];
.tst.assert_throws["naive rejects unknown option"; {.fc.naive[(enlist `bogus)!enlist 1]}];
.tst.assert_throws["seasonal_naive rejects missing season_length"; {.fc.seasonal_naive[()!()]}];
.tst.assert_throws["seasonal_naive rejects season_length 0";
  {.fc.seasonal_naive[(enlist `season_length)!enlist 0]}];
.tst.assert_throws["seasonal_naive rejects negative season_length";
  {.fc.seasonal_naive[(enlist `season_length)!enlist -3]}];

/ Model that signals on fit: without fallback vs with fallback (fit+predict and forecast)
.tm.m_fail:.fc.spec[`boom;
  {[ctx;o] '"fit_exploded"};
  {[f;h;fc;l] enlist[`mean]!enlist h#0f};
  ()!()];
.tst.assert_equal["failing model without fallback propagates signal on fit";
  @[{.fc.fit[enlist .tm.m_fail;.tm.tbase;()!()];""};::;{x}]; "fit_exploded"];
.tst.assert_equal["failing model without fallback propagates signal on forecast";
  @[{.fc.forecast[enlist .tm.m_fail;.tm.tbase;2;()!()];""};::;{x}]; "fit_exploded"];

.tm.fs_fb:.fc.fit[enlist .tm.m_fail;.tm.tbase;(enlist `fallback)!enlist .fc.naive[()!()]];
.tm.pr_fb:.fc.predict[.tm.fs_fb;2;()!()];
.tst.assert_equal["fallback preserves primary alias on predict"; cols .tm.pr_fb; `id`ds`boom];
.tst.assert_approx["fallback produces Naive values on predict"; .tm.pr_fb`boom; 5 5 18 18f; 1e-12];
.tm.fc_fb:.fc.forecast[enlist .tm.m_fail;.tm.tbase;2;`fallback`fitted!(.fc.naive[()!()];1b)];
.tst.assert_approx["fallback forecast matches fit+predict"; .tm.fc_fb[`forecast]`boom; 5 5 18 18f; 1e-12];
.tst.assert_approx["fallback fitted values match Naive"; .tm.fc_fb[`fitted]`boom; 0n 1 2 3 4 0n 10 12 14 16f; 1e-12];

/ Selective fallback: only failing series falls back while succeeding series keeps primary model
.tm.m_part_fail:.fc.spec[`sel;
  {[ctx;o] if[`a~ctx`id; '"only_a_fails"]; `val`fitted!(999f; (count ctx`y)#999f)};
  {[f;h;fc;l] enlist[`mean]!enlist h#f`val};
  ()!()];
.tm.fc_sel:.fc.forecast[enlist .tm.m_part_fail;.tm.tbase;2;(enlist `fallback)!enlist .fc.naive[()!()]];
.tst.assert_approx["selective fallback only replaces failing series";
  .tm.fc_sel`sel; 5 5 999 999f; 1e-12];

/ Duplicate alias
.tst.assert_throws["fit rejects duplicate model alias";
  {.fc.fit[(.fc.naive[()!()]; .fc.naive[()!()]);.tm.tbase;()!()]}];
.tst.assert_throws["forecast rejects duplicate model alias";
  {.fc.forecast[(.fc.naive[()!()]; .fc.seasonal_naive[`season_length`alias!(2;`naive)]);.tm.tbase;2;()!()]}];

/ h < 1 and bad h
.tm.fs_ok:.fc.fit[enlist .fc.naive[()!()];.tm.tbase;()!()];
.tst.assert_throws["predict rejects h = 0"; {.fc.predict[.tm.fs_ok;0;()!()]}];
.tst.assert_throws["predict rejects negative h"; {.fc.predict[.tm.fs_ok;-2;()!()]}];
.tst.assert_throws["predict rejects float h"; {.fc.predict[.tm.fs_ok;1.5;()!()]}];
.tst.assert_throws["forecast rejects h = 0"; {.fc.forecast[enlist .fc.naive[()!()];.tm.tbase;0;()!()]}];
.tst.assert_throws["forecast rejects negative h"; {.fc.forecast[enlist .fc.naive[()!()];.tm.tbase;-1;()!()]}];

/ Exogenous column required (`needs`) but absent
.tm.m_exog:.fc.spec[`need_x;
  {[ctx;o] enlist[`last]!enlist last ctx[`X;`x1]};
  {[f;h;fctx;lvl] enlist[`mean]!enlist fctx[`X;`x1]};
  (enlist `needs)!enlist enlist `x1];
.tst.assert_throws["fit rejects missing required exogenous column in t";
  {.fc.fit[enlist .tm.m_exog;.tm.tbase;()!()]}];
.tst.assert_throws["forecast rejects missing required exogenous column in t";
  {.fc.forecast[enlist .tm.m_exog;.tm.tbase;2;()!()]}];

.tm.texog:update x1:10f*y from .tm.tbase;
.tm.fs_exog:.fc.fit[enlist .tm.m_exog;.tm.texog;()!()];
.tst.assert_throws["predict rejects missing X when model has needs";
  {.fc.predict[.tm.fs_exog;2;()!()]}];
.tst.assert_throws["predict rejects X missing required column";
  {.fc.predict[.tm.fs_exog;2;(enlist `X)!enlist ([] id:`a`a`b`b; ds:2020.01.06 2020.01.07 2020.01.06 2020.01.07; z:1 2 3 4f)]}];
.tst.assert_throws["predict rejects X missing future timestamps";
  {.fc.predict[.tm.fs_exog;2;(enlist `X)!enlist ([] id:`a`b; ds:2020.01.06 2020.01.06; x1:1 2f)]}];

/ .fc.predict rejects `intervals` key (calibration belongs to fit)
.tst.assert_throws["predict rejects intervals option";
  {.fc.predict[.tm.fs_ok;2;(enlist `intervals)!enlist `n_windows`h!(2;2)]}];

/ Level requested on model with neither analytic intervals nor stored `cs` signals
.tm.m_noint:.fc.spec[`no_int;
  {[ctx;o] enlist[`last]!enlist last ctx`y};
  {[f;h;fc;l] enlist[`mean]!enlist h#f`last};
  (enlist `intervals)!enlist `none];
.tm.fs_noint:.fc.fit[enlist .tm.m_noint;.tm.tbase;()!()];
.tst.assert_throws["predict with level on no-interval model without cs signals";
  {.fc.predict[.tm.fs_noint;2;(enlist `level)!enlist 80 95]}];
.tst.assert_throws["forecast with level on no-interval model without cs signals";
  {.fc.forecast[enlist .tm.m_noint;.tm.tbase;2;(enlist `level)!enlist 80 95]}];

/ Invalid levels
.tst.assert_throws["predict rejects level <= 0"; {.fc.predict[.tm.fs_ok;2;(enlist `level)!enlist 0 80]}];
.tst.assert_throws["predict rejects level >= 100"; {.fc.predict[.tm.fs_ok;2;(enlist `level)!enlist 80 100]}];
.tst.assert_throws["predict rejects non-numeric level"; {.fc.predict[.tm.fs_ok;2;(enlist `level)!enlist `a]}];

/ Single model spec atom (not enlisted) works in fit and forecast
.tm.fc_single:.fc.forecast[.fc.naive[()!()];.tm.tbase;2;()!()];
.tst.assert_approx["single model spec atom works in forecast"; .tm.fc_single`naive; 5 5 18 18f; 1e-12];

/ Custom id_col / time_col / target_col propagate through fit, predict, fitted_values
.tm.tcust:([] uid:`a`a`a`b`b`b; ts:1 2 3 1 2 3; val:10 20 30 5 7 9f);
.tm.fs_cust:.fc.fit[.fc.naive[()!()];.tm.tcust;`id_col`time_col`target_col!`uid`ts`val];
.tm.pr_cust:.fc.predict[.tm.fs_cust;2;()!()];
.tst.assert_equal["custom col names preserved in predict"; cols .tm.pr_cust; `uid`ts`naive];
.tst.assert_equal["custom col names preserved in fitted_values";
  cols .fc.fitted_values .tm.fs_cust; `uid`ts`val`naive];

/ Built-in forward on naive and seasonal_naive
.tm.m_nv:.fc.naive[()!()];
.tm.f_nv:.tm.m_nv[`fit][`y`ds`X`id!(1 2 3f; 1 2 3; (0#`)!(); `a); .tm.m_nv`opts];
.tm.fwd_nv:.tm.m_nv[`forward][.tm.f_nv; `y`ds`X`id!(10 20 30f; 4 5 6; (0#`)!(); `a); 2; `ds`X!(7 8; (0#`)!()); 0#0f];
.tst.assert_approx["naive forward uses new history"; .tm.fwd_nv`mean; 30 30f; 1e-12];

.tm.m_sn:.fc.seasonal_naive[(enlist `season_length)!enlist 3];
.tm.f_sn:.tm.m_sn[`fit][`y`ds`X`id!(1 2 3 4f; 1 2 3 4; (0#`)!(); `a); .tm.m_sn`opts];
.tm.fwd_sn:.tm.m_sn[`forward][.tm.f_sn; `y`ds`X`id!(10 20 30 40f; 5 6 7 8; (0#`)!(); `a); 3; `ds`X!(9 10 11; (0#`)!()); 0#0f];
.tst.assert_approx["seasonal_naive forward uses new history"; .tm.fwd_sn`mean; 20 30 40f; 1e-12];

/ Mixed panel: n=5 (<12) and n=15 (>12) with seasonal_naive(12), fitted:1b, level:80 95, fallback:naive
/ Only the short series falls back to Naive; the full series keeps SeasonalNaive.
.tm.tmix:([]
  id:(5#`short),15#`full;
  ds:(2020.01.01+til 5),2020.01.01+til 15;
  y:(1 2 3 4 5f),1f+til 15);
.tm.res_mix:.fc.forecast[
  enlist .fc.seasonal_naive[(enlist `season_length)!enlist 12];
  .tm.tmix; 3; `level`fitted`fallback!(80 95; 1b; .fc.naive[()!()])];
.tst.assert_approx["mixed panel fallback: full series keeps SeasonalNaive";
  (.tm.res_mix`forecast)[`seasonal_naive] where (.tm.res_mix`forecast)[`id]=`full;
  4 5 6f; 1e-12];
.tst.assert_approx["mixed panel fallback: short series uses Naive";
  (.tm.res_mix`forecast)[`seasonal_naive] where (.tm.res_mix`forecast)[`id]=`short;
  5 5 5f; 1e-12];

/ ---------------------------------------------------------------------------
/ 6. _z_scores lower-tail precision and scalar-level vector output
/ ---------------------------------------------------------------------------
if[.fc.has `.dist.qnorm;
  .tm.z_hi:@[{.fc._z_scores enlist 100f-2e-14}; ::; {(`err; x)}];
  .tst.assert["_z_scores near 100 returns finite non-null";
    $[9h=type .tm.z_hi; (1=count .tm.z_hi) and (not any null .tm.z_hi) and (first .tm.z_hi)>7.5; 0b]];
  .tm.z_999:.fc._z_scores enlist 99.99999999;
  .tst.assert_approx["_z_scores 99.99999999 high-tail precision";
    .tm.z_999; enlist 6.466951182147219; 1e-10];
  .tm.z_std:.fc._z_scores 80 90 95;
  .tst.assert_approx["_z_scores 80 90 95";
    .tm.z_std; 1.2815515655446004 1.6448536269514722 1.959963984540054; 1e-12];
  .tm.z_sc:.fc._z_scores 80;
  .tst.assert_equal["_z_scores scalar returns 9h vector"; type .tm.z_sc; 9h];
  if[9h=type .tm.z_sc;
    .tst.assert_approx["_z_scores scalar value"; .tm.z_sc; enlist 1.2815515655446004; 1e-12]];
  .tm.np_sc:.fc._naive_predict[`last`sigma!(10f;1f); 2; ()!(); 80];
  .tst.assert_equal["_naive_predict scalar level lo is 0h list"; type .tm.np_sc`lo; 0h];
  .tst.assert_equal["_naive_predict scalar level hi is 0h list"; type .tm.np_sc`hi; 0h];

  / _z_scores empty input, lv < 50, tiny levels (1e-12, 5e-15), and _norm_levels / _lvl_str precision
  .tst.assert_equal["_z_scores empty vector returns 0#0f"; .fc._z_scores 0#0f; 0#0f];
  .tst.assert_approx["_z_scores lv < 50 (level 20)"; .fc._z_scores enlist 20f; enlist 0.2533471031357997; 1e-12];
  .tm.z_tiny:.fc._z_scores 1e-12 5e-15;
  .tm.z_tiny_exp:(sqrt 2f*acos -1f)*(1e-12 5e-15)%200f;
  .tst.assert_approx["_z_scores tiny 1e-12 accurate without cancellation";
    .tm.z_tiny[0]%.tm.z_tiny_exp 0; 1f; 1e-12];
  .tst.assert_approx["_z_scores tiny 5e-15 non-zero and accurate";
    .tm.z_tiny[1]%.tm.z_tiny_exp 1; 1f; 1e-12];
 ];

/ Exact (0, 100) level bound on both engines and \P-free _lvl_str formatting
.tst.assert_equal["_norm_levels accepts 100f - 2e-14 on both engines";
  @[{count .fc._norm_levels enlist 100f-2e-14}; ::; {(`err; x)}]; 1];
.tst.assert_equal["_lvl_str integer 80"; .fc._lvl_str 80f; "80"];
.tst.assert_equal["_lvl_str integer 95"; .fc._lvl_str 95f; "95"];
.tst.assert_equal["_lvl_str float 99.5"; .fc._lvl_str 99.5; "99.5"];
.tst.assert_equal["_lvl_str scientific 1e-5"; .fc._lvl_str 1e-5; "1e-05"];
.tst.assert_equal["_lvl_str high precision 99.99999999"; .fc._lvl_str 99.99999999; "99.99999999"];
.tst.assert["_lvl_str distinguishes 99.999999 from 99.99999999";
  not (.fc._lvl_str 99.999999)~.fc._lvl_str 99.99999999];

/ ---------------------------------------------------------------------------
/ 7. Phase 3 edge cases: reordered panel_fit ids, predict shape validation,
/    conformal forecast + fitted:1b, alias/level column collisions, type-safe guards
/ ---------------------------------------------------------------------------
/ panel_fit returning reordered st`ids is realigned to panel ids
.tm.m_reord:.fc.spec[`reord;
  {[ctx;o] enlist[`v]!enlist last ctx`y};
  {[f;h;fc;l] enlist[`mean]!enlist h#f`v};
  `panel_fit`panel_predict`fitted`intervals!(
    {[p;o]
      rev_i:reverse til count p`ids;
      lv:{[Y;e;i] Y[e;i]}[p`Y]'[(p`start)+(p`n)-1; til count p`ids];
      fm:flip (flip p`Y) rev_i;
      `ids`last`fitted!((p`ids) rev_i; lv rev_i; fm)};
    {[st;h;fc;l] `mean`lo`hi!(h#enlist st`last; (); ())};
    {[st;l] enlist[`fitted]!enlist st`fitted};
    `none)];
.tm.fc_reord:.fc.forecast[enlist .tm.m_reord; .tm.tbase; 2; (enlist `fitted)!enlist 1b];
.tst.assert_approx["panel_predict realigns reordered st`ids to panel ids";
  (.tm.fc_reord`forecast)`reord; 5 5 18 18f; 1e-12];
.tst.assert_approx["fitted_values realigns reordered st`ids to panel ids";
  (.tm.fc_reord`fitted)`reord; .tm.tbase`y; 1e-12];

/ Per-series predict shape validation
.tm.m_badmean:.fc.spec[`badmean;
  {[ctx;o] enlist[`v]!enlist last ctx`y};
  {[f;h;fc;l] enlist[`mean]!enlist (h+1)#f`v};
  ()!()];
.tst.assert_throws["predict rejects per-series wrong mean length";
  {.fc.forecast[enlist .tm.m_badmean; .tm.tbase; 2; ()!()]}];

/ Conformal model with point-only fitted hook works with forecast[fitted:1b; level:80 95]
.tm.m_ptfit:.fc.spec[`ptfit;
  {[ctx;o] `v`fitted!(last ctx`y; prev ctx`y)};
  {[f;h;fc;l] enlist[`mean]!enlist h#f`v};
  (enlist `intervals)!enlist `none];
.tm.t12:([] id:12#`a; ds:2020.01.01+til 12; y:1f+til 12);
.tm.ci_pt:.fc.conformal[`n_windows`h!(2; 2)];
.tm.res_ptfit:@[{.fc.forecast[enlist .tm.m_ptfit; .tm.t12; 2; `level`intervals`fitted!(80 95; .tm.ci_pt; 1b)]}; ::; {(`err; x)}];
.tst.assert["conformal forecast + fitted:1b succeeds for point-only fitted model"; 99h=type .tm.res_ptfit];
if[99h=type .tm.res_ptfit;
  .tst.assert_equal["conformal point-only fitted table has no interval cols";
    cols .tm.res_ptfit`fitted; `id`ds`y`ptfit]];

/ Reject alias colliding with custom id_col/time_col/target_col and generated interval cols
.tst.assert_throws["forecast rejects alias colliding with custom id_col";
  {.fc.forecast[enlist .fc.naive[(enlist `alias)!enlist `uid]; .tm.tcust; 2; `id_col`time_col`target_col!`uid`ts`val]}];
.tst.assert_throws["forecast rejects alias colliding with another model interval col";
  {.fc.forecast[(.fc.naive[(enlist `alias)!enlist `m]; .fc.naive[(enlist `alias)!enlist `m_lo_80]);
    .tm.tbase; 2; (enlist `level)!enlist enlist 80f]}];
.tst.assert["_lvl_str does not round 100f - 2e-14 to 100";
  not "100"~.fc._lvl_str 100f-2e-14];
.tst.assert["_lvl_str distinguishes adjacent levels near 100";
  not (.fc._lvl_str 100f-2e-14)~.fc._lvl_str 100f-4e-14];

/ Short-circuiting guards raise invalid_arg (not 'type) on non-dict inputs
.tst.assert_throws["predict rejects non-dict fs with invalid_arg"; {.fc.predict[42; 2; ()!()]}];
.tst.assert_throws["fitted_values rejects non-dict with invalid_arg"; {.fc.fitted_values 42}];

