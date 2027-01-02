// tv_null.nu — closures' environments that are not there, for the drop validator (AGORA-2238)
//
// A closure that captures nothing has no environment: nurlc gives `null` for it. Where the
// closure is an argument of a call, the slot it journals for the call holds that `null`:
//
//     store i8* null, ptr %j
//     call void @nurl_journal_push_drop2(ptr %j, ptr null, ptr @nurl_jdrop_cloenv)
//     … the call …
//     call void @nurl_journal_forget_slot(ptr %j)
//
// and where a name has a closure that it only views, its owner slot does (`%own`), which the
// frame's table names beside the closure's own:
//
//     store ptr %val, ptr %__jc1
//     store ptr %own, ptr %__jc2
//     call void @nurl_journal_push_drop2(ptr %__jc, ptr null, ptr @nurl_jframe_clo_drop)
//
// On a panic the runtime looks into the slot, finds `null` and lets nothing go (`nurl_jdrop_cloenv`
// and `nurl_jframe_clo_drop`, runtime_core.c). So such a slot's registration does nothing on any
// run, if no line of the function can put anything else in the slot. Each line that names it is
// asked for that here; the registrations are left out of what the walk reads.
//
// The same holds of a value with nothing in it to release, whose type has a destructor that the
// program's author wrote: `drop__T` journals its parameter while that code runs, under
// `@__jglue_T`, which calls `@__nurl_fn.drop_glue__T`, which does nothing but return. The bodies of
// both are read.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/hashmap.nu`
$ `util.nu`
$ `llvm_ir.nu`
$ `tv_core.nu`
$ `tv_path.nu`

