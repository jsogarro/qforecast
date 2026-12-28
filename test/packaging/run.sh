#!/bin/sh
# Packaging tests for qforecast on kdb+ 4.1:
# - \l q/load.q from repo root, another directory, absolute path, path with space
# - .fc.require with qstats absent and with qstats present
# - VERSION equals qpkg.json version
# - test/run_all.q exits non-zero on a syntax error
# - scripts/install.sh installs pinned qstats from local git ref and checksummed archive
# Usage: QSTATS_DIR=/path/to/qstats sh test/packaging/run.sh
set -u
unset CDPATH
: "${QHOME:?set QHOME to your q home directory}"
W=$(cd "$(dirname "$0")/../.." && pwd -P) || exit 1
if [ -n "${QSTATS_DIR:-}" ] && [ -d "$QSTATS_DIR" ]; then
  QSTATS_DIR=$(cd "$QSTATS_DIR" && pwd -P) || exit 1
fi
T=$(mktemp -d) && T=$(cd "$T" && pwd -P) || exit 1
case $T in
  *" "*|*"	"*)
    rm -rf "$T"
    T=$(mktemp -d /tmp/qfc-pkg.XXXXXX) && T=$(cd "$T" && pwd -P) || exit 1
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
q_clean(){ env QHOME="$T/qh_clean" QLIC="${QLIC:-$QHOME}" "$@"; }
main(){ printf '.t.cwd:system "cd";\n\\l %s\n\\l %s\n' "$2" "$T/smoke.q" > "$1"; }

mkdir -p "$T/repo" "$T/proj/lib/qforecast" "$T/sp ace/lib/qforecast" "$T/other" "$T/qh_clean"
cp "$QHOME/q.k" "$T/qh_clean/"
cp "$W/test/packaging/smoke.q" "$T/smoke.q"
for f in q sf hts mlf prophet init.q qpkg.json VERSION LICENSE scripts test; do
  [ -e "$W/$f" ] && cp -R "$W/$f" "$T/repo/"
done
for d in "$T/proj/lib/qforecast" "$T/sp ace/lib/qforecast"; do
  for f in q sf hts mlf prophet init.q qpkg.json VERSION; do
    [ -e "$W/$f" ] && cp -R "$W/$f" "$d/"
  done
done

echo "== loader"
main "$T/in.q" q/load.q
check_exact "in-repo: load q/load.q from repo root (quiet)" "$T/repo" "SMOKE OK" q_clean q "$T/in.q" -q

main "$T/proj/main.q" lib/qforecast/q/load.q
check_exact "vendored: relative path from another directory" "$T/proj" "SMOKE OK" q_clean q main.q -q

main "$T/abs.q" "$T/proj/lib/qforecast/q/load.q"
check_exact "vendored: absolute path from /" / "SMOKE OK" q_clean q "$T/abs.q" -q

check_exact "space in path: in-repo load" "$T/sp ace/lib/qforecast" "SMOKE OK" q_clean q "$T/in.q" -q
cp "$T/proj/main.q" "$T/sp ace/main.q"
check_exact "space in path: vendored relative path" "$T/sp ace" "SMOKE OK" q_clean q main.q -q

