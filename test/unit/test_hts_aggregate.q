/ Unit tests and edge-case guards for Wave H1 (qforecast.hts aggregation & summing structure)

-1 "\nunit: hts aggregate validation, edge cases, smatrix/from_dense, strict hierarchy, linear ops";

.thtsu.base:([]
  Country:`US`US`US`US;
  Region:`East`East`West`West;
  City:`BOS`NYC`LAX`SFO;
  ds:2021.01.01 2021.01.01 2021.01.01 2021.01.01;
  y:10 20 30 40f);
.thtsu.spec:(enlist `Country; `Country`Region; `Country`Region`City);

/ ---------------------------------------------------------------------------
/ 1. Validation errors required by plan TDD order
/ ---------------------------------------------------------------------------
/ Missing key column in table
.tst.assert_throws["aggregate rejects missing key column";
  {.hts.aggregate[.thtsu.base; (enlist `Country; `Country`MissingCol); ()!()]}];

/ Null key values (symbol null, int null, empty string)
.thtsu.t_null_sym:update Region:`East``West`West from .thtsu.base;
.tst.assert_throws["aggregate rejects null symbol key";
  {.hts.aggregate[.thtsu.t_null_sym; .thtsu.spec; ()!()]}];

.thtsu.t_null_int:([] g:1 0N 2; ds:2021.01.01 2021.01.01 2021.01.01; y:1 2 3f);
.tst.assert_throws["aggregate rejects null integer key";
  {.hts.aggregate[.thtsu.t_null_int; enlist enlist `g; ()!()]}];

.thtsu.t_empty_str:([] g:("a";"";"b"); ds:2021.01.01 2021.01.01 2021.01.01; y:1 2 3f);
.tst.assert_throws["aggregate rejects empty string key";
  {.hts.aggregate[.thtsu.t_empty_str; enlist enlist `g; ()!()]}];

/ Null ds, null y, null exog
.thtsu.t_null_ds:update ds:2021.01.01 0N 2021.01.01 2021.01.01 from .thtsu.base;
.tst.assert_throws["aggregate rejects null ds";
  {.hts.aggregate[.thtsu.t_null_ds; .thtsu.spec; ()!()]}];

.thtsu.t_null_y:update y:10 0n 30 40f from .thtsu.base;
.tst.assert_throws["aggregate rejects null y";
  {.hts.aggregate[.thtsu.t_null_y; .thtsu.spec; ()!()]}];

.thtsu.t_null_ex:update x:1 0n 3 4f from .thtsu.base;
.tst.assert_throws["aggregate rejects null exog column";
  {.hts.aggregate[.thtsu.t_null_ex; .thtsu.spec; (enlist `exog_vars)!enlist (enlist `x)!enlist `mean]}];

/ Spec whose last level is not the bottom (missing columns from earlier levels)
.tst.assert_throws["aggregate rejects spec whose last level is not bottom";
  {.hts.aggregate[.thtsu.base; (`Country`Region`City; `Country`Region); ()!()]}];
.tst.assert_throws["aggregate rejects grouped spec whose last level misses a column";
  {.hts.aggregate[.thtsu.base; (enlist `Country; `Country`Region; `Country`City); ()!()]}];

/ Malformed spec, table, target, and opts
.tst.assert_throws["aggregate rejects non-table"; {.hts.aggregate[1 2 3; .thtsu.spec; ()!()]}];
.tst.assert_throws["aggregate rejects keyed table"; {.hts.aggregate[`Country xkey .thtsu.base; .thtsu.spec; ()!()]}];
.tst.assert_throws["aggregate rejects empty table"; {.hts.aggregate[0#.thtsu.base; .thtsu.spec; ()!()]}];
.tst.assert_throws["aggregate rejects empty spec"; {.hts.aggregate[.thtsu.base; (); ()!()]}];
.tst.assert_throws["aggregate rejects flat symbol list spec"; {.hts.aggregate[.thtsu.base; `Country`Region; ()!()]}];
.tst.assert_throws["aggregate rejects empty level inside spec"; {.hts.aggregate[.thtsu.base; (0#`; `Country`Region`City); ()!()]}];
.tst.assert_throws["aggregate rejects duplicate col in level"; {.hts.aggregate[.thtsu.base; (enlist `Country; `Country`Country); ()!()]}];
.tst.assert_throws["aggregate rejects duplicate level in spec"; {.hts.aggregate[.thtsu.base; (`Country`Region; `Country`Region); ()!()]}];
.tst.assert_throws["aggregate rejects unknown opts key"; {.hts.aggregate[.thtsu.base; .thtsu.spec; (enlist `bogus)!enlist 1]}];
.tst.assert_throws["aggregate rejects missing time_col"; {.hts.aggregate[.thtsu.base; .thtsu.spec; (enlist `time_col)!enlist `bad_ds]}];
.tst.assert_throws["aggregate rejects missing target_cols"; {.hts.aggregate[.thtsu.base; .thtsu.spec; (enlist `target_cols)!enlist `bad_y]}];
.tst.assert_throws["aggregate rejects missing exog_vars col"; {.hts.aggregate[.thtsu.base; .thtsu.spec; (enlist `exog_vars)!enlist (enlist `nope)!enlist `sum]}];
.tst.assert_throws["aggregate rejects unsupported exog agg";
  {.hts.aggregate[update x:1 2 3 4f from .thtsu.base; .thtsu.spec; (enlist `exog_vars)!enlist (enlist `x)!enlist `skew]}];

/ ---------------------------------------------------------------------------
/ 2. Bottom series absent on some dates
/ ---------------------------------------------------------------------------
.thtsu.t_abs:([]
  Country:`A`A`A`A`A;
  State:`S1`S1`S2`S1`S2;
  ds:2020.01.01 2020.02.01 2020.02.01 2020.03.01 2020.03.01;
  y:10 20 30 40 50f);
.thtsu.r_abs:.hts.aggregate[.thtsu.t_abs; (enlist `Country; `Country`State); ()!()];
.tst.assert_equal["absent dates: S includes all bottom series"; (.thtsu.r_abs`S)`bottom; `$("A/S1";"A/S2")];
.tst.assert_equal["absent dates: Y row count has no fabricated rows"; count .thtsu.r_abs`Y; 8];
.tst.assert_approx["absent dates: aggregate sums only present bottom series";
  exec y from .thtsu.r_abs`Y where id=`A; 10 50 90f; 1e-12];
.tst.assert_equal["absent dates: absent bottom series only has observed dates";
  exec ds from .thtsu.r_abs`Y where id=`$"A/S2"; 2020.02.01 2020.03.01];

/ ---------------------------------------------------------------------------
/ 3. Duplicate rows in bottom table
/ ---------------------------------------------------------------------------
.thtsu.t_dup:([]
  Country:`A`A`A;
  State:`S1`S1`S2;
  ds:2020.01.01 2020.01.01 2020.01.01;
  y:10 5 30f);
.thtsu.r_dup:.hts.aggregate[.thtsu.t_dup; (enlist `Country; `Country`State); ()!()];
.tst.assert_equal["duplicate rows: Y deduplicated to 3 rows"; count .thtsu.r_dup`Y; 3];
.tst.assert_approx["duplicate rows: Y sums duplicates at bottom and aggregate";
  (.thtsu.r_dup`Y)`y; 45 15 30f; 1e-12];
.tst.assert_equal["duplicate rows: S has 2 unique bottom series"; count (.thtsu.r_dup`S)`bottom; 2];

/ ---------------------------------------------------------------------------
/ 4. Ergonomics: atom single-col level, custom cols, multi-target, string/int keys, 1-level spec
/ ---------------------------------------------------------------------------
.thtsu.r_atom:.hts.aggregate[.thtsu.base; (`Country; `Country`Region; `Country`Region`City); ()!()];
.thtsu.r_enlist:.hts.aggregate[.thtsu.base; .thtsu.spec; ()!()];
.tst.assert_equal["atom single-col level matches enlisted level"; .thtsu.r_atom; .thtsu.r_enlist];

.thtsu.t_multi:([]
  C:`T`T; S:`A`B; t:1 1; y1:3 7f; y2:10 20f);
.thtsu.r_multi:.hts.aggregate[.thtsu.t_multi; (`C; `C`S); `id_col`time_col`target_cols!(`uid; `t; `y1`y2)];
.tst.assert_equal["custom cols + multi-target: Y cols"; cols .thtsu.r_multi`Y; `uid`t`y1`y2];
.tst.assert_approx["custom cols + multi-target: y1"; (.thtsu.r_multi`Y)`y1; 10 3 7f; 1e-12];
.tst.assert_approx["custom cols + multi-target: y2"; (.thtsu.r_multi`Y)`y2; 30 10 20f; 1e-12];

.thtsu.t_str:([] Country:("US";"US"); State:("CA";"NY"); ds:2021.01.01 2021.01.01; y:12 8f);
.thtsu.r_str:.hts.aggregate[.thtsu.t_str; (`Country; `Country`State); ()!()];
.tst.assert_equal["string key columns produce matching symbol ids";
  (.thtsu.r_str`S)`ids; `US,`$("US/CA";"US/NY")];
.tst.assert_approx["string key columns sum correctly"; (.thtsu.r_str`Y)`y; 20 12 8f; 1e-12];

.thtsu.t_intk:([] grp:1 1; sub:10 20; ds:2021.01.01 2021.01.01; y:4 6f);
.thtsu.r_intk:.hts.aggregate[.thtsu.t_intk; (`grp; `grp`sub); ()!()];
.tst.assert_equal["integer key columns produce symbol ids";
  (.thtsu.r_intk`S)`ids; `$("1";"1/10";"1/20")];

.thtsu.t_1lvl:([] Store:`S2`S1; ds:2021.01.01 2021.01.01; y:5 9f);
.thtsu.r_1lvl:.hts.aggregate[.thtsu.t_1lvl; enlist enlist `Store; ()!()];
.tst.assert_equal["1-level spec: sorted ids"; (.thtsu.r_1lvl`S)`ids; `S1`S2];
.tst.assert_equal["1-level spec: identity smatrix"; .hts.smatrix .thtsu.r_1lvl`S; (1 0f; 0 1f)];
.tst.assert["1-level spec: is_strictly_hierarchical is 1b";
  .hts.is_strictly_hierarchical[.thtsu.r_1lvl`S; .thtsu.r_1lvl`tags]];

/ ---------------------------------------------------------------------------
/ 5. smatrix and from_dense edge cases & validation
/ ---------------------------------------------------------------------------
.thtsu.m_int:(1 1; 1 0; 0 1);
.thtsu.s_int:.hts.from_dense[.thtsu.m_int; `tot`a`b];
.tst.assert_equal["from_dense accepts integer 0/1 matrix"; .thtsu.s_int`bottom; `a`b];
.tst.assert_equal["from_dense integer idx"; .thtsu.s_int`idx; (0 1; enlist 0; enlist 1)];

.thtsu.m_bool:(11b; 10b; 01b);
.tst.assert_equal["from_dense accepts boolean matrix"; .hts.from_dense[.thtsu.m_bool; `tot`a`b]; .thtsu.s_int];

/ 1x1 single bottom series
.thtsu.s_1x1:.hts.from_dense[enlist enlist 1f; enlist `only];
.tst.assert_equal["1x1 smatrix"; .hts.smatrix .thtsu.s_1x1; enlist enlist 1f];
.tst.assert_equal["1x1 from_dense round-trip"; .hts.from_dense[.hts.smatrix .thtsu.s_1x1; enlist `only]; .thtsu.s_1x1];

/ from_dense rejection cases
.tst.assert_throws["from_dense rejects non-0/1 entry"; {.hts.from_dense[(2 0f; 1 0f; 0 1f); `t`a`b]}];
.tst.assert_throws["from_dense rejects null entry"; {.hts.from_dense[(1 0nf; 1 0f; 0 1f); `t`a`b]}];
.tst.assert_throws["from_dense rejects ragged rows"; {.hts.from_dense[(1 1 0f; 1 0f; 0 1f); `t`a`b]}];
.tst.assert_throws["from_dense rejects empty matrix"; {.hts.from_dense[(); 0#`]}];
.tst.assert_throws["from_dense rejects mismatched ids length"; {.hts.from_dense[(1 1f; 1 0f; 0 1f); `a`b]}];
.tst.assert_throws["from_dense rejects duplicate ids"; {.hts.from_dense[(1 1f; 1 0f; 0 1f); `a`a`b]}];
.tst.assert_throws["from_dense rejects null id"; {.hts.from_dense[(1 1f; 1 0f; 0 1f); ``a`b]}];
.tst.assert_throws["from_dense rejects non-identity bottom block"; {.hts.from_dense[(1 1f; 0 1f; 1 0f); `t`a`b]}];
.tst.assert_throws["from_dense rejects all-zero aggregate row"; {.hts.from_dense[(0 0f; 1 0f; 0 1f); `t`a`b]}];

/ smatrix rejects invalid S
.tst.assert_throws["smatrix rejects non-dict"; {.hts.smatrix 1 2 3}];
.tst.assert_throws["smatrix rejects missing keys"; {.hts.smatrix `ids`bottom!(`a`b; `a`b)}];
.tst.assert_throws["smatrix rejects out-of-range idx"; {.hts.smatrix `ids`bottom`idx!(`t`a`b; `a`b; (0 2; enlist 0; enlist 1))}];

/ ---------------------------------------------------------------------------
/ 6. is_strictly_hierarchical edge cases
/ ---------------------------------------------------------------------------
/ Crossing 2x2 attributes with equal intermediate level sizes [1, 2, 2, 4] -> 0b
.thtsu.t_2x2:([]
  T:4#`All;
  A:`A1`A1`A2`A2;
  B:`B1`B2`B1`B2;
  ds:4#2021.01.01;
  y:1 2 3 4f);
.thtsu.r_2x2:.hts.aggregate[.thtsu.t_2x2; (`T; `T`A; `T`B; `T`A`B); ()!()];
.tst.assert_equal["equal-size crossing levels [1,2,2,4] is not strict";
  .hts.is_strictly_hierarchical[.thtsu.r_2x2`S; .thtsu.r_2x2`tags]; 0b];

/ Multi-root strict forest (2 countries, 4 states, 8 cities, no grand total) -> 1b
.thtsu.t_forest:([]
  Country:`C1`C1`C1`C1`C2`C2`C2`C2;
  State:`S1`S1`S2`S2`S3`S3`S4`S4;
  City:`X1`X2`X3`X4`X5`X6`X7`X8;
  ds:8#2021.01.01;
  y:1 2 3 4 5 6 7 8f);
.thtsu.r_forest:.hts.aggregate[.thtsu.t_forest; (`Country; `Country`State; `Country`State`City); ()!()];
.tst.assert_equal["multi-root strict forest [2,4,8] is strict";
  .hts.is_strictly_hierarchical[.thtsu.r_forest`S; .thtsu.r_forest`tags]; 1b];

/ Multi-root crossing (2 countries, 3 regions where one region spans both countries) -> 0b
.thtsu.m_cross:(
  1 1 0 0f;
  0 0 1 1f;
  1 0 0 0f;
  0 1 1 0f;
  0 0 0 1f;
  1 0 0 0f;
  0 1 0 0f;
  0 0 1 0f;
  0 0 0 1f);
.thtsu.s_cross:.hts.from_dense[.thtsu.m_cross; `C1`C2`R1`R2`R3`b1`b2`b3`b4];
.thtsu.tags_cross:`C`R`B!(`C1`C2; `R1`R2`R3; `b1`b2`b3`b4);
.tst.assert_equal["multi-root crossing parent is not strict";
  .hts.is_strictly_hierarchical[.thtsu.s_cross; .thtsu.tags_cross]; 0b];

/ Crossed levels above an interaction level [1, 2, 2, 4, 8] -> 0b
.thtsu.t_cross_int:([]
  Total:8#`All;
  GroupA:`A1`A1`A1`A1`A2`A2`A2`A2;
  GroupB:`B1`B1`B2`B2`B1`B1`B2`B2;
  Store:`S1`S2`S3`S4`S5`S6`S7`S8;
  ds:8#2021.01.01;
  y:1 2 3 4 5 6 7 8f);
.thtsu.r_cross_int:.hts.aggregate[.thtsu.t_cross_int;
  (`Total; `Total`GroupA; `Total`GroupB; `Total`GroupA`GroupB; `Total`GroupA`GroupB`Store); ()!()];
.tst.assert_equal["crossed levels above interaction level [1,2,2,4,8] is not strict";
  .hts.is_strictly_hierarchical[.thtsu.r_cross_int`S; .thtsu.r_cross_int`tags]; 0b];

/ Incomplete bottom tags (omits one bottom series) -> 0b
.thtsu.s_3b:.hts.from_dense[(1 1 1f; 1 0 0f; 0 1 0f; 0 0 1f); `Total`b0`b1`b2];
.tst.assert_equal["incomplete bottom tags omitting b2 is not strict";
  .hts.is_strictly_hierarchical[.thtsu.s_3b; `top`bot!(enlist `Total; `b0`b1)]; 0b];

/ Omitted intermediate level or duplicate id across levels in tags -> 0b
.thtsu.s_7:.hts.from_dense[(1 1 1 1f; 1 1 0 0f; 0 0 1 1f; 1 0 0 0f; 0 1 0 0f; 0 0 1 0f; 0 0 0 1f); `Tot`R1`R2`c1`c2`c3`c4];
.tst.assert_equal["omitted intermediate level in tags is not strict";
  .hts.is_strictly_hierarchical[.thtsu.s_7; `Top`Bot!(enlist `Tot; `c1`c2`c3`c4)]; 0b];
.tst.assert_equal["duplicate id across tag levels is not strict";
  .hts.is_strictly_hierarchical[.thtsu.s_3b; `L0`L1`L2!(enlist `Total; enlist `Total; `b0`b1`b2)]; 0b];

/ Duplicate exog_vars output columns in .hts.aggregate rejected
.thtsu.t_dupex:([] C:`A`A; S:`S1`S2; ds:2#2021.01.01; y:10 20f; temp:5 15f);
.tst.assert_throws["aggregate rejects duplicate exog_vars output columns";
  {.hts.aggregate[.thtsu.t_dupex; (`C; `C`S); (enlist `exog_vars)!enlist (enlist `temp)!enlist `mean`mean]}];

/ Validation on is_strictly_hierarchical
.tst.assert_throws["is_strictly_hierarchical rejects empty tags";
  {.hts.is_strictly_hierarchical[.thtsu.s_int; (0#`)!()]}];
.tst.assert_throws["is_strictly_hierarchical rejects unknown id in tags";
  {.hts.is_strictly_hierarchical[.thtsu.s_int; `top`bot!(enlist `ghost; `a`b)]}];

/ ---------------------------------------------------------------------------
/ 7. _sum_up and _sum_down_t parity with dense mmu (including h=1 matrices) and validation
/ ---------------------------------------------------------------------------
.thtsu.s3:.thtsu.r_enlist`S;
.thtsu.m3:.hts.smatrix .thtsu.s3;
.thtsu.v4:1.5 -2.25 4.0 7.5;
.thtsu.v7:0.5 1.0 2.0 3.0 4.0 5.0 6.0;
.tst.assert_approx["_sum_up vec equals smatrix mmu"; .hts._sum_up[.thtsu.s3; .thtsu.v4]; .thtsu.m3 mmu .thtsu.v4; 1e-14];
.tst.assert_approx["_sum_down_t vec equals flip smatrix mmu"; .hts._sum_down_t[.thtsu.s3; .thtsu.v7]; (flip .thtsu.m3) mmu .thtsu.v7; 1e-14];

/ Single-column (h=1) matrices
.thtsu.m4x1:enlist each .thtsu.v4;
.thtsu.m7x1:enlist each .thtsu.v7;
.tst.assert_equal["_sum_up h=1 matrix equals dense mmu"; .hts._sum_up[.thtsu.s3; .thtsu.m4x1]; .thtsu.m3 mmu .thtsu.m4x1];
.tst.assert_equal["_sum_down_t h=1 matrix equals dense mmu"; .hts._sum_down_t[.thtsu.s3; .thtsu.m7x1]; (flip .thtsu.m3) mmu .thtsu.m7x1];

/ Dimension mismatches signal invalid_arg
.tst.assert_throws["_sum_up rejects wrong vector length"; {.hts._sum_up[.thtsu.s3; 1 2 3f]}];
.tst.assert_throws["_sum_up rejects wrong matrix row count"; {.hts._sum_up[.thtsu.s3; (1 2f; 3 4f)]}];
.tst.assert_throws["_sum_down_t rejects wrong vector length"; {.hts._sum_down_t[.thtsu.s3; 1 2 3f]}];
.tst.assert_throws["_sum_down_t rejects wrong matrix row count"; {.hts._sum_down_t[.thtsu.s3; (1 2f; 3 4f)]}];

/ ---------------------------------------------------------------------------
/ 8. Phase 3 edge cases: ID collisions, finiteness, enumerated/short/1-char keys,
/    exact binary from_dense, 6h S`idx, and compensated summation
/ ---------------------------------------------------------------------------
/ Reject "/" delimiter collision within a level and across levels
.tst.assert_throws["aggregate rejects '/' collision within bottom level";
  {.hts.aggregate[([] A:(`$"a/b"),`a; B:`c,`$"b/c"; ds:2#2021.01.01; y:10 20f); (`A; `A`B); ()!()]}];
.tst.assert_throws["aggregate rejects cross-level series ID collision";
  {.hts.aggregate[([] A:(`$"US/CA"),`US; B:`x`CA; ds:2#2021.01.01; y:10 20f); (`A; `A`B); ()!()]}];

/ Reject non-finite 0w/-0w in target and exog columns
.tst.assert_throws["aggregate rejects 0w in target column";
  {.hts.aggregate[([] C:`A`A; S:`S1`S2; ds:2#2021.01.01; y:10 0w); (`C; `C`S); ()!()]}];
.tst.assert_throws["aggregate rejects -0w in exog column";
  {.hts.aggregate[([] C:`A`A; S:`S1`S2; ds:2#2021.01.01; y:10 20f; x:1 -0w); (`C; `C`S);
    (enlist `exog_vars)!enlist (enlist `x)!enlist `mean]}];

/ Accept enumerated symbol keys, 5h short keys, 1-char string keys, and ignore nulls in unreferenced columns
.thtsu._test_key_variants:{[]
  qfc_hts_sym::`US`East`West;
  t_en:([] C:`qfc_hts_sym$`US`US; R:`qfc_hts_sym$`East`West; ds:2#2021.01.01; y:10 20f; unused:0n 0n);
  r_en:@[{.hts.aggregate[x; (`C; `C`R); ()!()]}; t_en; {(`err; x)}];
  ![`.; (); 0b; enlist `qfc_hts_sym];
  .tst.assert["aggregate accepts enumerated keys and ignores nulls in unused column"; 99h=type r_en];
  if[99h=type r_en; .tst.assert_equal["aggregate un-enumerated Y id type 11h"; type (r_en`Y)`id; 11h]];
  t_sh:([] C:1 1h; R:10 20h; ds:2#2021.01.01; y:10 20f);
  .tst.assert["aggregate accepts 5h short keys"; 99h=type @[{.hts.aggregate[x; (`C; `C`R); ()!()]}; t_sh; {(`err; x)}]];
  t_ch:([] C:"AA"; R:"XY"; ds:2#2021.01.01; y:10 20f);
  .tst.assert["aggregate accepts 10h char vector keys"; 99h=type @[{.hts.aggregate[x; (`C; `C`R); ()!()]}; t_ch; {(`err; x)}]];
 };
.thtsu._test_key_variants[];

/ Exact binary check in from_dense (rejects 1f + 1e-15 despite kdb tolerance)
.tst.assert_throws["from_dense rejects 1f + 1e-15";
  {.hts.from_dense[(((1f+1e-15),1f); 1 0f; 0 1f); `t`a`b]}];

/ 6h int S`idx entries work across smatrix, is_strictly_hierarchical, _sum_up, _sum_down_t
.thtsu.s_i32:`ids`bottom`idx!(`t`a`b; `a`b; (0 1i; enlist 0i; enlist 1i));
.tst.assert_equal["smatrix accepts 6h int S`idx"; .hts.smatrix .thtsu.s_i32; (1 1f; 1 0f; 0 1f)];
.tst.assert_equal["is_strictly_hierarchical accepts 6h int S`idx";
  .hts.is_strictly_hierarchical[.thtsu.s_i32; `T`B!(enlist `t; `a`b)]; 1b];
.tst.assert_approx["_sum_up accepts 6h int S`idx"; .hts._sum_up[.thtsu.s_i32; 3 4f]; 7 3 4f; 1e-14];
.tst.assert_approx["_sum_down_t accepts 6h int S`idx"; .hts._sum_down_t[.thtsu.s_i32; 7 3 4f]; 10 11f; 1e-14];

/ Compensated float summation handles cancellation accurately in aggregate & _sum_up
.thtsu.t_kahan:([] C:4#`All; B:`b0`b1`b2`b3; ds:4#2021.01.01; y:1e16 1 -1e16 2f);
.thtsu.r_kahan:.hts.aggregate[.thtsu.t_kahan; (`C; `C`B); ()!()];
.tst.assert_approx["aggregate compensated sum avoids 1e16 cancellation";
  first ((.thtsu.r_kahan`Y)`y) where ((.thtsu.r_kahan`Y)`id)=`All; 3f; 1e-12];
.tst.assert_approx["_sum_up matrix matches vector under cancellation";
  first .hts._sum_up[.thtsu.r_kahan`S; enlist each 1e16 1 -1e16 2f]; enlist 3f; 1e-12];
