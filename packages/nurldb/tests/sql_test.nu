// sql_test.nu — SQL, end to end, one session.
//
//   NURL_STDLIB=<repo> ../../nurl.sh tests/sql_test.nu /tmp/st && /tmp/st
//
// Tables with a primary key; INSERT, SELECT with WHERE / ORDER BY (by
// name, alias and position) / GROUP BY / HAVING / DISTINCT / LIMIT,
// aggregates, joins (hash and nested loop), UPDATE and DELETE, NULL in
// arithmetic, comparisons and logic, LIKE / IN / BETWEEN, an index scan
// in the plan, a duplicate key refused, BEGIN … ROLLBACK undone, and a
// statement error rolling its transaction back. Statements no person would
// write, of any length and depth, and errors in every place where a row is
// looked at: each ends the statement and nothing else.

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/io.nu`
$ `stdlib/std/fs.nu`
$ `src/exec.nu`

: ~ i g_pass 0
: ~ i g_fail 0

@ check s what b ok → v {
    ? ok { = g_pass + g_pass 1 ( nurl_print `  ok ` ) } { = g_fail + g_fail 1 ( nurl_print `  FAIL ` ) }
    ( nurl_println what )
    ( flush )
}

// Run `sql`; the result, or an empty one tagged with the error.
@ q inout Session s s sql → Result {
    ^ ?? ( session_exec s ( string_from sql ) ) {
        T r → r
        F e → @ Result { ( vec_new [String] ) ( vec_new [( Vec Value )] ) -1 ( string_concat ( string_from `ERROR: ` ) e ) }
    }
}

// The rows of `sql` as text, `a,b;c,d`.
@ rows inout Session s s sql → String {
    : Result r ( q s sql )
    ? == . r affected -1 { ^ ( string_clone . r tag ) } {}
    : String out ( string_new )
    : ~ i k 0
    ~ row . r rows {
        ? > k 0 { ( string_push_char out 59 ) } {}
        : ~ i j 0
        ~ cell row {
            ? > j 0 { ( string_push_char out 44 ) } {}
            : String t ( val_text cell )
            ( string_push_str out ( string_data t ) )
            = j + j 1
        }
        = k + k 1
    }
    ^ out
}

@ is String got s want → b {
    : b ok != 0 ( nurl_str_eq ( string_data got ) want )
    ? ! ok { ( nurl_print `    got: ` ) ( nurl_println ( string_data got ) ) } {}
    ^ ok
}

@ tag inout Session s s sql → String { : Result r ( q s sql ) ^ ( string_clone . r tag ) }

@ table_name i k → String { : String t ( string_from `many_` ) ( string_push_int t k ) ^ t }

@ many_tables inout Session s → v {
    : ~ i made 0
    : ~ i k 0
    ~ < k 60 {
        : String sql ( string_from `CREATE TABLE ` )
        ( string_push_str sql ( string_data ( table_name k ) ) )
        ( string_push_str sql ` (id INT PRIMARY KEY, first TEXT, second INT, third TEXT)` )
        : String row ( string_from `INSERT INTO ` )
        ( string_push_str row ( string_data ( table_name k ) ) )
        ( string_push_str row ` VALUES (` )
        ( string_push_int row k )
        ( string_push_str row `, 'a', 5, 'c')` )
        ? & ( is ( tag s ( string_data sql ) ) `CREATE TABLE` ) ( is ( tag s ( string_data row ) ) `INSERT 0 1` ) { = made + made 1 } {}
        = k + k 1
    }
    ( check `sixty tables` == made 60 )
    ( check `each is found` == ( tables_right s ) 60 )
}

// How many of them answer with their row, its columns in order.
@ tables_right inout Session s → i {
    : ~ i right 0
    : ~ i k 0
    ~ < k 60 {
        : String sql ( string_from `SELECT * FROM ` )
        ( string_push_str sql ( string_data ( table_name k ) ) )
        ( string_push_str sql ` WHERE id = ` )
        ( string_push_int sql k )
        : String want ( string_new )
        ( string_push_int want k )
        ( string_push_str want `,a,5,c` )
        ? ( is ( rows s ( string_data sql ) ) ( string_data want ) ) { = right + right 1 } {}
        = k + k 1
    }
    ^ right
}

// `before`, then `part` n times, then `after`.
@ long s before s part i n s after → String {
    : String o ( string_from before )
    : ~ i k 0
    ~ < k n { ( string_push_str o part ) = k + k 1 }
    ( string_push_str o after )
    ^ o
}

@ rows_of inout Session s String sql → String { ^ ( rows s ( string_data sql ) ) }

// ORDER BY and LIMIT: from an index where one has the order, else from a sort that
// keeps no more rows than it gives; the pages of a query, whichever way each is
// found, hold every row once, also where many are alike.
@ test_order inout Session s → v {
    ( check `a table to page through` ( is ( tag s `CREATE TABLE pages (id INT PRIMARY KEY, a INT, b INT)` ) `CREATE TABLE` ) )
    : ~ i k 0
    ~ < k 2500 {
        : String q ( string_from `INSERT INTO pages VALUES ` )
        : ~ i j 0
        ~ < j 100 {
            ? > j 0 { ( string_push_str q `, ` ) } {}
            : i id % * 1009 + k j 2500
            ( string_push_str q `(` )
            ( string_push_int q id )
            ( string_push_str q `, ` )
            ( string_push_int q % id 3 )
            ( string_push_str q `, ` )
            ( string_push_int q % id 7 )
            ( string_push_str q `)` )
            = j + j 1
        }
        : String _r ( tag s ( string_data q ) )
        = k + k 100
    }
    ( check `an index on a` ( is ( tag s `CREATE INDEX by_a ON pages (a)` ) `CREATE INDEX` ) )
    ( check `an index on b and id` ( is ( tag s `CREATE INDEX by_b_id ON pages (b, id)` ) `CREATE INDEX` ) )
    ( check `the first by key` ( is ( rows s `EXPLAIN SELECT id FROM pages ORDER BY id LIMIT 3` ) `Limit;  -> Index Scan using pages_pkey on pages` ) )
    ( check `(they are)` ( is ( rows s `SELECT id FROM pages ORDER BY id LIMIT 3` ) `0;1;2` ) )
    ( check `the last by key` ( is ( rows s `EXPLAIN SELECT id FROM pages ORDER BY id DESC LIMIT 3` ) `Limit;  -> Index Scan Backward using pages_pkey on pages` ) )
    ( check `(they are)` ( is ( rows s `SELECT id FROM pages ORDER BY id DESC LIMIT 3` ) `2499;2498;2497` ) )
    ( check `the next page by key` ( is ( rows s `EXPLAIN SELECT id FROM pages WHERE id > 1000 ORDER BY id LIMIT 3` ) `Limit;  -> Filter;       -> Index Scan using pages_pkey on pages` ) )
    ( check `one value, by the index's next column` ( is ( rows s `SELECT id FROM pages WHERE b = 6 ORDER BY id DESC LIMIT 3` ) `2498;2491;2484` ) )
    ( check `(from the index)` ( is ( rows s `EXPLAIN SELECT id FROM pages WHERE b = 6 ORDER BY id DESC LIMIT 3` ) `Limit;  -> Filter;       -> Index Scan Backward using by_b_id on pages` ) )
    ( check `no index has the order` ( is ( rows s `EXPLAIN SELECT id FROM pages ORDER BY a, id DESC LIMIT 3` ) `Limit;  -> Sort, the first 3;       -> Seq Scan on pages` ) )
    ( check `(it is right)` ( is ( rows s `SELECT id FROM pages ORDER BY a, id DESC LIMIT 3` ) `2499;2496;2493` ) )
    ( check `every row is asked for` ( is ( rows s `EXPLAIN SELECT id FROM pages ORDER BY a` ) `Sort;  -> Seq Scan on pages` ) )
    ( check `a LIMIT after DISTINCT` ( is ( rows s `SELECT DISTINCT a FROM pages ORDER BY a DESC LIMIT 2` ) `2;1` ) )
    ( check `LIMIT 0` ( is ( rows s `SELECT id FROM pages ORDER BY id LIMIT 0` ) `` ) )
    // 834 rows are alike. Up to row 1,000 a page comes from the index, then from a
    // sort: together they are the whole.
    ( pages_whole s `SELECT id FROM pages ORDER BY a` 300 `pages through equal keys, up` )
    ( pages_whole s `SELECT id FROM pages ORDER BY a DESC` 300 `…and down` )
    ( pages_whole s `SELECT id FROM pages ORDER BY b + 0` 700 `…and by an expression` )
}

