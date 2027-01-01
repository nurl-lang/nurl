// tv_envj.nu — whose a closure's environment is where a call panics, for the drop validator (AGORA-2251)
//
// tl_env (tv_path.nu) asks that each environment a function has for its own is let go, or goes somewhere,
// on each way to its end. A call that panics ends the function, too: then the panic journal lets it go, by a
// slot that holds it,
//
//     store i8* %e, ptr %j
//     call void @nurl_journal_push_drop2(ptr %j, ptr null, ptr @nurl_jdrop_cloenv)
//
// or by the frame's table, which names a closure's slot and the mark beside it that says whose its
// environment is:
//
//     store C %c, C* %slot
//     store i8* %e, i8** %mark
//
// So at each call that may panic, while the function has the environment: one registered slot holds it, and
// no more than one. And none does once it was let go or handed on.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/hashmap.nu`
$ `util.nu`
$ `llvm_ir.nu`
$ `tv_core.nu`
$ `tv_copy.nu`
$ `tv_path.nu`

// The slots that the journal looks into, and what a run comes to each block with.
: TjEnv {
    // slot -> its bit
    ( HashMap String i ) bit
    // the marks, as bits
    i marks
    // those that the frame's table names
    i table
    ( Vec ( Vec i ) ) succs
    // for each block the sets of slots that are registered where a run comes to it
    ( Vec ( Vec i ) ) regs
}

: i TJ_SLOTS 60
: i TJ_STATES 64

// What is wrong with an environment of `f` where a call panics; empty for nothing found. (`mine`, of a call's
// text: is its result the caller's? `stops`, of a line: may its call panic?)
@ tj_env_panics TvCtx ctx LlFn f ( @ b s ) mine ( @ b s ) stops → s {
    ? ! ( __tj_any f mine ) { ^ `` } {}
    : ~ TjEnv g @ TjEnv { ( map_new [String i] ) 0 0 ( tl_succs f ) ( vec_new [( Vec i )] ) }
    ? ! ( __tj_read f g ) { ^ `more slots in the panic journal than are followed` } {}
    : ( HashMap String i ) copies ( tj_copies f )
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            : b gives ( tl_gives_env l mine )
            ? | gives ( string_contains l ` = call i8* @nurl_malloc(` ) {
                : ( HashMap String i ) of ( __tj_made_of f ( ll_first_word ( string_data l ) ) )
                ? | gives ( tl_is_env f of ) {
                    : ( Vec i ) rs ( vec_at [( Vec i )] . g regs b )
                    : ~ i k 0
                    ~ < k ( vec_len [i] rs ) {
                        : s why ( __tj_follow ctx f g copies of b j ( __tj_regs_at g ls j ( vec_at [i] rs k ) ) stops )
                        ? != 0 ( nurl_str_len why ) { ^ why } {}
                        = k + k 1
                    }
                } {}
            } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ ``
}

@ __tj_any LlFn f ( @ b s ) mine → b {
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? || && ( string_starts_with l `  store i64 ptrtoint (` ) ( string_contains l ` @__cenv_vt.` ) ( tl_gives_env l mine ) { ^ T } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ F
}

