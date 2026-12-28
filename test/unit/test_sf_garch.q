-1 "\nunit: sf volatility";

.tsg.check:{[label;fn;arg]
  r:@[fn;arg;{x}];
  .tst._record["sf volatility ",label;1b~r;-3!r]
 };
.tsg.ctx:(enlist `y)!enlist 1 -2 3 4 -2 0 1f;
.tsg.fit:{[m] m[`fit][.tsg.ctx;m`opts]};
.tsg.garch:{[d] .sf.garch[(enlist `draws)!enlist d]};

.tsg.check["GARCH defaults";{
  m:.sf.garch x;
  (`garch~m`alias) and (1 1~m[`opts;`p`q]) and `analytic~m`intervals
 };()!()];
.tsg.check["ARCH defaults";{
  m:.sf.arch x;
  (`arch~m`alias) and 1 0~m[`opts;`p`q]
 };()!()];
.tsg.check["registry";{
  all {[nm] .fc._registry[nm;`available] and (enlist `.opt.lbfgs)~.fc._registry[nm;`needs]} each x
 };`.sf.garch`.sf.arch];
.tsg.check["manifest requires qstats";{
  manifest:.j.k raze read0 x;
  "qstats" in manifest[`packages;`qforecast.sf;`requires]
 };`:qpkg.json];
.tsg.check["conformal and alias";{
  m:.sf.garch[`alias`prediction_intervals!(`returns;.fc.conformal x)];
  (`returns~m`alias) and `conformal~m`intervals
 };`n_windows`h!2 3];

.tst.assert_throws["GARCH rejects p=0";{.sf.garch[`p`q!0 1]}];
.tst.assert_throws["GARCH rejects negative q";{.sf.garch[`p`q!1 -1]}];
.tst.assert_throws["GARCH rejects fractional q";{.sf.garch[`p`q!(1;1.5)]}];
.tst.assert_throws["ARCH rejects infinite p";{.sf.arch[(enlist `p)!enlist 0W]}];
.tst.assert_throws["GARCH rejects infinite q";{.sf.garch[`p`q!1 0Wi]}];
.tst.assert_throws["ARCH rejects q";{.sf.arch[`p`q!1 1]}];
.tst.assert_throws_like["ARCH rejects infinite integer returns";{
  m:.sf.arch[()!()];
  m[`fit][(enlist `y)!enlist 1 2 3 0W;m`opts]
 };"invalid_arg: returns must be finite"];
.tst.assert_throws_like["ARCH driver rejects infinite returns";{
  t:([] id:4#`a;ds:1 2 3 4;y:1 2 3 0W);
  .fc.forecast[enlist .sf.arch[()!()];t;1;()!()]
 };"invalid_arg: returns must be finite"];
.tst.assert_throws_like["GARCH n below p+q+2";{
  .tsg.fit .sf.garch[`p`q!4 2]
 };"invalid_arg: need at least p+q+2 observations"];
/ The null stops a broken length guard before it tries to allocate coefficients.
.tst.assert_throws_like["ARCH oversized order fails the length guard";{
  m:.sf.arch[(enlist `p)!enlist 9223372036854775806];
  m[`fit][(enlist `y)!enlist 1 2 3 0n;m`opts]
 };"invalid_arg: need at least p+q+2 observations"];
.tst.assert_throws_like["GARCH wrong fitted draws";{
  .tsg.fit .tsg.garch `fitted`forecast!(5#0f;2#0f)
 };"invalid_arg: fitted draws must have length n-p"];
.tst.assert_throws_like["GARCH wrong forecast draws";{
  m:.tsg.garch `fitted`forecast!(6#0f;3#0f);
  m[`predict][.tsg.fit m;2;()!();()]
 };"invalid_arg: forecast draws must have length h"];
.tst.assert_throws["GARCH rejects incomplete draws";{.tsg.garch (enlist `fitted)!enlist 6#0f}];
.tst.assert_throws["GARCH rejects duplicate draw keys";{
  .tsg.garch `fitted`forecast`forecast!(6#0f;2#0f;2#1f)
 }];
.tst.assert_throws["GARCH rejects infinite integer innovations";{
  .tsg.garch `fitted`forecast!(6#0f;1 0W)
 }];
.tst.assert_throws["GARCH rejects null innovations";{
  .tsg.fit .tsg.garch `fitted`forecast!(6#0n;2#0f)
 }];

.tsg.infeasible:{[par] 0w~.sf._garch_loglik[.tsg.ctx`y;par;1;1]};
.tsg.check["unit lag sum";.tsg.infeasible;0.5 0.7 0.3];
.tsg.check["explosive lag sum";.tsg.infeasible;0.5 0.7 0.4];
.tsg.check["omega below bound";.tsg.infeasible;1e-9 0.5 0.3];
.tsg.check["lag below bound";.tsg.infeasible;0.1 0.5 0];
.tsg.check["bound inclusive, intercept outside lag sum";{
  0w>abs .sf._garch_loglik[.tsg.ctx`y;x;1;1]
 };1.2 1e-8 0.4];
.tsg.check["q greater than p";{
  v:.sf._garch_sigma2[x;0.5 0.2 0.1 0.05;1;2];
  (.tst._approx_ok[v;4.489795918367347 4.489795918367347 1.973469387755102 2.721836734693878 4.070857142857143 1.843177551020408 0.887860612244898;1e-9]) and
    .tst._approx_ok[.sf._garch_loglik[x;0.5 0.2 0.1 0.05;1;2];10.779594678851785;1e-9]
 };.tsg.ctx`y];
.tsg.check["ARCH at minimum length via driver";{
  m:.sf.arch[`p`alias`draws!(2;`ret;`fitted`forecast!(0 0f;0 0f))];
  t:([] id:4#`a;ds:2020.01.01+til 4;y:x);
  r:.fc.forecast[enlist m;t;2;(enlist `fitted)!enlist 1b];
  (0 0f~r[`forecast;`ret]) and 0n 0n 0 0f~r[`fitted;`ret]
 };1 -1 2 -2f];
