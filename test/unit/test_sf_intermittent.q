-1 "\nunit: sf intermittent demand";

/ Trap each case independently so a failing model cannot mask the others.
.tsi.check:{[label;fn;arg]
  result:@[fn;arg;{x}];
  .tst._record["sf intermittent ",label;1b~result;-3!result]
 };
.tsi.models:`croston`croston_opt`croston_sba`adida`imapa`tsb;
.tsi.ctor:{[nm] value ` sv `,`sf,nm};
.tsi.model:{[nm]
  .tsi.ctor[nm] $[nm~`tsb; `alpha_d`alpha_p!0.2 0.3; ()!()]
 };
.tsi.table:{[y] ([] id:count[y]#`item; ds:2020.01.01+til count y; y:y)};

.tsi.check["positive sizes";{4 8f~.sf._demand x};0 -2 4 0 8f];
.tsi.check["first gap and negative occurrence";{2 1 2f~.sf._intervals x};0 -2 4 0 8f];
.tsi.check["negative occurrence probability";{0 1 1 0 1f~.sf._probability x};0 -2 4 0 8f];
.tsi.check["discard incomplete trailing chunk";{6 15f~.sf._chunk_sums[x;3]};1 2 3 4 5 6 7f];
.tsi.check["empty gaps";{(0#0f)~.sf._intervals x};5#0f];

.tsi.zeros:{[nm]
  m:.tsi.model nm;
  f:m[`fit][(enlist `y)!enlist 5#0f;m`opts];
  p:m[`predict][f;3;()!();()];
  (nm~f`model) and (all `params`fitted`resid`sigma in key f) and
    (0n 0 0 0 0f~f`fitted) and p~`mean`lo`hi!(3#0f;();())
 };
.tsi.no_level:{[nm]
  m:.tsi.model nm;
  msg:@[{.fc.forecast[enlist x;.tsi.table 0 1 0 2f;2;(enlist `level)!enlist 80];""};m;{x}];
  msg like "invalid_arg:*"
 };
{.tsi.check["all zero ",string x;.tsi.zeros;x];
 .tsi.check["requires conformal ",string x;.tsi.no_level;x]} each .tsi.models;

.tsi.check["single demand after five zeros";{
  r:.fc.forecast[enlist .sf.croston[()!()];.tsi.table x;2;()!()];
  .tst._approx_ok[r`croston;2#8f%6;1e-12]
 };0 0 0 0 0 8 0f];
.tsi.check["IMAPA drops leading remainder and rounds 2.5 to even";{
  r:.fc.forecast[enlist .sf.imapa[()!()];.tsi.table x;2;()!()];
  .tst._approx_ok[r`imapa;2#1.432098;1e-9]
 };0 4 0 0 8 0 0f];
.tsi.check["ADIDA rounds 2.5 to even";{
  r:.fc.forecast[enlist .sf.adida[()!()];.tsi.table x;2;()!()];
  .tst._approx_ok[r`adida;2#1.98;1e-9]
 };0 4 0 0 8 0 0f];
.tsi.check["Croston no positive demand uses naive";{
  r:.fc.forecast[enlist .sf.croston[()!()];.tsi.table x;2;(enlist `fitted)!enlist 1b];
  (0n -2 0f~(r`fitted)`croston) and -3 -3f~(r`forecast)`croston
 };-2 0 -3f];
.tsi.check["TSB distinct rates and alias";{
  m:.sf.tsb[`alpha_d`alpha_p`alias!(0.2;0.3;`parts)];
  r:.fc.forecast[enlist m;.tsi.table x;2;()!()];
  .tst._approx_ok[r`parts;2#0.9476208;1e-10]
 };0 4 0 0 8 0 0f];

.tsi.check["aggregate models propagate missing demand";{
  r:.fc.forecast[(.sf.adida[()!()];.sf.imapa[()!()]);.tsi.table x;1;(enlist `fitted)!enlist 1b];
  all {[r;m] (0n 1 0n~r[`fitted;m]) and (enlist 0n)~r[`forecast;m]}[r] each `adida`imapa
 };1 0n 2f];
.tsi.check["ADIDA ignores a missing value only in the dropped remainder";{
  r:.fc.forecast[(.sf.adida[()!()];.sf.imapa[()!()]);.tsi.table x;1;()!()];
  (all null r`imapa) and .tst._approx_ok[r`adida;enlist 0.5;1e-9]
 };0n 0 0 5 0f];

.tsi.saved_level:.sf._chunk_level;
.tsi.calls:0;
.sf._chunk_level:{[y;k] .tsi.calls+:1;.tsi.saved_level[y;k]};
.tsi.check["IMAPA point forecast computes only the final aggregation levels";{
  r:.fc.forecast[enlist .sf.imapa[()!()];.tsi.table x;1;()!()];
  (not null first r`imapa) and 4=.tsi.calls
 };0 0 0 8 0 0 0f];
.sf._chunk_level:.tsi.saved_level;

.tsi.bad_tsb:{[opts]
  msg:@[{.sf.tsb x;""};opts;{x}];
  $[msg like "invalid_arg:*";1b;msg]
 };
.tsi.check["TSB missing alpha_d";.tsi.bad_tsb;(enlist `alpha_p)!enlist 0.3];
.tsi.check["TSB missing alpha_p";.tsi.bad_tsb;(enlist `alpha_d)!enlist 0.2];
.tsi.check["TSB invalid alpha_d";.tsi.bad_tsb;`alpha_d`alpha_p!0 0.3];
.tsi.check["TSB invalid alpha_p";.tsi.bad_tsb;`alpha_d`alpha_p!0.2 1];
.tst.assert_equal["sf intermittent TSB nonzero series without positive sizes";
  .tst._throws_msg {.fc.forecast[enlist .tsi.model `tsb;.tsi.table -2 0 -3f;2;()!()]};
  "invalid_arg: ses_forecast requires at least 1 data point"];