// Do the pages of `q`, `size` rows each, put together give what `q` gives, and
// that every one of 2,500 rows once?
@ pages_whole inout Session s s q i size s what → v {
    : String all ( rows s q )
    : String got ( string_new )
    : ~ i at 0
    ~ < at 2500 {
        : String p ( string_from q )
        ( string_push_str p ` LIMIT ` )
        ( string_push_int p size )
        ( string_push_str p ` OFFSET ` )
        ( string_push_int p at )
        : String part ( rows s ( string_data p ) )
        ? > ( string_len got ) 0 { ( string_push_char got 59 ) } {}
        ( string_append got part )
        = at + at size
    }
    : ( Vec String ) ids ( string_split got `;` )
    : ( Vec i ) seen ( vec_zeroed [i] 2500 )
    ~ id ids {
        : i x ( nurl_str_to_int ( string_data id ) )
        ( vec_put [i] seen x + ( vec_at [i] seen x ) 1 )
    }
    : ~ b once == ( vec_len [String] ids ) 2500
    ~ n seen { = once & once == n 1 }
    ( check what & once ( string_eq got all ) )
}

// What a number in a statement is, and one that is too large.
@ test_numbers inout Session s → v {
    ( check `a REAL is the nearest one` ( is ( rows s `SELECT 1.75, 0.7, 2.675, 0.1 + 0.2, 123456.789` ) `1.75,0.7,2.675,0.30000000000000004,123456.789` ) )
    ( check `with an exponent` ( is ( rows s `SELECT 1e3, 2.5E-3, 1e+2 + 1` ) `1000,0.0025,101` ) )
    ( check `the largest INT` ( is ( rows s `SELECT 9223372036854775807, 0 - 9223372036854775807 - 1` ) `9223372036854775807,-9223372036854775808` ) )
    ( check `one more is none` ( is ( tag s `SELECT 9223372036854775808` ) `ERROR: nurldb: a number out of range` ) )
    ( check `nor for a LIMIT` ( is ( tag s `SELECT 1 LIMIT 9223372036854775808` ) `ERROR: nurldb: a number out of range` ) )
    ( check `nor for an OFFSET` ( is ( tag s `SELECT 1 LIMIT 1 OFFSET 9223372036854775808` ) `ERROR: nurldb: a number out of range` ) )
    ( check `nor is 1e400` ( is ( tag s `SELECT 1e400` ) `ERROR: nurldb: a number out of range` ) )
    ( check `a sum that does not fit` ( is ( tag s `SELECT 9223372036854775807 + 1` ) `ERROR: nurldb: integer out of range` ) )
    ( check `a difference` ( is ( tag s `SELECT 0 - 9223372036854775807 - 2` ) `ERROR: nurldb: integer out of range` ) )
    ( check `a product` ( is ( tag s `SELECT 3037000500 * 3037000500` ) `ERROR: nurldb: integer out of range` ) )
    ( check `a product that fits` ( is ( rows s `SELECT 3037000499 * -3037000499` ) `-9223372030926249001` ) )
    ( check `the negation of the least` ( is ( tag s `SELECT -(0 - 9223372036854775807 - 1)` ) `ERROR: nurldb: integer out of range` ) )
    ( check `a table of large ones` ( is ( tag s `CREATE TABLE large (n INT)` ) `CREATE TABLE` ) )
    ( check `(filled)` ( is ( tag s `INSERT INTO large VALUES (9223372036854775807), (9223372036854775807)` ) `INSERT 0 2` ) )
    ( check `SUM of them` ( is ( tag s `SELECT SUM(n) FROM large` ) `ERROR: nurldb: integer out of range` ) )
    ( check `AVG of them` ( is ( rows s `SELECT AVG(n) FROM large` ) `9.223372036854776e+18` ) )
    ( check `an UPDATE past the end changes nothing` ( is ( tag s `UPDATE large SET n = n + 1` ) `ERROR: nurldb: integer out of range` ) )
}

