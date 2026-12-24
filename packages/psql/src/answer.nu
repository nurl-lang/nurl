// packages/psql/src/answer.nu — what the server sends: errors, row descriptions, rows,
// and the collector that folds an answer into a result.

$ `frame.nu`
$ `text.nu`
$ `err.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/arc.nu`

// ── backend message bodies ────────────────────────────────────────
// The fields that say where: the position in the SQL, and the names of what
// a constraint or a type was violated in.
@ __pgw_notice_place inout PgNotice n i field String val → v {
    ? == field 80 { = . n position ?? ( pgw_parse_int ( string_bytes val ) ) { T x → x F → 0 } ^ } {}
    ? == field 115 { = . n schema ( string_clone val ) ^ } {}
    ? == field 116 { = . n table ( string_clone val ) ^ } {}
    ? == field 99 { = . n column ( string_clone val ) ^ } {}
    ? == field 110 { = . n constraint ( string_clone val ) } {}
}

// ErrorResponse / NoticeResponse: (code byte, C string)* then a 0.
@ pgw_notice ( Vec u ) buf i off i end → PgNotice {
    : ( Slice u ) b ( slice_from_vec [u] buf )
    : ~ PgNotice n ( pgw_notice_empty )
    : ~ i k off
    ~ < k end {
        : i field ( slice_byte b k )
        ? == field 0 { break } {}
        : i e ( _pgw_cstr_end b + k 1 end )
        : String val ( _pgw_str b + k 1 e )
        ? == field 86 { = . n severity val } {
            ? & == field 83 == ( string_len . n severity ) 0 { = . n severity val } {
                ? == field 67 { = . n code val } {
                    ? == field 77 { = . n message val } {
                        ? == field 68 { = . n detail val } {
                            ? == field 72 { = . n hint val } { ( __pgw_notice_place n field val ) }
                        }
                    }
                }
            }
        }
        = k + e 1
    }
    ^ n
}

// Whether this ErrorResponse says that the server no longer has a prepared
// statement as it was described: it was deallocated (26000), or a table it reads
// changed shape under it (0A000, "cached plan must not change result type"). A
// function can raise both codes, and a domain's check does so as early as Bind;
// what it did would be done twice. So the server's own routine is asked for, `R`,
// which no user can set and no language changes. (A PgBouncer that has lost the
// statement names no routine.)
@ __pgw_says_stale ( Vec u ) buf i off i end s code → b {
    : b gone != 0 ( nurl_str_eq code `26000` )
    ? | gone != 0 ( nurl_str_eq code `0A000` ) {} { ^ F }
    : ( Slice u ) b ( slice_from_vec [u] buf )
    : ~ i k off
    ~ < k end {
        : i field ( slice_byte b k )
        ? == field 0 { break } {}
        : i e ( _pgw_cstr_end b + k 1 end )
        ? == field 82 { ^ ( slice_bytes_eq ( slice_window [u] b + k 1 - e + k 1 ) ( slice_of_str ? gone `FetchPreparedStatement` `RevalidateCachedQuery` ) ) } {}
        = k + e 1
    }
    ^ gone
}

// RowDescription: the columns, with the format each will arrive in.
@ pgw_row_desc ( Vec u ) buf i off i end → ( Vec PgCol ) {
    : ( Slice u ) b ( slice_from_vec [u] buf )
    : i n ( pgw_u16 b off )
    : ( Vec PgCol ) cols ( vec_with_cap [PgCol] n )
    : ~ i k + off 2
    : ~ i c 0
    ~ & < c n < k end {
        : i e ( _pgw_cstr_end b k end )
        : String name ( _pgw_str b k e )
        // after the name: table oid(4) column(2) type oid(4) size(2) modifier(4) format(2)
        : i oid ( pgw_u32 b + e 7 )
        : i fmt ( pgw_u16 b + e 17 )
        ( vec_push [PgCol] cols @ PgCol { name oid fmt } )
        = k + e 19
        = c + c 1
    }
    ^ cols
}

// ParameterDescription: the type the server inferred for each `$n`.
@ pgw_param_desc ( Vec u ) buf i off i end → ( Vec i ) {
    : ( Slice u ) b ( slice_from_vec [u] buf )
    : i n ( pgw_u16 b off )
    : ( Vec i ) oids ( vec_with_cap [i] n )
    : ~ i k 0
    ~ & < k n <= + off + 2 * + k 1 4 end {
        ( vec_push [i] oids ( pgw_u32 b + off + 2 * k 4 ) )
        = k + k 1
    }
    ^ oids
}

// NotificationResponse.
: PgNote {
    String channel
    String payload
    i pid  // of the server process that sent it
}

@ pgw_notification ( Vec u ) buf i off i end → ?PgNote {
    : ( Slice u ) b ( slice_from_vec [u] buf )
    ? < - end off 6 { ^ @ ?PgNote { F } } {}
    : i name ( _pgw_cstr_end b + off 4 end )
    ? >= name - end 1 { ^ @ ?PgNote { F } } {}
    : i text ( _pgw_cstr_end b + name 1 end )
    ? != text - end 1 { ^ @ ?PgNote { F } } {}
    ^ @ ?PgNote { T @ PgNote { ( _pgw_str b + off 4 name ) ( _pgw_str b + name 1 text ) ( pgw_i32 b off ) } }
}

