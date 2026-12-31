// packages/nurldb/src/exec.nu — statements, run.
//
// A SELECT becomes a tree of operators, each a `% Op` with one method,
// `next inout self → ?( Vec Value )`: pull a row from below, hand one up
// (the Volcano model). The tree is built from the bottom:
//
//   scan          SeqScan, page by page under the transaction's snapshot,
//                 or IndexScan over a range of an index whose leading
//                 columns the WHERE pins down (col = const, then a range)
//   join          on an equality between the two tables IndexJoin, when the
//                 left side has few rows and the right one an index on its
//                 column, or HashJoin; a nested loop over the right side
//                 otherwise. The WHERE's conditions pick both sides' scans
//   Filter        WHERE
//   aggregation   HashAgg (GROUP BY and the aggregates) — or, over a plain
//                 scan of one table, ParAgg: the table's pages dealt out to
//                 worker threads, each aggregating its own, merged after
//   Filter        HAVING
//   Sort          ORDER BY (an alias of the select list may be named); under
//                 a LIMIT it keeps the rows that can be among the first. None
//                 where an index scan has the order
//   Project       the select list
//   Distinct, Limit
//
// Expressions are evaluated over the row at hand by index into the
// statement's arena (sql.nu); a column is bound to its position before
// the tree is built. NULL follows SQL: arithmetic and comparisons with a
// NULL are NULL, AND / OR are three-valued, WHERE keeps a row only when
// its condition is TRUE.
//
// Writes (INSERT / UPDATE / DELETE) find their rows the way a SELECT
// would, all of them first — the statement does not see its own changes —
// then change them one by one through db.nu.
//
// A session runs SQL text: one statement at a time, in an explicit
// transaction (BEGIN … COMMIT / ROLLBACK) or in one of its own. A
// statement that fails panics — a serialization failure, a deadlock, a
// duplicate key, a type error — and its transaction is rolled back by
// abort: every version it made becomes invisible, and the page latches,
// locks and memory the statement held go with the unwind.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/mem.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/sort.nu`
$ `db.nu`
$ `sql.nu`

// ── shared expressions ─────────────────────────────────────────────────

: Exprs { ( Arc ( Vec Ex ) ) a }

@ Exprs_share Exprs x → Exprs { ^ @ Exprs { ( arc_clone [( Vec Ex )] . x a ) } }

@ Exprs_drop sink Exprs x → v {}

@ ex_at Exprs x i e → Ex { ^ ( vec_at [Ex] ( arc_get [( Vec Ex )] . x a ) e ) }

@ __fail String why → v { ( panic_with ( string_concat ( string_from `nurldb: ` ) why ) ) }

@ __fails s why → v { ( __fail ( string_from why ) ) }

// ── evaluation ─────────────────────────────────────────────────────────

@ val_true Value v → b { ^ ?? v { VBool y → y _ → F } }

@ __vb b x → Value { ^ @ Value { VBool x } }

@ __is_real Value v → b { ^ ?? v { VReal _ → T _ → F } }

