// tv_path.nu — a call's result that a function lets go, on each way to its end, for the drop validator
//
// A result that no slot takes is released by its register, where its last use is:
//
//     %r = call T @f(…)
//     …
//     call void @__dropifv_T(i1 true, T %r)
//
// The walk of owners takes such a value up where it is released or handed on, so on a way that does
// neither it met no value, and missed none (AGORA-2217). Here each way from the call is followed: before
// a `ret`, and before a run comes to the call again, the value is released or goes somewhere. It goes
// with any line that names it but one that only looks: a call whose parameter there takes nothing over,
// by its summary, and the store of a copy for the panic journal. So a value that may have gone is not
// asked for further, and only one that nobody can have is called lost.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `util.nu`
$ `llvm_ir.nu`
$ `tv_core.nu`
$ `tv_copy.nu`

// A register whose value `f` loses on some way; empty for none. Asked of each that is let go by its name
// on another, and of each result of a call that is its caller's on every one (`mine`, of the call).
@ tl_lost TvCtx ctx LlFn f ( @ b s ) mine → String {
    // (each register that is released so)
    : ( HashMap String i ) let_go ( map_new [String i] )
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? ( string_starts_with l `  call void @__dropifv_` ) {
                : LlCall c ( ll_parse_call ( string_data l ) )
                ? && == 2 ( vec_len [String] . c raw_args ) ( nc_is ( string_trim ( vec_at [String] . c raw_args 0 ) ) `i1 true` ) {
                    ( ll_map_set let_go ( string_data ( ll_last_word ( string_data ( vec_at [String] . c raw_args 1 ) ) ) ) 1 )
                } {}
            } {}
            = j + j 1
        }
        = b + b 1
    }
    : ~ b read F
    : ~ ( HashMap String i ) copies ( map_new [String i] )
    : ~ ( Vec ( Vec i ) ) succs ( vec_new [( Vec i )] )
    = b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : s l ( string_data ( vec_at [String] ls j ) )
            : i at ( nurl_str_find l ` = call %` )
            : String r ? < at 0 ( string_new ) ( ll_first_word l )
            ? && >= at 0 | ( ll_map_has let_go ( string_data r ) ) ( mine ( string_data ( string_substr ( vec_at [String] ls j ) + at 3 ( string_len ( vec_at [String] ls j ) ) ) ) ) {
                ? ! read { = read T = copies ( tj_copies f ) = succs ( tl_succs f ) } {}
                ? ( __tl_loses ctx f succs copies r b j ) { ^ r } {}
            } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ ( string_new )
}

@ tl_succs LlFn f → ( Vec ( Vec i ) ) {
    : ( HashMap String i ) ix ( map_new [String i] )
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) { ( ll_map_set ix ( string_data . ( vec_at [LlBlock] . f blocks b ) label ) b ) = b + b 1 }
    : ( Vec ( Vec i ) ) out ( vec_new [( Vec i )] )
    = b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ( Vec i ) to ( vec_new [i] )
        : i n ( vec_len [String] ls )
        ? > n 0 {
            : s l ( string_data ( vec_at [String] ls - n 1 ) )
            ?? ( ll_br l ) {
                T x → { ( vec_push [i] to ( ll_map_get ix ( string_data x ) ) ) }
                F → {
                    : LlBrCond bc ( ll_br_cond l )
                    ? . bc ok {
                        ( vec_push [i] to ( ll_map_get ix ( string_data . bc t_lab ) ) )
                        ( vec_push [i] to ( ll_map_get ix ( string_data . bc e_lab ) ) )
                    } {}
                }
            }
        } {}
        ( vec_push [( Vec i )] out to )
        = b + b 1
    }
    ^ out
}

// Is there a way from line `j0` of block `b0`, which makes `r`, to a `ret` or to that line again on which
// `r` is neither released nor goes anywhere?
@ __tl_loses TvCtx ctx LlFn f ( Vec ( Vec i ) ) succs ( HashMap String i ) copies String r i b0 i j0 → b {
    : ( Vec b ) seen ( vec_zeroed [b] ( vec_len [LlBlock] . f blocks ) )
    : ( Vec i ) work ( vec_new [i] )
    ( vec_push [i] work b0 )
    : ~ b first T
    ~ > ( vec_len [i] work ) 0 {
        : i b ?? ( vec_pop [i] work ) { T y → y F → 0 }
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j ? first + j0 1 0
        = first F
        : ~ b held T
        ~ && held < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? && == b b0 == j j0 { ^ T } {}
            ? ( string_starts_with l `  ret ` ) { ^ ! ( ll_has_reg_tok ( string_data l ) ( string_data r ) ) } {}
            ? ( ll_has_reg_tok ( string_data l ) ( string_data r ) ) { = held ( __tl_looks ctx copies l r F ) } {}
            = j + j 1
        }
        ? held {
            : ( Vec i ) to ( vec_at [( Vec i )] succs b )
            : ~ i k 0
            ~ < k ( vec_len [i] to ) {
                : i x ( vec_at [i] to k )
                ? < x 0 {} { ? ! ( vec_at [b] seen x ) { ( vec_set [b] seen x T ) ( vec_push [i] work x ) } {} }
                = k + k 1
            }
        } {}
    }
    ^ F
}