@ test_long inout Session s → v {
    : i n 100000
    ( check `a sum of 100,001 terms` ( is ( rows_of s ( long `SELECT 1` `+1` n `` ) ) `100001` ) )
    ( check `the order of its operations` ( is ( rows_of s ( long `SELECT 1` ` * 2 - 1` n `` ) ) `-199997` ) )
    ( check `in a comparison, over a row` ( is ( rows_of s ( long `SELECT id FROM emp WHERE id` ` + 1` n ` = 100002` ) ) `2` ) )
    ( check `NULL in the middle of it` ( is ( rows_of s ( long `SELECT 1 + NULL` ` + 1` n `` ) ) `NULL` ) )
    : String joined ( rows_of s ( long `SELECT 'a'` ` || 'bc'` n ` || 1` ) )
    ( check `a text of 100,002 parts` & == ( string_len joined ) + 2 * 2 n ( string_starts_with joined `abcbc` ) )
    ( check `with one of them NULL` ( is ( rows_of s ( long `SELECT 'a' || NULL` ` || 'bc'` n `` ) ) `NULL` ) )
    ( check `aggregates in a chain` ( is ( rows_of s ( long `SELECT COUNT(*)` ` + COUNT(id)` 1000 ` FROM emp` ) ) `3003` ) )
    ( check `OR of 100,001 conditions, the last one true` ( is ( rows_of s ( long `SELECT id FROM emp WHERE id = -1` ` OR id = -2` n ` OR id = 3` ) ) `3` ) )
    ( check `none true, one unknown` ( is ( rows_of s ( long `SELECT 1 = 2 OR NULL` ` OR 1 = 2` n `` ) ) `NULL` ) )
    ( check `one that is true is enough: what follows is not asked` ( is ( rows_of s ( long `SELECT 1 = 1` ` OR 1 / 0 = 1` n `` ) ) `true` ) )
    ( check `AND of as many` ( is ( rows_of s ( long `SELECT id FROM emp WHERE id > 1` ` AND id > 0` n ` AND id < 3` ) ) `2` ) )
    ( check `one false, one unknown` ( is ( rows_of s ( long `SELECT NULL` ` AND 1 = 1` n ` AND 1 = 2` ) ) `false` ) )
}

