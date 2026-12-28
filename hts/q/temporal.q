.hts.future_frame:{[t;freq;h]
  .fc.future_frame[t;h;(enlist `freq)!enlist freq]
 };

.hts._temporal_spec:{[spec]
  .fc.validate[99h=type spec;"temporal spec must be a dictionary"];
  levels:key spec;
  sizes:value spec;
  .fc.validate[(11h=type levels) and (0<count levels) and not any null levels;
    "temporal levels must be non-empty symbols"];
  .fc.validate[(count levels)=count distinct levels;"temporal levels must be unique"];
  .fc.validate[(type sizes) in 5 6 7h;"temporal factors must be integers"];
  .fc.validate[all (sizes>0) and not sizes in (0Wh;0Wi;0W);"temporal factors must be positive and finite"];
  .fc.validate[(count sizes)=count distinct sizes;"temporal factors must be unique"];
  .fc.validate[1=last sizes;"last temporal factor must be 1"];
 };

.hts._temporal_level:{[t;names;targets;ex;pos;level;size]
  ic:names 1; tc:names 2;
  blocks:pos div size;
  labels:`$((string level),"-"),/:string 1+til 1+max blocks;
  groups:value group flip `series`block!(t ic;blocks);
  ends:last each groups;
  ord:iasc ends;
  ends:ends ord;
  vals:.hts._group_values[t;groups ord;targets;ex];
  flip names!(labels blocks ends;t[ic] ends;t[tc] ends),vals
 };

.hts.aggregate_temporal:{[t;spec;opts]
  .hts._temporal_spec spec;
  o:.fc._opts[opts;`id_col`time_col`id_time_col`target_cols`exog_vars`aggregation_type];
  ic:$[`id_col in key o;o`id_col;`id];
  tc:$[`time_col in key o;o`time_col;`ds];
  pc:$[`id_time_col in key o;o`id_time_col;`temporal_id];
  .fc.validate[$[-11h=type pc;not null pc;0b];"id_time_col must be a non-null symbol"];
  t:.fc._unenum_id[t;ic];
  .fc._check_table[t;ic;tc];
  mode:$[`aggregation_type in key o;o`aggregation_type;`local];
  .fc.validate[(mode~`local) or mode~`global;"aggregation_type must be local or global"];
  targets:$[(2=count cols t) and not `target_cols in key o;0#`;.hts._target_cols[t;o]];
  ex:$[`exog_vars in key o;.hts._norm_exog[t;o`exog_vars];()];
  names:pc,ic,tc,targets,$[count ex;ex[;0];0#`];
  .fc.validate[(count names)=count distinct names;"duplicate temporal output columns"];
  .hts._check_no_nulls[t;cols t;targets,$[count ex;ex[;1];0#`]];
  t:(ic,tc) xasc t;
  if[mode~`global;
    grids:value (t tc) group t ic;
    .fc.validate[all (first grids)~/:grids;"put all series on a common date grid or use local aggregation"]];
  pos:$[mode~`global;(distinct t tc)?t tc;raze til each count each value group t ic];
  frames:.hts._temporal_level[t;names;targets;ex;pos;;]'[key spec;value spec];
  tags:(key spec)!{[pc;f] distinct f pc}[pc] each frames;
  / The global reference orders dense columns by the last occurrence of each position.
  bottom:$[mode~`global;pos asc last each value group pos;distinct pos];
  parents:raze {[bottom;size]
    g:group bottom div size;
    g asc key g
   }[bottom] each -1_value spec;
  idx:parents,enlist each til count bottom;
  s:`ids`bottom`idx!(raze value tags;last value tags;idx);
  `Y`S`tags!(raze frames;s;tags)
 };

.hts._cross_id:{[a;b] `$(string a),"//",string b};
.hts._cross_product:{[a;b]
  raze {[b;v] .hts._cross_id[v;] each b}[b] each a
 };

.hts.cross_temporal_tags:{[t;cs;te]
  .fc.validate[98h=type t;"expected an unkeyed table"];
  {[t;c]
    .fc.validate[c in cols t;"missing column: ",string c];
    .fc.validate[(11h=type t c) and not any null t c;"expected non-null symbols in ",string c]
   }[t] each `id`temporal_id;
  {[tags]
    .fc.validate[(99h=type tags) and 0<count tags;"expected non-empty tags"];
    .fc.validate[(11h=type key tags) and all 11h=type each value tags;"expected symbol tag lists"]
   } each (cs;te);
  ids:.hts._cross_id'[t`id;t`temporal_id];
  levels:.hts._cross_product[key cs;key te];
  members:raze {[te;v] .hts._cross_product[v;] each value te}[te] each value cs;
  `Y`tags!((update cross_temporal_id:ids from t);levels!members)
 };

.hts._align_temporal:{[t;s;ic;tc;pc]
  t:.fc._unenum_id[t;ic];
  .fc._check_table[t;ic;tc];
  .fc.validate[$[-11h=type pc;pc in cols t;0b];"missing temporal_id column in yhat"];
  t:.fc._unenum_id[t;pc];
  periods:t pc;
  .fc.validate[11h=type periods;"temporal ids must be symbols"];
  ids:asc distinct t ic;
  h:count ids;
  rows:s`ids;
  .fc.validate[(count t)=h*count rows;"incomplete temporal grid"];
  ord:iasc ((rows?periods)*h)+ids?t ic;
  aligned:t ord;
  .fc.validate[(aligned[pc]~raze h#/:rows) and aligned[ic]~(count t)#ids;
    "expected one row per series and temporal id"];
  horizon:min count each distinct each (t tc) group t ic;
  .fc.validate[horizon>=max count each s`idx;"forecast horizon shorter than largest temporal block"];
  `tbl`h!(aligned;h)
 };
