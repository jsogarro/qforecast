/ Prints SMOKE OK when core namespaces answer, root and .t stay clean,
/ and the working directory is unchanged.
{
  ok:all (
    1b~.fc.require[`qstats;0#`];
    1b~@[{.fc.validate[1b;"ok"];1b};::;{0b}];
    "invalid_arg: bad"~@[{.fc.validate[0b;"bad"];""};::;{x}];
    (asc (key `) except `q`Q`h`j`o`t`la`special`dist`desc`htest`lm`diag)~asc `fc`fcm;
    0=count key `.;
    (asc ``cwd)~asc key `.t;
    .t.cwd~system "cd"
  );
  -1 $[ok;"SMOKE OK";"SMOKE FAIL"];
  exit $[ok;0;1];
 }[];