@ __as_f Value v → f { ^ ?? v { VInt x → # f x VReal x → x _ → 0.0 } }

@ __as_i Value v → i { ^ ?? v { VInt x → x _ → 0 } }

@ __numeric Value v → b { ^ ?? v { VInt _ → T VReal _ → T _ → F } }

@ __arith i op Value l Value r → Value {
    ? | ( val_is_null l ) ( val_is_null r ) { ^ @ Value { VNull } } {}
    ? | ! ( __numeric l ) ! ( __numeric r ) { ( __fails `arithmetic on a value that is not a number` ) } {}
    ? | ( __is_real l ) ( __is_real r ) {
        : f x ( __as_f l )
        : f y ( __as_f r )
        ? & == y 0.0 >= op OP_DIV { ( __fails `division by zero` ) } {}
        : f r ? == op OP_ADD + x y ? == op OP_SUB - x y ? == op OP_MUL * x y ? == op OP_DIV / x y % x y
        // (Beyond the largest REAL comes infinity, which compares; what is no
        // number at all would be in no order with the others.)
        ? ( float_is_nan r ) { ( __fails `the result is not a number` ) } {}
        ^ ( real_value r )
    } {}
    : i x ( __as_i l )
    : i y ( __as_i r )
    // (A result that does not fit is an error, not another number.)
    ? == op OP_ADD {
        : i r + x y
        ? < & ^^ x r ^^ y r 0 { ( __fails `integer out of range` ) } {}
        ^ @ Value { VInt r }
    } {}
    ? == op OP_SUB {
        : i r - x y
        ? < & ^^ x y ^^ x r 0 { ( __fails `integer out of range` ) } {}
        ^ @ Value { VInt r }
    } {}
    ? == op OP_MUL {
        : i r * x y
        // The upper half of the product is the lower half's sign, over and over.
        ? != ( nurl_smulhi x y ) >> r 63 { ( __fails `integer out of range` ) } {}
        ^ @ Value { VInt r }
    } {}
    ? == y 0 { ( __fails `division by zero` ) } {}
    ? == op OP_DIV { ^ @ Value { VInt / x y } } {}
    ^ @ Value { VInt % x y }
}

@ __compare i op Value l Value r → Value {
    ? | ( val_is_null l ) ( val_is_null r ) { ^ @ Value { VNull } } {}
    : i c ( val_cmp l r )
    ? == c -2 { ( __fail ( string_concat ( string_from `cannot compare ` ) ( string_concat ( string_from ( ty_name ( val_type l ) ) ) ( string_concat ( string_from ` with ` ) ( string_from ( ty_name ( val_type r ) ) ) ) ) ) ) } {}
    ? == op OP_EQ { ^ ( __vb == c 0 ) } {}
    ? == op OP_NE { ^ ( __vb != c 0 ) } {}
    ? == op OP_LT { ^ ( __vb < c 0 ) } {}
    ? == op OP_LE { ^ ( __vb <= c 0 ) } {}
    ? == op OP_GT { ^ ( __vb > c 0 ) } {}
    ^ ( __vb >= c 0 )
}

// SQL LIKE: % any run, _ any one character (bytewise). Between two % stands
// a run of bytes, and of all the places it fits, the first leaves the most to
// what follows: a mismatch goes back to the last %, never to one before it.
@ __like ( Slice u ) s ( Slice u ) p → b {
    : i sn ( slice_len [u] s )
    : i pn ( slice_len [u] p )
    : ~ i a 0
    : ~ i k 0
    : ~ i any -1  // past the last %
    : ~ i from 0  // where what follows it is tried
    ~ T {
        ? & < k pn == ( slice_byte p k ) 37 {
            = k + k 1
            ? == k pn { ^ T } {}
            = any k
            = from a
        } {
            ? & & < k pn < a sn | == ( slice_byte p k ) 95 == ( slice_byte p k ) ( slice_byte s a ) {
                = a + a 1
                = k + k 1
            } {
                ? >= a sn { ^ >= k pn } {}
                ? < any 0 { ^ F } {}
                = from + from 1
                = a from
                = k any
            }
        }
    }
    ^ F
}

@ __not3 Value v → Value { ^ ?? v { VBool y → @ Value { VBool ! y } _ → @ Value { VNull } } }

// The value of expression `e` over `row`.
@ eval Exprs x i e ( Vec Value ) row → Value {
    : Ex n ( ex_at x e )
    : i k . n kind
    ? == k EX_LIT { ^ ( val_clone . n lit ) } {}
    ? | == k EX_COL == k EX_AGG { ^ ( val_clone ( vec_at [Value] row . n col ) ) } {}
    ? == k EX_UN {
        : Value v ( eval x . n a row )
        ? == . n op OP_NOT { ^ ( __not3 v ) } {}
        ^ ?? v {
            VNull → @ Value { VNull }
            VInt _ → ( __arith OP_SUB @ Value { VInt 0 } v )
            VReal y → ( real_value - 0.0 y )
            _ → { ( __fails `negation of a value that is not a number` ) ^ @ Value { VNull } }
        }
    } {}
    ? == k EX_BIN {
        : i op . n op
        ? == op OP_AND {
            : Value l ( eval x . n a row )
            ? & ! ( val_is_null l ) ! ( val_true l ) { ^ ( __vb F ) } {}
            : Value r ( eval x . n b row )
            ? & ! ( val_is_null r ) ! ( val_true r ) { ^ ( __vb F ) } {}
            ? | ( val_is_null l ) ( val_is_null r ) { ^ @ Value { VNull } } {}
            ^ ( __vb T )
        } {}
        ? == op OP_OR {
            : Value l ( eval x . n a row )
            ? ( val_true l ) { ^ ( __vb T ) } {}
            : Value r ( eval x . n b row )
            ? ( val_true r ) { ^ ( __vb T ) } {}
            ? | ( val_is_null l ) ( val_is_null r ) { ^ @ Value { VNull } } {}
            ^ ( __vb F )
        } {}
        ? > . n len EVAL_CHAIN { ^ ( __eval_chain x e row ) } {}
        : Value l ( eval x . n a row )
        : Value r ( eval x . n b row )
        ? == op OP_CONCAT {
            ? | ( val_is_null l ) ( val_is_null r ) { ^ @ Value { VNull } } {}
            ^ @ Value { VText ( string_concat ( val_text l ) ( val_text r ) ) }
        } {}
        ? <= op OP_MOD { ^ ( __arith op l r ) } {}
        ^ ( __compare op l r )
    } {}
    ? == k EX_ISNULL {
        : b isn ( val_is_null ( eval x . n a row ) )
        ^ ( __vb ? . n neg ! isn isn )
    } {}
    ? == k EX_LIKE {
        : Value s ( eval x . n a row )
        : Value p ( eval x . n b row )
        ? | ( val_is_null s ) ( val_is_null p ) { ^ @ Value { VNull } } {}
        : String ss ( val_text s )
        : String ps ( val_text p )
        : b m ( __like ( string_bytes ss ) ( string_bytes ps ) )
        ^ ( __vb ? . n neg ! m m )
    } {}
    ? == k EX_BETWEEN {
        : Value v ( eval x . n a row )
        : Value lo ( __compare OP_GE v ( eval x . n b row ) )
        : Value hi ( __compare OP_LE v ( eval x . n c row ) )
        : Value both ?? lo {
            VBool y → ? y ( val_clone hi ) ( __vb F )
            _ → ? & ! ( val_is_null hi ) ! ( val_true hi ) ( __vb F ) @ Value { VNull }
        }
        ^ ? . n neg ( __not3 both ) both
    } {}
    ? == k EX_IN {
        : Value v ( eval x . n a row )
        ? ( val_is_null v ) { ^ @ Value { VNull } } {}
        : ~ b any_null F
        ~ it . n list {
            : Value w ( eval x it row )
            ? ( val_is_null w ) { = any_null T } {
                ? == ( val_cmp v w ) 0 { ^ ( __vb ! . n neg ) } {}
            }
        }
        ? any_null { ^ @ Value { VNull } } {}
        ^ ( __vb . n neg )
    } {}
    ( __fails `an expression it cannot evaluate` )
    ^ @ Value { VNull }
}

// A chain of more operators than this is evaluated in a loop.
: i EVAL_CHAIN 16

// The value of `a + b + c + …`, from its innermost operator out, of any length.
// A text that `||` makes grows in place.
@ __eval_chain Exprs x i e ( Vec Value ) row → Value {
    // (down to the first operand that is none of the chain's operators)
    : ( Vec i ) ops ( vec_new [i] )
    : ~ i k e
    ~ > . ( ex_at x k ) len 0 {
        ( vec_push [i] ops k )
        = k . ( ex_at x k ) a
    }
    : ~ Value v ( eval x k row )
    : ~ i at ( vec_len [i] ops )
    : ~ b text F  // is v a text of this chain's own?
    ~ > at 0 {
        = at - at 1
        : Ex n ( ex_at x ( vec_at [i] ops at ) )
        : Value r ( eval x . n b row )
        ? == . n op OP_CONCAT {
            ? | ( val_is_null v ) ( val_is_null r ) {
                = v @ Value { VNull }
                = text F
            } {
                ? ! text {
                    = v @ Value { VText ( val_text v ) }
                    = text T
                } {}
                ?? v { VText t → { ( string_append t ( val_text r ) ) } _ → {} }
            }
        } {
            = v ? <= . n op OP_MOD ( __arith . n op v r ) ( __compare . n op v r )
            = text F
        }
    }
    ^ v
}

@ eval_true Exprs x i e ( Vec Value ) row → b { ^ ( val_true ( eval x e row ) ) }

// ── binding names to positions ─────────────────────────────────────────

// The columns a row has, in order: each one's table (or alias) and name.
: Scope {
    ( Vec String ) quals
    ( Vec String ) names
}

@ scope_new → Scope { ^ @ Scope { ( vec_new [String] ) ( vec_new [String] ) } }

@ scope_add inout Scope sc TableMeta m String qual → v {
    ~ c . m cols {
        ( vec_push [String] . sc quals ( string_clone qual ) )
        ( vec_push [String] . sc names ( string_clone . c name ) )
    }
}

@ __find_in_scope Scope sc String qual String name → i {
    : ~ i found -1
    : ~ i k 0
    ~ < k ( vec_len [String] . sc names ) {
        ? ( string_eq ( vec_at [String] . sc names k ) name ) {
            ? | == 0 ( string_len qual ) ( string_eq ( vec_at [String] . sc quals k ) qual ) {
                ? >= found 0 { ( __fail ( string_concat ( string_from `the column name is ambiguous: ` ) ( string_clone name ) ) ) } {}
                = found k
            } {}
        } {}
        = k + k 1
    }
    ^ found
}

@ __set_col inout ( Vec Ex ) ex i e i col → v { ( vec_update [Ex] ex e \ inout Ex n → v { = . n col col } ) }

// Bind every column under `e` to its position in `sc` (aggregates' too).
@ bind_expr inout ( Vec Ex ) ex i e Scope sc → v {
    ? < e 0 { ^ } {}
    : i kind . ( vec_at [Ex] ex e ) kind
    : i a . ( vec_at [Ex] ex e ) a
    : i b . ( vec_at [Ex] ex e ) b
    : i c . ( vec_at [Ex] ex e ) c
    ? == kind EX_COL {
        : i k ( __find_in_scope sc . ( vec_at [Ex] ex e ) qual . ( vec_at [Ex] ex e ) name )
        ? < k 0 {
            : Ex n ( vec_at [Ex] ex e )
            : String shown ? == 0 ( string_len . n qual ) ( string_clone . n name ) ( string_concat ( string_concat ( string_clone . n qual ) ( string_from `.` ) ) ( string_clone . n name ) )
            ( __fail ( string_concat ( string_from `no such column: ` ) shown ) )
        } {}
        ( __set_col ex e k )
        ^
    } {}
    ? == kind EX_BIN {
        : ( Vec i ) left ( ex_left ex e )
        : ~ i at - ( vec_len [i] left ) 1
        ( bind_expr ex ( vec_at [i] left at ) sc )
        ~ > at 0 {
            = at - at 1
            ( bind_expr ex . ( vec_at [Ex] ex ( vec_at [i] left at ) ) b sc )
        }
        ^
    } {}
    ( bind_expr ex a sc )
    ( bind_expr ex b sc )
    ( bind_expr ex c sc )
    : ( Vec i ) items ( vec_clone [i] . ( vec_at [Ex] ex e ) list )
    ~ it items { ( bind_expr ex it sc ) }
}

// The aggregates under `e`, in the order met (not inside one another).
@ collect_aggs ( Vec Ex ) ex i e inout ( Vec i ) out → v {
    ? < e 0 { ^ } {}
    : Ex n ( vec_at [Ex] ex e )
    ? == . n kind EX_AGG {
        ? ! ( __has out e ) { ( vec_push [i] out e ) } {}
        ^
    } {}
    ? == . n kind EX_BIN {
        : ( Vec i ) left ( ex_left ex e )
        : ~ i at - ( vec_len [i] left ) 1
        ( collect_aggs ex ( vec_at [i] left at ) out )
        ~ > at 0 {
            = at - at 1
            ( collect_aggs ex . ( vec_at [Ex] ex ( vec_at [i] left at ) ) b out )
        }
        ^
    } {}
    ( collect_aggs ex . n a out )
    ( collect_aggs ex . n b out )
    ( collect_aggs ex . n c out )
    ~ it . n list { ( collect_aggs ex it out ) }
}

@ __has ( Vec i ) xs i x → b {
    ~ y xs { ? == y x { ^ T } {} }
    ^ F
}

// After aggregation a row is the GROUP BY values and then the aggregates'.
// Bind `e` to that row: a column must be one grouped by (`gcols`: the
// base position of each GROUP BY column, -1 for an expression), an
// aggregate is at its slot.
@ bind_post inout ( Vec Ex ) ex i e Scope sc ( Vec i ) gcols ( Vec i ) aggs → v {
    ? < e 0 { ^ } {}
    : i kind . ( vec_at [Ex] ex e ) kind
    ? == kind EX_AGG {
        : ~ i slot 0
        ~ < slot ( vec_len [i] aggs ) { ? == ( vec_at [i] aggs slot ) e { break } {} = slot + slot 1 }
        ( __set_col ex e + ( vec_len [i] gcols ) slot )
        ^
    } {}
    ? == kind EX_COL {
        : i base ( __find_in_scope sc . ( vec_at [Ex] ex e ) qual . ( vec_at [Ex] ex e ) name )
        : ~ i g -1
        : ~ i k 0
        ~ < k ( vec_len [i] gcols ) { ? & >= base 0 == ( vec_at [i] gcols k ) base { = g k } {} = k + k 1 }
        ? < g 0 {
            ( __fail ( string_concat ( string_from `the column must appear in GROUP BY or be used in an aggregate: ` ) ( string_clone . ( vec_at [Ex] ex e ) name ) ) )
        } {}
        ( __set_col ex e g )
        ^
    } {}
    : i a . ( vec_at [Ex] ex e ) a
    : i b . ( vec_at [Ex] ex e ) b
    : i c . ( vec_at [Ex] ex e ) c
    ? == kind EX_BIN {
        : ( Vec i ) left ( ex_left ex e )
        : ~ i at - ( vec_len [i] left ) 1
        ( bind_post ex ( vec_at [i] left at ) sc gcols aggs )
        ~ > at 0 {
            = at - at 1
            ( bind_post ex . ( vec_at [Ex] ex ( vec_at [i] left at ) ) b sc gcols aggs )
        }
        ^
    } {}
    ( bind_post ex a sc gcols aggs )
    ( bind_post ex b sc gcols aggs )
    ( bind_post ex c sc gcols aggs )
    : ( Vec i ) items ( vec_clone [i] . ( vec_at [Ex] ex e ) list )
    ~ it items { ( bind_post ex it sc gcols aggs ) }
}

// ── operators ──────────────────────────────────────────────────────────

% Op [T] {
    @ next inout T self → ?( Vec Value )
}

// Rows are handed out of a batch from its end: fill it reversed.
@ __push_reversed inout ( Vec ( Vec Value ) ) buf inout ( Vec ( Vec Value ) ) rows → v {
    ~ T {
        ?? ( vec_pop [( Vec Value )] rows ) { T r → { ( vec_push [( Vec Value )] buf r ) } F → { break } }
    }
}

// `col op lit`, the column by its position in a row of one table.
: Cmp {
    i col
    i op
    Value lit
}

@ __all_hold ( Vec Cmp ) conds ( Vec Value ) row → b {
    ~ c conds { ? ! ( val_true ( __compare . c op ( vec_at [Value] row . c col ) . c lit ) ) { ^ F } {} }
    ^ T
}

@ __conds_copy ( Vec Cmp ) conds → ( Vec Cmp ) { ^ ( vec_clone_with [Cmp] conds \ Cmp c → Cmp { ^ ( mem_dup c ) } ) }

// A page's rows for which `conds` hold.
: Scan {
    PageRows r
    ( Vec i ) types  // of the columns, with a minus where nobody asks (__wanted)
    ( Vec i ) first  // the same of the columns in `conds` alone, where others are texts
    ( Vec Cmp ) conds
}

// The types of the columns that `conds` ask, the others with a minus: a row they
// refuse is not worth the copy of its texts. Empty where there are none to save.
@ __asked_first ( Vec i ) types ( Vec Cmp ) conds → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    ? == 0 ( vec_len [Cmp] conds ) { ^ out } {}
    ~ t types { ( vec_push [i] out ? > t 0 - 0 t t ) }
    ~ c conds { ( vec_put [i] out . c col ( vec_at [i] types . c col ) ) }
    : ~ b saves F
    : ~ i k 0
    ~ < k ( vec_len [i] types ) {
        = saves | saves & == ( vec_at [i] types k ) TY_TEXT < ( vec_at [i] out k ) 0
        = k + k 1
    }
    ? ! saves { ( vec_clear [i] out ) } {}
    ^ out
}

@ __scan_new PageRows r ( Vec i ) types ( Vec Cmp ) conds → Scan { ^ @ Scan { r types ( __asked_first types conds ) conds } }

// Go to the page `pid`; the one after it comes back.
@ __scan_go inout Scan s i pid → i { ^ ( rows_go . s r pid ) }

// The next row, into `s.r.row`; F at the end of the page.
@ __scan_next inout Scan s → b {
    ~ ( rows_step . s r ) {
        : b apart > ( vec_len [i] . s first ) 0
        ? apart { ( rows_read . s r . s first ) } { ( rows_read . s r . s types ) }
        ? ( __all_hold . s conds . . s r row ) {
            ? apart { ( rows_read . s r . s types ) } {}
            ^ T
        } {}
    }
    ^ F
}

// The row `s.r.row`, for who keeps it.
@ __scan_take inout Scan s → ( Vec Value ) { ^ ( rows_take . s r ) }

// The row at `tid`, into `s.r.row`; F when it is not to be had.
@ __scan_at inout Scan s i tid → b { ^ && ( rows_fetch . s r tid . s types ) ( __all_hold . s conds . . s r row ) }

: SeqScan {
    Scan s
    i next
}

% Op SeqScan {
    @ next inout SeqScan s → ?( Vec Value ) {
        ~ T {
            ? ( __scan_next . s s ) { ^ @ ?( Vec Value ) { T ( __scan_take . s s ) } } {}
            ? == . s next NO_PAGE { ^ @ ?( Vec Value ) { F } } {}
            = . s next ( __scan_go . s s . s next )
        }
    }
}

: IndexScan {
    Store st
    Scan s
    Index ix
    ( Vec u ) lo
    ( Vec u ) hi
    BtCursor cur
    ( Vec u ) key
    b down  // from `hi` to `lo`
}

% Op IndexScan {
    @ next inout IndexScan s → ?( Vec Value ) {
        ~ ? . s down ( bt_cursor_prev . s st . s ix . s cur ( slice_from_vec [u] . s lo ) ( slice_from_vec [u] . s hi ) . s key )
        ( bt_cursor_next . s st . s ix . s cur ( slice_from_vec [u] . s lo ) ( slice_from_vec [u] . s hi ) . s key ) {
            ? ( __scan_at . s s ( key_tid ( slice_from_vec [u] . s key ) ) ) { ^ @ ?( Vec Value ) { T ( __scan_take . s s ) } } {}
        }
        ^ @ ?( Vec Value ) { F }
    }
}

// One empty row (a SELECT with no FROM).
: OneRow { b done }

% Op OneRow {
    @ next inout OneRow s → ?( Vec Value ) {
        ? . s done { ^ @ ?( Vec Value ) { F } } {}
        = . s done T
        ^ @ ?( Vec Value ) { T ( vec_new [Value] ) }
    }
}

: Filter {
    % Op src
    Exprs x
    i pred
}

% Op Filter {
    @ next inout Filter s → ?( Vec Value ) {
        ~ T {
            : ?( Vec Value ) r ( next . s src )
            ?? r {
                T row → { ? ( eval_true . s x . s pred row ) { ^ @ ?( Vec Value ) { T row } } {} }
                F → { ^ @ ?( Vec Value ) { F } }
            }
        }
    }
}

: Project {
    % Op src
    Exprs x
    ( Vec i ) items  // expression per output column; -1 - k: input column k
}

% Op Project {
    @ next inout Project s → ?( Vec Value ) {
        ?? ( next . s src ) {
            T row → {
                : ( Vec Value ) out ( vec_with_cap [Value] ( vec_len [i] . s items ) )
                ~ it . s items {
                    ? < it 0 { ( vec_push [Value] out ( val_clone ( vec_at [Value] row - -1 it ) ) ) } {
                        ( vec_push [Value] out ( eval . s x it row ) )
                    }
                }
                ^ @ ?( Vec Value ) { T out }
            }
            F → { ^ @ ?( Vec Value ) { F } }
        }
    }
}

: Limit {
    % Op src
    i limit  // -1: none
    i offset
    i seen
}

% Op Limit {
    @ next inout Limit s → ?( Vec Value ) {
        ~ < . s seen . s offset {
            ?? ( next . s src ) { T _ → { = . s seen + . s seen 1 } F → { ^ @ ?( Vec Value ) { F } } }
        }
        ? & >= . s limit 0 >= - . s seen . s offset . s limit { ^ @ ?( Vec Value ) { F } } {}
        ?? ( next . s src ) {
            T row → { = . s seen + . s seen 1 ^ @ ?( Vec Value ) { T row } }
            F → { ^ @ ?( Vec Value ) { F } }
        }
    }
}

// Every row of `src`.
@ drain inout %Op src → ( Vec ( Vec Value ) ) {
    : ( Vec ( Vec Value ) ) out ( vec_new [( Vec Value )] )
    ~ T {
        ?? ( next src ) { T r → { ( vec_push [( Vec Value )] out r ) } F → { break } }
    }
    ^ out
}

: Sort {
    % Op src
    Exprs x
    ( Vec OrderItem ) keys
    i keep  // no more than so many rows, the first ones, are asked for; -1: all
    ( Vec ( Vec Value ) ) out
    i width  // the cells of a row
    b loaded
}

// Two rows by the keys behind their first `width` cells. Rows that are alike
// keep one order, whatever is kept of them, so that one LIMIT goes on where
// another ended: the order they came in, or, when the last key goes down, the
// other way round. An index has them so, too (rows come from a table by their
// TID, and an entry ends with it).
@ __row_order ( Vec Value ) a ( Vec Value ) b i width ( Vec b ) desc → i {
    : ~ i k 0
    ~ < k ( vec_len [b] desc ) {
        : i c ( val_order ( vec_at [Value] a + width k ) ( vec_at [Value] b + width k ) )
        ? != c 0 { ^ ? ( vec_at [b] desc k ) - 0 c c } {}
        = k + k 1
    }
    : i c ( val_order ( vec_at [Value] a + width k ) ( vec_at [Value] b + width k ) )
    ^ ? ( vec_at [b] desc - k 1 ) - 0 c c
}

% Op Sort {
    @ next inout Sort s → ?( Vec Value ) {
        ? ! . s loaded { ( __sort_load s ) } {}
        ?? ( vec_pop [( Vec Value )] . s out ) {
            T r → {
                ( vec_truncate [Value] r . s width )
                ^ @ ?( Vec Value ) { T r }
            }
            F → { ^ @ ?( Vec Value ) { F } }
        }
    }
}

// Every row of the source, sorted; with `keep`, the first ones of them, and
// never more than twice as many and some at once.
@ __sort_load inout Sort s → v {
    = . s loaded T
    : ( Vec b ) desc ( vec_new [b] )
    ~ o . s keys { ( vec_push [b] desc . o desc ) }
    : ( Vec ( Vec Value ) ) rows ( vec_new [( Vec Value )] )
    : i keep . s keep
    // Once there are `keep` rows in order, one that comes behind the last of them
    // is none of the first.
    : ~ b full F
    : ~ i came 0
    ~ T {
        : ( Vec Value ) r ?? ( next . s src ) { T x → x F → { break } }
        = . s width ( vec_len [Value] r )
        = came + came 1
        ? ! & full ( __behind s r ( vec_at [( Vec Value )] rows - keep 1 ) ) {
            ~ o . s keys {
                : Value v ( eval . s x . o e r )
                ( vec_push [Value] r v )
            }
            ( vec_push [Value] r @ Value { VInt came } )
            ( vec_push [( Vec Value )] rows r )
            ? & >= keep 0 == ( vec_len [( Vec Value )] rows ) + * 2 keep 64 {
                ( __sort_rows rows . s width desc )
                ( vec_truncate [( Vec Value )] rows keep )
                = full T
            } {}
        } {}
    }
    ( __sort_rows rows . s width desc )
    ? & >= keep 0 > ( vec_len [( Vec Value )] rows ) keep { ( vec_truncate [( Vec Value )] rows keep ) } {}
    // Handed out from the end: reversed.
    ~ T { ?? ( vec_pop [( Vec Value )] rows ) { T r → { ( vec_push [( Vec Value )] . s out r ) } F → { break } } }
}

@ __sort_rows ( Vec ( Vec Value ) ) rows i width ( Vec b ) desc → v {
    ( sort_by [( Vec Value )] rows \ ( Vec Value ) a ( Vec Value ) b → i { ^ ( __row_order a b width desc ) } )
}

// Does the row `r`, which has no keys yet, come behind `last`, which has and came
// before it?
@ __behind Sort s ( Vec Value ) r ( Vec Value ) last → b {
    : ~ i k 0
    : ~ b down F
    ~ o . s keys {
        : Value v ( eval . s x . o e r )
        : i c ( val_order v ( vec_at [Value] last + . s width k ) )
        ? != c 0 { ^ == . o desc < c 0 } {}
        = down . o desc
        = k + k 1
    }
    ^ ! down
}

// ── grouping ───────────────────────────────────────────────────────────

// Rows by a key — the first `nkeys` values of each — in a hash table
// (chained through `next`).
: GroupMap {
    ( Vec ( Vec Value ) ) rows
    ( Vec i ) heads
    ( Vec i ) chain
    i nkeys
}

@ gmap_new i nkeys → GroupMap {
    : ( Vec i ) heads ( vec_new [i] )
    : ~ i k 0
    ~ < k 256 { ( vec_push [i] heads -1 ) = k + k 1 }
    ^ @ GroupMap { ( vec_new [( Vec Value )] ) heads ( vec_new [i] ) nkeys }
}

@ __key_hash_of ( Vec Value ) key i n → i {
    : ~ i h 0
    : ~ i k 0
    ~ < k n { = h ^^ * h 1099511628211 ( val_hash ( vec_at [Value] key k ) ) = k + k 1 }
    ^ h
}

@ __same_key ( Vec Value ) a ( Vec Value ) b i n → b {
    : ~ i k 0
    ~ < k n { ? != ( val_order ( vec_at [Value] a k ) ( vec_at [Value] b k ) ) 0 { ^ F } {} = k + k 1 }
    ^ T
}

@ __gmap_grow inout GroupMap m → v {
    : i cap * ( vec_len [i] . m heads ) 2
    ( vec_clear [i] . m heads )
    : ~ i k 0
    ~ < k cap { ( vec_push [i] . m heads -1 ) = k + k 1 }
    = k 0
    ~ < k ( vec_len [( Vec Value )] . m rows ) {
        : i b & ( __key_hash_of ( vec_at [( Vec Value )] . m rows k ) . m nkeys ) - cap 1
        ( vec_put [i] . m chain k ( vec_at [i] . m heads b ) )
        ( vec_put [i] . m heads b k )
        = k + k 1
    }
}

// The row of `key`'s group: found, or made from `fresh` (key and initial
// state).
@ gmap_slot inout GroupMap m ( Vec Value ) key ( @ ( Vec Value ) ) fresh → i {
    : i n . m nkeys
    : i h ( __key_hash_of key n )
    : ~ i k ( vec_at [i] . m heads & h - ( vec_len [i] . m heads ) 1 )
    ~ >= k 0 {
        ? ( __same_key ( vec_at [( Vec Value )] . m rows k ) key n ) { ^ k } {}
        = k ( vec_at [i] . m chain k )
    }
    ? > * ( vec_len [( Vec Value )] . m rows ) 2 ( vec_len [i] . m heads ) { ( __gmap_grow m ) } {}
    : i idx ( vec_len [( Vec Value )] . m rows )
    ( vec_push [( Vec Value )] . m rows ( fresh ) )
    : i b & h - ( vec_len [i] . m heads ) 1
    ( vec_push [i] . m chain ( vec_at [i] . m heads b ) )
    ( vec_put [i] . m heads b idx )
    ^ idx
}

// What an aggregation computes: the GROUP BY expressions, and per aggregate what
// AggState keeps.
: AggSpec {
    Exprs x
    ( Vec i ) group
    ( Vec i ) aggs
}

// The aggregates so far, that of group `g` and number `k` at g * aggregates + k:
// numbers in arrays of numbers. INTs are added in 128 bits: whether their sum fits
// is a question of the sum, not of the way there, which is another one each time
// that threads share the work.
: AggState {
    ( Vec i ) count  // of the values that are not NULL
    ( Vec i ) lo  // the sum of the INTs among them, its lower half…
    ( Vec i ) hi  // …and its upper one
    ( Vec i ) reals  // how many REALs there were
    ( Vec f ) real  // …and their sum
    ( Vec Value ) most  // for MIN and MAX
}

@ __state_new → AggState { ^ @ AggState { ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [f] ) ( vec_new [Value] ) } }

