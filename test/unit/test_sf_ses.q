/ Unit tests for Wave S2 (qforecast.sf simple exponential smoothing family)

-1 "\nunit: sf SES constructors, _ses_opt_alpha, edge cases, panel parity";

/ ---------------------------------------------------------------------------
/ 1. Constructor defaults, custom aliases, and option validation
/ ---------------------------------------------------------------------------
.tst.assert_equal["sf.ses default alias"; (.sf.ses[(enlist `alpha)!enlist 0.3])`alias; `ses];
.tst.assert_equal["sf.ses_opt default alias"; (.sf.ses_opt[()!()])`alias; `ses_opt];
.tst.assert_equal["sf.seasonal_es default alias"; (.sf.seasonal_es[`season_length`alpha!(4; 0.3)])`alias; `seasonal_es];
.tst.assert_equal["sf.seasonal_es_opt default alias"; (.sf.seasonal_es_opt[(enlist `season_length)!enlist 4])`alias; `seasonal_es_opt];

/ Custom aliases
.tst.assert_equal["sf.ses custom alias"; (.sf.ses[`alpha`alias!(0.3; `my_ses)])`alias; `my_ses];
.tst.assert_equal["sf.ses_opt custom alias"; (.sf.ses_opt[(enlist `alias)!enlist `my_ses_opt])`alias; `my_ses_opt];
.tst.assert_equal["sf.seasonal_es custom alias"; (.sf.seasonal_es[`season_length`alpha`alias!(4; 0.3; `my_seas)])`alias; `my_seas];
.tst.assert_equal["sf.seasonal_es_opt custom alias"; (.sf.seasonal_es_opt[`season_length`alias!(4; `my_seas_opt)])`alias; `my_seas_opt];

/ Validation errors: alpha outside (0, 1) and invalid options
.tst.assert_throws["sf.ses requires alpha"; {.sf.ses[()!()]}];
.tst.assert_throws["sf.ses rejects alpha = 0"; {.sf.ses[(enlist `alpha)!enlist 0f]}];
.tst.assert_throws["sf.ses rejects alpha < 0"; {.sf.ses[(enlist `alpha)!enlist -0.1]}];
.tst.assert_throws["sf.ses rejects alpha = 1"; {.sf.ses[(enlist `alpha)!enlist 1f]}];
.tst.assert_throws["sf.ses rejects alpha > 1"; {.sf.ses[(enlist `alpha)!enlist 1.5]}];
.tst.assert_throws["sf.ses rejects null alpha"; {.sf.ses[(enlist `alpha)!enlist 0n]}];
.tst.assert_throws["sf.ses rejects infinite alpha"; {.sf.ses[(enlist `alpha)!enlist 0w]}];
.tst.assert_throws["sf.ses rejects non-numeric alpha"; {.sf.ses[(enlist `alpha)!enlist "0.3"]}];
.tst.assert_throws["sf.ses rejects vector alpha"; {.sf.ses[(enlist `alpha)!enlist 0.2 0.3]}];
.tst.assert_throws["sf.ses rejects unknown opt"; {.sf.ses[`alpha`bogus!(0.3; 1)]}];

