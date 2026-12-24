// packages/psql/src/word.nu — what a statement is, by its first word.

$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `err.nu`

// Where the next word starts, from `from` on: past white space, comments
// (which nest) and the semicolons of empty statements.
@ __pg_word_at ( Slice u ) b i from → i {
    : i n ( slice_len [u] b )
    : ~ i k from
    ~ < k n {
        : i c ( slice_byte b k )
        : i d ? < + k 1 n ( slice_byte b + k 1 ) 0
        ? | | == c 32 == c 59 & >= c 9 <= c 13 { = k + k 1 } {
            ? & == c 45 == d 45 {
                ~ & < k n & != ( slice_byte b k ) 10 != ( slice_byte b k ) 13 { = k + k 1 }
            } {
                ? & == c 47 == d 42 {
                    : ~ i depth 1
                    = k + k 2
                    ~ & < k n > depth 0 {
                        : i x ( slice_byte b k )
                        : i y ? < + k 1 n ( slice_byte b + k 1 ) 0
                        ? & == x 42 == y 47 { = depth - depth 1 = k + k 2 } {
                            ? & == x 47 == y 42 { = depth + depth 1 = k + k 2 } { = k + k 1 }
                        }
                    }
                } { ^ k }
            }
        }
    }
    ^ n
}

// The first word in lower case, up to twelve letters of it.
@ _pg_word s sql → String {
    : ( Slice u ) b ( slice_of_str sql )
    : i n ( slice_len [u] b )
    : ~ i k ( __pg_word_at b 0 )
    : String word ( string_with_cap 12 )
    ~ & < k n < ( string_len word ) 12 {
        : i c | ( slice_byte b k ) 32
        ? | < c 97 > c 122 { break } {}
        ( string_push_char word c )
        = k + k 1
    }
    ^ word
}

@ __pg_name_byte i c → b {
    : i l | c 32
    ^ | | | & >= l 97 <= l 122 & >= c 48 <= c 57 | == c 95 == c 36 >= c 128
}

// Past the word at `k`.
@ __pg_word_end ( Slice u ) b i k → i {
    : ~ i e k
    ~ & < e ( slice_len [u] b ) ( __pg_name_byte ( slice_byte b e ) ) { = e + e 1 }
    ^ e
}

// The word at `k` is `word`, given in lower case. (Compared before its end is
// looked for: a long word would cost its length at every try.)
@ __pg_word_is ( Slice u ) b i k s word → b {
    : i n ( slice_len [u] b )
    : ( Slice u ) want ( slice_of_str word )
    : i m ( slice_len [u] want )
    ? > + k m n { ^ F } {}
    : ~ i j 0
    ~ < j m {
        ? != | ( slice_byte b + k j ) 32 | ( slice_byte want j ) 32 { ^ F } {}
        = j + j 1
    }
    ^ | == + k m n ! ( __pg_name_byte ( slice_byte b + k m ) )
}

// A name in the schema of the session's temporary tables is at `k`:
// pg_temp.name, or "pg_temp".name. A name in escapes, U&"…", can be any: it
// counts as one.
@ __pg_temp_schema ( Slice u ) b i k → b {
    : i n ( slice_len [u] b )
    ? & & & < + k 2 n == | ( slice_byte b k ) 32 117 == ( slice_byte b + k 1 ) 38 == ( slice_byte b + k 2 ) 34 { ^ T } {}
    : b quoted & < k n == ( slice_byte b k ) 34
    ? quoted {
        // (A quoted name is its own case.)
        ? > + k 9 n { ^ F } {}
        ? ! ( slice_bytes_eq ( slice_window [u] b k 9 ) ( slice_of_str `"pg_temp"` ) ) { ^ F } {}
    } {
        ? ! ( __pg_word_is b k `pg_temp` ) { ^ F } {}
    }
    : i dot ( __pg_word_at b + k ? quoted 9 7 )
    ^ & < dot n == ( slice_byte b dot ) 46
}

// What is made here is temporary: [LOCAL|GLOBAL] TEMP|TEMPORARY comes next, or
// [TABLE] pg_temp.
@ __pg_temp_at ( Slice u ) b i from → b {
    : ~ i k ( __pg_word_at b from )
    ? | ( __pg_word_is b k `table` ) | ( __pg_word_is b k `local` ) ( __pg_word_is b k `global` ) { = k ( __pg_word_at b ( __pg_word_end b k ) ) } {}
    ^ | ( __pg_word_is b k `temp` ) | ( __pg_word_is b k `temporary` ) ( __pg_temp_schema b k )
}