// Does line `l`, which names `r`, leave its value where it is? (`closure`: a parameter that keeps one, and is
// no `sink`, keeps a copy of its environment: what it was given is the caller's yet. Not of one in a value
// that is given: that goes with it.)
@ __tl_looks TvCtx ctx ( HashMap String i ) copies String l String r b closure → b {
    : LlStore st ( ll_parse_store ( string_data l ) )
    ? == . st status 1 { ^ && ( string_eq . st val r ) ( ll_map_has copies ( string_data . st ptr ) ) } {}
    : LlCall c ( ll_parse_call ( string_data l ) )
    ? ! && && . c is_call . c has_callee ( string_starts_with . c callee `@__nurl_fn.` ) { ^ F } {}
    : String nm ( string_substr . c callee 1 - ( string_len . c callee ) 1 )
    ? ! ( ll_map_has . ctx known_fn ( string_data nm ) ) { ^ F } {}
    // (a value handed back that may be the argument has it from there)
    ? && | ( string_contains l ` call %` ) ( string_contains l ` call {` ) | ( ll_map_has . ctx lend_of ( string_data nm ) ) ( ll_map_has . ctx ret_dyn ( string_data nm ) ) { ^ F } {}
    : i si ( ll_map_get . ctx sink_of ( string_data nm ) )
    ? < si 0 { ^ T } {}
    : ( Vec i ) ix ( vec_at [( Vec i )] . ctx sink_idxs si )
    : ~ i k 0
    ~ < k ( vec_len [i] ix ) {
        : i at ( vec_at [i] ix k )
        ? | < at 0 >= at ( vec_len [String] . c raw_args ) { ^ F } {}
        : b kept && && closure ( string_contains ( vec_at [String] . c raw_args at ) `)*, i8* } %` ) ( tv_vec_has_i ( vec_at [( Vec i )] . ctx keep_idxs si ) at )
        ? && ! kept ( ll_has_reg_tok ( string_data ( vec_at [String] . c raw_args at ) ) ( string_data r ) ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// The environment of a closure is a block that one owner lets go, by its address:
//
//     %e = call i8* @nurl_malloc(…)
//     store i64 ptrtoint (… @__cenv_vt.<closure> …), i64* %v        (its first word)
//     %c = insertvalue { …, i8* } …, i8* %e, 1
//     … %c called, or lent to a call …
//     call void @nurl_closure_drop(i8* %e)
//
// The walk of owners follows none, but in the forms it knows (tv.nu, tv_put.nu). Of the others two things
// are asked here (AGORA-2218): what is let go by a register is not named by it, or by what was made of
// it, again; and one that `f` makes, copies, or is given by a call for its own (AGORA-2221), is let go, or
// goes somewhere, on each way.

// What `f` does wrong with an environment; empty for nothing found. (`mine`, of a call: is its result the
// caller's on every one?)
@ tl_env TvCtx ctx LlFn f ( @ b s ) mine inout b has → s {
    // (the registers let go so, and those of a block that is given an environment's first word)
    : ( HashMap String i ) let_go ( map_new [String i] )
    : ~ b makes F
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? ( __tl_lets_env_go l ) { ( ll_map_set let_go ( string_data ( __tl_env_of l ) ) 1 ) } {}
            ? && ! makes && ( string_starts_with l `  store i64 ptrtoint (` ) ( string_contains l ` @__cenv_vt.` ) { = makes T } {}
            ? && ! makes ( tl_gives_env l mine ) { = makes T } {}
            = j + j 1
        }
        = b + b 1
    }
    = has makes
    ? && ! makes == 0 ( map_len [String i] let_go ) { ^ `` } {}
    : ( HashMap String i ) copies ( tj_copies f )
    : ( Vec ( Vec i ) ) succs ( tl_succs f )
    = b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? ( __tl_lets_env_go l ) {
                : String e ( __tl_env_of l )
                ? ( __tl_named_after f succs ( tl_made_of f e ) e b j ) { ^ `a closure's environment let go twice, or used after` } {}
            } {}
            : b gives && makes ( tl_gives_env l mine )
            ? && makes | gives ( string_contains l ` = call i8* @nurl_malloc(` ) {
                : String e ( ll_first_word ( string_data l ) )
                : ( HashMap String i ) of ( tl_made_of f e )
                ? && | gives ( tl_is_env f of ) ( __tl_env_lost ctx f succs copies of b j ) { ^ `a closure's environment let go on no way, or not on each` } {}
                ? && && > ( map_len [String i] let_go ) 0 | gives ( tl_is_env f of ) ( __tl_let_go_again ctx f succs copies of e ) { ^ `a closure's environment let go twice, or used after` } {}
            } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ ``
}

// Is the environment `e` let go by its name on a way from a line that put it into memory that is
// not the frame's: an environment that holds it, a container? (A call that is given it may hand it back.)
@ __tl_let_go_again TvCtx ctx LlFn f ( Vec ( Vec i ) ) succs ( HashMap String i ) copies ( HashMap String i ) of String e → b {
    : ( Vec b ) marks ( ll_marks of )
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? && && ( ll_names_marked ( string_data l ) of marks ) ! ( __tl_lets_env_go l ) ! ( tl_env_stays ctx copies of l ) {
                : LlStore st ( ll_parse_store ( string_data l ) )
                ? && == . st status 1 ! ( tl_alloca f . st ptr ) { ? ( __tl_lets_go_past f succs of e b j ) { ^ T } {} } {}
            } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ F
}

// Past line `j0` of block `b0`, does a run come to a line that lets go what is of `of`, before one that makes
// `e` anew?
@ __tl_lets_go_past LlFn f ( Vec ( Vec i ) ) succs ( HashMap String i ) of String e i b0 i j0 → b {
    : ( Vec b ) seen ( vec_zeroed [b] ( vec_len [LlBlock] . f blocks ) )
    : ( Vec i ) work ( vec_new [i] )
    ( vec_push [i] work b0 )
    : ~ b first T
    ~ > ( vec_len [i] work ) 0 {
        : i b ?? ( vec_pop [i] work ) { T y → y F → 0 }
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j ? first + j0 1 0
        = first F
        : ~ b on T
        ~ && on < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? && ( __tl_lets_env_go l ) ( ll_map_has of ( string_data ( __tl_env_of l ) ) ) { ^ T } {}
            ? && ( string_starts_with l `  %` ) ( string_eq ( ll_first_word ( string_data l ) ) e ) { = on F } {}
            = j + j 1
        }
        ? on {
            : ( Vec i ) to ( vec_at [( Vec i )] succs b )
            : ~ i k 0
            ~ < k ( vec_len [i] to ) {
                : i x ( vec_at [i] to k )
                ? < x 0 {} { ? ! ( vec_at [b] seen x ) { ( vec_set [b] seen x T ) ( vec_push [i] work x ) } {} }
                = k + k 1
            }
        } {}
    }
    ^ F
}