.tst.assert_throws["sf.ses_opt rejects unknown opt"; {.sf.ses_opt[(enlist `alpha)!enlist 0.3]}];

.tst.assert_throws["sf.seasonal_es requires season_length"; {.sf.seasonal_es[(enlist `alpha)!enlist 0.3]}];
.tst.assert_throws["sf.seasonal_es requires alpha"; {.sf.seasonal_es[(enlist `season_length)!enlist 4]}];
.tst.assert_throws["sf.seasonal_es rejects season_length = 0"; {.sf.seasonal_es[`season_length`alpha!(0; 0.3)]}];
.tst.assert_throws["sf.seasonal_es rejects negative season_length"; {.sf.seasonal_es[`season_length`alpha!(-3; 0.3)]}];
.tst.assert_throws["sf.seasonal_es rejects float season_length"; {.sf.seasonal_es[`season_length`alpha!(3.5; 0.3)]}];
.tst.assert_throws["sf.seasonal_es rejects alpha = 0"; {.sf.seasonal_es[`season_length`alpha!(4; 0f)]}];
.tst.assert_throws["sf.seasonal_es rejects alpha = 1"; {.sf.seasonal_es[`season_length`alpha!(4; 1f)]}];
.tst.assert_throws["sf.seasonal_es rejects alpha < 0"; {.sf.seasonal_es[`season_length`alpha!(4; -0.2)]}];
.tst.assert_throws["sf.seasonal_es rejects alpha > 1"; {.sf.seasonal_es[`season_length`alpha!(4; 1.2)]}];
.tst.assert_throws["sf.seasonal_es rejects null alpha"; {.sf.seasonal_es[`season_length`alpha!(4; 0n)]}];
.tst.assert_throws["sf.seasonal_es rejects unknown opt"; {.sf.seasonal_es[`season_length`alpha`bogus!(4; 0.3; 1)]}];

.tst.assert_throws["sf.seasonal_es_opt requires season_length"; {.sf.seasonal_es_opt[()!()]}];
.tst.assert_throws["sf.seasonal_es_opt rejects season_length = 0"; {.sf.seasonal_es_opt[(enlist `season_length)!enlist 0]}];
.tst.assert_throws["sf.seasonal_es_opt rejects float season_length"; {.sf.seasonal_es_opt[(enlist `season_length)!enlist 2.5]}];
.tst.assert_throws["sf.seasonal_es_opt rejects unknown opt"; {.sf.seasonal_es_opt[`season_length`alpha!(4; 0.3)]}];

/ ---------------------------------------------------------------------------
/ 2. .sf._ses_opt_alpha helper validation and bounds
/ ---------------------------------------------------------------------------
.tsfsu.a_def:.sf._ses_opt_alpha[1 2 3 4 5 6 7 8f; ()];
.tst.assert["_ses_opt_alpha default bounds within [0.1, 0.3]"; (.tsfsu.a_def>=0.1) and .tsfsu.a_def<=0.3];
.tsfsu.a_nil:.sf._ses_opt_alpha[1 2 3 4 5 6 7 8f; (::)];
.tst.assert_approx["_ses_opt_alpha (::) equals () default bounds"; .tsfsu.a_nil; .tsfsu.a_def; 1e-15];
.tsfsu.a_wide:.sf._ses_opt_alpha[1 2 3 4 5 6 7 8f; 0.01 0.99];
.tst.assert["_ses_opt_alpha wide bounds within [0.01, 0.99]"; (.tsfsu.a_wide>=0.01) and .tsfsu.a_wide<=0.99];
.tst.assert["_ses_opt_alpha monotone increasing series prefers upper bound"; .tsfsu.a_wide>0.98];
.tsfsu.a_alt:.sf._ses_opt_alpha[1 10 1 10 1 10f; 0.01 0.99];
.tst.assert["_ses_opt_alpha alternating series strictly interior"; (.tsfsu.a_alt>0.05) and .tsfsu.a_alt<0.95];

.tst.assert_throws["_ses_opt_alpha rejects empty y"; {.sf._ses_opt_alpha[0#0f; 0.01 0.99]}];
.tst.assert_throws["_ses_opt_alpha rejects non-numeric y"; {.sf._ses_opt_alpha["abc"; 0.01 0.99]}];
.tst.assert_throws["_ses_opt_alpha rejects scalar y"; {.sf._ses_opt_alpha[5f; 0.01 0.99]}];
.tst.assert_throws["_ses_opt_alpha rejects lo <= 0"; {.sf._ses_opt_alpha[1 2 3f; 0 0.5]}];
.tst.assert_throws["_ses_opt_alpha rejects hi >= 1"; {.sf._ses_opt_alpha[1 2 3f; 0.5 1]}];
.tst.assert_throws["_ses_opt_alpha rejects lo >= hi"; {.sf._ses_opt_alpha[1 2 3f; 0.5 0.5]}];
.tst.assert_throws["_ses_opt_alpha rejects reversed bounds"; {.sf._ses_opt_alpha[1 2 3f; 0.7 0.2]}];
.tst.assert_throws["_ses_opt_alpha rejects wrong-length bounds"; {.sf._ses_opt_alpha[1 2 3f; 0.1 0.2 0.3]}];
.tst.assert_throws["_ses_opt_alpha rejects null bounds"; {.sf._ses_opt_alpha[1 2 3f; 0.1 0n]}];

/ ---------------------------------------------------------------------------
/ 3. Fitted dictionary contract keys (`model`params`fitted`resid`sigma`)
/ ---------------------------------------------------------------------------
.tsfsu.ctx:`y`ds`X`id!(10 20 12 22 14 24 16 26f; 2020.01.01+til 8; (0#`)!(); `s0);
{[m]
  f:m[`fit][.tsfsu.ctx; m`opts];
  lbl:"contract keys ",string m`name;
  .tst.assert[lbl," has model"; `model in key f];
  .tst.assert[lbl," has params dict"; (`params in key f) and 99h=type f`params];
  .tst.assert[lbl," has fitted/resid/sigma"; all `fitted`resid`sigma in key f];
  .tst.assert_equal[lbl," fitted length"; count f`fitted; count .tsfsu.ctx`y];
  .tst.assert_equal[lbl," resid length"; count f`resid; count .tsfsu.ctx`y];
  if[(m`name) in `ses_opt`seasonal_es_opt;
    a:f`alpha;
    .tst.assert[lbl," optimised alpha in [0.01, 0.99]"; all (a>=0.01) and a<=0.99]];
 } each (
  .sf.ses[(enlist `alpha)!enlist 0.3];
  .sf.ses_opt[()!()];
  .sf.seasonal_es[`season_length`alpha!(2; 0.3)];
  .sf.seasonal_es_opt[(enlist `season_length)!enlist 2]);

/ ---------------------------------------------------------------------------
/ 4. Edge cases: n = 1, seasonal n < m, incomplete first season, 1..8 check, nulls
/ ---------------------------------------------------------------------------
/ Plan observed check: values 1..8, period 3, alpha 0.5 -> [4.5, 5.5, 6.5]
.tsfsu.t18:([] id:8#`s0; ds:2020.01.01+til 8; y:1f+til 8);
.tsfsu.fc18:.fc.forecast[enlist .sf.seasonal_es[`season_length`alpha!(3; 0.5)]; .tsfsu.t18; 3; (enlist `fitted)!enlist 1b];
.tst.assert_approx["seasonal_es 1..8 period 3 alpha 0.5 mean"; (.tsfsu.fc18`forecast)`seasonal_es; 4.5 5.5 6.5; 1e-14];
.tst.assert_approx["seasonal_es 1..8 period 3 alpha 0.5 fitted"; (.tsfsu.fc18`fitted)`seasonal_es; 0n 0n 0n 0n 0n 3 4 5f; 1e-14];

/ Series of length 1 for ses and ses_opt
.tsfsu.t1:([] id:enlist `s0; ds:enlist 2020.01.01; y:enlist 7.5);
.tsfsu.m1:(.sf.ses[(enlist `alpha)!enlist 0.4]; .sf.ses_opt[()!()]);
.tsfsu.r1:.fc.forecast[.tsfsu.m1; .tsfsu.t1; 3; `freq`fitted!(1D00:00:00; 1b)];
.tsfsu.r1_ps:.fc.forecast[(`panel_fit`panel_predict) _/: .tsfsu.m1; .tsfsu.t1; 3; `freq`fitted!(1D00:00:00; 1b)];
.tst.assert_approx["ses n=1 forecast repeats y[0]"; (.tsfsu.r1`forecast)`ses; 7.5 7.5 7.5; 1e-14];
.tst.assert_approx["ses_opt n=1 forecast repeats y[0]"; (.tsfsu.r1`forecast)`ses_opt; 7.5 7.5 7.5; 1e-14];
.tst.assert["ses n=1 fitted is 0n"; all null (.tsfsu.r1`fitted)`ses];
.tst.assert["ses_opt n=1 fitted is 0n"; all null (.tsfsu.r1`fitted)`ses_opt];
.tst.assert_equal["ses/ses_opt n=1 panel equals per-series forecast"; .tsfsu.r1_ps`forecast; .tsfsu.r1`forecast];
.tst.assert_equal["ses/ses_opt n=1 panel equals per-series fitted"; .tsfsu.r1_ps`fitted; .tsfsu.r1`fitted];

/ Seasonal series shorter than one season (n < m) returns all 0n forecasts and fitted
.tsfsu.ts2:([] id:2#`s0; ds:2020.01.01+til 2; y:10 20f);
.tsfsu.ms4:(.sf.seasonal_es[`season_length`alpha!(4; 0.5)]; .sf.seasonal_es_opt[(enlist `season_length)!enlist 4]);
.tsfsu.rs2:.fc.forecast[.tsfsu.ms4; .tsfsu.ts2; 4; `freq`fitted!(1D00:00:00; 1b)];
.tsfsu.rs2_ps:.fc.forecast[(`panel_fit`panel_predict) _/: .tsfsu.ms4; .tsfsu.ts2; 4; `freq`fitted!(1D00:00:00; 1b)];
.tst.assert["seasonal_es n<m returns all 0n"; all null (.tsfsu.rs2`forecast)`seasonal_es];
.tst.assert["seasonal_es_opt n<m returns all 0n"; all null (.tsfsu.rs2`forecast)`seasonal_es_opt];
.tst.assert["seasonal_es n<m fitted is all 0n"; all null (.tsfsu.rs2`fitted)`seasonal_es];
.tst.assert["seasonal_es_opt n<m fitted is all 0n"; all null (.tsfsu.rs2`fitted)`seasonal_es_opt];
.tst.assert_equal["seasonal n<m panel equals per-series forecast"; .tsfsu.rs2_ps`forecast; .tsfsu.rs2`forecast];
.tst.assert_equal["seasonal n<m panel equals per-series fitted"; .tsfsu.rs2_ps`fitted; .tsfsu.rs2`fitted];

/ Seasonal series of exact length n = m repeats the season and has all-0n fitted
.tsfsu.ts3:([] id:3#`s0; ds:2020.01.01+til 3; y:10 20 30f);
.tsfsu.ms3:(.sf.seasonal_es[`season_length`alpha!(3; 0.5)]; .sf.seasonal_es_opt[(enlist `season_length)!enlist 3]);
.tsfsu.rs3:.fc.forecast[.tsfsu.ms3; .tsfsu.ts3; 5; `freq`fitted!(1D00:00:00; 1b)];
.tst.assert_approx["seasonal_es n=m repeats season"; (.tsfsu.rs3`forecast)`seasonal_es; 10 20 30 10 20f; 1e-14];
.tst.assert_approx["seasonal_es_opt n=m repeats season"; (.tsfsu.rs3`forecast)`seasonal_es_opt; 10 20 30 10 20f; 1e-14];
.tst.assert["seasonal_es n=m fitted is all 0n"; all null (.tsfsu.rs3`fitted)`seasonal_es];

/ All-null and interior-null series across all 4 models (panel equals per-series)
.tsfsu.tnull:([] id:(6#`a),6#`b; ds:(2020.01.01+til 6),2020.01.01+til 6; y:(6#0n),1 2 0n 4 5 6f);
.tsfsu.all4:(
  .sf.ses[(enlist `alpha)!enlist 0.3];
  .sf.ses_opt[()!()];
  .sf.seasonal_es[`season_length`alpha!(3; 0.3)];
  .sf.seasonal_es_opt[(enlist `season_length)!enlist 3]);
