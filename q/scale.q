/ scale.q — Simulation (.fc.simulate) and chunked peach execution

.fc._PI2:2f*acos -1f;
.fc._SIM_DISTS:`normal`bootstrap;
.fc._SIM_OPTS:`id_col`time_col`target_col`freq`id_range`ids`X`n_paths`seed`draws`error_distribution`error_params`threads`chunk;

.fc._parse_chunk:{[o]
  if[not `chunk in key o; :0N];
  ch:o`chunk;
  if[(::)~ch; :0N];
  if[$[type[ch] in -6 -7h; null ch; 0b]; :0N];
  .fc.validate[$[type[ch] in -6 -7h; ch>0; 0b]; "chunk must be a positive integer"];
  `long$ch
 };

.fc._map_chunked:{[fn;xs;use_p;ch]
  if[0=count xs; :()];
  if[null ch; :.fc._map[fn;xs;use_p]];
  chunks:ch cut xs;
  raze .fc._map[{[fn;c] fn each c}[fn]; chunks; use_p]
 };

/ ---------------------------------------------------------------------------
/ Seeding and error sampling
/ ---------------------------------------------------------------------------
.fc._norm_seed:{[s]
  .fc.validate[$[type[s] in -6 -7h; not null s; 0b]; "seed must be an integer"];
  r:(`long$s) mod 2147483646;
  `int$$[0=r; 2147483646; r]
 };

.fc._with_seed:{[s;fn]
  s0:1i+first 1?2147483645i;
  r:.[{[ns;fn] system "S ",string ns; (`ok; fn[::])}; (.fc._norm_seed s; fn); {[e] (`err; e)}];
  system "S ",string s0;
  if[`err~first r; 'r 1];
  r 1
 };

.fc._box_muller:{[u]
  n:(count u) div 2;
  u1:1e-300|n#u;
  u2:n _ u;
  (sqrt -2f*log u1)*cos .fc._PI2*u2
 };

.fc._sample_errors:{[np;h;sigma;resid;sopts]
  if[not (::)~sopts`draws; :sopts`draws];
  dist:sopts`error_distribution;
  tot:np*h;
  if[dist~`normal;
    if[0f=sigma; :np#enlist h#0f];
    u:$[not (::)~sopts`pre_u; sopts`pre_u;
        null sopts`seed; (2*tot)?1f;
        .fc._with_seed[sopts`seed; {[n;d] n?1f}[2*tot]]];
    :h cut sigma*.fc._box_muller u];
  if[dist~`bootstrap;
    cr:resid where not null resid;
    .fc.validate[0<count cr; "bootstrap requires non-null residuals"];
    u:$[not (::)~sopts`pre_u; sopts`pre_u;
        null sopts`seed; tot?1f;
        .fc._with_seed[sopts`seed; {[n;d] n?1f}[tot]]];
    idx:(count[cr]-1)&`long$floor u*count cr;
    :h cut cr idx];
  .fc.validate[0b; "unsupported error_distribution: ",string dist];
  ()
 };

/ ---------------------------------------------------------------------------
/ Built-in model sample hooks (Naive and SeasonalNaive)
/ ---------------------------------------------------------------------------
.fc._naive_sample:{[f;h;np;fctx;sopts]
  e:.fc._sample_errors[np; h; f`sigma; f`resid; sopts];
  {[lv;row] lv+sums row}[f`last] each e
 };

.fc._snaive_sample:{[f;h;np;fctx;sopts]
  e:.fc._sample_errors[np; h; f`sigma; f`resid; sopts];
  m:f`season_length;
  lc:f`season_vals;
  k:ceiling h%m;
  pad:(k*m)-h;
  {[lc;m;h;pad;row]
    h#raze 1_sums (enlist lc),m cut row,pad#0f
   }[lc;m;h;pad] each e
 };

/ ---------------------------------------------------------------------------
/ Draws validation and normalization
/ ---------------------------------------------------------------------------
.fc._check_draw_mat:{[mat;np;h]
  .fc.validate[(0h=type mat) and np=count mat;
    "draws must be an n_paths x h numeric matrix"];
  ok:all {((type x) in 5 6 7 8 9h) and y=count x}[;h] each mat;
  .fc.validate[ok; "draws rows must be numeric vectors of length h"];
  fm:{`float$x} each mat;
  .fc.validate[not any raze null each fm; "draws must not contain nulls"];
  fm
 };

.fc._parse_model_draws:{[md;uids;np;h]
  ni:count uids;
  if[99h=type md;
    .fc.validate[11h=type key md; "draws series keys must be symbols"];
    .fc.validate[(asc key md)~asc uids; "draws series keys must match input ids"];
    :{[md;np;h;u] .fc._check_draw_mat[md u; np; h]}[md;np;h] each uids];
  if[0h=type md;
    if[(0<count md) and all (type each md) in 5 6 7 8 9h;
      .fc.validate[1=ni; "single matrix draws requires a single series"];
      :enlist .fc._check_draw_mat[md; np; h]];
    .fc.validate[ni=count md; "draws list length must match number of series"];
    :.fc._check_draw_mat[;np;h] each md];
  .fc.validate[0b; "draws must be a matrix, list of matrices, or dictionary"];
  ()
 };

.fc._parse_draws:{[raw;ms;uids;np;h]
  als:{x`alias} each ms;
  nm:count ms;
  if[99h=type raw;
    if[11h=type key raw;
      if[(asc key raw)~asc als;
        :{[raw;uids;np;h;al] .fc._parse_model_draws[raw al; uids; np; h]}[raw;uids;np;h] each als]]];
  if[1=nm;
    :enlist .fc._parse_model_draws[raw; uids; np; h]];
  .fc.validate[0b; "draws must be keyed by model alias when simulating multiple models"];
  ()
 };

.fc._check_paths_shape:{[paths;np;h;al]
  ok:(0h=type paths) and (np=count paths) and all {((type x) in 5 6 7 8 9h) and y=count x}[;h] each paths;
  .fc.validate[ok; "model ",(string al)," sample must return an n_paths x h numeric matrix"];
  `float$raze paths
 };

/ ---------------------------------------------------------------------------
/ Public API: .fc.simulate
/ ---------------------------------------------------------------------------
.fc.simulate:{[models;t;h;opts]
  hl:.fc._check_h h;
  o:.fc._opts[opts;.fc._SIM_OPTS];
  ms:.fc._norm_models models;
  als:{x`alias} each ms;
  .fc.validate[not `sample_id in als; "model alias collides with reserved column: sample_id"];
  {[m] if[not `sample in key m; '"nyi: simulate (",string[m`alias],")"]} each ms;

  np:$[`n_paths in key o;
    [.fc.validate[$[type[o`n_paths] in -6 -7h; (not null o`n_paths) and o[`n_paths]>0; 0b];
       "n_paths must be a positive integer"];
     `long$o`n_paths];
    1];
  has_seed:`seed in key o;
  seed_v:$[has_seed;
    [$[(::)~o`seed; [has_seed:0b; 0N];
       $[type[o`seed] in -6 -7h; null o`seed; 0b]; [has_seed:0b; 0N];
       [void:.fc._norm_seed o`seed; `long$o`seed]]];
    0N];
  dist:$[`error_distribution in key o;
    [.fc.validate[$[-11h=type o`error_distribution; o[`error_distribution] in .fc._SIM_DISTS; 0b];
       "unsupported error_distribution"];
     o`error_distribution];
    `normal];
  eparams:$[`error_params in key o;
    [.fc.validate[99h=type o`error_params; "error_params must be a dictionary"]; o`error_params];
    ()!()];
  use_p:.fc._use_threads o;
  ch:.fc._parse_chunk o;

  ic:$[`id_col in key o; o`id_col; `id];
  tc:$[`time_col in key o; o`time_col; `ds];
  .fc.validate[not any als in (ic; tc; `sample_id); "model alias collides with output column"];
  popts:(`X`n_paths`seed`draws`error_distribution`error_params`threads`chunk) _ o;
  p:.fc.panel[t;popts];
  req_x:.fc._needs_union[ms;()!();0b];
  miss_x:req_x where not req_x in key p`X;
  .fc.validate[0=count miss_x; "missing required exogenous column(s): ",", " sv string miss_x];

  uids:p`ids; ni:count uids;
  stv:p`start; nv:p`n; env:stv+nv-1;
  last_ds:p[`ds] env;
  ks:1+til hl;
  fds_per_id:{[freq;ks;ld] .fc.step[ld;freq;ks]}[p`freq;ks] each last_ds;

  / Align future exogenous table X if needed
  out_ids_1:raze hl#/:uids;
  out_ds_1:raze fds_per_id;
  if[(0<count req_x) and not `X in key o;
    .fc.validate[0b;"X table required for exogenous column(s): ",", " sv string req_x]];
  fx:$[`X in key o;
    .fc._align_future_x[o`X;ic;tc;out_ids_1;out_ds_1;req_x;ni;hl];
    `per_id`panel!((ni#enlist (0#`)!()); (0#`)!())];

  has_draws:(`draws in key o) and not (::)~o`draws;
  d_by_m:$[has_draws; .fc._parse_draws[o`draws; ms; uids; np; hl]; ()];

  / Derive per-series seeds on the main thread matching statsforecast's rule
  gseeds:$[has_seed;
    .fc._with_seed[seed_v; {[ni;d] 1+ni?2147483645}[ni]];
    ni#0N];

  / Pre-draw uniforms on the main thread when peach workers or seed are active
  / so workers never invoke system "S" and unseeded workers draw distinct paths per model.
  need_pre_u:(not has_draws) and (has_seed or (use_p and 0<>system "s"));
  u_len:$[dist~`normal; 2*np*hl; np*hl];
  seeded_u:$[need_pre_u and has_seed;
    {[ul;gs] .fc._with_seed[gs; {[n;d] n?1f}[ul]]}[u_len] each gseeds;
    ()];

  ctxs:.fc._extract_ctxs p;
  out_ids:raze (np*hl)#/:uids;
  out_ds:raze {[d;np] raze np#enlist d}[;np] each fds_per_id;
  out_sid:raze ni#enlist raze hl#/:til np;
  col_names:(ic; tc; `sample_id);
  col_vals:(out_ids; out_ds; out_sid);

  j:0;
  while[j<count ms;
    m:ms j; al:m`alias;
    ps:.fc._fit_per_series[m; ()!(); 0b; ctxs; use_p; ch];
    fst:ps`fitted;
    dm:$[has_draws; d_by_m j; ni#enlist (::)];
    u_by_i:$[not need_pre_u; ni#enlist (::);
      has_seed; seeded_u;
      {[ul;i] ul?1f}[u_len] each til ni];
    scfg:(m; fst; fds_per_id; fx`per_id; hl; np; dm; gseeds; dist; eparams; u_by_i; al);
    sim_per_i:.fc._map_chunked[
      {[c;i]
        m:c 0; fi:(c 1) i;
        fctx:`ds`X!((c 2) i; (c 3) i);
        sopts:`draws`seed`error_distribution`error_params`pre_u!((c 6) i; (c 7) i; c 8; c 9; (c 10) i);
        paths:m[`sample][fi; c 4; c 5; fctx; sopts];
        .fc._check_paths_shape[paths; c 5; c 4; c 11]
       }[scfg];
      til ni; use_p; ch];
    col_names,:al;
    col_vals,:enlist `float$raze sim_per_i;
    j+:1];

  flip col_names!col_vals
 };
