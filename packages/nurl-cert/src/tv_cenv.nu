// tv_cenv.nu — a closure environment's destructors, for the drop validator (AGORA-1972)
//
// `__cenv_drop.<closure>(i8* %env)` releases what an environment owns, and
// `__cenv_odrop.<closure>` what one owns that took over what it only viewed
// (`nurl_closure_adopt`). `%env` is an address, so the walk of tv.nu has nothing to say of
// what they load through it. They are read here as nurlc writes them
// (compiler/nurlc.nu, gen_env_vtable): the captures in order, each line made anew from the
// environment's own layout ENV and compared,
//
//     %pK = getelementptr ENV, ENV* %t, i32 0, i32 K
//     %vK = load T, T* %pK
//     call void @__nurl_fn.drop__T(T %vK)          (a closure's: its environment, released)
//
// under a mark where the body may have taken the capture over (`%tkpK`), or a flag of the
// environment's own (`%foN`). Where a release may panic and more is to go, that is in the
// journal, as `<name>.from<n>`, which is then the rest.
//
// What must be released is not the destructor's to say. The environment's copy
// (`__cenv_clone.`) makes a new one of each value it owns, and `__cenv_adopt.` of each it
// views: a destructor releases what its copy copies, `__cenv_odrop.` those and what is
// adopted, each once.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `util.nu`
$ `llvm_ir.nu`
$ `tv_core.nu`
$ `tv_help.nu`
$ `tv_glue.nu`

: TcEnv {
    // ENV as it is written, and its fields
    String ty
    ( Vec String ) fields
}

// A function's lines, one after another, with each block but the first by its label.
@ __tc_lines LlFn f → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : ~ i k 0
    ~ < k ( vec_len [LlBlock] . f blocks ) {
        ? > k 0 {
            : String l ( string_clone . ( vec_at [LlBlock] . f blocks k ) label )
            ( string_push_char l 58 )
            ( vec_push [String] out l )
        } {}
        : ( Vec String ) ls ( _th_lines f k )
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) { ( vec_push [String] out ( vec_at [String] ls j ) ) = j + j 1 }
        = k + k 1
    }
    ^ out
}

@ __tc_at ( Vec String ) ls i k → String { ^ ? < k ( vec_len [String] ls ) ( string_clone ( vec_at [String] ls k ) ) ( string_new ) }

// The number `l` goes on with past `pre`, -1 for none.
@ __tc_num String l s pre → i {
    ? ! ( string_starts_with l pre ) { ^ -1 } {}
    : i a ( nurl_str_len pre )
    : ~ i z a
    ~ & < z ( string_len l ) ( ll_is_digit ( string_get l z ) ) { = z + z 1 }
    ^ ? | == z a > - z a 6 -1 ( nurl_str_to_int ( string_data ( string_substr l a - z a ) ) )
}

// `<a><n><b>`
@ __tc_reg s a i n s b → String {
    : String o ( string_from a )
    ( string_push_int o n )
    ( string_push_str o b )
    ^ o
}

// `<reg> = getelementptr ENV, ENV* %t, i32 0, i32 K`
@ __tc_place TcEnv e String reg i k → String {
    : String o ( string_clone reg )
    ( string_push_str o ` = getelementptr ` )
    ( string_push_str o ( string_data . e ty ) )
    ( string_push_str o `, ` )
    ( string_push_str o ( string_data . e ty ) )
    ( string_push_str o `* %t, i32 0, i32 ` )
    ( string_push_int o k )
    ^ o
}

// `%tkpK = getelementptr ENV, ptr %t, i32 0, i32 <marks>, i32 <K - 1>`: the marks stand past
// the captures, one bit for each. Empty where ENV has none.
@ __tc_mark TcEnv e i k → String {
    : ~ i g 1
    ~ & < g ( vec_len [String] . e fields ) ! & ( string_starts_with ( vec_at [String] . e fields g ) `[` ) ( string_ends_with ( vec_at [String] . e fields g ) ` x i1]` ) { = g + g 1 }
    ? >= g ( vec_len [String] . e fields ) { ^ ( string_new ) } {}
    : String pl ( __tc_reg `%tkp` k ` = getelementptr ` )
    ( string_push_str pl ( string_data . e ty ) )
    ( string_push_str pl `, ptr %t, i32 0, i32 ` )
    ( string_push_int pl g )
    ( string_push_str pl `, i32 ` )
    ( string_push_int pl - k 1 )
    ^ pl
}