// Is `l` a call that gives an environment, or a closure with one, that is the caller's?
@ tl_gives_env String l ( @ b s ) mine → b {
    ? ! ( string_starts_with l `  %` ) { ^ F } {}
    // (most lines that make a register are no call: told by one look)
    : i cl ( nurl_str_find ( string_data l ) ` = call ` )
    ? || < cl 0 && != ( string_get l + cl 8 ) 105 != ( string_get l + cl 8 ) 123 { ^ F } {}
    ? >= ( nurl_str_find ( string_data l ) ` = call i8* @` ) 0 {
        ^ | ( string_contains l ` = call i8* @nurl_closure_own_copy(` ) | ( string_contains l ` = call i8* @nurl_closure_clone(` ) ( string_contains l ` = call i8* @__nurl_clo_cloneif(` )
    } {}
    : i at ( nurl_str_find ( string_data l ) ` = call { ` )
    ? < at 0 { ^ F } {}
    // (one that a closure gives is the caller's: it has no summary to say another thing)
    ? ( string_contains l `)*, i8* } %` ) { ^ < ( nurl_str_find ( string_data l ) ` @` ) 0 } {}
    : i n ( nurl_str_find ( string_data l ) `)*, i8* } @__nurl_fn.` )
    // (from the name on: the type has a parenthesis of its own)
    ^ && >= n 0 ( mine ( string_data ( string_substr l + n 9 ( string_len l ) ) ) )
}

@ __tl_lets_env_go String l → b { ^ ( string_starts_with l `  call void @nurl_closure_drop(i8* %` ) }

@ __tl_env_of String l → String {
    : i a ( nurl_str_find ( string_data l ) `(i8* %` )
    ^ ( string_substr l + a 5 - - ( string_len l ) + a 5 1 )
}

// The registers made of `e`: 1, itself or an address in its block; 2, a closure that has it.
@ tl_made_of LlFn f String e → ( HashMap String i ) {
    : ( HashMap String i ) of ( map_new [String i] )
    ( ll_map_set of ( string_data e ) 1 )
    : ~ b more T
    ~ more {
        = more F
        : ( Vec b ) marks ( ll_marks of )
        : ~ i b 0
        ~ < b ( vec_len [LlBlock] . f blocks ) {
            : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
            : ~ i j 0
            ~ < j ( vec_len [String] ls ) {
                : s l ( string_data ( vec_at [String] ls j ) )
                ? ( ll_names_marked l of marks ) {
                    : i way ? | >= ( nurl_str_find l ` = bitcast ` ) 0 >= ( nurl_str_find l ` = getelementptr ` ) 0 1 ? | >= ( nurl_str_find l ` = insertvalue ` ) 0 >= ( nurl_str_find l ` = extractvalue ` ) 0 2 0
                    : String r ( ll_first_word l )
                    ? && > way 0 ! ( ll_map_has of ( string_data r ) ) { ( ll_map_set of ( string_data r ) way ) = more T } {}
                } {}
                = j + j 1
            }
            = b + b 1
        }
    }
    ^ of
}

// Is the block an environment: is `@__cenv_vt.<closure>` stored in it?
@ tl_is_env LlFn f ( HashMap String i ) of → b {
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? && && ( string_starts_with l `  store i64 ptrtoint (` ) ( string_contains l ` @__cenv_vt.` ) ( ll_map_has of ( string_data ( ll_last_word ( string_data l ) ) ) ) { ^ T } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ F
}