@ test_deep inout Session s → v {
    : s deep `ERROR: nurldb: the statement nests deeper than 1000 levels`
    : String shut ( long `` `)` 100000 `` )
    ( check `900 parentheses` ( is ( rows_of s ( string_concat ( long `SELECT ` `(` 900 `7` ) ( long `` `)` 900 `` ) ) ) `7` ) )
    ( check `100,000 are refused` ( is ( rows_of s ( string_concat ( long `SELECT ` `(` 100000 `7` ) shut ) ) deep ) )
    ( check `NOT, 900 times` ( is ( rows_of s ( long `SELECT ` `NOT ` 900 `true` ) ) `true` ) )
    ( check `100,000 are refused, too` ( is ( rows_of s ( long `SELECT ` `NOT ` 100000 `true` ) ) deep ) )
    ( check `a sign, 900 times` ( is ( rows_of s ( long `SELECT ` `- ` 900 `5` ) ) `5` ) )
    ( check `100,000 are not one` ( is ( rows_of s ( long `SELECT ` `- ` 100000 `5` ) ) deep ) )
    ( check `+ is none` ( is ( rows_of s ( long `SELECT ` `+ ` 100000 `5` ) ) `5` ) )
    ( check `IN in IN in IN` ( is ( rows_of s ( long `SELECT 1` ` IN (1` 100000 `` ) ) deep ) )
    ( check `and the session goes on` ( is ( rows s `SELECT COUNT(*) FROM emp` ) `3` ) )
}

// An error on a thread of the scan, and a CREATE INDEX that fails half way: the
// process goes on, and so does whoever writes to the table after it.
@ test_errors inout Session s → v {
    : s zero `ERROR: nurldb: division by zero`
    : Result _c ( q s `CREATE TABLE frac (id INT PRIMARY KEY, d INT, t TEXT)` )
    : Result _i ( q s `INSERT INTO frac VALUES (1, 1, 'a'), (2, 0, 'b'), (3, 1, 'c')` )
    ( check `an error in a selected value` ( is ( rows s `SELECT 1 / d FROM frac` ) zero ) )
    ( check `in an aggregate, on a thread of its own` ( is ( rows s `SELECT SUM(1 / d) FROM frac` ) zero ) )
    ( check `in its condition` ( is ( rows s `SELECT COUNT(*) FROM frac WHERE 1 / d > 0` ) zero ) )
    ( check `in its group` ( is ( rows s `SELECT COUNT(*) FROM frac GROUP BY 1 / d` ) zero ) )
    ( check `the rows are there` ( is ( rows s `SELECT SUM(d) FROM frac` ) `2` ) )
    ( check `a unique index over what is not unique` ( is ( tag s `CREATE UNIQUE INDEX frac_d ON frac (d)` ) `ERROR: nurldb: duplicate key in the unique index frac_d` ) )
    ( check `lets go of the table` ( is ( tag s `UPDATE frac SET d = id` ) `UPDATE 3` ) )
    ( check `and is made when it is` ( is ( tag s `CREATE UNIQUE INDEX frac_d ON frac (d)` ) `CREATE INDEX` ) )
    ( check `a text too long for a key` ( is ( tag s ( string_data ( long `INSERT INTO frac VALUES (4, 4, '` `x` 3000 `')` ) ) ) `INSERT 0 1` ) )
    ( check `makes an index fail` ( is ( tag s `CREATE INDEX frac_t ON frac (t)` ) `ERROR: nurldb: an index key longer than 1024 bytes` ) )
    ( check `which lets go, too` ( is ( tag s `INSERT INTO frac VALUES (5, 5, 'e')` ) `INSERT 0 1` ) )
    ( check `a primary key of no column` ( is ( tag s `CREATE TABLE pk (a INT, PRIMARY KEY (b))` ) `ERROR: nurldb: no such column: b` ) )
    ( check `makes no table` ( is ( tag s `CREATE TABLE pk (a INT, PRIMARY KEY (a))` ) `CREATE TABLE` ) )
}

