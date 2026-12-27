/ load.q — Main loader for qforecast core (.fc, .fcm)
/ Loads modules from this file's own directory silently.

{[p]
  ms:("require.q";"panel.q";"metrics.q";"model.q";"cv.q";"conformal.q";"transform.q";"features.q";"scale.q"); ld:{system each "l ",/:x};
  d:$[(10h=type p) and 0<count p;{$[count x;x;enlist "/"]} 1_string first ` vs hsym `$$["/"=first p;p;"./",p];"q"];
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
  / Load pinned dependency refs from sibling qpkg.json when present
  pkg:hsym `$a,"/../qpkg.json";
  .fc._deps:(0#`)!();
  if[-11h=type key pkg;
    m:@[{.j.k "\n" sv read0 x};pkg;{()!()}];
    if[(99h=type m) and `dependencies in key m;
      deps:m`dependencies;
      if[(99h=type deps) and 0<count key deps;
        .fc._deps:{[d]
          str_ok:{[e;k] $[99h=type e; $[k in key e; (10h=type e k) and 0<count e k; 0b]; 0b]};
          (key d)!{[str_ok;e]
            $[str_ok[e;`tag]; e`tag;
              str_ok[e;`commit]; e`commit;
              str_ok[e;`ref]; e`ref;
              "pinned"]
           }[str_ok] each value d
         } deps]]];
 }[{(reverse value x) 2}{}];
