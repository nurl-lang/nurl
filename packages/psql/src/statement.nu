// packages/psql/src/statement.nu — statements with parameters: prepared, kept, run one
// at a time, in batches or through a portal.

$ `state.nu`
$ `pipeline.nu`
$ `line.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/net.nu`
$ `err.nu`
$ `config.nu`
$ `cancel.nu`
$ `pgwire.nu`
$ `query.nu`
$ `word.nu`
$ `stdlib/std/tls.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/arc.nu`

// ── extended query: parameters, binary cells, the statement cache ──
// `sql` with `$1 … $n` placeholders, `params` their values in order. The
// statement is prepared once per connection — Parse + Describe, the
// server inferring every parameter's type — and kept under its SQL text
// (the least recently used closed past the cache's bound); each run is one
// round trip: Bind (each value in the format its type takes best,
// pgw_param_fmt), Execute, Sync. Cells of the fixed-width types come
// binary, the rest as text.
% PgRun PgConn {
    @ pg_run PgConn self s sql PgArgs args → !PgResult PgError {
        : i effect ( _pg_effect sql )
        ? > effect 0 { ^ @ !PgResult PgError { F ( _pg_not_here effect ) } } {}
        ^ ( _pg_extended self sql args )
    }

    @ pg_query_many PgConn self s sql ( Vec ( Vec PgVal ) ) sets → !( Vec PgResult ) PgError {
        : i effect ( _pg_effect sql )
        ? > effect 0 { ^ @ !( Vec PgResult ) PgError { F ( _pg_not_here effect ) } } {}
        ^ ( _pg_many self sql sets )
    }
}

// A cheap hash of the SQL text (FNV-1a), compared before the text.
@ __pg_hash s sql → i {
    : ( Slice u ) b ( slice_of_str sql )
    : i n ( slice_len [u] b )
    : ~ i hsh -3750763034362895579
    : ~ i k 0
    ~ < k n { = hsh * ^^ hsh ( slice_byte b k ) 1099511628211 = k + k 1 }
    ^ hsh
}

