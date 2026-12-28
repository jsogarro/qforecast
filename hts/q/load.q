/ load.q — Loader for qforecast.hts (.hts)
/ Requires qforecast core (.fc) to be loaded first.

{[p]
  if[not @[{1b~.fc.has `.fc.validate`.fc._opts`.fc._norm_syms`.fc._TIME_TYPES`.fc._is_interval_col`.fc._is_level`.fc._norm_levels`.fc._unenum_id`.fc.register};::;{0b}];
    '"qforecast.hts needs qforecast core (load q/load.q first)"];
  ms:("aggregate.q";"single_level.q";"mintrace.q";"temporal.q";"reconcile.q"); ld:{system each "l ",/:x};
  d:$[(10h=type p) and 0<count p;{$[count x;x;enlist "/"]} 1_string first ` vs hsym `$$["/"=first p;p;"./",p];"hts/q"];
  da:$[d~enlist "/";"";d];
  a:$[("/"=first d) or d like "./*";da;"./",da];
  if[count m:where not -11h=type each key each hsym `$a,/:"/",/:ms;'(da,"/",ms first m),". OS reports: No such file or directory"];
  r:$[not any d in " \t\n\r";
    @[{x y;`ok}[ld];a,/:"/",/:ms;{x}];
    [o:system "cd";
     if[any (d,o) in "\t\n\r";'($[any d in "\t\n\r";d;o])," (control whitespace in path)"];
     cd:{system "cd ",($["/"=first x;"";"./"]),($[x~enlist "/";"";x]),"/."};
     cd d;
     res:@[{x y;`ok}[ld];ms;{x}];
     cd o;
     res]];
  if[not r~`ok;'r];
  .fc.register[`hts;`bottom_up;0#`;.hts._bottom_up];
  .fc.register[`hts;`top_down;0#`;.hts._top_down];
  .fc.register[`hts;`middle_out;0#`;.hts._middle_out];
  needs:`.la.eye`.la.qr`.la.diag`.la.solve_tri;
  .fc.register[`hts;`min_trace;needs;.hts._min_trace];
  .fc.register[`hts;`optimal_combination;needs;.hts._optimal_combination];
 }[{(reverse value x) 2}{}];
