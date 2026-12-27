/ Unit tests and edge-case guards for Wave P1 (qforecast.prophet scaling, changepoints, trends)

-1 "\nunit: prophet model spec, scaling, changepoints, growth init, and trend functions";

.tptu.t20:([] ds:2020.01.01+til 20; y:10f+0.5*til 20);
.tptu.tlog:flip `ds`y`cap`floor!(2020.01.01+til 20; 12f+0.8*til 20; 35f+0.5*til 20; 5f+0.2*til 20);

/ ---------------------------------------------------------------------------
/ 1. .prophet.model defaults and validation
/ ---------------------------------------------------------------------------
.tptu.mdef:.prophet.model[()!()];
.tst.assert_equal["model default growth"; .tptu.mdef`growth; `linear];
.tst.assert_equal["model default n_changepoints"; .tptu.mdef`n_changepoints; 25];
.tst.assert_equal["model default specified_changepoints"; .tptu.mdef`specified_changepoints; 0b];
.tst.assert_approx["model default changepoint_range"; .tptu.mdef`changepoint_range; 0.8; 1e-12];
.tst.assert_equal["model default yearly_seasonality"; .tptu.mdef`yearly_seasonality; `auto];
.tst.assert_equal["model default weekly_seasonality"; .tptu.mdef`weekly_seasonality; `auto];
.tst.assert_equal["model default daily_seasonality"; .tptu.mdef`daily_seasonality; `auto];
.tst.assert_equal["model default seasonality_mode"; .tptu.mdef`seasonality_mode; `additive];
.tst.assert_equal["model default holidays_mode inherits seasonality_mode"; .tptu.mdef`holidays_mode; `additive];
.tst.assert_approx["model default seasonality_prior_scale"; .tptu.mdef`seasonality_prior_scale; 10f; 1e-12];
.tst.assert_approx["model default holidays_prior_scale"; .tptu.mdef`holidays_prior_scale; 10f; 1e-12];
.tst.assert_approx["model default changepoint_prior_scale"; .tptu.mdef`changepoint_prior_scale; 0.05; 1e-12];
.tst.assert_equal["model default mcmc_samples"; .tptu.mdef`mcmc_samples; 0];
.tst.assert_approx["model default interval_width"; .tptu.mdef`interval_width; 0.8; 1e-12];
.tst.assert_equal["model default uncertainty_samples"; .tptu.mdef`uncertainty_samples; 1000];
.tst.assert_equal["model default scaling"; .tptu.mdef`scaling; `absmax];

.tptu.mmul:.prophet.model[(enlist `seasonality_mode)!enlist `multiplicative];
.tst.assert_equal["holidays_mode defaults to multiplicative when seasonality_mode is multiplicative";
  .tptu.mmul`holidays_mode; `multiplicative];

.tptu.mmul2:.prophet.model[`seasonality_mode`holidays_mode!(`multiplicative;`additive)];
.tst.assert_equal["holidays_mode can override seasonality_mode"; .tptu.mmul2`holidays_mode; `additive];

/ mcmc_samples other than 0 signals invalid_arg
.tst.assert_equal["model accepts mcmc_samples:0"; (.prophet.model[(enlist `mcmc_samples)!enlist 0])`mcmc_samples; 0];
.tst.assert_throws["model rejects mcmc_samples > 0"; {.prophet.model[(enlist `mcmc_samples)!enlist 100]}];
.tst.assert_throws["model rejects mcmc_samples < 0"; {.prophet.model[(enlist `mcmc_samples)!enlist -1]}];
.tst.assert_throws["model rejects non-int mcmc_samples"; {.prophet.model[(enlist `mcmc_samples)!enlist 0.5]}];
.tst.assert_throws["model rejects stan_backend (excluded)"; {.prophet.model[(enlist `stan_backend)!enlist `CMDSTANPY]}];
.tst.assert_throws["model rejects unknown option"; {.prophet.model[(enlist `bogus)!enlist 1]}];
.tst.assert_throws["model rejects non-dict opts"; {.prophet.model[1 2 3]}];

/ growth, scaling, modes, prior scales, interval_width, uncertainty_samples
.tst.assert_throws["model rejects bad growth"; {.prophet.model[(enlist `growth)!enlist `cubic]}];
.tst.assert_throws["model rejects bad scaling"; {.prophet.model[(enlist `scaling)!enlist `zscore]}];
.tst.assert_throws["model rejects bad seasonality_mode"; {.prophet.model[(enlist `seasonality_mode)!enlist `exp]}];
.tst.assert_throws["model rejects bad holidays_mode"; {.prophet.model[(enlist `holidays_mode)!enlist `exp]}];
.tst.assert_throws["model rejects non-positive seasonality_prior_scale"; {.prophet.model[(enlist `seasonality_prior_scale)!enlist 0f]}];
.tst.assert_throws["model rejects negative changepoint_prior_scale"; {.prophet.model[(enlist `changepoint_prior_scale)!enlist -0.1]}];
.tst.assert_throws["model rejects inf holidays_prior_scale"; {.prophet.model[(enlist `holidays_prior_scale)!enlist 0w]}];
.tst.assert_throws["model rejects interval_width <= 0"; {.prophet.model[(enlist `interval_width)!enlist 0f]}];
.tst.assert_throws["model rejects interval_width >= 1"; {.prophet.model[(enlist `interval_width)!enlist 1f]}];
.tst.assert_throws["model rejects negative uncertainty_samples"; {.prophet.model[(enlist `uncertainty_samples)!enlist -5]}];
.tst.assert_equal["model normalizes uncertainty_samples:0b to 0";
  (.prophet.model[(enlist `uncertainty_samples)!enlist 0b])`uncertainty_samples; 0];
.tst.assert_throws["model rejects negative n_changepoints"; {.prophet.model[(enlist `n_changepoints)!enlist -1]}];
.tst.assert_throws["model rejects invalid seasonality arg"; {.prophet.model[(enlist `yearly_seasonality)!enlist `invalid]}];
.tst.assert_throws["model rejects negative seasonality order"; {.prophet.model[(enlist `weekly_seasonality)!enlist -2]}];

/ changepoint_range validation (scalar and (start; end) date/timestamp pair)
.tst.assert_throws["model rejects changepoint_range < 0"; {.prophet.model[(enlist `changepoint_range)!enlist -0.1]}];
.tst.assert_throws["model rejects changepoint_range > 1"; {.prophet.model[(enlist `changepoint_range)!enlist 1.1]}];
.tst.assert_throws["model rejects boolean changepoint_range"; {.prophet.model[(enlist `changepoint_range)!enlist 1b]}];
.tst.assert_throws["model rejects numeric pair changepoint_range"; {.prophet.model[(enlist `changepoint_range)!enlist 0 1]}];
.tst.assert_throws["model rejects 3-element date changepoint_range";
  {.prophet.model[(enlist `changepoint_range)!enlist 2020.01.01 2020.02.01 2020.03.01]}];
.tst.assert_throws["model rejects start >= end changepoint_range";
  {.prophet.model[(enlist `changepoint_range)!enlist 2020.05.01 2020.05.01]}];
.tst.assert_throws["model rejects reversed changepoint_range";
  {.prophet.model[(enlist `changepoint_range)!enlist 2020.06.01 2020.01.01]}];
.tst.assert_throws["model rejects null in changepoint_range";
  {.prophet.model[(enlist `changepoint_range)!enlist 2020.01.01 0Nd]}];

/ holidays table validation
.tptu.h_ok:([] holiday:`new_year`xmas; ds:2020.01.01 2020.12.25; lower_window:-1 0; upper_window:1 2; prior_scale:5 8f);
.tst.assert_equal["model accepts valid holidays table";
  count (.prophet.model[(enlist `holidays)!enlist .tptu.h_ok])`holidays; 2];
.tst.assert_throws["model rejects holidays missing ds";
  {.prophet.model[(enlist `holidays)!enlist ([] holiday:enlist `x)]}];
.tst.assert_throws["model rejects holidays with only lower_window";
  {.prophet.model[(enlist `holidays)!enlist ([] holiday:enlist `x; ds:enlist 2020.01.01; lower_window:enlist -1)]}];
.tst.assert_throws["model rejects holidays with positive lower_window";
  {.prophet.model[(enlist `holidays)!enlist ([] holiday:enlist `x; ds:enlist 2020.01.01; lower_window:enlist 1; upper_window:enlist 1)]}];
.tst.assert_throws["model rejects holidays with negative upper_window";
  {.prophet.model[(enlist `holidays)!enlist ([] holiday:enlist `x; ds:enlist 2020.01.01; lower_window:enlist -1; upper_window:enlist -1)]}];
.tst.assert_throws["model rejects holidays with reserved name";
  {.prophet.model[(enlist `holidays)!enlist ([] holiday:enlist `trend; ds:enlist 2020.01.01)]}];
.tst.assert_throws["model rejects holidays containing _delim_";
  {.prophet.model[(enlist `holidays)!enlist ([] holiday:enlist `a_delim_b; ds:enlist 2020.01.01)]}];
.tst.assert_throws["model rejects holidays with non-positive prior_scale";
  {.prophet.model[(enlist `holidays)!enlist ([] holiday:enlist `x; ds:enlist 2020.01.01; prior_scale:enlist 0f)]}];

/ ---------------------------------------------------------------------------
/ 2. Changepoint edge cases required by Wave P1 TDD order
/ ---------------------------------------------------------------------------
/ User-given changepoints outside history (too low, too high)
.tst.assert_throws["changepoints rejects date before history start";
  {m:.prophet.model[(enlist `changepoints)!enlist enlist 2019.12.31];
   sr:.prophet._setup[m; .tptu.t20; 1b];
   .prophet._changepoints[sr`model]}];

.tst.assert_throws["changepoints rejects date after history end";
  {m:.prophet.model[(enlist `changepoints)!enlist enlist 2020.01.21];
   sr:.prophet._setup[m; .tptu.t20; 1b];
   .prophet._changepoints[sr`model]}];

/ n_changepoints larger than history allows is capped at hist_size - 1
.tptu.mcap:.prophet._changepoints[(.prophet._setup[.prophet.model[`n_changepoints`changepoint_range!(25; 0.8)]; 10#.tptu.t20; 1b])`model];
.tst.assert_equal["n_changepoints capped at hist_size - 1"; .tptu.mcap`n_changepoints; 7];
.tst.assert_equal["capped changepoints count equals 7"; count .tptu.mcap`changepoints; 7];