// Is `l` `<reg> = load T, T* <at>`, T field `k`'s type (`, align 16` past it, or not)?
@ __tc_load TcEnv e String l String reg String at i k → b {
    : s ty ( string_data ( vec_at [String] . e fields k ) )
    : String o ( string_clone reg )
    ( string_push_str o ` = load ` )
    ( string_push_str o ty )
    ( string_push_str o `, ` )
    ( string_push_str o ty )
    ( string_push_str o `* ` )
    ( string_push_str o ( string_data at ) )
    ? ( string_eq l o ) { ^ T } {}
    ( string_push_str o `, align 16` )
    ^ ( string_eq l o )
}

// The environment's layout, from the line that gives `%t` its type.
@ __tc_env String l → ?TcEnv {
    ? ! & ( string_starts_with l `%t = bitcast i8* %env to {` ) ( string_ends_with l `}*` ) { ^ @ ?TcEnv { F } } {}
    : String ty ( string_substr l 25 - ( string_len l ) 26 )
    : ( Vec String ) raw ( ll_split_top ( slice_of_str ( string_data ty ) ) 1 - ( string_len ty ) 1 )
    : ( Vec String ) fs ( vec_new [String] )
    : ~ i k 0
    ~ < k ( vec_len [String] raw ) { ( vec_push [String] fs ( string_trim ( vec_at [String] raw k ) ) ) = k + k 1 }
    ^ @ ?TcEnv { T @ TcEnv { ty fs } }
}

// What a destructor releases so far: the captures by their place, the flags they are
// released under, and how many parts there were.
: TcSeen {
    ( HashMap String i ) plain
    // those of them under a mark that the body may have taken them over
    ( HashMap String i ) marked
    ( HashMap String i ) flags
    ( HashMap String i ) under
    // the last flag, and the capture under it
    i lf
    i lu
    i n
    b panics
}

@ __tc_nothing → TcSeen { ^ @ TcSeen { ( map_new [String i] ) ( map_new [String i] ) ( map_new [String i] ) ( map_new [String i] ) 0 0 0 F } }

@ __tc_key i k → String { : String o ( string_new ) ( string_push_int o k ) ^ o }

// The release of the value at `<p>K`, field `k`, from line `at` on: its place, its load and
// its type's own destructor. Where it is over; -1 for anything else.
@ __tc_value LlMod m TcEnv e ( Vec String ) ls i at s p s v s x i reg i k ( @ b String ) panics inout b may → i {
    ? | < k 1 >= k ( vec_len [String] . e fields ) { ^ -1 } {}
    : String pr ( __tc_reg p reg `` )
    : String vr ( __tc_reg v reg `` )
    ? ! & ( string_eq ( __tc_at ls at ) ( __tc_place e pr k ) ) ( __tc_load e ( __tc_at ls + at 1 ) vr pr k ) { ^ -1 } {}
    : String ty ( vec_at [String] . e fields k )
    : String nty ( tg_norm ( string_data ty ) )
    : ~ i q + at 2
    ? ( _tg_is_closure ( string_data nty ) ) {
        // (a closure's environment is all it has)
        : String ex ( __tc_reg x reg ` = extractvalue ` )
        ( string_push_str ex ( string_data ty ) )
        ( string_push_str ex ` ` )
        ( string_push_str ex ( string_data vr ) )
        ( string_push_str ex `, 1` )
        : String call ( string_from `call void @nurl_closure_drop(i8* ` )
        ( string_push_str call ( string_data ( __tc_reg x reg `)` ) ) )
        ? ! & ( string_eq ( __tc_at ls q ) ex ) ( string_eq ( __tc_at ls + q 1 ) call ) { ^ -1 } {}
        ? ( panics ( string_clone call ) ) { = may T } {}
        ^ + q 2
    } {}
    : String l ( __tc_at ls q )
    : String tail ( string_from `(` )
    ( string_push_str tail ( string_data ty ) )
    ( string_push_str tail ` ` )
    ( string_push_str tail ( string_data vr ) )
    ( string_push_str tail `)` )
    : i n - - ( string_len l ) ( string_len tail ) 27
    ? | | ! ( string_starts_with l `call void @__nurl_fn.drop__` ) ! ( string_ends_with l ( string_data tail ) ) < n 1 { ^ -1 } {}
    ? ! ( _tg_named m ( string_substr l 27 n ) ( string_data nty ) ) { ^ -1 } {}
    ? ( panics ( string_clone l ) ) { = may T } {}
    ^ + q 1
}