@ __tj_read LlFn f inout TjEnv g → b {
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? ( __tj_registers l ) { ( __tj_add . g bit ( __tj_slot l ) ) } {}
            : String m ( __tj_mark l )
            ? > ( string_len m ) 0 { : i mb ( __tj_add . g bit m ) = . g marks | . g marks mb = . g table | . g table mb } {}
            // (…and a slot of the frame's that an environment may be put in, in the journal or not; the mark
            // beside a closure's slot is set by the line behind it)
            ? ( string_starts_with l `  store i8* %` ) {
                : LlStore st ( ll_parse_store ( string_data l ) )
                ? && == . st status 1 ( tl_alloca f . st ptr ) {
                    : i m ( __tj_add . g bit . st ptr )
                    ? && > j 0 ( __tj_closure_put ( vec_at [String] ls - j 1 ) ) { = . g marks | . g marks m } {}
                } {}
            } {}
            = j + j 1
        }
        = b + b 1
    }
    ? || > ( map_len [String i] . g bit ) TJ_SLOTS ( __tj_otherwise f g ) { ^ F } {}
    : i nb ( vec_len [LlBlock] . f blocks )
    = b 0
    ~ < b nb { ( vec_push [( Vec i )] . g regs ( vec_new [i] ) ) = b + b 1 }
    : ( Vec i ) work ( vec_new [i] )
    : ( Vec i ) at ( vec_new [i] )
    ( vec_push [i] work 0 )
    ( vec_push [i] at 0 )
    ( vec_push [i] ( vec_at [( Vec i )] . g regs 0 ) 0 )
    ~ > ( vec_len [i] work ) 0 {
        : i x ?? ( vec_pop [i] work ) { T y → y F → 0 }
        : i r0 ?? ( vec_pop [i] at ) { T y → y F → 0 }
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks x ) lines
        : i r ( __tj_regs_at g ls ( vec_len [String] ls ) r0 )
        : ( Vec i ) to ( vec_at [( Vec i )] . g succs x )
        : ~ i k 0
        ~ < k ( vec_len [i] to ) {
            : i y ( vec_at [i] to k )
            ? && >= y 0 ! ( tv_vec_has_i ( vec_at [( Vec i )] . g regs ? < y 0 0 y ) r ) {
                ( vec_push [i] ( vec_at [( Vec i )] . g regs y ) r )
                ? > ( vec_len [i] ( vec_at [( Vec i )] . g regs y ) ) TJ_STATES { ^ F } {}
                ( vec_push [i] work y )
                ( vec_push [i] at r )
            } {}
            = k + k 1
        }
    }
    ^ T
}

// A slot of an environment's registered as nurlc does it: for every run, to be let go as an environment is.
@ __tj_registers String l → b {
    ^ && ( string_starts_with l `  call void @nurl_journal_push_drop2(ptr %` ) ( string_ends_with l `, ptr null, ptr @nurl_jdrop_cloenv)` )
}

// Is one of the slots, or the frame's table, in the journal in another way: by a flag, or to be let go as
// something else?
@ __tj_otherwise LlFn f TjEnv g → b {
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? && ( string_contains l ` @nurl_journal_push` ) ! ( __tj_registers l ) {
                ? ( string_contains l `nurl_jdrop_cloenv` ) { ^ T } {}
                : String s ( __tj_slot l )
                ? && ( nc_is s `%__jc` ) ! ( string_ends_with l `(ptr %__jc, ptr null, ptr @nurl_jframe_clo_drop)` ) { ^ T } {}
                ? ( ll_map_has . g bit ( string_data s ) ) { ^ T } {}
            } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ F
}

// The bit of `slot`, made where it has none.
@ __tj_add ( HashMap String i ) bit String slot → i {
    ? ! ( ll_map_has bit ( string_data slot ) ) { ( ll_map_set bit ( string_data slot ) ( map_len [String i] bit ) ) } {}
    : i k ( ll_map_get bit ( string_data slot ) )
    ^ ? > k TJ_SLOTS 0 << 1 k
}

// The slot that a line of the journal's names.
@ __tj_slot String l → String {
    : i a ( nurl_str_find ( string_data l ) `(ptr %` )
    ? < a 0 { ^ ( string_new ) } {}
    : ~ i e + a 5
    ~ && < e ( string_len l ) && != ( string_get l e ) 44 != ( string_get l e ) 41 { = e + e 1 }
    ^ ( string_substr l + a 5 - e + a 5 )
}

// `store ptr %mark, ptr %__jc<2k>`: the mark; empty for any other line.
@ __tj_mark String l → String {
    ? ! ( string_starts_with l `  store ptr %` ) { ^ ( string_new ) } {}
    : i a ( nurl_str_find ( string_data l ) `, ptr %__jc` )
    : i last ( string_get l - ( string_len l ) 1 )
    ? || < a 0 || || < last 48 > last 57 == 1 % last 2 { ^ ( string_new ) } {}
    ^ ( string_substr l 12 - a 12 )
}

// The slots registered past line `j` of `ls`, which a run comes to the block of with `r`.
@ __tj_regs_at TjEnv g ( Vec String ) ls i j i r → i {
    : ~ i out r
    : ~ i k 0
    ~ < k j { = out ( __tj_line g ( vec_at [String] ls k ) out ) = k + k 1 }
    ^ out
}