// ── the answer to one request ─────────────────────────────────────
// What the backend says between a request and its ReadyForQuery, folded
// as it arrives. rc: 0 ok, 3 the server reported an error (`err`), 1 the
// stream broke (a message out of place, a row of the wrong width). What
// only some answers carry — an error, a statement's parameter types — is
// absent until one does, so an answer costs its result's buffers alone.
: PgCollect {
    PgResult res
    ? ( Vec i ) param_oids  // ParameterDescription (a Describe of a statement)
    b described  // a RowDescription or NoData answered a Describe
    i rc  // 0 good, 1 the stream makes no sense, 3 the server's error, 4 never sent, 5 text is no longer UTF-8
    ? PgNotice err  // the ErrorResponse, when rc is 3
    i txn  // ReadyForQuery's status: 73 'I' idle, 84 'T' in a transaction, 69 'E' failed one
    b done
    i ended  // statements completed: 0 none, 1 some, 2 one whose work a rollback leaves in place, too (__pgw_stays)
    i copy  // a COPY began: 0 none, 1 from this side, 2 from the server
    b bound  // a BindComplete came: the statement may have run
    b stale  // the server found the prepared statement gone or out of date, and ran nothing
    i cut  // it was to be cut short: 0 no, 1 its time was up, 2 it was told to stop
}

// Whether the statement with this command tag did what a later rollback does
// not undo: it committed, or made or dropped a prepared statement.
@ __pgw_stays ( Slice u ) b i off i len → b {
    : ( Slice u ) tag ( slice_window [u] b off len )
    ? | == len 6 == len 19 { ^ | ( slice_bytes_eq tag ( slice_of_str `COMMIT` ) ) ( slice_bytes_eq tag ( slice_of_str `PREPARE TRANSACTION` ) ) } {}
    ? | | == len 7 == len 10 == len 14 { ^ | | ( slice_bytes_eq tag ( slice_of_str `PREPARE` ) ) ( slice_bytes_eq tag ( slice_of_str `DEALLOCATE` ) ) ( slice_bytes_eq tag ( slice_of_str `DEALLOCATE ALL` ) ) } {}
    ^ F
}

// A SELECT that answered without columns: SELECT … INTO, which made a table —
// or a query that selects nothing, which nobody writes.
@ _pgw_made_table PgCollect c → b {
    ? | != . . c res ncols 0 < . . c res tag_len 6 { ^ F } {}
    ^ ( slice_bytes_eq ( slice_window [u] ( slice_from_vec [u] . . c res data ) . . c res tag_off 6 ) ( slice_of_str `SELECT` ) )
}

@ pgw_collect_new → PgCollect { ^ ( pgw_collect_for ( pg_result_empty ) ) }