// One capture's release from line `at` on, put in `sn`; where it is over, -1 for none.
@ __tc_part LlMod m TcEnv e ( Vec String ) ls i at ( @ b String ) panics inout TcSeen sn inout b may → i {
    : String l ( __tc_at ls at )
    : ~ i k ( __tc_num l `%p` )
    ? >= k 0 {
        ? ( ll_map_has . sn plain ( string_data ( __tc_key k ) ) ) { ^ -1 } {}
        ( ll_map_set . sn plain ( string_data ( __tc_key k ) ) 1 )
        = . sn n + . sn n 1
        ^ ( __tc_value m e ls at `%p` `%v` `%e` k k panics may )
    } {}
    = k ( __tc_num l `%tkp` )
    ? >= k 1 {
        : String pl ( __tc_mark e k )
        ? == 0 ( string_len pl ) { ^ -1 } {}
        : String ld ( __tc_reg `%tk` k ` = load i1, ptr ` )
        ( string_push_str ld ( string_data ( __tc_reg `%tkp` k `` ) ) )
        : String br ( __tc_reg `br i1 %tk` k `, label %tkz` )
        ( string_push_int br k )
        ( string_push_str br `, label %tky` )
        ( string_push_int br k )
        ? ! & & ( string_eq l pl ) ( string_eq ( __tc_at ls + at 1 ) ld ) & ( string_eq ( __tc_at ls + at 2 ) br ) ( string_eq ( __tc_at ls + at 3 ) ( __tc_reg `tky` k `:` ) ) { ^ -1 } {}
        ? ( ll_map_has . sn plain ( string_data ( __tc_key k ) ) ) { ^ -1 } {}
        ( ll_map_set . sn plain ( string_data ( __tc_key k ) ) 1 )
        ( ll_map_set . sn marked ( string_data ( __tc_key k ) ) 1 )
        = . sn n + . sn n 1
        : i z ( __tc_value m e ls + at 4 `%p` `%v` `%e` k k panics may )
        ? | < z 0 ! & ( string_eq ( __tc_at ls z ) ( __tc_reg `br label %tkz` k `` ) ) ( string_eq ( __tc_at ls + z 1 ) ( __tc_reg `tkz` k `:` ) ) { ^ -1 } {}
        ^ + z 2
    } {}
    = k ( __tc_num l `%fo` )
    ? | < k 1 >= k ( vec_len [String] . e fields ) { ^ -1 } {}
    // (a flag of the environment's own, and the capture it is of)
    : String br ( __tc_reg `br i1 %lo` k `, label %yo` )
    ( string_push_int br k )
    ( string_push_str br `, label %zo` )
    ( string_push_int br k )
    : b head & & ( string_eq l ( __tc_place e ( __tc_reg `%fo` k `` ) k ) ) ( nc_is ( vec_at [String] . e fields k ) `i1` ) ( __tc_load e ( __tc_at ls + at 1 ) ( __tc_reg `%lo` k `` ) ( __tc_reg `%fo` k `` ) k )
    ? ! & & head ( string_eq ( __tc_at ls + at 2 ) br ) ( string_eq ( __tc_at ls + at 3 ) ( __tc_reg `yo` k `:` ) ) { ^ -1 } {}
    : String at_l ( __tc_at ls + at 4 )
    : i of ( nurl_str_to_int ( string_data ( ll_last_word ( string_data at_l ) ) ) )
    ? | | ( ll_map_has . sn flags ( string_data ( __tc_key k ) ) ) ( ll_map_has . sn under ( string_data ( __tc_key of ) ) ) ( ll_map_has . sn plain ( string_data ( __tc_key of ) ) ) { ^ -1 } {}
    // (nurlc numbers the flags in the order of the captures they are of)
    ? | <= k . sn lf <= of . sn lu { ^ -1 } {}
    = . sn lf k
    = . sn lu of
    ( ll_map_set . sn flags ( string_data ( __tc_key k ) ) 1 )
    ( ll_map_set . sn under ( string_data ( __tc_key of ) ) 1 )
    = . sn n + . sn n 1
    : i z ( __tc_value m e ls + at 4 `%qo` `%vo` `%eo` k of panics may )
    ? | < z 0 ! & ( string_eq ( __tc_at ls z ) ( __tc_reg `br label %zo` k `` ) ) ( string_eq ( __tc_at ls + z 1 ) ( __tc_reg `zo` k `:` ) ) { ^ -1 } {}
    ^ + z 2
}

