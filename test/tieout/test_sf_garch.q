-1 "\ntieout: sf volatility";
.tsg.ref:.j.k raze read0 `:test/reference/sf_garch.json;

.tsg.model:{[c]
  $[0=c`q;.sf.arch[`p`draws!(c`p;c`draws)];
    .sf.garch[`p`q`draws!(c`p;c`q;c`draws)]]
 };
.tsg.variance:{[c]
  .tst._approx_ok[.sf._garch_sigma2[c`y;c`coeff;c`p;c`q];c`sigma2;1e-9]
 };
.tsg.likelihood:{[c]
  .tst._approx_ok[.sf._garch_loglik[c`y;c`coeff;c`p;c`q];c`objective;1e-9]
 };
.tsg.fixed:{[c]
  m:.tsg.model c;
  .sf._garch_state[c`y;m`opts;c`coeff]
 };
.tsg.insample:{[c]
  m:.tsg.model c;
  f:.tsg.fixed c;
  r:m[`fitted][f;.tsg.ref`levels];
  e:c`insample;
  fv:.tsfs._parse_float e`fitted;
  (all `model`params`resid`sigma in key f) and
    (.tst._approx_ok[r`fitted;fv;1e-9]) and
    (.tst._approx_ok[f`resid;(c`y)-fv;1e-9]) and
    (.tst._approx_ok[r`lo;.tsfs._parse_float each e `$("fitted-lo-80";"fitted-lo-95");1e-9]) and
    .tst._approx_ok[r`hi;.tsfs._parse_float each e `$("fitted-hi-80";"fitted-hi-95");1e-9]
 };
.tsg.prediction:{[c]
  m:.tsg.model c;
  r:m[`predict][.tsg.fixed c;c`h;()!();.tsg.ref`levels];
  e:c`prediction;
  (.tst._approx_ok[r`mean;e`mean;1e-9]) and
    (.tst._approx_ok[r`sigma2;e`sigma2;1e-9]) and
    (.tst._approx_ok[r`lo;e `$("lo-80";"lo-95");1e-9]) and
    .tst._approx_ok[r`hi;e `$("hi-80";"hi-95");1e-9]
 };
.tsg.optimised:{[c]
  m:.tsg.model c;
  f:m[`fit][(enlist `y)!enlist c`y;m`opts];
  a:f[`params;`coeff];
  r:m[`predict][f;c`h;()!();()];
  obj:.sf._garch_loglik[c`y;a;c`p;c`q];
  gap:max abs a-c`coeff;
  rel:max abs -1f+(r`mean)%c[`prediction;`mean];
  -1 c[`name]," gaps (coeff, objective, forecast) ",-3!(gap;obj-c`objective;rel);
  (all a>=1e-8) and (1>sum 1_a) and (not null obj) and
    (obj<=c`objective) and (gap<4.6e-5) and
    (not any null r`mean) and (rel<4.6e-5) and (()~r`lo) and ()~r`hi
 };

/ At one step the conditional variance is fixed by the observed history.
.tsg.sample:{[m;f;i] first m[`predict][f;1;()!();()]`mean};
.tsg.moments:{[c]
  m:$[0=c`q;.sf.arch[(enlist `p)!enlist c`p];.sf.garch[`p`q!c`p`q]];
  f:.sf._garch_state[c`y;m`opts;c`coeff];
  v:first c[`prediction;`sigma2];
  n:2000;
  draws:.fc._with_seed[2026;{[m;f;n;unused] .tsg.sample[m;f;] each til n}[m;f;n]];
  (not any null draws) and (abs[avg draws]<4*sqrt v%n) and
    abs[svar[draws]-v]<4*v*sqrt 2f%n-1
 };
{[c]
  c[`p`q`h]:`long$c`p`q`h;
  .tsg.check[c[`name]," variance";.tsg.variance;c];
  .tsg.check[c[`name]," likelihood";.tsg.likelihood;c];
  .tsg.check[c[`name]," replay fitted and intervals";.tsg.insample;c];
  .tsg.check[c[`name]," replay forecast and intervals";.tsg.prediction;c];
  .tsg.check[c[`name]," constrained fit";.tsg.optimised;c];
  .tsg.check[c[`name]," 2000 default paths";.tsg.moments;c];
 } each .tsg.ref`series_cases;