// Numbers that are nearly another one, and what a list of results is made of.
@ test_edges inout Session s → v {
    : s out `ERROR: nurldb: integer out of range`
    // A sum's way may lead over the end: only the sum has to fit.
    ( q s `CREATE TABLE big (id INT PRIMARY KEY, a INT)` )
    ( q s `INSERT INTO big VALUES (1, 9223372036854775807), (2, 1), (3, -1)` )
    ( check `SUM: over the end and back` ( is ( rows s `SELECT SUM(a) FROM big` ) `9223372036854775807` ) )
    ( check `SUM: that does not fit` ( is ( tag s `SELECT SUM(a) FROM big WHERE id < 3` ) out ) )
    ( check `AVG: of such a sum` ( is ( rows s `SELECT AVG(a) FROM big WHERE id < 3` ) `4.611686018427388e+18` ) )
    // The least INT can be written, as it is printed.
    ( check `the least INT` ( is ( tag s `INSERT INTO big VALUES (4, -9223372036854775808)` ) `INSERT 0 1` ) )
    ( check `and found` ( is ( rows s `SELECT id, a FROM big WHERE a = -9223372036854775808` ) `4,-9223372036854775808` ) )
    ( check `without its sign it is none` ( is ( tag s `SELECT 9223372036854775808` ) `ERROR: nurldb: a number out of range` ) )
    ( check `signs` ( is ( rows s `SELECT 5 - -3, 5 - 3, -2 * -3, - - 4, -(2 + 3)` ) `8,2,6,4,-5` ) )
    // The two zeros of REAL are equal, with an index and without.
    ( q s `CREATE TABLE zero (id INT PRIMARY KEY, c REAL)` )
    ( q s `INSERT INTO zero VALUES (1, 0.0), (2, 0.0 * -1), (3, 0.0), (4, -0.0), (5, 1.5), (6, NULL), (7, -1.5)` )
    ( q s `CREATE INDEX by_c ON zero (c, id)` )
    ( check `zeros: equal` ( is ( rows s `SELECT id FROM zero WHERE c = 0 ORDER BY id` ) `1;2;3;4` ) )
    ( check `zeros: not less` ( is ( rows s `SELECT COUNT(*) FROM zero WHERE c >= 0` ) `5` ) )
    ( check `zeros: less` ( is ( rows s `SELECT id FROM zero WHERE c < 0` ) `7` ) )
    ( check `zeros: in one order` ( is ( rows s `SELECT id FROM zero WHERE c < 5 ORDER BY c DESC, id DESC LIMIT 4` ) `5;4;3;2` ) )
    ( check `zeros: joined` ( is ( rows s `SELECT x.id, y.id FROM zero x JOIN zero y ON x.id = y.id WHERE x.c = 0 ORDER BY 1` ) `1,1;2,2;3,3;4,4` ) )
    // An INT is compared with a REAL as the number it is.
    ( q s `CREATE TABLE wide (id INT PRIMARY KEY, c REAL)` )
    ( q s `INSERT INTO wide VALUES (1, 9007199254740992.0), (2, 9.2e18)` )
    ( q s `INSERT INTO big VALUES (5, 9007199254740993), (6, 9007199254740992), (7, 9200000000000000000)` )
    ( check `INT = REAL, by a hash table` ( is ( rows s `SELECT b.id, w.id FROM big b JOIN wide w ON b.a = w.c ORDER BY 1` ) `6,1;7,2` ) )
    ( check `INT = REAL, one by one` ( is ( rows s `SELECT b.id, w.id FROM big b JOIN wide w ON b.a + 0 = w.c WHERE b.id > 4 ORDER BY 1` ) `6,1;7,2` ) )
    ( q s `CREATE INDEX wide_c ON wide (c)` )
    ( check `INT < REAL, by an index` ( is ( rows s `SELECT id FROM wide WHERE c < 9007199254740993` ) `1` ) )
    // The remainder is exact; what is no number is an error.
    ( check `% of REALs` ( is ( rows s `SELECT 1e20 % 3.0, 1e17 % 3.0, 1.0 % 0.1, -7.5 % 2.0` ) `1,1,0.09999999999999995,-1.5` ) )
    ( check `infinity` ( is ( rows s `SELECT 1e308 * 10 > 1e308` ) `true` ) )
    ( check `infinity less itself` ( is ( tag s `SELECT 1e308 * 10 - 1e308 * 10` ) `ERROR: nurldb: the result is not a number` ) )
    ( check `the nearest REAL to a very small number` ( is ( rows s `SELECT 1e-400, 0.0000001e-400, 3e-324` ) `0,0,5e-324` ) )
    ( check `and none to a very large one` ( is ( tag s `SELECT 1e400` ) `ERROR: nurldb: a number out of range` ) )
    // Positions, a `*` among them, and HAVING.
    ( check `ORDER BY a position of *` ( is ( rows s `SELECT * FROM zero WHERE id > 4 ORDER BY 2 DESC` ) `5,1.5;7,-1.5;6,NULL` ) )
    ( check `behind it` ( is ( rows s `SELECT *, id * 2 FROM zero WHERE id < 3 ORDER BY 3 DESC` ) `2,0,4;1,0,2` ) )
    ( check `that is not there` ( is ( tag s `SELECT * FROM zero ORDER BY 3` ) `ERROR: nurldb: ORDER BY 3: the select list has no such position` ) )
    ( check `HAVING without groups` ( is ( tag s `SELECT id FROM zero HAVING id > 2` ) `ERROR: nurldb: HAVING without GROUP BY or an aggregate` ) )
    ( check `a condition with a minus is looked up` ( is ( rows s `EXPLAIN SELECT id FROM zero WHERE c = -1.5` ) `Filter;  -> Index Scan using by_c on zero` ) )
    // Groups that threads found come in one order each time.
    ( q s `CREATE TABLE groups (id INT PRIMARY KEY, a INT)` )
    : String ins ( string_from `INSERT INTO groups VALUES (0, 0)` )
    : ~ i k 1
    ~ < k 6000 {
        ( string_push_str ins `, (` )
        ( string_push_int ins k )
        ( string_push_str ins `, ` )
        ( string_push_int ins % * k 7919 300 )
        ( string_push_char ins 41 )
        = k + k 1
    }
    ( q s ( string_data ins ) )
    : String first ( rows s `SELECT a, COUNT(*) FROM groups GROUP BY a ORDER BY 2 LIMIT 40` )
    : ~ b same T
    = k 0
    ~ < k 25 { = same & same ( string_eq first ( rows s `SELECT a, COUNT(*) FROM groups GROUP BY a ORDER BY 2 LIMIT 40` ) ) = k + k 1 }
    ( check `equal groups keep their order` same )
    // A side's own condition, where its index would find many partners for each row.
    ( q s `CREATE INDEX groups_a ON groups (a)` )
    ( check `few on the right are read as they are` ( is ( rows s `EXPLAIN SELECT x.id FROM groups x JOIN groups y ON x.a = y.a WHERE x.id < 100 AND y.id = 77` ) `Filter;  -> Hash Join;       -> Index Scan using groups_pkey on groups;       -> Index Scan using groups_pkey on groups` ) )
    ( check `and joined right` ( is ( rows s `SELECT x.id FROM groups x JOIN groups y ON x.a = y.a WHERE x.id < 1000 AND y.id = 77` ) `77;377;677;977` ) )
}