/ Zero changepoints use dummy [0]
.tptu.mz1:.prophet._changepoints[(.prophet._setup[.prophet.model[(enlist `n_changepoints)!enlist 0]; .tptu.t20; 1b])`model];
.tst.assert_equal["n_changepoints:0 gives empty changepoints"; count .tptu.mz1`changepoints; 0];
.tst.assert_equal["n_changepoints:0 uses dummy [0]"; .tptu.mz1`changepoints_t; enlist 0f];

.tptu.mz2:.prophet._changepoints[(.prophet._setup[.prophet.model[(enlist `changepoints)!enlist 0#2020.01.01]; .tptu.t20; 1b])`model];
.tst.assert_equal["empty explicit changepoints uses dummy [0]"; .tptu.mz2`changepoints_t; enlist 0f];

.tptu.mz3:.prophet._changepoints[(.prophet._setup[.prophet.model[(enlist `changepoint_range)!enlist 0f]; .tptu.t20; 1b])`model];
.tst.assert_equal["changepoint_range:0 sets n_changepoints to 0"; .tptu.mz3`n_changepoints; 0];
.tst.assert_equal["changepoint_range:0 gives empty changepoints"; count .tptu.mz3`changepoints; 0];
.tst.assert_equal["changepoint_range:0 gives empty changepoints and dummy [0]"; .tptu.mz3`changepoints_t; enlist 0f];

/ Unsorted user changepoints stay sorted and aligned with changepoints_t
.tptu.muns:.prophet._changepoints[(.prophet._setup[
  .prophet.model[(enlist `changepoints)!enlist 2020.01.15 2020.01.05]; .tptu.t20; 1b])`model];
.tst.assert_equal["unsorted explicit changepoints are sorted ascending";
  .tptu.muns`changepoints; 2020.01.05 2020.01.15];
.tst.assert_approx["unsorted explicit changepoints aligned with changepoints_t";
  .tptu.muns`changepoints_t; 4 14%19f; 1e-12];

/ changepoint_range as a (start; end) pair: valid overlap and non-overlapping rejection
.tptu.mrng:.prophet._changepoints[(.prophet._setup[
  .prophet.model[`n_changepoints`changepoint_range!(3; 2020.01.05 2020.01.15)]; .tptu.t20; 1b])`model];
.tst.assert["changepoint_range tuple places changepoints within [start, end]";
  all (.tptu.mrng[`changepoints]>=2020.01.05) and .tptu.mrng[`changepoints]<=2020.01.15];
.tst.assert_equal["changepoint_range tuple count"; count .tptu.mrng`changepoints; 3];

.tst.assert_throws["changepoint_range tuple outside history signals invalid_arg";
  {m:.prophet.model[(enlist `changepoint_range)!enlist 2021.01.01 2021.06.01];
   sr:.prophet._setup[m; .tptu.t20; 1b];
   .prophet._changepoints[sr`model]}];

/ Single-atom explicit changepoint is normalized cleanly
.tptu.matom:.prophet._changepoints[(.prophet._setup[
  .prophet.model[(enlist `changepoints)!enlist 2020.01.10]; .tptu.t20; 1b])`model];
.tst.assert_equal["single atom changepoint normalized to vector"; .tptu.matom`changepoints; enlist 2020.01.10];
.tst.assert_approx["single atom changepoints_t"; .tptu.matom`changepoints_t; enlist 9f%19f; 1e-12];

/ ---------------------------------------------------------------------------
/ 3. Scaling, cap/floor, zero-scale, constant y, and sorting
/ ---------------------------------------------------------------------------
/ cap <= floor rejection (explicit floor and default floor)
.tst.assert_throws["logistic rejects cap = floor";
  {.prophet._setup[.prophet.model[(enlist `growth)!enlist `logistic];
    ![.tptu.tlog; (); 0b; (enlist `cap)!enlist .tptu.tlog`floor]; 1b]}];

.tst.assert_throws["logistic rejects cap < floor";
  {.prophet._setup[.prophet.model[(enlist `growth)!enlist `logistic];
    ![.tptu.tlog; (); 0b; (enlist `cap)!enlist (.tptu.tlog`floor)-1f]; 1b]}];

.tst.assert_throws["logistic rejects cap <= default floor 0 (absmax)";
  {.prophet._setup[.prophet.model[(enlist `growth)!enlist `logistic];
    ([] ds:2020.01.01+til 5; y:-5 -4 -3 -2 -1f; cap:0 1 2 3 4f); 1b]}];

.tst.assert_throws["logistic rejects missing cap";
  {.prophet._setup[.prophet.model[(enlist `growth)!enlist `logistic]; .tptu.t20; 1b]}];

.tst.assert_throws["logistic with logistic_floor rejects future missing floor";
  {sr:.prophet._setup[.prophet.model[(enlist `growth)!enlist `logistic]; .tptu.tlog; 1b];
   .prophet._setup[sr`model; ([] ds:2020.01.21 2020.01.22; cap:50 51f); 0b]}];

/ Logistic with floor under absmax and minmax
.tptu.la:.prophet._setup[.prophet.model[`growth`scaling!(`logistic;`absmax)]; .tptu.tlog; 1b];
.tst.assert_equal["logistic+floor absmax sets logistic_floor:1b"; (.tptu.la`model)`logistic_floor; 1b];
.tst.assert_approx["logistic+floor absmax y_min"; (.tptu.la`model)`y_min; min abs (.tptu.tlog`y)-.tptu.tlog`floor; 1e-12];
.tst.assert_approx["logistic+floor absmax y_scale"; (.tptu.la`model)`y_scale; max abs (.tptu.tlog`y)-.tptu.tlog`floor; 1e-12];

.tptu.lm:.prophet._setup[.prophet.model[`growth`scaling!(`logistic;`minmax)]; .tptu.tlog; 1b];
.tst.assert_equal["logistic+floor minmax sets logistic_floor:1b"; (.tptu.lm`model)`logistic_floor; 1b];
.tst.assert_approx["logistic+floor minmax y_min"; (.tptu.lm`model)`y_min; min .tptu.tlog`floor; 1e-12];
.tst.assert_approx["logistic+floor minmax y_scale"; (.tptu.lm`model)`y_scale; (max .tptu.tlog`cap)-min .tptu.tlog`floor; 1e-12];

/ Linear ignores floor column and overwrites df floor
.tptu.linfl:.prophet._setup[.prophet.model[`growth`scaling!(`linear;`absmax)]; .tptu.tlog; 1b];
.tst.assert_equal["linear ignores floor column for logistic_floor"; (.tptu.linfl`model)`logistic_floor; 0b];
.tst.assert_approx["linear absmax sets df floor to 0"; (.tptu.linfl`df)`floor; 20#0f; 1e-12];

/ Zero-scale series gets y_scale = 1
.tptu.tzero:([] ds:2020.01.01+til 10; y:10#0f);
.tptu.sza:.prophet._setup[.prophet.model[(enlist `scaling)!enlist `absmax]; .tptu.tzero; 1b];
.tptu.szm:.prophet._setup[.prophet.model[(enlist `scaling)!enlist `minmax]; .tptu.tzero; 1b];
.tst.assert_equal["zero series absmax gets y_scale 1"; (.tptu.sza`model)`y_scale; 1f];
.tst.assert_equal["zero series minmax gets y_scale 1"; (.tptu.szm`model)`y_scale; 1f];

/ Constant y scaling and growth initial values
.tptu.tconst:([] ds:2020.01.01+til 10; y:10#7f);
.tptu.sca:.prophet._setup[.prophet.model[`growth`scaling!(`linear;`absmax)]; .tptu.tconst; 1b];
.tptu.scm:.prophet._setup[.prophet.model[`growth`scaling!(`linear;`minmax)]; .tptu.tconst; 1b];
.tptu.sfa:.prophet._setup[.prophet.model[`growth`scaling!(`flat;`absmax)]; .tptu.tconst; 1b];
.tptu.sfm:.prophet._setup[.prophet.model[`growth`scaling!(`flat;`minmax)]; .tptu.tconst; 1b];
.tst.assert_approx["const y linear absmax y_scale"; (.tptu.sca`model)`y_scale; 7f; 1e-12];
.tst.assert_approx["const y linear absmax init k,m"; (.prophet._init_growth[.tptu.sca`model;.tptu.sca`df])`k`m; 0 1f; 1e-12];
.tst.assert_approx["const y linear minmax y_scale"; (.tptu.scm`model)`y_scale; 1f; 1e-12];
.tst.assert_approx["const y linear minmax init k,m"; (.prophet._init_growth[.tptu.scm`model;.tptu.scm`df])`k`m; 0 0f; 1e-12];
.tst.assert_approx["const y flat absmax init k,m"; (.prophet._init_growth[.tptu.sfa`model;.tptu.sfa`df])`k`m; 0 1f; 1e-12];
.tst.assert_approx["const y flat minmax init k,m"; (.prophet._init_growth[.tptu.sfm`model;.tptu.sfm`df])`k`m; 0 0f; 1e-12];

/ _setup drops null y rows (matching Prophet.fit) and rejects < 2 non-null rows;
/ direct _init_growth on shifted t translates logistic midpoint by t[i0]
.tptu.tnull:([] ds:2020.01.01+til 6; y:0n 10 12 14 16 0nf);
.tptu.snull:.prophet._setup[.prophet.model[()!()]; .tptu.tnull; 1b];
.tst.assert_equal["_setup drops null y rows before scaling"; count .tptu.snull`df; 4];
.tst.assert_equal["_setup start ignores leading null y row"; (.tptu.snull`model)`start; 2020.01.02];
.tst.assert_equal["_setup t_scale ignores leading/trailing null y rows"; (.tptu.snull`model)`t_scale; 3D00:00:00];
.tptu.ign:.prophet._init_growth[.tptu.snull`model; .tptu.snull`df];
.tst.assert_approx["_init_growth linear on trimmed non-null df";
  .tptu.ign`k`m; (0.375; 0.625); 1e-12];
.tptu.tnull1:([] ds:2020.01.01+til 3; y:0n 10 0nf);
.tst.assert_throws_like["_setup rejects fewer than 2 non-null y rows (linear)";
  {.prophet._setup[.prophet.model[()!()]; .tptu.tnull1; 1b]}; "*less than 2 non-NaN*"];
.tst.assert_throws_like["_setup rejects fewer than 2 non-null y rows (flat)";
  {.prophet._setup[.prophet.model[(enlist `growth)!enlist `flat]; .tptu.tnull1; 1b]}; "*less than 2 non-NaN*"];
.tst.assert_throws["_init_growth flat rejects all-null y_scaled";
  {.prophet._init_growth[.prophet.model[(enlist `growth)!enlist `flat]; ([] ds:2020.01.01 2020.01.02; t:0 1f; y_scaled:0n 0nf)]}];

/ Logistic _setup drops null y rows so null-row cap does not distort scaling;
/ direct _init_growth with shifted t translates logistic midpoint by t[i0]
.tptu.tl_null:flip `ds`y`cap`floor!(2020.01.01+til 6; 0n 12 15 18 21 0nf; 200 30 30 30 30 200f; 6#0f);
.tptu.sl_null:.prophet._setup[.prophet.model[`growth`scaling!(`logistic;`minmax)]; .tptu.tl_null; 1b];
.tst.assert_approx["_setup logistic minmax drops null-y rows before max(cap) scaling";
  (.tptu.sl_null`model)`y_scale; 30f; 1e-12];
.tptu.df_shift:flip `ds`t`y_scaled`cap_scaled!(2020.01.01+til 6; 0 0.2 0.4 0.6 0.8 1f; 0n 0.4 0.5 0.6 0.7 0n; 6#1f);
.tptu.ig_shift:.prophet._init_growth[`logistic; .tptu.df_shift];
.tptu.pl_shift:.prophet.piecewise_logistic[0.2 0.8; 1 1f; 0#0f; .tptu.ig_shift`k; .tptu.ig_shift`m; 0#0f];
.tst.assert_approx["_init_growth logistic translates midpoint by t[i0] when t[i0] != 0";
  .tptu.pl_shift; 0.4 0.7; 1e-12];

/ Unsorted input is sorted by ds ascending; identical ds rejected; inf y rejected
.tptu.tuns:reverse .tptu.t20;
.tptu.suns:.prophet._setup[.prophet.model[()!()]; .tptu.tuns; 1b];
.tst.assert_equal["_setup sorts ds ascending"; (.tptu.suns`df)`ds; .tptu.t20`ds];
.tst.assert_approx["_setup sorts y with ds"; (.tptu.suns`df)`y; .tptu.t20`y; 1e-12];

.tst.assert_throws["_setup rejects identical ds (zero t_scale)";
  {.prophet._setup[.prophet.model[()!()]; ([] ds:2020.01.01 2020.01.01; y:1 2f); 1b]}];
.tst.assert_throws["_setup rejects infinite y";
  {.prophet._setup[.prophet.model[()!()]; ([] ds:2020.01.01 2020.01.02; y:1 0w); 1b]}];
.tst.assert_throws["_setup rejects null ds";
  {.prophet._setup[.prophet.model[()!()]; ([] ds:2020.01.01 0Nd; y:1 2f); 1b]}];
.tst.assert_throws["_setup rejects empty table";
  {.prophet._setup[.prophet.model[()!()]; 0#.tptu.t20; 1b]}];
.tst.assert_throws["_setup rejects init_scales:0b on uninitialized model";
  {.prophet._setup[.prophet.model[()!()]; .tptu.t20; 0b]}];

/ ---------------------------------------------------------------------------
/ 4. Trend static functions & predict_trend edge cases
/ ---------------------------------------------------------------------------
/ piecewise_linear: empty changepoints, unsorted changepoints, continuity
.tst.assert_approx["piecewise_linear empty changepoints";
  .prophet.piecewise_linear[0 0.5 1f; 0#0f; 2f; 3f; 0#0f]; 3 4 5f; 1e-12];
.tst.assert_approx["piecewise_linear unsorted changepoints match sorted";
  .prophet.piecewise_linear[0 0.25 0.5 0.75 1f; 0.4 -0.2; 1f; 0.5; 0.6 0.3];
  .prophet.piecewise_linear[0 0.25 0.5 0.75 1f; -0.2 0.4; 1f; 0.5; 0.3 0.6]; 1e-12];
.tst.assert_throws["piecewise_linear rejects mismatched deltas/changepoints_t";
  {.prophet.piecewise_linear[0 1f; 0.1 0.2; 1f; 0f; enlist 0.5]}];
.tst.assert_throws["piecewise_linear rejects empty t";
  {.prophet.piecewise_linear[0#0f; 0#0f; 1f; 0f; 0#0f]}];

/ piecewise_logistic: empty changepoints, scalar cap broadcast, continuity at changepoints
.tst.assert_approx["piecewise_logistic empty changepoints";
  .prophet.piecewise_logistic[0 0.5 1f; 10 10 10f; 0#0f; 2f; 0.5; 0#0f];
  10f%1f+exp neg 2f*(0 0.5 1f)-0.5; 1e-12];
.tst.assert_approx["piecewise_logistic scalar cap equals constant vector cap";
  .prophet.piecewise_logistic[0 0.5 1f; 10f; 0.5 -0.3; 1.2; 0.4; 0.3 0.7];
  .prophet.piecewise_logistic[0 0.5 1f; 10 10 10f; 0.5 -0.3; 1.2; 0.4; 0.3 0.7]; 1e-12];
.tptu.lcont:.prophet.piecewise_logistic[(0.3-1e-9; 0.3; 0.7-1e-9; 0.7); 10f; 0.8 -0.4; 1.5; 0.5; 0.3 0.7];
.tst.assert_approx["piecewise_logistic continuous at changepoints";
  .tptu.lcont 0 2; .tptu.lcont 1 3; 1e-7];
.tst.assert_approx["piecewise_logistic unsorted changepoints match sorted";
  .prophet.piecewise_logistic[0 0.25 0.5 0.75 1f; 10f; -0.4 0.8; 1.5; 0.5; 0.7 0.3];
  .prophet.piecewise_logistic[0 0.25 0.5 0.75 1f; 10f; 0.8 -0.4; 1.5; 0.5; 0.3 0.7]; 1e-12];
.tptu.lucont:.prophet.piecewise_logistic[(0.3-1e-9; 0.3; 0.7-1e-9; 0.7); 10f; -0.4 0.8; 1.5; 0.5; 0.7 0.3];
.tst.assert_approx["piecewise_logistic unsorted continuous at changepoints";
  .tptu.lucont 0 2; .tptu.lucont 1 3; 1e-7];
.tst.assert_throws["piecewise_logistic rejects cap length mismatch";
  {.prophet.piecewise_logistic[0 0.5 1f; 10 10f; 0#0f; 1f; 0f; 0#0f]}];
.tst.assert_throws["piecewise_logistic rejects mismatched deltas/changepoints_t";
  {.prophet.piecewise_logistic[0 1f; 10 10f; 0.1 0.2; 1f; 0f; enlist 0.5]}];

/ flat_trend
.tst.assert_approx["flat_trend returns constant vector";
  .prophet.flat_trend[0 0.5 1.5; 2.5]; 2.5 2.5 2.5; 1e-12];
.tst.assert_throws["flat_trend rejects empty t"; {.prophet.flat_trend[0#0f; 1f]}];
.tst.assert_throws["flat_trend rejects null m"; {.prophet.flat_trend[0 1f; 0n]}];

/ predict_trend with multi-sample params (averaging) and unfitted rejection
.tptu.sr0:.prophet._setup[.prophet.model[()!()]; .tptu.t20; 1b];
.tptu.fm0:.prophet._changepoints[.tptu.sr0`model];
.tst.assert_throws["predict_trend rejects model without params";
  {.prophet.predict_trend[.tptu.fm0; .tptu.t20]}];
.tptu.fm1:.tptu.fm0;
.tptu.fm1[`params]:`k`m`delta!(0.2 0.4; 0.5 0.7; ((count .tptu.fm0`changepoints_t)#0.01; (count .tptu.fm0`changepoints_t)#0.03));
.tptu.fm2:.tptu.fm0;
.tptu.fm2[`params]:`k`m`delta!(0.3; 0.6; (count .tptu.fm0`changepoints_t)#0.02);
.tst.assert_approx["predict_trend averages multi-sample params";
  .prophet.predict_trend[.tptu.fm1; ([] ds:.tptu.t20`ds)];
  .prophet.predict_trend[.tptu.fm2; ([] ds:.tptu.t20`ds)]; 1e-12];

/ Pre-scaled predict_trend validates finite y_scale, t, floor, and cap_scaled
.tptu.fm_uninit:.prophet.model[()!()];
.tptu.fm_uninit[`params]:`k`m`delta!(0.2; 0.5; 0#0f);
.tst.assert_throws["predict_trend pre-scaled rejects uninitialized y_scale:0n";
  {.prophet.predict_trend[.tptu.fm_uninit; flip `t`floor!(0 0.5 1f; 0 0 0f)]}];
.tst.assert_throws["predict_trend pre-scaled rejects non-finite t";
  {.prophet.predict_trend[.tptu.fm2; flip `t`floor!(0 0n 1f; 0 0 0f)]}];
.tst.assert_throws["predict_trend pre-scaled rejects non-finite floor";
  {.prophet.predict_trend[.tptu.fm2; flip `t`floor!(0 0.5 1f; 0 0w 0f)]}];
.tptu.fm_log_bad:.prophet.model[(enlist `growth)!enlist `logistic];
.tptu.fm_log_bad[`y_scale]:10f;
.tptu.fm_log_bad[`params]:`k`m`delta!(1f; 0.5; 0#0f);
.tst.assert_throws["predict_trend pre-scaled logistic rejects non-finite cap_scaled";
  {.prophet.predict_trend[.tptu.fm_log_bad; flip `t`floor`cap_scaled!(0 0.5 1f; 0 0 0f; 1 0n 1f)]}];

/ ---------------------------------------------------------------------------
/ 5. Phase 3 edge cases: exact rounding/ratio/cap, long date spans, int inf,
/    type-safe guards, unsorted predict_trend order, ragged delta matrix
/ ---------------------------------------------------------------------------
/ Exact half-to-even rounding above 0.5 (avoids kdb tolerant equality at 1e-15)
.tst.assert_equal["_round_even rounds 12.5 + 1e-15 up to 13";
  .prophet._round_even enlist 12.5+1e-15; enlist 13];
.tst.assert_equal["_round_even keeps exact 12.5 tie at 12";
  .prophet._round_even enlist 12.5; enlist 12];

/ Exact 0.01 logistic ratio boundary: 0.01 + 1e-14 must NOT trigger 1.05*r0 perturbation
.tptu.r1_b:2f;
.tptu.r0_b:2.01+1e-14;
.tptu.df_rb:flip `ds`t`y_scaled`cap_scaled!(2020.01.01 2020.01.02; 0 1f; (1f%.tptu.r0_b; 1f%.tptu.r1_b); 1 1f);
.tptu.ig_rb:.prophet._init_growth[`logistic; .tptu.df_rb];
.tst.assert_approx["_init_growth logistic does not perturb when abs(r0-r1) = 0.01 + 1e-14";
  .tptu.ig_rb`k; (log .tptu.r0_b-1f)-log .tptu.r1_b-1f; 1e-12];

/ Long date span (> 292 years) avoids timestamp overflow in _setup and _changepoints
.tptu.t_long:([] ds:1700.01.01 2000.01.01 2300.01.01; y:10 20 30f);
.tptu.sr_long:@[{.prophet._setup[.prophet.model[(enlist `n_changepoints)!enlist 1]; x; 1b]}; .tptu.t_long; {(`err; x)}];
.tst.assert["_setup handles >292-year date span without timestamp overflow"; 99h=type .tptu.sr_long];
if[99h=type .tptu.sr_long;
  .tst.assert_approx["_setup >292-year t endpoints are 0 and 1";
    (.tptu.sr_long`df)`t; 0f,((`float$`long$2000.01.01-1700.01.01)%`float$`long$2300.01.01-1700.01.01),1f; 1e-12];
  .tptu.cp_long:.prophet._changepoints[.tptu.sr_long`model];
  .tst.assert["changepoints_t finite on >292-year date span"; all (not null .tptu.cp_long`changepoints_t) and 0w>abs .tptu.cp_long`changepoints_t]];

/ Pre-scaled logistic predict_trend rejects cap_scaled <= 0
.tst.assert_throws["predict_trend pre-scaled logistic rejects zero cap_scaled";
  {.prophet.predict_trend[.tptu.fm_log_bad; flip `t`floor`cap_scaled!(0 0.5 1f; 0 0 0f; 1 0 1f)]}];
.tst.assert_throws["predict_trend pre-scaled logistic rejects negative cap_scaled";
  {.prophet.predict_trend[.tptu.fm_log_bad; flip `t`floor`cap_scaled!(0 0.5 1f; 0 0 0f; 1 -0.5 1f)]}];

/ Integer infinities rejected with invalid_arg
.tst.assert_throws["model rejects 0W n_changepoints"; {.prophet.model[(enlist `n_changepoints)!enlist 0W]}];
.tst.assert_throws["model rejects 0Wi uncertainty_samples"; {.prophet.model[(enlist `uncertainty_samples)!enlist 0Wi]}];
.tst.assert_throws["model rejects 0Wh seasonality order"; {.prophet.model[(enlist `yearly_seasonality)!enlist 0Wh]}];
.tst.assert_throws["model rejects 0W changepoint_prior_scale"; {.prophet.model[(enlist `changepoint_prior_scale)!enlist 0W]}];
.tst.assert_throws["_setup rejects 0W in y column"; {.prophet._setup[.prophet.model[()!()]; ([] ds:2020.01.01 2020.01.02; y:1 0W); 1b]}];
.tst.assert_throws["piecewise_linear rejects 0W in t"; {.prophet.piecewise_linear[0 0W; 0#0f; 1f; 0f; 0#0f]}];
.tst.assert_throws["flat_trend rejects 0W in m"; {.prophet.flat_trend[0 1f; 0W]}];

/ Exact 0f < cap - floor accepts tiny positive gap at high offset
.tptu.t_tinygap:flip `ds`y`cap`floor!(2020.01.01 2020.01.02; 1e6 1e6f; 1e6 1e6f; (1e6-1e-9; 1e6-1e-9));
.tptu.sr_tg:@[{.prophet._setup[.prophet.model[(enlist `growth)!enlist `logistic]; x; 1b]}; .tptu.t_tinygap; {(`err; x)}];
.tst.assert["_setup accepts tiny positive cap - floor gap (1e-9 at 1e6)"; 99h=type .tptu.sr_tg];

/ Short-circuiting type guards in .prophet.model and predict_trend raise invalid_arg (not 'type)
.tst.assert_throws["model rejects string growth with invalid_arg"; {.prophet.model[(enlist `growth)!enlist "linear"]}];
.tst.assert_throws["model rejects symbol mcmc_samples with invalid_arg"; {.prophet.model[(enlist `mcmc_samples)!enlist `zero]}];
.tst.assert_throws["model rejects string seasonality_prior_scale with invalid_arg"; {.prophet.model[(enlist `seasonality_prior_scale)!enlist "10"]}];
.tst.assert_throws["model rejects string interval_width with invalid_arg"; {.prophet.model[(enlist `interval_width)!enlist "0.8"]}];
.tst.assert_throws["model rejects string n_changepoints with invalid_arg"; {.prophet.model[(enlist `n_changepoints)!enlist "5"]}];
.tst.assert_throws["model rejects string uncertainty_samples with invalid_arg"; {.prophet.model[(enlist `uncertainty_samples)!enlist "10"]}];
.tst.assert_throws["predict_trend rejects non-dict model with invalid_arg"; {.prophet.predict_trend[42; .tptu.t20]}];
.tst.assert_throws["predict_trend rejects ragged 0h delta matrix with invalid_arg";
  {fm:.tptu.fm2; fm[`params]:`k`m`delta!(0.3; 0.6; (0.1 0.2; enlist 0.3)); .prophet.predict_trend[fm; ([] ds:.tptu.t20`ds)]}];

/ predict_trend preserves caller row order when future ds is unsorted
.tptu.fut_uns:([] ds:reverse .tptu.t20`ds);
.tst.assert_approx["predict_trend preserves unsorted future row order";
  .prophet.predict_trend[.tptu.fm2; .tptu.fut_uns];
  reverse .prophet.predict_trend[.tptu.fm2; ([] ds:.tptu.t20`ds)]; 1e-12];

/ piecewise_logistic sequential rate accumulation matches Prophet under near-cancelling deltas
.tptu.pl_can:.prophet.piecewise_logistic[0 0.25 0.5 0.75 1f; 10f; (1f-1e8; 1e8-1f); 1e8; 0.5; 0.3 0.7];
.tst.assert["piecewise_logistic finite on near-cancelling deltas"; all (not null .tptu.pl_can) and 0w>abs .tptu.pl_can];
