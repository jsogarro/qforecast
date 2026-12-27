/ Unit tests for .fc.validate and .fc.require

-1 "unit: .fc.validate & .fc.require";

.tst.assert["validate passes on 1b"; @[{.fc.validate[1b;"x"];1b};::;{0b}]];
.tst.assert_throws["validate signals invalid_arg on 0b"; {.fc.validate[0b;"bad input"]}];
.tst.assert_equal["validate exact message"; @[{.fc.validate[0b;"bad input"];""};::;{x}]; "invalid_arg: bad input"];

.tst.assert_equal["require empty symbol list returns 1b"; .fc.require[`qstats;0#`]; 1b];
.tst.assert_equal["require empty generic list returns 1b"; .fc.require[`qstats;()]; 1b];
.tst.assert_equal["require existing symbol atom returns 1b"; .fc.require[`qforecast;`.fc.require]; 1b];
.tst.assert_equal["require existing symbol list returns 1b"; .fc.require[`qforecast;`.fc.require`.fc.validate]; 1b];

.tst.assert_throws["require rejects non-symbol dep"; {.fc.require["qstats";`.fc.require]}];
.tst.assert_throws["require rejects symbol list dep"; {.fc.require[`a`b;`.fc.require]}];
.tst.assert_throws["require rejects non-symbol names"; {.fc.require[`qstats;1 2]}];

/ Missing names when dependency has no symbols loaded
.t.miss_msg:@[{.fc.require[`qstats;`.no_such_ns.fn1`.no_such_ns.fn2];""};::;{x}];
.tst.assert["require missing names message lists missing symbols";
  .t.miss_msg like "qforecast needs qstats names: .no_such_ns.fn1 .no_such_ns.fn2 (*"];
.tst.assert["require missing names message includes install hint";
  0<count ss[.t.miss_msg;"install qstats >= "]];

/ Partial dependency: some symbols present, one missing
.t.part_msg:@[{.fc.require[`qforecast;`.fc.require`.fc.no_such_fn];""};::;{x}];
.tst.assert["require partial dep names missing symbol";
  .t.part_msg like "qforecast needs qforecast names: .fc.no_such_fn (found qforecast without them;*"];

/ When qstats is loaded (detected via .dist.qnorm), require succeeds for qstats core names
if[@[{value `.dist.qnorm;1b};::;{0b}];
  .tst.assert_equal["require qstats core names succeeds when qstats loaded";
    .fc.require[`qstats;`.dist.qnorm`.lm.fit]; 1b];
  .t.qs_part:@[{.fc.require[`qstats;`.dist.qnorm`.ts.ets];""};::;{x}];
  .tst.assert["require qstats missing future name reports partial load";
    .t.qs_part like "qforecast needs qstats names: .ts.ets (found qstats without them; install qstats >= *)"];
 ];

/ _dep_present detects loaded packages even when all requested symbols are absent
.tst.assert_equal["_dep_present detects loaded qforecast without present names";
  .fc._dep_present[`qforecast; enlist `.fc.no_such_fn]; 1b];
.tst.assert_equal["_dep_present detects loaded qforecast.fc subpackage";
  .fc._dep_present[`qforecast.fc; enlist `.fc.no_such_fn]; 1b];
.t.qfc_only_miss:@[{.fc.require[`qforecast; enlist `.fc.no_such_fn];""};::;{x}];
.tst.assert["require on loaded qforecast with all-missing names reports found without them";
  .t.qfc_only_miss like "qforecast needs qforecast names: .fc.no_such_fn (found qforecast without them;*"];

