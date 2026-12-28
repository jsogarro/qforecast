/ logpost.q — Prophet Stan log posterior, analytic gradient, data preparation, and initial parameters

.prophet._DATA_REQ_KEYS:`T`S`K`tau`trend_indicator`y`t`cap`t_change`X`sigmas`s_a`s_m;
.prophet._PAR_REQ_KEYS:`k`m`delta`sigma_obs`beta;

.prophet._inv_logit:{[z]
  pos:z>=0f;
  ez:exp ?[pos; neg z; z];
  ?[pos; 1f%1f+ez; ez%1f+ez]
 };

.prophet._check_mat:{[mat;nr;nc;lbl]
  .fc.validate[(0h=type mat) and nr=count mat; lbl," must have T rows"];
  ok:all {[nc;r]
    if[not .prophet._is_num_vec r; :0b];
    if[nc<>count r; :0b];
    rf:`float$r;
    (not any null rf) and not any 0w=abs rf
   }[nc] each mat;
  .fc.validate[ok; lbl," must be a finite numeric T x K matrix"];
  {`float$x} each mat
 };

.prophet._validate_data:{[data]
  .fc.validate[$[99h=type data; all .prophet._DATA_REQ_KEYS in key data; 0b];
    "data must be a Stan data dictionary"];
  nt:data`T; ns:data`S; nk:data`K; ti:data`trend_indicator; tau:data`tau;
  .fc.validate[.prophet._is_pos_int nt; "T must be a positive integer"];
  .fc.validate[$[.prophet._is_int_atom ns; 0<=`long$ns; 0b]; "S must be a non-negative integer"];
  .fc.validate[.prophet._is_pos_int nk; "K must be a positive integer"];
  .fc.validate[$[.prophet._is_int_atom ti; (`long$ti) in 0 1 2; 0b]; "trend_indicator must be 0, 1, or 2"];
  .fc.validate[.prophet._is_pos_num tau; "tau must be positive and finite"];
  nt:`long$nt; ns:`long$ns; nk:`long$nk; ti:`long$ti; tauf:`float$tau;
  yv:.prophet._norm_float_vec[data`y;"y";0b];
  tv:.prophet._norm_float_vec[data`t;"t";0b];
  cv:.prophet._norm_float_vec[data`cap;"cap";0b];
  tc:.prophet._norm_float_vec[data`t_change;"t_change";1b];
  sg:.prophet._norm_float_vec[data`sigmas;"sigmas";0b];
  sa:.prophet._norm_float_vec[data`s_a;"s_a";0b];
  sm:.prophet._norm_float_vec[data`s_m;"s_m";0b];
  .fc.validate[nt=count yv; "y length must equal T"];
  .fc.validate[nt=count tv; "t length must equal T"];
  .fc.validate[nt=count cv; "cap length must equal T"];
  .fc.validate[ns=count tc; "t_change length must equal S"];
  .fc.validate[nk=count sg; "sigmas length must equal K"];
  .fc.validate[all sg>0f; "sigmas must be positive"];
  .fc.validate[nk=count sa; "s_a length must equal K"];
  .fc.validate[nk=count sm; "s_m length must equal K"];
  xmat:.prophet._check_mat[data`X; nt; nk; "X"];
  dks:key data;
  amat:$[`A in dks;
    data`A;
    $[ns>0; {[tc;x] `float$x>=tc}[tc] each tv; ()]];
  xsa:$[`X_sa in dks; data`X_sa; xmat*\:sa];
  xsm:$[`X_sm in dks; data`X_sm; xmat*\:sm];
  `T`S`K`tau`trend_indicator`y`t`cap`t_change`sigmas`A`X_sa`X_sm!(
    nt; ns; nk; tauf; ti; yv; tv; cv; tc; sg; amat; xsa; xsm)
 };

.prophet._validate_par:{[par;ns;nk]
  .fc.validate[$[99h=type par; all .prophet._PAR_REQ_KEYS in key par; 0b];
    "par must be a parameter dictionary with k, m, delta, sigma_obs, and beta"];
  kf:par`k; mf:par`m; sig:par`sigma_obs;
  .fc.validate[.prophet._is_num_atom kf; "k must be a finite numeric scalar"];
  .fc.validate[.prophet._is_num_atom mf; "m must be a finite numeric scalar"];
  .fc.validate[.prophet._is_pos_num sig; "sigma_obs must be positive and finite"];
  dv:.prophet._norm_float_vec[par`delta;"delta";1b];
  bv:.prophet._norm_float_vec[par`beta;"beta";0b];
  .fc.validate[ns=count dv; "delta length must equal S"];
  .fc.validate[nk=count bv; "beta length must equal K"];
  `k`m`delta`sigma_obs`beta!(`float$kf; `float$mf; dv; `float$sig; bv)
 };

.prophet._data:{[m;t]
  .prophet._check_model_dict m;
  .fc.validate[(98h=type t) and 0<count t; "t must be a non-empty unkeyed table"];
  .fc.validate[all `ds`y in cols t; "input table must contain ds and y columns"];
  yv_raw:t`y;
  .fc.validate[.prophet._is_num_vec yv_raw; "y column must be numeric"];
  .fc.validate[not any 0w=abs `float$yv_raw; "y column must not contain infinities"];
  h:t where not null yv_raw;
  .fc.validate[2<=count h; "Dataframe has less than 2 non-NaN rows"];
  sr:.prophet._setup[m; h; 1b];
  m1:.prophet._auto_seasonalities sr`model;
  fr:.prophet._features[m1; sr`df];
  m2:.prophet._changepoints fr`model;
  df:sr`df;
  nt:count df;
  tc:m2`changepoints_t;
  m2[`history_dates]:asc distinct t`ds;
  ns:count tc;
  nk:count fr`cols;
  ti:(`linear`logistic`flat)?m2`growth;
  cap_v:$[1=ti; `float$df`cap_scaled; nt#0f];
  sa:`float$(fr`component_cols)`additive_terms;
  sm:`float$(fr`component_cols)`multiplicative_terms;
  tv:`float$df`t;
  xmat:fr`X;
  amat:$[ns>0; {[tc;x] `float$x>=tc}[tc] each tv; ()];
  xsa:xmat*\:sa;
  xsm:xmat*\:sm;
  `T`S`K`tau`trend_indicator`y`t`cap`t_change`X`sigmas`s_a`s_m`A`X_sa`X_sm`model!(
    nt; ns; nk; m2`changepoint_prior_scale; ti; `float$df`y_scaled; tv; cap_v; tc;
    xmat; fr`prior_scales; sa; sm; amat; xsa; xsm; m2)
 };

.prophet._init_par:{[m;k_or_data]
  .prophet._check_model_dict m;
  .fc.validate[(98h=type m`history) and 0<count m`history; "model history must be initialized before _init_par"];
  .fc.validate[0<count m`changepoints_t; "changepoints_t must be initialized before _init_par"];
  nk:$[99h=type k_or_data;
    $[`K in key k_or_data; k_or_data`K; 0];
    k_or_data];
  .fc.validate[.prophet._is_pos_int nk; "K must be a positive integer"];
  nk:`long$nk;
  ig:.prophet._init_growth[m; m`history];
  `k`m`delta`sigma_obs`beta!(ig`k; ig`m; (count m`changepoints_t)#0f; 1f; nk#0f)
 };

.prophet._logistic_forward:{[kf;mf;dv;tc;tv;cap;amat;ns]
  if[0=ns;
    z:kf*tv-mf;
    inv_l:.prophet._inv_logit z;
    :`trend`inv_l`rate`off`k_s`r_fac`m_prs!(cap*inv_l; inv_l; (count tv)#kf; (count tv)#mf; enlist kf; 0#0f; 0#0f)];
  k_s:kf,kf+sums dv;
  .fc.validate[not any 0f=1_k_s; "logistic segment growth rate must be non-zero"];
  r_fac:1f-(-1_k_s)%1_k_s;
  gsum:{[mf;s;tr] s+(tr[0]-mf+s)*tr 1}[mf]\[0f; flip (tc; r_fac)];
  m_prs:mf+0f,-1_gsum;
  gamma:(tc-m_prs)*r_fac;
  rate:kf+amat mmu dv;
  off:mf+amat mmu gamma;
  z:rate*tv-off;
  inv_l:.prophet._inv_logit z;
  `trend`inv_l`rate`off`k_s`r_fac`m_prs!(cap*inv_l; inv_l; rate; off; k_s; r_fac; m_prs)
 };

.prophet.logpost:{[data;par]
  d:.prophet._validate_data data;
  .prophet._lp[d; .prophet._validate_par[par; d`S; d`K]]
 };

/ Core objective on data and parameters already returned by _validate_data and _validate_par.
.prophet._lp:{[d;p]
  nt:d`T; ns:d`S; ti:d`trend_indicator;
  kf:p`k; mf:p`m; dv:p`delta; sig:p`sigma_obs; bv:p`beta;
  tv:d`t; tc:d`t_change; amat:d`A;
  tr:$[0=ti;
    $[ns>0; ((kf+amat mmu dv)*tv)+mf+amat mmu neg tc*dv; (kf*tv)+mf];
    1=ti;
    (.prophet._logistic_forward[kf; mf; dv; tc; tv; d`cap; amat; ns])`trend;
    nt#mf];
  mult:1f+(d`X_sm) mmu bv;
  mu:(tr*mult)+(d`X_sa) mmu bv;
  res:(d`y)-mu;
  rss:sum res*res;
  inv_s2:1f%sig*sig;
  b_sc:bv%d`sigmas;
  neg (0.02*kf*kf)+(0.02*mf*mf)+((sum abs dv)%d`tau)+(2f*sig*sig)+(0.5*sum b_sc*b_sc)+(nt*log sig)+0.5*rss*inv_s2
 };

.prophet.logpost_grad:{[data;par]
  d:.prophet._validate_data data;
  .prophet._lp_grad[d; .prophet._validate_par[par; d`S; d`K]]
 };

/ Core gradient on data and parameters already returned by _validate_data and _validate_par.
.prophet._lp_grad:{[d;p]
  nt:d`T; ns:d`S; ti:d`trend_indicator;
  kf:p`k; mf:p`m; dv:p`delta; sig:p`sigma_obs; bv:p`beta;
  tv:d`t; tc:d`t_change; amat:d`A; tauf:d`tau; sg:d`sigmas;
  xsa:d`X_sa; xsm:d`X_sm;
  lf:$[1=ti; .prophet._logistic_forward[kf; mf; dv; tc; tv; d`cap; amat; ns]; (::)];
  tr:$[0=ti;
    $[ns>0; ((kf+amat mmu dv)*tv)+mf+amat mmu neg tc*dv; (kf*tv)+mf];
    1=ti; lf`trend;
    nt#mf];
  mult:1f+xsm mmu bv;
  mu:(tr*mult)+xsa mmu bv;
  res:(d`y)-mu;
  rss:sum res*res;
  inv_s2:1f%sig*sig;
  d_mu:res*inv_s2;
  d_tr:d_mu*mult;
  g_beta:(((flip xsm) mmu d_mu*tr)+((flip xsa) mmu d_mu))-bv%sg*sg;
  g_sig:(rss*inv_s2%sig)+(neg nt%sig)+neg 4f*sig;
  sign_d:$[ns>0; (`float$signum dv)%tauf; 0#0f];
  if[0=ti;
    g_k:(sum d_tr*tv)+neg 0.04*kf;
    g_m:(sum d_tr)+neg 0.04*mf;
    g_d:$[ns>0;
      [at:flip amat; (at mmu d_tr*tv)+(neg tc*at mmu d_tr)+neg sign_d];
      0#0f];
    :`k`m`delta`sigma_obs`beta!(g_k; g_m; g_d; g_sig; g_beta)];
  if[2=ti;
    :`k`m`delta`sigma_obs`beta!(neg 0.04*kf; (sum d_tr)+neg 0.04*mf; neg sign_d; g_sig; g_beta)];
  d_z:d_tr*tr*1f-lf`inv_l;
  d_rate:d_z*tv-lf`off;
  d_off:neg d_z*lf`rate;
  if[0=ns;
    :`k`m`delta`sigma_obs`beta!((sum d_rate)+neg 0.04*kf; (sum d_off)+neg 0.04*mf; 0#0f; g_sig; g_beta)];
  at:flip amat;
  d_gamma:at mmu d_off;
  k_s:lf`k_s; r_fac:lf`r_fac; m_prs:lf`m_prs;
  d_m_pr:0f;
  d_ks:(ns+1)#0f;
  i:ns-1;
  while[i>=0;
    d_gi:d_gamma[i]+d_m_pr;
    d_r:d_gi*(tc[i]-m_prs i);
    k1:k_s i+1;
    d_ks[i]+:neg d_r%k1;
    d_ks[i+1]+:d_r*(k_s i)%k1*k1;
    d_m_pr-:d_gi*r_fac i;
    i-:1];
  d_ks_suf:reverse sums reverse 1_d_ks;
  g_k:(sum d_rate)+(sum d_ks)+neg 0.04*kf;
  g_m:(sum d_off)+d_m_pr+neg 0.04*mf;
  g_d:(at mmu d_rate)+d_ks_suf+neg sign_d;
  `k`m`delta`sigma_obs`beta!(g_k; g_m; g_d; g_sig; g_beta)
 };
