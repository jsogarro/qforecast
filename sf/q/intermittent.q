/ Negative observations count towards gaps and probability, but have no size.
.sf._demand:{[y] y where y>0};
.sf._intervals:{[y] `float$deltas 1+where y<>0};
.sf._probability:{[y] `float$y<>0};
.sf._chunk_sums:{[y;k] sum each k cut (k*count[y] div k)#y};

.sf._opt_level:{[y] last ema[.sf._ses_opt_alpha[y;.sf._DEF_BOUNDS];y]};

/ Optimised fitted values use only the history available at each occurrence.
.sf._event_levels:{[v;a]
  if[not null a; :ema[a;v]];
  {[v;n] .sf._opt_level n#v}[v] each 1+til count v
 };

.sf._event_path:{[nm;y;o]
  d:.sf._demand y;
  if[0=count d;
    .fc.validate[nm<>`tsb;"ses_forecast requires at least 1 data point"];
    :y];
  a:$[nm~`croston_opt;0n;nm~`tsb;o`alpha_d;0.1];
  sizes:.sf._event_levels[d;a];
  idx:sums y>0;
  / Before the first positive size the reference carries the last observation.
  z:?[idx>0;sizes idx-1;y];
  if[nm~`tsb; :z*ema[o`alpha_p;.sf._probability y]];
  gaps:.sf._event_levels[.sf._intervals y;a];
  z%(1f,gaps) sums y<>0
 };

.sf._chunk_level:{[y;k]
  v:((count y) mod k)_y;
  if[any null v; :0n];
  .sf._opt_level[.sf._chunk_sums[v;k]]%k
 };

.sf._aggregate_at:{[y;multi;n;k]
  if[0=k; :0f];
  v:n#y;
  / IMAPA always includes level one, which retains every observation.
  if[multi and any null v; :0n];
  $[multi;avg .sf._chunk_level[v;] each 1+til k;.sf._chunk_level[v;k]]
 };

.sf._aggregate_path:{[y;multi;point]
  n:count y;
  means:(0f,avgs .sf._intervals y) sums y<>0;
  ks:`long$means;
  / Python rounds ties to even. Only IMAPA's in-sample routine rounds up.
  ties:(means=ks-0.5) and 1=ks mod 2;
  if[multi; ties:ties and (til n)=n-1];
  if[point; :.sf._aggregate_at[y;multi;n;last ks-ties]];
  .sf._aggregate_at[y;multi;;]'[1+til n;ks-ties]
 };

.sf._aggregate_point:{[nm;ctx;o]
  level:.sf._aggregate_path[`float$ctx`y;nm~`imapa;1b];
  `model`level!(nm;level)
 };

.sf._intermittent_fit:{[nm;ctx;o]
  y:`float$ctx`y;
  path:$[all y=0;y;
         nm in `adida`imapa;.sf._aggregate_path[y;nm~`imapa;0b];
         .sf._event_path[nm;y;o]];
  if[nm~`croston_sba; path*:0.95];
  level:last path;
  fv:prev path;
  r:y-fv;
  params:(`level`n!(level;count y)),`prediction_intervals`fc_forecast_fit _ o;
  `model`params`level`n`fitted`resid`sigma!(nm;params;level;count y;fv;r;.sf._sigma[r;1])
 };

.sf._intermittent:{[nm;opts]
  allowed:`alias`prediction_intervals;
  if[nm~`tsb; allowed,:`alpha_d`alpha_p];
  o:.fc._opts[opts;allowed];
  mo:()!();
  if[nm in `adida`imapa; mo:(enlist `fc_forecast_fit)!enlist .sf._aggregate_point[nm;;]];
  if[nm~`tsb;
    .fc.validate[`alpha_d in key o;"alpha_d is required"];
    .fc.validate[`alpha_p in key o;"alpha_p is required"];
    mo:`alpha_d`alpha_p!(.sf._check_alpha[o`alpha_d;"alpha_d"];.sf._check_alpha[o`alpha_p;"alpha_p"])];
  pi:.fc._with_model_pi[mo;o;`none];
  al:$[`alias in key o;o`alias;nm];
  .fc.spec[nm;.sf._intermittent_fit[nm;;];.sf._ses_predict;
    pi,`alias`fitted!(al;.sf._ses_fitted)]
 };
