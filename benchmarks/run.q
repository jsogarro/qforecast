/ run.q — Benchmark harness for qforecast (kdb+ 4.1 and PeachQ 0.94)
/ Usage:
/   q benchmarks/run.q -q
/   q benchmarks/run.q -s 4 -q
/   "$PEACHQ_Q" benchmarks/run.q
/ Env overrides: BENCH_NS ("1000 10000 100000"), BENCH_T (144), BENCH_H (12),
/                BENCH_CHUNK (500), BENCH_MAX_PS_N (10000)

{[p]
  if[0<count p;
    q0:getenv `QSTATS_QUIET;
    setenv[`QSTATS_QUIET;enlist "1"];
    r:@[{system "l ",x;`ok};p;{x}];
    setenv[`QSTATS_QUIET;q0];
    if[not r~`ok; -2 "ERROR: failed loading ",p,": ",r; exit 1]];
 } getenv `QSTATS_LIB;

{[p]
  r:@[{system "l ",x;`ok};p;{x}];
  if[not r~`ok; -2 "ERROR: failed loading ",p,": ",r; exit 1];
 } {$[count x;x;"q/load.q"]} getenv `QFORECAST_LIB;

.bm.is_peachq:@[{10h=type .pq.version};::;{0b}];
.bm.engine:$[.bm.is_peachq; `peachq; `kdb];
.bm.threads:system "s";

.bm._env_long:{[nm;def]
  v:trim getenv nm;
  if[0=count v; :def];
  r:"J"$v;
  if[(null r) or r<=0; -2 "ERROR: invalid ",string[nm],": ",v; exit 1];
  r
 };

.bm._env_longs:{[nm;def]
  v:trim getenv nm;
  if[0=count v; :def];
  toks:" " vs v;
  toks:toks where 0<count each toks;
  r:"J"$toks;
  if[(0=count r) or (any null r) or any r<=0; -2 "ERROR: invalid ",string[nm],": ",v; exit 1];
  r
 };

.bm.ns:.bm._env_longs[`BENCH_NS; 1000 10000 100000];
.bm.T:.bm._env_long[`BENCH_T; 144];
.bm.H:.bm._env_long[`BENCH_H; 12];
.bm.chunk:.bm._env_long[`BENCH_CHUNK; 500];
.bm.max_ps_n:.bm._env_long[`BENCH_MAX_PS_N; 10000];

.bm._make_data:{[n;nt]
  uids:`$"s",/:string til n;
  ds0:2020.01.01+til nt;
  ids:raze nt#/:uids;
  ds:raze n#enlist ds0;
  base:10f+sin (2f*acos[-1f]%12f)*til nt;
  y:raze {[base;i] base+0.01*i}[base] each til n;
  ([] id:ids; ds:ds; y:y)
 };

.bm._time_sec:{[fn]
  t0:.z.p;
  fn[::];
  (`long$.z.p-t0)%1e9
 };

.bm.rows:([] engine:0#`; n_series:0#0; model:0#`; path:0#`; threads:0#0; seconds:0#0f);

.bm._add:{[n;mdl;pth;sec]
  .bm.rows,:enlist `engine`n_series`model`path`threads`seconds!(.bm.engine; n; mdl; pth; .bm.threads; sec);
 };

.bm._run_n:{[n]
  t:.bm._make_data[n; .bm.T];
  m_nv:.fc.naive[()!()];
  m_sn:.fc.seasonal_naive[(enlist `season_length)!enlist 12];
  m_nv_ps:(`panel_fit`panel_predict) _ m_nv;
  m_sn_ps:(`panel_fit`panel_predict) _ m_sn;
  use_p:.bm.threads>0;
  fopts:`freq`threads`chunk!(1D00:00:00; use_p; .bm.chunk);

  / Panel-path benchmarks (end-to-end .fc.forecast from long table)
  .bm._add[n; `naive; `panel;
    .bm._time_sec {[m;t;h;o;d] .fc.forecast[m;t;h;o]}[m_nv;t;.bm.H;fopts]];
  .bm._add[n; `seasonal_naive; `panel;
    .bm._time_sec {[m;t;h;o;d] .fc.forecast[m;t;h;o]}[m_sn;t;.bm.H;fopts]];

  / Per-series path benchmarks up to max_ps_n (memory ceiling documented in README)
  if[n<=.bm.max_ps_n;
    p:.fc.panel[t; (enlist `freq)!enlist 1D00:00:00];
    .bm._add[n; `naive; `per_series;
      .bm._time_sec {[m;t;h;o;d] .fc.forecast[m;t;h;o]}[m_nv_ps;t;.bm.H;fopts]];
    .bm._add[n; `seasonal_naive; `per_series;
      .bm._time_sec {[m;t;h;o;d] .fc.forecast[m;t;h;o]}[m_sn_ps;t;.bm.H;fopts]];
    / Compare .fc._ema_panel against per-series unpadded ema extracting each series slice inside the timer
    .bm._add[n; `ema; `panel_slice;
      .bm._time_sec {[p;d] .fc._ema_panel[0.3;p]}[p]];
    .bm._add[n; `ema; `per_series;
      .bm._time_sec {[p;use_p;ch;d]
        Y:p`Y; stv:p`start; nv:p`n; ni:count p`ids;
        .fc._map_chunked[{[Y;stv;nv;i]
          y:Y[(stv i)+til nv i; i];
          fn:first where not null y;
          $[null fn; (nv i)#0n; (fn#0n),ema[0.3; fn _ y]]
         }[Y;stv;nv]; til ni; use_p; ch]
       }[p;use_p;.bm.chunk]]];

  / Release memory between scales
  .Q.gc[];
 };

.bm._warmup:{[]
  tw:.bm._make_data[16; 24];
  fo:`freq`threads`chunk!(1D00:00:00; 0b; 8);
  .fc.forecast[.fc.naive[()!()]; tw; 4; fo];
  .fc.forecast[.fc.seasonal_naive[(enlist `season_length)!enlist 12]; tw; 4; fo];
 };

-1 "=== qforecast Benchmarks (T=",string[.bm.T],", h=",string[.bm.H],", engine=",string[.bm.engine],", threads=",string[.bm.threads],") ===";
.bm._res:@[{.bm._warmup[]; .bm._run_n each .bm.ns; `ok}; ::; {[e] (`err; e)}];
if[not `ok~.bm._res; -2 "ERROR: benchmark failed: ",.bm._res 1; exit 1];
show .bm.rows;
-1 "BENCH OK";
exit 0;
