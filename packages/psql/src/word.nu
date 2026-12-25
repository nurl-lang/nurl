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

// CREATE [OR REPLACE] [LOCAL|GLOBAL] TEMP|TEMPORARY, with the CREATE at `from`.
@ __pg_makes_temp ( Slice u ) b i from → b {
    : ~ i k ( __pg_word_at b ( __pg_word_end b from ) )
    ? ( __pg_word_is b k `or` ) { = k ( __pg_word_at b ( __pg_word_end b ( __pg_word_at b ( __pg_word_end b k ) ) ) ) } {}
    ? | ( __pg_word_is b k `local` ) ( __pg_word_is b k `global` ) { = k ( __pg_word_at b ( __pg_word_end b k ) ) } {}
    ^ | ( __pg_word_is b k `temp` ) ( __pg_word_is b k `temporary` )
}

// What a statement does beyond its own answer, as its first words say: 0
// nothing, 1 it begins, ends or divides a transaction, 2 it changes the session
// (a setting, a channel, a cursor, a temporary table), 3 it is a COPY, whose
// data does not come as an answer, 4 it is a LISTEN; -1 it is more than a query (CREATE, DO,
// CALL, …), and may leave something in the session: it runs, and a pool clears
// the connection after it.
//
// The text is not read further: what a query makes in passing (SELECT … INTO)
// shows in the server's answer (conn.nu, __pg_drive).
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
    ? | & & == c 115 == d 101 == e 108 & & == c 119 == d 105 == e 116 { ^ 0 } {}  // SELECT, WITH
    : String word ( _pg_word sql )
    : s v ( string_data word )
    ? | | | ( _pg_same v `begin` ) ( _pg_same v `start` ) ( _pg_same v `commit` ) ( _pg_same v `end` ) { ^ 1 } {}
    ? | | | | ( _pg_same v `rollback` ) ( _pg_same v `abort` ) ( _pg_same v `savepoint` ) ( _pg_same v `release` ) ( _pg_same v `prepare` ) { ^ 1 } {}
    ? | | ( _pg_same v `set` ) ( _pg_same v `reset` ) ( _pg_same v `unlisten` ) { ^ 2 } {}
    ? | | | ( _pg_same v `discard` ) ( _pg_same v `declare` ) ( _pg_same v `deallocate` ) ( _pg_same v `load` ) { ^ 2 } {}
    ? ( _pg_same v `copy` ) { ^ 3 } {}
    ? ( _pg_same v `listen` ) { ^ 4 } {}
    ? | ( _pg_same v `show` ) ( _pg_same v `table` ) { ^ 0 } {}
    ? ( _pg_same v `create` ) { ^ ? ( __pg_makes_temp b k ) 2 -1 } {}
    // (`(SELECT …)` begins with no word.)
    ^ ? == ( string_len word ) 0 0 -1
}

// The error for a statement with that effect on a connection others use.
@ _pg_not_here i effect → PgError {
    ? >= effect 3 { ^ ( _pg_not_as_query effect ) } {}
    ^ ( pg_error_text # PgErrKind PgMisuse ? == effect 1
    `a transaction needs a connection of its own: take a session (pg_session) and use pg_transaction`
    `this statement changes the session for whoever uses the connection next: take one of your own (pg_session)` )
}

@ _pg_not_as_query i effect → PgError { ^ ( pg_error_text # PgErrKind PgMisuse ( _pg_as_query effect ) ) }

@ _pg_as_query i effect → s {
    ^ ? == effect 3 `COPY does not run as a query: use pg_copy_rows, pg_copy_in or pg_copy_out` `nobody would hear the notifications here: use pg_listen`
}