// `f` without the registrations of slots that hold `null` on every run, or one of `envs`, or, for `glue`, of those of a
// value with nothing in it (asked of a function whose walk does not follow its parameter: one that
// does reads the registration as the owner's). None where it has no such.
@ tz_norm TvCtx ctx LlMod m LlFn f b glue ( HashMap String i ) envs → ?LlFn {
    ? ! ( ll_plain f ) { ^ @ ?LlFn { F } } {}
    // (slot -> 1: every line met leaves `null` in it; 0: one may not)
    : ( HashMap String i ) slot ( map_new [String i] )
    : ( HashMap String i ) glued ( map_new [String i] )
    // (…those of them that say whose a name's closure is: the walk reads them as its drop flag)
    : ( HashMap String i ) owner ( map_new [String i] )
    : ~ b frame F
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( __tz_word ( vec_at [String] ls j ) F )
            ? ( __tz_pushes l `nurl_jdrop_cloenv` ) { ( ll_map_set slot ( string_data ( __tz_slot l ) ) 1 ) } {}
            : String rel ( __tz_release l )
            ? ( string_starts_with rel `ptr @__jglue_` ) {
                : String ty ( string_substr rel 13 - ( string_len rel ) 13 )
                : String s ( __tz_slot l )
                ? && && glue ( __tz_glue_empty ctx m ( string_data ty ) ) != 0 ( ll_map_get glued ( string_data s ) ) { ( ll_map_set glued ( string_data s ) 1 ) } { ( ll_map_set glued ( string_data s ) 0 ) }
            } { ? ( string_starts_with l `call void @nurl_journal_push_drop2(ptr %` ) { ( ll_map_set glued ( string_data ( __tz_slot l ) ) 0 ) } {} }
            ? && ( __tz_pushes l `nurl_jframe_clo_drop` ) ( string_eq ( __tz_slot l ) ( string_from `%__jc` ) ) { = frame T } {}
            ? == 2 ( __tz_entry l ) { ( ll_map_set slot ( string_data ( __tz_stored l ) ) 1 ) ( ll_map_set owner ( string_data ( __tz_stored l ) ) 1 ) } {}
            = j + j 1
        }
        = b + b 1
    }
    ? && == 0 ( map_len [String i] slot ) == 0 ( map_len [String i] glued ) { ^ @ ?LlFn { F } } {}
    : ( Vec b ) marks ( ll_marks slot )
    : ~ b table T
    = b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : b names ( ll_names_marked ( string_data ( vec_at [String] ls j ) ) slot marks )
            : b of_jc ( string_contains ( vec_at [String] ls j ) `%__jc` )
            : String l ( __tz_word ( vec_at [String] ls j ) || names of_jc )
            ? && names || ! || ( __tz_leaves_null l ) ( __tz_puts_env l envs owner ) && == 2 ( __tz_entry l ) ( ll_map_has slot ( string_data ( ll_last_word ( string_data l ) ) ) ) {
                : ( Vec String ) rs ( vec_new [String] )
                ( ll_find_regs ( string_data l ) rs )
                : ~ i k 0
                ~ < k ( vec_len [String] rs ) {
                    ? ( ll_map_has slot ( string_data ( vec_at [String] rs k ) ) ) { ( ll_map_set slot ( string_data ( vec_at [String] rs k ) ) 0 ) } {}
                    = k + k 1
                }
            } {}
            ? && of_jc ! ( __tz_of_table l ) { = table F } {}
            = j + j 1
        }
        = b + b 1
    }
    // (…and `null` is in it where it is registered: a slot of the frame's own, given `null` in the entry, above
    // the registration)
    : ( HashMap String i ) init ( __tz_given_null . ( vec_at [LlBlock] . f blocks 0 ) lines )
    : ~ i frame_at -1
    = b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( __tz_word ( vec_at [String] ls j ) F )
            ? ( __tz_pushes l `nurl_jdrop_cloenv` ) {
                : String s ( __tz_slot l )
                ? ! ( __tz_null_by init s ? == b 0 j -1 ) { ( ll_map_set slot ( string_data s ) 0 ) } {}
            } {}
            ? && == b 0 ( __tz_pushes l `nurl_jframe_clo_drop` ) { = frame_at j } {}
            = j + j 1
        }
        = b + b 1
    }
    // (the table: each owner slot it names)
    = b 0
    ~ && && frame table < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( __tz_word ( vec_at [String] ls j ) F )
            ? && == 2 ( __tz_entry l ) || != 1 ( ll_map_get slot ( string_data ( __tz_stored l ) ) ) ! ( __tz_null_by init ( __tz_stored l ) frame_at ) { = table F } {}
            = j + j 1
        }
        = b + b 1
    }
    = table && && frame table ( __tz_whole f )
    // (a slot whose address is in a table that stays may be written to by way of it)
    = b 0
    ~ && ! table < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( __tz_word ( vec_at [String] ls j ) F )
            ? != 0 ( __tz_entry l ) { ( ll_map_set slot ( string_data ( __tz_stored l ) ) 0 ) } {}
            = j + j 1
        }
        = b + b 1
    }
    // (each registration is ended before the next, and none is left: the journal would have an entry of a frame
    // that is gone)
    ? && table ! ( __tz_paired f ( string_from `%__jc` ) ) { ^ @ ?LlFn { F } } {}
    : ( HashMap String i ) both ? == 0 ( map_len [String i] slot ) ( map_new [String i] ) ( map_clone [String i] slot )
    : ( Vec String ) gks ( map_keys [String i] glued )
    = b 0
    ~ < b ( vec_len [String] gks ) { ? == 1 ( ll_map_get glued ( string_data ( vec_at [String] gks b ) ) ) { ( ll_map_set both ( string_data ( vec_at [String] gks b ) ) 1 ) } {} = b + b 1 }
    : ( Vec String ) bks ( map_keys [String i] both )
    = b 0
    ~ < b ( vec_len [String] bks ) {
        ? && == 1 ( ll_map_get both ( string_data ( vec_at [String] bks b ) ) ) ! ( __tz_paired f ( vec_at [String] bks b ) ) { ^ @ ?LlFn { F } } {}
        = b + b 1
    }
    : ~ b any F
    : ( Vec LlBlock ) nbs ( vec_new [LlBlock] )
    = b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : LlBlock blk ( vec_at [LlBlock] . f blocks b )
        : ( Vec String ) out ( vec_new [String] )
        : ~ i j 0
        ~ < j ( vec_len [String] . blk lines ) {
            : String l ( __tz_word ( vec_at [String] . blk lines j ) && table ( string_contains ( vec_at [String] . blk lines j ) `%__jc` ) )
            : b reg || > ( string_len ( __tz_release l ) ) 0 ( __tz_forgets l )
            ? || && reg || == 1 ( ll_map_get slot ( string_data ( __tz_slot l ) ) ) == 1 ( ll_map_get glued ( string_data ( __tz_slot l ) ) ) && table ( string_contains l `%__jc` ) { = any T } {
                ( vec_push [String] out ( string_clone ( vec_at [String] . blk lines j ) ) )
            }
            = j + j 1
        }
        ( vec_push [LlBlock] nbs @ LlBlock { ( string_clone . blk label ) out } )
        = b + b 1
    }
    ? ! any { ^ @ ?LlFn { F } } {}
    ^ @ ?LlFn { T @ LlFn { ( string_clone . f name ) ( vec_clone [String] . f params ) ( vec_clone [String] . f ptypes ) . f unread nbs ( vec_clone [String] . f slots ) } }
}