echo "== qforecast.sf loader"
cat <<'EOF' > "$T/sf_smoke.q"
ok:all (
  `rwd~(.sf.rwd[()!()])`alias;
  `historic_average~(.sf.historic_average[()!()])`alias;
  `window_average~(.sf.window_average[(enlist `window_size)!enlist 3])`alias;
  `seasonal_window_average~(.sf.seasonal_window_average[`season_length`window_size!(4;2)])`alias;
  `constant~(.sf.constant[(enlist `constant)!enlist 5f])`alias;
  `zero~(.sf.zero[()!()])`alias;
  `nan~(.sf.nan[()!()])`alias;
  `naive~(.sf.naive[()!()])`alias;
  `seasonal_naive~(.sf.seasonal_naive[(enlist `season_length)!enlist 4])`alias;
  `ses~(.sf.ses[(enlist `alpha)!enlist 0.3])`alias;
  `ses_opt~(.sf.ses_opt[()!()])`alias;
  `seasonal_es~(.sf.seasonal_es[`season_length`alpha!(3;0.5)])`alias;
  `seasonal_es_opt~(.sf.seasonal_es_opt[(enlist `season_length)!enlist 3])`alias;
  `croston~(.sf.croston[()!()])`alias;
  `croston_opt~(.sf.croston_opt[()!()])`alias;
  `croston_sba~(.sf.croston_sba[()!()])`alias;
  `adida~(.sf.adida[()!()])`alias;
  `imapa~(.sf.imapa[()!()])`alias;
  `tsb~(.sf.tsb[`alpha_d`alpha_p!0.2 0.3])`alias;
  all 1e-12>abs ((.fc.forecast[enlist .sf.seasonal_es[`season_length`alpha!(3;0.5)];
    ([] id:8#`s0; ds:2020.01.01+til 8; y:1f+til 8); 3; ()!()])`seasonal_es)-4.5 5.5 6.5;
  .t.cwd~system "cd"
 );
-1 $[ok;"SF SMOKE OK";"SF SMOKE FAIL"];
exit $[ok;0;1];
EOF
printf '.t.cwd:system "cd";\n\\l q/load.q\n\\l sf/q/load.q\n\\l %s\n' "$T/sf_smoke.q" > "$T/sf_in.q"
check_exact "sf loader: in-repo load sf/q/load.q (quiet)" "$T/repo" "SF SMOKE OK" q_clean q "$T/sf_in.q" -q

printf '.t.cwd:system "cd";\n\\l lib/qforecast/q/load.q\n\\l lib/qforecast/sf/q/load.q\n\\l %s\n' "$T/sf_smoke.q" > "$T/proj/sf_main.q"
check_exact "sf loader: vendored relative path" "$T/proj" "SF SMOKE OK" q_clean q sf_main.q -q

printf '.t.cwd:system "cd";\n\\l %s\n\\l %s\n\\l %s\n' "$T/proj/lib/qforecast/q/load.q" "$T/proj/lib/qforecast/sf/q/load.q" "$T/sf_smoke.q" > "$T/sf_abs.q"
check_exact "sf loader: absolute path from /" / "SF SMOKE OK" q_clean q "$T/sf_abs.q" -q

cp "$T/proj/sf_main.q" "$T/sp ace/sf_main.q"
check_exact "sf loader: space in path" "$T/sp ace" "SF SMOKE OK" q_clean q sf_main.q -q

cat <<'EOF' > "$T/sf_nocore.q"
r:@[{system "l sf/q/load.q";"OK"};::;{x}];
ok:r like "qforecast.sf needs qforecast core*";
-1 $[ok;"NOCORE OK";"NOCORE FAIL ",-3!r];
exit $[ok;0;1];
EOF
check_exact "sf loader: refuses load when core absent" "$T/repo" "NOCORE OK" q_clean q "$T/sf_nocore.q" -q

echo "== qforecast.hts loader"
cat <<'EOF' > "$T/hts_smoke.q"
.t.ht:([] Country:`A`A; State:`S1`S2; ds:2021.01.01 2021.01.01; y:10 20f);
.t.hr:.hts.aggregate[.t.ht; (enlist `Country; `Country`State); ()!()];
.t.yh:([] id:(.t.hr`S)`ids; ds:3#2021.02.01; m:35 12 18f);
.t.rec:.hts.reconcile[.t.yh; .t.hr`S; .t.hr`tags;
  (.hts.bottom_up[]; .hts.top_down[(enlist `method)!enlist `forecast_proportions];
   .hts.middle_out[`middle_level`top_down_method!(`Country; `average_proportions)]);
  (enlist `fitted)!enlist .t.hr`Y];
ok:all (
  `Y`S`tags~key .t.hr;
  1b~.hts.is_strictly_hierarchical[.t.hr`S; .t.hr`tags];
  (.t.hr`S)~.hts.from_dense[.hts.smatrix .t.hr`S; (.t.hr`S)`ids];
  30 10 20f~.hts._sum_up[.t.hr`S; 10 20f];
  40 50f~.hts._sum_down_t[.t.hr`S; 30 10 20f];
  30 12 18f~.t.rec`m_bottom_up;
  (not any null .t.rec`m_top_down_forecast_proportions) and all 1e-12>abs (.t.rec`m_top_down_forecast_proportions)-35 14 21f;
  (not any null .t.rec`m_middle_out_Country_average_proportions) and all 1e-12>abs (.t.rec`m_middle_out_Country_average_proportions)-(35f; 35f%3f; 70f%3f);
  .t.cwd~system "cd"
 );
-1 $[ok;"HTS SMOKE OK";"HTS SMOKE FAIL"];
exit $[ok;0;1];
EOF
printf '.t.cwd:system "cd";\n\\l q/load.q\n\\l hts/q/load.q\n\\l %s\n' "$T/hts_smoke.q" > "$T/hts_in.q"
check_exact "hts loader: in-repo load hts/q/load.q (quiet)" "$T/repo" "HTS SMOKE OK" q_clean q "$T/hts_in.q" -q

printf '.t.cwd:system "cd";\n\\l lib/qforecast/q/load.q\n\\l lib/qforecast/hts/q/load.q\n\\l %s\n' "$T/hts_smoke.q" > "$T/proj/hts_main.q"
check_exact "hts loader: vendored relative path" "$T/proj" "HTS SMOKE OK" q_clean q hts_main.q -q

printf '.t.cwd:system "cd";\n\\l %s\n\\l %s\n\\l %s\n' "$T/proj/lib/qforecast/q/load.q" "$T/proj/lib/qforecast/hts/q/load.q" "$T/hts_smoke.q" > "$T/hts_abs.q"
check_exact "hts loader: absolute path from /" / "HTS SMOKE OK" q_clean q "$T/hts_abs.q" -q

cp "$T/proj/hts_main.q" "$T/sp ace/hts_main.q"
check_exact "hts loader: space in path" "$T/sp ace" "HTS SMOKE OK" q_clean q hts_main.q -q

cat <<'EOF' > "$T/hts_nocore.q"
r:@[{system "l hts/q/load.q";"OK"};::;{x}];
ok:r like "qforecast.hts needs qforecast core*";
-1 $[ok;"HTS NOCORE OK";"HTS NOCORE FAIL ",-3!r];
exit $[ok;0;1];
EOF
check_exact "hts loader: refuses load when core absent" "$T/repo" "HTS NOCORE OK" q_clean q "$T/hts_nocore.q" -q

echo "== qforecast.mlf loader"
cat <<'EOF' > "$T/mlf_smoke.q"
.t.mc:`y`X!(10 20 30 40f; (enlist `p)!enlist `A`B`A`B);
.t.mr:.mlf._apply_lag_tfm[.mlf.rolling_mean[2; ()!()]; 1; .t.mc];
.t.mu:.mlf._update_lag_tfm[.mlf.rolling_mean[2; ()!()]; .t.mr`state; 50f; ()!()];
.t.ml:.mlf._apply_lag_tfm[.mlf.lookup_lag `p; 1; .t.mc];
.t.mt:([] id:4#`a; ds:2020.01.01+til 4; y:10 12 15 19f);
.t.mfc:.mlf.forecaster[(); `freq`lags`date_features`target_transforms!(1D00:00:00; enlist 1; enlist `dayofweek; enlist .mlf.differences 1)];
.t.mpp:.mlf.preprocess[.t.mfc; .t.mt; (enlist `dropna)!enlist 1b];
ok:all (
  `rolling_mean_lag1_window_size2~.t.mr`name;
  (0n 0n 15 25f)~.t.mr`values;
  35f~.t.mu`value;
  (0n 0n 10 20f)~.t.ml`values;
  `id`ds`y`lag1`dayofweek~cols .t.mpp;
  3 4f~.t.mpp`y;
  2 3f~.t.mpp`lag1;
  .t.cwd~system "cd"
 );
-1 $[ok;"MLF SMOKE OK";"MLF SMOKE FAIL"];
exit $[ok;0;1];
EOF
printf '.t.cwd:system "cd";\n\\l q/load.q\n\\l mlf/q/load.q\n\\l %s\n' "$T/mlf_smoke.q" > "$T/mlf_in.q"
check_exact "mlf loader: in-repo load mlf/q/load.q (quiet)" "$T/repo" "MLF SMOKE OK" q_clean q "$T/mlf_in.q" -q

printf '.t.cwd:system "cd";\n\\l lib/qforecast/q/load.q\n\\l lib/qforecast/mlf/q/load.q\n\\l %s\n' "$T/mlf_smoke.q" > "$T/proj/mlf_main.q"
check_exact "mlf loader: vendored relative path" "$T/proj" "MLF SMOKE OK" q_clean q mlf_main.q -q

printf '.t.cwd:system "cd";\n\\l %s\n\\l %s\n\\l %s\n' "$T/proj/lib/qforecast/q/load.q" "$T/proj/lib/qforecast/mlf/q/load.q" "$T/mlf_smoke.q" > "$T/mlf_abs.q"
check_exact "mlf loader: absolute path from /" / "MLF SMOKE OK" q_clean q "$T/mlf_abs.q" -q

cp "$T/proj/mlf_main.q" "$T/sp ace/mlf_main.q"
check_exact "mlf loader: space in path" "$T/sp ace" "MLF SMOKE OK" q_clean q mlf_main.q -q

cat <<'EOF' > "$T/mlf_nocore.q"
r:@[{system "l mlf/q/load.q";"OK"};::;{x}];
ok:r like "qforecast.mlf needs qforecast core*";
-1 $[ok;"MLF NOCORE OK";"MLF NOCORE FAIL ",-3!r];
exit $[ok;0;1];
EOF
check_exact "mlf loader: refuses load when core absent" "$T/repo" "MLF NOCORE OK" q_clean q "$T/mlf_nocore.q" -q

echo "== qforecast.prophet loader"
cat <<'EOF' > "$T/prophet_smoke.q"
.t.pt:([] ds:2020.01.01+til 10; y:10f+2f*til 10; x1:1f+til 10; flag:10#10b);
.t.pm:.prophet.model[`n_changepoints`holidays!(3; ([] holiday:enlist `promo; ds:enlist 2020.01.05))];
.t.pm:.prophet.add_seasonality[.t.pm; `custom_w; 7f; 2; (enlist `condition_name)!enlist `flag];
.t.pm:.prophet.add_regressor[.t.pm; `x1; (enlist `prior_scale)!enlist 3f];
.t.psr:.prophet._setup[.t.pm; .t.pt; 1b];
.t.pfm:.prophet._changepoints[.prophet._auto_seasonalities[.t.psr`model]];
.t.pfr:.prophet._features[.t.pfm; .t.psr`df];
.t.pig:.prophet._init_growth[.t.pfm; .t.psr`df];
.t.pfm[`params]:`k`m`delta!(.t.pig`k; .t.pig`m; (count .t.pfm`changepoints_t)#0f);
.t.p_lin:.prophet.piecewise_linear[0 0.5 1f; 0#0f; 2f; 3f; 0#0f];
.t.p_log:.prophet.piecewise_logistic[enlist 0.5; enlist 10f; 0#0f; 2f; 0.5; 0#0f];
.t.pdat:.prophet._data[.t.pm; .t.pt];
.t.ppar:.prophet._init_par[.t.pdat`model; .t.pdat];
.t.plp:.prophet.logpost[.t.pdat; .t.ppar];
.t.pg:.prophet.logpost_grad[.t.pdat; .t.ppar];
ok:all (
  `linear~.t.pm`growth;
  28f~.t.pfm`y_scale;
  3=count .t.pfm`changepoints;
  (not any null .t.p_lin) and all 1e-12>abs .t.p_lin-3 4 5f;
  (not any null .t.p_log) and all 1e-12>abs .t.p_log-enlist 5f;
  2 2f~.prophet.flat_trend[0 1f; 2f];
  all 1e-10>abs .prophet.predict_trend[.t.pfm; ([] ds:.t.pt`ds; x1:.t.pt`x1; flag:.t.pt`flag)]-.t.pt`y;
  (10; 4)~(count .prophet.fourier_series[.t.pt`ds; 7f; 2]; count first .prophet.fourier_series[.t.pt`ds; 7f; 2]);
  (`custom_w_delim_1`custom_w_delim_2`custom_w_delim_3`custom_w_delim_4,(`$"promo_delim_+0"),`x1)~.t.pfr`cols;
  (not null .t.plp) and 0w>abs .t.plp;
  `k`m`delta`sigma_obs`beta~key .t.pg;
  .t.cwd~system "cd"
 );
-1 $[ok;"PROPHET SMOKE OK";"PROPHET SMOKE FAIL"];
exit $[ok;0;1];
EOF
printf '.t.cwd:system "cd";\n\\l q/load.q\n\\l prophet/q/load.q\n\\l %s\n' "$T/prophet_smoke.q" > "$T/prophet_in.q"
check_exact "prophet loader: in-repo load prophet/q/load.q (quiet)" "$T/repo" "PROPHET SMOKE OK" q_clean q "$T/prophet_in.q" -q

printf '.t.cwd:system "cd";\n\\l lib/qforecast/q/load.q\n\\l lib/qforecast/prophet/q/load.q\n\\l %s\n' "$T/prophet_smoke.q" > "$T/proj/prophet_main.q"
check_exact "prophet loader: vendored relative path" "$T/proj" "PROPHET SMOKE OK" q_clean q prophet_main.q -q

printf '.t.cwd:system "cd";\n\\l %s\n\\l %s\n\\l %s\n' "$T/proj/lib/qforecast/q/load.q" "$T/proj/lib/qforecast/prophet/q/load.q" "$T/prophet_smoke.q" > "$T/prophet_abs.q"
check_exact "prophet loader: absolute path from /" / "PROPHET SMOKE OK" q_clean q "$T/prophet_abs.q" -q

cp "$T/proj/prophet_main.q" "$T/sp ace/prophet_main.q"
check_exact "prophet loader: space in path" "$T/sp ace" "PROPHET SMOKE OK" q_clean q prophet_main.q -q

cat <<'EOF' > "$T/prophet_nocore.q"
r:@[{system "l prophet/q/load.q";"OK"};::;{x}];
ok:r like "qforecast.prophet needs qforecast core*";
-1 $[ok;"PROPHET NOCORE OK";"PROPHET NOCORE FAIL ",-3!r];
exit $[ok;0;1];
EOF
check_exact "prophet loader: refuses load when core absent" "$T/repo" "PROPHET NOCORE OK" q_clean q "$T/prophet_nocore.q" -q

echo "== .fc.require with qstats absent and present"
cat <<'EOF' > "$T/req_absent.q"
\l q/load.q
r:@[{.fc.require[`qstats;`.dist.qnorm`.lm.fit];"OK"};::;{x}];
ok:(r like "qforecast needs qstats names: .dist.qnorm .lm.fit (qstats not loaded; install qstats >= *)");
-1 $[ok;"ABSENT OK";"ABSENT FAIL ",-3!r];
exit $[ok;0;1];
EOF
check_exact "require reports missing qstats cleanly when absent" "$T/repo" "ABSENT OK" q_clean q "$T/req_absent.q" -q

if [ -n "${QSTATS_DIR:-}" ] && [ -f "$QSTATS_DIR/src/load.q" ]; then
  cat <<EOF > "$T/req_present.q"
\l $QSTATS_DIR/src/load.q
\l q/load.q
r1:.fc.require[\`qstats;\`.dist.qnorm\`.lm.fit\`.opt.lbfgs];
r2:@[{.fc.require[\`qstats;\`.dist.qnorm\`.ts.ets];"OK"};::;{x}];
ok:(r1~1b) and (r2 like "qforecast needs qstats names: .ts.ets (found qstats without them; install qstats >= *)");
-1 \$[ok;"PRESENT OK";"PRESENT FAIL ",-3!(r1;r2)];
exit \$[ok;0;1];
EOF
  check_exact "require passes when qstats present and reports missing future names" "$T/repo" "PRESENT OK" \
    env QSTATS_QUIET=1 QHOME="$T/qh_clean" QLIC="${QLIC:-$QHOME}" q "$T/req_present.q" -q
else
  fail=$((fail+1))
  echo "  FAIL: QSTATS_DIR must point to qstats checkout with src/load.q"
fi

echo "== manifest and version"
if [ -f "$T/repo/VERSION" ] && [ -f "$T/repo/qpkg.json" ]; then
  cat <<'EOF' > "$T/check_ver.q"
v:first read0 `:VERSION;
m:.j.k "\n" sv read0 `:qpkg.json;
ok:(v~m`version) and (0<count v) and m[`dependencies;`qstats;`ref]~"ae92a6c431d9659e579ecf6ed3643fe5c7055f67";
-1 $[ok;"VER OK";"VER FAIL ",-3!(v;m`version)];
exit $[ok;0;1];
EOF
  check_exact "VERSION equals qpkg.json version" "$T/repo" "VER OK" q_clean q "$T/check_ver.q" -q
else
  fail=$((fail+1))
  echo "  FAIL: VERSION or qpkg.json missing"
fi

echo "== test runner"
if [ -f "$T/repo/test/run_all.q" ]; then
  check "test/run_all.q passes on kdb+ 4.1" "$T/repo" "RESULTS: [1-9][0-9]* passed, 0 failed" \
    env QSTATS_LIB="${QSTATS_DIR:-}/src/load.q" QHOME="$T/qh_clean" QLIC="${QLIC:-$QHOME}" q test/run_all.q -q

  # Syntax error in a loaded test file must cause non-zero exit
  mkdir -p "$T/bad_runner"
  cp -R "$T/repo/q" "$T/repo/sf" "$T/repo/hts" "$T/repo/mlf" "$T/repo/prophet" "$T/repo/qpkg.json" "$T/repo/VERSION" "$T/repo/test" "$T/bad_runner/"
  printf '(1+2\n' > "$T/bad_runner/test/unit/test_require.q"
  bad_out=$(cd "$T/bad_runner" && env QSTATS_LIB="${QSTATS_DIR:-}/src/load.q" QHOME="$T/qh_clean" QLIC="${QLIC:-$QHOME}" q test/run_all.q -q </dev/null 2>&1); bad_rc=$?
  bad_ok="FAIL rc=$bad_rc $(printf '%s\n' "$bad_out" | head -2)"
  if [ "$bad_rc" -eq 1 ] && printf '%s\n' "$bad_out" | grep -Fq 'ERROR: failed loading test/unit/test_require.q:' && ! printf '%s\n' "$bad_out" | grep -q 'RESULTS:'; then
    bad_ok=OK
  fi
  check_val "test/run_all.q exits non-zero on syntax error in test file" "^OK$" "$bad_ok"
else
  fail=$((fail+1))
  echo "  FAIL: test/run_all.q missing"
fi

echo "== install.sh"
if [ -f "$T/repo/scripts/install.sh" ] && [ -n "${QSTATS_DIR:-}" ] && [ -d "$QSTATS_DIR/src" ]; then
  # 1. Local git ref install when QSTATS_DIR is itself a git checkout root, otherwise checksummed tarball fallback
  qstats_top=""
  if command -v git >/dev/null 2>&1; then
    qstats_top=$(git -C "$QSTATS_DIR" rev-parse --show-toplevel 2>/dev/null || true)
    [ -n "$qstats_top" ] && qstats_top=$(cd "$qstats_top" && pwd -P)
  fi
  if [ -n "$qstats_top" ] && [ "$qstats_top" = "$QSTATS_DIR" ]; then
    inst_git_out=$(cd "$T/repo" && sh scripts/install.sh --deps-only --dir "$T/mod_git" --qstats-source "$QSTATS_DIR" 2>&1); inst_git_rc=$?
    inst_git_ok="FAIL rc=$inst_git_rc $(printf '%s\n' "$inst_git_out" | head -4)"
    if [ "$inst_git_rc" -eq 0 ] && [ -f "$T/mod_git/qstats/init.q" ] && [ -f "$T/mod_git/qstats/src/load.q" ] && printf '%s\n' "$inst_git_out" | grep -Fq "QPATH="; then
      inst_git_ok=OK
    fi
    check_val "install.sh --deps-only installs pinned qstats from local git ref" "^OK$" "$inst_git_ok"

    # 1b. Full install (without --deps-only) copies core + all present satellite packages and loads via \l
    inst_full_out=$(cd "$T/repo" && sh scripts/install.sh --dir "$T/mod_full" --qstats-source "$QSTATS_DIR" 2>&1); inst_full_rc=$?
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
    inst_full_out=$(cd "$T/repo" && QPKG_JSON="$T/qpkg_inst.json" sh scripts/install.sh --dir "$T/mod_full" 2>&1); inst_full_rc=$?
  fi
  inst_full_ok="FAIL rc=$inst_full_rc $(printf '%s\n' "$inst_full_out" | head -4)"
  if [ "$inst_full_rc" -eq 0 ] && [ -f "$T/mod_full/qforecast/q/load.q" ] && [ -f "$T/mod_full/qforecast/sf/q/load.q" ] && [ -f "$T/mod_full/qforecast/hts/q/load.q" ] && [ -f "$T/mod_full/qforecast/mlf/q/load.q" ] && [ -f "$T/mod_full/qforecast/prophet/q/load.q" ]; then
    inst_full_ok=OK
  fi
  check_val "install.sh full install copies core and all satellite packages" "^OK$" "$inst_full_ok"

  cat <<EOF > "$T/full_load.q"
\l $T/mod_full/qforecast/q/load.q
\l $T/mod_full/qforecast/sf/q/load.q
\l $T/mod_full/qforecast/hts/q/load.q
\l $T/mod_full/qforecast/mlf/q/load.q
\l $T/mod_full/qforecast/prophet/q/load.q
ok:all \`fc\`fcm\`sf\`hts\`mlf\`prophet in key \`;
-1 \$[ok;"FULL LOAD OK";"FULL LOAD FAIL"];
exit \$[ok;0;1];
EOF
  check_exact "install.sh full install loads core and all satellite packages via \\l" "$T/other" "FULL LOAD OK" \
    q_clean q "$T/full_load.q" -q

  # 2. Local tarball archive with sha256 verification (uppercase hex, docs/ decoys, reordered JSON depth scope)
  mkdir -p "$T/arc_src/docs" "$T/arc_src/qstats"
  printf 'decoy\n' > "$T/arc_src/docs/readme.txt"
  cp -R "$QSTATS_DIR/src" "$QSTATS_DIR/init.q" "$T/arc_src/qstats/"
  (cd "$T/arc_src" && tar -czf "$T/qstats-test.tar.gz" docs qstats)
  good_sha=$(sha256_file "$T/qstats-test.tar.gz" | tr 'a-f' 'A-F')
  bad_sha="0000000000000000000000000000000000000000000000000000000000000000"

  cat <<EOF > "$T/qpkg_arc.json"
{
  "name": "qforecast",
  "packages": { "qstats": { "archive_url": "file:///bogus.tar.gz", "sha256": "$bad_sha" } },
  "dependencies": {
    "qstats": {
      "version": "9.9.9",
      "archive_url": "file://$T/qstats-test.tar.gz",
      "sha256": "$good_sha"
    }
  },
  "version": "0.1.0",
  "license": "MIT"
}
EOF
  inst_arc_out=$(cd "$T/repo" && QPKG_JSON="$T/qpkg_arc.json" sh scripts/install.sh --version 0.1.0 --dir "$T/mod_arc" 2>&1); inst_arc_rc=$?
  inst_arc_ok="FAIL rc=$inst_arc_rc $(printf '%s\n' "$inst_arc_out" | head -4)"
  if [ "$inst_arc_rc" -eq 0 ] && [ -f "$T/mod_arc/qstats/init.q" ] && [ -f "$T/mod_arc/qforecast/q/load.q" ] && printf '%s\n' "$inst_arc_out" | grep -Fq "QPATH="; then
    inst_arc_ok=OK
  fi
  check_val "install.sh verifies sha256 (case-insensitive), skips non-package dirs, and scopes nested JSON" "^OK$" "$inst_arc_ok"

  # 2b. --version mismatch rejects before touching existing qstats
  printf 'keep\n' > "$T/mod_arc/qstats/sentinel.txt"
  inst_ver_out=$(cd "$T/repo" && QPKG_JSON="$T/qpkg_arc.json" sh scripts/install.sh --version 9.9.9 --dir "$T/mod_arc" 2>&1); inst_ver_rc=$?
  inst_ver_ok="FAIL rc=$inst_ver_rc $(printf '%s\n' "$inst_ver_out" | head -2)"
  if [ "$inst_ver_rc" -ne 0 ] && [ -f "$T/mod_arc/qstats/sentinel.txt" ] && printf '%s\n' "$inst_ver_out" | grep -qi "version"; then
    inst_ver_ok=OK
  fi
  check_val "install.sh rejects --version mismatch before modifying existing dependency" "^OK$" "$inst_ver_ok"

  # 2c. Refuses to overwrite unmanaged directory
  mkdir -p "$T/mod_unmanaged/qstats"
  printf 'user\n' > "$T/mod_unmanaged/qstats/user.txt"
  inst_unm_out=$(cd "$T/repo" && QPKG_JSON="$T/qpkg_arc.json" sh scripts/install.sh --dir "$T/mod_unmanaged" 2>&1); inst_unm_rc=$?
  inst_unm_ok="FAIL rc=$inst_unm_rc $(printf '%s\n' "$inst_unm_out" | head -2)"
  if [ "$inst_unm_rc" -ne 0 ] && [ -f "$T/mod_unmanaged/qstats/user.txt" ] && printf '%s\n' "$inst_unm_out" | grep -qi "unmanaged"; then
    inst_unm_ok=OK
  fi
  check_val "install.sh refuses to replace unmanaged directory" "^OK$" "$inst_unm_ok"

  cat <<EOF > "$T/qpkg_bad.json"
{
  "name": "qforecast",
  "version": "0.1.0",
  "license": "MIT",
  "dependencies": {
    "qstats": {
      "archive_url": "file://$T/qstats-test.tar.gz",
      "sha256": "$bad_sha"
    }
  }
}
EOF
  inst_bad_out=$(cd "$T/repo" && QPKG_JSON="$T/qpkg_bad.json" sh scripts/install.sh --deps-only --dir "$T/mod_bad" 2>&1); inst_bad_rc=$?
  inst_bad_ok="FAIL rc=$inst_bad_rc $(printf '%s\n' "$inst_bad_out" | head -4)"
  if [ "$inst_bad_rc" -ne 0 ] && [ ! -e "$T/mod_bad/qstats" ] && printf '%s\n' "$inst_bad_out" | grep -qi "checksum\|sha256"; then
    inst_bad_ok=OK
  fi
  check_val "install.sh refuses checksum mismatch without writing target" "^OK$" "$inst_bad_ok"
else
  fail=$((fail+1))
  echo "  FAIL: scripts/install.sh missing (or QSTATS_DIR unset)"
fi

echo "== multi-thread (-s 2) smoke"
cat <<'EOF' > "$T/s2_smoke.q"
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
-1 $[ok;"S2 SMOKE OK";"S2 SMOKE FAIL"];
exit $[ok;0;1];
EOF
check_exact "-s 2 simulate serial/threaded/chunked parity and peach _fmt_num" "$T/repo" "S2 SMOKE OK" \
  q_clean q "$T/s2_smoke.q" -s 2 -q

echo "PACKAGING: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
