-1 "\ntieout: MinTrace and OptimalCombination";

.th3.ref:.j.k raze read0 `:test/reference/hts_mintrace.json;
.th3.g:.th3.ref`guards;
.th3.methods:`ols`wls_struct`wls_var`mint_shrink`mint_cov;

.th3.check:{[label;f]
  result:@[{x[]};f;{x}];
  .tst._record["hts3 ",label;1b~result;$[10h=type result;result;""]]
 };

.th3.rec:{[kind;m]
  o:(enlist `method)!enlist m;
  $[kind~`min_trace;.hts.min_trace o;.hts.optimal_combination o]
 };

.th3.tie:{[c;kind;m;unused]
  s:.thts2._make_s c`S;
  tags:.thts2._make_tags[c`tag_levels;c`tags];
  yh:.thts2._make_table c`Y_hat;
  fit:.thts2._make_table c`Y;
  models:$[m~`mint_cov;enlist `AutoETS;`Naive`AutoETS];
  r:.th3.rec[kind;m];
  got:.hts.reconcile[reverse yh;s;tags;r;`fitted`models!(reverse fit;models)];
  names:`$(string models),\:("_",(string kind),"_",string m);
  if[not (cols got)~(cols yh),names; :"wrong columns"];
  tol:$["wide"~c`name;1e-8;1e-9];
  all {[s;got;expected;tol;col]
    mat:4 cut got col;
    bottom:(neg count s`bottom)#mat;
    .tst._approx_ok[got col;expected col;tol] and .tst._approx_ok[mat;.hts._sum_up[s;bottom];1e-9]
   }[s;got;c`expected;tol] each names
 };

.th3.shrink:{[c;model;unused]
  fit:.thts2._make_table c`Y;
  n:(count fit) div count (c`S)`ids;
  ids:`$(c`S)`ids;
  res:(n cut (fit`y)-fit model) (distinct fit`id)?ids;
  got:.hts._w_shrink[res;2e-8];
  ref:(c`shrink)model;
  k:count ref`W;
  .tst._approx_ok[got`intensity;ref`intensity;1e-10] and
    .tst._approx_ok[(got`W)[til k;til k];ref`W;1e-9]
 };

{[c]
  {[c;m] .th3.check[c[`name]," min_trace ",string m;.th3.tie[c;`min_trace;m;]]}[c] each .th3.methods;
  {[c;m] .th3.check[c[`name]," optimal_combination ",string m;.th3.tie[c;`optimal_combination;m;]]}[c] each `ols`wls_struct;
  {[c;m] .th3.check[c[`name]," shrink intensity and W ",string m;.th3.shrink[c;m;]]}[c] each `Naive`AutoETS;
 } each .th3.ref`cases;