/ q/load.q handles "tag": null with "commit" in qpkg.json without 'type in .fc.require
.t._test_null_tag_qpkg:{[]
  d0:.fc._deps; r0:.fc._registry;
  td:"/tmp/qfc_nulltag_",string .z.i;
  system "rm -rf ",td;
  system "mkdir -p ",td;
  system "cp -R q ",td,"/q";
  (hsym `$td,"/qpkg.json") 0: enlist "{\"name\":\"qforecast\",\"dependencies\":{\"qstats\":{\"git\":\"https://example.com/qstats\",\"commit\":\"deadbeef1234\",\"tag\":null,\"sha256\":null}}}";
  res:@[{system "l ",x,"/q/load.q"; `ok}; td; {(`err; x)}];
  pin:.fc._dep_pin `qstats;
  msg:@[{.fc.require[`qstats; enlist `.no_such_ns.fn]; ""}; ::; {x}];
  .fc._deps:d0; .fc._registry:r0;
  system "rm -rf ",td;
  .tst.assert_equal["load.q with null tag and commit loads cleanly"; res; `ok];
  .tst.assert_equal["load.q null tag falls back to commit string"; pin; "deadbeef1234"];
  .tst.assert["require with null-tag commit pin formats message without type error";
    msg like "qforecast needs qstats names: .no_such_ns.fn (*install qstats >= deadbeef1234)"];
 };
.t._test_null_tag_qpkg[];

/ .tst._approx_ok numeric type, infinity, 2D matrix, and null hardening
.tst.assert_equal["assert_approx rejects string vs float"; .tst._approx_ok["abc"; 97 98 99f; 1e-12]; 0b];
.tst.assert_equal["assert_approx rejects date vs float"; .tst._approx_ok[2000.01.02; 1f; 1e-12]; 0b];
.tst.assert_equal["assert_approx matches 0w vs 0w"; .tst._approx_ok[0w; 0w; 1e-12]; 1b];
.tst.assert_equal["assert_approx rejects 0w vs -0w"; .tst._approx_ok[0w; -0w; 1e-12]; 0b];
.tst.assert_equal["assert_approx rejects 0w vs 0n"; .tst._approx_ok[0w; 0n; 1e-12]; 0b];
.tst.assert_equal["assert_approx matches 2D numeric matrices"; .tst._approx_ok[(1 2f; 3 4f); (1 2f; 3 4f); 1e-12]; 1b];
.tst.assert_equal["assert_approx rejects 2D matrix with 0n mismatch"; .tst._approx_ok[(1 0nf; 3 4f); (1 2f; 3 4f); 1e-12]; 0b];
.tst.assert_equal["assert_approx rejects infinite tol 0w"; .tst._approx_ok[1f; 100f; 0w]; 0b];
.tst.assert_equal["assert_approx rejects negative tol"; .tst._approx_ok[1f; 1f; -1e-12]; 0b];
.tst.assert_equal["assert_approx rejects null tol"; .tst._approx_ok[1f; 1f; 0n]; 0b];
.tst.assert_equal["assert_approx rejects untyped empty ()"; .tst._approx_ok[(); (); 1e-12]; 0b];
.tst.assert_throws_like["assert_throws_like matches specific invalid_arg message";
  {.fc.validate[0b; "specific guard token"]}; "*specific guard token*"];

/ _dep_present qlearn and unknown dep branches + q/load.q "ref"-only and "pinned" fallbacks
.tst.assert_equal["_dep_present qlearn false when .ql absent";
  .fc._dep_present[`qlearn; enlist `.ql.no_such]; `ql in key `];
.tst.assert_equal["_dep_present unknown dep false when ns absent";
  .fc._dep_present[`no_such_dep_xyz; enlist `.no_such_dep_xyz.fn]; 0b];
.t._test_ref_and_pinned_qpkg:{[]
  d0:.fc._deps; r0:.fc._registry;
  td:"/tmp/qfc_refpin_",string .z.i;
  system "rm -rf ",td;
  system "mkdir -p ",td;
  system "cp -R q ",td,"/q";
  (hsym `$td,"/qpkg.json") 0: enlist "{\"name\":\"qforecast\",\"dependencies\":{\"qstats\":{\"git\":\"https://example.com/qstats\",\"ref\":\"abc12345ref\"},\"other\":{\"git\":\"https://example.com/other\"}}}";
  res:@[{system "l ",x,"/q/load.q"; `ok}; td; {(`err; x)}];
  pin_qs:.fc._dep_pin `qstats;
  pin_ot:.fc._dep_pin `other;
  .fc._deps:d0; .fc._registry:r0;
  system "rm -rf ",td;
  .tst.assert_equal["load.q ref-only manifest loads cleanly"; res; `ok];
  .tst.assert_equal["load.q falls back to ref field"; pin_qs; "abc12345ref"];
  .tst.assert_equal["load.q falls back to pinned when no tag/commit/ref"; pin_ot; "pinned"];
 };
.t._test_ref_and_pinned_qpkg[];

/ Phase 3 edge cases: .fc.register late-loaded dependency delegates to ctor;
/ _approx_ok distinguishes adjacent large longs at tol < 1
.t._test_late_register:{[]
  r0:.fc._registry;
  ok0:.fc.register[`fc; `tmp_late_fn; enlist `.qfc_late_dep.x; {[v] v+100}];
  msg0:@[{.fc.tmp_late_fn 5; ""}; ::; {x}];
  .qfc_late_dep.x:1;
  res1:@[{.fc.tmp_late_fn 5}; ::; {(`err; x)}];
  ![`.fc; (); 0b; enlist `tmp_late_fn];
  ![`.; (); 0b; enlist `qfc_late_dep];
  .fc._registry:r0;
  .tst.assert_equal["register returns 0b when dep absent"; ok0; 0b];
  .tst.assert["register stub signals missing dep before load"; msg0 like "*needs: .qfc_late_dep.x*"];
  .tst.assert_equal["register stub invokes ctor once dep loads later"; res1; 105];
 };
.t._test_late_register[];

.tst.assert_equal["assert_approx rejects adjacent large longs at tol 0";
  .tst._approx_ok[9007199254740993; 9007199254740992; 0f]; 0b];
.tst.assert_equal["assert_approx rejects adjacent large longs at tol 1e-12";
  .tst._approx_ok[9007199254740993; 9007199254740992; 1e-12]; 0b];
.tst.assert_equal["assert_equal exact large longs pass assert_approx at tol 0";
  .tst._approx_ok[9007199254740993; 9007199254740993; 0f]; 1b];
