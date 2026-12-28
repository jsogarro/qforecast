/ Unit tests for Wave C1 (data contract and panel)

-1 "\nunit: .fc panel, step, freq_infer, gaps, future_frame, ref_names";

{[v]
  t:([] id:4#`a;ds:1 2 3 4;y:v);
  .tst.assert_equal["panel preserves signed infinities and nulls ",string type v;
    raze .fc.panel[t;()!()]`Y;1 0n -0w 0w]
 } each (1 0N -0W 0Wh;1 0N -0W 0Wi;1 0N -0W 0W);

/ ---------------------------------------------------------------------------
/ 1. .fc.step — month-end, month-start, quarter, year, timespan, integer
/ ---------------------------------------------------------------------------
.tst.assert_equal["step month-end leap Jan 31 + 1m";
  .fc.step[2020.01.31;`month;1]; 2020.02.29];
.tst.assert_equal["step month-end non-leap Jan 31 + 1m";
  .fc.step[2021.01.31;`month;1]; 2021.02.28];
.tst.assert_equal["step month-end Feb 29 + 1m";
  .fc.step[2020.02.29;`month;1]; 2020.03.31];
.tst.assert_equal["step month-end Apr 30 + 1m";
  .fc.step[2020.04.30;`month;1]; 2020.05.31];
.tst.assert_equal["step month-end negative Mar 31 - 1m";
  .fc.step[2020.03.31;`month;-1]; 2020.02.29];
.tst.assert_equal["step month-end vector k";
  .fc.step[2020.01.31;`month;0 1 2 3]; 2020.01.31 2020.02.29 2020.03.31 2020.04.30];
.tst.assert_equal["step month-start Jan 1 + 1m";
  .fc.step[2020.01.01;`month;1]; 2020.02.01];
.tst.assert_equal["step mid-month Jan 15 + 1m";
  .fc.step[2020.01.15;`month;1]; 2020.02.15];
.tst.assert_equal["step mid-month clamped Jan 30 + 1m";
  .fc.step[2020.01.30;`month;1]; 2020.02.29];
.tst.assert_equal["step quarter-end Mar 31 + 1q";
  .fc.step[2020.03.31;`quarter;1]; 2020.06.30];
.tst.assert_equal["step quarter-end Mar 31 + 3q";
  .fc.step[2020.03.31;`quarter;3]; 2020.12.31];
.tst.assert_equal["step year leap Feb 29 + 1y";
  .fc.step[2020.02.29;`year;1]; 2021.02.28];
.tst.assert_equal["step year leap Feb 29 + 4y";
  .fc.step[2020.02.29;`year;4]; 2024.02.29];
.tst.assert_equal["step timestamp month-end preserves time of day";
  .fc.step["P"$"2020-01-31T14:30:00";`month;1]; "P"$"2020-02-29T14:30:00"];
.tst.assert_equal["step month type";
  .fc.step[2020.01m;`month;2]; 2020.03m];
.tst.assert_equal["step month type quarter";
  .fc.step[2020.01m;`quarter;2]; 2020.07m];
.tst.assert_equal["step month type year";
  .fc.step[2020.01m;`year;1]; 2021.01m];
.tst.assert_equal["step date by whole-day timespan keeps date type";
  type .fc.step[2020.01.01;1D00:00:00;3]; -14h];
.tst.assert_equal["step date by 7D timespan";
  .fc.step[2020.01.01;7D00:00:00;2]; 2020.01.15];
.tst.assert_equal["step date by sub-daily timespan promotes to timestamp";
  .fc.step[2020.01.01;0D06:00:00;2]; "P"$"2020-01-01T12:00:00"];
.tst.assert_equal["step vector ds with scalar k";
  .fc.step[2020.01.31 2020.01.01;`month;1]; 2020.02.29 2020.02.01];
.tst.assert_equal["step vector ds with vector k";
  .fc.step[2020.01.31 2020.01.01;`month;1 2]; 2020.02.29 2020.03.01];
.tst.assert_equal["step long ds with long freq";
  .fc.step[10 20;3;2]; 16 26];
.tst.assert_equal["step minute type";
  .fc.step[09:00;0D00:15:00;2]; 09:30];
.tst.assert_equal["step second type";
  .fc.step[09:00:00;0D00:00:30;3]; 09:01:30];
.tst.assert_equal["step time type";
  .fc.step[09:00:00.000;0D00:00:00.250;4]; 09:00:01.000];

/ Unsupported frequencies & bad args on .fc.step
.tst.assert_throws["step rejects business day symbol `B"; {.fc.step[2020.01.01;`B;1]}];
.tst.assert_throws["step rejects custom offset symbol `W_TUE"; {.fc.step[2020.01.01;`W_TUE;1]}];
.tst.assert_throws["step rejects string freq"; {.fc.step[2020.01.01;"D";1]}];
.tst.assert_throws["step rejects zero timespan freq"; {.fc.step[2020.01.01;0D00:00:00;1]}];
.tst.assert_throws["step rejects negative timespan freq"; {.fc.step[2020.01.01;-1D00:00:00;1]}];
.tst.assert_throws["step rejects zero long freq"; {.fc.step[10;0;1]}];
.tst.assert_throws["step rejects negative long freq"; {.fc.step[10;-2;1]}];
.tst.assert_throws["step rejects float freq"; {.fc.step[10;1.5;1]}];
.tst.assert_throws["step rejects long ds with timespan freq"; {.fc.step[10;1D00:00:00;1]}];
.tst.assert_throws["step rejects date ds with long freq"; {.fc.step[2020.01.01;1;1]}];
.tst.assert_throws["step rejects month ds with timespan freq"; {.fc.step[2020.01m;1D00:00:00;1]}];
.tst.assert_throws["step rejects vector length mismatch"; {.fc.step[2020.01.01 2020.01.02;1D00:00:00;1 2 3]}];
.tst.assert_throws["step rejects float k"; {.fc.step[2020.01.01;1D00:00:00;1.5]}];

/ ---------------------------------------------------------------------------
/ 2. .fc.freq_infer
/ ---------------------------------------------------------------------------
.tst.assert_equal["freq_infer weekly dates";
  .fc.freq_infer 2020.01.01 2020.01.08 2020.01.22; 7D00:00:00];
.tst.assert_equal["freq_infer month type";
  .fc.freq_infer 2020.01 2020.03 2020.04m; `month];
.tst.assert_equal["freq_infer month type quarterly";
  .fc.freq_infer 2020.01 2020.04 2020.10m; `quarter];
.tst.assert_equal["freq_infer month type yearly";
  .fc.freq_infer 2020.01 2021.01 2023.01m; `year];
.tst.assert_equal["freq_infer timestamp month-end with time of day";
  .fc.freq_infer ("P"$"2020-01-31T12:00:00";"P"$"2020-02-29T12:00:00";"P"$"2020-04-30T12:00:00"); `month];
.tst.assert_equal["freq_infer minute type";
  .fc.freq_infer 09:00 09:15 09:45; 0D00:15:00];
.tst.assert_equal["freq_infer second type";
  .fc.freq_infer 09:00:00 09:00:30 09:01:30; 0D00:00:30];
.tst.assert_equal["freq_infer unsorted with duplicates";
  .fc.freq_infer 16 10 12 10 16; 2];
.tst.assert_throws["freq_infer rejects single timestamp"; {.fc.freq_infer enlist 2020.01.01}];
.tst.assert_throws["freq_infer rejects duplicate-only timestamps"; {.fc.freq_infer 2020.01.01 2020.01.01}];
.tst.assert_throws["freq_infer rejects null timestamp"; {.fc.freq_infer 2020.01.01 0N 2020.01.03}];
.tst.assert_throws["freq_infer rejects symbol list"; {.fc.freq_infer `a`b}];

/ ---------------------------------------------------------------------------
/ 3. Unsorted input
/ ---------------------------------------------------------------------------
.tu.tsorted:([]
  id:`a`a`a`b`b;
  ds:2020.01.01 2020.01.02 2020.01.04 2020.01.02 2020.01.04;
  y:1 2 4 10 30f;
  x:0.1 0.2 0.4 1.0 3.0);
.tu.tunsorted:.tu.tsorted 3 2 0 4 1;

.tst.assert_equal["unsorted input panel matches sorted";
  .fc.panel[.tu.tunsorted;()!()]; .fc.panel[.tu.tsorted;()!()]];
.tst.assert_equal["unsorted input fill_gaps matches sorted";
  .fc.fill_gaps[.tu.tunsorted;1D00:00:00;()!()]; .fc.fill_gaps[.tu.tsorted;1D00:00:00;()!()]];
.tst.assert_equal["unsorted input id_time_grid matches sorted";
  .fc.id_time_grid[.tu.tunsorted;1D00:00:00;()!()]; .fc.id_time_grid[.tu.tsorted;1D00:00:00;()!()]];
.tst.assert_equal["unsorted input future_frame matches sorted";
  .fc.future_frame[.tu.tunsorted;3;()!()]; .fc.future_frame[.tu.tsorted;3;()!()]];

/ ---------------------------------------------------------------------------
/ 4. Duplicate (id;ds)
/ ---------------------------------------------------------------------------
.tu.tdup:([] id:`a`a`b; ds:2020.01.01 2020.01.01 2020.01.02; y:1 2 3f);
.tst.assert_throws["panel rejects duplicate (id;ds)"; {.fc.panel[.tu.tdup;(enlist `freq)!enlist 1D00:00:00]}];
.tst.assert_throws["fill_gaps rejects duplicate (id;ds)"; {.fc.fill_gaps[.tu.tdup;1D00:00:00;()!()]}];

/ ---------------------------------------------------------------------------
/ 5. Null y (leading, middle, trailing, all-null)
/ ---------------------------------------------------------------------------
.tu.tnull:([]
  id:`a`a`a`b`b;
  ds:2020.01.01 2020.01.02 2020.01.03 2020.01.02 2020.01.03;
  y:0n 2 0n 0n 0nf);
.tu.pnull:.fc.panel[.tu.tnull;()!()];
.tst.assert_equal["null y preserves start"; .tu.pnull`start; 0 1];
.tst.assert_equal["null y preserves n"; .tu.pnull`n; 3 2];
.tst.assert_equal["null y preserves Y nulls"; .tu.pnull`Y; (0n 0n; 2 0nf; 0n 0n)];
.tst.assert_equal["null y unpanel round-trip";
  .fc.unpanel[.tu.pnull;enlist .tu.pnull`Y;enlist `y]; .tu.tnull];

/ ---------------------------------------------------------------------------
/ 6. Single-row series (1x1 panel and mixed with multi-row)
/ ---------------------------------------------------------------------------
.tu.t1:([] id:enlist `only; ds:enlist 2020.01.01; y:enlist 42f);
.tst.assert_throws["single-row panel without freq signals"; {.fc.panel[.tu.t1;()!()]}];
.tst.assert_throws["single-row future_frame without freq signals"; {.fc.future_frame[.tu.t1;2;()!()]}];

.tu.p1:.fc.panel[.tu.t1;(enlist `freq)!enlist 1D00:00:00];
.tst.assert_equal["single-row panel ids"; .tu.p1`ids; enlist `only];
.tst.assert_equal["single-row panel ds"; .tu.p1`ds; enlist 2020.01.01];
.tst.assert_equal["single-row panel Y shape 1x1"; .tu.p1`Y; enlist enlist 42f];
.tst.assert_equal["single-row panel start"; .tu.p1`start; enlist 0];
.tst.assert_equal["single-row panel n"; .tu.p1`n; enlist 1];
.tst.assert_equal["single-row unpanel round-trip";
  .fc.unpanel[.tu.p1;enlist .tu.p1`Y;enlist `y]; .tu.t1];
.tst.assert_equal["single-row unpanel with single matrix and atom name";
  .fc.unpanel[.tu.p1;.tu.p1`Y;`y]; .tu.t1];
.tst.assert_equal["single-row future_frame with explicit freq";
  .fc.future_frame[.tu.t1;2;(enlist `freq)!enlist 1D00:00:00];
  ([] id:`only`only; ds:2020.01.02 2020.01.03)];
.tst.assert_equal["single-row fill_gaps explicit range";
  .fc.fill_gaps[.tu.t1;1D00:00:00;`start`end!(2019.12.31;2020.01.02)];
  ([] id:`only`only`only; ds:2019.12.31 2020.01.01 2020.01.02; y:0n 42 0nf)];

/ ---------------------------------------------------------------------------
/ 7. Custom column names & unknown options
/ ---------------------------------------------------------------------------
.tu.tcustom:([] uid:`s1`s1`s2; ts:10 12 14; val:1.5 2.5 3.5);
.tu.copts:`id_col`time_col`target_col!`uid`ts`val;
.tu.pcustom:.fc.panel[.tu.tcustom;.tu.copts];
.tst.assert_equal["custom cols panel ids"; .tu.pcustom`ids; `s1`s2];
.tst.assert_equal["custom cols panel freq"; .tu.pcustom`freq; 2];
.tst.assert_equal["custom cols panel Y"; .tu.pcustom`Y; (1.5 0n; 2.5 0n; 0n 3.5)];
.tst.assert_equal["custom cols fill_gaps";
  cols .fc.fill_gaps[.tu.tcustom;2;`id_col`time_col!`uid`ts]; `uid`ts`val];
.tst.assert_equal["custom cols id_time_grid";
  cols .fc.id_time_grid[.tu.tcustom;2;`id_col`time_col!`uid`ts]; `uid`ts];
.tst.assert_equal["custom cols future_frame";
  .fc.future_frame[.tu.tcustom;2;`id_col`time_col!`uid`ts];
  ([] uid:`s1`s1`s2`s2; ts:14 16 16 18)];

.tst.assert_throws["panel rejects unknown option"; {.fc.panel[.tu.tsorted;(enlist `bogus)!enlist 1]}];
.tst.assert_throws["fill_gaps rejects unknown option"; {.fc.fill_gaps[.tu.tsorted;1D00:00:00;(enlist `bogus)!enlist 1]}];
.tst.assert_throws["id_time_grid rejects unknown option"; {.fc.id_time_grid[.tu.tsorted;1D00:00:00;(enlist `bogus)!enlist 1]}];
.tst.assert_throws["future_frame rejects unknown option"; {.fc.future_frame[.tu.tsorted;2;(enlist `bogus)!enlist 1]}];
.tst.assert_throws["panel rejects non-dict opts"; {.fc.panel[.tu.tsorted;42]}];

/ ---------------------------------------------------------------------------
/ 8. Input validation edge cases
/ ---------------------------------------------------------------------------
.tst.assert_throws["panel rejects non-table"; {.fc.panel[1 2 3;()!()]}];
.tst.assert_throws["panel rejects keyed table"; {.fc.panel[`id xkey .tu.tsorted;()!()]}];
.tst.assert_throws["panel rejects empty table"; {.fc.panel[([] id:0#`; ds:0#2020.01.01; y:0#0f);()!()]}];
.tst.assert_throws["panel rejects missing y col"; {.fc.panel[([] id:`a`a; ds:2020.01.01 2020.01.02);()!()]}];
.tst.assert_throws["panel rejects non-symbol id"; {.fc.panel[([] id:1 1; ds:2020.01.01 2020.01.02; y:1 2f);()!()]}];
.tst.assert_throws["panel rejects null id"; {.fc.panel[([] id:`a`; ds:2020.01.01 2020.01.02; y:1 2f);()!()]}];
.tst.assert_throws["panel rejects non-numeric y"; {.fc.panel[([] id:`a`a; ds:2020.01.01 2020.01.02; y:`x`z);()!()]}];
.tst.assert_throws["panel rejects off-grid timestamp";
  {.fc.panel[([] id:`a`a; ds:2020.01.01 2020.01.04; y:1 2f);(enlist `freq)!enlist 2D00:00:00]}];
.tst.assert_throws["future_frame rejects h=0"; {.fc.future_frame[.tu.tsorted;0;()!()]}];
.tst.assert_throws["future_frame rejects negative h"; {.fc.future_frame[.tu.tsorted;-2;()!()]}];
.tst.assert_throws["future_frame rejects float h"; {.fc.future_frame[.tu.tsorted;1.5;()!()]}];
.tst.assert_throws["id_time_grid rejects bad start symbol";
  {.fc.id_time_grid[.tu.tsorted;1D00:00:00;(enlist `start)!enlist `bogus]}];
.tst.assert_throws["id_time_grid rejects incompatible start type";
  {.fc.id_time_grid[.tu.tsorted;1D00:00:00;(enlist `start)!enlist 42]}];

/ Explicit start > end returns empty table with correct schema
.tu.gempty:.fc.id_time_grid[.tu.tsorted;1D00:00:00;`start`end!(2020.01.10;2020.01.01)];
.tst.assert_equal["id_time_grid start > end empty count"; count .tu.gempty; 0];
.tst.assert_equal["id_time_grid start > end cols"; cols .tu.gempty; `id`ds];
.tu.fempty:.fc.fill_gaps[.tu.tsorted;1D00:00:00;`start`end!(2020.01.10;2020.01.01)];
.tst.assert_equal["fill_gaps start > end empty count"; count .tu.fempty; 0];
.tst.assert_equal["fill_gaps start > end cols"; cols .tu.fempty; `id`ds`y`x];

/ int-typed (6h) ds works cleanly across fill_gaps and panel
.tu.tint:([] id:`a`a`b; ds:1 3 3i; y:10 30 40f);
.tu.fgint:.fc.fill_gaps[.tu.tint;1;()!()];
.tst.assert_equal["fill_gaps int ds preserves int type"; type .tu.fgint`ds; 6h];
.tst.assert_equal["fill_gaps int ds values"; .tu.fgint`ds; 1 2 3 3i];
.tu.pint:.fc.panel[.tu.tint;(enlist `freq)!enlist 1];
.tst.assert_equal["panel int ds preserves int type"; type .tu.pint`ds; 6h];
.tst.assert_equal["panel int ds Y"; .tu.pint`Y; (10 0nf; 0n 0n; 30 40f)];

/ sub-daily timespan rejected on date column in panel/fill_gaps/id_time_grid
.tst.assert_throws["panel rejects sub-daily freq on date col";
  {.fc.panel[.tu.tsorted;(enlist `freq)!enlist 0D06:00:00]}];
.tst.assert_throws["fill_gaps rejects sub-daily freq on date col";
  {.fc.fill_gaps[.tu.tsorted;0D06:00:00;()!()]}];

/ unpanel multi-matrix and validation
.tu.ps:.fc.panel[.tu.tsorted;()!()];
.tu.up2:.fc.unpanel[.tu.ps;(.tu.ps`Y; 2f*.tu.ps`Y);`y`y2];
.tst.assert_equal["unpanel multi-matrix cols"; cols .tu.up2; `id`ds`y`y2];
.tst.assert_approx["unpanel multi-matrix y2 = 2*y"; .tu.up2`y2; 2f*.tu.up2`y; 1e-15];
.tst.assert_throws["unpanel rejects bad P"; {.fc.unpanel[()!();enlist .tu.ps`Y;enlist `y]}];
.tst.assert_throws["unpanel rejects M/names length mismatch"; {.fc.unpanel[.tu.ps;enlist .tu.ps`Y;`y`y2]}];
.tst.assert_throws["unpanel rejects wrong row count in M"; {.fc.unpanel[.tu.ps;enlist 1#.tu.ps`Y;enlist `y]}];

/ ---------------------------------------------------------------------------
/ 9. .fc.to_ref_names & .fc.from_ref_names
/ ---------------------------------------------------------------------------
.tu.qnames:`id`ds`AutoETS`AutoETS_lo_80`AutoETS_hi_80`seasonal_naive_lo_95,(`$"seasonal_naive_hi_99.5";`my_lo_col;`lo_90;`$"_lo_90");
.tu.rnames:`unique_id`ds`AutoETS,(`$"AutoETS-lo-80";`$"AutoETS-hi-80";`$"seasonal_naive-lo-95";`$"seasonal_naive-hi-99.5";`my_lo_col;`lo_90;`$"_lo_90");

.tst.assert_equal["to_ref_names symbol list"; .fc.to_ref_names .tu.qnames; .tu.rnames];
.tst.assert_equal["from_ref_names symbol list"; .fc.from_ref_names .tu.rnames; .tu.qnames];
.tst.assert_equal["to_ref_names symbol atom id"; .fc.to_ref_names `id; `unique_id];
.tst.assert_equal["from_ref_names symbol atom unique_id"; .fc.from_ref_names `unique_id; `id];
.tst.assert_equal["to_ref_names symbol atom interval"; .fc.to_ref_names `AutoETS_lo_90; `$"AutoETS-lo-90"];
.tst.assert_equal["from_ref_names symbol atom interval"; .fc.from_ref_names `$"AutoETS-hi-90"; `AutoETS_hi_90];

.tu.fc_tbl:flip (`id`ds`AutoETS`AutoETS_lo_90`AutoETS_hi_90)!(`a`b;2020.01.01 2020.01.02;1 2f;0.5 1.5f;1.5 2.5f);
.tu.ref_tbl:.fc.to_ref_names .tu.fc_tbl;
.tst.assert_equal["to_ref_names table cols";
  cols .tu.ref_tbl; `unique_id`ds`AutoETS,(`$"AutoETS-lo-90";`$"AutoETS-hi-90")];
.tst.assert_equal["from_ref_names table round-trip"; .fc.from_ref_names .tu.ref_tbl; .tu.fc_tbl];

.tst.assert_throws["to_ref_names rejects invalid type"; {.fc.to_ref_names 42}];
.tst.assert_throws["from_ref_names rejects invalid type"; {.fc.from_ref_names "id"}];
.tst.assert_throws["to_ref_names rejects id/unique_id collision";
  {.fc.to_ref_names ([] id:`a`b; unique_id:`a`b; ds:1 2)}];
.tst.assert_throws["from_ref_names rejects id/unique_id collision";
  {.fc.from_ref_names ([] id:`a`b; unique_id:`a`b; ds:1 2)}];

/ ---------------------------------------------------------------------------
/ 10. In-memory table with enumerated id column (without ids/id_range)
/ ---------------------------------------------------------------------------
.tu._test_enum_id:{[]
  qfc_enum_sym::`s0`s1;
  t_plain:([] id:`s0`s0`s1`s1; ds:2020.01.01 2020.01.02 2020.01.01 2020.01.02; y:1 2 10 20f);
  t_enum:([] id:`qfc_enum_sym$`s0`s0`s1`s1; ds:2020.01.01 2020.01.02 2020.01.01 2020.01.02; y:1 2 10 20f);
  r:@[{.fc.panel[x; ()!()]}; t_enum; {(`err; x)}];
  r_grid:@[{.fc.id_time_grid[x; 1D00:00:00; ()!()]}; t_enum; {(`err; x)}];
  r_fill:@[{.fc.fill_gaps[x; 1D00:00:00; ()!()]}; t_enum; {(`err; x)}];
  r_fut:@[{.fc.future_frame[x; 2; (enlist `freq)!enlist 1D00:00:00]}; t_enum; {(`err; x)}];
  t_ex_p:update x1:10 20 30 40f from t_plain;
  t_ex_e:update x1:10 20 30 40f from t_enum;
  x_fut_p:([] id:`s0`s0`s1`s1; ds:2020.01.03 2020.01.04 2020.01.03 2020.01.04; x1:5 6 7 8f);
  x_fut_e:([] id:`qfc_enum_sym$`s0`s0`s1`s1; ds:2020.01.03 2020.01.04 2020.01.03 2020.01.04; x1:5 6 7 8f);
  m_ex:.fc.spec[`ex_en; {[c;o] enlist[`v]!enlist last c`y}; {[f;h;fc;l] enlist[`mean]!enlist (h#f`v)+(fc`X)`x1}; (enlist `needs)!enlist enlist `x1];
  fc_ex_e:.[{.fc.forecast[enlist x; y; 2; (enlist `X)!enlist z]}; (m_ex; t_ex_e; x_fut_e); {(`err; x)}];
  fc_ex_p:.fc.forecast[enlist m_ex; t_ex_p; 2; (enlist `X)!enlist x_fut_p];
  ![`.; (); 0b; enlist `qfc_enum_sym];
  .tst.assert_equal["panel un-enumerates in-memory enumerated id column";
    r; .fc.panel[t_plain; ()!()]];
  if[99h=type r;
    .tst.assert_equal["panel un-enumerated ids type 11h"; type r`ids; 11h]];
  .tst.assert_equal["id_time_grid accepts enumerated id column";
    r_grid; .fc.id_time_grid[t_plain; 1D00:00:00; ()!()]];
  .tst.assert_equal["fill_gaps accepts enumerated id column";
    r_fill; .fc.fill_gaps[t_plain; 1D00:00:00; ()!()]];
  .tst.assert_equal["future_frame accepts enumerated id column";
    r_fut; .fc.future_frame[t_plain; 2; (enlist `freq)!enlist 1D00:00:00]];
  .tst.assert_equal["forecast accepts enumerated future X id column"; fc_ex_e; fc_ex_p];
 };
.tu._test_enum_id[];

/ _is_level accepts scientific notation levels emitted by _lvl_str
.tst.assert_equal["_is_level accepts 1e-05"; .fc._is_level "1e-05"; 1b];
.tst.assert_equal["_is_level accepts 2.5E-06"; .fc._is_level "2.5E-06"; 1b];
.tst.assert_equal["_is_level rejects 1e"; .fc._is_level "1e"; 0b];
.tst.assert_equal["_is_level rejects 1e+"; .fc._is_level "1e+"; 0b];
.tst.assert_equal["_is_level rejects e-05"; .fc._is_level "e-05"; 0b];
.tst.assert_equal["_is_level rejects 1e-05e2"; .fc._is_level "1e-05e2"; 0b];
.tst.assert_equal["to_ref_names converts scientific-notation level col";
  .fc.to_ref_names `$"naive_lo_1e-05"; `$"naive-lo-1e-05"];
.tst.assert_equal["from_ref_names converts scientific-notation level col";
  .fc.from_ref_names `$"naive-lo-1e-05"; `$"naive_lo_1e-05"];

/ Phase 3 edge case: 6h int ds wide range widens to long before subtraction (no 32-bit overflow)
.tu.t_i32_wide:([] id:`a`a; ds:(-2000000000i; 2000000000i); y:1 2f);
.tst.assert_equal["freq_infer widens 6h int ds before subtraction";
  .fc.freq_infer .tu.t_i32_wide`ds; 4000000000];
.tst.assert_equal["_range widens 6h int ds before subtraction";
  .fc._range[-2000000000i; 2000000000i; 2000000000]; -2000000000 0 2000000000i];
