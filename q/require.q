/ require.q — Core validation and dependency capability checks for qforecast

.fcm:(enlist `)!enlist (::);

.fc.validate:{[cond;msg]
  if[not cond;'"invalid_arg: ",msg];
  1b
 };

.fc._has_name:{[nm] @[{value x;1b};nm;{0b}]};

.fc._dep_pin:{[dep]
  if[not @[{99h=type .fc._deps};::;{0b}]; :"pinned"];
  if[not dep in key .fc._deps; :"pinned"];
  .fc._deps[dep]
 };

.fc._dep_present:{[dep;names]
  if[any .fc._has_name each names; :1b];
  if[dep~`qstats; :any `la`special`dist`desc`htest`lm`diag in key `];
  dep in key `
 };

.fc.require:{[dep;names]
  .fc.validate[-11h=type dep; "dep must be a symbol atom"];
  if[()~names; :1b];
  ns:$[-11h=type names; enlist names;
       11h=type names; names;
       [.fc.validate[0b; "names must be a symbol atom or symbol list"]; 0#`]];
  if[0=count ns; :1b];
  miss:ns where not .fc._has_name each ns;
  if[0=count miss; :1b];
  pin:.fc._dep_pin dep;
  state:$[.fc._dep_present[dep;ns];
    "found ",(string dep)," without them";
    (string dep)," not loaded"];
  '"qforecast needs ",(string dep)," names: ",(" " sv string miss)," (",state,"; install ",(string dep)," >= ",pin,")"
 };
