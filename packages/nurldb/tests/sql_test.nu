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
    ( check `an equality join is a hash join` ( is ( rows s `EXPLAIN SELECT e.name, d.title FROM emp e JOIN dept d ON e.dept = d.code` ) `Hash Join;  -> Seq Scan on emp;  -> Seq Scan on dept` ) )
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
    ( test_long s )
    ( test_deep s )
    ( test_errors s )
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