// Past line `j0` of block `b0`, which lets `e` go, does a run come to a line that names it, or what was
// made of it, before one that makes it anew?
@ __tl_named_after LlFn f ( Vec ( Vec i ) ) succs ( HashMap String i ) of String e i b0 i j0 → b {
    : ( Vec b ) marks ( ll_marks of )
    : ( Vec b ) seen ( vec_zeroed [b] ( vec_len [LlBlock] . f blocks ) )
    : ( Vec i ) work ( vec_new [i] )
    ( vec_push [i] work b0 )
    : ~ b first T
    ~ > ( vec_len [i] work ) 0 {
        : i b ?? ( vec_pop [i] work ) { T y → y F → 0 }
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j ? first + j0 1 0
        = first F
        : ~ b on T
        ~ && on < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? ( ll_names_marked ( string_data l ) of marks ) {
                ? ( string_eq ( ll_first_word ( string_data l ) ) e ) { = on F } {
                    // (the journal's own slot of it, taken out after)
                    ? ! ( string_contains l `@nurl_journal_` ) { ^ T } {}
                }
            } {}
            = j + j 1
        }
        ? on {
            : ( Vec i ) to ( vec_at [( Vec i )] succs b )
            : ~ i k 0
            ~ < k ( vec_len [i] to ) {
                : i x ( vec_at [i] to k )
                ? < x 0 {} { ? ! ( vec_at [b] seen x ) { ( vec_set [b] seen x T ) ( vec_push [i] work x ) } {} }
                = k + k 1
            }
        } {}
    }
    ^ F
}

// Is there a way from line `j0` of block `b0`, which makes the environment, to a `ret` or to that line
// again on which it is neither let go nor goes anywhere?
@ __tl_env_lost TvCtx ctx LlFn f ( Vec ( Vec i ) ) succs ( HashMap String i ) copies ( HashMap String i ) of i b0 i j0 → b {
    : ( Vec b ) marks ( ll_marks of )
    : ( Vec b ) seen ( vec_zeroed [b] ( vec_len [LlBlock] . f blocks ) )
    : ( Vec i ) work ( vec_new [i] )
    ( vec_push [i] work b0 )
    : ~ b first T
    ~ > ( vec_len [i] work ) 0 {
        : i b ?? ( vec_pop [i] work ) { T y → y F → 0 }
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j ? first + j0 1 0
        = first F
        : ~ b held T
        ~ && held < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? && == b b0 == j j0 { ^ T } {}
            : b named ( ll_names_marked ( string_data l ) of marks )
            ? ( string_starts_with l `  ret ` ) { ^ ! named } {}
            ? named { = held ( tl_env_stays ctx copies of l ) } {}
            = j + j 1
        }
        ? held {
            : ( Vec i ) to ( vec_at [( Vec i )] succs b )
            : ~ i k 0
            ~ < k ( vec_len [i] to ) {
                : i x ( vec_at [i] to k )
                ? < x 0 {} { ? ! ( vec_at [b] seen x ) { ( vec_set [b] seen x T ) ( vec_push [i] work x ) } {} }
                = k + k 1
            }
        } {}
    }
    ^ F
}

// Is line `l`, which names the environment or what was made of it, one whose way with it is known: another
// name of it that tl_made_of follows, a load, a store, a call, a return? A `select`, a `phi`, a comparison, a
// number made of it: what has it after is not told, and it is no hand-over either.
@ tl_env_read ( HashMap String i ) of String l → b {
    ? | ( string_starts_with l `  store ` ) ( string_starts_with l `  ret ` ) { ^ T } {}
    ? && ( string_starts_with l `  %` ) ( ll_map_has of ( string_data ( ll_first_word ( string_data l ) ) ) ) { ^ T } {}
    ? | ( string_contains l ` = extractvalue ` ) ( string_contains l ` = load ` ) { ^ T } {}
    : LlCall c ( ll_parse_call ( string_data l ) )
    ^ && . c is_call . c has_callee
}

