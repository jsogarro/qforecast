/ MinTrace and OptimalCombination share the constraint-space projection.

.hts._mint_spec:{[kind;opts]
  oc:kind~`optimal_combination;
  o:.fc._opts[opts;$[oc;`method`name;`method`name`mint_shr_ridge]];
  .fc.validate[`method in key o;"missing required option: method"];
  m:o`method;
  allowed:$[oc;`ols`wls_struct;`ols`wls_struct`wls_var`mint_cov`mint_shrink];
  .fc.validate[$[-11h=type m;m in allowed;0b];"unknown ",(string kind)," method: ",-3!m];
  name:.hts._check_rec_name[o;`$(string kind),"_",string m];
  ro:(enlist `method)!enlist m;
  if[m~`mint_shrink;
    ridge:$[`mint_shr_ridge in key o;o`mint_shr_ridge;2e-8];
    .fc.validate[$[(type ridge) in -5 -6 -7 -8 -9h;(ridge>=0) and not ridge in (0Wh;0Wi;0W;0We;0w);0b];
      "mint_shr_ridge must be a finite non-negative number"];
    ro:`method`mint_shr_ridge!(m;`float$ridge)];
  `name`method`opts!(name;kind;ro)
 };

.hts._min_trace:.hts._mint_spec[`min_trace;];
.hts._optimal_combination:.hts._mint_spec[`optimal_combination;];

.hts._w_ols:{[s] (count s`ids)#1f};
.hts._w_struct:{[s] `float$count each s`idx};
.hts._w_var:{[res] 2e-8+(sum each res*res)%count first res};

.hts._w_cov:{[res]
  if[any null raze res;
    :{[x;y]
       ix:where not (null x) or null y;
       $[2>count ix;0f;scov[x ix;y ix]]
     }/:\:[res;res]];
  centered:res-avg each res;
  (centered mmu flip centered)%(count first res)-1
 };

/ Jointly observed dates determine both the pair means and the sample size.
/ The masked backend adds epsilon twice and uses sample-scaled correlations.
.hts._shrink_pair:{[masked;x;y]
  if[masked;
    ix:where not (null x) or null y;
    if[2>count ix;:0 0 0f];
    x:x ix; y:y ix];
  n:count x;
  eps:$[masked;4e-8;2e-8];
  scale:$[masked;n%(n-1);1f];
  prod:(x-avg x)*y-avg y;
  z:prod%((dev x)+eps)*((dev y)+eps);
  corr:scale*avg z;
  v:(scale*scale)*var[z]%(n-1);
  ((sum prod)%(n-1);v;corr*corr)
 };

.hts._w_shrink:{[res;ridge]
  masked:any null raze res;
  n:count res;
  w:n#enlist n#0f;
  totals:0 0f;
  i:0;
  while[i<n;
    row:res i;
    diag:row where not null row;
    w[i;i]:ridge|$[2>count diag;0f;svar diag];
    if[i>0;
      pairs:flip .hts._shrink_pair[masked;row;] each i#res;
      w[i;til i]:first pairs;
      totals+:sum each 1_pairs];
    i+:1];
  intensity:1f-1f&0f|totals[0]%(totals[1]+2e-8);
  w:{[a;b;k;i] (k*i#a),a[i],k*(i+1)_b}[;;intensity;]'[w;flip w;til n];
  `intensity`W!(intensity;w)
 };

.hts._mint_clean:{[row] ?[1e-10>abs row;0f;row]};

.hts._mint_solve:{[s;yh;w;m]
  nb:count s`bottom;
  na:(count s`ids)-nb;
  if[0=na;:yh];
  / Only the aggregate rows of S are needed for U' = [I, -S_agg].
  negS:{[nb;ix] @[nb#0f;ix;:;-1f]}[nb] each na#s`idx;
  ut:(.la.eye na),'negS;
  utw:$[9h=type w;ut*\:w;ut mmu w];
  dep:na _' utw;
  coef:.hts._mint_clean each (na #' utw)+dep mmu flip negS;
  dep:.hts._mint_clean each dep;
  qr:.la.qr coef;
  d:abs .la.diag qr`r;
  if[(min d)<=na*2.220446049250313e-16*max d;
    hint:$[m~`mint_shrink;
      "Increase the value of parameter 'mint_shr_ridge' or use another reconciliation method.";
      "Please use another reconciliation method."];
    .fc.validate[0b;"min_trace (",(string m),") is ill-conditioned. ",hint]];
  sol:.la.solve_tri[qr`r;(flip qr`q) mmu dep];
  / Apply P to the forecasts without allocating the bottom selector or P.
  .hts._sum_up[s;(na _ yh)-(flip sol) mmu ut mmu yh]
 };

.hts._mint_insample:{[o] (o`method) in `wls_var`mint_cov`mint_shrink};
.hts._needs_residuals:{[r] $[r[`method]~`min_trace;.hts._mint_insample r`opts;0b]};

.hts._fp_mint:{[s;yh;res;tags;o]
  m:o`method;
  if[.hts._mint_insample o;
    near:{(not any null x) and 1e-4>abs sum x} each res;
    .fc.validate[0.98>=avg near;"Insample residuals close to 0. Check fitted table"]];
  w:$[m~`ols;.hts._w_ols s;
      m~`wls_struct;.hts._w_struct s;
      m~`wls_var;.hts._w_var res;
      m~`mint_cov;.hts._w_cov res;
      (.hts._w_shrink[res;o`mint_shr_ridge])`W];
  .hts._mint_solve[s;yh;w;m]
 };

.hts._RECONCILERS[`min_trace]:`insample`strict`fn!(.hts._mint_insample;0b;.hts._fp_mint);
.hts._RECONCILERS[`optimal_combination]:.hts._RECONCILERS`min_trace;
