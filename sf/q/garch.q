/ statsforecast initialises the first max(p,q) variances with the population variance.
.sf._garch_sigma2:{[y;par;p;q]
  k:p|q;
  init:var y;
  yy:y*y;
  base:first[par]+sum {[yy;k;i;a] a*k _ i xprev yy}[yy;k;;]'[1+til p;p#1_par];
  if[0=q; :(k#init),base];
  beta:neg[q]#par;
  if[1=q;
    step:{[b;v;c] c+b*v}[first beta;;];
    :(k#init),step\[init;base]];
  step:{[b;v;c] (c+sum b*v),-1_v}[beta;;];
  (k#init),first each step\[q#init;base]
 };

/ Only the likelihood numerator is centred. Squared raw returns drive sigma2.
.sf._garch_loglik:{[y;par;p;q]
  if[(any par<1e-8) or 1f<=sum 1_par; :0w];
  k:p|q;
  v:k _ .sf._garch_sigma2[y;par;p;q];
  r:k _ y-avg y;
  0.5*sum (log .fc._PI2*v)+(r*r)%v
 };

/ Keep the intercept free and project only excess lag mass above the lower bounds.
.sf._garch_project:{[par]
  a:1_par;
  if[1f>sum a; :par];
  mass:(1f-1e-10)-1e-8*count a;
  free:a-1e-8;
  first[par],1e-8+mass*free%sum free
 };

.sf._garch_objective:{[y;p;q;par]
  excess:0f|sum[1_par]-1f;
  .sf._garch_loglik[y;.sf._garch_project par;p;q]+count[y]*excess*excess
 };

.sf._garch_path:{[par;eps]
  ys:reverse par`y_vals;
  init:(ys*ys;reverse par`sigma2_vals;0f;0f);
  step:{[coeff;st;e]
    v:first[coeff]+sum (1_coeff)*((st 0),st 1);
    y:e*sqrt v;
    ((y*y),-1_st 0;$[count st 1;v,-1_st 1;st 1];y;v)
   }[par`coeff;;];
  path:step\[init;eps];
  `mean`sigma2!(path[;2];path[;3])
 };

.sf._garch_draws:{[d;part;n]
  if[d~(::); :.fc._box_muller (2*n)?1f];
  v:d part;
  .fc.validate[n=count v;$[part~`fitted;"fitted draws must have length n-p";"forecast draws must have length h"]];
  v
 };

.sf._garch_state:{[y;o;coeff]
  p:o`p; q:o`q; n:count y;
  v:.sf._garch_sigma2[y;coeff;p;q];
  eps:.sf._garch_draws[o`draws;`fitted;n-p];
  fv:(p#0n),eps*sqrt p _ v;
  r:y-fv;
  par:`p`q`coeff`y_vals`sigma2_vals!(p;q;coeff;neg[p]#y;neg[q]#v);
  `model`params`n`fitted`resid`sigma`draws!(o`model;par;n;fv;r;.sf._sigma[r;1];o`draws)
 };

.sf._garch_finite:{[v] not any (null v) or abs[v] in (0Wh;0Wi;0W;0We;0w)};

.sf._garch_fit:{[ctx;o]
  y:ctx`y; p:o`p; q:o`q;
  .fc.validate[p<=((count y)-2)-q;"need at least p+q+2 observations"];
  .fc.validate[.sf._garch_finite y;"returns must be finite"];
  y:`float$y;
  opts:`bounds`factr`pgtol!(1e-8 0w;100f;1e-7);
  fit:.opt.lbfgs[.sf._garch_objective[y;p;q;];(::);(1+p+q)#0.1;opts];
  .sf._garch_state[y;o;.sf._garch_project fit`x]
 };

.sf._garch_predict:{[f;h;fctx;level]
  eps:.sf._garch_draws[f`draws;`forecast;h];
  r:.sf._garch_path[f`params;eps];
  / statsforecast scales forecast intervals by the variance itself.
  .sf._normal_intervals[r`mean;r`sigma2;level],enlist[`sigma2]!enlist r`sigma2
 };

.sf._volatility:{[nm;opts]
  allowed:`p`alias`draws`prediction_intervals;
  if[nm~`garch; allowed,:`q];
  o:.fc._opts[opts;allowed];
  p:$[`p in key o;o`p;1];
  q:$[nm~`arch;0;`q in key o;o`q;1];
  .fc.validate[$[type[p] in -6 -7h;(p>0) and not p in (0Wi;0W);0b];"p must be a positive integer"];
  .fc.validate[$[type[q] in -6 -7h;(q>=0) and not q in (0Wi;0W);0b];"q must be a non-negative integer"];
  d:(::);
  if[`draws in key o;
    d:.fc._opts[o`draws;`fitted`forecast];
    .fc.validate[(2=count d) and all `fitted`forecast in key d;"draws requires fitted and forecast"];
    d:{[v]
      .fc.validate[type[v] in 5 6 7 8 9h;"draws must be numeric vectors"];
      .fc.validate[.sf._garch_finite v;"draws must be finite"];
      `float$v
     } each d];
  mo:`model`p`q`draws!(nm;`long$p;`long$q;d);
  pi:.fc._with_model_pi[mo;o;`analytic];
  al:$[`alias in key o;o`alias;nm];
  .fc.spec[nm;.sf._garch_fit;.sf._garch_predict;pi,`alias`fitted!(al;.fc._naive_fitted)]
 };