// Does line `l`, which names the environment or what was made of it, leave it with `f`?
@ tl_env_stays TvCtx ctx ( HashMap String i ) copies ( HashMap String i ) of String l → b {
    ? && ( string_starts_with l `  %` ) ( ll_map_has of ( string_data ( ll_first_word ( string_data l ) ) ) ) { ^ T } {}
    : LlStore st ( ll_parse_store ( string_data l ) )
    ? == . st status 1 {
        // (put in it, or a copy for the journal; else it goes)
        ^ ? ( ll_map_has of ( string_data . st val ) ) ( ll_map_has copies ( string_data . st ptr ) ) == 1 ( ll_map_get of ( string_data . st ptr ) )
    } {}
    // (a store of a type that is not read, a pointer to a number: put in it, where it is named last alone)
    ? ( string_starts_with l `  store ` ) {
        : ( Vec String ) rs ( vec_new [String] )
        ( ll_find_regs ( string_data l ) rs )
        : ~ i n 0
        : ~ i k 0
        ~ < k ( vec_len [String] rs ) { ? ( ll_map_has of ( string_data ( vec_at [String] rs k ) ) ) { = n + n 1 } {} = k + k 1 }
        ^ && == n 1 == 1 ( ll_map_get of ( string_data ( ll_last_word ( string_data l ) ) ) )
    } {}
    ? || ( string_contains l ` @nurl_journal_` ) | ( string_contains l ` @nurl_closure_adopt(` ) ( string_contains l ` @nurl_closure_adopt_in(` ) { ^ T } {}
    // (a member of it read, or a load out of it)
    ? | ( string_contains l ` = extractvalue ` ) ( string_contains l ` = load ` ) { ^ ( string_contains l ` = load ` ) } {}
    : LlCall c ( ll_parse_call ( string_data l ) )
    ? ! && . c is_call . c has_callee { ^ F } {}
    // (called; or copied, which leaves it)
    ? | ( string_starts_with . c callee `%` ) | ( string_contains l `@nurl_closure_clone(` ) ( string_contains l `@nurl_closure_own_copy(` ) { ^ T } {}
    : ( Vec String ) ks ( map_keys [String i] of )
    : ~ i k 0
    ~ < k ( vec_len [String] ks ) {
        ? && ( ll_has_reg_tok ( string_data l ) ( string_data ( vec_at [String] ks k ) ) ) ! ( __tl_looks ctx copies l ( vec_at [String] ks k ) T ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// A closure that a name holds has a mark beside it, which says whether the environment is the name's:
//
//     store { …, i8* } %c, { …, i8* }* %slot
//     store i8* %x, i8** %mark                   null, where it is not
//     …
//     %s = select i1 <the mark is not null>, i8* <%slot's environment>, i8* null
//     store i8* null, i8** %mark
//     call void @nurl_closure_drop(i8* %s)
//
// The walk reads the mark as a drop flag by that release (__tv_clo_norm); with none in sight nobody asked
// what it had said. So from where a mark is set, each way comes to a release of what the slot has, or to
// a line that hands it on, before the mark is cleared, set again, or the function ends (AGORA-2221).
@ tl_mark_lost TvCtx ctx LlFn f → b {
    : ( HashMap String i ) copies ( map_new [String i] )
    : ~ ( Vec ( Vec i ) ) succs ( vec_new [( Vec i )] )
    : ~ b read F
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 1
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            // (a register put in a mark: with the closure put in a slot by the line before, or read out of
            // that slot, where the closure was taken out of memory)
            ? ( string_starts_with l `  store i8* %` ) {
                : LlStore st ( ll_parse_store ( string_data l ) )
                : String cs ? == . st status 1 ( __tl_slot_of_mark f ls j . st val ) ( string_new )
                ? && > ( string_len cs ) 0 && ( tl_alloca f . st ptr ) ( tl_alloca f cs ) {
                    ? ! read { = read T = succs ( tl_succs f ) } {}
                    ? ( __tl_mark_loses ctx f succs copies . st ptr cs b j ) { ^ T } {}
                } {}
            } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ F
}

// The slot of the closure whose environment `x` line `j` puts in a mark; empty where it is not told.
@ __tl_slot_of_mark LlFn f ( Vec String ) ls i j String x → String {
    : LlStore cs ( ll_parse_store ( string_data ( vec_at [String] ls - j 1 ) ) )
    ? && == . cs status 1 ( string_ends_with . cs ty `)*,i8*}` ) { ^ ( string_clone . cs ptr ) } {}
    // (`%v = load C, ptr %slot`, `%x = extractvalue C %v, 1`)
    : String m ( __tl_line_of ls j x )
    ? ! && ( string_contains m ` = extractvalue { ` ) ( string_ends_with m `, 1` ) { ^ ( string_new ) } {}
    : LlLoad ld ( ll_parse_load ( string_data ( __tl_line_of ls j ( ll_last_word ( string_data ( string_substr m 0 - ( string_len m ) 3 ) ) ) ) ) )
    ^ ? && == . ld status 1 ( string_ends_with . ld ty `)*,i8*}` ) ( string_clone . ld ptr ) ( string_new )
}

// The line above `j` in `ls` that makes `r`; empty for none.
@ __tl_line_of ( Vec String ) ls i j String r → String {
    : ~ i k - j 1
    ~ >= k 0 {
        : String l ( vec_at [String] ls k )
        ? && ( string_starts_with l `  %` ) ( string_eq ( ll_first_word ( string_data l ) ) r ) { ^ ( string_clone l ) } {}
        = k - k 1
    }
    ^ ( string_new )
}

@ tl_alloca LlFn f String p → b {
    ? == 0 ( vec_len [LlBlock] . f blocks ) { ^ F } {}
    : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks 0 ) lines
    : ~ i j 0
    ~ < j ( vec_len [String] ls ) {
        : LlAlloca pa ( ll_parse_alloca ( string_data ( vec_at [String] ls j ) ) )
        ? && == . pa status 1 ( string_eq . pa reg p ) { ^ T } {}
        = j + j 1
    }
    ^ F
}

// From line `j0` of block `b0`, which sets `mark`: is there such a way that meets neither?
@ __tl_mark_loses TvCtx ctx LlFn f ( Vec ( Vec i ) ) succs ( HashMap String i ) copies String mark String slot i b0 i j0 → b {
    // (what is read out of the slot, and what is made of that)
    : ( HashMap String i ) of ( map_new [String i] )
    ( ll_map_set of ( string_data slot ) 1 )
    // (…and what was put in the two: nurlc reads a parameter by its own name)
    : LlStore env ( ll_parse_store ( string_data ( vec_at [String] . ( vec_at [LlBlock] . f blocks b0 ) lines j0 ) ) )
    : LlStore clo ( ll_parse_store ( string_data ( vec_at [String] . ( vec_at [LlBlock] . f blocks b0 ) lines - j0 1 ) ) )
    ( ll_map_set of ( string_data . env val ) 2 )
    ? && && == . clo status 1 ( string_eq . clo ptr slot ) ( ll_is_reg ( string_data . clo val ) ) { ( ll_map_set of ( string_data . clo val ) 2 ) } {}
    : ~ b more T
    ~ more {
        = more F
        : ( Vec b ) marks ( ll_marks of )
        : ~ i b 0
        ~ < b ( vec_len [LlBlock] . f blocks ) {
            : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
            : ~ i j 0
            ~ < j ( vec_len [String] ls ) {
                : String l ( vec_at [String] ls j )
                ? && ( __tl_reads_on l ) ( ll_names_marked ( string_data l ) of marks ) {
                    : String r ( ll_first_word ( string_data l ) )
                    ? ! ( ll_map_has of ( string_data r ) ) { ( ll_map_set of ( string_data r ) 2 ) = more T } {}
                } {}
                = j + j 1
            }
            = b + b 1
        }
    }
    : ( Vec b ) marks ( ll_marks of )
    : ( Vec b ) seen ( vec_zeroed [b] ( vec_len [LlBlock] . f blocks ) )
    : ( Vec i ) work ( vec_new [i] )
    ( vec_push [i] work b0 )
    : ~ b first T
    ~ > ( vec_len [i] work ) 0 {
        : i b ?? ( vec_pop [i] work ) { T y → y F → 0 }
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j ? first + j0 1 0
        = first F
        : ~ b held T
        ~ && held < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            : b named ( ll_names_marked ( string_data l ) of marks )
            ? ( string_starts_with l `  ret ` ) { ^ ! named } {}
            ? named { = held ( __tl_slot_stays ctx copies of slot l ) } {
                ? ( ll_has_reg_tok ( string_data l ) ( string_data mark ) ) {
                    : LlStore st ( ll_parse_store ( string_data l ) )
                    ? && == . st status 1 ( string_eq . st ptr mark ) {
                        // (cleared first, and let go on the next line: the release is looked for)
                        ^ ! ( __tl_goes_in ctx copies of slot ls + j 1 )
                    } {
                        // (its address goes to another: what that does is not read)
                        ? ! | == . ( ll_parse_load ( string_data l ) ) status 1 ( string_contains l `@nurl_journal_` ) { = held F } {}
                    }
                } {}
            }
            = j + j 1
        }
        ? held {
            : ( Vec i ) to ( vec_at [( Vec i )] succs b )
            : ~ i k 0
            ~ < k ( vec_len [i] to ) {
                : i x ( vec_at [i] to k )
                ? < x 0 {} { ? ! ( vec_at [b] seen x ) { ( vec_set [b] seen x T ) ( vec_push [i] work x ) } {} }
                = k + k 1
            }
        } {}
    }
    ^ F
}

// Does the closure go in what is left of the block `ls`, from line `j0` on?
@ __tl_goes_in TvCtx ctx ( HashMap String i ) copies ( HashMap String i ) of String slot ( Vec String ) ls i j0 → b {
    : ( Vec b ) marks ( ll_marks of )
    : ~ i j j0
    ~ < j ( vec_len [String] ls ) {
        : String l ( vec_at [String] ls j )
        ? && ( ll_names_marked ( string_data l ) of marks ) ! ( __tl_slot_stays ctx copies of slot l ) { ^ T } {}
        = j + j 1
    }
    ^ F
}

@ __tl_reads_on String l → b {
    ? ! ( string_starts_with l `  %` ) { ^ F } {}
    ^ || || ( string_contains l ` = load ` ) ( string_contains l ` = extractvalue ` ) || ( string_contains l ` = select ` ) ( string_contains l ` = bitcast ` )
}

// Does line `l`, which names the slot or what was read out of it, leave the closure there?
@ __tl_slot_stays TvCtx ctx ( HashMap String i ) copies ( HashMap String i ) of String slot String l → b {
    ? | ( __tl_reads_on l ) ( string_contains l ` = icmp ` ) { ^ T } {}
    : LlStore st ( ll_parse_store ( string_data l ) )
    ? == . st status 1 { ^ ! ( ll_map_has of ( string_data . st val ) ) } {}
    ? | ( string_contains l `@nurl_journal_` ) | ( string_contains l `@nurl_closure_clone(` ) ( string_contains l `@nurl_closure_own_copy(` ) { ^ T } {}
    // (its code with another environment is another closure)
    ? && ( string_contains l ` = insertvalue { ` ) ( string_ends_with l `, 1` ) {
        : String x ( ll_last_word ( string_data ( string_substr l 0 - ( string_len l ) 3 ) ) )
        ^ && ( ll_is_reg ( string_data x ) ) ! ( ll_map_has of ( string_data x ) )
    } {}
    : LlCall c ( ll_parse_call ( string_data l ) )
    ? ! && . c is_call . c has_callee { ^ F } {}
    // (called)
    ? ( string_starts_with . c callee `%` ) { ^ T } {}
    : ( Vec String ) ks ( map_keys [String i] of )
    : ~ i k 0
    ~ < k ( vec_len [String] ks ) {
        ? && ( ll_has_reg_tok ( string_data l ) ( string_data ( vec_at [String] ks k ) ) ) ! ( __tl_looks ctx copies l ( vec_at [String] ks k ) T ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// A slot that `@__dropif_T(i1 …, ptr %s)` has let go holds nothing that is the function's: what was in it is
// released, or had gone before. The walk of owners follows each load of it; here it is asked that no call is
// given its address either, on any way from there, before another value is put in it whole. A slot of
// which that is not so; empty for none (AGORA-2221).
@ tl_given_after LlFn f → String {
    : ~ ( Vec ( Vec i ) ) succs ( vec_new [( Vec i )] )
    : ~ b read F
    // (the slots whose address a call other than a release is given: few functions have both)
    : ( HashMap String i ) given ( map_new [String i] )
    : ( Vec String ) gone ( vec_new [String] )
    : ( Vec i ) gb ( vec_new [i] )
    : ( Vec i ) gj ( vec_new [i] )
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? ( string_starts_with l `  call void @__dropif_` ) {
                ( vec_push [String] gone ( __tl_dropped l ) )
                ( vec_push [i] gb b )
                ( vec_push [i] gj j )
            } {}
            = j + j 1
        }
        = b + b 1
    }
    : ~ i k 0
    ~ < k ( vec_len [String] gone ) { ( ll_map_set given ( string_data ( vec_at [String] gone k ) ) 0 ) = k + k 1 }
    ? == 0 ( map_len [String i] given ) { ^ ( string_new ) } {}
    : ( Vec b ) marks ( ll_marks given )
    : ~ b any F
    = b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? && ( string_contains l `call ` ) && ! ( __tl_no_use l ) ( ll_names_marked ( string_data l ) given marks ) { = any T } {}
            = j + j 1
        }
        = b + b 1
    }
    ? ! any { ^ ( string_new ) } {}
    = k 0
    ~ < k ( vec_len [String] gone ) {
        : String s ( vec_at [String] gone k )
        ? ! read { = read T = succs ( tl_succs f ) } {}
        ? ( __tl_given_on f succs s ( vec_at [i] gb k ) ( vec_at [i] gj k ) ) { ^ ( string_clone s ) } {}
        = k + k 1
    }
    ^ ( string_new )
}