// Is `l` a registration of a slot whose release is `@glue`?
@ __tz_pushes String l s glue → b {
    : String want ( string_from `ptr @` )
    ( string_push_str want glue )
    ^ ( string_eq ( __tz_release l ) want )
}

// What a registration names as its release, `ptr @…`, where the line is one and nothing more: the slot, its
// flag or `null`, and the release. Empty else.
@ __tz_release String l → String {
    ? ! ( string_starts_with l `call void @nurl_journal_push_drop2(ptr %` ) { ^ ( string_new ) } {}
    : LlCall c ( ll_parse_call ( string_data l ) )
    ? != 3 ( vec_len [String] . c raw_args ) { ^ ( string_new ) } {}
    : String flag ( string_trim ( vec_at [String] . c raw_args 1 ) )
    : String rel ( string_trim ( vec_at [String] . c raw_args 2 ) )
    : String whole ( string_from `call void @nurl_journal_push_drop2(ptr ` )
    ( string_push_str whole ( string_data ( __tz_slot l ) ) )
    ( string_push_str whole `, ` )
    ( string_push_str whole ( string_data flag ) )
    ( string_push_str whole `, ` )
    ( string_push_str whole ( string_data rel ) )
    ( string_push_str whole `)` )
    ^ ? && && ( string_eq l whole ) ( string_starts_with rel `ptr @` ) || ( nc_is flag `ptr null` ) ( string_starts_with flag `ptr %` ) rel ( string_new )
}

// On every way through `f`: is slot `s` registered only where it is not, its registration ended only where it
// is, and none left where the function returns?
@ __tz_paired LlFn f String s → b {
    : ( Vec ( Vec i ) ) succs ( tl_succs f )
    : i nb ( vec_len [LlBlock] . f blocks )
    // (1: a run comes to the block with no registration of it; 2: with one)
    : ( Vec i ) met ( vec_zeroed [i] * 2 nb )
    : ( Vec i ) work ( vec_new [i] )
    ? > nb 0 { ( vec_push [i] work 0 ) ( vec_set [i] met 0 1 ) } {}
    ~ > ( vec_len [i] work ) 0 {
        : i w ?? ( vec_pop [i] work ) { T y → y F → 0 }
        : ~ b in == 1 % w 2
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks / w 2 ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( __tz_word ( vec_at [String] ls j ) F )
            ? && ( string_starts_with l `call void @nurl_journal_` ) ( string_eq ( __tz_slot l ) s ) {
                ? ( string_starts_with l `call void @nurl_journal_push_drop2(` ) { ? in { ^ F } {} = in T } {
                    ? ( __tz_forgets l ) { ? ! in { ^ F } {} = in F } {}
                }
            } {}
            ? && in ( string_starts_with ( vec_at [String] ls j ) `  ret ` ) { ^ F } {}
            = j + j 1
        }
        : ( Vec i ) to ( vec_at [( Vec i )] succs / w 2 )
        : ~ i k 0
        ~ < k ( vec_len [i] to ) {
            : i x + * 2 ( vec_at [i] to k ) ? in 1 0
            ? && >= x 0 == 0 ( vec_at [i] met x ) { ( vec_set [i] met x 1 ) ( vec_push [i] work x ) } {}
            = k + k 1
        }
    }
    ^ T
}

