/ init.q — KDB-X / PeachQ module entry for qforecast.hts
/ Ensures qforecast core is loaded, loads hts/q/load.q, and exports .hts.
/ Usage (PeachQ >= 0.94, KDB-X): hts:use`qforecast.hts

if[not @[{1b~.fc.has `.fc.validate`.fc._opts`.fc._norm_syms`.fc._TIME_TYPES`.fc._is_interval_col`.fc._is_level`.fc._norm_levels`.fc._unenum_id`.fc.register};::;{0b}]; use`qforecast];

{[p]
  d:$[(10h=type p) and 0<count p;{$[count x;x;enlist "/"]} 1_string first ` vs hsym `$$["/"=first p;p;"./",p];"."];
  da:$[d~enlist "/";"";d];
  s:da,"/q";
  a:$[("/"=first s) or s like "./*";s;"./",s];
  f:a,"/load.q";
  if[not -11h=type key hsym `$f;'(s,"/load.q"),". OS reports: No such file or directory"];
  r:$[not any s in " \t\n\r";
    @[{system "l ",x;`ok};f;{x}];
    [o:system "cd";
     if[any (s,o) in "\t\n\r";'($[any s in "\t\n\r";s;o])," (control whitespace in path)"];
     cd:{system "cd ",($["/"=first x;"";"./"]),($[x~enlist "/";"";x]),"/."};
     cd s;
     res:@[{system "l load.q";`ok};::;{x}];
     cd o;
     res]];
  if[not r~`ok;'r];
 }[{(reverse value x) 2}{}];

export:.hts;
