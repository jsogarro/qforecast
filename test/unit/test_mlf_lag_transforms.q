/ Unit tests for Wave M1 (qforecast.mlf lags and lag transforms)
/ Covers batch-vs-update equivalence over 30 appended points for all 19 transforms,
/ window > series length, constant series for Std, LookupLag errors and unseen buckets,
/ Offset/Combine compositions, feature naming, and input validation.

-1 "\nunit: mlf lags and 19 lag transforms";

/ Deterministic non-monotonic test series (55 points: 25 initial + 30 appended)
.umlf.y55:{[n]
  t:til n;
  20f+(0.35*t)+(7f*sin 0.6*t)+(3f*cos 0.25*t)+(1.7*(t mod 5)-2)
 } 55;
.umlf.p1_55:(`A`B`C`A`D`B`A`C`B`D`A`B`C`D`A`B`A`C`D`B`A`B`C`A`D),
  (`A`U1`B`U1`C`A`U2`U1`D`B`A`U2`C`U1`D`A`B`U3`C`A`U2`B`U1`D`A`C`U3`B`A`D);
.umlf.p2_55:1+(til 55) mod 3;

/ Helper: check update form matches batch form step by step over n_append points
.umlf._check_batch_eq_update:{[nm;spec;lag;n0;tol]
  y:.umlf.y55;
  p1:.umlf.p1_55;
  p2:.umlf.p2_55;
  ctx_full:`y`X!(y; `p1`p2!(p1; p2));
  ctx0:`y`X!(n0#y; `p1`p2!(n0#p1; n0#p2));
  full:.mlf._apply_lag_tfm[spec; lag; ctx_full];
  b0:.mlf._apply_lag_tfm[spec; lag; ctx0];
  st:b0`state;
  step_vals:0#0f;
  k:n0;
  while[k<count y;
    fctx:(enlist `X)!enlist `p1`p2!(p1 k; p2 k);
    u:.mlf._update_lag_tfm[spec; st; y k; fctx];
    step_vals,:u`value;
    st:u`state;
    k+:1];
  .tst.assert_approx["update==batch [",nm," lag=",string[lag]," n0=",string[n0],"]";
    (b0`values),step_vals; full`values; tol];
 };

/ All 19 lag transforms + plain lag
.umlf.all_specs:(
  ("lag"; .mlf.lag[]; 1e-10);
  ("rolling_mean(3)"; .mlf.rolling_mean[3; ()!()]; 1e-10);
  ("rolling_mean(5,ms=1)"; .mlf.rolling_mean[5; (enlist `min_samples)!enlist 1]; 1e-10);
  ("rolling_std(4)"; .mlf.rolling_std[4; ()!()]; 1e-9);
  ("rolling_std(4,ms=1)"; .mlf.rolling_std[4; (enlist `min_samples)!enlist 1]; 1e-9);
  ("rolling_min(4)"; .mlf.rolling_min[4; ()!()]; 1e-10);
  ("rolling_min(4,ms=1)"; .mlf.rolling_min[4; (enlist `min_samples)!enlist 1]; 1e-10);
  ("rolling_max(4)"; .mlf.rolling_max[4; ()!()]; 1e-10);
  ("rolling_max(4,ms=1)"; .mlf.rolling_max[4; (enlist `min_samples)!enlist 1]; 1e-10);
  ("rolling_quantile(0.1,5)"; .mlf.rolling_quantile[0.1; 5; ()!()]; 1e-10);
  ("rolling_quantile(0.5,5,ms=1)"; .mlf.rolling_quantile[0.5; 5; (enlist `min_samples)!enlist 1]; 1e-10);
  ("rolling_quantile(0.9,5)"; .mlf.rolling_quantile[0.9; 5; ()!()]; 1e-10);
  ("seasonal_rolling_mean(4,3)"; .mlf.seasonal_rolling_mean[4; 3; ()!()]; 1e-10);
  ("seasonal_rolling_mean(4,3,ms=1)"; .mlf.seasonal_rolling_mean[4; 3; (enlist `min_samples)!enlist 1]; 1e-10);
  ("seasonal_rolling_std(4,3)"; .mlf.seasonal_rolling_std[4; 3; ()!()]; 1e-9);
  ("seasonal_rolling_std(4,3,ms=1)"; .mlf.seasonal_rolling_std[4; 3; (enlist `min_samples)!enlist 1]; 1e-9);
  ("seasonal_rolling_min(4,3)"; .mlf.seasonal_rolling_min[4; 3; ()!()]; 1e-10);
  ("seasonal_rolling_max(4,3)"; .mlf.seasonal_rolling_max[4; 3; ()!()]; 1e-10);
  ("seasonal_rolling_quantile(0.25,4,3)"; .mlf.seasonal_rolling_quantile[0.25; 4; 3; ()!()]; 1e-10);
  ("seasonal_rolling_quantile(0.75,4,3,ms=1)"; .mlf.seasonal_rolling_quantile[0.75; 4; 3; (enlist `min_samples)!enlist 1]; 1e-10);
  ("expanding_mean"; .mlf.expanding_mean[]; 1e-10);
  ("expanding_std"; .mlf.expanding_std[]; 1e-9);
  ("expanding_min"; .mlf.expanding_min[]; 1e-10);
  ("expanding_max"; .mlf.expanding_max[]; 1e-10);
  ("expanding_quantile(0.1)"; .mlf.expanding_quantile 0.1; 1e-10);
  ("expanding_quantile(0.5)"; .mlf.expanding_quantile 0.5; 1e-10);
  ("expanding_quantile(0.9)"; .mlf.expanding_quantile 0.9; 1e-10);
  ("ewm(0.3)"; .mlf.ewm 0.3; 1e-10);
  ("offset(rolling_mean,3)"; .mlf.offset[.mlf.rolling_mean[4; ()!()]; 3]; 1e-10);
  ("offset(expanding_std,4)"; .mlf.offset[.mlf.expanding_std[]; 4]; 1e-9);
  ("offset(lookup_lag,2)"; .mlf.offset[.mlf.lookup_lag `p1; 2]; 1e-10);
  ("combine(rm3/rm6)"; .mlf.combine[.mlf.rolling_mean[3; ()!()]; .mlf.rolling_mean[6; ()!()]; `truediv]; 1e-10);
  ("combine(rm5-rs5)"; .mlf.combine[.mlf.rolling_mean[5; ()!()]; .mlf.rolling_std[5; ()!()]; -]; 1e-9);
  ("combine(off+rm)"; .mlf.combine[.mlf.offset[.mlf.rolling_mean[3; ()!()]; 3]; .mlf.rolling_mean[3; ()!()]; +]; 1e-10);
  ("combine(em*ewm)"; .mlf.combine[.mlf.expanding_mean[]; .mlf.ewm 0.3; *]; 1e-10);
  ("combine(custom)"; .mlf.combine[.mlf.rolling_max[4; ()!()]; .mlf.rolling_min[4; ()!()]; {[a;b] (a-b)%1f+abs b}]; 1e-10);
  ("lookup_lag(p1)"; .mlf.lookup_lag `p1; 1e-10);
  ("lookup_lag(p1,p2)"; .mlf.lookup_lag `p1`p2; 1e-10));

/ 1. Batch == update over 30 appended points at lag=1 and lag=7 (n0=25 -> 30 appended)
{[e]
  .umlf._check_batch_eq_update[e 0; e 1; 1; 25; e 2];
  .umlf._check_batch_eq_update[e 0; e 1; 7; 25; e 2];
 } each .umlf.all_specs;

/ 2. Batch == update starting from short history n0=2 (< lag=7) through warmup
{[e]
  .umlf._check_batch_eq_update[e 0; e 1; 7; 2; e 2];
 } each .umlf.all_specs;

/ 3. Window longer than series gives nulls (default min_samples) vs partial (min_samples=1)
.umlf.y5:10 20 30 40 50f;
.umlf.c5:(enlist `y)!enlist .umlf.y5;
.tst.assert["rolling_mean window > n all null";
  all null (.mlf._apply_lag_tfm[.mlf.rolling_mean[10; ()!()]; 1; .umlf.c5])`values];
.tst.assert["rolling_std window > n all null";
  all null (.mlf._apply_lag_tfm[.mlf.rolling_std[10; ()!()]; 1; .umlf.c5])`values];
.tst.assert["rolling_min window > n all null";
  all null (.mlf._apply_lag_tfm[.mlf.rolling_min[10; ()!()]; 1; .umlf.c5])`values];
.tst.assert["rolling_max window > n all null";
  all null (.mlf._apply_lag_tfm[.mlf.rolling_max[10; ()!()]; 1; .umlf.c5])`values];
.tst.assert["rolling_quantile window > n all null";
  all null (.mlf._apply_lag_tfm[.mlf.rolling_quantile[0.5; 10; ()!()]; 1; .umlf.c5])`values];
.tst.assert_approx["rolling_mean window > n with min_samples=1";
  (.mlf._apply_lag_tfm[.mlf.rolling_mean[10; (enlist `min_samples)!enlist 1]; 1; .umlf.c5])`values;
  0n 10 15 20 25f; 1e-12];
.tst.assert["seasonal_rolling_mean span > n all null";
  all null (.mlf._apply_lag_tfm[.mlf.seasonal_rolling_mean[7; 3; ()!()]; 1; .umlf.c5])`values];
.tst.assert["lag > n gives all null";
  all null (.mlf._apply_lag_tfm[.mlf.expanding_mean[]; 10; .umlf.c5])`values];

/ min_samples > window_size capped at window_size, name retains min_samples
.umlf.r_cap:.mlf._apply_lag_tfm[.mlf.rolling_mean[3; (enlist `min_samples)!enlist 10]; 1; .umlf.c5];
.tst.assert_equal["min_samples > window feature name";
  .umlf.r_cap`name; `rolling_mean_lag1_window_size3_min_samples10];
.tst.assert_approx["min_samples > window capped at window_size";
  .umlf.r_cap`values; 0n 0n 0n 20 30f; 1e-12];

/ 4. Constant series for Std (including large offset to verify no negative variance)
.umlf.cc:(enlist `y)!enlist 8#5f;
.umlf.cbig:(enlist `y)!enlist 8#(1e8+5f);
.tst.assert_approx["rolling_std constant series";
  (.mlf._apply_lag_tfm[.mlf.rolling_std[3; ()!()]; 1; .umlf.cc])`values;
  0n 0n 0n 0 0 0 0 0f; 1e-12];
.tst.assert_approx["rolling_std large constant series no cancellation";
  (.mlf._apply_lag_tfm[.mlf.rolling_std[3; ()!()]; 1; .umlf.cbig])`values;
  0n 0n 0n 0 0 0 0 0f; 1e-9];
.tst.assert_approx["rolling_std constant min_samples=1 still null at 1 sample";
  (.mlf._apply_lag_tfm[.mlf.rolling_std[3; (enlist `min_samples)!enlist 1]; 1; .umlf.cc])`values;
  0n 0n 0 0 0 0 0 0f; 1e-12];
.tst.assert["rolling_std window=1 all null";
  all null (.mlf._apply_lag_tfm[.mlf.rolling_std[1; ()!()]; 1; .umlf.c5])`values];
.tst.assert_approx["seasonal_rolling_std constant series";
  (.mlf._apply_lag_tfm[.mlf.seasonal_rolling_std[2; 2; ()!()]; 1; .umlf.cc])`values;
  0n 0n 0n 0 0 0 0 0f; 1e-12];
.tst.assert_approx["expanding_std constant series";
  (.mlf._apply_lag_tfm[.mlf.expanding_std[]; 1; .umlf.cc])`values;
  0n 0n 0 0 0 0 0 0f; 1e-12];
.tst.assert_approx["expanding_std large constant series";
  (.mlf._apply_lag_tfm[.mlf.expanding_std[]; 1; .umlf.cbig])`values;
  0n 0n 0 0 0 0 0 0f; 1e-9];

/ 5. LookupLag: missing partition_by signals; missing partition cols at batch/predict signal; unseen bucket -> 0n
.tst.assert_throws["lookup_lag without args signals"; {.mlf.lookup_lag[]}];
.tst.assert_throws["lookup_lag empty sym list signals"; {.mlf.lookup_lag 0#`}];
.tst.assert_throws["lookup_lag empty list signals"; {.mlf.lookup_lag ()}];
.tst.assert_throws["lookup_lag empty dict signals"; {.mlf.lookup_lag ()!()}];
.tst.assert_throws["lookup_lag dict with empty partition_by signals";
  {.mlf.lookup_lag (enlist `partition_by)!enlist 0#`}];
.tst.assert_throws["lookup_lag null sym signals"; {.mlf.lookup_lag enlist `}];
.tst.assert_throws["lookup_lag unknown dict key signals";
  {.mlf.lookup_lag `partition_by`extra!(`p1; 1)}];

.umlf.lu_spec:.mlf.lookup_lag `p1`p2;
.umlf.lu_ctx:`y`X!(10 20 30 40f; `p1`p2!(`A`B`A`B; 1 1 1 2));
.tst.assert_throws["lookup_lag batch missing partition col signals";
  {.mlf._apply_lag_tfm[.umlf.lu_spec; 1; `y`X!(10 20f; (enlist `p1)!enlist `A`B)]}];

.umlf.lu_b:.mlf._apply_lag_tfm[.umlf.lu_spec; 1; .umlf.lu_ctx];
.tst.assert_approx["lookup_lag batch values"; .umlf.lu_b`values; 0n 0n 10 0nf; 1e-12];
.tst.assert_throws["lookup_lag update missing fctx signals";
  {.mlf._update_lag_tfm[.umlf.lu_spec; .umlf.lu_b`state; 50f; ()!()]}];
.tst.assert_throws["lookup_lag update :: fctx signals";
  {.mlf._update_lag_tfm[.umlf.lu_spec; .umlf.lu_b`state; 50f; (::)]}];
.tst.assert_throws["lookup_lag update missing one of two partition cols signals";
  {.mlf._update_lag_tfm[.umlf.lu_spec; .umlf.lu_b`state; 50f; (enlist `X)!enlist (enlist `p1)!enlist `A]}];

/ Unseen bucket returns 0n, then repeated bucket returns previous value
.umlf.lu_u1:.mlf._update_lag_tfm[.umlf.lu_spec; .umlf.lu_b`state; 99f; `p1`p2!(`UNSEEN; 7)];
.tst.assert["lookup_lag unseen bucket gives null"; null .umlf.lu_u1`value];
.umlf.lu_u2:.mlf._update_lag_tfm[.umlf.lu_spec; .umlf.lu_u1`state; 105f; `p1`p2!(`UNSEEN; 7)];
.tst.assert_approx["lookup_lag second hit on previously unseen bucket"; .umlf.lu_u2`value; 99f; 1e-12];

/ Top-level ctx/fctx keys equivalent to nested X dict; dict constructor form and dedup
.umlf.lu_top:.mlf._apply_lag_tfm[.mlf.lookup_lag (enlist `partition_by)!enlist `p1`p1; 1; `y`p1!(10 20 30f; `A`B`A)];
.tst.assert_equal["lookup_lag dedup feature name"; .umlf.lu_top`name; `partby_p1_lookup_lag1];
.tst.assert_approx["lookup_lag top-level ctx values"; .umlf.lu_top`values; 0n 0n 10f; 1e-12];

/ 6. Offset, Combine, and feature_name edge cases
.tst.assert_equal["feature_name offset";
  .mlf.feature_name[.mlf.offset[.mlf.rolling_mean[7; ()!()]; 3]; 1];
  `rolling_mean_lag4_window_size7];
.tst.assert_equal["feature_name combine native op";
  .mlf.feature_name[.mlf.combine[.mlf.rolling_mean[3; ()!()]; .mlf.rolling_mean[7; ()!()]; %]; 1];
  `rolling_mean_lag1_window_size3_truediv_rolling_mean_lag1_window_size7];
.tst.assert_equal["feature_name ewm integer float formatting";
  .mlf.feature_name[.mlf.ewm 1; 1];
  `exponentially_weighted_mean_lag1_alpha1.0];
.tst.assert_equal["offset negative n allowed when lag+n>=1";
  (.mlf._apply_lag_tfm[.mlf.offset[.mlf.rolling_mean[2; ()!()]; -1]; 2; .umlf.c5])`values;
  (.mlf._apply_lag_tfm[.mlf.rolling_mean[2; ()!()]; 1; .umlf.c5])`values];
.tst.assert_throws["offset lag+n<1 signals";
  {.mlf._apply_lag_tfm[.mlf.offset[.mlf.rolling_mean[2; ()!()]; -2]; 2; .umlf.c5]}];

/ Zero-arg constructors accept ()!() as well as []
.tst.assert_equal["expanding_mean accepts ()!()"; .mlf.expanding_mean[]; .mlf.expanding_mean[()!()]];
.tst.assert_equal["expanding_std accepts ()!()"; .mlf.expanding_std[]; .mlf.expanding_std[()!()]];
.tst.assert_equal["expanding_min accepts ()!()"; .mlf.expanding_min[]; .mlf.expanding_min[()!()]];
.tst.assert_equal["expanding_max accepts ()!()"; .mlf.expanding_max[]; .mlf.expanding_max[()!()]];

/ 7. Input validation errors
.tst.assert_throws["rolling_mean window=0 signals"; {.mlf.rolling_mean[0; ()!()]}];
.tst.assert_throws["rolling_mean unknown opt signals"; {.mlf.rolling_mean[3; (enlist `bad)!enlist 1]}];
.tst.assert_throws["rolling_mean min_samples=0 signals"; {.mlf.rolling_mean[3; (enlist `min_samples)!enlist 0]}];
.tst.assert_throws["rolling_quantile p<0 signals"; {.mlf.rolling_quantile[-0.1; 3; ()!()]}];
.tst.assert_throws["rolling_quantile p>1 signals"; {.mlf.rolling_quantile[1.1; 3; ()!()]}];
.tst.assert_throws["seasonal_rolling_mean sl=0 signals"; {.mlf.seasonal_rolling_mean[0; 3; ()!()]}];
.tst.assert_throws["expanding_quantile p=0n signals"; {.mlf.expanding_quantile 0n}];
.tst.assert_throws["expanding_mean unknown opt signals"; {.mlf.expanding_mean (enlist `bad)!enlist 1}];
.tst.assert_throws["ewm alpha<0 signals"; {.mlf.ewm -0.1}];
.tst.assert_throws["ewm alpha>1 signals"; {.mlf.ewm 1.5}];
.tst.assert_throws["offset bad spec signals"; {.mlf.offset[()!(); 1]}];
.tst.assert_throws["combine bad op signals"; {.mlf.combine[.mlf.expanding_mean[]; .mlf.expanding_min[]; `unknown_op]}];
.tst.assert_throws["apply_lag_tfm lag=0 signals"; {.mlf._apply_lag_tfm[.mlf.expanding_mean[]; 0; .umlf.c5]}];
.tst.assert_throws["apply_lag_tfm missing y signals"; {.mlf._apply_lag_tfm[.mlf.expanding_mean[]; 1; ()!()]}];

/ 8. High-offset step-change rolling_std, null-led ewm, \P-safe naming, and interior-0n parity
.umlf.y_step:1e12 1 2 3 4f;
.umlf.r_step_b:.mlf._apply_lag_tfm[.mlf.rolling_std[3; ()!()]; 1; (enlist `y)!enlist .umlf.y_step];
.umlf.r_step_b0:.mlf._apply_lag_tfm[.mlf.rolling_std[3; ()!()]; 1; (enlist `y)!enlist 4#.umlf.y_step];
.umlf.r_step_u:.mlf._update_lag_tfm[.mlf.rolling_std[3; ()!()]; .umlf.r_step_b0`state; 4f; ()!()];
.tst.assert_approx["rolling_std high-offset step change matches exact 1f";
  last .umlf.r_step_b`values; 1f; 1e-9];
.tst.assert_approx["rolling_std high-offset step change batch equals update";
  last .umlf.r_step_b`values; .umlf.r_step_u`value; 1e-9];

/ Post-spike exited-window rolling_std and rolling_mean batch==update parity
.umlf.y_spk:0 1e12 1 2 3 4f;
.umlf.rs_spk_b:.mlf._apply_lag_tfm[.mlf.rolling_std[3; ()!()]; 1; (enlist `y)!enlist .umlf.y_spk];
.umlf.rs_spk_b0:.mlf._apply_lag_tfm[.mlf.rolling_std[3; ()!()]; 1; (enlist `y)!enlist 5#.umlf.y_spk];
.umlf.rs_spk_u:.mlf._update_lag_tfm[.mlf.rolling_std[3; ()!()]; .umlf.rs_spk_b0`state; 4f; ()!()];
.tst.assert_approx["rolling_std post-spike exited window equals exact 1f";
  last .umlf.rs_spk_b`values; 1f; 1e-9];
.tst.assert_approx["rolling_std post-spike exited window batch equals update";
  last .umlf.rs_spk_b`values; .umlf.rs_spk_u`value; 1e-9];

.umlf.y_mspk:0 1e18 10 12 15 20f;
.umlf.rm_spk_b:.mlf._apply_lag_tfm[.mlf.rolling_mean[3; ()!()]; 1; (enlist `y)!enlist .umlf.y_mspk];
.umlf.rm_spk_b0:.mlf._apply_lag_tfm[.mlf.rolling_mean[3; ()!()]; 1; (enlist `y)!enlist 5#.umlf.y_mspk];
.umlf.rm_spk_u:.mlf._update_lag_tfm[.mlf.rolling_mean[3; ()!()]; .umlf.rm_spk_b0`state; 20f; ()!()];
.tst.assert_approx["rolling_mean post-spike exited window equals exact 37/3";
  last .umlf.rm_spk_b`values; 37f%3f; 1e-9];
.tst.assert_approx["rolling_mean post-spike exited window batch equals update";
  last .umlf.rm_spk_b`values; .umlf.rm_spk_u`value; 1e-9];

.umlf.ewm_nl:.mlf._apply_lag_tfm[.mlf.ewm 0.3; 1; (enlist `y)!enlist 0n 10 20f];
.tst.assert["ewm null-led vector produces all 0n without calling ema on null-led vec";
  all null .umlf.ewm_nl`values];

.umlf.p_before:system "P";
.tst.assert["feature_name distinguishes 0.99999999 from 1.0 regardless of default \\P 7";
  not (.mlf.feature_name[.mlf.expanding_quantile 0.99999999; 1])~.mlf.feature_name[.mlf.expanding_quantile 1.0; 1]];
.tst.assert_equal["feature_name preserves \\P"; system "P"; .umlf.p_before];
.tst.assert_equal["feature_name preserves 0.1"; .mlf.feature_name[.mlf.expanding_quantile 0.1; 1]; `expanding_quantile_lag1_p0.1];
.tst.assert_equal["feature_name preserves 0.25"; .mlf.feature_name[.mlf.expanding_quantile 0.25; 1]; `expanding_quantile_lag1_p0.25];
.tst.assert_equal["feature_name preserves 0.5"; .mlf.feature_name[.mlf.expanding_quantile 0.5; 1]; `expanding_quantile_lag1_p0.5];
.tst.assert_equal["feature_name preserves 0.9"; .mlf.feature_name[.mlf.expanding_quantile 0.9; 1]; `expanding_quantile_lag1_p0.9];
.tst.assert_equal["feature_name preserves 1.0"; .mlf.feature_name[.mlf.expanding_quantile 1.0; 1]; `expanding_quantile_lag1_p1.0];

/ Interior-0n batch-vs-update parity across all 19 lag transforms (0n in initial prefix, inside qbuf at split, & appended stream)
.umlf.y55_nan:@[.umlf.y55; 10 22 35; :; 0n];
.umlf._check_nan_eq_update:{[nm;spec;lag;n0;tol]
  y:.umlf.y55_nan;
  p1:.umlf.p1_55;
  p2:.umlf.p2_55;
  ctx_full:`y`X!(y; `p1`p2!(p1; p2));
  ctx0:`y`X!(n0#y; `p1`p2!(n0#p1; n0#p2));
  full:.mlf._apply_lag_tfm[spec; lag; ctx_full];
  b0:.mlf._apply_lag_tfm[spec; lag; ctx0];
  st:b0`state;
  step_vals:0#0f;
  k:n0;
  while[k<count y;
    fctx:(enlist `X)!enlist `p1`p2!(p1 k; p2 k);
    u:.mlf._update_lag_tfm[spec; st; y k; fctx];
    step_vals,:u`value;
    st:u`state;
    k+:1];
  .tst.assert_approx["interior-0n update==batch [",nm," lag=",string[lag],"]";
    (b0`values),step_vals; full`values; tol];
 };
{[e] .umlf._check_nan_eq_update[e 0; e 1; 1; 25; e 2]} each .umlf.all_specs;
{[e] .umlf._check_nan_eq_update[e 0; e 1; 5; 25; e 2]} each .umlf.all_specs;

/ ---------------------------------------------------------------------------
/ 8. Phase 3 edge cases: LookupLag typed keys & nulls, rolling drift/cancellation,
/    seasonal update order, elementwise Combine, expanding_std overflow, exact
/    _fmt_num & boundaries, _check_spec, (::) roll opts
/ ---------------------------------------------------------------------------
/ LookupLag: string "1" vs int 1 and embedded 0x1f delimiter do not collide; null keys yield 0n
.umlf.ll_ctx_sep:`y`X!(10 20 30 40f; `p1`p2!(("a\037b";"a";"a\037b";"a"); ("c";"b\037c";"c";"b\037c")));
.umlf.ll_sep:.mlf._apply_lag_tfm[.mlf.lookup_lag `p1`p2; 1; .umlf.ll_ctx_sep];
.tst.assert_approx["LookupLag embedded 0x1f delimiter does not collide across cols";
  .umlf.ll_sep`values; 0n 0n 10 20f; 1e-12];
.umlf.ll_ctx_tp:`y`X!(10 20 30 40f; (enlist `p1)!enlist (1; "1"; 1; "1"));
.umlf.ll_tp:.mlf._apply_lag_tfm[.mlf.lookup_lag `p1; 1; .umlf.ll_ctx_tp];
.tst.assert_approx["LookupLag distinguishes int 1 from string \"1\"";
  .umlf.ll_tp`values; 0n 0n 10 20f; 1e-12];
.umlf.ll_ctx_nul:`y`X!(10 20 30 40f; (enlist `p1)!enlist 0N 1 0N 1);
.umlf.ll_nul:.mlf._apply_lag_tfm[.mlf.lookup_lag `p1; 1; .umlf.ll_ctx_nul];
.tst.assert_approx["LookupLag null partition key yields 0n (not bucketed)";
  .umlf.ll_nul`values; 0n 0n 0n 20f; 1e-12];
.umlf.ll_nul_u:.mlf._update_lag_tfm[.mlf.lookup_lag `p1; .umlf.ll_nul`state; 50f; (enlist `X)!enlist (enlist `p1)!enlist 0N];
.tst.assert["LookupLag update null partition key returns 0n"; null .umlf.ll_nul_u`value];

/ rolling_std & rolling_mean accuracy on 5000-pt ramp, high-offset jitter, cancelling window, 1e308 constant
.umlf.yramp:1f+til 5000;
.umlf.rs_ramp:(.mlf._apply_lag_tfm[.mlf.rolling_std[5; ()!()]; 1; (enlist `y)!enlist .umlf.yramp])`values;
.tst.assert_approx["rolling_std 5000-pt ramp exact at tail";
  last .umlf.rs_ramp; sqrt 2.5; 1e-12];
.umlf.yoff:1e12+0.2*(til 20) mod 2;
.umlf.rs_off:(.mlf._apply_lag_tfm[.mlf.rolling_std[5; ()!()]; 1; (enlist `y)!enlist .umlf.yoff])`values;
.tst.assert_approx["rolling_std high-offset 1e12+0.2 jitter accurate";
  last .umlf.rs_off; .mlf._stat_slice[`rolling_std; -5#(-1_.umlf.yoff); 5; 0f]; 1e-11];
.umlf.ycan:1e15 1e8 -1e8 0.02 2f;
.umlf.rm_can_b:(.mlf._apply_lag_tfm[.mlf.rolling_mean[3; ()!()]; 1; (enlist `y)!enlist .umlf.ycan])`values;
.umlf.rm_can_b0:.mlf._apply_lag_tfm[.mlf.rolling_mean[3; ()!()]; 1; (enlist `y)!enlist 4#.umlf.ycan];
.umlf.rm_can_u:.mlf._update_lag_tfm[.mlf.rolling_mean[3; ()!()]; .umlf.rm_can_b0`state; 2f; ()!()];
.tst.assert_approx["rolling_mean cancelling window batch matches update";
  last .umlf.rm_can_b; .umlf.rm_can_u`value; 1e-12];
.umlf.yhuge:5#1e308;
.tst.assert_approx["rolling_std 1e308 constant does not overflow to 0n/0w";
  last (.mlf._apply_lag_tfm[.mlf.rolling_std[3; ()!()]; 1; (enlist `y)!enlist .umlf.yhuge])`values; 0f; 1e-12];

/ Seasonal rolling update matches batch with huge window on short buffer
.umlf.ys_short:10 20 30 40 50f;
.umlf.sr_sp:.mlf.seasonal_rolling_mean[2; 100000; (enlist `min_samples)!enlist 1];
.umlf.sr_b:(.mlf._apply_lag_tfm[.umlf.sr_sp; 1; (enlist `y)!enlist .umlf.ys_short])`values;
.umlf.sr_b0:.mlf._apply_lag_tfm[.umlf.sr_sp; 1; (enlist `y)!enlist 3#.umlf.ys_short];
.umlf.sr_u1:.mlf._update_lag_tfm[.umlf.sr_sp; .umlf.sr_b0`state; 40f; ()!()];
.umlf.sr_u2:.mlf._update_lag_tfm[.umlf.sr_sp; .umlf.sr_u1`state; 50f; ()!()];
.tst.assert_approx["seasonal_rolling update bounded allocation & chronological order";
  (.umlf.sr_b0`values),(.umlf.sr_u1`value; .umlf.sr_u2`value); .umlf.sr_b; 1e-12];

/ Combine applies custom scalar binary op elementwise in batch and update
.umlf.comb_sc:.mlf.combine[.mlf.lag[]; .mlf.rolling_mean[2; ()!()]; {[a;b] $[null a; 0n; null b; 0n; a>b; a; b]}];
.umlf.cb_full:(.mlf._apply_lag_tfm[.umlf.comb_sc; 1; (enlist `y)!enlist 10 5 20 15 30f])`values;
.umlf.cb_b0:.mlf._apply_lag_tfm[.umlf.comb_sc; 1; (enlist `y)!enlist 10 5 20 15f];
.umlf.cb_u:.mlf._update_lag_tfm[.umlf.comb_sc; .umlf.cb_b0`state; 30f; ()!()];
.tst.assert_approx["combine scalar-only custom op works elementwise in batch and update";
  (.umlf.cb_b0`values),.umlf.cb_u`value; .umlf.cb_full; 1e-12];

/ expanding_std overflow guard matches batch==update (does not turn 0n into 0f)
.umlf.yovf:1e200 -1e200 1 2 3f;
.umlf.es_b:(.mlf._apply_lag_tfm[.mlf.expanding_std[]; 1; (enlist `y)!enlist .umlf.yovf])`values;
.umlf.es_b0:.mlf._apply_lag_tfm[.mlf.expanding_std[]; 1; (enlist `y)!enlist 2#.umlf.yovf];
.umlf.es_u1:.mlf._update_lag_tfm[.mlf.expanding_std[]; .umlf.es_b0`state; 1f; ()!()];
.umlf.es_u2:.mlf._update_lag_tfm[.mlf.expanding_std[]; .umlf.es_u1`state; 2f; ()!()];
.umlf.es_u3:.mlf._update_lag_tfm[.mlf.expanding_std[]; .umlf.es_u2`state; 3f; ()!()];
.tst.assert["expanding_std overflow propagates 0n instead of 0f"; all null 2_.umlf.es_b];
.tst.assert_approx["expanding_std overflow batch matches update";
  (.umlf.es_b0`values),(.umlf.es_u1`value; .umlf.es_u2`value; .umlf.es_u3`value); .umlf.es_b; 1e-12];

/ Exact _fmt_num round-trip, exact [0,1] boundary, rolling_quantile exact order statistic, _check_spec, (::) opts
.tst.assert["feature_name distinguishes 0.3 from 0.3 + 4e-17";
  not (.mlf.feature_name[.mlf.ewm 0.3; 1])~.mlf.feature_name[.mlf.ewm 0.30000000000000004; 1]];
.tst.assert_throws["ewm rejects alpha = 1 + 1e-13"; {.mlf.ewm 1.0000000000001}];
.tst.assert_approx["rolling_quantile exact median on -1e308 -1e308 1e308 returns -1e308";
  last (.mlf._apply_lag_tfm[.mlf.rolling_quantile[0.5; 3; ()!()]; 1; (enlist `y)!enlist -1e308 -1e308 1e308 0f])`values;
  -1e308; 1e-12];
.tst.assert_approx["expanding_quantile p=0.9999999999999 does not snap to max";
  last (.mlf._apply_lag_tfm[.mlf.expanding_quantile 0.9999999999999; 1; (enlist `y)!enlist 0 1e12 1f])`values;
  999999999999.9; 1e-3];
.tst.assert_throws["feature_name rejects incomplete rolling_mean spec";
  {.mlf.feature_name[(enlist `kind)!enlist `rolling_mean; 1]}];
.tst.assert_equal["rolling_mean accepts (::) opts";
  (.mlf.rolling_mean[3; (::)])`window_size; 3];