@ __tc_fn LlMod m TvCtx ctx s name → ?LlFn {
    : i fi ( ll_map_get . ctx fn_ix name )
    ? < fi 0 { ^ @ ?LlFn { F } } {}
    : LlFn f ( vec_at [LlFn] . m fns fi )
    ? | . f unread != 1 ( vec_len [String] . f params ) { ^ @ ?LlFn { F } } {}
    ? ! & ( nc_is ( vec_at [String] . f params 0 ) `%env` ) ( nc_is ( vec_at [String] . f ptypes 0 ) `i8*` ) { ^ @ ?LlFn { F } } {}
    ^ @ ?LlFn { T f }
}

// What `<kind><closure>` stores anew in environment `e`: the captures by their place, and
// the flags it takes down in the one it was copied from. None where it is no copy of one
// of these.
@ __tc_copied LlMod m TvCtx ctx s kind String clo TcEnv e → ?TcSeen {
    : TcSeen sn ( __tc_nothing )
    : String nm ( string_from kind )
    ( string_push_str nm ( string_data clo ) )
    ? < ( ll_map_get . ctx fn_ix ( string_data nm ) ) 0 { ^ @ ?TcSeen { T sn } } {}
    ?? ( __tc_fn m ctx ( string_data nm ) ) {
        T f → {
            : ( Vec String ) ls ( __tc_lines f )
            ?? ( __tc_env ( __tc_at ls 0 ) ) {
                T e2 → { ? ! ( string_eq . e2 ty . e ty ) { ^ @ ?TcSeen { F } } {} }
                F → { ^ @ ?TcSeen { F } }
            }
            : ~ i k 1
            ~ < k ( vec_len [String] ls ) {
                : String l ( vec_at [String] ls k )
                : i mk ( __tc_num l `%tkp` )
                ? & >= mk 0 ! ( string_eq l ( __tc_mark e mk ) ) { ^ @ ?TcSeen { F } } {}
                // (review: a capture by the place its register is made of, not by its name)
                : i pk ( __tc_num l `%p` )
                ? & >= pk 0 ! ( string_eq l ( __tc_place e ( __tc_reg `%p` pk `` ) pk ) ) { ^ @ ?TcSeen { F } } {}
                : i fk ( __tc_num l `%nsf` )
                ? >= fk 0 {
                    : String from ( string_replace ( __tc_place e ( __tc_reg `%nsf` fk `` ) fk ) `* %t, ` `* %nsr, ` )
                    ? ! ( string_eq l from ) { ^ @ ?TcSeen { F } } {}
                } {}
                ? >= mk 0 { ( ll_map_set . sn marked ( string_data ( __tc_key mk ) ) 1 ) } {}
                ? ( string_starts_with l `store ` ) {
                    : LlStore st ( ll_parse_store ( string_data l ) )
                    ? != . st status 1 { ^ @ ?TcSeen { F } } {}
                    : i p ( __tc_num . st ptr `%p` )
                    : i fl ( __tc_num . st ptr `%nsf` )
                    ? >= p 0 { ( ll_map_set . sn plain ( string_data ( __tc_key p ) ) 1 ) } {}
                    ? >= fl 0 { ( ll_map_set . sn flags ( string_data ( __tc_key fl ) ) 1 ) } {}
                } {}
                = k + k 1
            }
            ^ @ ?TcSeen { T sn }
        }
        F → { ^ @ ?TcSeen { F } }
    }
}

