#!/bin/sh
# PeachQ packaging and runner tests for qforecast (PeachQ >= 0.94):
# - `use`qforecast` smoke test and export-vs-\l parity
# - space in QPATH
# - `use`qforecast` + `use`qstats` together
# - test/run_all.q passes, exits non-zero on syntax error, handles peachq-known-gaps.txt
# Usage: PEACHQ_Q=/path/to/q QSTATS_DIR=/path/to/qstats sh test/packaging/run_peachq.sh
set -u
unset CDPATH
PQ=${PEACHQ_Q:-${QCMD:-}}
: "${PQ:?set PEACHQ_Q or QCMD to the PeachQ q binary}"
W=$(cd "$(dirname "$0")/../.." && pwd -P) || exit 1
if [ -n "${QSTATS_DIR:-}" ] && [ -d "$QSTATS_DIR" ]; then
  QSTATS_DIR=$(cd "$QSTATS_DIR" && pwd -P) || exit 1
fi
T=$(mktemp -d) && T=$(cd "$T" && pwd -P) || exit 1
case $T in
  *" "*|*"	"*)
    rm -rf "$T"
    T=$(mktemp -d /tmp/qfc-pq.XXXXXX) && T=$(cd "$T" && pwd -P) || exit 1
    ;;
esac
[ -n "$T" ] && [ -d "$T" ] || exit 1
trap 'rm -rf "$T"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP
trap 'exit 141' PIPE
pass=0; fail=0

check(){
  nm=$1; dir=$2; want=$3; shift 3
  out=$(cd "$dir" && "$@" </dev/null 2>&1); rc=$?
  if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q -- "$want"; then pass=$((pass+1)); echo "  PASS: $nm"
  else fail=$((fail+1)); echo "  FAIL: $nm (rc=$rc)"; printf '%s\n' "$out" | head -8 | sed 's/^/        /'; fi
}
check_exact(){
  nm=$1; dir=$2; want=$3; shift 3
  out=$(cd "$dir" && { "$@" </dev/null 2>&1; r=$?; printf x; exit "$r"; }); rc=$?
  want_x=$(printf '%s\nx' "$want")
  if [ "$rc" -eq 0 ] && [ "$out" = "$want_x" ]; then pass=$((pass+1)); echo "  PASS: $nm"
  else fail=$((fail+1)); echo "  FAIL: $nm (rc=$rc)"; printf '%s\n' "${out%x}" | head -8 | sed 's/^/        /'; fi
}
check_val(){
  nm=$1; want=$2; val=$3
  if printf '%s\n' "$val" | grep -q -- "$want"; then pass=$((pass+1)); echo "  PASS: $nm"
  else fail=$((fail+1)); echo "  FAIL: $nm"; printf '%s\n' "$val" | head -8 | sed 's/^/        /'; fi
}
sha256_file(){
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | awk '{print $1}'
  else shasum -a 256 "$1" | awk '{print $1}'; fi
}

mkdir -p "$T/mod/qforecast" "$T/mod sp/qforecast" "$T/other" "$T/repo"
for d in "$T/mod/qforecast" "$T/mod sp/qforecast" "$T/repo"; do
  for f in q sf hts mlf prophet init.q qpkg.json VERSION test; do
    [ -e "$W/$f" ] && cp -R "$W/$f" "$d/"
  done
done
if [ -n "${QSTATS_DIR:-}" ] && [ -f "$QSTATS_DIR/init.q" ]; then
  mkdir -p "$T/mod/qstats"
  cp -R "$QSTATS_DIR/src" "$QSTATS_DIR/init.q" "$T/mod/qstats/"
fi
cp "$W/test/packaging/use_smoke.q" "$T/use_smoke.q"

echo "== PeachQ module entry"
check_exact "use\`qforecast loads quietly and exports .fc and .fcm" "$T/other" "USE SMOKE OK" \
  env QPATH="$T/mod" "$PQ" "$T/use_smoke.q"

check_exact "use\`qforecast works with space in QPATH and preserves cwd" "$T/other" "USE SMOKE OK" \
  env QPATH="$T/mod sp" "$PQ" "$T/use_smoke.q"