@ __pg_stmt_find inout PgTx t s sql i hsh → i {
    : i n ( vec_len [PgStmt] . t stmts )
    : ~ i k 0
    ~ < k n {
        : PgStmt st ( vec_at [PgStmt] . t stmts k )
        ? & == . st hash hsh != 0 ( nurl_str_eq ( string_data . st sql ) sql ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// Drop cache entries until fewer than `keep` remain, least recently used
// first, a Close for each appended to the request being queued. A request
// queued earlier that runs one of them is ahead of its Close on the wire.
@ __pg_stmt_trim inout PgTx t i keep → v {
    ~ & > ( vec_len [PgStmt] . t stmts ) 0 >= ( vec_len [PgStmt] . t stmts ) keep {
        : i n ( vec_len [PgStmt] . t stmts )
        : ~ i old 0
        : ~ i k 1
        ~ < k n {
            ? < . ( vec_at [PgStmt] . t stmts k ) used . ( vec_at [PgStmt] . t stmts old ) used { = old k } {}
            = k + k 1
        }
        ?? ( vec_remove [PgStmt] . t stmts old ) {
            T gone → { ( pgw_close . t buf 83 ( string_data . gone name ) ) }
            F → {}
        }
    }
}

// Parse `sql` under that name; the answer has its parameters and columns.
@ _pg_describe PgConn h s name s sql → !PgCollect PgError {
    : ( Channel PgReply ) ch ( chan_new [PgReply] )
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    ? | . t broken . t copying {
        : PgError why ( _pg_shut t )
        ( locked_restore [PgTx] . h tx t )
        ^ @ !PgCollect PgError { F why }
    } {}
    ( pgw_parse . t buf name sql )
    ( pgw_describe . t buf 83 name )
    ( pgw_sync . t buf )
    : i id ( _pg_slot_plain t ch )
    : b drive ( _pg_claim t )
    ( locked_restore [PgTx] . h tx t )
    : PgCollect col ( _pg_wait h ch id drive )
    ? != . col rc 0 { ^ @ !PgCollect PgError { F ( _pg_fail col 0 ) } } {}
    ^ @ !PgCollect PgError { T col }
}

@ __pg_clock PgConn h → i {
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    : i now . t clock
    ( locked_restore [PgTx] . h tx t )
    ^ now
}

// Parse + Describe + Sync under `name`: the statement as the server sees
// it, the formats its results will be asked in decided from the columns.
@ __pg_prepare PgConn h s sql i seq → !PgStmt PgError {
    : String name ( _pg_stmt_name seq )
    : PgCollect col \ ( _pg_describe h ( string_data name ) sql )
    : i clock ( __pg_clock h )
    // The columns, each in the format it will be asked in.
    : ( Vec PgCol ) desc ( _pg_cols . col res )
    : i nc ( vec_len [PgCol] desc )
    : ( Vec PgCol ) cols ( vec_with_cap [PgCol] nc )
    : ( Vec i ) fmts ( vec_with_cap [i] nc )
    : ~ i nbin 0
    : ~ i k 0
    ~ < k nc {
        : PgCol d ( vec_at [PgCol] desc k )
        : i f ( pgw_result_fmt . d oid )
        = nbin + nbin f
        ( vec_push [PgCol] cols @ PgCol { ( string_clone . d name ) . d oid f } )
        ( vec_push [i] fmts f )
        = k + k 1
    }
    // Bind's codes: none when all are text, one when all are binary.
    : ( Vec i ) rfmts ( vec_new [i] )
    ? & > nbin 0 == nbin nc { ( vec_push [i] rfmts 1 ) } {
        ? > nbin 0 { ( vec_extend [i] rfmts fmts ) } {}
    }
    : ( Vec i ) poids ?? . col param_oids { T v → ( vec_clone [i] v ) F → ( vec_new [i] ) }
    ^ @ !PgStmt PgError { T @ PgStmt {
            ( string_from sql )
            ( __pg_hash sql )
            seq
            name
            poids
            ( arc_new [( Vec PgCol )] cols )
            rfmts
            clock
        } }
}

// Without a cache a run is one request that stands alone: the statement parsed
// again, without a name, with the types that were found out before, run in
// portal `portal` and its rows described anew. So it does not matter which server
// connection a pooler such as PgBouncer hands it to, nor what other requests
// did with the unnamed statement in between. The caller has put `args` between
// the two halves.
@ __pg_once_parse inout PgTx t s sql PgStmt st → v {
    // No cache any more: what it still holds goes too.
    ( __pg_stmt_trim t 1 )
    ( pgw_parse_typed . t buf sql . st param_oids )
}

@ __pg_once_run inout PgTx t s portal i max → v {
    ( pgw_describe . t buf 80 portal )
    ( pgw_execute . t buf portal max )
}

// Take statement `name` out of the cache, its Close queued: the request
// queued next — the same caller's fresh prepare — carries it.
@ __pg_forget PgConn h String name → v {
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    : i n ( vec_len [PgStmt] . t stmts )
    : ~ i at -1
    : ~ i k 0
    ~ < k n {
        ? ( string_eq . ( vec_at [PgStmt] . t stmts k ) name name ) { = at k } {}
        = k + k 1
    }
    ? >= at 0 { : ?PgStmt _gone ( vec_remove [PgStmt] . t stmts at ) } {}
    ( pgw_close . t buf 83 ( string_data name ) )
    ( locked_restore [PgTx] . h tx t )
}

// The protocol counts a statement's parameters in 16 bits.
: i PG_MAX_PARAMS 65535

@ __pg_too_many → PgError { ^ ( pg_error_text # PgErrKind PgMisuse `more than 65535 parameters in one statement; send an array, or fewer rows at a time` ) }

@ _pg_extended PgConn h s sql PgArgs args → !PgResult PgError { ^ ( _pg_open h `` 0 sql args ) }

// The same through the portal of that name, at most `max` rows of it (0: all).
// A result without a command tag has more to come: _pg_fetch.
@ _pg_open PgConn h s portal i max s sql PgArgs args → !PgResult PgError {
    ? > ( pgw_args_count args ) PG_MAX_PARAMS { ^ @ !PgResult PgError { F ( __pg_too_many ) } } {}
    : i hsh ( __pg_hash sql )
    : ~ i tries 0
    ~ T {
        : ( Channel PgReply ) ch ( chan_new [PgReply] )
        : ~ PgTx t ( locked_take [PgTx] . h tx )
        ? | . t broken . t copying {
            : PgError why ( _pg_shut t )
            ( locked_restore [PgTx] . h tx t )
            ^ @ !PgResult PgError { F why }
        } {}
        ? & == tries 0 ! ( _pg_begin_in t 0 ) {
            ( locked_restore [PgTx] . h tx t )
            ^ @ !PgResult PgError { F ( _pg_not_begun ) }
        } {}
        = . t clock + . t clock 1
        : i at ? > . t stmt_cap 0 ( __pg_stmt_find t sql hsh ) -1
        ? >= at 0 {
            // Cached: its run is queued under the same hold that found it,
            // so no Close a later request queues can overtake its Bind.
            : ~ PgStmt st ?? ( vec_remove [PgStmt] . t stmts at ) {
                T x → x
                F → {
                    ( locked_restore [PgTx] . h tx t )
                    ^ @ !PgResult PgError { F ( pg_error # PgErrKind PgProtocol ) }
                }
            }
            = . st used . t clock
            ( pgw_bind . t buf portal ( string_data . st name ) args . st param_oids . st rfmts )
            ( pgw_execute . t buf portal max )
            ( pgw_sync . t buf )
            : i id ( _pg_slot t ch . st cols )
            : i sseq . st seq
            ( vec_push [PgStmt] . t stmts st )
            : b drive ( _pg_claim t )
            ( locked_restore [PgTx] . h tx t )
            : PgCollect col ( _pg_wait h ch id drive )
            // A stale statement outside a transaction failed before it did
            // anything: close it, prepare it afresh and run it once more.
            ? & & == tries 0 == . col rc 3 & == . col txn 73 . col stale {
                = tries 1
                ( __pg_forget h ( _pg_stmt_name sseq ) )
            } {
                ? == . col rc 0 { ^ @ !PgResult PgError { T . col res } } {}
                ^ @ !PgResult PgError { F ( _pg_fail col ( _pg_kept col sql ) ) }
            }
        } {
            // Not cached: prepare under a name of its own (an unnamed
            // statement could be replaced by another request's Parse between
            // the two round trips), then run. No cache: __pg_once_parse.
            : b once <= . t stmt_cap 0
            : i seq ? once PG_ONCE . t stmt_seq
            ? once {} { = . t stmt_seq + seq 1 }
            ( locked_restore [PgTx] . h tx t )
            : PgStmt st \ ( __pg_prepare h sql seq )
            : ~ PgTx t2 ( locked_take [PgTx] . h tx )
            ? | . t2 broken . t2 copying {
                : PgError why ( _pg_shut t2 )
                // The server has the statement: kept, it is closed like any other.
                ? ! once { ( vec_push [PgStmt] . t2 stmts st ) } {}
                ( locked_restore [PgTx] . h tx t2 )
                ^ @ !PgResult PgError { F why }
            } {}
            ? once { ( __pg_once_parse t2 sql st ) } {}
            ( pgw_bind . t2 buf portal ( string_data . st name ) args . st param_oids . st rfmts )
            ? once { ( __pg_once_run t2 portal max ) } { ( pgw_execute . t2 buf portal max ) }
            : i id ? once ( _pg_slot_plain t2 ch ) ( _pg_slot t2 ch . st cols )
            // Into the cache — unless it has no room for any, or another
            // request prepared the same SQL meanwhile: then this one is
            // closed after its run, in the same request.
            ? once {} {
                ? & > . t2 stmt_cap 0 < ( __pg_stmt_find t2 sql hsh ) 0 {
                    ( __pg_stmt_trim t2 . t2 stmt_cap )
                    ( vec_push [PgStmt] . t2 stmts st )
                } {
                    ( pgw_close . t2 buf 83 ( string_data . st name ) )
                    ? <= . t2 stmt_cap 0 { ( __pg_stmt_trim t2 1 ) } {}
                }
            }
            ( pgw_sync . t2 buf )
            : b drive ( _pg_claim t2 )
            ( locked_restore [PgTx] . h tx t2 )
            : PgCollect col ( _pg_wait h ch id drive )
            ? == . col rc 0 { ^ @ !PgResult PgError { T . col res } } {}
            ^ @ !PgResult PgError { F ( _pg_fail col ( _pg_kept col sql ) ) }
        }
    }
    ^ @ !PgResult PgError { F ( pg_error # PgErrKind PgProtocol ) }
}

// The next `max` rows of an open portal, in the columns its first ones came in.
@ _pg_fetch PgConn h s portal i max ( Arc ( Vec PgCol ) ) cols → !PgResult PgError {
    : ( Channel PgReply ) ch ( chan_new [PgReply] )
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    ? | . t broken . t copying {
        : PgError why ( _pg_shut t )
        ( locked_restore [PgTx] . h tx t )
        ^ @ !PgResult PgError { F why }
    } {}
    ? ! ( _pg_begin_in t 0 ) {
        ( locked_restore [PgTx] . h tx t )
        ^ @ !PgResult PgError { F ( _pg_not_begun ) }
    } {}
    ( pgw_execute . t buf portal max )
    ( pgw_sync . t buf )
    : i id ( _pg_slot t ch cols )
    : b drive ( _pg_claim t )
    ( locked_restore [PgTx] . h tx t )
    : PgCollect col ( _pg_wait h ch id drive )
    ? == . col rc 0 { ^ @ !PgResult PgError { T . col res } } {}
    ^ @ !PgResult PgError { F ( _pg_fail col 0 ) }
}

// Close a portal. An error is a lost connection, and the portal is gone with it.
@ _pg_close_portal PgConn h s portal → v {
    : b _always ( _pg_begin h 2 )
    : ( Channel PgReply ) ch ( chan_new [PgReply] )
    : ~ PgTx t ( locked_take [PgTx] . h tx )
    // (A COPY has the connection to itself: the portal ends with the transaction.)
    ? | . t broken . t copying { ( locked_restore [PgTx] . h tx t ) ^ } {}
    ( pgw_close . t buf 80 portal )
    ( pgw_sync . t buf )
    : i id ( _pg_slot_plain t ch )
    : b drive ( _pg_claim t )
    ( locked_restore [PgTx] . h tx t )
    : PgCollect _col ( _pg_wait h ch id drive )
}

// ── many runs of one statement, pipelined ─────────────────────────
// `sql` once for each parameter set in `sets`, every run queued in one hold
// and so in one write: N runs cost one round trip for the lot, not N —
// what a request that needs N rows by key wants (TechEmpower's /queries).
// The statement cache is the same. Each run is its own request
// with its own Sync, so a failed run ends only itself: the results come
// back in the order of `sets`, and the call fails with the first run that
// did (the runs after it ran all the same). No sets, no results.
@ _pg_many PgConn h s sql ( Vec ( Vec PgVal ) ) sets → !( Vec PgResult ) PgError {
    : i n ( vec_len [( Vec PgVal )] sets )
    : ( Vec PgResult ) out ( vec_with_cap [PgResult] n )
    ? == n 0 { ^ @ !( Vec PgResult ) PgError { T out } } {}
    ~ set sets {
        ? > ( vec_len [PgVal] set ) PG_MAX_PARAMS { ^ @ !( Vec PgResult ) PgError { F ( __pg_too_many ) } } {}
    }
    : i hsh ( __pg_hash sql )
    : ~ i tries 0
    ~ T {
        // One channel for the lot: the answers come back in order.
        : ( Channel PgReply ) ch ( chan_new [PgReply] )
        : ~ PgTx t ( locked_take [PgTx] . h tx )
        ? | . t broken . t copying {
            : PgError why ( _pg_shut t )
            ( locked_restore [PgTx] . h tx t )
            ^ @ !( Vec PgResult ) PgError { F why }
        } {}
        ? & == tries 0 ! ( _pg_begin_in t 0 ) {
            ( locked_restore [PgTx] . h tx t )
            ^ @ !( Vec PgResult ) PgError { F ( _pg_not_begun ) }
        } {}
        = . t clock + . t clock 1
        : i at ? > . t stmt_cap 0 ( __pg_stmt_find t sql hsh ) -1
        ? >= at 0 {
            : ~ PgStmt st ?? ( vec_remove [PgStmt] . t stmts at ) {
                T x → x
                F → {
                    ( locked_restore [PgTx] . h tx t )
                    ^ @ !( Vec PgResult ) PgError { F ( pg_error # PgErrKind PgProtocol ) }
                }
            }
            = . st used . t clock
            : i first . t next_id
            : ~ i k 0
            ~ < k n {
                ( pgw_bind_vec . t buf `` ( string_data . st name ) ( vec_at [( Vec PgVal )] sets k ) . st param_oids . st rfmts )
                ( pgw_execute . t buf `` 0 )
                ( pgw_sync . t buf )
                : i _id ( _pg_slot t ch . st cols )
                = k + k 1
            }
            : i sseq . st seq
            ( vec_push [PgStmt] . t stmts st )
            : b drive ( _pg_claim t )
            ( locked_restore [PgTx] . h tx t )
            ?? ( __pg_wait_all h sql ch first n drive == tries 0 out ) {
                T retry → {
                    ? ! retry { ^ @ !( Vec PgResult ) PgError { T out } } {}
                    // A stale statement failed every run before any did
                    // anything: close it, prepare afresh, run them again.
                    = tries 1
                    ( __pg_forget h ( _pg_stmt_name sseq ) )
                }
                F e → { ^ @ !( Vec PgResult ) PgError { F e } }
            }
        } {
            : b once <= . t stmt_cap 0
            : i seq ? once PG_ONCE . t stmt_seq
            ? once {} { = . t stmt_seq + seq 1 }
            ( locked_restore [PgTx] . h tx t )
            : PgStmt st ?? ( __pg_prepare h sql seq ) {
                T x → x
                F e → { ^ @ !( Vec PgResult ) PgError { F e } }
            }
            : ~ PgTx t2 ( locked_take [PgTx] . h tx )
            ? | . t2 broken . t2 copying {
                : PgError why ( _pg_shut t2 )
                // The server has the statement: kept, it is closed like any other.
                ? ! once { ( vec_push [PgStmt] . t2 stmts st ) } {}
                ( locked_restore [PgTx] . h tx t2 )
                ^ @ !( Vec PgResult ) PgError { F why }
            } {}
            // Into the cache, as _pg_extended does — or, with no room or
            // a twin prepared meanwhile, closed by the last run, before its
            // Sync.
            : b keep & & ! once > . t2 stmt_cap 0 < ( __pg_stmt_find t2 sql hsh ) 0
            : i first . t2 next_id
            : ~ i k 0
            ~ < k n {
                ? once { ( __pg_once_parse t2 sql st ) } {}
                ( pgw_bind_vec . t2 buf `` ( string_data . st name ) ( vec_at [( Vec PgVal )] sets k ) . st param_oids . st rfmts )
                ? once { ( __pg_once_run t2 `` 0 ) } { ( pgw_execute . t2 buf `` 0 ) }
                ? & & ! once ! keep == k - n 1 {
                    ( pgw_close . t2 buf 83 ( string_data . st name ) )
                    ? <= . t2 stmt_cap 0 { ( __pg_stmt_trim t2 1 ) } {}
                } {}
                ( pgw_sync . t2 buf )
                : i _id ? once ( _pg_slot_plain t2 ch ) ( _pg_slot t2 ch . st cols )
                = k + k 1
            }
            ? keep {
                ( __pg_stmt_trim t2 . t2 stmt_cap )
                ( vec_push [PgStmt] . t2 stmts st )
            } {}
            : b drive ( _pg_claim t2 )
            ( locked_restore [PgTx] . h tx t2 )
            ?? ( __pg_wait_all h sql ch first n drive F out ) {
                T _ → { ^ @ !( Vec PgResult ) PgError { T out } }
                F e → { ^ @ !( Vec PgResult ) PgError { F e } }
            }
        }
    }
    ^ @ !( Vec PgResult ) PgError { F ( pg_error # PgErrKind PgProtocol ) }
}

// The answers to requests first … first + n - 1, queued on `ch` (`drive` T
// when the caller took the socket), every one waited for — a request
// nobody waits for could be handed the socket and strand it. Successes go
// into `out` in order until a run fails; then the first failure is the
// answer (F, its error kept as the connection's last). T T when the first
// run failed on a stale statement outside a transaction and `may_retry`:
// every run then failed the same way, before doing anything. The error speaks
// for the lot: outside a transaction a run that did not fail has committed,
// so one more go at all of them is not safe.
@ __pg_wait_all PgConn h s sql ( Channel PgReply ) ch i first i n b drive b may_retry ( Vec PgResult ) out → !b PgError {
    : ~ b failed F
    : ~ b partial F
    : ~ b in_txn F
    : ~ ? PgError ferr @ ?PgError { F }
    : ~ b stale F
    : ~ i k 0
    ~ < k n {
        : PgCollect col ( _pg_wait h ch + first k & drive == k 0 )
        ? == . col rc 0 {
            = partial T
            ? ! failed { ( vec_push [PgResult] out . col res ) } {}
        } {
            ? & & & may_retry == k 0 == . col rc 3 & == . col txn 73 . col stale { = stale T } {}
            : PgError e ( _pg_fail col ( _pg_kept col sql ) )
            ?? ( pg_err_retry e ) { PgRetryUnknown → { = partial T } _ → {} }
            ? ! failed {
                = failed T
                = in_txn == . col txn 69
                = ferr @ ?PgError { T e }
            } {}
        }
        = k + k 1
    }
    ? & stale ! partial { ^ @ !b PgError { T T } } {}
    ?? ferr { T e → { ^ @ !b PgError { F ? & partial ! in_txn ( pg_error_partial e ) e } } F → {} }
    ^ @ !b PgError { T F }
}
