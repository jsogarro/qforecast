/ run_examples.q — Executable verification of every API reference example
/ Usage: q examples/run_examples.q -q   (or "$PEACHQ_Q" examples/run_examples.q)

{[p]
  r:@[{system "l ",x;`ok};p;{x}];
  if[not r~`ok; -2 "ERROR: failed loading ",p,": ",r; exit 1];
 } {$[count x;x;"q/load.q"]} getenv `QFORECAST_LIB;

.ex.ok:1b;
.ex.check:{[nm;got;want]
  if[not got~want;
    .ex.ok:0b;
    -2 "EXAMPLE FAIL [",nm,"]: got=",(-3!got)," want=",-3!want];
 };

/ .fc.validate
.ex.check["validate"; .fc.validate[1b; "positive length required"]; 1b];

/ .fc.require
.ex.check["require"; .fc.require[`qforecast; `.fc.panel`.fc.step]; 1b];

/ .fc.step
.ex.check["step"; .fc.step[2020.01.31; `month; 0 1 2]; 2020.01.31 2020.02.29 2020.03.31];

/ .fc.freq_infer
.ex.check["freq_infer"; .fc.freq_infer 2020.01.01 2020.01.02 2020.01.05; 1D00:00:00];

/ .fc.id_time_grid, .fc.fill_gaps, .fc.future_frame
.ex.t1:([] id:`a`a`b; ds:2020.01.01 2020.01.03 2020.01.02; y:1 3 10f);
.ex.check["id_time_grid";
  .fc.id_time_grid[.ex.t1; 1D00:00:00; ()!()];
  ([] id:`a`a`a`b`b; ds:2020.01.01 2020.01.02 2020.01.03 2020.01.02 2020.01.03)];
.ex.check["fill_gaps";
  .fc.fill_gaps[.ex.t1; 1D00:00:00; ()!()];
  ([] id:`a`a`a`b`b; ds:2020.01.01 2020.01.02 2020.01.03 2020.01.02 2020.01.03; y:1 0n 3 10 0nf)];
.ex.check["future_frame";
  .fc.future_frame[.ex.t1; 2; (enlist `freq)!enlist 1D00:00:00];
  ([] id:`a`a`b`b; ds:2020.01.04 2020.01.05 2020.01.03 2020.01.04)];

/ .fc.panel and .fc.unpanel
.ex.t2:([] id:`a`a`b; ds:2020.01.01 2020.01.02 2020.01.02; y:1 2 10f);
.ex.p:.fc.panel[.ex.t2; ()!()];
.ex.check["panel"; .ex.p`Y; (1 0nf; 2 10f)];
.ex.check["unpanel"; .fc.unpanel[.ex.p; enlist .ex.p`Y; enlist `y]; .ex.t2];

/ .fc.to_ref_names and .fc.from_ref_names
.ex.check["to_ref_names";
  .fc.to_ref_names `id`ds`seasonal_naive_lo_90;
  `unique_id`ds,enlist `$"seasonal_naive-lo-90"];
.ex.check["from_ref_names";
  .fc.from_ref_names (`unique_id;`ds;`$"AutoETS-hi-95");
  `id`ds`AutoETS_hi_95];

-1 $[.ex.ok; "EXAMPLES OK (11/11)"; "EXAMPLES FAILED"];
exit $[.ex.ok; 0; 1];