@ main → i {
    : s dir `/tmp/nurldb_sql_test`
    ?? ( file_delete ( nurl_str_cat dir `/data` ) ) { T _ → {} F _ → {} }
    ?? ( file_delete ( nurl_str_cat dir `/log` ) ) { T _ → {} F _ → {} }
    ?? ( file_delete ( nurl_str_cat dir `/clog` ) ) { T _ → {} F _ → {} }
    : Db d ?? ( db_open dir ( db_default_opts ) ) { T x → x F e → { ( nurl_println ( string_data e ) ) ^ 1 } }
    : ~ Session s ( session_new d )
    ( check `CREATE TABLE` ( is ( tag s `CREATE TABLE emp (id INT PRIMARY KEY, name TEXT NOT NULL, dept TEXT, salary REAL)` ) `CREATE TABLE` ) )
    ( check `INSERT four rows` ( is ( tag s `INSERT INTO emp VALUES (1, 'Ada', 'eng', 120.0), (2, 'Bob', 'eng', 95.5), (3, 'Cy', 'ops', 70), (4, 'Di', NULL, 88)` ) `INSERT 0 4` ) )
    ( check `SELECT * ORDER BY` ( is ( rows s `SELECT * FROM emp ORDER BY id` ) `1,Ada,eng,120;2,Bob,eng,95.5;3,Cy,ops,70;4,Di,NULL,88` ) )
    ( check `WHERE, an expression, ORDER BY its alias DESC` ( is ( rows s `SELECT name, salary * 2 AS d FROM emp WHERE salary > 80 ORDER BY d DESC` ) `Ada,240;Bob,191;Di,176` ) )
    ( check `GROUP BY with COUNT and AVG, NULL first` ( is ( rows s `SELECT dept, COUNT(*), AVG(salary) FROM emp GROUP BY dept ORDER BY dept` ) `NULL,1,88;eng,2,107.75;ops,1,70` ) )
    ( check `HAVING` ( is ( rows s `SELECT dept, COUNT(*) FROM emp GROUP BY dept HAVING COUNT(*) > 1` ) `eng,2` ) )
    ( check `aggregates over the table` ( is ( rows s `SELECT COUNT(*), MIN(salary), MAX(salary), SUM(id), COUNT(dept) FROM emp` ) `4,70,120,10,3` ) )
    ( check `aggregates over no rows` ( is ( rows s `SELECT COUNT(*), SUM(id), MAX(name) FROM emp WHERE id > 100` ) `0,NULL,NULL` ) )
    ( check `the primary key gives an index scan` ( is ( rows s `EXPLAIN SELECT * FROM emp WHERE id = 3` ) `Filter;  -> Index Scan using emp_pkey on emp` ) )
    ( check `and finds the row` ( is ( rows s `SELECT name FROM emp WHERE id = 3` ) `Cy` ) )
    ( check `a range on the key` ( is ( rows s `SELECT id FROM emp WHERE id >= 2 AND id < 4 ORDER BY id` ) `2;3` ) )
    ( check `DISTINCT` ( is ( rows s `SELECT DISTINCT dept FROM emp WHERE dept IS NOT NULL ORDER BY 1` ) `eng;ops` ) )
    ( check `LIMIT and OFFSET` ( is ( rows s `SELECT id FROM emp ORDER BY id LIMIT 2 OFFSET 1` ) `2;3` ) )
    ( check `LIKE, IN, ORDER BY position` ( is ( rows s `SELECT name FROM emp WHERE name LIKE '%a%' OR id IN (2, 3) ORDER BY 1` ) `Ada;Bob;Cy` ) )
    ( check `LIKE: what follows a % is taken where it first fits, or later` ( is ( rows s `SELECT 'abc' LIKE 'a%c', 'abc' LIKE '%b', 'abab' LIKE '%ab', 'aab' LIKE 'a_b', 'ab' LIKE 'a_b', 'abcbc' LIKE '%bc%bc', 'abc' LIKE '%bc%bc', 'aXbXc' LIKE 'a%X_', 'abc' LIKE 'a%%%c'` ) `true,false,true,true,false,true,false,true,true` ) )
    ( check `LIKE: nothing, and anything` ( is ( rows s `SELECT '' LIKE '', '' LIKE '%', 'a' LIKE '', '' LIKE '_', 'a%b' LIKE 'a%', 'ab' LIKE 'ab%'` ) `true,true,false,false,true,true` ) )
    // (Going back to each % in turn takes 20 000 to the eighth power of steps.)
    : String many ( string_from `SELECT '` )
    ( string_append many ( string_repeat ( string_from `a` ) 20000 ) )
    ( string_push_str many `' LIKE '%a%a%a%a%a%a%a%b'` )
    ( check `LIKE: many % and a long text that does not match` ( is ( rows s ( string_data many ) ) `false` ) )
    ( check `BETWEEN and NOT` ( is ( rows s `SELECT id FROM emp WHERE salary BETWEEN 80 AND 100 AND NOT id = 4` ) `2` ) )
    ( check `NULL: unknown is not true, IS NULL is` ( is ( rows s `SELECT COUNT(*) FROM emp WHERE dept = NULL OR dept <> 'eng'` ) `1` ) )
    ( check `expressions without a table` ( is ( rows s `SELECT 1 + 2 * 3, 'a' || 'b', 7 / 2, 7.0 / 2, NULL IS NULL, NULL + 1` ) `7,ab,3,3.5,true,NULL` ) )
    ( check `UPDATE` ( is ( tag s `UPDATE emp SET salary = salary + 10 WHERE dept = 'eng'` ) `UPDATE 2` ) )
    ( check `the new values` ( is ( rows s `SELECT name, salary FROM emp WHERE dept = 'eng' ORDER BY name` ) `Ada,130;Bob,105.5` ) )
    ( check `UPDATE of the key column keeps it unique` ( is ( tag s `UPDATE emp SET id = 2 WHERE id = 1` ) `ERROR: nurldb: duplicate key in the unique index emp_pkey` ) )
    ( check `and changed nothing` ( is ( rows s `SELECT id FROM emp ORDER BY id` ) `1;2;3;4` ) )
    ( check `DELETE` ( is ( tag s `DELETE FROM emp WHERE dept IS NULL` ) `DELETE 1` ) )
    ( check `a duplicate key is refused` ( is ( tag s `INSERT INTO emp VALUES (1, 'Dup', 'x', 1)` ) `ERROR: nurldb: duplicate key in the unique index emp_pkey` ) )
    ( check `NOT NULL is kept` ( is ( tag s `INSERT INTO emp (id, dept) VALUES (9, 'x')` ) `ERROR: nurldb: NULL in the NOT NULL column name` ) )
    ( check `a type mismatch is refused` ( is ( tag s `INSERT INTO emp VALUES ('x', 'y', 'z', 1)` ) `ERROR: nurldb: a TEXT value for the column id of type INT` ) )
    ( check `a second table` ( is ( tag s `CREATE TABLE dept (code TEXT PRIMARY KEY, title TEXT)` ) `CREATE TABLE` ) )
    ( check `rows in it` ( is ( tag s `INSERT INTO dept VALUES ('eng', 'Engineering'), ('ops', 'Operations'), ('hr', 'People')` ) `INSERT 0 3` ) )
    ( check `an equality join looks a few rows up in an index` ( is ( rows s `EXPLAIN SELECT e.name, d.title FROM emp e JOIN dept d ON e.dept = d.code` ) `Index Join;  -> Seq Scan on emp;  -> Index Scan using dept_pkey on dept` ) )
    ( check `without one it is a hash join` ( is ( rows s `EXPLAIN SELECT e.name, d.title FROM dept d JOIN emp e ON e.dept = d.code` ) `Hash Join;  -> Seq Scan on dept;  -> Seq Scan on emp` ) )
    ( check `a condition picks the scan of its side` ( is ( rows s `EXPLAIN SELECT e.name FROM dept d JOIN emp e ON e.dept = d.code WHERE e.id = 2 AND d.code = 'eng'` ) `Filter;  -> Hash Join;       -> Index Scan using dept_pkey on dept;       -> Index Scan using emp_pkey on emp` ) )
    ( check `and the rows are right` ( is ( rows s `SELECT e.name, d.title FROM dept d JOIN emp e ON e.dept = d.code WHERE e.id = 2 AND d.code = 'eng'` ) `Bob,Engineering` ) )
    ( check `the join` ( is ( rows s `SELECT e.name, d.title FROM emp e JOIN dept d ON e.dept = d.code ORDER BY e.name` ) `Ada,Engineering;Bob,Engineering;Cy,Operations` ) )
    ( check `a join on an inequality` ( is ( rows s `SELECT COUNT(*) FROM emp e JOIN dept d ON e.dept < d.code` ) `4` ) )
    ( check `an aggregate over a join` ( is ( rows s `SELECT d.title, COUNT(*) FROM emp e JOIN dept d ON e.dept = d.code GROUP BY d.title ORDER BY 2 DESC, 1` ) `Engineering,2;Operations,1` ) )
    ( check `CREATE INDEX` ( is ( tag s `CREATE INDEX by_name ON emp (name)` ) `CREATE INDEX` ) )
    ( check `used for a lookup` ( is ( rows s `EXPLAIN SELECT id FROM emp WHERE name = 'Bob'` ) `Filter;  -> Index Scan using by_name on emp` ) )
    ( check `and right` ( is ( rows s `SELECT id FROM emp WHERE name = 'Bob'` ) `2` ) )
    ( check `BEGIN` ( is ( tag s `BEGIN` ) `BEGIN` ) )
    ( check `INSERT in the transaction` ( is ( tag s `INSERT INTO emp VALUES (10, 'Temp', 'ops', 1)` ) `INSERT 0 1` ) )
    ( check `it sees its own row` ( is ( rows s `SELECT COUNT(*) FROM emp` ) `4` ) )
    ( check `ROLLBACK` ( is ( tag s `ROLLBACK` ) `ROLLBACK` ) )
    ( check `the row is gone` ( is ( rows s `SELECT COUNT(*) FROM emp` ) `3` ) )
    ( check `a failed statement ends its transaction` ( is ( tag s `BEGIN` ) `BEGIN` ) )
    ( check `(the statement)` ( is ( tag s `INSERT INTO emp VALUES (11, 'X', 'ops', 1), (1, 'Dup', 'ops', 1)` ) `ERROR: nurldb: duplicate key in the unique index emp_pkey` ) )
    ( check `(nothing of it stays)` ( is ( rows s `SELECT COUNT(*) FROM emp WHERE id = 11` ) `0` ) )
    ( check `a syntax error says where` ( is ( tag s `SELECT FROM WHERE` ) `ERROR: nurldb: syntax error: expected an expression near 'from'` ) )
    ( check `an unknown column is named` ( is ( tag s `SELECT nope FROM emp` ) `ERROR: nurldb: no such column: nope` ) )
    ( test_order s )
    ( test_numbers s )
    ( test_long s )
    ( test_deep s )
    ( test_errors s )
    ( test_edges s )
    ( many_tables s )
    ( session_close s )
    ( db_close d )
    // The same from the files: each table with its columns and its index.
    ?? ( db_open dir ( db_default_opts ) ) {
        T again → {
            : ~ Session s2 ( session_new again )
            ( check `opened again, every table is found` == ( tables_right s2 ) 60 )
            ( check `and the first ones too` ( is ( rows s2 `SELECT id FROM emp WHERE name = 'Bob'` ) `2` ) )
            ( session_close s2 )
            ( db_close again )
        }
        F e → ( check ( string_data e ) F )
    }
    ( nurl_print `sql_test: ` ) ( nurl_print_int g_pass ) ( nurl_print ` passed, ` ) ( nurl_print_int g_fail ) ( nurl_println ` failed` )
    ^ ? == g_fail 0 0 1
}
