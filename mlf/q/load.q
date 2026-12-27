/ load.q — Loader for qforecast.mlf (.mlf)
/ Requires qforecast core (.fc) to be loaded first.

{[p]
  if[not @[{1b~.fc.has `.fc.validate`.fc.panel`.fc.tfm_fit_transform};::;{0b}];
    '"qforecast.mlf needs qforecast core (load q/load.q first)"];
  ms:("lag_transforms.q";"target_transforms.q";"preprocess.q"); ld:{system each "l ",/:x};
  d:$[(10h=type p) and 0<count p;{$[count x;x;enlist "/"]} 1_string first ` vs hsym `$$["/"=first p;p;"./",p];"mlf/q"];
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
 }[{(reverse value x) 2}{}];