// An answer whose rows come in the columns `res` already has — a cached
// statement, executed without a Describe (pgw_result_with) — or in the
// columns its own RowDescription will say.
@ pgw_collect_for sink PgResult res → PgCollect {
    ^ @ PgCollect { res @ ?( Vec i ) { F # ( Vec i ) 0 } F 0 @ ?PgNotice { F # PgNotice 0 } 0 F 0 0 F F 0 }
}

// A ParameterStatus that says that text comes in another encoding than UTF-8
// from here on: somebody's SET did that, and every string would be read wrong.
@ pgw_other_text ( Vec u ) buf i off i end → b {
    : ( Slice u ) b ( slice_from_vec [u] buf )
    : i e ( _pgw_cstr_end b off end )
    ? ! ( slice_bytes_eq ( slice_window [u] b off - e off ) ( slice_of_str `client_encoding` ) ) { ^ F } {}
    ? >= + e 1 end { ^ T } {}
    : i z ( _pgw_cstr_end b + e 1 end )
    ^ ! ( slice_bytes_eq ( slice_window [u] b + e 1 - z + e 1 ) ( slice_of_str `UTF8` ) )
}

// One backend message, type `mtype`, body [off, end) of `buf`.
@ pgw_collect_feed inout PgCollect c i mtype ( Vec u ) buf i off i end → v {
    ? == mtype 68 {
        ( __pgw_data_row c buf off end )
        ^
    } {}
    ( _pgw_fold c mtype buf off end )
}

// Every message but a row, the ones that a COPY has, too. (Apart, so that a
// row's way from the buffer to the table is one function.)
@ _pgw_fold inout PgCollect c i mtype ( Vec u ) buf i off i end → v {
    ? == mtype 84 {
        // RowDescription: a new result set (the simple protocol runs each
        // statement of a script in turn; the last one's rows are kept).
        = . c res ( pgw_result_with ( arc_new [( Vec PgCol )] ( pgw_row_desc buf off end ) ) )
        = . c described T
        ^
    } {}
    ? == mtype 67 {
        // The tag goes onto the table's buffer, after the rows it counts.
        : i e ( _pgw_cstr_end ( slice_from_vec [u] buf ) off end )
        = . . c res tag_off ( vec_len [u] . . c res data )
        = . . c res tag_len - e off
        ( vec_extend_range [u] . . c res data buf off - e off )
        = . c ended ? | == . c ended 2 ( __pgw_stays ( slice_from_vec [u] buf ) off - e off ) 2 1
        ^
    } {}
    ? == mtype 90 {
        = . c txn ( slice_byte ( slice_from_vec [u] buf ) off )
        = . c done T
        ^
    } {}
    ? == mtype 69 {
        : PgNotice n ( pgw_notice buf off end )
        = . c stale & ! . c bound ( __pgw_says_stale buf off end ( string_data . n code ) )
        = . c err @ ?PgNotice { T n }
        = . c rc 3
        ^
    } {}
    ? == mtype 116 { = . c param_oids @ ?( Vec i ) { T ( pgw_param_desc buf off end ) } ^ } {}
    ? == mtype 50 { = . c bound T ^ } {}
    ? == mtype 110 { = . c described T ^ } {}
    ? == mtype 71 { = . c copy 1 ^ } {}
    ? == mtype 72 { = . c copy 2 ^ } {}
    ? & == mtype 83 ( pgw_other_text buf off end ) { = . c rc 5 ^ } {}
    // 49 ParseComplete, 51 CloseComplete, 73
    // EmptyQueryResponse, 115 PortalSuspended, 78 NoticeResponse, another
    // ParameterStatus, 65 NotificationResponse, 75 BackendKeyData: nothing
    // to fold.
}

// DataRow: the payload goes onto the table's buffer as one copy, and each
// field's span is read off the message.
@ __pgw_data_row inout PgCollect c ( Vec u ) buf i off i end → v {
    : ( Slice u ) b ( slice_from_vec [u] buf )
    : i nf ( pgw_u16 b off )
    ? != nf . . c res ncols {
        // (A row of another width than its RowDescription: a stream out of step.)
        ? == . c rc 0 { = . c rc 1 } {}
        ^
    } {}
    : i base ( vec_len [u] . . c res data )
    ( vec_extend_range [u] . . c res data buf off - end off )
    : ( Vec i ) spans . . c res spans
    : ~ i k + off 2
    : ~ i f 0
    ~ < f nf {
        : i len ( pgw_i32 b k )
        ? < len 0 {
            ( vec_push [i] spans 0 )
            ( vec_push [i] spans -1 )
            = k + k 4
        } {
            ? > + + k 4 len end {
                ? == . c rc 0 { = . c rc 1 } {}
                ^
            } {}
            ( vec_push [i] spans + base - + k 4 off )
            ( vec_push [i] spans len )
            = k + + k 4 len
        }
        = f + f 1
    }
    = . . c res nrows + . . c res nrows 1
}

// ── result accessors ──────────────────────────────────────────────
@ pg_result_ncols PgResult r → i { ^ . r ncols }

@ pg_result_nrows PgResult r → i { ^ . r nrows }

// CommandComplete's tag ("SELECT 3", "UPDATE 2", …).
@ pg_result_tag PgResult r → String {
    : String out ( string_with_cap . r tag_len )
    ? > . r tag_len 0 { ( string_push_window out ( slice_from_vec [u] . r data ) . r tag_off . r tag_len ) } {}
    ^ out
}

// The rows a command touched or returned — the tag's last number, 0 when
// it has none (CREATE TABLE).
@ pg_result_affected PgResult r → i {
    : ( Slice u ) b ( slice_window [u] ( slice_from_vec [u] . r data ) . r tag_off . r tag_len )
    : i n ( slice_len [u] b )
    : ~ i k n
    ~ & > k 0 & >= ( slice_byte b - k 1 ) 48 <= ( slice_byte b - k 1 ) 57 { = k - k 1 }
    ? == k n { ^ 0 } {}
    ^ ( slice_parse_int ( slice_window [u] b k - n k ) )
}

@ pg_result_col PgResult r i col → String {
    ?? ( vec_get [PgCol] ( _pg_cols r ) col ) { T c → ^ ( string_clone . c name ) F → ^ ( string_new ) }
}

// The column's type OID (PG_INT4, PG_TEXT, …), 0 out of range.
@ pg_result_col_type PgResult r i col → i {
    ?? ( vec_get [PgCol] ( _pg_cols r ) col ) { T c → ^ . c oid F → ^ 0 }
}

// The format the column's cells came in: 0 text, 1 binary (-1 out of range).
@ pg_result_col_fmt PgResult r i col → i {
    ?? ( vec_get [PgCol] ( _pg_cols r ) col ) { T c → ^ . c fmt F → ^ -1 }
}

// The index of the column called `name`, F when there is none.
@ pg_result_col_index PgResult r s name → ?i {
    : ( Vec PgCol ) cols ( _pg_cols r )
    : i n ( vec_len [PgCol] cols )
    : ~ i k 0
    ~ < k n {
        ? ( nurl_str_eq ( string_data . ( vec_at [PgCol] cols k ) name ) name ) { ^ @ ?i { T k } } {}
        = k + k 1
    }
    ^ @ ?i { F 0 }
}