// A call that leaves a slot as it is: the panic journal's, another release of it (which the walk reads),
// or a word to LLVM.
@ __tl_no_use String l → b {
    ^ || || ( string_contains l `@nurl_journal_` ) | ( string_starts_with l `  call void @__dropif_` ) ( string_starts_with l `  call void @__glueif_` ) ( string_contains l ` @llvm.` )
}

// %s of `  call void @__dropif_T(i1 …, ptr %s)`.
@ __tl_dropped String l → String {
    : LlCall c ( ll_parse_call ( string_data l ) )
    ? != 2 ( vec_len [String] . c raw_args ) { ^ ( string_new ) } {}
    ^ ( ll_last_word ( string_data ( vec_at [String] . c raw_args 1 ) ) )
}

// Past line `j0` of block `b0`, does a run come to a call that is given `s`, before a store in it?
@ __tl_given_on LlFn f ( Vec ( Vec i ) ) succs String s i b0 i j0 → b {
    : ( Vec b ) seen ( vec_zeroed [b] ( vec_len [LlBlock] . f blocks ) )
    : ( Vec i ) work ( vec_new [i] )
    ( vec_push [i] work b0 )
    : ~ b first T
    ~ > ( vec_len [i] work ) 0 {
        : i b ?? ( vec_pop [i] work ) { T y → y F → 0 }
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j ? first + j0 1 0
        = first F
        : ~ b on T
        ~ && on < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? ( ll_has_reg_tok ( string_data l ) ( string_data s ) ) {
                : LlStore st ( ll_parse_store ( string_data l ) )
                ? && == . st status 1 ( string_eq . st ptr s ) { = on F } { ? && ( string_contains l `call ` ) ! ( __tl_no_use l ) { ^ T } {} }
            } {}
            = j + j 1
        }
        ? on {
            : ( Vec i ) to ( vec_at [( Vec i )] succs b )
            : ~ i k 0
            ~ < k ( vec_len [i] to ) {
                : i x ( vec_at [i] to k )
                ? < x 0 {} { ? ! ( vec_at [b] seen x ) { ( vec_set [b] seen x T ) ( vec_push [i] work x ) } {} }
                = k + k 1
            }
        } {}
    }
    ^ F
}