@ __tj_line TjEnv g String l i r → i {
    ? ! ( string_starts_with l `  call void @nurl_journal_` ) { ^ r } {}
    : String s ( __tj_slot l )
    : i k ( ll_map_get . g bit ( string_data s ) )
    : i m ? ( nc_is s `%__jc` ) . g table ? < k 0 0 << 1 k
    ? ( string_starts_with l `  call void @nurl_journal_push_drop2(` ) { ^ | r m } {}
    ? ( string_starts_with l `  call void @nurl_journal_forget_slot(` ) { ^ - r & r m } {}
    ^ r
}

// From line `j0` of block `b0`, which makes the environment, with the slots `r0` registered: what goes wrong on
// some way.
@ __tj_follow TvCtx ctx LlFn f TjEnv g ( HashMap String i ) copies ( HashMap String i ) of i b0 i j0 i r0 ( @ b s ) stops → s {
    : s lost `a closure's environment that nobody lets go where a call panics`
    : s twice `a closure's environment that the panic journal has twice, or once it is gone`
    : s unread `a closure's environment on a line that is not read`
    : ( Vec b ) marks ( ll_marks of )
    : ( HashMap String i ) seen ( map_new [String i] )
    // (a way: its block, the slots registered, those that hold the environment, and is it the function's still?)
    : ( Vec i ) wb ( vec_new [i] )
    : ( Vec i ) wr ( vec_new [i] )
    : ( Vec i ) wh ( vec_new [i] )
    : ( Vec b ) wo ( vec_new [b] )
    ( vec_push [i] wb b0 )
    ( vec_push [i] wr r0 )
    ( vec_push [i] wh 0 )
    ( vec_push [b] wo T )
    : ~ b first T
    ~ > ( vec_len [i] wb ) 0 {
        : i b ?? ( vec_pop [i] wb ) { T y → y F → 0 }
        : ~ i r ?? ( vec_pop [i] wr ) { T y → y F → 0 }
        : ~ i h ?? ( vec_pop [i] wh ) { T y → y F → 0 }
        : ~ b own ?? ( vec_pop [b] wo ) { T y → y F → F }
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j ? first + j0 1 0
        = first F
        : ~ b on T
        ~ && on < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? && && own ( string_starts_with l `  ret ` ) ! ( ll_names_marked ( string_data l ) of marks ) { ^ `a closure's environment let go on no way, or not on each` } {}
            // (made once more, which may panic, too: the one of before is gone by then, and from the journal)
            ? && && == b b0 == j j0 && ( stops ( string_data l ) ) != 0 & h r { ^ twice } {}
            ? && && own == b b0 == j j0 { ^ `a closure's environment let go on no way, or not on each` } {}
            ? | && == b b0 == j j0 ( string_starts_with l `  ret ` ) { = on F } {
                = r ( __tj_line g l r )
                : LlStore st ( ll_parse_store ( string_data l ) )
                : b named ( ll_names_marked ( string_data l ) of marks )
                : i k ? == . st status 1 ( ll_map_get . g bit ( string_data . st ptr ) ) -1
                ? >= k 0 {
                    : i bit << 1 k
                    : b mark != 0 & bit . g marks
                    // (a name's mark is cleared as the closure goes, or is released)
                    ? && && mark != 0 & h bit ! ( ll_map_has of ( string_data . st val ) ) { = own F } {}
                    = h ? ( ll_map_has of ( string_data . st val ) ) | h bit - h & h bit
                } {
                    ? && named ! ( tl_env_read of l ) { ^ unread } {}
                    ? && named own {
                        // (a value with the closure in it, put in a slot of its own: the slot's owner's)
                        ? && && == . st status 1 ( ll_map_has of ( string_data . st val ) ) && ! ( string_ends_with . st ty `)*,i8*}` ) ! ( string_eq . st ty ( string_from `i8*` ) ) { = own F } {}
                        ? && own ! || || ( __tj_in_a_name ls j of ) ( __tj_lent_to_a_name f ls j ) ( __tj_in_a_slot f l of ) {
                            ? ! ( tl_env_stays ctx copies of l ) {
                                = own F
                                // (let go, or handed on, with the journal to let it go again)
                                ? && != 0 & h r ( __tj_releases l ) { ^ twice } {}
                            } {}
                        } {}
                    } {}
                    // (the runtime has it in the journal while it copies in what the environment views)
                    : b kept && own && named ( string_starts_with l `  call void @nurl_closure_adopt(i8* %` )
                    ? && kept != 0 & h r { ^ twice } {}
                    ? && ! kept ( stops ( string_data l ) ) {
                        : i n ( __tj_count & h r )
                        ? && own == n 0 { ^ lost } {}
                        ? > n ? own 1 0 { ^ twice } {}
                    } {}
                }
                ? && ! own == h 0 { = on F } {}
            }
            = j + j 1
        }
        ? on {
            : ( Vec i ) to ( vec_at [( Vec i )] . g succs b )
            : ~ i k 0
            ~ < k ( vec_len [i] to ) {
                : i x ( vec_at [i] to k )
                : String key ( string_new )
                ( string_push_int key x )
                ( string_push_char key 32 )
                ( string_push_int key r )
                ( string_push_char key 32 )
                ( string_push_int key h )
                ( string_push_str key ? own `o` `` )
                ? && >= x 0 ! ( ll_map_has seen ( string_data key ) ) {
                    ( ll_map_set seen ( string_data key ) 1 )
                    ( vec_push [i] wb x )
                    ( vec_push [i] wr r )
                    ( vec_push [i] wh h )
                    ( vec_push [b] wo own )
                } {}
                = k + k 1
            }
        } {}
    }
    ^ ``
}