cat <<'EOF' > "$T/use_sf_smoke.q"
.t.cwd:system "cd";
.t.sf:use`qforecast.sf;
{
  m:.t.sf;
  m2:use`qforecast.sf;
  ok:all (
    m~m2;
    (asc key m)~asc key .sf;
    `rwd~(.t.sf.rwd[()!()])`alias;
    `historic_average~(.t.sf.historic_average[()!()])`alias;
    `window_average~(.t.sf.window_average[(enlist `window_size)!enlist 3])`alias;
    `seasonal_window_average~(.t.sf.seasonal_window_average[`season_length`window_size!(4;2)])`alias;
    `constant~(.t.sf.constant[(enlist `constant)!enlist 5f])`alias;
    `zero~(.t.sf.zero[()!()])`alias;
    `nan~(.t.sf.nan[()!()])`alias;
    `naive~(.t.sf.naive[()!()])`alias;
    `seasonal_naive~(.t.sf.seasonal_naive[(enlist `season_length)!enlist 4])`alias;
    `ses~(.t.sf.ses[(enlist `alpha)!enlist 0.3])`alias;
    `ses_opt~(.t.sf.ses_opt[()!()])`alias;
    `seasonal_es~(.t.sf.seasonal_es[`season_length`alpha!(3;0.5)])`alias;
    `seasonal_es_opt~(.t.sf.seasonal_es_opt[(enlist `season_length)!enlist 3])`alias;
    `croston~(.t.sf.croston[()!()])`alias;
    `croston_opt~(.t.sf.croston_opt[()!()])`alias;
    `croston_sba~(.t.sf.croston_sba[()!()])`alias;
    `adida~(.t.sf.adida[()!()])`alias;
    `imapa~(.t.sf.imapa[()!()])`alias;
    `tsb~(.t.sf.tsb[`alpha_d`alpha_p!0.2 0.3])`alias;
    all 1e-12>abs ((.fc.forecast[enlist .t.sf.seasonal_es[`season_length`alpha!(3;0.5)];
      ([] id:8#`s0; ds:2020.01.01+til 8; y:1f+til 8); 3; ()!()])`seasonal_es)-4.5 5.5 6.5;
    .t.cwd~system "cd"
  );
  -1 $[ok;"USE SF OK";"USE SF FAIL"];
  exit $[ok;0;1];
 }[];
EOF
check_exact "use\`qforecast.sf loads quietly, auto-loads core, exports .sf" "$T/other" "USE SF OK" \
  env QPATH="$T/mod" "$PQ" "$T/use_sf_smoke.q"

check_exact "use\`qforecast.sf works with space in QPATH and preserves cwd" "$T/other" "USE SF OK" \
  env QPATH="$T/mod sp" "$PQ" "$T/use_sf_smoke.q"

cat <<'EOF' > "$T/use_hts_smoke.q"
.t.cwd:system "cd";
.t.hts:use`qforecast.hts;
{
  m:.t.hts;
  m2:use`qforecast.hts;
  ht:([] Country:`A`A; State:`S1`S2; ds:2021.01.01 2021.01.01; y:10 20f);
  hr:.t.hts.aggregate[ht; (enlist `Country; `Country`State); ()!()];
  yh:([] id:(hr`S)`ids; ds:3#2021.02.01; m:35 12 18f);
  rec:.t.hts.reconcile[yh; hr`S; hr`tags;
    (.t.hts.bottom_up[]; .t.hts.top_down[(enlist `method)!enlist `forecast_proportions];
     .t.hts.middle_out[`middle_level`top_down_method!(`Country; `average_proportions)]);
    (enlist `fitted)!enlist hr`Y];
  ok:all (
    m~m2;
    (asc key m)~asc key .hts;
    `Y`S`tags~key hr;
    1b~.t.hts.is_strictly_hierarchical[hr`S; hr`tags];
    (hr`S)~.t.hts.from_dense[.t.hts.smatrix hr`S; (hr`S)`ids];
    30 12 18f~rec`m_bottom_up;
    (not any null rec`m_top_down_forecast_proportions) and all 1e-12>abs (rec`m_top_down_forecast_proportions)-35 14 21f;
    (not any null rec`m_middle_out_Country_average_proportions) and all 1e-12>abs (rec`m_middle_out_Country_average_proportions)-(35f; 35f%3f; 70f%3f);
    .t.cwd~system "cd"
  );
  -1 $[ok;"USE HTS OK";"USE HTS FAIL"];
  exit $[ok;0;1];
 }[];
EOF
check_exact "use\`qforecast.hts loads quietly, auto-loads core, exports .hts" "$T/other" "USE HTS OK" \
  env QPATH="$T/mod" "$PQ" "$T/use_hts_smoke.q"

check_exact "use\`qforecast.hts works with space in QPATH and preserves cwd" "$T/other" "USE HTS OK" \
  env QPATH="$T/mod sp" "$PQ" "$T/use_hts_smoke.q"

cat <<'EOF' > "$T/use_mlf_smoke.q"
.t.cwd:system "cd";
.t.mlf:use`qforecast.mlf;
{
  m:.t.mlf;
  m2:use`qforecast.mlf;
  ctx:`y`X!(10 20 30 40f; (enlist `p)!enlist `A`B`A`B);
  sp:.t.mlf.rolling_mean[2; ()!()];
  r:.t.mlf._apply_lag_tfm[sp; 1; ctx];
  u:.t.mlf._update_lag_tfm[sp; r`state; 50f; ()!()];
  mt:([] id:4#`a; ds:2020.01.01+til 4; y:10 12 15 19f);
  mfc:.t.mlf.forecaster[(); `freq`lags`date_features`target_transforms!(1D00:00:00; enlist 1; enlist `dayofweek; enlist .t.mlf.differences 1)];
  mpp:.t.mlf.preprocess[mfc; mt; (enlist `dropna)!enlist 1b];
  ok:all (
    m~m2;
    (asc key m)~asc key .mlf;
    `rolling_mean_lag1_window_size2~r`name;
    (0n 0n 15 25f)~r`values;
    35f~u`value;
    `id`ds`y`lag1`dayofweek~cols mpp;
    3 4f~mpp`y;
    2 3f~mpp`lag1;
    .t.cwd~system "cd"
  );
  -1 $[ok;"USE MLF OK";"USE MLF FAIL"];
  exit $[ok;0;1];
 }[];
EOF
check_exact "use\`qforecast.mlf loads quietly, auto-loads core, exports .mlf" "$T/other" "USE MLF OK" \
  env QPATH="$T/mod" "$PQ" "$T/use_mlf_smoke.q"

check_exact "use\`qforecast.mlf works with space in QPATH and preserves cwd" "$T/other" "USE MLF OK" \
  env QPATH="$T/mod sp" "$PQ" "$T/use_mlf_smoke.q"

cat <<'EOF' > "$T/use_prophet_smoke.q"
.t.cwd:system "cd";
.t.p:use`qforecast.prophet;
{
  m:.t.p;
  m2:use`qforecast.prophet;
  pt:([] ds:2020.01.01+til 10; y:10f+2f*til 10; x1:1f+til 10; flag:10#10b);
  pm:.t.p.model[`n_changepoints`holidays!(3; ([] holiday:enlist `promo; ds:enlist 2020.01.05))];
  pm:.t.p.add_seasonality[pm; `custom_w; 7f; 2; (enlist `condition_name)!enlist `flag];
  pm:.t.p.add_regressor[pm; `x1; (enlist `prior_scale)!enlist 3f];
  psr:.t.p._setup[pm; pt; 1b];
  pfm:.t.p._changepoints[.t.p._auto_seasonalities[psr`model]];
  pfr:.t.p._features[pfm; psr`df];
  pig:.t.p._init_growth[pfm; psr`df];
  pfm[`params]:`k`m`delta!(pig`k; pig`m; (count pfm`changepoints_t)#0f);
  p_lin:.t.p.piecewise_linear[0 0.5 1f; 0#0f; 2f; 3f; 0#0f];
  p_log:.t.p.piecewise_logistic[enlist 0.5; enlist 10f; 0#0f; 2f; 0.5; 0#0f];
  pdat:.t.p._data[pm; pt];
  ppar:.t.p._init_par[pdat`model; pdat];
  plp:.t.p.logpost[pdat; ppar];
  pg:.t.p.logpost_grad[pdat; ppar];
  ok:all (
    m~m2;
    (asc key m)~asc key .prophet;
    `linear~pm`growth;
    28f~pfm`y_scale;
    3=count pfm`changepoints;
    (not any null p_lin) and all 1e-12>abs p_lin-3 4 5f;
    (not any null p_log) and all 1e-12>abs p_log-enlist 5f;
    2 2f~.t.p.flat_trend[0 1f; 2f];
    all 1e-10>abs .t.p.predict_trend[pfm; ([] ds:pt`ds; x1:pt`x1; flag:pt`flag)]-pt`y;
    (10; 4)~(count .t.p.fourier_series[pt`ds; 7f; 2]; count first .t.p.fourier_series[pt`ds; 7f; 2]);
    (`custom_w_delim_1`custom_w_delim_2`custom_w_delim_3`custom_w_delim_4,(`$"promo_delim_+0"),`x1)~pfr`cols;
    (not null plp) and 0w>abs plp;
    `k`m`delta`sigma_obs`beta~key pg;
    .t.cwd~system "cd"
  );
  -1 $[ok;"USE PROPHET OK";"USE PROPHET FAIL"];
  exit $[ok;0;1];
 }[];
EOF
check_exact "use\`qforecast.prophet loads quietly, auto-loads core, exports .prophet" "$T/other" "USE PROPHET OK" \
  env QPATH="$T/mod" "$PQ" "$T/use_prophet_smoke.q"

check_exact "use\`qforecast.prophet works with space in QPATH and preserves cwd" "$T/other" "USE PROPHET OK" \
  env QPATH="$T/mod sp" "$PQ" "$T/use_prophet_smoke.q"

if [ -f "$T/mod/qstats/init.q" ]; then
  cat <<'EOF' > "$T/both_use.q"
.t.qs:use`qstats;
.t.fc:use`qforecast;
ok:all (1b~.t.fc.fc.require[`qstats;`.dist.qnorm`.lm.fit]; 1e-6>abs 0.5-.t.qs.dist.pnorm[0f;0f;1f]);
-1 $[ok;"BOTH OK";"BOTH FAIL"];
exit $[ok;0;1];
EOF
  check_exact "use\`qstats and use\`qforecast work together quietly" "$T/other" "BOTH OK" \
    env QPATH="$T/mod" "$PQ" "$T/both_use.q"

  if [ -f "$W/scripts/install.sh" ]; then
    qstats_top=""
    if command -v git >/dev/null 2>&1; then
      qstats_top=$(git -C "$QSTATS_DIR" rev-parse --show-toplevel 2>/dev/null || true)
      [ -n "$qstats_top" ] && qstats_top=$(cd "$qstats_top" && pwd -P)
    fi
    if [ -n "$qstats_top" ] && [ "$qstats_top" = "$QSTATS_DIR" ]; then
      inst_out=$(cd "$W" && sh scripts/install.sh --dir "$T/mod_inst" --qstats-source "$QSTATS_DIR" 2>&1); inst_rc=$?
    else
      mkdir -p "$T/ci_src/qstats"
      cp -R "$QSTATS_DIR/src" "$QSTATS_DIR/init.q" "$T/ci_src/qstats/"
      (cd "$T/ci_src" && tar -czf "$T/qstats-ci.tar.gz" qstats)
      ci_sha=$(sha256_file "$T/qstats-ci.tar.gz")
      cat <<EOF > "$T/qpkg_inst.json"
{
  "name": "qforecast",
  "version": "0.1.0",
  "license": "MIT",
  "dependencies": {
    "qstats": {
      "archive_url": "file://$T/qstats-ci.tar.gz",
      "sha256": "$ci_sha"
    }
  }
}
EOF
      inst_out=$(cd "$W" && QPKG_JSON="$T/qpkg_inst.json" sh scripts/install.sh --dir "$T/mod_inst" 2>&1); inst_rc=$?
    fi
    inst_ok="FAIL rc=$inst_rc $(printf '%s\n' "$inst_out" | head -4)"
    [ "$inst_rc" -eq 0 ] && [ -f "$T/mod_inst/qforecast/init.q" ] && [ -f "$T/mod_inst/qforecast/sf/init.q" ] && [ -f "$T/mod_inst/qforecast/hts/init.q" ] && [ -f "$T/mod_inst/qforecast/mlf/init.q" ] && [ -f "$T/mod_inst/qforecast/prophet/init.q" ] && inst_ok=OK
    check_val "install.sh full install populates QPATH for PeachQ use" "^OK$" "$inst_ok"

    cat <<'EOF' > "$T/use_all_inst.q"
.t.qs:use`qstats;
.t.fc:use`qforecast;
.t.sf:use`qforecast.sf;
.t.hts:use`qforecast.hts;
.t.mlf:use`qforecast.mlf;
.t.p:use`qforecast.prophet;
ok:all (
  1b~.t.fc.fc.require[`qstats;`.dist.qnorm`.lm.fit`.opt.lbfgs];
  `garch~(.t.sf.garch[()!()])`alias;
  `arch~(.t.sf.arch[()!()])`alias;
  `min_trace_ols~(.t.hts.min_trace[(enlist `method)!enlist `ols])`name;
  `optimal_combination_ols~(.t.hts.optimal_combination[(enlist `method)!enlist `ols])`name;
  `rwd~(.t.sf.rwd[()!()])`alias;
  `bottom_up~(.t.hts.bottom_up[])`name;
  `lag1~.t.mlf.feature_name[.t.mlf.lag[]; 1];
  `linear~(.t.p.model[()!()])`growth
 );
-1 $[ok;"USE ALL OK";"USE ALL FAIL"];
exit $[ok;0;1];
EOF
    check_exact "install.sh full install loads all packages via use in PeachQ" "$T/other" "USE ALL OK" \
      env QPATH="$T/mod_inst" "$PQ" "$T/use_all_inst.q"
  fi
else
  fail=$((fail+1))
  echo "  FAIL: QSTATS_DIR must point to qstats checkout with init.q"
fi

echo "== manifest and version"
cat <<'EOF' > "$T/check_ver.q"
v:first read0 `:VERSION;
m:.j.k "\n" sv read0 `:qpkg.json;
ok:(v~m`version) and (0<count v) and m[`dependencies;`qstats;`ref]~"ae92a6c431d9659e579ecf6ed3643fe5c7055f67";
-1 $[ok;"VER OK";"VER FAIL ",-3!(v;m`version)];
exit $[ok;0;1];
EOF
check_exact "VERSION equals qpkg.json version on PeachQ" "$T/repo" "VER OK" "$PQ" "$T/check_ver.q"

echo "== PeachQ test runner"
if [ -f "$T/repo/test/run_all.q" ]; then
  check "test/run_all.q passes on PeachQ" "$T/repo" "RESULTS: [1-9][0-9]* passed, 0 failed" \
    env QPATH="$T/mod" QSTATS_LIB="$T/mod/qstats/src/load.q" JUNIT_XML="$T/junit.xml" "$PQ" test/run_all.q

  junit_ok="FAIL invalid junit.xml"
  if [ -s "$T/junit.xml" ]; then
    if command -v python3 >/dev/null 2>&1; then
      if python3 -c 'import sys, xml.etree.ElementTree as ET
root = ET.parse(sys.argv[1]).getroot()
assert root.tag == "testsuite"
assert int(root.attrib["failures"]) == 0
assert len(root.findall("testcase")) == int(root.attrib["tests"])' "$T/junit.xml" 2>/dev/null; then
        junit_ok=OK
      fi
    elif grep -q '<testsuite ' "$T/junit.xml" && grep -q 'failures="0"' "$T/junit.xml"; then
      junit_ok=OK
    fi
  fi
  check_val "test/run_all.q writes valid junit.xml" "^OK$" "$junit_ok"

  # Syntax error must exit non-zero
  mkdir -p "$T/bad_pq"
  cp -R "$T/repo/q" "$T/repo/sf" "$T/repo/hts" "$T/repo/mlf" "$T/repo/prophet" "$T/repo/qpkg.json" "$T/repo/VERSION" "$T/repo/test" "$T/bad_pq/"
  printf '(1+2\n' > "$T/bad_pq/test/unit/test_require.q"
  bad_out=$(cd "$T/bad_pq" && QSTATS_LIB="$T/mod/qstats/src/load.q" "$PQ" test/run_all.q </dev/null 2>&1); bad_rc=$?
  bad_ok="FAIL rc=$bad_rc $(printf '%s\n' "$bad_out" | head -2)"
  if [ "$bad_rc" -eq 1 ] && printf '%s\n' "$bad_out" | grep -Fq 'ERROR: failed loading test/unit/test_require.q:' && ! printf '%s\n' "$bad_out" | grep -q 'RESULTS:'; then
    bad_ok=OK
  fi
  check_val "test/run_all.q exits non-zero on syntax error in PeachQ" "^OK$" "$bad_ok"

  # Known-gaps list: skips a listed failing test
  mkdir -p "$T/gap_skip"
  cp -R "$T/repo/q" "$T/repo/sf" "$T/repo/hts" "$T/repo/mlf" "$T/repo/prophet" "$T/repo/qpkg.json" "$T/repo/VERSION" "$T/repo/test" "$T/gap_skip/"
  printf '.tst.assert["known_gap_fail";0b];\n' >> "$T/gap_skip/test/unit/test_require.q"
  printf 'known_gap_fail\thttps://github.com/peachq-org/peachq/issues/0\n' > "$T/gap_skip/test/peachq-known-gaps.txt"
  check "peachq-known-gaps.txt skips listed failing test on PeachQ" "$T/gap_skip" "passed, 0 failed, 1 skipped" \
    env QSTATS_LIB="$T/mod/qstats/src/load.q" "$PQ" test/run_all.q

  # Known-gaps list: fails when a listed test starts passing (prevents rot)
  mkdir -p "$T/gap_rot"
  cp -R "$T/repo/q" "$T/repo/sf" "$T/repo/hts" "$T/repo/mlf" "$T/repo/prophet" "$T/repo/qpkg.json" "$T/repo/VERSION" "$T/repo/test" "$T/gap_rot/"
  printf 'validate passes on 1b\thttps://github.com/peachq-org/peachq/issues/0\n' > "$T/gap_rot/test/peachq-known-gaps.txt"
  rot_out=$(cd "$T/gap_rot" && QSTATS_LIB="$T/mod/qstats/src/load.q" "$PQ" test/run_all.q </dev/null 2>&1); rot_rc=$?
  rot_ok="FAIL rc=$rot_rc $(printf '%s\n' "$rot_out" | grep -E 'UNEXPECTED PASS|RESULTS:' | head -2)"
  [ "$rot_rc" -ne 0 ] && printf '%s\n' "$rot_out" | grep -q "UNEXPECTED PASS" && rot_ok=OK
  check_val "peachq-known-gaps.txt fails when a listed test unexpectedly passes" "^OK$" "$rot_ok"

  # Known-gaps list: fails on stale entry matching no test
  mkdir -p "$T/gap_stale"
  cp -R "$T/repo/q" "$T/repo/sf" "$T/repo/hts" "$T/repo/mlf" "$T/repo/prophet" "$T/repo/qpkg.json" "$T/repo/VERSION" "$T/repo/test" "$T/gap_stale/"
  printf 'nonexistent_stale_test_name\thttps://github.com/peachq-org/peachq/issues/0\n' > "$T/gap_stale/test/peachq-known-gaps.txt"
  stale_out=$(cd "$T/gap_stale" && QSTATS_LIB="$T/mod/qstats/src/load.q" "$PQ" test/run_all.q </dev/null 2>&1); stale_rc=$?
  stale_ok="FAIL rc=$stale_rc $(printf '%s\n' "$stale_out" | grep -E 'stale|RESULTS:' | head -2)"
  [ "$stale_rc" -ne 0 ] && printf '%s\n' "$stale_out" | grep -q "stale peachq-known-gaps.txt entry" && stale_ok=OK
  check_val "peachq-known-gaps.txt fails on stale unmatched entry" "^OK$" "$stale_ok"
else
  fail=$((fail+1))
  echo "  FAIL: test/run_all.q missing"
fi

echo "== PeachQ multi-thread (-s 2) smoke"
cat <<'EOF' > "$T/s2_pq.q"
\l q/load.q
\l mlf/q/load.q
.t.ts:([] id:raze 10#/:`s0`s1`s2`s3; ds:40#2020.01.01+til 10; y:1f+til 40);
.t.ms:(.fc.naive[(enlist `alias)!enlist `m1]; .fc.naive[(enlist `alias)!enlist `m2]);
.t.sim_s0:.fc.simulate[.t.ms; .t.ts; 4; `n_paths`seed`threads!(20; 42; 0b)];
.t.sim_s1:.fc.simulate[.t.ms; .t.ts; 4; `n_paths`seed`threads`chunk!(20; 42; 1b; 1)];
.t.sim_s3:.fc.simulate[.t.ms; .t.ts; 4; `n_paths`seed`threads`chunk!(20; 42; 1b; 3)];
.t.sim_u:.fc.simulate[.t.ms; .t.ts; 4; `n_paths`threads!(20; 1b)];
.t.fnms:{.mlf.feature_name[.mlf.expanding_quantile x; 1]} peach 0.99999999 1.0;
ok:all (
  2=system "s";
  .t.sim_s0~.t.sim_s1;
  .t.sim_s0~.t.sim_s3;
  not (.t.sim_u`m1)~.t.sim_u`m2;
  not (.t.fnms 0)~.t.fnms 1
 );
-1 $[ok;"S2 PQ OK";"S2 PQ FAIL"];
exit $[ok;0;1];
EOF
check_exact "-s 2 simulate serial/threaded/chunked parity and peach _fmt_num on PeachQ" "$T/repo" "S2 PQ OK" \
  "$PQ" "$T/s2_pq.q" -s 2

echo "PEACHQ PACKAGING: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