// …and what was read out of it before is not used after a release under no flag: neither the value nor one
// that has it (`%r = load T, T* %s`, `%h = insertvalue H …, T %r, 3`). A number read out of it is no part.
// (Under a flag the value may have gone elsewhere, and be used there; the walk follows that.)
@ tl_used_after LlFn f → b {
    : ~ ( Vec ( Vec i ) ) succs ( vec_new [( Vec i )] )
    : ~ ( HashMap String i ) of ( map_new [String i] )
    : ~ ( Vec String ) from ( vec_new [String] )
    : ~ b read F
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? && ( string_starts_with l `  call void @__dropif_` ) ( string_contains l `(i1 true, ptr %` ) {
                ? ! read { = read T = succs ( tl_succs f ) ( __tl_read_from f of from ) } {}
                ? ( __tl_part_used f succs of from ( __tl_dropped l ) b j ) { ^ T } {}
            } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ F
}

// For each register of `f` that has what a slot has, or a part of it that is no number, or is an address
// in it: its place in `from`, where the slots are named, each with a space on both sides; an address has
// `&` before it.
@ __tl_read_from LlFn f ( HashMap String i ) of inout ( Vec String ) from → v {
    : ( HashMap String i ) slot ( map_new [String i] )
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? ( string_starts_with l `  %` ) {
                : String has ( __tl_has_of l slot of from )
                ? > ( string_len has ) 0 {
                    ( ll_map_set of ( string_data ( ll_first_word ( string_data l ) ) ) ( vec_len [String] from ) )
                    ( vec_push [String] from has )
                } {}
            } {}
            = j + j 1
        }
        = b + b 1
    }
}