@ __tj_releases String l → b { ^ ( string_starts_with l `  call void @nurl_closure_drop(i8* %` ) }

@ __tj_closure_put String l → b {
    : LlStore c ( ll_parse_store ( string_data l ) )
    ^ && == . c status 1 ( string_ends_with . c ty `)*,i8*}` )
}

// …with `null` in the mark: the name does not own it?
@ __tj_lent_to_a_name LlFn f ( Vec String ) ls i j → b {
    ? || ! ( __tj_closure_put ( vec_at [String] ls j ) ) >= + j 1 ( vec_len [String] ls ) { ^ F } {}
    : LlStore c ( ll_parse_store ( string_data ( vec_at [String] ls j ) ) )
    : LlStore e ( ll_parse_store ( string_data ( vec_at [String] ls + j 1 ) ) )
    ^ && && && == . e status 1 ( nc_is . e val `null` ) ( tl_alloca f . c ptr ) ( tl_alloca f . e ptr )
}

// Does line `j` put the closure in a name's slot, with the environment put in the mark beside it by the next?
@ __tj_in_a_name ( Vec String ) ls i j ( HashMap String i ) of → b {
    : LlStore c ( ll_parse_store ( string_data ( vec_at [String] ls j ) ) )
    ? || != . c status 1 || ! ( string_ends_with . c ty `)*,i8*}` ) >= + j 1 ( vec_len [String] ls ) { ^ F } {}
    : LlStore e ( ll_parse_store ( string_data ( vec_at [String] ls + j 1 ) ) )
    ^ && == . e status 1 ( ll_map_has of ( string_data . e val ) )
}

@ __tj_count i x → i {
    : ~ i n 0
    : ~ i y x
    ~ != y 0 { = y & y - y 1 = n + n 1 }
    ^ n
}

// What is made of the environment `e`, and of a closure with it that is put in a slot of the frame's which is
// no name's (where two ways meet, a result's) and read out again.
@ __tj_made_of LlFn f String e → ( HashMap String i ) {
    : ( HashMap String i ) of ( tl_made_of f e )
    : ~ b more T
    : ~ i rounds 0
    ~ && more < rounds 8 {
        = more F
        = rounds + rounds 1
        : ~ i b 0
        ~ < b ( vec_len [LlBlock] . f blocks ) {
            : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
            : ~ i j 0
            ~ < j ( vec_len [String] ls ) {
                ? ( __tj_in_a_slot f ( vec_at [String] ls j ) of ) {
                    : LlStore c ( ll_parse_store ( string_data ( vec_at [String] ls j ) ) )
                    ? ! || ( __tj_in_a_name ls j of ) ( __tj_lent_to_a_name f ls j ) {
                        ? ( __tj_read_out f . c ptr of ) { = more T } {}
                    } {}
                } {}
                = j + j 1
            }
            = b + b 1
        }
    }
    ^ of
}

// A closure with the environment put in a slot of the frame's?
@ __tj_in_a_slot LlFn f String l ( HashMap String i ) of → b {
    ? ! ( __tj_closure_put l ) { ^ F } {}
    : LlStore c ( ll_parse_store ( string_data l ) )
    ^ && ( ll_map_has of ( string_data . c val ) ) ( tl_alloca f . c ptr )
}

