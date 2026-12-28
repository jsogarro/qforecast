/ run_all.q — Master test runner for qforecast (kdb+ 4.1 and PeachQ >= 0.94)
/ Usage: q test/run_all.q
/ Exit code: 0 = all pass (with optional known PeachQ skips), 1 = any fail or load error

.tst._load_file:{[p]
  s:hsym `$$["/"=first p;p;"./",p];
  if[not -11h=type key s; -2 "ERROR: cannot load ",p," (No such file or directory)"; exit 1];
  r:$[not any p in " \t\n\r";
    @[{system "l ",x;`ok}; $[("/"=first p) or p like "./*";p;"./",p]; {x}];
    [f:string last ` vs s;
     if[any " "=f; -2 "ERROR: space in filename unsupported: ",p; exit 1];
     d:{$[count x;x;enlist "/"]} 1_string first ` vs s;
     o:system "cd";
     if[any (p,o) in "\t\n\r"; -2 "ERROR: control whitespace in path: ",p; exit 1];
     cd:{system "cd ",($["/"=first x;"";"./"]),($[x~enlist "/";"";x]),"/."};
     cd d; res:@[{system "l ",x;`ok};f;{x}]; cd o; res]];
  if[not r~`ok; -2 "ERROR: failed loading ",p,": ",r; exit 1];
 };

/ Optionally load qstats silently if QSTATS_LIB is set
{[p]
  if[0<count p;
    q0:getenv `QSTATS_QUIET;
    setenv[`QSTATS_QUIET;enlist "1"];
    .tst._load_file p;
    setenv[`QSTATS_QUIET;q0]];
 } getenv `QSTATS_LIB;

/ Load qforecast core (QFORECAST_LIB overrides default q/load.q)
.tst.core_path:{$[count x;x;"q/load.q"]} getenv `QFORECAST_LIB;
.tst._load_file .tst.core_path;

/ Engine detection and known PeachQ gaps
.tst.is_peachq:@[{10h=type .pq.version};::;{0b}];
.tst.known_gaps:();
.tst._gaps_file:hsym `$"test/peachq-known-gaps.txt";
if[.tst.is_peachq and -11h=type key .tst._gaps_file;
  .tst.known_gaps:{
    ls:read0 .tst._gaps_file;
    ls:{$[count x; $[last[x]="\r"; -1_x; x]; x]} each ls;
    ls:ls where {(0<count x) and not "#" = first x} each ls;
    {first "\t" vs x} each ls
   }[];
 ];

/ Test framework
.tst.pass:0;
.tst.fail:0;
.tst.skip:0;
.tst.failures:();
.tst.cases:();
.tst.seen_gaps:();

.tst._record:{[nm;ok;detail]
  gap:.tst.is_peachq and any .tst.known_gaps~\:nm;
  if[gap; .tst.seen_gaps,:enlist nm];
  $[ok;
    $[gap;
      [.tst.fail+:1;
       .tst.failures,:enlist nm;
       .tst.cases,:enlist (nm;`fail;"UNEXPECTED PASS (remove from peachq-known-gaps.txt)");
       -1 "  FAIL: ",nm," UNEXPECTED PASS (remove from peachq-known-gaps.txt)"];
      [.tst.pass+:1;
       .tst.cases,:enlist (nm;`pass;"");
       -1 "  PASS: ",nm]];
    $[gap;
      [.tst.skip+:1;
       .tst.cases,:enlist (nm;`skip;detail);
       -1 "  SKIP (PeachQ gap): ",nm];
      [.tst.fail+:1;
       .tst.failures,:enlist nm;
       .tst.cases,:enlist (nm;`fail;detail);
       -1 "  FAIL: ",nm,$[0<count detail;" ",detail;""]]]]
 };

.tst._throws_msg:{[f] @[{x[];""};f;{x}]};
.tst._is_invalid_arg_msg:{[msg] msg like "invalid_arg:*"};

.tst.assert:{[nm;cond]
  .tst._record[nm; 1b~cond; ""]
 };

.tst.assert_equal:{[nm;actual;expected]
  .tst._record[nm; actual~expected; "actual=",(-3!actual)," expected=",-3!expected]
 };

.tst._approx_num_atom:{[a;e;tol]
  ta:type a; te:type e;
  if[not (ta in -5 -6 -7 -8 -9h) and te in -5 -6 -7 -8 -9h; :0b];
  if[(ta in -5 -6 -7h) and (te in -5 -6 -7h) and tol<1f;
    if[(null a) or null e; :(null a) and null e];
    if[(a in (0Wh;-0Wh;0Wi;-0Wi;0W;-0W)) or e in (0Wh;-0Wh;0Wi;-0Wi;0W;-0W); :(`float$a)=`float$e];
    :(`long$a)=`long$e];
  af:`float$a; ef:`float$e;
  $[null ef; null af;
    null af; 0b;
    0w=abs ef; af=ef;
    0w=abs af; 0b;
    [d:abs af-ef; (not null d) and tol>=d]]
 };

.tst._approx_ok:{[actual;expected;tol]
  if[not (type tol) in -5 -6 -7 -8 -9h; :0b];
  if[not (not null tol) and (tol>=0f) and tol<0w; :0b];
  ta:type actual; te:type expected;
  if[(ta in -5 -6 -7 -8 -9h) and te in -5 -6 -7 -8 -9h;
    :.tst._approx_num_atom[actual;expected;tol]];
  if[(ta in 5 6 7 8 9h) and te in 5 6 7 8 9h;
    if[not (count actual)=count expected; :0b];
    if[0=count actual; :1b];
    :all .tst._approx_num_atom[;;tol]'[actual;expected]];
  if[(0h=ta) and 0h=te;
    if[not (count actual)=count expected; :0b];
    if[0=count actual; :0b];
    if[not all ((type each actual) in 5 6 7 8 9h) and (type each expected) in 5 6 7 8 9h; :0b];
    :all .tst._approx_ok[;;tol]'[actual;expected]];
  0b
 };

.tst.assert_approx:{[nm;actual;expected;tol]
  .tst._record[nm; .tst._approx_ok[actual;expected;tol];
    "actual=",(-3!actual)," expected=",(-3!expected)," tol=",string tol]
 };

.tst.assert_throws:{[nm;f]
  msg:.tst._throws_msg f;
  .tst._record[nm; .tst._is_invalid_arg_msg msg;
    $[0=count msg;"(expected signal)";"(unexpected signal: ",msg,")"]]
 };

.tst.assert_throws_like:{[nm;f;pat]
  msg:.tst._throws_msg f;
  .tst._record[nm; (.tst._is_invalid_arg_msg msg) and msg like pat;
    $[0=count msg;"(expected signal)";"(unexpected signal: ",msg,")"]]
 };

.tst._xml_esc:{[s]
  s:s where (32<="i"$s) or ("i"$s) in 9 10 13;
  s:ssr[s;"&";"&amp;"];
  s:ssr[s;"<";"&lt;"];
  s:ssr[s;">";"&gt;"];
  ssr[s;"\"";"&quot;"]
 };

.tst._write_junit:{[path]
  tot:string .tst.pass+.tst.fail+.tst.skip;
  fl:string .tst.fail;
  sk:string .tst.skip;
  hdr:"<testsuite name=\"qforecast\" tests=\"",tot,"\" failures=\"",fl,"\" skipped=\"",sk,"\">";
  body:{[c]
    nm:.tst._xml_esc c 0; st:c 1; dt:.tst._xml_esc c 2;
    $[st=`pass; "  <testcase name=\"",nm,"\"/>";
      st=`skip; "  <testcase name=\"",nm,"\"><skipped message=\"",dt,"\"/></testcase>";
      "  <testcase name=\"",nm,"\"><failure message=\"",dt,"\"/></testcase>"]
   } each .tst.cases;
  lines:(enlist "<?xml version=\"1.0\" encoding=\"UTF-8\"?>"; enlist hdr; body; enlist "</testsuite>");
  (hsym `$path) 0: raze lines;
 };

-1 "\n=== qforecast Test Suite ===\n";

/ Run test_require.q first, then reload .tst.core_path so manifest-loading tests
/ cannot leave a repo copy shadowing QFORECAST_LIB for subsequent suites.
.tst._load_file "test/unit/test_require.q";
.tst._load_file .tst.core_path;

/ Registered test files (every load is trapped so syntax/load errors exit 1)
.tst._load_file each (
  "test/tieout/test_panel.q";
  "test/unit/test_panel.q";
  "test/tieout/test_metrics.q";
  "test/unit/test_metrics.q";
  "test/tieout/test_driver.q";
  "test/unit/test_model.q";
  "test/tieout/test_cv.q";
  "test/unit/test_cv.q";
  "test/tieout/test_conformal.q";
  "test/unit/test_conformal.q";
  "test/tieout/test_transform.q";
  "test/unit/test_transform.q";
  "test/tieout/test_simulate.q";
  "test/unit/test_scale.q");

/ Load qforecast.sf after core-only tests (keeps test_conformal_core_only strict)
.tst._load_file {$[count x;x;"sf/q/load.q"]} getenv `QFORECAST_SF_LIB;

.tst._load_file each (
  "test/tieout/test_sf_baseline.q";
  "test/unit/test_sf_baseline.q";
  "test/tieout/test_sf_ses.q";
  "test/unit/test_sf_ses.q";
  "test/unit/test_sf_intermittent.q";
  "test/tieout/test_sf_intermittent.q";
  "test/unit/test_sf_garch.q";
  "test/tieout/test_sf_garch.q");

/ Load qforecast.hts
.tst._load_file {$[count x;x;"hts/q/load.q"]} getenv `QFORECAST_HTS_LIB;

.tst._load_file each (
  "test/tieout/test_hts_aggregate.q";
  "test/unit/test_hts_aggregate.q";
  "test/tieout/test_hts_single.q";
  "test/unit/test_hts_single.q";
  "test/tieout/test_hts_mintrace.q";
  "test/unit/test_hts_mintrace.q";
  "test/tieout/test_hts_temporal.q";
  "test/unit/test_hts_temporal.q");

/ Snapshot .fc keys and function values before loading qforecast.mlf (for test_mlf_uses_core_transforms)
.tst._fc_keys_before_mlf:asc key .fc;
.tst._fc_vals_before_mlf:-8!.fc .tst._fc_keys_before_mlf except (`$"_registry"),`$"_warnings";

/ Load qforecast.mlf
.tst._load_file {$[count x;x;"mlf/q/load.q"]} getenv `QFORECAST_MLF_LIB;

.tst._load_file each (
  "test/tieout/test_mlf_lag_transforms.q";
  "test/unit/test_mlf_lag_transforms.q";
  "test/tieout/test_mlf_preprocess.q";
  "test/unit/test_mlf_preprocess.q");

/ Load qforecast.prophet
.tst._load_file {$[count x;x;"prophet/q/load.q"]} getenv `QFORECAST_PROPHET_LIB;

.tst._load_file each (
  "test/tieout/test_prophet_trend.q";
  "test/unit/test_prophet_trend.q";
  "test/tieout/test_prophet_features.q";
  "test/unit/test_prophet_features.q";
  "test/tieout/test_prophet_logpost.q";
  "test/unit/test_prophet_logpost.q";
  "test/tieout/test_prophet_fit.q";
  "test/unit/test_prophet_fit.q";
  "test/tieout/test_prophet_util.q";
  "test/unit/test_prophet_util.q");

/ Fail on stale peachq-known-gaps.txt entries that did not match any test
if[.tst.is_peachq and 0<count .tst.known_gaps;
  .tst._stale:.tst.known_gaps where not {any .tst.seen_gaps~\:x} each .tst.known_gaps;
  {[g]
    .tst.fail+:1;
    .tst.failures,:enlist "stale peachq-known-gaps.txt entry: ",g;
    .tst.cases,:enlist ("stale peachq-known-gaps.txt entry: ",g; `fail; "not matched by any test");
    -1 "  FAIL: stale peachq-known-gaps.txt entry: ",g;
   } each .tst._stale];

if[0<count jpath:getenv `JUNIT_XML; .tst._write_junit jpath];

-1 "\n============================================================";
-1 "  RESULTS: ",string[.tst.pass]," passed, ",string[.tst.fail]," failed",
   $[0<.tst.skip;", ",string[.tst.skip]," skipped";""];
if[0<.tst.fail; -1 "  FAILURES: ",", " sv .tst.failures];
-1 "============================================================";

exit $[0=.tst.fail;0;1];