@ __tl_has_of String l ( HashMap String i ) slot ( HashMap String i ) of ( Vec String ) from → String {
    : s lp ( string_data l )
    : LlAlloca pa ( ll_parse_alloca lp )
    ? == . pa status 1 { ( ll_map_set slot ( string_data . pa reg ) 1 ) ^ ( string_new ) } {}
    : LlLoad ld ( ll_parse_load lp )
    ? == . ld status 1 {
        ? ( tl_number . ld ty ) { ^ ( string_new ) } {}
        : String at ( __tl_address . ld ptr slot of from )
        ^ ? > ( string_len at ) 0 ( string_substr at 1 - ( string_len at ) 1 ) at
    } {}
    : i gp ( nurl_str_find lp ` = getelementptr ` )
    ? >= gp 0 {
        : ( Slice u ) t ( slice_of_str lp )
        : ( Vec String ) ps ( ll_split_top t + gp 17 ( slice_len [u] t ) )
        ? < ( vec_len [String] ps ) 2 { ^ ( string_new ) } {}
        ^ ( __tl_address ( ll_last_word ( string_data ( string_trim ( vec_at [String] ps 1 ) ) ) ) slot of from )
    } {}
    ? < ( nurl_str_find lp ` = insertvalue ` ) 0 { ^ ( string_new ) } {}
    // (all that any of its parts has)
    : String out ( string_new )
    : ( Vec String ) rs ( vec_new [String] )
    ( ll_find_regs lp rs )
    : ~ i k 1
    ~ < k ( vec_len [String] rs ) {
        : i at ( ll_map_get of ( string_data ( vec_at [String] rs k ) ) )
        ? && >= at 0 ! ( string_starts_with ( vec_at [String] from ? < at 0 0 at ) `&` ) { ( string_push_str out ( string_data ( vec_at [String] from at ) ) ) } {}
        = k + k 1
    }
    ^ out
}

// `& %s ` where `p` is slot %s, or an address in it; empty for any other.
@ __tl_address String p ( HashMap String i ) slot ( HashMap String i ) of ( Vec String ) from → String {
    ? ( ll_map_has slot ( string_data p ) ) {
        : String o ( string_from `& ` )
        ( string_push_str o ( string_data p ) )
        ( string_push_str o ` ` )
        ^ o
    } {}
    : i at ( ll_map_get of ( string_data p ) )
    ? < at 0 { ^ ( string_new ) } {}
    ^ ? ( string_starts_with ( vec_at [String] from at ) `&` ) ( string_clone ( vec_at [String] from at ) ) ( string_new )
}

// Does line `l` name a register that has something of `key`, ` %s `?
@ __tl_names_part String l ( HashMap String i ) of ( Vec String ) from String key → b {
    : ( Vec String ) rs ( vec_new [String] )
    ( ll_find_regs ( string_data l ) rs )
    : ~ i k 0
    ~ < k ( vec_len [String] rs ) {
        : i at ( ll_map_get of ( string_data ( vec_at [String] rs k ) ) )
        ? >= at 0 {
            : String has ( vec_at [String] from at )
            ? && ! ( string_starts_with has `&` ) ( string_contains has ( string_data key ) ) { ^ T } {}
        } {}
        = k + k 1
    }
    ^ F
}

@ tl_number String ty → b { ^ || ( string_eq ty ( string_from `double` ) ) || ( string_eq ty ( string_from `float` ) ) && ( string_starts_with ty `i` ) ! ( string_ends_with ty `*` ) }

// Past line `j0` of block `b0`, does a run come to a call, a store or a `ret` that is given what slot `s`
// had, before another value is put there?
@ __tl_part_used LlFn f ( Vec ( Vec i ) ) succs ( HashMap String i ) of ( Vec String ) from String s i b0 i j0 → b {
    : String key ( string_from ` ` )
    ( string_push_str key ( string_data s ) )
    ( string_push_str key ` ` )
    : ( Vec b ) seen ( vec_zeroed [b] ( vec_len [LlBlock] . f blocks ) )
    : ( Vec i ) work ( vec_new [i] )
    ( vec_push [i] work b0 )
    : ~ b first T
    ~ > ( vec_len [i] work ) 0 {
        : i b ?? ( vec_pop [i] work ) { T y → y F → 0 }
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j ? first + j0 1 0
        = first F
        : ~ b on T
        ~ && on < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            : LlStore st ( ll_parse_store ( string_data l ) )
            ? && == . st status 1 ( string_eq . st ptr s ) { = on F } {
                : b uses | == . st status 1 | ( string_contains l `call ` ) ( string_starts_with l `  ret ` )
                ? && && uses ! ( __tl_no_use l ) ( __tl_names_part l of from key ) { ^ T } {}
            }
            = j + j 1
        }
        ? on {
            : ( Vec i ) to ( vec_at [( Vec i )] succs b )
            : ~ i k 0
            ~ < k ( vec_len [i] to ) {
                : i x ( vec_at [i] to k )
                ? < x 0 {} { ? ! ( vec_at [b] seen x ) { ( vec_set [b] seen x T ) ( vec_push [i] work x ) } {} }
                = k + k 1
            }
        } {}
    }
    ^ F
}
