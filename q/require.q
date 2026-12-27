/ require.q — Core validation, dependency checks, and model capability registry

.fcm:(enlist `)!enlist (::);
.fc._registry:(0#`)!();

.fc.validate:{[cond;msg]
  if[not cond;'"invalid_arg: ",msg];
  1b
 };

.fc._is_callable:{[f] (type f) in 100 101 102 103 104 105 106 107 108 109 110 111 112h};

.fc._has_name:{[nm] @[{value x;1b};nm;{0b}]};

.fc._norm_syms:{[names;lbl]
  if[()~names; :0#`];
  if[-11h=type names; :enlist names];
  if[11h=type names; :names];
  .fc.validate[0b; lbl," must be a symbol atom or symbol list"];
  0#`
 };

.fc._QSTATS_NS:("la";"special";"dist";"desc";"htest";"lm";"diag";"opt";"mle";"model";
  "seq";"reg";"ts";"kf";"var";"glm";"discrete";"robust";"kde";"multitest";"mv";"imp");

.fc._pkg_hint:{[sym]
  s:string sym;
  ns:first "." vs $[0<count s; $["."=first s; 1_s; s]; ""];
  if[ns in ("sf";"prophet";"hts";"pmd";"mlf"); :"qforecast.",ns];
  if[ns in ("fc";"fcm"); :"qforecast"];
  if[ns~"ql"; :"qlearn"];
  if[ns in .fc._QSTATS_NS; :"qstats"];
  ns
 };

.fc._dep_pin:{[dep]
  if[not @[{99h=type .fc._deps};::;{0b}]; :"pinned"];
  if[not dep in key .fc._deps; :"pinned"];
  .fc._deps[dep]
 };

.fc._dep_present:{[dep;names]
  if[any .fc._has_name each names; :1b];
  s:string dep;
  ns:$[dep~`qstats; `$.fc._QSTATS_NS;
       dep~`qforecast; `fc`fcm;
       dep~`qlearn; enlist `ql;
       s like "qforecast.*"; enlist `$10_s;
       enlist dep];
  any ns in key `
 };

.fc.require:{[dep;names]
  .fc.validate[-11h=type dep; "dep must be a symbol atom"];
  ns:.fc._norm_syms[names;"names"];
  if[0=count ns; :1b];
  miss:ns where not .fc._has_name each ns;
  if[0=count miss; :1b];
  pin:.fc._dep_pin dep;
  state:$[.fc._dep_present[dep;ns];
    "found ",(string dep)," without them";
    (string dep)," not loaded"];
  '"qforecast needs ",(string dep)," names: ",(" " sv string miss)," (",state,"; install ",(string dep)," >= ",pin,")"
 };

.fc.has:{[names]
  ns:.fc._norm_syms[names;"names"];
  if[0=count ns; :1b];
  all .fc._has_name each ns
 };

.fc.need:{[names;why]
  .fc.validate[(10h=type why) or -10h=type why; "why must be a string"];
  ns:.fc._norm_syms[names;"names"];
  if[0=count ns; :1b];
  miss:ns where not .fc._has_name each ns;
  if[0=count miss; :1b];
  w:$[-10h=type why; enlist why; why];
  hints:distinct .fc._pkg_hint each miss;
  'w," needs: ",(" " sv string miss)," (load ",(", " sv hints),")"
 };

.fc.register:{[pkg;name;needs;ctor]
  .fc.validate[$[-11h=type pkg; not null pkg; 0b]; "pkg must be a symbol atom"];
  .fc.validate[$[-11h=type name; not null name; 0b]; "name must be a symbol atom"];
  .fc.validate[.fc._is_callable ctor; "ctor must be callable"];
  ns:.fc._norm_syms[needs;"needs"];
  full:` sv `,pkg,name;
  why:$[pkg~`fc; "qforecast.",string name; "qforecast.",(string pkg),".",string name];
  ok:.fc.has ns;
  fn:$[ok; ctor; {[ns;why;ctor;x] .fc.need[ns;why]; ctor x}[ns;why;ctor]];
  full set fn;
  .fc._registry[full]:`pkg`name`needs`available!(pkg;name;ns;ok);
  ok
 };
