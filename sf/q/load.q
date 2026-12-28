/ load.q — Loader for qforecast.sf (.sf)
/ Requires qforecast core (.fc) to be loaded first.

{[p]
  if[not @[{1b~.fc.has `.fc.spec`.fc.register`.fc.validate`.fc._opts`.fc._pos_int`.fc._norm_levels`.fc._z_scores`.fc._with_model_pi`.fc.naive`.fc.seasonal_naive};::;{0b}];
    '"qforecast.sf needs qforecast core (load q/load.q first)"];
  ms:("baseline.q";"ses.q";"intermittent.q";"garch.q"); ld:{system each "l ",/:x};
  d:$[(10h=type p) and 0<count p;{$[count x;x;enlist "/"]} 1_string first ` vs hsym `$$["/"=first p;p;"./",p];"sf/q"];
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
  .fc.register[`sf;`naive;0#`;.fc.naive];
  .fc.register[`sf;`seasonal_naive;0#`;.fc.seasonal_naive];
  .fc.register[`sf;`rwd;0#`;.sf._rwd];
  .fc.register[`sf;`historic_average;0#`;.sf._historic_average];
  .fc.register[`sf;`window_average;0#`;.sf._window_average];
  .fc.register[`sf;`seasonal_window_average;0#`;.sf._seasonal_window_average];
  .fc.register[`sf;`constant;0#`;.sf._constant];
  .fc.register[`sf;`zero;0#`;.sf._zero];
  .fc.register[`sf;`nan;0#`;.sf._nan];
  .fc.register[`sf;`ses;0#`;.sf._ses];
  .fc.register[`sf;`ses_opt;0#`;.sf._ses_opt];
  .fc.register[`sf;`seasonal_es;0#`;.sf._seasonal_es];
  .fc.register[`sf;`seasonal_es_opt;0#`;.sf._seasonal_es_opt];
  {.fc.register[`sf;x;0#`;.sf._intermittent[x;]]} each `croston`croston_opt`croston_sba`adida`imapa`tsb;
  {.fc.register[`sf;x;enlist `.opt.lbfgs;.sf._volatility[x;]]} each `garch`arch;
 }[{(reverse value x) 2}{}];
