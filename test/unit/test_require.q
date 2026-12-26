/ Unit tests for .fc.validate and .fc.require

-1 "unit: .fc.validate & .fc.require";

.tst.assert["validate passes on 1b"; @[{.fc.validate[1b;"x"];1b};::;{0b}]];
.tst.assert_throws["validate signals invalid_arg on 0b"; {.fc.validate[0b;"bad input"]}];
.tst.assert_equal["validate exact message"; @[{.fc.validate[0b;"bad input"];""};::;{x}]; "invalid_arg: bad input"];

.tst.assert_equal["require empty symbol list returns 1b"; .fc.require[`qstats;0#`]; 1b];
.tst.assert_equal["require empty generic list returns 1b"; .fc.require[`qstats;()]; 1b];
.tst.assert_equal["require existing symbol atom returns 1b"; .fc.require[`qforecast;`.fc.require]; 1b];
.tst.assert_equal["require existing symbol list returns 1b"; .fc.require[`qforecast;`.fc.require`.fc.validate]; 1b];

.tst.assert_throws["require rejects non-symbol dep"; {.fc.require["qstats";`.fc.require]}];
.tst.assert_throws["require rejects symbol list dep"; {.fc.require[`a`b;`.fc.require]}];
.tst.assert_throws["require rejects non-symbol names"; {.fc.require[`qstats;1 2]}];

/ Missing names when dependency has no symbols loaded
.t.miss_msg:@[{.fc.require[`qstats;`.no_such_ns.fn1`.no_such_ns.fn2];""};::;{x}];
.tst.assert["require missing names message lists missing symbols";
  .t.miss_msg like "qforecast needs qstats names: .no_such_ns.fn1 .no_such_ns.fn2 (*"];
.tst.assert["require missing names message includes install hint";
  0<count ss[.t.miss_msg;"install qstats >= "]];

/ Partial dependency: some symbols present, one missing
.t.part_msg:@[{.fc.require[`qforecast;`.fc.require`.fc.no_such_fn];""};::;{x}];
.tst.assert["require partial dep names missing symbol";
  .t.part_msg like "qforecast needs qforecast names: .fc.no_such_fn (found qforecast without them;*"];

/ When qstats is loaded (detected via .dist.qnorm), require succeeds for qstats core names
if[@[{value `.dist.qnorm;1b};::;{0b}];
  .tst.assert_equal["require qstats core names succeeds when qstats loaded";
    .fc.require[`qstats;`.dist.qnorm`.lm.fit]; 1b];
  .t.qs_part:@[{.fc.require[`qstats;`.dist.qnorm`.ts.ets];""};::;{x}];
  .tst.assert["require qstats missing future name reports partial load";
    .t.qs_part like "qforecast needs qstats names: .ts.ets (found qstats without them; install qstats >= *)"];
 ];