// Is `l` the end of a registration, and nothing more?
@ __tz_forgets String l → b {
    : String want ( string_from `call void @nurl_journal_forget_slot(ptr ` )
    ( string_push_str want ( string_data ( __tz_slot l ) ) )
    ( string_push_str want `)` )
    ^ ( string_eq l want )
}

// The slot that a registration, or its end, names.
@ __tz_slot String l → String {
    : i at ( nurl_str_find ( string_data l ) `(ptr %` )
    ? < at 0 { ^ ( string_new ) } {}
    : ~ i e + at 5
    ~ && < e ( string_len l ) && != ( string_get l e ) 44 != ( string_get l e ) 41 { = e + e 1 }
    ^ ( string_substr l + at 5 - e + at 5 )
}

// Of `store ptr %x, ptr %__jcK`, an entry of the frame's table: 1 where it names a closure's slot
// (K odd), 2 where its owner's; 0 of any other line.
@ __tz_entry String l → i {
    ? ! ( string_starts_with l `store ptr %` ) { ^ 0 } {}
    : i at ( nurl_str_find ( string_data l ) `, ptr %__jc` )
    ? || < at 0 <= ( string_len l ) + at 11 { ^ 0 } {}
    : ~ i e + at 11
    ~ < e ( string_len l ) { ? || < ( string_get l e ) 48 > ( string_get l e ) 57 { ^ 0 } {} = e + e 1 }
    ^ ? == 0 % ( string_get l - ( string_len l ) 1 ) 2 2 1
}

@ __tz_stored String l → String { ^ ( string_substr l 10 - ( nurl_str_find ( string_data l ) `, ptr %__jc` ) 10 ) }

// The slots `%s = alloca i8*` of the entry `ls` that are given `null` there, each with the line that gives it.
@ __tz_given_null ( Vec String ) ls → ( HashMap String i ) {
    : ( HashMap String i ) made ( map_new [String i] )
    : ( HashMap String i ) given ( map_new [String i] )
    : ~ i j 0
    ~ < j ( vec_len [String] ls ) {
        : String l ( vec_at [String] ls j )
        ? ( string_ends_with l ` = alloca i8*` ) { ( ll_map_set made ( string_data ( ll_first_word ( string_data l ) ) ) 1 ) } {}
        ? ( string_starts_with l `  store i8* null, ` ) {
            : String s ( ll_last_word ( string_data l ) )
            ? && ( ll_map_has made ( string_data s ) ) ! ( ll_map_has given ( string_data s ) ) { ( ll_map_set given ( string_data s ) j ) } {}
        } {}
        = j + j 1
    }
    ^ given
}

// Is `s` given `null` above line `at` of the entry (-1: in the entry at all)?
@ __tz_null_by ( HashMap String i ) init String s i at → b {
    : i k ( ll_map_get init ( string_data s ) )
    ^ && >= k 0 | < at 0 < k at
}

// Does line `l` put one of `envs`, and nothing else, in a slot that is no name's (`owner`): the function's own environments, of which
// tj_env_panics (tv_envj.nu) asks that the journal has each once while it is the function's, and never after?
@ __tz_puts_env String l ( HashMap String i ) envs ( HashMap String i ) owner → b {
    ? || ! ( string_starts_with l `store i8* %` ) == 0 ( map_len [String i] envs ) { ^ F } {}
    : LlStore st ( ll_parse_store ( string_data l ) )
    ^ && && == . st status 1 ( ll_map_has envs ( string_data . st val ) ) ! ( ll_map_has owner ( string_data . st ptr ) )
}

