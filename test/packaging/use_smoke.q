/ Verify PeachQ / KDB-X module entry (`use`qforecast`): exports .fc and .fcm,
/ export keys match the global \l namespaces, repeated `use` is idempotent,
/ and cwd is unchanged.
.t.cwd:system "cd";
.t.fc:use`qforecast;
{
  m:.t.fc;
  m2:use`qforecast;
  ns:`fc`fcm;
  ok:all (
    (asc key m)~asc ns;
    m~m2;
    all {[m;k] (asc key m[k])~asc key value ` sv `,k}[m] each ns;
    1b~.t.fc.fc.require[`qstats;0#`];
    1b~m[`fc;`require][`qstats;0#`];
    "invalid_arg: bad"~@[{.t.fc.fc.validate[0b;"bad"];""};::;{x}];
    (asc (key `) except `q`Q`h`j`o`help`pq`m`t`la`special`dist`desc`htest`lm`diag)~asc ns;
    (asc ``cwd`fc)~asc key `.t;
    .t.cwd~system "cd"
  );
  -1 $[ok;"USE SMOKE OK";"USE SMOKE FAIL"];
  exit $[ok;0;1];
 }[];