// Is each key of `a` one of `b` or of `c`?
@ __tc_within ( HashMap String i ) a ( HashMap String i ) b ( HashMap String i ) c → b {
    : ( Vec String ) ks ( map_keys [String i] a )
    : ~ i k 0
    ~ < k ( vec_len [String] ks ) {
        : s ky ( string_data ( vec_at [String] ks k ) )
        ? ! | ( ll_map_has b ky ) ( ll_map_has c ky ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// Is each capture under a flag of the environment's own one that no copy or adoption takes,
// and is no other of its type left out of both, which the flag might be of?
@ __tc_alone TcEnv e TcSeen sn TcSeen has TcSeen lent → b {
    ? == 0 ( map_len [String i] . sn under ) { ^ T } {}
    : ~ i k 1
    ~ < k ( vec_len [String] . e fields ) {
        : String ky_s ( __tc_key k )
        : s ky ( string_data ky_s )
        : b known | ( ll_map_has . has plain ky ) ( ll_map_has . lent plain ky )
        ? ( ll_map_has . sn under ky ) {
            ? known { ^ F } {}
            : String ty ( tg_norm ( string_data ( vec_at [String] . e fields k ) ) )
            : ~ i j 1
            ~ < j ( vec_len [String] . e fields ) {
                : String jy_s ( __tc_key j )
                : s jy ( string_data jy_s )
                ? & & ( string_eq ( tg_norm ( string_data ( vec_at [String] . e fields j ) ) ) ty ) ! ( ll_map_has . sn under jy ) ! | ( ll_map_has . has plain jy ) ( ll_map_has . lent plain jy ) { ^ F } {}
                = j + j 1
            }
        } {}
        = k + k 1
    }
    ^ T
}

// The key of `takes` that says that stage `name` is one its destructor goes on to.
@ __tc_seen_key String name → String {
    : String k ( string_clone name )
    ( string_push_str k `\tenv, a stage` )
    ^ k
}

// Destructor `name` of the environment of closure `clo`, with its stages: does it release
// what it must, once?
@ __tc_right LlMod m TvCtx ctx b journal ( @ b String ) panics String name String clo → b {
    : ~ TcSeen sn ( __tc_nothing )
    : ~ String cur ( string_clone name )
    : ~ ? TcEnv env @ ?TcEnv { F }
    : ~ b pushed F
    : ~ b regs F
    : ~ b bare F
    : ~ b more T
    ~ more {
        = more F
        : LlFn f ?? ( __tc_fn m ctx ( string_data cur ) ) { T g → g F → { ^ F } }
        : ( Vec String ) ls ( __tc_lines f )
        : TcEnv e ?? ( __tc_env ( __tc_at ls 0 ) ) { T x → x F → { ^ F } }
        ?? env {
            T x → { ? ! ( string_eq . x ty . e ty ) { ^ F } {} }
            F → {}
        }
        = env @ ?TcEnv { T @ TcEnv { ( string_clone . e ty ) ( vec_clone [String] . e fields ) } }
        : ~ i at 1
        ? & == 0 . sn n ( nc_is ( __tc_at ls 1 ) `call void @nurl_journal_push(i8* %env)` ) { = pushed T = at 2 } {}
        : ~ b over F
        ~ ! over {
            : String l ( __tc_at ls at )
            ? & ( nc_is l `ret void` ) == + at 1 ( vec_len [String] ls ) { = over T } {
                : String next ( string_clone name )
                ( string_push_str next `.from` )
                ( string_push_int next + . sn n 1 )
                : String reg ( string_from `call void @nurl_journal_push_drop2(ptr %env, ptr null, ptr @` )
                ( string_push_str reg ( string_data next ) )
                ( string_push_str reg `)` )
                : b staged ( string_eq l reg )
                ? staged { = at + at 1 = regs T } {}
                : ~ b may F
                = at ( __tc_part m e ls at panics sn may )
                ? < at 0 { ^ F } {}
                ? may { = . sn panics T } {}
                : String go ( string_from `musttail call void @` )
                ( string_push_str go ( string_data next ) )
                ( string_push_str go `(i8* %env)` )
                // (where none is caught, or this one cannot panic, nurlc writes it with no journal)
                : b on ? staged ( nc_is ( __tc_at ls at ) `call void @nurl_journal_forget_slot(ptr %env)` ) F
                ? on { = at + at 1 } {}
                ? | staged & | ! may ! journal ( string_eq ( __tc_at ls at ) go ) {
                    // (the rest is the stage the journal had while this one went)
                    ? ! & & == staged on ( string_eq ( __tc_at ls at ) go ) & ( nc_is ( __tc_at ls + at 1 ) `ret void` ) == + at 2 ( vec_len [String] ls ) { ^ F } {}
                    ? & may ! staged { = bare T } {}
                    ( ll_map_set . ctx takes ( string_data ( __tc_seen_key next ) ) 1 )
                    = cur next
                    = more T
                    = over T
                } {
                    // (one that may panic, with more to go and nobody to see to it)
                    ? & & may journal ! ( nc_is ( __tc_at ls at ) `ret void` ) { ^ F } {}
                }
            }
        }
    }
    // (the environment's own block: the runtime frees it past the return)
    // (…where one may be caught here (AGORA-2024: tv_ctx_load_may_panic). Where any of a
    // destructor's journal stands one may be, and all that is needed must stand)
    ? | & | regs & . sn panics journal ! pushed & | regs pushed bare { ^ F } {}
    ?? env {
        T e → {
            : TcSeen has ?? ( __tc_copied m ctx `__cenv_clone.` clo e ) { T x → x F → { ^ F } }
            : TcSeen lent ? ( string_starts_with name `__cenv_odrop.` ) ?? ( __tc_copied m ctx `__cenv_adopt.` clo e ) { T x → x F → { ^ F } } ( __tc_nothing )
            ? ! & ( __tc_within . sn marked . has marked . has marked ) ( __tc_within . has marked . sn marked . sn marked ) { ^ F } {}
            ? ! ( __tc_alone e sn has lent ) { ^ F } {}
            ^ & & & ( __tc_within . sn plain . has plain . lent plain ) ( __tc_within . has plain . sn plain . sn plain ) ( __tc_within . lent plain . sn plain . sn plain ) & ( __tc_within . sn flags . has flags . has flags ) ( __tc_within . has flags . sn flags . sn flags )
        }
        F → { ^ F }
    }
}

// Is `f`, where it is an environment's destructor or a stage of one, as nurlc writes it?
@ tc_right LlFn f LlMod m TvCtx ctx b journal ( @ b String ) panics → b {
    : i pre ? ( string_starts_with . f name `__cenv_drop.` ) 12 ? ( string_starts_with . f name `__cenv_odrop.` ) 13 0
    ? | == pre 0 == 0 ( map_len [String i] . ctx part_ix ) { ^ T } {}
    : i st ( nurl_str_find ( string_data . f name ) `.from` )
    : String name ? < st 0 ( string_clone . f name ) ( string_substr . f name 0 st )
    // (asked once for a destructor and all its stages: by a key no function has)
    : String key ( string_clone name )
    ( string_push_str key ? journal `\tenv, journaled` `\tenv` )
    : ~ i known ( ll_map_get . ctx takes ( string_data key ) )
    ? < known 0 {
        = known ? ( __tc_right m ctx journal panics name ( string_substr name pre - ( string_len name ) pre ) ) 1 0
        ( ll_map_set . ctx takes ( string_data key ) known )
    } {}
    // (a stage nothing goes on to is none of nurlc's)
    ^ & == known 1 | < st 0 ( ll_map_has . ctx takes ( string_data ( __tc_seen_key . f name ) ) )
}