// The effect of a query: 2 for SELECT … INTO TEMP …, -1 for an INTO in it that
// is not told to be one, 0. A query has hardly ever the word INTO, so it is looked
// for first, and the query read as SQL, once, only when it is there.
@ __pg_selects_into ( Slice u ) b i from → i {
    : i n ( slice_len [u] b )
    : ~ i k + from 1
    ~ < + k 8 n {
        ? & & == | ( slice_byte b k ) 32 105 == | ( slice_byte b + k 1 ) 32 110 ( __pg_word_is b k `into` ) { ^ ? ( __pg_makes_temp b from F ) 2 -1 } {}
        = k + k 1
    }
    ^ 0
}

// The statement from `from` on, outside texts, quoted names and comments, says
// INTO TEMP; or, with `create`, CREATE [OR REPLACE] TEMP, or CREATE and a name
// in pg_temp, before what it is made of.
@ __pg_makes_temp ( Slice u ) b i from b create → b {
    : i n ( slice_len [u] b )
    : ~ i k ( __pg_word_at b from )
    : ~ b naming F  // after CREATE, up to `(`, AS or ON
    ~ < k n {
        : i c ( slice_byte b k )
        : i e ( __pg_word_end b k )
        ? naming {
            ? ( __pg_temp_schema b k ) { ^ T } {}
            ? | == c 40 | ( __pg_word_is b k `as` ) ( __pg_word_is b k `on` ) { = naming F } {}
        } {}
        ? | == c 39 == c 34 { = k ( __pg_quote_end b k F ) } {
            ? == c 36 { = k ( __pg_dollar_end b k ) } {
                ? & ( __pg_word_is b k `into` ) ( __pg_temp_at b e ) { ^ T } {}
                ? & create ( __pg_word_is b k `create` ) {
                    = naming T
                    : ~ i p ( __pg_word_at b e )
                    ? ( __pg_word_is b p `or` ) { = p ( __pg_word_end b ( __pg_word_at b ( __pg_word_end b p ) ) ) } {}
                    ? ( __pg_temp_at b p ) { ^ T } {}
                } {}
                : b escapes & & ( __pg_word_is b k `e` ) < e n == ? < e n ( slice_byte b e ) 0 39
                = k ? escapes ( __pg_quote_end b e T ) ? > e k e + k 1
            }
        }
        = k ( __pg_word_at b k )
    }
    ^ F
}

// Past the text or the name whose quote is at `k`: a doubled quote is a part
// of it, and so is one after a backslash when it `escapes`.
@ __pg_quote_end ( Slice u ) b i k b escapes → i {
    : i n ( slice_len [u] b )
    : i quote ( slice_byte b k )
    : ~ i e + k 1
    ~ < e n {
        ? != ( slice_byte b e ) quote { = e + e ? & escapes == ( slice_byte b e ) 92 2 1 } {
            ? == ? < + e 1 n ( slice_byte b + e 1 ) 0 quote { = e + e 2 } {
                // (A text goes on in the next one when a line ends between them.)
                : i more ? escapes ( __pg_text_goes_on b + e 1 ) 0
                ? == more 0 { ^ + e 1 } {}
                = e + more 1
            }
        }
    }
    ^ n
}

// The quote with which the text that ended before `k` goes on: only white
// space with a line end in it, and `--` comments, may stand between. 0: none.
@ __pg_text_goes_on ( Slice u ) b i from → i {
    : i n ( slice_len [u] b )
    : ~ i k from
    : ~ b line F
    ~ < k n {
        : i c ( slice_byte b k )
        ? | == c 32 & >= c 9 <= c 13 {
            ? | == c 10 == c 13 { = line T } {}
            = k + k 1
        } {
            ? & == c 45 == ? < + k 1 n ( slice_byte b + k 1 ) 0 45 {
                ~ & < k n & != ( slice_byte b k ) 10 != ( slice_byte b k ) 13 { = k + k 1 }
            } { ^ ? & line == c 39 k 0 }
        }
    }
    ^ 0
}

// The EXPLAIN at `k` runs what it explains: EXPLAIN ANALYZE …, or
// EXPLAIN ( …, ANALYZE [true|on|1], … ). An ANALYZE whose value is not plainly
// a no counts as a yes.
@ __pg_explain_runs ( Slice u ) b i from → b {
    : i n ( slice_len [u] b )
    : ~ i k ( __pg_word_at b ( __pg_word_end b from ) )
    ? | >= k n != ( slice_byte b k ) 40 { ^ ( __pg_analyze_at b k ) } {}
    = k ( __pg_word_at b + k 1 )
    ~ & < k n != ( slice_byte b k ) 41 {
        : i e ( __pg_word_end b k )
        ? ( __pg_analyze_at b k ) {
            : i v ( __pg_word_at b e )
            // (The value may stand in quotes: 'off'.)
            : i w ? & < v n == ( slice_byte b v ) 39 + v 1 v
            ? ! | ( __pg_word_is b w `false` ) | ( __pg_word_is b w `off` ) & < w n & == ( slice_byte b w ) 48 == ( __pg_word_end b w ) + w 1 { ^ T } {}
        } {}
        = k ( __pg_word_at b ? > e k e + k 1 )
    }
    ^ F
}