.tsfsu.rn:.fc.forecast[.tsfsu.all4; .tsfsu.tnull; 3; `freq`fitted!(1D00:00:00; 1b)];
.tsfsu.rn_ps:.fc.forecast[(`panel_fit`panel_predict) _/: .tsfsu.all4; .tsfsu.tnull; 3; `freq`fitted!(1D00:00:00; 1b)];
.tst.assert["all-null series gives 0n across all 4 SES models";
  all {all null (select from .tsfsu.rn`forecast where id=`a) x} each `ses`ses_opt`seasonal_es`seasonal_es_opt];
.tst.assert["interior-null series propagates 0n in ses";
  all null exec ses from .tsfsu.rn`forecast where id=`b];
.tst.assert_approx["interior-null ses fitted keeps pre-null values";
  exec ses from .tsfsu.rn`fitted where id=`b; 0n 1 1.3 0n 0n 0nf; 1e-14];
.tst.assert_equal["null series panel equals per-series forecast"; .tsfsu.rn_ps`forecast; .tsfsu.rn`forecast];
.tst.assert_equal["null series panel equals per-series fitted"; .tsfsu.rn_ps`fitted; .tsfsu.rn`fitted];

/ Requesting fitted intervals signals invalid_arg (no analytic intervals)
.tsfsu.tcv:([] id:20#`s0; ds:2020.01.01+til 20; y:10f+til 20);
{[m]
  msg:.[{[m;t] .fc.forecast[enlist m; t; 2; `level`fitted!(enlist 80f; 1b)]; ""}; (m; .tsfsu.tcv); {x}];
  .tst.assert["fitted with level signals invalid_arg for ",string m`name; msg like "invalid_arg:*"];
 } each .tsfsu.all4;

/ Cross-validation with all 4 SES models (refit:1b)
.tsfsu.cv:.fc.cross_validation[.tsfsu.all4; .tsfsu.tcv; `h`n_windows`step_size!(2; 2; 2)];
.tst.assert_equal["CV refit:1b all 4 SES models row count"; count .tsfsu.cv; 4];
.tst.assert["CV refit:1b all 4 SES models non-null forecasts";
  all {not any null .tsfsu.cv x} each `ses`ses_opt`seasonal_es`seasonal_es_opt];

/ Registry entries exist for all 4 new SES constructors
.tst.assert["all 4 SES constructors registered in .fc._registry";
  all `.sf.ses`.sf.ses_opt`.sf.seasonal_es`.sf.seasonal_es_opt in key .fc._registry];