// Does line `l`, which names a slot of an environment, leave `null` in it?
@ __tz_leaves_null String l → b {
    ? ( string_starts_with l `store i8* null, ` ) { ^ T } {}
    // (its address in the frame's table, whose own places are no such slots)
    ? == 2 ( __tz_entry l ) { ^ ! ( string_starts_with ( __tz_stored l ) `%__jc` ) } {}
    ? ( string_ends_with l ` = alloca i8*` ) { ^ T } {}
    ? ( __tz_pushes l `nurl_jdrop_cloenv` ) { ^ ! ( string_contains l `, ptr %` ) } {}
    ? ( __tz_forgets l ) { ^ T } {}
    ^ && ( string_starts_with l `%` ) ( string_contains l ` = load i8*, ` )
}

// Is the frame's table whole where it is registered: its first word the number N of its pairs, its
// entries 1 to 2N, each written once, in front of its one registration and in the same block? (The runtime
// visits as many pairs as the word says.)
@ __tz_whole LlFn f → b {
    : ( Vec i ) put ( vec_new [i] )
    : ~ i pairs -1
    : ~ i len -1
    : ~ i at -1
    : ~ b reg F
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ? ( string_contains ( vec_at [String] ls j ) `%__jc` ) ( string_trim ( vec_at [String] ls j ) ) ( string_new )
            : b size && ( string_starts_with l `store ptr inttoptr (i64 ` ) ( string_ends_with l ` to ptr), ptr %__jc` )
            : b entry != 0 ( __tz_entry l )
            ? || size entry {
                ? || reg && >= at 0 != at b { ^ F } {}
                = at b
            } {}
            ? size { ? >= pairs 0 { ^ F } {} = pairs ( __tz_num l 24 ) } {}
            ? entry {
                : i k ( __tz_num l + ( nurl_str_find ( string_data l ) `, ptr %__jc` ) 11 )
                ? ( tv_vec_has_i put k ) { ^ F } {}
                ( vec_push [i] put k )
            } {}
            ? ( string_starts_with l `%__jc = alloca [` ) { = len ? ( string_ends_with l ` x ptr]` ) ( __tz_num l 16 ) -1 } { ? ( string_starts_with l `%__jc` ) {
                    // (`%__jcK` is the address of entry K)
                    : i k ( __tz_num l 5 )
                    : String want ( string_from `%__jc` )
                    ( string_push_int want k )
                    ( string_push_str want ` = getelementptr inbounds [` )
                    ( string_push_int want len )
                    ( string_push_str want ` x ptr], ptr %__jc, i64 0, i64 ` )
                    ( string_push_int want k )
                    ? ! ( string_eq l want ) { ^ F } {}
                } {} }
            ? ( __tz_pushes l `nurl_jframe_clo_drop` ) { ? || reg != at b { ^ F } {} = reg T } {}
            = j + j 1
        }
        = b + b 1
    }
    : i n ( vec_len [i] put )
    ? || || ! reg < pairs 1 || != n * 2 pairs != len + n 1 { ^ F } {}
    // (N times two entries, no two the same, none past the last: each of them)
    : ~ i k 0
    ~ < k n { ? || < ( vec_at [i] put k ) 1 > ( vec_at [i] put k ) n { ^ F } {} = k + k 1 }
    ^ T
}

// The number written at `at` of `l`; -1 where none is, or one of more than nine digits.
@ __tz_num String l i at → i {
    : ~ i e at
    : ~ i v 0
    ~ && && < e ( string_len l ) < e + at 9 && >= ( string_get l e ) 48 <= ( string_get l e ) 57 { = v + * v 10 - ( string_get l e ) 48 = e + e 1 }
    : b more && < e ( string_len l ) ( ll_is_digit ( string_get l e ) )
    ^ ? || more == e at -1 v
}

// Is `l`, which names the frame's table, one of the lines that nurlc writes of it?
@ __tz_of_table String l → b {
    ? || ( string_starts_with l `%__jc = alloca [` ) != 0 ( __tz_entry l ) { ^ T } {}
    ? && ( string_starts_with l `store ptr inttoptr (i64 ` ) ( string_ends_with l ` to ptr), ptr %__jc` ) { ^ T } {}
    ? && ( string_starts_with l `%__jc` ) ( string_contains l ` x ptr], ptr %__jc, i64 0, i64 ` ) { ^ ( string_contains l ` = getelementptr inbounds [` ) } {}
    ^ || ( __tz_pushes l `nurl_jframe_clo_drop` ) ( nc_is l `call void @nurl_journal_forget_slot(ptr %__jc)` )
}