// Each `%x = load C, C* %slot`, and what is made of it, into `of`: was there one that was not in it?
@ __tj_read_out LlFn f String slot ( HashMap String i ) of → b {
    : ~ b any F
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : LlLoad ld ( ll_parse_load ( string_data ( vec_at [String] ls j ) ) )
            ? && && == . ld status 1 ( string_eq . ld ptr slot ) ! ( ll_map_has of ( string_data . ld reg ) ) {
                = any T
                : ( HashMap String i ) made ( tl_made_of f . ld reg )
                : ( Vec String ) ks ( map_keys [String i] made )
                : ~ i k 0
                ~ < k ( vec_len [String] ks ) { ( ll_map_set of ( string_data ( vec_at [String] ks k ) ) 2 ) = k + k 1 }
            } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ any
}

// The registers of `f` that are an environment which is its own: one it makes, copies, or takes out of a
// closure that a call gave it for its own. tj_env_panics follows each.
@ tj_own_envs LlFn f ( @ b s ) mine → ( HashMap String i ) {
    : ( HashMap String i ) out ( map_new [String i] )
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            : b gives ( tl_gives_env l mine )
            ? | gives ( string_contains l ` = call i8* @nurl_malloc(` ) {
                : String e ( ll_first_word ( string_data l ) )
                ? ( string_contains l ` = call i8* @` ) {
                    ? || gives ( tl_is_env f ( tl_made_of f e ) ) { ( ll_map_set out ( string_data e ) 1 ) } {}
                } { ( __tj_taken_out f e out ) }
            } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ out
}

// `%x = extractvalue C %e, 1`, each: into `out`.
@ __tj_taken_out LlFn f String e ( HashMap String i ) out → v {
    : String end ( string_from ` ` )
    ( string_push_str end ( string_data e ) )
    ( string_push_str end `, 1` )
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? && ( string_contains l ` = extractvalue { ` ) ( string_ends_with l ( string_data end ) ) { ( ll_map_set out ( string_data ( ll_first_word ( string_data l ) ) ) 1 ) } {}
            = j + j 1
        }
        = b + b 1
    }
}

// Is a call of `f` marked `tail` that may panic while the journal has a slot of the frame's? The mark promises
// LLVM that the callee reads nothing of the frame, and the stores that only the journal reads are dropped. (A
// registration is ended before the function is left: one that is ended after the call is there as it runs. And
// where the function is not left at all, by a call that ends in the panic, none is ended.)
@ tj_tail_reads LlFn f ( @ b s ) stops → b {
    : ~ b has F
    : ~ b b_tail F
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? ( string_contains l `tail call ` ) { = b_tail T } {}
            ? ( string_starts_with l `  call void @nurl_journal_push_drop2(ptr %` ) { = has T } {}
            = j + j 1
        }
        = b + b 1
    }
    ? ! && has b_tail { ^ F } {}
    : ( Vec ( Vec i ) ) succs ( tl_succs f )
    = b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? && && ( string_contains l `tail call ` ) ( stops ( string_data l ) ) ( __tj_forgets_after f succs b + j 1 ) { ^ T } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ F
}

@ __tj_forgets_after LlFn f ( Vec ( Vec i ) ) succs i b0 i j0 → b {
    : ( Vec b ) seen ( vec_zeroed [b] ( vec_len [LlBlock] . f blocks ) )
    : ( Vec i ) work ( vec_new [i] )
    ( vec_push [i] work b0 )
    : ~ b first T
    ~ > ( vec_len [i] work ) 0 {
        : i b ?? ( vec_pop [i] work ) { T y → y F → 0 }
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j ? first j0 0
        = first F
        ~ < j ( vec_len [String] ls ) { ? || ( string_contains ( vec_at [String] ls j ) ` @nurl_journal_forget_slot(` ) ( string_starts_with ( vec_at [String] ls j ) `  unreachable` ) { ^ T } {} = j + j 1 }
        : ( Vec i ) to ( vec_at [( Vec i )] succs b )
        : ~ i k 0
        ~ < k ( vec_len [i] to ) {
            : i x ( vec_at [i] to k )
            ? < x 0 {} { ? ! ( vec_at [b] seen x ) { ( vec_set [b] seen x T ) ( vec_push [i] work x ) } {} }
            = k + k 1
        }
    }
    ^ F
}