// Room for `n` aggregates.
@ __state_grow inout AggState st i n → v {
    ~ < ( vec_len [i] . st count ) n {
        ( vec_push [i] . st count 0 )
        ( vec_push [i] . st lo 0 )
        ( vec_push [i] . st hi 0 )
        ( vec_push [i] . st reals 0 )
        ( vec_push [f] . st real 0.0 )
        ( vec_push [Value] . st most @ Value { VNull } )
    }
}

// Add an INT of 128 bits.
@ __state_int inout AggState st i at i lo i hi → v {
    : i x ( vec_at [i] . st lo at )
    : i sum + x lo
    ( vec_put [i] . st lo at sum )
    // (Of small numbers the upper half stays as it is.)
    : i more + hi ? < # u64 sum # u64 x 1 0
    ? != more 0 { ( vec_put [i] . st hi at + ( vec_at [i] . st hi at ) more ) } {}
}

@ __state_most inout AggState st i at i op Value v → v {
    : Value acc ( vec_at [Value] . st most at )
    ? ! ( val_is_null acc ) {
        : i c ( val_cmp v acc )
        ? == c -2 { ( __fails `MIN / MAX over values that do not compare` ) } {}
        ? != c ? == op AG_MIN -1 1 { ^ } {}
    } {}
    ( vec_put [Value] . st most at ( val_clone v ) )
}

// One value more for the aggregate `op` at `at`.
@ __state_add inout AggState st i at i op Value v → v {
    ? ( val_is_null v ) { ^ } {}
    ( vec_put [i] . st count at + ( vec_at [i] . st count at ) 1 )
    ? == op AG_COUNT { ^ } {}
    ? | == op AG_MIN == op AG_MAX { ( __state_most st at op v ) ^ } {}
    ?? v {
        VInt x → { ( __state_int st at x >> x 63 ) }
        VReal x → {
            ( vec_put [i] . st reals at + ( vec_at [i] . st reals at ) 1 )
            ( vec_put [f] . st real at + ( vec_at [f] . st real at ) x )
        }
        _ → { ( __fails `arithmetic on a value that is not a number` ) }
    }
}

// The sum as a REAL.
@ __state_real AggState st i at → f {
    : i lo ( vec_at [i] . st lo at )
    : i hi ( vec_at [i] . st hi at )
    : f ints ? == hi >> lo 63 # f lo + * # f hi 18446744073709551616.0 # f # u64 lo
    : f r ? == 0 ( vec_at [i] . st reals at ) ints + ( vec_at [f] . st real at ) ints
    ? ( float_is_nan r ) { ( __fails `the result is not a number` ) } {}
    ^ r
}