// Does `@__jglue_T`, `ty` being T, release nothing: is it the load and the call that nurlc writes, and
// what it calls a function that returns?
@ __tz_glue_empty TvCtx ctx LlMod m s ty → b {
    : String jn ( string_from `__jglue_` )
    ( string_push_str jn ty )
    : String gn ( string_from `__nurl_fn.drop_glue__` )
    ( string_push_str gn ty )
    : i gi ( ll_map_get . ctx fn_ix ( string_data gn ) )
    : i ji ( ll_map_get . ctx fn_ix ( string_data jn ) )
    ? || < gi 0 < ji 0 { ^ F } {}
    : ( Vec String ) gl ( __tz_body ( vec_at [LlFn] . m fns gi ) )
    ? ! && == ( vec_len [String] gl ) 1 ( string_eq ( vec_at [String] gl 0 ) ( string_from `ret void` ) ) { ^ F } {}
    : ( Vec String ) jl ( __tz_body ( vec_at [LlFn] . m fns ji ) )
    ? != ( vec_len [String] jl ) 3 { ^ F } {}
    // (`%v = load %T, ptr %p`, %p its parameter, and %v handed on)
    : LlFn jf ( vec_at [LlFn] . m fns ji )
    : LlLoad ld ( ll_parse_load ( string_data ( vec_at [String] jl 0 ) ) )
    : LlCall c ( ll_parse_call ( string_data ( vec_at [String] jl 1 ) ) )
    ? || || != 1 ( vec_len [String] . jf params ) != . ld status 1 != 1 ( vec_len [String] . c raw_args ) { ^ F } {}
    : String want ( string_from `%` )
    ( string_push_str want ty )
    ? || ! ( string_eq . ld ptr ( vec_at [String] . jf params 0 ) ) ! ( string_eq . ld ty want ) { ^ F } {}
    ( string_push_str want ` ` )
    ( string_push_str want ( string_data . ld reg ) )
    : String callee ( string_from `@` )
    ( string_push_str callee ( string_data gn ) )
    ^ && && ( string_eq . c callee callee ) ( string_eq ( string_trim ( vec_at [String] . c raw_args 0 ) ) want ) ( string_eq ( vec_at [String] jl 2 ) ( string_from `ret void` ) )
}

// The lines of a function of one block.
@ __tz_body LlFn f → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    ? != ( vec_len [LlBlock] . f blocks ) 1 { ^ out } {}
    : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks 0 ) lines
    : ~ i j 0
    ~ < j ( vec_len [String] ls ) {
        : String l ( string_trim ( vec_at [String] ls j ) )
        ? > ( string_len l ) 0 { ( vec_push [String] out l ) } {}
        = j + j 1
    }
    ^ out
}

// Does `f` have what tz_norm asks of? Does it register a closure's environment, a frame's table of them, or a destructor's parameter?
@ tz_any LlFn f b glue → b {
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? && ( string_starts_with l `  call void @nurl_journal_push_drop2(` ) || || ( string_ends_with l `@nurl_jdrop_cloenv)` ) ( string_ends_with l `@nurl_jframe_clo_drop)` ) && glue ( string_contains l `, ptr @__jglue_` ) { ^ T } {}
            = j + j 1
        }
        = b + b 1
    }
    ^ F
}

// Line `l` without what is before it, where it is one of the journal's, or an entry of the frame's table, or
// where each is asked for (`all`) one that may name a slot; empty for any other.
@ __tz_word String l b all → String {
    ? || || all ( string_starts_with l `  call void @nurl_journal_` ) ( string_starts_with l `  store ptr %` ) { ^ ( string_trim l ) } {}
    ^ ( string_new )
}
