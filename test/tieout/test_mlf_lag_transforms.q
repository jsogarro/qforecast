/ Tie-out tests for Wave M1 (qforecast.mlf lags and lag transforms)
/ Compares all 19 lag transforms + plain lags in batch and update form against
/ mlforecast 1.1.0 / coreforecast 0.0.20 fixtures in test/reference/mlf_lagtfm.json.

-1 "\ntieout: mlf lags and 19 lag transforms (daily, monthly, constant, lookup future)";

.tmlf._parse_float:{[vals]
  if[9h=type vals; :vals];
  {$[(::)~x; 0n; `float$x]} each vals
 };

.tmlf._roll_opts:{[d]
  if[not `min_samples in key d; :()!()];
  ms:d`min_samples;
  if[(::)~ms; :()!()];
  (enlist `min_samples)!enlist `long$ms
 };

.tmlf._build_spec:{[d]
  k:`$d`kind;
  if[k~`lag; :.mlf.lag[]];
  if[k~`rolling_mean; :.mlf.rolling_mean[`long$d`window_size; .tmlf._roll_opts d]];
  if[k~`rolling_std; :.mlf.rolling_std[`long$d`window_size; .tmlf._roll_opts d]];
  if[k~`rolling_min; :.mlf.rolling_min[`long$d`window_size; .tmlf._roll_opts d]];
  if[k~`rolling_max; :.mlf.rolling_max[`long$d`window_size; .tmlf._roll_opts d]];
  if[k~`rolling_quantile; :.mlf.rolling_quantile[`float$d`p; `long$d`window_size; .tmlf._roll_opts d]];
  if[k~`seasonal_rolling_mean;
    :.mlf.seasonal_rolling_mean[`long$d`season_length; `long$d`window_size; .tmlf._roll_opts d]];
  if[k~`seasonal_rolling_std;
    :.mlf.seasonal_rolling_std[`long$d`season_length; `long$d`window_size; .tmlf._roll_opts d]];
  if[k~`seasonal_rolling_min;
    :.mlf.seasonal_rolling_min[`long$d`season_length; `long$d`window_size; .tmlf._roll_opts d]];
  if[k~`seasonal_rolling_max;
    :.mlf.seasonal_rolling_max[`long$d`season_length; `long$d`window_size; .tmlf._roll_opts d]];
  if[k~`seasonal_rolling_quantile;
    :.mlf.seasonal_rolling_quantile[`float$d`p; `long$d`season_length; `long$d`window_size; .tmlf._roll_opts d]];
  if[k~`expanding_mean; :.mlf.expanding_mean[]];
  if[k~`expanding_std; :.mlf.expanding_std[]];
  if[k~`expanding_min; :.mlf.expanding_min[]];
  if[k~`expanding_max; :.mlf.expanding_max[]];
  if[k~`expanding_quantile; :.mlf.expanding_quantile[`float$d`p]];
  if[k~`ewm; :.mlf.ewm[`float$d`alpha]];
  if[k~`offset; :.mlf.offset[.tmlf._build_spec d`tfm; `long$d`n]];
  if[k~`combine; :.mlf.combine[.tmlf._build_spec d`tfm1; .tmlf._build_spec d`tfm2; `$d`op]];
  if[k~`lookup_lag; :.mlf.lookup_lag[`$d`partition_by]];
  '"unknown fixture spec kind: ",d`kind
 };

.tmlf._tol_for:{[col_str]
  $[0<count ss[col_str;"_std_"]; 1e-9; 1e-10]
 };

.tmlf.ref:.j.k raze read0 `:test/reference/mlf_lagtfm.json;

.tmlf._run_panel:{[panel]
  pnm:panel`name;
  fspecs:panel`feature_specs;
  .tst.assert["tieout mlf panel ",pnm," feature_specs non-empty"; 0<count fspecs];
  .tst.assert["tieout mlf panel ",pnm," series non-empty"; 0<count panel`series];
  {[pnm;fspecs;s]
    sid:s`id;
    y:.tmlf._parse_float s`y;
    p1:`$s`p1;
    p2:`long$s`p2;
    ctx:`y`X!(y; `p1`p2!(p1; p2));
    sidx:`long$s`sample_idx;
    feats:s`features;
    {[pnm;sid;ctx;sidx;feats;fs]
      col:fs`col;
      lag:`long$fs`lag;
      spec:.tmlf._build_spec fs`spec;
      res:.mlf._apply_lag_tfm[spec; lag; ctx];
      lbl:"tieout mlf[",pnm,"/",sid,"/",col,"]";
      .tst.assert_equal[lbl," name"; res`name; `$col];
      .tst.assert_equal[lbl," length"; count res`values; count ctx`y];
      got:(res`values) sidx;
      want:.tmlf._parse_float feats `$col;
      .tst.assert_approx[lbl," values"; got; want; .tmlf._tol_for col];
     }[pnm;sid;ctx;sidx;feats] each fspecs;
   }[pnm;fspecs] each panel`series;
 };

.tst.assert["tieout mlf_lag_transforms panels non-empty"; 0<count .tmlf.ref`panels];
.tmlf._run_panel each .tmlf.ref`panels;

/ Future X_df tie-out for LookupLag (repeated and unseen buckets across 8 recursive steps)
.tmlf._run_lookup_future:{[lf]
  fspecs:lf`feature_specs;
  {[fspecs;s]
    sid:s`id;
    tr_ctx:`y`X!(.tmlf._parse_float s`train_y; `p1`p2!(`$s`train_p1; `long$s`train_p2));
    fy:.tmlf._parse_float s`future_y;
    fp1:`$s`future_p1;
    fp2:`long$s`future_p2;
    ef:s`expected_future_features;
    {[sid;tr_ctx;fy;fp1;fp2;ef;fs]
      col:fs`col;
      lag:`long$fs`lag;
      spec:.tmlf._build_spec fs`spec;
      b:.mlf._apply_lag_tfm[spec; lag; tr_ctx];
      st:b`state;
      got:0#0f;
      k:0;
      while[k<count fy;
        fctx:(enlist `X)!enlist `p1`p2!(fp1 k; fp2 k);
        u:.mlf._update_lag_tfm[spec; st; fy k; fctx];
        got,:u`value;
        st:u`state;
        k+:1];
      want:.tmlf._parse_float ef `$col;
      lbl:"tieout mlf[lookup_future/",sid,"/",col,"]";
      .tst.assert_equal[lbl," name"; b`name; `$col];
      .tst.assert_approx[lbl," future values"; got; want; 1e-10];
     }[sid;tr_ctx;fy;fp1;fp2;ef] each fspecs;
   }[fspecs] each lf`series;
 };

.tmlf._run_lookup_future .tmlf.ref`lookup_future;