// The aggregate's value.
@ __state_value AggState st i at i op → Value {
    : i n ( vec_at [i] . st count at )
    ? == op AG_COUNT { ^ @ Value { VInt n } } {}
    ? == n 0 { ^ @ Value { VNull } } {}
    ? | == op AG_MIN == op AG_MAX { ^ ( val_clone ( vec_at [Value] . st most at ) ) } {}
    ? == op AG_AVG { ^ ( real_value / ( __state_real st at ) # f n ) } {}
    ? != 0 ( vec_at [i] . st reals at ) { ^ ( real_value ( __state_real st at ) ) } {}
    : i lo ( vec_at [i] . st lo at )
    ? != ( vec_at [i] . st hi at ) >> lo 63 { ( __fails `integer out of range` ) } {}
    ^ @ Value { VInt lo }
}

// The groups and their aggregates.
: Aggregation {
    GroupMap m
    AggState st
    ( Vec Value ) key  // room for the values a row is grouped by
}

@ __agg_new AggSpec sp → Aggregation {
    : i ng ( vec_len [i] . sp group )
    ^ @ Aggregation { ( gmap_new ng ) ( __state_new ) ( nulls ng ) }
}

// The group of `key`, the first values of a row: found, or a new one.
@ __agg_group AggSpec sp inout Aggregation ag ( Vec Value ) key → i {
    : i ng ( vec_len [i] . sp group )
    : i g ( gmap_slot . ag m key \ → ( Vec Value ) { ^ ( __key_prefix_of key ng ) } )
    ( __state_grow . ag st * + g 1 ( vec_len [i] . sp aggs ) )
    ^ g
}

// Fold a worker's groups into `ag`.
@ __agg_merge AggSpec sp inout Aggregation ag Aggregation part → v {
    : i n ( vec_len [i] . sp aggs )
    : ~ i from 0
    ~ < from ( vec_len [( Vec Value )] . . part m rows ) {
        : i g ( __agg_group sp ag ( vec_at [( Vec Value )] . . part m rows from ) )
        : ~ i k 0
        ~ < k n {
            : i to + * g n k
            : i at + * from n k
            : i op . ( ex_at . sp x ( vec_at [i] . sp aggs k ) ) op
            ( vec_put [i] . . ag st count to + ( vec_at [i] . . ag st count to ) ( vec_at [i] . . part st count at ) )
            ( __state_int . ag st to ( vec_at [i] . . part st lo at ) ( vec_at [i] . . part st hi at ) )
            ( vec_put [i] . . ag st reals to + ( vec_at [i] . . ag st reals to ) ( vec_at [i] . . part st reals at ) )
            ( vec_put [f] . . ag st real to + ( vec_at [f] . . ag st real to ) ( vec_at [f] . . part st real at ) )
            : Value most ( vec_at [Value] . . part st most at )
            ? ! ( val_is_null most ) { ( __state_most . ag st to op most ) } {}
            = k + k 1
        }
        = from + from 1
    }
}

// Fold `row` into its group.
@ __agg_add AggSpec sp inout Aggregation ag ( Vec Value ) row → v {
    : i ng ( vec_len [i] . sp group )
    : i n ( vec_len [i] . sp aggs )
    : ~ i g 0
    // (Without a GROUP BY all rows are one group.)
    ? | > ng 0 == 0 ( vec_len [( Vec Value )] . . ag m rows ) {
        : ~ i k 0
        ~ < k ng { ( vec_put [Value] . ag key k ( eval . sp x ( vec_at [i] . sp group k ) row ) ) = k + k 1 }
        : ( Vec Value ) key ( mem_replace [( Vec Value )] . ag key ( vec_new [Value] ) )
        = g ( __agg_group sp ag key )
        = . ag key key
    } {}
    : ~ i k 0
    ~ < k n {
        : Ex a ( ex_at . sp x ( vec_at [i] . sp aggs k ) )
        : i at + * g n k
        ? < . a a 0 { ( vec_put [i] . . ag st count at + ( vec_at [i] . . ag st count at ) 1 ) } {
            : Ex arg ( ex_at . sp x . a a )
            // (A column's value is looked at where it is.)
            ? == . arg kind EX_COL { ( __state_add . ag st at . a op ( vec_at [Value] row . arg col ) ) } { ( __state_add . ag st at . a op ( eval . sp x . a a row ) ) }
        }
        = k + k 1
    }
}

// The output rows, the first group last: its key, then each aggregate's value. (A
// query without GROUP BY over no rows still has its one row.)
@ __agg_output AggSpec sp inout Aggregation ag → ( Vec ( Vec Value ) ) {
    : i ng ( vec_len [i] . sp group )
    : i n ( vec_len [i] . sp aggs )
    ? & == 0 ng == 0 ( vec_len [( Vec Value )] . . ag m rows ) { : i _g ( __agg_group sp ag ( vec_new [Value] ) ) } {}
    : ~ i g ( vec_len [( Vec Value )] . . ag m rows )
    : ( Vec ( Vec Value ) ) out ( vec_with_cap [( Vec Value )] g )
    ~ > g 0 {
        = g - g 1
        : ( Vec Value ) row ( __key_prefix_of ( vec_at [( Vec Value )] . . ag m rows g ) ng )
        : ~ i k 0
        ~ < k n {
            ( vec_push [Value] row ( __state_value . ag st + * g n k . ( ex_at . sp x ( vec_at [i] . sp aggs k ) ) op ) )
            = k + k 1
        }
        ( vec_push [( Vec Value )] out row )
    }
    ^ out
}

: HashAgg {
    % Op src
    AggSpec sp
    ( Vec ( Vec Value ) ) out
    b loaded
}

% Op HashAgg {
    @ next inout HashAgg s → ?( Vec Value ) {
        ? ! . s loaded {
            = . s loaded T
            : ~ Aggregation ag ( __agg_new . s sp )
            ~ T {
                ?? ( next . s src ) { T row → { ( __agg_add . s sp ag row ) } F → { break } }
            }
            = . s out ( __agg_output . s sp ag )
        } {}
        ?? ( vec_pop [( Vec Value )] . s out ) { T r → { ^ @ ?( Vec Value ) { T r } } F → { ^ @ ?( Vec Value ) { F } } }
    }
}

// What the worker `nr` found.
: AggPart {
    i nr
    Aggregation ag
}

// The same aggregation over a table's pages dealt out to threads, at most `workers`
// of them (__workers_for): each scans every n-th page under the statement's snapshot,
// keeps the rows WHERE (`pred`, -1 none) keeps, and aggregates them by itself; what
// they have is put together when all are done. What a row makes fail (`1 / a` where a
// is 0) fails the statement and not the process: no `recover` of the session's is
// around another thread, so each has its own, and the message goes to the statement's.
: ParAgg {
    Store st
    TxnMgr tm
    Snapshot snap
    Table t
    ( Vec i ) types  // as Scan's
    i width
    ( Vec Cmp ) conds
    i pred
    AggSpec sp
    i workers
    ( Vec ( Vec Value ) ) out
    b loaded
}

@ __par_worker inout Scan s i pred AggSpec sp ( Vec i ) pages i me i n → Aggregation {
    : ~ Aggregation ag ( __agg_new sp )
    : ~ i k me
    ~ < k ( vec_len [i] pages ) {
        : i _nx ( rows_go . s r ( vec_at [i] pages k ) )
        ~ ( __scan_next s ) {
            ? || < pred 0 ( eval_true . sp x pred . . s r row ) { ( __agg_add sp ag . . s r row ) } {}
        }
        = k + k n
    }
    ^ ag
}

// How many pages are worth a thread. To start one and wait for it takes a few hundred
// microseconds, and a page of rows 5 to 15: measured, one thread was the fastest up
// to 100 pages, and four from 200 on.
: i PAGES_A_WORKER 64

@ __workers_for i pages i most → i { : i n / pages PAGES_A_WORKER ^ ? < n 1 1 ? < n most n most }

// How many pages the scan reads: the table's, `pages`, and those that the TEXTs it
// asks for take beside them, judged by the page in the middle.
@ __pages_read ParAgg s ( Vec i ) pages → i {
    : i n ( vec_len [i] pages )
    : ~ b texts F
    ~ t . s types { ? == t TY_TEXT { = texts T } {} }
    ? || ! texts == n 0 { ^ n } {}
    ^ + n * n ( ovf_behind . s st ( vec_at [i] pages / n 2 ) . s width . s types )
}

% Op ParAgg {
    @ next inout ParAgg s → ?( Vec Value ) {
        ? ! . s loaded {
            = . s loaded T
            : ( Vec i ) pages ( tbl_pages . s st . s t )
            : i n ( __workers_for ( __pages_read s pages ) ? < ( vec_len [i] pages ) . s workers ( vec_len [i] pages ) . s workers )
            ? == n 1 {
                // (A thread more would cost what some hundred rows do.)
                : ~ Scan scan ( __scan_new ( page_rows_new . s st . s tm ( snap_copy . s snap ) ( no_horizon ) . s width ) ( vec_clone [i] . s types ) ( __conds_copy . s conds ) )
                : ~ Aggregation ag ( __par_worker scan . s pred . s sp pages 0 1 )
                = . s out ( __agg_output . s sp ag )
                ^ ?? ( vec_pop [( Vec Value )] . s out ) { T r → @ ?( Vec Value ) { T r } F → @ ?( Vec Value ) { F } }
            } {}
            : ( Locked ( Vec AggPart ) ) parts ( locked_new [( Vec AggPart )] ( vec_new [AggPart] ) )
            : ( Locked ( Vec String ) ) failed ( locked_new [( Vec String )] ( vec_new [String] ) )
            : ( Vec Thread ) ts ( vec_new [Thread] )
            : ~ i w 0
            ~ < w n {
                : i me w
                : Store st . s st
                : TxnMgr tm . s tm
                : Snapshot snap ( snap_copy . s snap )
                : AggSpec sp @ AggSpec { ( Exprs_share . . s sp x ) ( vec_clone [i] . . s sp group ) ( vec_clone [i] . . s sp aggs ) }
                : i pred . s pred
                : ( Vec i ) pg ( vec_clone [i] pages )
                : ( Vec i ) types ( vec_clone [i] . s types )
                : i width . s width
                : ( Vec Cmp ) conds ( __conds_copy . s conds )
                : !Thread ThreadErr r ( thread_spawn \ → v {
                    : !v PanicInfo pr ( recover \ → v {
                        : ~ Scan scan ( __scan_new ( page_rows_new st tm ( snap_copy snap ) ( no_horizon ) width ) ( vec_clone [i] types ) ( __conds_copy conds ) )
                        : Aggregation ag ( __par_worker scan pred sp pg me n )
                        ( locked_update [( Vec AggPart )] parts \ inout ( Vec AggPart ) ps → v { ( vec_push [AggPart] ps @ AggPart { me ag } ) } )
                    } )
                    ?? pr {
                        T _ → {}
                        F p → { ( locked_update [( Vec String )] failed \ inout ( Vec String ) fs → v { ( vec_push [String] fs ( string_clone . p msg ) ) } ) }
                    }
                } )
                ?? r { T h → { ( vec_push [Thread] ts h ) } F _ → { ( __fails `cannot start a scan thread` ) } }
                = w + w 1
            }
            ~ h ts { ( thread_join h ) }
            : ( Vec String ) why ( locked_take [( Vec String )] failed )
            ? > ( vec_len [String] why ) 0 { ( panic_with ( string_clone ( vec_at [String] why 0 ) ) ) } {}
            : ( Vec AggPart ) got ( locked_take [( Vec AggPart )] parts )
            ? != ( vec_len [AggPart] got ) n { ( __fails `a scan thread failed` ) } {}
            // In the order of the workers, not the one they came to an end in: the
            // groups then come in one order each time, and REALs are added in one.
            ( sort_by [AggPart] got \ AggPart a AggPart b → i { ^ - . a nr . b nr } )
            : ~ Aggregation all ( __agg_new . s sp )
            ~ part got { ( __agg_merge . s sp all . part ag ) }
            = . s out ( __agg_output . s sp all )
        } {}
        ?? ( vec_pop [( Vec Value )] . s out ) { T r → { ^ @ ?( Vec Value ) { T r } } F → { ^ @ ?( Vec Value ) { F } } }
    }
}

@ __key_prefix_of ( Vec Value ) row i n → ( Vec Value ) {
    : ( Vec Value ) out ( vec_with_cap [Value] n )
    : ~ i k 0
    ~ < k n { ( vec_push [Value] out ( val_clone ( vec_at [Value] row k ) ) ) = k + k 1 }
    ^ out
}

: Distinct {
    % Op src
    GroupMap seen
}

% Op Distinct {
    @ next inout Distinct s → ?( Vec Value ) {
        ~ T {
            ?? ( next . s src ) {
                T row → {
                    : i before ( vec_len [( Vec Value )] . . s seen rows )
                    : i g ( gmap_slot . s seen row \ → ( Vec Value ) { ^ ( vec_clone_with [Value] row \ Value v → Value { ^ ( val_clone v ) } ) } )
                    ? == g before { ^ @ ?( Vec Value ) { T row } } {}
                }
                F → { ^ @ ?( Vec Value ) { F } }
            }
        }
    }
}

// ── joins ──────────────────────────────────────────────────────────────

// Left rows joined to the right rows `on` holds for — the right side read
// once, into memory.
: NestLoop {
    % Op left
    ( Vec ( Vec Value ) ) right
    Exprs x
    i on
    ( Vec ( Vec Value ) ) out
}

@ __concat ( Vec Value ) a ( Vec Value ) b → ( Vec Value ) {
    : ( Vec Value ) r ( vec_with_cap [Value] + ( vec_len [Value] a ) ( vec_len [Value] b ) )
    ~ cell a { ( vec_push [Value] r ( val_clone cell ) ) }
    ~ cell b { ( vec_push [Value] r ( val_clone cell ) ) }
    ^ r
}

% Op NestLoop {
    @ next inout NestLoop s → ?( Vec Value ) {
        ~ T {
            ?? ( vec_pop [( Vec Value )] . s out ) { T r → { ^ @ ?( Vec Value ) { T r } } F → {} }
            ?? ( next . s left ) {
                T l → {
                    : ~ ( Vec ( Vec Value ) ) hits ( vec_new [( Vec Value )] )
                    ~ r . s right {
                        : ( Vec Value ) j ( __concat l r )
                        ? ( eval_true . s x . s on j ) { ( vec_push [( Vec Value )] hits j ) } {}
                    }
                    ( __push_reversed . s out hits )
                }
                F → { ^ @ ?( Vec Value ) { F } }
            }
        }
    }
}

// An equality join: the right rows in a hash table by their join column,
// each left row probing it with its own.
: HashJoin {
    % Op left
    GroupMap right  // key: the right join value; then the right row
    ( Vec ( Vec Value ) ) rrows
    ( Vec i ) heads
    i lcol
    Exprs x
    i on
    ( Vec ( Vec Value ) ) out
}

% Op HashJoin {
    @ next inout HashJoin s → ?( Vec Value ) {
        ~ T {
            ?? ( vec_pop [( Vec Value )] . s out ) { T r → { ^ @ ?( Vec Value ) { T r } } F → {} }
            ?? ( next . s left ) {
                T l → {
                    : Value key ( val_clone ( vec_at [Value] l . s lcol ) )
                    ? ( val_is_null key ) { continue } {}
                    : ~ ( Vec ( Vec Value ) ) hits ( vec_new [( Vec Value )] )
                    : ( Vec Value ) probe ( vec_new [Value] )
                    ( vec_push [Value] probe key )
                    : i h ( __key_hash_of probe 1 )
                    : ~ i k ( vec_at [i] . . s right heads & h - ( vec_len [i] . . s right heads ) 1 )
                    ~ >= k 0 {
                        : ( Vec Value ) kr ( vec_at [( Vec Value )] . . s right rows k )
                        ? == ( val_order ( vec_at [Value] kr 0 ) ( vec_at [Value] probe 0 ) ) 0 {
                            : ( Vec Value ) j ( __concat l ( vec_at [( Vec Value )] . s rrows ( __as_i ( vec_at [Value] kr 1 ) ) ) )
                            ? ( eval_true . s x . s on j ) { ( vec_push [( Vec Value )] hits j ) } {}
                        } {}
                        = k ( vec_at [i] . . s right chain k )
                    }
                    ( __push_reversed . s out hits )
                }
                F → { ^ @ ?( Vec Value ) { F } }
            }
        }
    }
}

// The same equality with few rows on the left: each looks its own up in an index
// of the right table.
: IndexJoin {
    % Op left
    Store st
    Scan s
    Index ix
    i lcol
    Exprs x
    i on
    ( Vec ( Vec Value ) ) out
}

% Op IndexJoin {
    @ next inout IndexJoin s → ?( Vec Value ) {
        ~ T {
            ?? ( vec_pop [( Vec Value )] . s out ) { T r → { ^ @ ?( Vec Value ) { T r } } F → {} }
            : ( Vec Value ) l ?? ( next . s left ) { T x → x F → { ^ @ ?( Vec Value ) { F } } }
            ? ( val_is_null ( vec_at [Value] l . s lcol ) ) { continue } {}
            : ( Vec u ) pre ( vec_new [u] )
            ( key_put pre ( vec_at [Value] l . s lcol ) ( vec_at [i] . ( arc_get [IndexImpl] . . s ix a ) types 0 ) )
            : ( Vec u ) lo ( key_lo ( slice_from_vec [u] pre ) )
            : ( Vec u ) hi ( key_hi ( slice_from_vec [u] pre ) )
            : ~ ( Vec ( Vec Value ) ) hits ( vec_new [( Vec Value )] )
            : ~ BtCursor cur ( bt_cursor )
            : ~ ( Vec u ) key ( vec_new [u] )
            ~ ( bt_cursor_next . s st . s ix cur ( slice_from_vec [u] lo ) ( slice_from_vec [u] hi ) key ) {
                ? ( __scan_at . s s ( key_tid ( slice_from_vec [u] key ) ) ) {
                    : ( Vec Value ) j ( __concat l . . . s s r row )
                    ? ( eval_true . s x . s on j ) { ( vec_push [( Vec Value )] hits j ) } {}
                } {}
            }
            ( __push_reversed . s out hits )
        }
    }
}

// Rows that were read ahead, and then the rest of `src`.
: Ahead {
    ( Vec ( Vec Value ) ) rows  // the next one last
    % Op src
}

% Op Ahead {
    @ next inout Ahead s → ?( Vec Value ) {
        ?? ( vec_pop [( Vec Value )] . s rows ) { T r → { ^ @ ?( Vec Value ) { T r } } F → {} }
        ^ ( next . s src )
    }
}

// So many rows at the most are looked up one by one.
: i LOOKUP_MOST 256

// An index of `m` that begins with column `col`, whose values are of the type
// `ty`; -1: none. (REAL has two zeros that are equal and not the same key.)
@ __lookup_index TableMeta m i col i ty → i {
    : ~ i k 0
    ~ < k ( vec_len [IndexDef] . m indexes ) {
        : IndexDef idef ( vec_at [IndexDef] . m indexes k )
        : IndexImpl ixi ( arc_get [IndexImpl] . . idef ix a )
        ? & & == ( vec_at [i] . ixi cols 0 ) col == ( vec_at [i] . ixi types 0 ) ty != ty TY_REAL { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// Do the conditions on table `m` alone find LOOKUP_MOST rows or fewer in an index?
@ __few_of Db d Txn x TableMeta m ( Vec Ex ) ex i where_e i at → b {
    : Access acc ( __pick_access m ex where_e at )
    ? < . acc index 0 { ^ F } {}
    : IndexDef idef ( vec_at [IndexDef] . m indexes . acc index )
    ^ <= ( __entries ( db_store d ) . idef ix ( slice_from_vec [u] . acc lo ) ( slice_from_vec [u] . acc hi ) LOOKUP_MOST ) LOOKUP_MOST
}

// How many entries an index has from `lo` to `hi`; from `most` + 1 on they are
// not counted.
@ __entries Store st Index ix ( Slice u ) lo ( Slice u ) hi i most → i {
    : ~ i n 0
    : ~ BtCursor c ( bt_cursor )
    : ~ ( Vec u ) key ( vec_new [u] )
    ~ && <= n most ( bt_cursor_next st ix c lo hi key ) { = n + n 1 }
    ^ n
}

// A row found by an index costs about what one costs that is read with its page
// and put into a hash table; a page has this many at the least, unless they are
// long ones.
: i PAGE_ROWS 32

// Do the rows `few` find so few partners in the index `ri` of `m` by their column
// `lcol` that looking them up is less work than reading all of the table?
@ __worth_looking Db d TableMeta m i ri ( Vec ( Vec Value ) ) few i lcol → b {
    : IndexDef idef ( vec_at [IndexDef] . m indexes ri )
    : IndexImpl ixi ( arc_get [IndexImpl] . . idef ix a )
    ? & . ixi unique == ( vec_len [i] . ixi cols ) 1 { ^ T } {}
    : ~ i most * 4 LOOKUP_MOST
    : ~ b counted F  // the table's pages
    : ~ i n 0
    : ~ i k 0
    ~ < k ( vec_len [( Vec Value )] few ) {
        : Value v ( vec_at [Value] ( vec_at [( Vec Value )] few k ) lcol )
        ? ! ( val_is_null v ) {
            : ( Vec u ) pre ( vec_new [u] )
            ( key_put pre v ( vec_at [i] . ixi types 0 ) )
            : ( Vec u ) lo ( key_lo ( slice_from_vec [u] pre ) )
            : ( Vec u ) hi ( key_hi ( slice_from_vec [u] pre ) )
            : i had n
            = n + had ( __entries ( db_store d ) . idef ix ( slice_from_vec [u] lo ) ( slice_from_vec [u] hi ) - most had )
            ? & > n most ! counted {
                // (Only now: the pages have to be gone through to be counted.)
                = counted T
                : i all * PAGE_ROWS ( vec_len [i] ( tbl_pages ( db_store d ) . m t ) )
                ? > all most {
                    = most all
                    = n + had ( __entries ( db_store d ) . idef ix ( slice_from_vec [u] lo ) ( slice_from_vec [u] hi ) - most had )
                } {}
            } {}
            ? > n most { ^ F } {}
        } {}
        = k + k 1
    }
    ^ T
}

// The right side's rows indexed by column `rcol`: rows with the same key
// share a chain (entries are the key and the row's position).
@ __hash_build ( Vec ( Vec Value ) ) rows i rcol → GroupMap {
    : ~ GroupMap m ( gmap_new 1 )
    : ~ i k 0
    ~ < k ( vec_len [( Vec Value )] rows ) {
        : Value key ( vec_at [Value] ( vec_at [( Vec Value )] rows k ) rcol )
        ? ! ( val_is_null key ) {
            // Not deduplicated: every row its own entry (gmap_slot would
            // merge equal keys), chained by hand.
            : ( Vec Value ) e ( vec_new [Value] )
            ( vec_push [Value] e ( val_clone key ) )
            ( vec_push [Value] e @ Value { VInt k } )
            : i h ( __key_hash_of e 1 )
            ? > * ( vec_len [( Vec Value )] . m rows ) 2 ( vec_len [i] . m heads ) { ( __gmap_grow m ) } {}
            : i b & h - ( vec_len [i] . m heads ) 1
            : i idx ( vec_len [( Vec Value )] . m rows )
            ( vec_push [( Vec Value )] . m rows e )
            ( vec_push [i] . m chain ( vec_at [i] . m heads b ) )
            ( vec_put [i] . m heads b idx )
        } {}
        = k + k 1
    }
    ^ m
}

// ── plans ──────────────────────────────────────────────────────────────

// The conjuncts of a WHERE (its top-level ANDs).
@ __conjuncts ( Vec Ex ) ex i e inout ( Vec i ) out → v {
    ? < e 0 { ^ } {}
    : Ex n ( vec_at [Ex] ex e )
    ? & == . n kind EX_BIN == . n op OP_AND {
        ( __conjuncts ex . n a out )
        ( __conjuncts ex . n b out )
        ^
    } {}
    ( vec_push [i] out e )
}

// `col op const` (or `const op col`) on column `col` of the row: the
// constant's node, and the operator as if the column were on the left; -1
// when the conjunct is not of that shape.
: Pinned { i lit i op }

@ __flip i op → i { ^ ? == op OP_LT OP_GT ? == op OP_GT OP_LT ? == op OP_LE OP_GE ? == op OP_GE OP_LE op }

@ __pinned ( Vec Ex ) ex i e i col → Pinned {
    : Ex n ( vec_at [Ex] ex e )
    ? | != . n kind EX_BIN | < . n op OP_EQ > . n op OP_GE { ^ @ Pinned { -1 0 } } {}
    ? == . n op OP_NE { ^ @ Pinned { -1 0 } } {}
    : Ex l ( vec_at [Ex] ex . n a )
    : Ex r ( vec_at [Ex] ex . n b )
    ? & & == . l kind EX_COL == . l col col == . r kind EX_LIT { ^ @ Pinned { . n b . n op } } {}
    ? & & == . r kind EX_COL == . r col col == . l kind EX_LIT { ^ @ Pinned { . n a ( __flip . n op ) } } {}
    ^ @ Pinned { -1 0 }
}

// Can `v` go into a key of a column of type `ty`?
@ __keyable Value v i ty → b {
    : i vt ( val_type v )
    ? == vt 0 { ^ F } {}
    ? == vt ty { ^ T } {}
    // (An INT that a REAL is equal to: the key is the REAL's.)
    ^ && & == vt TY_INT == ty TY_REAL ?? v { VInt x → & <= x 9007199254740992 >= x -9007199254740992 _ → F }
}

// REAL has two zeros, equal and with keys one behind the other. No calculation
// gives the first one any more, but a table may hold it.
@ __is_zero Value v i ty → b { ^ & == ty TY_REAL == ( __as_f v ) 0.0 }

@ __less_zero → Value { ^ @ Value { VReal -0.0 } }

// An index and the range of its keys; index -1: none.
: Access {
    i index
    ( Vec u ) lo
    ( Vec u ) hi
    i eqcols
}

// `to` in the place of `bound`, when it is greater (`way` 1) or less (-1).
@ __bound inout ( Vec u ) bound ( Vec u ) to i way → v {
    : i c ( slice_bytes_cmp ( slice_from_vec [u] to ) ( slice_from_vec [u] bound ) )
    ? ? > way 0 > c 0 < c 0 {
        ( vec_clear [u] bound )
        ( vec_extend [u] bound ( vec_clone [u] to ) )
    } {}
}

// The index scan a WHERE allows on table `m`, whose columns begin at position
// `at` of the scope.
@ __pick_access TableMeta m ( Vec Ex ) ex i where_e i at → Access {
    : ~ ( Vec i ) cj ( vec_new [i] )
    ( __conjuncts ex where_e cj )
    : ~ Access best @ Access { -1 ( vec_new [u] ) ( vec_new [u] ) 0 }
    : ~ i score 0
    : ~ i k 0
    ~ < k ( vec_len [IndexDef] . m indexes ) {
        : IndexDef idef ( vec_at [IndexDef] . m indexes k )
        : IndexImpl ixi ( arc_get [IndexImpl] . . idef ix a )
        : ( Vec u ) pre ( vec_new [u] )
        : ~ i eq 0
        : ~ b more T
        ~ & more < eq ( vec_len [i] . ixi cols ) {
            : i col ( vec_at [i] . ixi cols eq )
            : ~ i found -1
            ~ c cj {
                : Pinned pn ( __pinned ex c + at col )
                ? & & < found 0 >= . pn lit 0 == . pn op OP_EQ {
                    : Value v . ( vec_at [Ex] ex . pn lit ) lit
                    : i ty ( vec_at [i] . ixi types eq )
                    ? && ( __keyable v ty ) ! ( __is_zero v ty ) { = found . pn lit } {}
                } {}
            }
            ? >= found 0 {
                ( key_put pre . ( vec_at [Ex] ex found ) lit ( vec_at [i] . ixi types eq ) )
                = eq + eq 1
            } { = more F }
        }
        : ~ ( Vec u ) lo ( key_lo ( slice_from_vec [u] pre ) )
        : ~ ( Vec u ) hi ( key_hi ( slice_from_vec [u] pre ) )
        : ~ i sc * eq 10
        // A range on the next column narrows it further.
        ? < eq ( vec_len [i] . ixi cols ) {
            : i col ( vec_at [i] . ixi cols eq )
            : i ty ( vec_at [i] . ixi types eq )
            : ( Vec u ) values ( vec_clone [u] pre )
            ( vec_push [u] values # u 1 )
            ~ c cj {
                : Pinned pn ( __pinned ex c + at col )
                ? >= . pn lit 0 {
                    : Value v . ( vec_at [Ex] ex . pn lit ) lit
                    : b zero ( __is_zero v ty )
                    : i op . pn op
                    ? && ( __keyable v ty ) | zero != op OP_EQ {
                        // (Both zeros, or neither.)
                        : ( Vec u ) first ( vec_clone [u] pre )
                        ( key_put first ? zero ( __less_zero ) v ty )
                        : ( Vec u ) kb ( vec_clone [u] pre )
                        ( key_put kb v ty )
                        // (Of two conditions, the narrower one.)
                        ? == op OP_GT { ( __bound lo ( key_hi ( slice_from_vec [u] kb ) ) 1 ) } {}
                        ? | == op OP_GE == op OP_EQ { ( __bound lo ( key_lo ( slice_from_vec [u] first ) ) 1 ) } {}
                        ? == op OP_LT { ( __bound hi ( key_lo ( slice_from_vec [u] first ) ) -1 ) } {}
                        ? | == op OP_LE == op OP_EQ { ( __bound hi ( key_hi ( slice_from_vec [u] kb ) ) -1 ) } {}
                        // NULLs, which come first, are in no range.
                        ( __bound lo values 1 )
                        = sc + sc 3
                    } {}
                } {}
            }
        } {}
        ? > sc score {
            = score sc
            = best @ Access { k lo hi eq }
        } {}
        = k + k 1
    }
    ^ best
}

// The types of the columns of `m`, one of the tables of the SELECT `st`, as a scan
// takes them: with a minus, that is, not read, where no name in the statement
// could be the column's. (A name with another table's before it counts as well.)
@ __wanted TableMeta m Stmt st → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    ~ c . m cols { ( vec_push [i] out - 0 . c ty ) }
    : ~ b all F
    ~ it . st items { ? < . it e 0 { = all T } {} }
    ? all { ^ ( vec_clone [i] . m types ) } {}
    ~ n . st ex {
        ? == . n kind EX_COL {
            : ~ i k 0
            ~ < k ( vec_len [ColDef] . m cols ) {
                ? ( string_eq . n name . ( vec_at [ColDef] . m cols k ) name ) { ( vec_put [i] out k ( vec_at [i] . m types k ) ) } {}
                = k + k 1
            }
        } {}
    }
    // (Behind the last one that is, a scan does not look.)
    : ~ i n ( vec_len [i] out )
    ~ && > n 0 < ( vec_at [i] out - n 1 ) 0 { = n - n 1 }
    ( vec_truncate [i] out n )
    ^ out
}

// The scan of table `m` a statement reads through.
@ __scan Db d Txn x TableMeta m Stmt st i at → %Op {
    : Access acc ( __pick_access m . st ex . st where_e at )
    ? >= . acc index 0 { ^ ( __index_scan d x m st acc at F ) } {}
    ^ ( dyn Op @ SeqScan { ( __scan_of d x m st at ) ( table_root . m t ) } )
}

// What `st` asks of table `m`, whose columns begin at `at` in its rows.
@ __scan_of Db d Txn x TableMeta m Stmt st i at → Scan {
    ^ ( __scan_new
    ( page_rows_new ( db_store d ) ( db_txnmgr d ) ( snap_copy . x snap ) ( no_horizon ) ( vec_len [ColDef] . m cols ) )
    ( __wanted m st )
    ( __side_conditions m . st ex . st where_e at ) )
}

@ __index_scan Db d Txn x TableMeta m Stmt st Access acc i at b down → %Op {
    : IndexDef idef ( vec_at [IndexDef] . m indexes . acc index )
    ^ ( dyn Op @ IndexScan {
        ( db_store d ) ( __scan_of d x m st at ) ( Index_share . idef ix )
        ( vec_clone [u] . acc lo ) ( vec_clone [u] . acc hi ) ( bt_cursor ) ( vec_new [u] ) down
    } )
}

@ __scan_name TableMeta m ( Vec Ex ) ex i where_e i at → String {
    : Access acc ( __pick_access m ex where_e at )
    ? >= . acc index 0 { ^ ( __index_scan_name m acc F ) } {}
    ^ ( string_concat ( string_from `Seq Scan on ` ) ( string_clone . m name ) )
}

@ __index_scan_name TableMeta m Access acc b down → String {
    : String out ( string_from ? down `Index Scan Backward using ` `Index Scan using ` )
    ( string_append out . ( vec_at [IndexDef] . m indexes . acc index ) name )
    ( string_push_str out ` on ` )
    ( string_append out . m name )
    ^ out
}

// The rows of a table in the order of ORDER BY, from an index.
: Ordered {
    b ok
    Access acc
    b down
}

// So many rows are fetched one by one through an index, each from its page,
// before the whole table read page by page is the better way.
: i ORDER_MOST 1000

// Is there one for `st`, a SELECT from the one table `m`, of whose rows `keep`
// are asked for (-1: all)? The scan that the WHERE picked may have the order.
// Without a WHERE any index may that is on the very columns: of rows that are
// alike it then has the same order as a sort (__row_order), and a sort is what a
// larger LIMIT gets.
@ __ordered TableMeta m Stmt st i keep → Ordered {
    : Ordered none @ Ordered { F @ Access { -1 ( vec_new [u] ) ( vec_new [u] ) 0 } F }
    : ( Vec i ) cols ( vec_new [i] )
    : ~ b down F
    ~ o . st order {
        : Ex n ( vec_at [Ex] . st ex . o e )
        ? | != . n kind EX_COL & > ( vec_len [i] cols ) 0 != down . o desc { ^ none } {}
        = down . o desc
        ( vec_push [i] cols . n col )
    }
    : Access acc ( __pick_access m . st ex . st where_e 0 )
    ? >= . acc index 0 {
        : IndexImpl ixi ( arc_get [IndexImpl] . . ( vec_at [IndexDef] . m indexes . acc index ) ix a )
        // (By a REAL and then another column: its two zeros would be two groups.)
        : ~ b zeros F
        : ~ i c . acc eqcols
        ~ < + c 1 + . acc eqcols ( vec_len [i] cols ) {
            ? < c ( vec_len [i] . ixi types ) { = zeros | zeros == ( vec_at [i] . ixi types c ) TY_REAL } {}
            = c + c 1
        }
        ^ ? & ! zeros ( __in_order . ixi cols . acc eqcols cols ) @ Ordered { T acc down } none
    } {}
    ? | >= . st where_e 0 | < keep 0 > keep ORDER_MOST { ^ none } {}
    : ~ i k 0
    ~ < k ( vec_len [IndexDef] . m indexes ) {
        : IndexImpl ixi ( arc_get [IndexImpl] . . ( vec_at [IndexDef] . m indexes k ) ix a )
        : ~ b fits & == ( vec_len [i] . ixi cols ) ( vec_len [i] cols ) ( __in_order . ixi cols 0 cols )
        // (REAL has two zeros that are equal and not the same key.)
        ~ ty . ixi types { = fits & fits != ty TY_REAL }
        ? fits {
            : ( Vec u ) all ( vec_new [u] )
            ^ @ Ordered { T @ Access { k ( key_lo ( slice_from_vec [u] all ) ) ( key_hi ( slice_from_vec [u] all ) ) 0 } down }
        } {}
        = k + k 1
    }
    ^ none
}

// Does an index on `have`, whose first `eq` columns have one value, go by the
// columns `want`?
@ __in_order ( Vec i ) have i eq ( Vec i ) want → b {
    : ~ i k 0
    ~ < k ( vec_len [i] want ) {
        ? | >= + eq k ( vec_len [i] have ) != ( vec_at [i] have + eq k ) ( vec_at [i] want k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// The conditions of a WHERE that compare a column of the table `m`, whose columns
// begin at position `at` of the scope, with a constant of its type: they hold for
// a row of the join when they do for this table's row, and none can fail. (A scan
// asks them before it hands a row on; the whole WHERE is asked after it.)
@ __side_conditions TableMeta m ( Vec Ex ) ex i where_e i at → ( Vec Cmp ) {
    : ~ ( Vec i ) cj ( vec_new [i] )
    ( __conjuncts ex where_e cj )
    : ( Vec Cmp ) out ( vec_new [Cmp] )
    ~ c cj {
        : ~ i col 0
        ~ < col ( vec_len [ColDef] . m cols ) {
            : Pinned pn ( __pinned ex c + at col )
            ? >= . pn lit 0 {
                : Value v . ( vec_at [Ex] ex . pn lit ) lit
                ? ( __keyable v . ( vec_at [ColDef] . m cols col ) ty ) { ( vec_push [Cmp] out @ Cmp { col . pn op ( val_clone v ) } ) } {}
            } {}
            = col + col 1
        }
    }
    ^ out
}

// The table a statement changes, locked against CREATE INDEX until `x` ends.
@ __writable_or_fail Db d Txn x String name → TableInfo {
    ^ ?? ( db_writable d x name ) { T t → t F → ( __table_or_fail d name ) }
}

@ __table_or_fail Db d String name → TableInfo {
    ^ ?? ( db_table d name ) {
        T t → t
        F → { ( __fail ( string_concat ( string_from `no such table: ` ) ( string_clone name ) ) ) ^ ( __table_or_fail d name ) }
    }
}

// How many threads an aggregation over a seq scan uses.
: ~ i g_par_workers 4

// ── results ────────────────────────────────────────────────────────────

: Result {
    ( Vec String ) cols
    ( Vec ( Vec Value ) ) rows
    i affected
    String tag  // what the statement did: SELECT 3, INSERT 2, BEGIN …
}

@ __result s tag i n → Result {
    : String t ( string_from tag )
    ? >= n 0 { ( string_push_char t 32 ) ( string_push_int t n ) } {}
    ^ @ Result { ( vec_new [String] ) ( vec_new [( Vec Value )] ) ? < n 0 0 n t }
}

@ __col_name ( Vec Ex ) ex SelItem it → String {
    ? > ( string_len . it alias ) 0 { ^ ( string_clone . it alias ) } {}
    : Ex n ( vec_at [Ex] ex . it e )
    ? == . n kind EX_COL { ^ ( string_clone . n name ) } {}
    ? == . n kind EX_AGG {
        : i op . n op
        ^ ( string_from ? == op AG_COUNT `count` ? == op AG_SUM `sum` ? == op AG_AVG `avg` ? == op AG_MIN `min` `max` )
    } {}
    ^ ( string_from `?column?` )
}

// ORDER BY a name of the select list, or its position (`ORDER BY 2`; a `*`
// takes as many as it has columns): that item's expression.
@ __order_alias inout ( Vec Ex ) ex ( Vec SelItem ) items Scope sc i e → i {
    : Ex n ( vec_at [Ex] ex e )
    ? & == . n kind EX_LIT ?? . n lit { VInt _ → T _ → F } {
        : i want ?? . n lit { VInt x → x _ → 0 }
        : ~ i at 0  // the positions before the item
        ~ it items {
            : i width ? < . it e 0 ( vec_len [String] . sc names ) 1
            ? & > want at <= want + at width {
                ? >= . it e 0 { ^ . it e } {}
                : i c - - want at 1
                ^ ( col_node ex ( vec_at [String] . sc quals c ) ( vec_at [String] . sc names c ) )
            } {}
            = at + at width
        }
        : String why ( string_from `ORDER BY ` )
        ( string_push_int why want )
        ( string_push_str why `: the select list has no such position` )
        ( __fail why )
    } {}
    ? | != . n kind EX_COL > ( string_len . n qual ) 0 { ^ e } {}
    ~ it items {
        ? & >= . it e 0 ( string_eq . it alias . n name ) { ^ . it e } {}
    }
    ^ e
}

// The plan so far (its top line first) under a new top operator `name`.
@ __plan_wrap inout ( Vec String ) plan s name → v {
    : ( Vec String ) out ( vec_new [String] )
    ( vec_push [String] out ( string_from name ) )
    : ~ i k 0
    ~ line plan {
        : String l ( string_from ? == k 0 `  -> ` `     ` )
        ( string_push_str l ( string_data line ) )
        ( vec_push [String] out l )
        = k + k 1
    }
    = plan out
}

// ── SELECT ─────────────────────────────────────────────────────────────

@ exec_select Db d Txn x inout Stmt st → Result {
    : ~ Scope sc ( scope_new )
    : ~ % Op src ( dyn Op @ OneRow { F } )
    : ~ ( Vec String ) plan ( vec_new [String] )
    : ~ b single F
    : ~ i lwidth 0
    ? > ( string_len . st table ) 0 {
        : TableInfo ti ( __table_or_fail d . st table )
        : TableMeta m ( ti_meta ti )
        ( scope_add sc m ? > ( string_len . st alias ) 0 . st alias . st table )
        = lwidth ( vec_len [ColDef] . m cols )
        ? > ( string_len . st jtable ) 0 {
            : TableInfo tj ( __table_or_fail d . st jtable )
            : TableMeta mj ( ti_meta tj )
            ( scope_add sc mj ? > ( string_len . st jalias ) 0 . st jalias . st jtable )
            ( bind_expr . st ex . st on sc )
            ( bind_expr . st ex . st where_e sc )
            : Exprs jx @ Exprs { ( arc_new [( Vec Ex )] ( vec_clone_with [Ex] . st ex \ Ex e → Ex { ^ ( mem_dup e ) } ) ) }
            = src ( __scan d x m st 0 )
            // An equality between a left and a right column.
            : ~ ( Vec i ) cj ( vec_new [i] )
            ( __conjuncts . st ex . st on cj )
            : ~ i lcol -1
            : ~ i rcol -1
            ~ c cj {
                : Ex n ( vec_at [Ex] . st ex c )
                ? & & < lcol 0 == . n kind EX_BIN == . n op OP_EQ {
                    : Ex l ( vec_at [Ex] . st ex . n a )
                    : Ex r ( vec_at [Ex] . st ex . n b )
                    ? & == . l kind EX_COL == . r kind EX_COL {
                        ? & < . l col lwidth >= . r col lwidth { = lcol . l col = rcol - . r col lwidth } {}
                        ? & < . r col lwidth >= . l col lwidth { = lcol . r col = rcol - . l col lwidth } {}
                    } {}
                } {}
            }
            : ~ i ri -1
            ? >= lcol 0 { = ri ( __lookup_index mj rcol . ( vec_at [ColDef] . m cols lcol ) ty ) } {}
            // Rows that the right side's own conditions leave: few of them are read
            // as they are.
            ? && >= ri 0 ( __few_of d x mj . st ex . st where_e lwidth ) { = ri -1 } {}
            ? >= ri 0 {
                // Are there few rows on the left? They are read ahead to see.
                : ~ ( Vec ( Vec Value ) ) few ( vec_new [( Vec Value )] )
                ~ & >= ri 0 T {
                    ?? ( next src ) { T r → { ( vec_push [( Vec Value )] few r ) } F → { break } }
                    ? > ( vec_len [( Vec Value )] few ) LOOKUP_MOST { = ri -1 } {}
                }
                ? && >= ri 0 ! ( __worth_looking d mj ri few lcol ) { = ri -1 } {}
                : ~ ( Vec ( Vec Value ) ) ahead ( vec_new [( Vec Value )] )
                ( __push_reversed ahead few )
                = src ( dyn Op @ Ahead { ahead src } )
            } {}
            : ~ String rname ( string_new )
            ? >= ri 0 {
                : IndexDef idef ( vec_at [IndexDef] . mj indexes ri )
                = src ( dyn Op @ IndexJoin {
                    src ( db_store d ) ( __scan_of d x mj st lwidth ) ( Index_share . idef ix )
                    lcol jx . st on ( vec_new [( Vec Value )] )
                } )
                ( vec_push [String] plan ( string_from `Index Join` ) )
                = rname ( __index_scan_name mj @ Access { ri ( vec_new [u] ) ( vec_new [u] ) 0 } F )
            } {
                : ~ % Op rsrc ( __scan d x mj st lwidth )
                = rname ( __scan_name mj . st ex . st where_e lwidth )
                // (EXPLAIN does not read it.)
                : ( Vec ( Vec Value ) ) rrows ? . st explain ( vec_new [( Vec Value )] ) ( drain rsrc )
                ? >= lcol 0 {
                    : GroupMap hm ( __hash_build rrows rcol )
                    = src ( dyn Op @ HashJoin { src hm rrows ( vec_new [i] ) lcol jx . st on ( vec_new [( Vec Value )] ) } )
                    ( vec_push [String] plan ( string_from `Hash Join` ) )
                } {
                    = src ( dyn Op @ NestLoop { src rrows jx . st on ( vec_new [( Vec Value )] ) } )
                    ( vec_push [String] plan ( string_from `Nested Loop` ) )
                }
            }
            : String lsc ( string_from `  -> ` )
            ( string_append lsc ( __scan_name m . st ex . st where_e 0 ) )
            ( vec_push [String] plan lsc )
            : String rsc ( string_from `  -> ` )
            ( string_append rsc rname )
            ( vec_push [String] plan rsc )
        } {
            ( bind_expr . st ex . st where_e sc )
            = single T
            = src ( __scan d x m st 0 )
            ( vec_push [String] plan ( __scan_name m . st ex . st where_e 0 ) )
        }
    } {
        ( bind_expr . st ex . st where_e sc )
    }
    // ORDER BY may name a select item.
    : ~ i oi 0
    ~ < oi ( vec_len [OrderItem] . st order ) {
        : i oe ( __order_alias . st ex . st items sc . ( vec_at [OrderItem] . st order oi ) e )
        ( vec_update [OrderItem] . st order oi \ inout OrderItem o → v { = . o e oe } )
        = oi + oi 1
    }
    // Aggregation?
    : ~ ( Vec i ) aggs ( vec_new [i] )
    ~ it . st items { ( collect_aggs . st ex . it e aggs ) }
    ( collect_aggs . st ex . st having aggs )
    ~ o . st order { ( collect_aggs . st ex . o e aggs ) }
    : b grouped | > ( vec_len [i] aggs ) 0 > ( vec_len [i] . st group ) 0
    ? & ! grouped >= . st having 0 { ( __fails `HAVING without GROUP BY or an aggregate` ) } {}
    ? grouped {
        // Aggregate arguments and GROUP BY see the scanned rows.
        ~ ag aggs { ( bind_expr . st ex . ( vec_at [Ex] . st ex ag ) a sc ) }
        : ( Vec i ) gcols ( vec_new [i] )
        ~ g . st group {
            ( bind_expr . st ex g sc )
            : Ex gn ( vec_at [Ex] . st ex g )
            ( vec_push [i] gcols ? == . gn kind EX_COL . gn col -1 )
        }
        // The rest sees the groups.
        ~ it . st items {
            ? < . it e 0 { ( __fails `SELECT * with GROUP BY or an aggregate` ) } {}
            ( bind_post . st ex . it e sc gcols aggs )
        }
        ( bind_post . st ex . st having sc gcols aggs )
        ~ o . st order { ( bind_post . st ex . o e sc gcols aggs ) }
    } {
        ~ it . st items { ( bind_expr . st ex . it e sc ) }
        ~ o . st order { ( bind_expr . st ex . o e sc ) }
    }
    : Exprs xs @ Exprs { ( arc_new [( Vec Ex )] ( vec_clone_with [Ex] . st ex \ Ex e → Ex { ^ ( mem_dup e ) } ) ) }
    // How many rows the LIMIT lets through, if it is a row for a row up to it.
    // (Beyond ten million it is no help, and doubled it must stay a number.)
    : b counted & & >= . st limit 0 ! . st distinct & <= . st limit 10000000 <= . st offset 10000000
    : i keep ? counted + . st limit . st offset -1
    : ~ b sorted == 0 ( vec_len [OrderItem] . st order )
    ? & & single ! grouped ! sorted {
        : TableInfo ti ( __table_or_fail d . st table )
        : Ordered od ( __ordered ( ti_meta ti ) st keep )
        ? . od ok {
            = src ( __index_scan d x ( ti_meta ti ) st . od acc 0 . od down )
            ( vec_clear [String] plan )
            ( vec_push [String] plan ( __index_scan_name ( ti_meta ti ) . od acc . od down ) )
            = sorted T
        } {}
    } {}
    ? & ! grouped >= . st where_e 0 {
        = src ( dyn Op @ Filter { src ( Exprs_share xs ) . st where_e } )
        ( __plan_wrap plan `Filter` )
    } {}
    ? grouped {
        : AggSpec sp @ AggSpec { ( Exprs_share xs ) ( vec_clone [i] . st group ) ( vec_clone [i] aggs ) }
        ? & single & > g_par_workers 1 ! ( __is_index_scan d x st ) {
            : TableInfo ti ( __table_or_fail d . st table )
            = src ( dyn Op @ ParAgg {
                ( db_store d ) ( db_txnmgr d ) ( snap_copy . x snap ) ( Table_share . ( ti_meta ti ) t ) ( __wanted ( ti_meta ti ) st )
                ( vec_len [ColDef] . ( ti_meta ti ) cols ) ( __side_conditions ( ti_meta ti ) . st ex . st where_e 0 ) . st where_e sp g_par_workers ( vec_new [( Vec Value )] ) F
            } )
            ( vec_clear [String] plan )
            : String pa ( string_from `Parallel Aggregate, workers: up to ` )
            ( string_push_int pa g_par_workers )
            ( vec_push [String] plan pa )
            : String ps ( string_from `  -> Parallel Seq Scan on ` )
            ( string_push_str ps ( string_data . ( ti_meta ti ) name ) )
            ( vec_push [String] plan ps )
        } {
            ? >= . st where_e 0 {
                = src ( dyn Op @ Filter { src ( Exprs_share xs ) . st where_e } )
                ( __plan_wrap plan `Filter` )
            } {}
            = src ( dyn Op @ HashAgg { src sp ( vec_new [( Vec Value )] ) F } )
            ( __plan_wrap plan `Hash Aggregate` )
        }
        ? >= . st having 0 {
            = src ( dyn Op @ Filter { src ( Exprs_share xs ) . st having } )
            ( __plan_wrap plan `Filter (HAVING)` )
        } {}
    } {}
    ? ! sorted {
        = src ( dyn Op @ Sort { src ( Exprs_share xs ) ( vec_clone_with [OrderItem] . st order \ OrderItem o → OrderItem { ^ @ OrderItem { . o e . o desc } } ) keep ( vec_new [( Vec Value )] ) 0 F } )
        : String how ( string_from `Sort` )
        ? >= keep 0 {
            ( string_push_str how `, the first ` )
            ( string_push_int how keep )
        } {}
        ( __plan_wrap plan ( string_data how ) )
    } {}
    // The select list.
    : ( Vec i ) proj ( vec_new [i] )
    : ( Vec String ) cols ( vec_new [String] )
    ~ it . st items {
        ? < . it e 0 {
            : ~ i k 0
            ~ < k ( vec_len [String] . sc names ) {
                ( vec_push [i] proj - -1 k )
                ( vec_push [String] cols ( string_clone ( vec_at [String] . sc names k ) ) )
                = k + k 1
            }
        } {
            ( vec_push [i] proj . it e )
            ( vec_push [String] cols ( __col_name . st ex it ) )
        }
    }
    = src ( dyn Op @ Project { src ( Exprs_share xs ) proj } )
    ? . st distinct {
        = src ( dyn Op @ Distinct { src ( gmap_new ( vec_len [String] cols ) ) } )
        ( __plan_wrap plan `Distinct` )
    } {}
    ? | >= . st limit 0 > . st offset 0 {
        = src ( dyn Op @ Limit { src . st limit . st offset 0 } )
        ( __plan_wrap plan `Limit` )
    } {}
    ? . st explain {
        : ( Vec ( Vec Value ) ) rows ( vec_new [( Vec Value )] )
        ~ line plan {
            : ( Vec Value ) r ( vec_new [Value] )
            ( vec_push [Value] r @ Value { VText ( string_clone line ) } )
            ( vec_push [( Vec Value )] rows r )
        }
        : ( Vec String ) pc ( vec_new [String] )
        ( vec_push [String] pc ( string_from `QUERY PLAN` ) )
        ^ @ Result { pc rows 0 ( string_from `EXPLAIN` ) }
    } {}
    : ( Vec ( Vec Value ) ) rows ( drain src )
    : i n ( vec_len [( Vec Value )] rows )
    : String tag ( string_from `SELECT ` )
    ( string_push_int tag n )
    ^ @ Result { cols rows n tag }
}

@ __is_index_scan Db d Txn x Stmt st → b {
    : TableInfo ti ( __table_or_fail d . st table )
    ^ >= . ( __pick_access ( ti_meta ti ) . st ex . st where_e 0 ) index 0
}

// ── writes ─────────────────────────────────────────────────────────────

// The rows a write changes: their TIDs, found under the statement's snapshot
// before anything changes. A row version is what it is as long as a snapshot sees
// it: an UPDATE reads each again when it comes to it, and holds one.
@ __targets Db d Txn x TableMeta m inout Stmt st → ( Vec i ) {
    : ~ Scope sc ( scope_new )
    ( scope_add sc m . st table )
    ( bind_expr . st ex . st where_e sc )
    : Exprs xs @ Exprs { ( arc_new [( Vec Ex )] ( vec_clone_with [Ex] . st ex \ Ex e → Ex { ^ ( mem_dup e ) } ) ) }
    : ( Vec i ) tids ( vec_new [i] )
    : i we . st where_e
    : i width ( vec_len [ColDef] . m cols )
    : Access acc ( __pick_access m . st ex we 0 )
    // The dead versions met on the way are taken out.
    : Horizon horizon ( txn_horizon ( db_txnmgr d ) . x xid . x cid )
    : ~ Scan scan ( __scan_new ( page_rows_new ( db_store d ) ( db_txnmgr d ) ( snap_copy . x snap ) horizon width ) ( __wanted m st ) ( __side_conditions m . st ex we 0 ) )
    ? >= . acc index 0 {
        : IndexDef idef ( vec_at [IndexDef] . m indexes . acc index )
        : ~ BtCursor cur ( bt_cursor )
        : ~ ( Vec u ) key ( vec_new [u] )
        ~ ( bt_cursor_next ( db_store d ) . idef ix cur ( slice_from_vec [u] . acc lo ) ( slice_from_vec [u] . acc hi ) key ) {
            : i tid ( key_tid ( slice_from_vec [u] key ) )
            ? ( __scan_at scan tid ) { ? || < we 0 ( eval_true xs we . . scan r row ) { ( vec_push [i] tids tid ) } {} } {}
        }
    } {
        : ~ i next ( table_root . m t )
        ~ != next NO_PAGE {
            = next ( rows_go . scan r next )
            ~ ( __scan_next scan ) { ? || < we 0 ( eval_true xs we . . scan r row ) { ( vec_push [i] tids ( rows_tid . scan r ) ) } {} }
        }
    }
    ( db_prune d x m . . scan r dead )
    ^ tids
}

@ exec_insert Db d inout Txn x inout Stmt st → Result {
    : TableInfo ti ( __writable_or_fail d x . st table )
    : TableMeta m ( ti_meta ti )
    : i ncols ( vec_len [ColDef] . m cols )
    // Where each value goes.
    : ( Vec i ) pos ( vec_new [i] )
    ? == 0 ( vec_len [String] . st cols ) {
        : ~ i k 0
        ~ < k ncols { ( vec_push [i] pos k ) = k + k 1 }
    } {
        ~ cn . st cols {
            : i k ( db_find_col m cn )
            ? < k 0 { ( __fail ( string_concat ( string_from `no such column: ` ) ( string_clone cn ) ) ) } {}
            ( vec_push [i] pos k )
        }
    }
    : Exprs xs @ Exprs { ( arc_new [( Vec Ex )] ( vec_clone_with [Ex] . st ex \ Ex e → Ex { ^ ( mem_dup e ) } ) ) }
    : ( Vec Value ) empty ( vec_new [Value] )
    : ~ i n 0
    ~ vals . st rows {
        ? != ( vec_len [i] vals ) ( vec_len [i] pos ) { ( __fails `INSERT has a different number of values than columns` ) } {}
        : ( Vec Value ) row ( vec_with_cap [Value] ncols )
        : ~ i k 0
        ~ < k ncols { ( vec_push [Value] row @ Value { VNull } ) = k + k 1 }
        = k 0
        ~ < k ( vec_len [i] vals ) {
            ( vec_put [Value] row ( vec_at [i] pos k ) ( eval xs ( vec_at [i] vals k ) empty ) )
            = k + k 1
        }
        : i _t ( db_insert d x ti ( db_coerce_row m row ) )
        = n + n 1
    }
    ^ ( __result `INSERT 0` n )
}

@ exec_update Db d inout Txn x inout Stmt st → Result {
    : TableInfo ti ( __writable_or_fail d x . st table )
    : TableMeta m ( ti_meta ti )
    : ( Vec i ) tids ( __targets d x m st )
    : ~ Scope sc ( scope_new )
    ( scope_add sc m . st table )
    ~ se . st sets { ( bind_expr . st ex se sc ) }
    : ( Vec i ) pos ( vec_new [i] )
    ~ cn . st cols {
        : i k ( db_find_col m cn )
        ? < k 0 { ( __fail ( string_concat ( string_from `no such column: ` ) ( string_clone cn ) ) ) } {}
        ( vec_push [i] pos k )
    }
    : Exprs xs @ Exprs { ( arc_new [( Vec Ex )] ( vec_clone_with [Ex] . st ex \ Ex e → Ex { ^ ( mem_dup e ) } ) ) }
    : ~ PageRows old ( page_rows_new ( db_store d ) ( db_txnmgr d ) ( snap_copy . x snap ) ( no_horizon ) ( vec_len [ColDef] . m cols ) )
    : ~ i n 0
    : ~ i k 0
    ~ < k ( vec_len [i] tids ) {
        ? ! ( rows_fetch old ( vec_at [i] tids k ) . m types ) { ( __fails `a row to update is gone` ) } {}
        : ( Vec Value ) row ( vec_clone_with [Value] . old row \ Value v → Value { ^ ( val_clone v ) } )
        : ~ i j 0
        ~ < j ( vec_len [i] pos ) {
            ( vec_put [Value] row ( vec_at [i] pos j ) ( eval xs ( vec_at [i] . st sets j ) . old row ) )
            = j + j 1
        }
        ? >= ( db_update d x ti ( vec_at [i] tids k ) ( db_coerce_row m row ) ) 0 { = n + n 1 } {}
        = k + k 1
    }
    ^ ( __result `UPDATE` n )
}

@ exec_delete Db d inout Txn x inout Stmt st → Result {
    : TableInfo ti ( __writable_or_fail d x . st table )
    : TableMeta m ( ti_meta ti )
    : ( Vec i ) tids ( __targets d x m st )
    : ~ i n 0
    ~ tid tids { ? ( db_delete d x ti tid ) { = n + n 1 } {} }
    ^ ( __result `DELETE` n )
}

// ── sessions ───────────────────────────────────────────────────────────

: Session {
    Db d
    b in_txn
    Txn txn
}

@ session_new Db d → Session { ^ @ Session { ( Db_share d ) F @ Txn { 0 @ Snapshot { 0 0 0 0 ( vec_new [i] ) } 0 F } } }

@ __create_table_stmt Db d Stmt st → !Result String {
    : ( Vec ColDef ) cols ( vec_new [ColDef] )
    ~ c . st defs { ( vec_push [ColDef] cols @ ColDef { ( string_clone . c name ) . c ty . c notnull } ) }
    ^ ?? ( db_create_table d . st table cols ( vec_clone_with [String] . st cols \ String s → String { ^ ( string_clone s ) } ) ) {
        T _ → @ !Result String { T ( __result `CREATE TABLE` -1 ) }
        F e → @ !Result String { F e }
    }
}

// Run one statement of SQL text: its result, or why it failed (the
// transaction it ran in is rolled back then).
@ session_exec inout Session s String sql → !Result String {
    : ~ Stmt st ( stmt_new 0 )
    : ~ String perr ( string_new )
    : !v PanicInfo pr ( recover \ → v { = st ( sql_parse sql ) } )
    ?? pr { T _ → {} F p → { = perr ( string_clone . p msg ) ( panic_info_free p ) } }
    ? > ( string_len perr ) 0 { ^ @ !Result String { F perr } } {}
    : Db d ( Db_share . s d )
    : i kind . st kind
    ? == kind ST_BEGIN {
        ? . s in_txn { ^ @ !Result String { F ( string_from `nurldb: a transaction is already in progress` ) } } {}
        = . s txn ( db_begin d )
        = . s in_txn T
        ^ @ !Result String { T ( __result `BEGIN` -1 ) }
    } {}
    ? | == kind ST_COMMIT == kind ST_ROLLBACK {
        ? ! . s in_txn { ^ @ !Result String { F ( string_from `nurldb: no transaction is in progress` ) } } {}
        = . s in_txn F
        ? == kind ST_COMMIT { ( db_commit d . s txn ) ^ @ !Result String { T ( __result `COMMIT` -1 ) } } {}
        ( db_abort d . s txn )
        ^ @ !Result String { T ( __result `ROLLBACK` -1 ) }
    } {}
    ? | | == kind ST_CREATE_TABLE == kind ST_CREATE_INDEX == kind ST_CHECKPOINT {
        ? . s in_txn { ^ @ !Result String { F ( string_from `nurldb: CREATE and CHECKPOINT run outside a transaction` ) } } {}
        ? == kind ST_CHECKPOINT { ( db_checkpoint d ) ^ @ !Result String { T ( __result `CHECKPOINT` -1 ) } } {}
        ? == kind ST_CREATE_TABLE { ^ ( __create_table_stmt d st ) } {}
        ^ ?? ( db_create_index d . st name . st table ( vec_clone_with [String] . st cols \ String c → String { ^ ( string_clone c ) } ) . st unique ) {
            T _ → @ !Result String { T ( __result `CREATE INDEX` -1 ) }
            F e → @ !Result String { F e }
        }
    } {}
    // A statement that reads or writes rows: in the session's transaction,
    // or one of its own.
    : b own ! . s in_txn
    ? own { = . s txn ( db_begin d ) } {}
    : ~ Result res ( __result `` -1 )
    : ~ String err ( string_new )
    {
        : ( RGuard i ) latch ( db_stmt_latch d )
        ( db_statement . s txn )
        : !v PanicInfo r ( recover \ → v {
            ? == kind ST_SELECT { = res ( exec_select d . s txn st ) } {}
            ? == kind ST_INSERT { = res ( exec_insert d . s txn st ) } {}
            ? == kind ST_UPDATE { = res ( exec_update d . s txn st ) } {}
            ? == kind ST_DELETE { = res ( exec_delete d . s txn st ) } {}
        } )
        ?? r { T _ → {} F p → { = err ( string_clone . p msg ) ( panic_info_free p ) } }
    }
    ? > ( string_len err ) 0 {
        ( db_abort d . s txn )
        = . s in_txn F
        ^ @ !Result String { F err }
    } {}
    ? own { ( db_commit d . s txn ) } {}
    ^ @ !Result String { T res }
}

// End the session: an open transaction is rolled back.
@ session_close inout Session s → v {
    ? . s in_txn { ( db_abort . s d . s txn ) = . s in_txn F } {}
}

// ── text ───────────────────────────────────────────────────────────────

// A result as a text table (what the shell prints).
@ result_text Result r → String {
    : String out ( string_new )
    : i nc ( vec_len [String] . r cols )
    ? == nc 0 { ( string_push_str out ( string_data . r tag ) ) ( string_push_char out 10 ) ^ out } {}
    : ( Vec i ) w ( vec_new [i] )
    ~ c . r cols { ( vec_push [i] w ( string_len c ) ) }
    : ( Vec ( Vec String ) ) cells ( vec_new [( Vec String )] )
    ~ row . r rows {
        : ( Vec String ) cs ( vec_new [String] )
        : ~ i k 0
        ~ cell row {
            : String t ( val_text cell )
            ? > ( string_len t ) ( vec_at [i] w k ) { ( vec_put [i] w k ( string_len t ) ) } {}
            ( vec_push [String] cs t )
            = k + k 1
        }
        ( vec_push [( Vec String )] cells cs )
    }
    : ~ i k 0
    ~ c . r cols {
        ? > k 0 { ( string_push_str out ` | ` ) } {}
        ( __pad out c ( vec_at [i] w k ) )
        = k + k 1
    }
    ( string_push_char out 10 )
    = k 0
    ~ < k nc {
        ? > k 0 { ( string_push_str out `-+-` ) } {}
        : ~ i j 0
        ~ < j ( vec_at [i] w k ) { ( string_push_char out 45 ) = j + j 1 }
        = k + k 1
    }
    ( string_push_char out 10 )
    ~ cs cells {
        = k 0
        ~ c cs {
            ? > k 0 { ( string_push_str out ` | ` ) } {}
            ( __pad out c ( vec_at [i] w k ) )
            = k + k 1
        }
        ( string_push_char out 10 )
    }
    ( string_push_char out 40 )
    ( string_push_int out ( vec_len [( Vec Value )] . r rows ) )
    ( string_push_str out ? == ( vec_len [( Vec Value )] . r rows ) 1 ` row)` ` rows)` )
    ( string_push_char out 10 )
    ^ out
}

@ __pad String out String s i width → v {
    ( string_push_str out ( string_data s ) )
    : ~ i k ( string_len s )
    ~ < k width { ( string_push_char out 32 ) = k + k 1 }
}