@ __pg_analyze_at ( Slice u ) b i k → b { ^ | ( __pg_word_is b k `analyze` ) ( __pg_word_is b k `analyse` ) }

// Past $tag$ … $tag$; past the `$` alone for a parameter.
@ __pg_dollar_end ( Slice u ) b i k → i {
    : i n ( slice_len [u] b )
    : ~ i t + k 1
    ~ & < t n & != ( slice_byte b t ) 36 ( __pg_name_byte ( slice_byte b t ) ) { = t + t 1 }
    ? >= t n { ^ + k 1 } {}
    : i first ( slice_byte b + k 1 )
    ? | != ( slice_byte b t ) 36 & >= first 48 <= first 57 { ^ + k 1 } {}
    : i m - + t 1 k
    : ( Slice u ) tag ( slice_window [u] b k m )
    : ~ i e + t 1
    ~ <= + e m n {
        ? & == ( slice_byte b e ) 36 ( slice_bytes_eq ( slice_window [u] b e m ) tag ) { ^ + e m } {}
        = e + e 1
    }
    ^ n
}

// What a statement does beyond its own answer: 0 nothing, 1 it begins, ends
// or divides a transaction, 2 it changes the session (a setting, a channel, a
// cursor, a temporary table), 3 it is a COPY, whose data does not come as an
// answer; -1 it is more than a query (CREATE, DO, CALL, …), and what it leaves
// in the session is not known from its text: it runs, and a pool clears the
// connection after it.
//
// It is asked for every query, so the common ones are told by a letter or
// three, without a String.
@ _pg_effect s sql → i {
    : ( Slice u ) b ( slice_of_str sql )
    : i n ( slice_len [u] b )
    : i k ( __pg_word_at b 0 )
    ? >= + k 2 n { ^ 0 } {}
    : i c | ( slice_byte b k ) 32
    ? | == c 105 | == c 109 == c 118 { ^ 0 } {}  // INSERT, MERGE, VALUES
    : i d | ( slice_byte b + k 1 ) 32
    : i e | ( slice_byte b + k 2 ) 32
    ? & & == c 100 == d 101 == e 108 { ^ 0 } {}  // DELETE
    ? & == c 117 == d 112 { ^ 0 } {}  // UPDATE
    ? | & & == c 115 == d 101 == e 108 & & == c 119 == d 105 == e 116 { ^ ( __pg_selects_into b k ) } {}  // SELECT, WITH
    : String word ( _pg_word sql )
    : s v ( string_data word )
    ? | | | ( _pg_same v `begin` ) ( _pg_same v `start` ) ( _pg_same v `commit` ) ( _pg_same v `end` ) { ^ 1 } {}
    ? | | | | ( _pg_same v `rollback` ) ( _pg_same v `abort` ) ( _pg_same v `savepoint` ) ( _pg_same v `release` ) ( _pg_same v `prepare` ) { ^ 1 } {}
    ? | | | ( _pg_same v `set` ) ( _pg_same v `reset` ) ( _pg_same v `listen` ) ( _pg_same v `unlisten` ) { ^ 2 } {}
    ? | | | ( _pg_same v `discard` ) ( _pg_same v `declare` ) ( _pg_same v `deallocate` ) ( _pg_same v `load` ) { ^ 2 } {}
    ? ( _pg_same v `copy` ) { ^ 3 } {}
    ? & ( _pg_same v `explain` ) ! ( __pg_explain_runs b k ) { ^ 0 } {}
    ? | ( _pg_same v `create` ) ( _pg_same v `explain` ) { ^ ? ( __pg_makes_temp b k T ) 2 -1 } {}
    ? ( _pg_same v `show` ) { ^ 0 } {}
    ^ ? > ( __pg_selects_into b k ) 0 2 -1
}

// The error for a statement with that effect on a connection others use.
@ _pg_not_here i effect → PgError {
    ? == effect 3 { ^ ( _pg_no_copy ) } {}
    ^ ( pg_error_text # PgErrKind PgMisuse ? == effect 1
    `a transaction needs a connection of its own: take a session (pg_session) and use pg_transaction`
    `this statement changes the session for whoever uses the connection next: take one of your own (pg_session)` )
}

@ _pg_no_copy → PgError { ^ ( pg_error_text # PgErrKind PgMisuse `COPY does not run as a query` ) }
