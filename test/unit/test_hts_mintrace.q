-1 "\nunit: MinTrace and OptimalCombination";

.th3.s:.hts.from_dense[.th3.g`S;`total`a`b`c`d];
.th3.tags:`root`leaves!(enlist `total;`a`b`c`d);
.th3.masked:.thts2._parse_float each .th3.g`masked;
.th3.panel:{[mat]
  n:count first mat;
  ([] id:raze {y#x}[;n] each .th3.s`ids; ds:(5*n)#til n; m:raze mat)
 };
.th3.yh:.th3.panel .th3.g`forecasts;
.th3.fit:{[res]
  t:.th3.panel res;
  update y:m,m:0f from t
 };
.th3.run:{[r;yh;res]
  opts:$[(::)~res;()!();(enlist `fitted)!enlist .th3.fit res];
  got:.hts.reconcile[yh;.th3.s;.th3.tags;r;opts];
  2 cut got last cols got
 };
.th3.mt:.th3.rec[`min_trace;];

.th3.check["qstats dependency";{
  manifest:.j.k raze read0 `:qpkg.json;
  "qstats" in manifest[`packages;`qforecast.hts;`requires]}];
.th3.check["mixed residual and historical methods";{
  fit:.th3.fit .th3.g`residuals;
  rs:(.hts.bottom_up[];.hts.top_down[(enlist `method)!enlist `proportion_averages];.th3.mt `mint_cov);
  got:.hts.reconcile[.th3.yh;.th3.s;.th3.tags;rs;(enlist `fitted)!enlist fit];
  .tst._approx_ok[got`m_min_trace_mint_cov;raze .th3.g`rank_two;1e-9] and
    .tst._approx_ok[got`m_top_down_proportion_averages;120 200 30 50 30 50 30 50 30 50f;1e-9]}];

.th3.check["MinTrace spec";{
  (`name`method`opts!(`min_trace_ols;`min_trace;(enlist `method)!enlist `ols))~.th3.mt `ols}];
.th3.check["OptimalCombination spec";{
  (`name`method`opts!(`oc;`optimal_combination;(enlist `method)!enlist `wls_struct))~
    .hts.optimal_combination[`method`name!`wls_struct`oc]}];
.th3.check["default ridge";{2e-8~((.th3.mt `mint_shrink)`opts)`mint_shr_ridge}];
.tst.assert_throws["hts3 missing method";{.hts.min_trace[()!()]}];
.tst.assert_throws["hts3 unsupported method";{.th3.mt `bad}];
.tst.assert_throws["hts3 optimal rejects residual method";{.th3.rec[`optimal_combination;`wls_var]}];
.tst.assert_throws["hts3 invalid ridge";{.hts.min_trace[`method`mint_shr_ridge!(`mint_shrink;-1f)]}];
.tst.assert_throws["hts3 infinite integer ridge";{.hts.min_trace[`method`mint_shr_ridge!(`mint_shrink;0W)]}];
.tst.assert_throws_like["hts3 missing fitted";{.th3.run[.th3.mt `mint_cov;.th3.yh;::]};"*fitted table*"];
.tst.assert_throws_like["hts3 infinite integer forecast";{
  .th3.run[.th3.mt `ols;update m:0Wi from .th3.yh;::]};"*infinities*"];
.tst.assert_throws_like["hts3 infinite integer fitted prediction";{
  fit:update m:-0Wh from .th3.fit .th3.g`residuals;
  .hts.reconcile[.th3.yh;.th3.s;.th3.tags;.th3.mt `wls_var;(enlist `fitted)!enlist fit]};"*infinities*"];
.tst.assert_throws_like["hts3 missing prediction";{
  fit:delete m from .th3.fit .th3.g`residuals;
  .hts.reconcile[.th3.yh;.th3.s;.th3.tags;.th3.mt `wls_var;(enlist `fitted)!enlist fit]};
  "invalid_arg: missing model column in fitted: m"];
.tst.assert_throws_like["hts3 overfit";{
  .th3.run[.th3.mt `wls_var;.th3.yh;5 3#0f]};"*Insample residuals close to 0*"];

{[m]
  .th3.check["sparse ",string m;{[m;unused]
    res:$[m~`wls_var;.th3.g`residuals;::];
    .tst._approx_ok[.th3.run[.th3.mt m;.th3.yh;res];(.th3.g`sparse)m;1e-9]
   }[m;]]
 } each `ols`wls_struct`wls_var;

{[m]
  .th3.check["coherent input ",string m;{[m;unused]
    mat:.hts._sum_up[.th3.s;1_.th3.g`forecasts];
    .tst._approx_ok[.th3.run[.th3.mt m;.th3.panel mat;.th3.g`residuals];mat;1e-9]
   }[m;]]
 } each .th3.methods;

.th3.check["rank two W solvable";{
  .tst._approx_ok[.th3.run[.th3.mt `mint_cov;.th3.yh;.th3.g`residuals];.th3.g`rank_two;1e-9]}];
.tst.assert_throws_like["hts3 singular reduced system";{
  .th3.run[.th3.mt `mint_cov;.th3.yh;.th3.g`singular]};"invalid_arg: ",.th3.g`error];
.tst.assert_throws_like["hts3 singular shrink suggests ridge";{
  r:.hts.min_trace[`method`mint_shr_ridge!(`mint_shrink;0f)];
  .th3.run[r;.th3.yh;5 3#1f]};
  "invalid_arg: min_trace (mint_shrink) is ill-conditioned. Increase the value of parameter 'mint_shr_ridge' or use another reconciliation method."];
.th3.check["masked covariance";{.tst._approx_ok[.hts._w_cov .th3.masked;.th3.g`cov;1e-9]}];
.th3.check["masked covariance forecast";{
  .tst._approx_ok[.th3.run[.th3.mt `mint_cov;.th3.yh;.th3.masked];.th3.g`cov_mean;1e-9]}];
.th3.check["masked shrink intensity and ridge floor";{
  got:.hts._w_shrink[.th3.masked;0.5];
  ref:.th3.g`shrink;
  .tst._approx_ok[got`intensity;ref`intensity;1e-10] and .tst._approx_ok[got`W;ref`W;1e-9]}];
.th3.check["masked shrink forecast with custom ridge";{
  r:.hts.min_trace[`method`mint_shr_ridge!(`mint_shrink;0.5)];
  .tst._approx_ok[.th3.run[r;.th3.yh;.th3.masked];.th3.g`shrink_mean;1e-9]}];
.th3.check["wls_var includes null dates in divisor";{
  .tst._approx_ok[.hts._w_var .th3.masked;2e-8+7.5 14 7.25 5.25 1f;1e-12]}];
.th3.check["tiny dep set to zero";{
  yh:enlist each 1000000 0 0 0 0f;
  got:.hts._mint_solve[.th3.s;yh;1 5e-11 0 0 0f;`mint_cov];
  (5 1#0f)~got}];
.tst.assert_throws_like["hts3 tiny coef set to zero";{
  .hts._mint_solve[.th3.s;.th3.g`forecasts;5#1e-11;`mint_cov]};"*ill-conditioned*"];
.th3.check["cleanup retains boundary";{
  got:.hts._mint_solve[.th3.s;.th3.g`forecasts;5#1e-10;`mint_cov];
  .tst._approx_ok[got;(.th3.g`sparse)`ols;1e-9]}];
