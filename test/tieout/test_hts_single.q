/ Tie-out tests for Wave H2 (qforecast.hts single-level methods and driver)
/ Compares .hts.bottom_up, .hts.top_down, .hts.middle_out, and .hts.reconcile
/ against hierarchicalforecast 1.5.3 fixtures in test/reference/hts_single.json.

-1 "\ntieout: hts single-level reconciliation (BottomUp, TopDown, MiddleOut) and driver";

.thts2._parse_float:{[vals]
  if[9h=type vals; :vals];
  {$[(::)~x; 0n; `float$x]} each vals
 };

.thts2._make_table:{[obj]
  cs:`$obj`cols;
  dat:obj`data;
  vals:{[dat;c]
    raw:dat c;
    $[c~`unique_id; `$raw;
      c~`ds; "D"$raw;
      .thts2._parse_float raw]
   }[dat] each cs;
  .fc.from_ref_names flip cs!vals
 };

.thts2._make_s:{[raw_s]
  `ids`bottom`idx!(`$raw_s`ids; `$raw_s`bottom; {`long$x} each raw_s`idx)
 };

.thts2._make_tags:{[lvls;raw_tags]
  lvs:`$lvls;
  lvs!{[raw_tags;lv] `$raw_tags lv}[raw_tags] each lvs
 };

.thts2._make_reconciler:{[spec]
  m:`$spec`method;
  if[m~`bottom_up; :.hts.bottom_up[]];
  if[m~`top_down;
    o:spec`opts;
    :.hts.top_down[(enlist `method)!enlist `$o`method]];
  if[m~`middle_out;
    o:spec`opts;
    :.hts.middle_out[`middle_level`top_down_method!(`$o`middle_level; `$o`top_down_method)]];
  '"unknown fixture reconciler method: ",string m
 };

.thts2._check_coherence:{[lbl;tbl;s;col;tol]
  ns:count s`ids;
  nb:count s`bottom;
  v:`float$tbl col;
  h:(`long$count v) div ns;
  mat:h cut v;
  y_bot:(ns-nb)_mat;
  implied:.hts._sum_up[s; y_bot];
  ok:(not any null v) and .tst._approx_ok[mat; implied; tol];
  .tst.assert[lbl," coherent ",string col; ok];
 };

.thts2.ref:.j.k raze read0 `:test/reference/hts_single.json;

.thts2._run_case:{[c]
  nm:c`name;
  lbl:"tieout hts2[",nm,"]";
  s:.thts2._make_s c`S;
  tags:.thts2._make_tags[c`tag_levels; c`tags];
  yhat:.thts2._make_table c`Y_hat;
  exp_rec:.thts2._make_table c`reconciled;
  rspecs:c`reconcilers;
  recs:.thts2._make_reconciler each rspecs;

  / Check reconciler spec contract (`name`method`opts and expected names)
  {[lbl;rec;sp]
    .tst.assert_equal[lbl," spec keys ",sp`name; key rec; `name`method`opts];
    .tst.assert_equal[lbl," spec name ",sp`name; rec`name; `$sp`name];
    .tst.assert_equal[lbl," spec method ",sp`name; rec`method; `$sp`method];
   }[lbl]'[recs; rspecs];

  opts:$[`boolean$c`with_fitted;
    (enlist `fitted)!enlist .thts2._make_table c`Y;
    ()!()];
  got:.hts.reconcile[yhat; s; tags; recs; opts];

  / Exact columns and aligned row order
  .tst.assert_equal[lbl," cols"; cols got; cols exp_rec];
  .tst.assert_equal[lbl," id order"; got`id; exp_rec`id];
  .tst.assert_equal[lbl," ds order"; got`ds; exp_rec`ds];

  / Base columns preserved within 1e-12; reconciled columns match reference within 1e-10
  base_cols:(cols yhat) except `id`ds;
  rec_cols:(cols exp_rec) except cols yhat;
  {[lbl;got;exp_rec;col]
    .tst.assert_approx[lbl," base ",string col; got col; exp_rec col; 1e-12];
   }[lbl;got;exp_rec] each base_cols;
  {[lbl;got;exp_rec;s;col]
    .tst.assert_approx[lbl," ",string col; got col; exp_rec col; 1e-10];
    .thts2._check_coherence[lbl; got; s; col; 1e-9];
   }[lbl;got;exp_rec;s] each rec_cols;

  / Single reconciler dict (unlisted) matches corresponding column from multi-reconciler call
  r0:first recs;
  got1:.hts.reconcile[yhat; s; tags; r0; opts];
  m0:`$first c`models;
  c0:`$(string m0),"_",string r0`name;
  .tst.assert_approx[lbl," single reconciler matches multi"; got1 c0; got c0; 1e-12];

  / Row-scrambled yhat produces identical aligned result
  got_rev:.hts.reconcile[reverse yhat; s; tags; r0; opts];
  .tst.assert_equal[lbl," scrambled yhat aligns ids"; got_rev`id; got1`id];
  .tst.assert_equal[lbl," scrambled yhat aligns ds"; got_rev`ds; got1`ds];
  .tst.assert_approx[lbl," scrambled yhat values match"; got_rev c0; got1 c0; 1e-12];
 };

.tst.assert["tieout hts_single cases non-empty"; 0<count .thts2.ref`cases];
.thts2._run_case each .thts2.ref`cases;
