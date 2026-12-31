// tv_own.nu — a call whose result is owned on some calls only, for the drop validator
//
// The core IR says of some functions that their result is the caller's on some calls
// and lent out of an argument on others (`retdyn=1`). nurlc asks which it was right
// after the call, and gives the drop flag of the value's slot that answer:
//
//     %r = call T @f(…)
//     %own = call i1 @__nurl_ret_own(ptr @…, ptr @…)
//     … store i1 %own, i1* %flag
//
// One value of the walk cannot be both. So the function is read with its paths parted
// at such a call: `%own` is `true` on one, where the call is `@f.tvown`, whose result
// is the caller's, and `false` on the other, where it is `@f.tvlent`, whose result is a
// view of the arguments it is lent out of. Every block the call leads to is there once
// for each case, its registers and its label with the case's name behind them, up to
// the call itself, where a loop meets both again. A run of the function takes one of
// the two at every call, so each of its paths is one of the graph.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `util.nu`
$ `llvm_ir.nu`
$ `tv_core.nu`

// at most so many blocks, and calls parted
: i TOW_BLOCKS 600
: i TOW_CALLS 24

@ _tow_label s w → String {
    : String t ( string_trim ( string_from w ) )
    ^ ? ( string_starts_with t `%` ) ( string_substr t 1 - ( string_len t ) 1 ) t
}

// The answer the module gives at compile time to the question on line `l`
// (`@__nurl_ret_own(ptr @.__nurl_retdyn.N, ptr @.__nurl_retown.N)`: the second, where
// the first is a constant false), 0 or 1; -1 where it is asked at run time.
@ _tow_known LlMod m s l → i {
    : LlCall pc ( ll_parse_call l )
    ? != 2 ( vec_len [String] . pc raw_args ) { ^ -1 } {}
    : String d ( string_trim ( vec_at [String] . pc raw_args 0 ) )
    : String o ( string_trim ( vec_at [String] . pc raw_args 1 ) )
    ? | ! ( string_starts_with d `ptr @` ) ! ( string_starts_with o `ptr @` ) { ^ -1 } {}
    ? != 0 ( ll_map_get . m consts ( string_data ( string_substr d 4 - ( string_len d ) 4 ) ) ) { ^ -1 } {}
    ^ ( ll_map_get . m consts ( string_data ( string_substr o 4 - ( string_len o ) 4 ) ) )
}

// …or -1 where what `callee`, called right before, tells at run time is not known either.
@ __tow_answered TvCtx ctx LlMod m s l String callee → i {
    : i known ( _tow_known m l )
    ^ ? >= known 0 known ( __tow_told ctx m l callee )
}

// 1 where `callee`, called right before the question on line `l`, answers it `true` whenever it
// returns (tow_tellers); -1 where that is not known.
@ __tow_told TvCtx ctx LlMod m s l String callee → i {
    : i at ( nurl_str_find l `@.__nurl_retdyn.` )
    ? < at 0 { ^ -1 } {}
    : ( Slice u ) t ( slice_of_str l )
    : ~ i z + at 16
    ~ && < z ( slice_len [u] t ) && >= ( slice_byte t z ) 48 <= ( slice_byte t z ) 57 { = z + z 1 }
    : String key ( ll_cut t + at 16 - - z at 16 )
    ( string_push_str key `|` )
    ( string_push_str key ( string_data callee ) )
    // (the module says that the answer is told at all: `@__nurl_hown_pub` tells none by a key that is false)
    ? != 1 ( ll_map_get . m consts ( string_data ( ll_cut t at - z at ) ) ) { ^ -1 } {}
    ^ ? ( ll_map_has . ctx tells_true ( string_data key ) ) 1 -1
}

// (AGORA-2177) The functions that tell at run time who owns their result, and tell the caller that it
// does each time: `<N>|<name>` for one that ends each block it returns from with
//     call void @__nurl_hown_pub(ptr @.__nurl_retdyn.<N>, ptr %s)
//     ret …
// where %s, a slot of its own, is given `true` in its first block, and nowhere anything else.
@ tow_tellers LlMod m TvCtx ctx → v {
    ? ! ( ll_map_has . ctx asked `@__nurl_hown_pub` ) { ^ } {}
    : ~ i fi 0
    ~ < fi ( vec_len [LlFn] . m fns ) {
        : String key ( __tow_tells_true ( vec_at [LlFn] . m fns fi ) )
        ? > ( string_len key ) 0 { ( ll_map_set . ctx tells_true ( string_data key ) 1 ) } {}
        = fi + fi 1
    }
}

@ __tow_tells_true LlFn f → String {
    // what each return is told by: one line, the same one
    : ~ String tells ( string_new )
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : i n ( vec_len [String] ls )
        // (an end that is no branch is a return, or is not read)
        ? | == n 0 && ! ( string_starts_with ( vec_at [String] ls ? > n 0 - n 1 0 ) `  ret ` ) ! | ( ll_is_br ( string_data ( vec_at [String] ls ? > n 0 - n 1 0 ) ) ) ( string_starts_with ( vec_at [String] ls ? > n 0 - n 1 0 ) `  unreachable` ) { ^ ( string_new ) } {}
        ? ( string_starts_with ( vec_at [String] ls - n 1 ) `  ret ` ) {
            ? < n 2 { ^ ( string_new ) } {}
            : String l ( vec_at [String] ls - n 2 )
            ? ! ( string_starts_with l `  call void @__nurl_hown_pub(ptr @.__nurl_retdyn.` ) { ^ ( string_new ) } {}
            ? == 0 ( string_len tells ) { = tells ( string_clone l ) } { ? ! ( string_eq tells l ) { ^ ( string_new ) } {} }
        } {}
        = b + b 1
    }
    ? == 0 ( string_len tells ) { ^ ( string_new ) } {}
    : LlCall c ( ll_parse_call ( string_data tells ) )
    ? | ! . c is_call != 2 ( vec_len [String] . c raw_args ) { ^ ( string_new ) } {}
    : String slot ( ll_last_word ( string_data ( string_trim ( vec_at [String] . c raw_args 1 ) ) ) )
    ? ! ( ll_is_reg ( string_data slot ) ) { ^ ( string_new ) } {}
    : ~ b given F
    : ~ b own F
    = b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            : String l ( vec_at [String] ls j )
            ? && ( ll_has_reg_tok ( string_data l ) ( string_data slot ) ) ! ( string_eq l tells ) {
                : LlStore st ( ll_parse_store ( string_data l ) )
                ? == . st status 1 {
                    ? ! && ( string_eq . st ptr slot ) | ( nc_is . st val `true` ) ( nc_is . st val `1` ) { ^ ( string_new ) } {}
                    ? == b 0 { = given T } {}
                } {
                    : LlAlloca pa ( ll_parse_alloca ( string_data l ) )
                    ? ! && == . pa status 1 ( string_eq . pa reg slot ) { ^ ( string_new ) } {}
                    = own T
                }
            } {}
            = j + j 1
        }
        = b + b 1
    }
    ? ! && given own { ^ ( string_new ) } {}
    : String d ( ll_last_word ( string_data ( string_trim ( vec_at [String] . c raw_args 0 ) ) ) )
    : String key ( string_substr d 16 - ( string_len d ) 16 )
    ( string_push_str key `|` )
    ( string_push_str key ( string_data . f name ) )
    ^ key
}

// `f` with the question at `x`, whose answer is `val`, left out (`named`: and the call given its name
// for that case).
@ __tow_answer LlFn f TowSite x b val b named → LlFn {
    : ( HashMap String i ) none ( map_new [String i] )
    : ( Vec LlBlock ) out ( vec_new [LlBlock] )
    : ~ i k 0
    ~ < k ( vec_len [LlBlock] . f blocks ) {
        : LlBlock b ( vec_at [LlBlock] . f blocks k )
        : ( Vec String ) ls ( vec_new [String] )
        : ~ i j 0
        ~ < j ( vec_len [String] . b lines ) {
            : String l ( vec_at [String] . b lines j )
            ? && named && == k . x b == j . x call { ( vec_push [String] ls ( __tow_case_call ( string_data l ) . x callee val ) ) } {}
            ? && | != k . x b != j . x ask ! && named && == k . x b == j . x call {
                ( vec_push [String] ls ? ( string_contains l ( string_data . x own ) ) ( _tow_line ( string_data l ) none `` ( string_data . x own ) ? val `true` `false` ) ( string_clone l ) )
            } {}
            = j + j 1
        }
        ( vec_push [LlBlock] out ( _tow_block ( string_data . b label ) ls ) )
        = k + k 1
    }
    ^ @ LlFn { ( string_clone . f name ) ( vec_clone [String] . f params ) ( vec_clone [String] . f ptypes ) . f unread out ( vec_clone [String] . f slots ) }
}

// The labels the block's last line goes to.
@ _tow_succs LlBlock b → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : i n ( vec_len [String] . b lines )
    ? == n 0 { ^ out } {}
    : s l ( string_data ( vec_at [String] . b lines - n 1 ) )
    ?? ( ll_br l ) {
        T x → { ( vec_push [String] out x ) }
        F → {
            : LlBrCond bc ( ll_br_cond l )
            ? . bc ok { ( vec_push [String] out ( string_clone . bc t_lab ) ) ( vec_push [String] out ( string_clone . bc e_lab ) ) } {}
        }
    }
    ^ out
}

// `l` with each register or label of `names` given `suffix` (as `%name`), and `%own`
// the constant `val`.
@ _tow_line s l ( HashMap String i ) names s suffix s own s val → String {
    : ( Slice u ) t ( slice_of_str l )
    : i n ( slice_len [u] t )
    : String o ( string_with_cap + n 16 )
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte t k )
        ? & == c 37 < + k 1 n {
            : ~ i z + k 1
            ~ & < z n ( ll_is_id_ch ( slice_byte t z ) ) { = z + z 1 }
            : String nm ( ll_cut t k - z k )
            ? ( nc_is nm own ) { ( string_push_str o val ) } {
                ( string_push_str o ( string_data nm ) )
                ? ( ll_map_has names ( string_data nm ) ) { ( string_push_str o suffix ) } {}
            }
            = k z
        } {
            ( string_push_char o c )
            = k + k 1
        }
    }
    ^ o
}

: TowSite {
    // the block, the line of the call, and that of the question; -1 for none
    i b
    i call
    i ask
    String own
    String callee
}

// The next call to part, or question to answer: a question, with the call before it, or
// a call the core IR says is one of these that nothing asks about.
@ __tow_site LlFn f TvCtx ctx → TowSite {
    : ~ i bi 0
    ~ < bi ( vec_len [LlBlock] . f blocks ) {
        : LlBlock b ( vec_at [LlBlock] . f blocks bi )
        : i n ( vec_len [String] . b lines )
        : ~ i k 0
        ~ < k n {
            : TowSite x ( __tow_site_at b bi k ctx )
            ? >= . x b 0 { ^ x } {}
            = k + k 1
        }
        = bi + bi 1
    }
    ^ ( __tow_none )
}

@ __tow_none → TowSite { ^ @ TowSite { -1 -1 -1 ( string_new ) ( string_new ) } }

// The one on line `k` of block `b`, the `bi`-th, if it is one.
@ __tow_site_at LlBlock b i bi i k TvCtx ctx → TowSite {
    : s l ( string_data ( vec_at [String] . b lines k ) )
    ? & >= ( nurl_str_find l `call ` ) 0 >= ( nurl_str_find l ` = ` ) 0 {
        : i q ( __tow_next b k )
        : b asked & >= q 0 >= ( nurl_str_find ( string_data ( vec_at [String] . b lines q ) ) ` = call i1 @__nurl_ret_own(` ) 0
        ? | asked ( __tow_dyn_call ctx l ) {
            : LlCall pc ( ll_parse_call l )
            ? & & . pc is_call ( string_starts_with . pc callee `@` ) > ( string_len . pc res ) 0 {
                : String cn ( string_substr . pc callee 1 - ( string_len . pc callee ) 1 )
                : ~ String own ( string_clone . pc res )
                ? asked { = own ( ll_first_word ( string_data ( vec_at [String] . b lines q ) ) ) } { ( string_push_str own `.own` ) }
                ^ @ TowSite { bi k ? asked q -1 own cn }
            } {}
        } {}
    } {}
    ^ ( __tow_none )
}

// The line after the `k`-th that is no comment, -1 for none.
@ __tow_next LlBlock b i k → i {
    : i n ( vec_len [String] . b lines )
    : ~ i q + k 1
    ~ < q n {
        : String t ( string_trim ( vec_at [String] . b lines q ) )
        ? & > ( string_len t ) 0 ! ( string_starts_with t `;` ) { ^ q } {}
        = q + q 1
    }
    ^ -1
}

// Does the call on line `l` hand back a struct, named or not?
@ __tow_aggr s l → b {
    : i at ( nurl_str_find l `call ` )
    ? < at 0 { ^ F } {}
    : ~ i e 0
    ^ ?? ( ll_take_type ( slice_of_str l ) + at 5 e ) {
        T t → & | ( string_starts_with t `%` ) ( string_starts_with t `{` ) ! ( string_ends_with t `*` )
        F → F
    }
}

// What the walk knows of `callee`, for the two names it has on the two paths.
@ __tow_ctx TvCtx ctx LlMod m String callee → b {
    : s c ( string_data callee )
    : i si ( ll_map_get . ctx sink_of c )
    ? | ! ( ll_map_has . ctx ret_dyn c ) < si 0 { ^ F } {}
    : ~ i k 0
    ~ < k 2 {
        : String nm ( string_clone callee )
        ( string_push_str nm ? == k 0 `.tvown` `.tvlent` )
        : s n ( string_data nm )
        ( ll_map_set . ctx sink_of n si )
        ( ll_map_set . ctx ret_fresh n ? == k 0 2 3 )
        ? ( ll_map_has . ctx known_fn c ) { ( ll_map_set . ctx known_fn n 1 ) } {}
        ? ( ll_map_has . ctx may_panic c ) { ( ll_map_set . ctx may_panic n 1 ) } {}
        ? == k 1 {
            : i mk ( ll_map_get . ctx dyn_lend c )
            ? > mk 0 { ( ll_map_set . ctx lend_of n mk ) ( ll_map_set . ctx lend_whole n 1 ) } {}
        } {}
        = k + k 1
    }
    ^ T
}

@ _tow_block s label ( Vec String ) lines → LlBlock { ^ @ LlBlock { ( string_from label ) lines } }

// `f` with its first such call parted.
@ __tow_part LlFn f TowSite x → ?LlFn {
    : i nb ( vec_len [LlBlock] . f blocks )
    : LlBlock b0 ( vec_at [LlBlock] . f blocks . x b )
    : ( HashMap String i ) ix ( map_new [String i] )
    : ~ i k 0
    ~ < k nb { ( ll_map_set ix ( string_data . ( vec_at [LlBlock] . f blocks k ) label ) k ) = k + k 1 }
    // the blocks the call leads to, without its own, and those a path that has not come
    // to it leads to
    : ( Vec i ) in ( vec_zeroed [i] nb )
    ? ! ( __tow_reach . f blocks ix . x b F in ) { ^ @ ?LlFn { F } } {}
    : ( Vec i ) pre ( vec_zeroed [i] nb )
    ? ! ( __tow_reach . f blocks ix . x b T pre ) { ^ @ ?LlFn { F } } {}
    // the names given the case's: their labels, and the registers defined past the call
    : ( HashMap String i ) names ( map_new [String i] )
    : ( HashMap String i ) labels ( map_new [String i] )
    = k 0
    ~ < k nb {
        : LlBlock b ( vec_at [LlBlock] . f blocks k )
        ? | == 1 ( vec_at [i] in k ) == k . x b {
            ? != k . x b {
                : String ln ( string_from `%` )
                ( string_push_str ln ( string_data . b label ) )
                ( ll_map_set names ( string_data ln ) 1 )
                ( ll_map_set labels ( string_data ln ) 1 )
            } {}
            : ~ i j ? == k . x b . x call 0
            ~ < j ( vec_len [String] . b lines ) {
                : s l ( string_data ( vec_at [String] . b lines j ) )
                : String w ( ll_first_word l )
                ? & ( string_starts_with w `%` ) > ( nurl_str_find l ` = ` ) 0 { ( ll_map_set names ( string_data w ) 1 ) } {}
                // (a slot is one, whichever path it is named on)
                ? > ( nurl_str_find l ` = alloca ` ) 0 { ^ @ ?LlFn { F } } {}
                = j + j 1
            }
        } {}
        = k + k 1
    }
    // (what a join may take from either case: the blocks that are there for each, the
    // end of the call's own among them)
    : ( HashMap String i ) from ( map_new [String i] )
    = k 0
    ~ < k nb {
        ? | == 1 ( vec_at [i] in k ) == k . x b {
            : String ln ( string_from `%` )
            ( string_push_str ln ( string_data . ( vec_at [LlBlock] . f blocks k ) label ) )
            ( ll_map_set from ( string_data ln ) 1 )
        } {}
        = k + k 1
    }
    : ~ ( Vec LlBlock ) out ( vec_new [LlBlock] )
    // the blocks as they were, the call's own up to it
    = k 0
    ~ < k nb {
        : LlBlock b ( vec_at [LlBlock] . f blocks k )
        : ( Vec String ) ls ( vec_new [String] )
        // (one that only the call leads to is each case's)
        : i nl ? == 0 ( vec_at [i] pre k ) 0 ? == k . x b . x call ( vec_len [String] . b lines )
        : ~ i j 0
        ~ < j nl {
            : String l ( vec_at [String] . b lines j )
            // (a register past the call that a block of before reads came round a loop:
            // which case it is of is not told by its name)
            : b phi ( string_contains l ` = phi ` )
            ? & & ! phi | == k . x b == 0 ( vec_at [i] in k ) ( __tow_reads l names labels ) { ^ @ ?LlFn { F } } {}
            // (…a join of the call's own block apart, which names it: what comes round
            // the loop comes from either case's blocks)
            ? & phi | == k . x b == 0 ( vec_at [i] in k ) {
                : ~ String pl ( string_clone l )
                ( __tow_phi_from pl names from . x own ( string_data ( __tow_suffix x T ) ) `true` )
                ( __tow_phi_from pl names from . x own ( string_data ( __tow_suffix x F ) ) `false` )
                ( vec_push [String] ls pl )
            } { ( vec_push [String] ls ( string_clone l ) ) }
            = j + j 1
        }
        ? == k . x b {
            : String ch ( string_clone . x own )
            ( string_push_str ch `.which` )
            : String lq ( string_from `  ` )
            ( string_push_str lq ( string_data ch ) )
            ( string_push_str lq ` = load i1, ptr @.tv.which` )
            ( vec_push [String] ls lq )
            : String br ( string_from `  br i1 ` )
            ( string_push_str br ( string_data ch ) )
            ( string_push_str br `, label %` )
            ( string_push_str br ( string_data . b label ) )
            ( string_push_str br ( string_data ( __tow_suffix x T ) ) )
            ( string_push_str br `, label %` )
            ( string_push_str br ( string_data . b label ) )
            ( string_push_str br ( string_data ( __tow_suffix x F ) ) )
            ( vec_push [String] ls br )
        } {}
        ? == 1 ( vec_at [i] pre k ) { ( vec_push [LlBlock] out ( _tow_block ( string_data . b label ) ls ) ) } {}
        = k + k 1
    }
    // and each case's
    : ~ i cs 0
    ~ < cs 2 {
        : b own == cs 0
        : String sf ( __tow_suffix x own )
        : s su ( string_data sf )
        = k 0
        ~ < k nb {
            : LlBlock b ( vec_at [LlBlock] . f blocks k )
            ? | == 1 ( vec_at [i] in k ) == k . x b {
                : ( Vec String ) ls ( vec_new [String] )
                : ~ i j ? == k . x b . x call 0
                ~ < j ( vec_len [String] . b lines ) {
                    ? | != k . x b != j . x ask {
                        : ~ String l ( _tow_line ( string_data ( vec_at [String] . b lines j ) ) names su ( string_data . x own ) ? own `true` `false` )
                        // (a join: what came from the call's block comes from its case's)
                        ? ( string_contains l ` = phi ` ) { = l ( __tow_phi_label l ( string_data . b0 label ) su ) } {}
                        ? & == k . x b == j . x call {
                            : String n ( __tow_case_call ( string_data l ) . x callee own )
                            ? == 0 ( string_len n ) { ^ @ ?LlFn { F } } {}
                            ( vec_push [String] ls n )
                        } { ( vec_push [String] ls l ) }
                    } {}
                    = j + j 1
                }
                : String lb ( string_clone . b label )
                ( string_push_str lb su )
                ( vec_push [LlBlock] out ( _tow_block ( string_data lb ) ls ) )
            } {}
            = k + k 1
        }
        = cs + cs 1
    }
    ( __tow_joins out )
    ^ @ ?LlFn { T @ LlFn { ( string_clone . f name ) ( vec_clone [String] . f params ) ( vec_clone [String] . f ptypes ) . f unread out ( vec_clone [String] . f slots ) } }
}

// The `[ value, %block ]` of join line `l`, each as it is written.
@ __tow_phi_in s l → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : ( Slice u ) t ( slice_of_str l )
    : i n ( slice_len [u] t )
    : i at ( nurl_str_find l ` = phi ` )
    ? < at 0 { ^ out } {}
    : ~ i e 0
    : b typed ?? ( ll_take_type t + at 7 e ) { T _ → T F → F }
    ? ! typed { ^ out } {}
    : ( Vec String ) ps ( ll_split_top t e n )
    : ~ i k 0
    ~ < k ( vec_len [String] ps ) { ( vec_push [String] out ( string_trim ( vec_at [String] ps k ) ) ) = k + k 1 }
    ^ out
}

// The block `[ value, %block ]` names, without its `%`.
@ __tow_phi_block String p → String {
    : i n ( string_len p )
    ? < n 4 { ^ ( string_new ) } {}
    : ( Vec String ) ws ( ll_split_top ( slice_of_str ( string_data p ) ) 1 - n 1 )
    ? != 2 ( vec_len [String] ws ) { ^ ( string_new ) } {}
    ^ ( _tow_label ( string_data ( vec_at [String] ws 1 ) ) )
}

// To join `l`: what it takes from a block of `labels`, from that block of the case too.
@ __tow_phi_from inout String l ( HashMap String i ) names ( HashMap String i ) labels String own s suffix s val → v {
    : ( Vec String ) ps ( __tow_phi_in ( string_data l ) )
    : ~ i k 0
    ~ < k ( vec_len [String] ps ) {
        : String p ( vec_at [String] ps k )
        : String lb ( string_from `%` )
        ( string_push_str lb ( string_data ( __tow_phi_block p ) ) )
        ? ( ll_map_has labels ( string_data lb ) ) {
            ( string_push_str l `, ` )
            // (the value and the block, each with the case's name)
            : String e ( _tow_line ( string_data p ) names suffix ( string_data own ) val )
            ( string_push_str l ( string_data ( __tow_phi_end e ( string_data ( __tow_phi_block p ) ) suffix ) ) )
        } {}
        = k + k 1
    }
}

// What join `l` takes from block `from`; empty where it takes nothing from there.
@ _tow_phi_value s l s from → String {
    : ( Vec String ) ps ( __tow_phi_in l )
    : ~ i k 0
    ~ < k ( vec_len [String] ps ) {
        : String p ( vec_at [String] ps k )
        ? ( nc_is ( __tow_phi_block p ) from ) {
            : ( Vec String ) ws ( ll_split_top ( slice_of_str ( string_data p ) ) 1 - ( string_len p ) 1 )
            ^ ( string_trim ( vec_at [String] ws 0 ) )
        } {}
        = k + k 1
    }
    ^ ( string_new )
}

// `[ v, %block ]` with `suffix` behind its block, if it has none.
@ __tow_phi_end String e s block s suffix → String {
    ? ! ( nc_is ( __tow_phi_block e ) block ) { ^ ( string_clone e ) } {}
    : i z - ( string_len e ) 2
    : String o ( string_from ( nurl_str_slice ( string_data e ) 0 z ) )
    ( string_push_str o suffix )
    ( string_push_str o ( nurl_str_slice ( string_data e ) z ( string_len e ) ) )
    ^ o
}

// Join `l` with what it takes from block `from` taken from `from` with `suffix`.
@ __tow_phi_label String l s from s suffix → String {
    : ( Vec String ) ps ( __tow_phi_in ( string_data l ) )
    ? == 0 ( vec_len [String] ps ) { ^ ( string_clone l ) } {}
    : ~ String o ( string_clone l )
    : ~ i k 0
    ~ < k ( vec_len [String] ps ) {
        : String p ( vec_at [String] ps k )
        ? ( nc_is ( __tow_phi_block p ) from ) {
            : i at ( nurl_str_find ( string_data o ) ( string_data p ) )
            : i z + at - ( string_len p ) 2
            : String q ( string_from ( nurl_str_slice ( string_data o ) 0 z ) )
            ( string_push_str q suffix )
            ( string_push_str q ( nurl_str_slice ( string_data o ) z ( string_len o ) ) )
            = o q
        } {}
        = k + k 1
    }
    ^ o
}

// Block `b` with each join left with what a block of `preds` (`<from>\t<to>`) gives it.
@ __tow_phi_live LlBlock b ( HashMap String i ) preds → LlBlock {
    : ( Vec String ) ls ( vec_new [String] )
    : ~ i k 0
    ~ < k ( vec_len [String] . b lines ) {
        : String l ( vec_at [String] . b lines k )
        : i at ( nurl_str_find ( string_data l ) ` = phi ` )
        ? < at 0 { ( vec_push [String] ls ( string_clone l ) ) } {
            : ( Vec String ) ps ( __tow_phi_in ( string_data l ) )
            : ~ i e 0
            : b _t ?? ( ll_take_type ( slice_of_str ( string_data l ) ) + at 7 e ) { T _ → T F → F }
            : String o ( string_from ( nurl_str_slice ( string_data l ) 0 e ) )
            : ~ i n 0
            : ~ i j 0
            ~ < j ( vec_len [String] ps ) {
                : String p ( vec_at [String] ps j )
                : String key ( __tow_phi_block p )
                ( string_push_char key 9 )
                ( string_push_str key ( string_data . b label ) )
                ? ( ll_map_has preds ( string_data key ) ) {
                    ( string_push_str o ? == n 0 ` ` `, ` )
                    ( string_push_str o ( string_data p ) )
                    = n + n 1
                } {}
                = j + j 1
            }
            ( vec_push [String] ls o )
        }
        = k + k 1
    }
    ^ @ LlBlock { ( string_clone . b label ) ls }
}

// Does line `l` read a register of `names` (one of `labels` aside)?
@ __tow_reads String l ( HashMap String i ) names ( HashMap String i ) labels → b {
    : ( Vec String ) rs ( vec_new [String] )
    ( ll_find_regs ( string_data l ) rs )
    : ~ i k 0
    ~ < k ( vec_len [String] rs ) {
        : s r ( string_data ( vec_at [String] rs k ) )
        ? & ( ll_map_has names r ) ! ( ll_map_has labels r ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

@ __tow_suffix TowSite x b own → String {
    : String t ( string_from ? own `.o` `.l` )
    ( string_push_str t ( string_data ( string_substr . x own 1 - ( string_len . x own ) 1 ) ) )
    ^ t
}

// Marks in `seen` the blocks of `bs` that some path leads to: from the first, on which
// block `stop` ends (`first`), or from what comes after `stop`. False where a branch goes
// to no block.
@ __tow_reach ( Vec LlBlock ) bs ( HashMap String i ) ix i stop b first ( Vec i ) seen → b {
    : ( Vec i ) work ( vec_new [i] )
    ( vec_push [i] work ? first 0 stop )
    : ~ b start ! first
    ~ > ( vec_len [i] work ) 0 {
        : i w ?? ( vec_pop [i] work ) { T q → q F → -1 }
        ? < w 0 { ^ F } {}
        : b on | start & != w stop == 0 ( vec_at [i] seen w )
        ? & first == w stop { ( vec_set [i] seen w 1 ) } {}
        ? on {
            ? ! start { ( vec_set [i] seen w 1 ) } {}
            = start F
            : ( Vec String ) ss ( _tow_succs ( vec_at [LlBlock] bs w ) )
            : ~ i k 0
            ~ < k ( vec_len [String] ss ) { ( vec_push [i] work ( ll_map_get ix ( string_data ( vec_at [String] ss k ) ) ) ) = k + k 1 }
        } {}
    }
    ^ T
}

// Leaves each join of `bs` with what still comes to it.
@ __tow_joins inout ( Vec LlBlock ) bs → v {
    : i nb ( vec_len [LlBlock] bs )
    : ( Vec i ) js ( vec_new [i] )
    : ~ i k 0
    ~ < k nb { ? ( __tow_has_phi ( vec_at [LlBlock] bs k ) ) { ( vec_push [i] js k ) } {} = k + k 1 }
    ? == 0 ( vec_len [i] js ) { ^ } {}
    : ( HashMap String i ) preds ( map_new [String i] )
    = k 0
    ~ < k nb {
        : LlBlock b ( vec_at [LlBlock] bs k )
        : ( Vec String ) ss ( _tow_succs b )
        : ~ i j 0
        ~ < j ( vec_len [String] ss ) {
            : String key ( string_clone . b label )
            ( string_push_char key 9 )
            ( string_push_str key ( string_data ( vec_at [String] ss j ) ) )
            ( ll_map_set preds ( string_data key ) 1 )
            = j + j 1
        }
        = k + k 1
    }
    = k 0
    ~ < k ( vec_len [i] js ) {
        : i w ( vec_at [i] js k )
        : LlBlock nb2 ( __tow_phi_live ( vec_at [LlBlock] bs w ) preds )
        ( vec_set [LlBlock] bs w nb2 )
        = k + k 1
    }
}

@ __tow_has_phi LlBlock b → b {
    : ~ i k 0
    ~ < k ( vec_len [String] . b lines ) {
        ? ( string_contains ( vec_at [String] . b lines k ) ` = phi ` ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// The functions of the module (by index) whose result may be the caller's on some calls,
// and that say so of none (`@__nurl_hown_pub`, or either of the other two ways nurlc has)
// and call none that could.
@ tow_mute LlMod m TvCtx ctx → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    ? == 0 ( map_len [String i] . ctx dyn_lend ) { ^ out } {}
    : ~ i k 0
    ~ < k ( vec_len [LlFn] . m fns ) {
        : LlFn f ( vec_at [LlFn] . m fns k )
        // (…and that no caller asks: one that is asked and does not say is no lender, tv_says.nu)
        ? & & ( ll_map_has . ctx dyn_lend ( string_data . f name ) ) ! ( ll_map_has . ctx asked ( string_data . f name ) ) ! ( __tow_answers f ctx ) { ( vec_push [i] out k ) } {}
        = k + k 1
    }
    ^ out
}

@ __tow_answers LlFn f TvCtx ctx → b {
    : String own ( string_from `@` )
    ( string_push_str own ( string_data . f name ) )
    ( string_push_str own `.` )
    : ~ i bi 0
    ~ < bi ( vec_len [LlBlock] . f blocks ) {
        : LlBlock b ( vec_at [LlBlock] . f blocks bi )
        : ~ i k 0
        ~ < k ( vec_len [String] . b lines ) {
            : s l ( string_data ( vec_at [String] . b lines k ) )
            ? >= ( nurl_str_find l `call ` ) 0 {
                ? | | >= ( nurl_str_find l `@__nurl_hown_pub(` ) 0 | >= ( nurl_str_find l `@nurl_ret_owned_set(` ) 0 >= ( nurl_str_find l `@__nurl_ret_owned_pub(` ) 0 | >= ( nurl_str_find l ( string_data own ) ) 0 ( __tow_dyn_call ctx l ) { ^ T } {}
            } {}
            = k + k 1
        }
        = bi + bi 1
    }
    ^ F
}

// Does function `f` call one whose result is owned on some calls only?
@ tow_must LlMod m LlFn f TvCtx ctx → b {
    : ~ i bi 0
    ~ < bi ( vec_len [LlBlock] . f blocks ) {
        : LlBlock b ( vec_at [LlBlock] . f blocks bi )
        : ~ i k 0
        ~ < k ( vec_len [String] . b lines ) {
            : s l ( string_data ( vec_at [String] . b lines k ) )
            // (a call by name; most lines are none)
            : i at ( nurl_str_find l `@` )
            ? && >= at 0 >= ( nurl_str_find l ` = ` ) 0 {
                ? ( __tow_dyn_call ctx l ) { ^ T } {}
                // (…or a question that one answer is known to: AGORA-2177)
                ? && > k 0 ( ll_at ( slice_of_str l ) at `@__nurl_ret_own(` ) {
                    : TowSite x ( __tow_site_at b bi - k 1 ctx )
                    ? && >= . x b 0 == . x ask k { ? == 1 ( __tow_told ctx m l . x callee ) { ^ T } {} } {}
                } {}
            } {}
            = k + k 1
        }
        = bi + bi 1
    }
    ^ F
}

@ __tow_dyn_call TvCtx ctx s l → b {
    : i at ( nurl_str_find l `@` )
    ? | < at 0 < ( nurl_str_find l `call ` ) 0 { ^ F } {}
    : ( Slice u ) t ( slice_of_str l )
    : i n ( slice_len [u] t )
    : ~ i z + at 1
    ~ & < z n != ( slice_byte t z ) 40 { = z + z 1 }
    : String nm ( ll_cut t + at 1 - - z at 1 )
    ^ & ( ll_map_has . ctx ret_dyn ( string_data nm ) ) ( __tow_aggr l )
}

// Call line `l` of `callee`, on the path where the result is the caller's (`own`) or
// the other; empty where it does not name it so.
@ __tow_case_call s l String callee b own → String {
    : String from ( string_from `@` )
    ( string_push_str from ( string_data callee ) )
    ( string_push_str from `(` )
    : i at ( nurl_str_find l ( string_data from ) )
    ? < at 0 { ^ ( string_new ) } {}
    : String n ( string_from ( nurl_str_slice l 0 at ) )
    ( string_push_str n `@` )
    ( string_push_str n ( string_data callee ) )
    ( string_push_str n ? own `.tvown(` `.tvlent(` )
    ( string_push_str n ( nurl_str_slice l + at ( string_len from ) ( nurl_str_len l ) ) )
    ^ n
}

// `f` with every such result taken for the caller's, on one path: what is not read in
// this, a slot with no drop flag, say, is not read with the paths parted either, which
// may be many times as long. None where a call cannot be told so.
@ tow_owned LlFn f LlMod m TvCtx ctx → ?LlFn {
    : ( Vec TowSite ) xs ( vec_new [TowSite] )
    : ( Vec b ) vals ( vec_new [b] )
    : ( HashMap String i ) none ( map_new [String i] )
    : ( Vec LlBlock ) out ( vec_new [LlBlock] )
    : i nb ( vec_len [LlBlock] . f blocks )
    : ~ i bi 0
    ~ < bi nb {
        : LlBlock b ( vec_at [LlBlock] . f blocks bi )
        : ( Vec String ) ls ( vec_new [String] )
        : i n ( vec_len [String] . b lines )
        : ~ i skip -1
        : ~ i k 0
        ~ < k n {
            ? != k skip {
                : ~ String l ( string_clone ( vec_at [String] . b lines k ) )
                : TowSite x ( __tow_site_at b bi k ctx )
                ? >= . x b 0 {
                    : i known ? < . x ask 0 -1 ( __tow_answered ctx m ( string_data ( vec_at [String] . b lines . x ask ) ) . x callee )
                    ? | < known 0 ( ll_map_has . ctx ret_dyn ( string_data . x callee ) ) {
                        ? ! ( __tow_ctx ctx m . x callee ) { ^ @ ?LlFn { F } } {}
                        = l ( __tow_case_call ( string_data l ) . x callee T )
                        ? == 0 ( string_len l ) { ^ @ ?LlFn { F } } {}
                    } {}
                    = skip . x ask
                    ( vec_push [b] vals != known 0 )
                    ( vec_push [TowSite] xs x )
                } {}
                ( vec_push [String] ls l )
            } {}
            = k + k 1
        }
        ( vec_push [LlBlock] out ( _tow_block ( string_data . b label ) ls ) )
        = bi + bi 1
    }
    // the answers, where they are read
    : ~ i xi 0
    ~ < xi ( vec_len [TowSite] xs ) {
        : s own ( string_data . ( vec_at [TowSite] xs xi ) own )
        = bi 0
        ~ < bi nb {
            : LlBlock b ( vec_at [LlBlock] out bi )
            : ~ i k 0
            ~ < k ( vec_len [String] . b lines ) {
                : s l ( string_data ( vec_at [String] . b lines k ) )
                ? >= ( nurl_str_find l own ) 0 {
                    : String nl ( _tow_line l none `` own ? ( vec_at [b] vals xi ) `true` `false` )
                    ( vec_set [String] . b lines k nl )
                } {}
                = k + k 1
            }
            = bi + bi 1
        }
        = xi + xi 1
    }
    ^ @ ?LlFn { T @ LlFn { ( string_clone . f name ) ( vec_clone [String] . f params ) ( vec_clone [String] . f ptypes ) . f unread out ( vec_clone [String] . f slots ) } }
}

// `f` with every such call parted; none where one cannot be.
@ tow_split LlFn f LlMod m TvCtx ctx → ?LlFn {
    : ~ LlFn cur f
    : ~ i n 0
    : ~ i parted 0
    : ~ b more T
    ~ more {
        : TowSite x ( __tow_site cur ctx )
        ? < . x b 0 { = more F } {
            : i known ? < . x ask 0 -1 ( __tow_answered ctx m ( string_data ( vec_at [String] . ( vec_at [LlBlock] . cur blocks . x b ) lines . x ask ) ) . x callee )
            ? >= known 0 {
                // (one the core IR says may lend: the call by its name for the caller's)
                : b dyn ( ll_map_has . ctx ret_dyn ( string_data . x callee ) )
                ? && dyn | == known 0 ! ( __tow_ctx ctx m . x callee ) { ^ @ ?LlFn { F } } {}
                : LlFn told ( __tow_answer cur x == known 1 dyn )
                = cur told
            } {
                ? | >= parted TOW_CALLS ! ( __tow_ctx ctx m . x callee ) { ^ @ ?LlFn { F } } {}
                ?? ( __tow_part cur x ) {
                    T g → {
                        ? > ( vec_len [LlBlock] . g blocks ) TOW_BLOCKS { ^ @ ?LlFn { F } } {}
                        = cur g
                    }
                    F → { ^ @ ?LlFn { F } }
                }
                = parted + parted 1
            }
            = n + n 1
        }
    }
    ^ ? == n 0 @ ?LlFn { F } @ ?LlFn { T cur }
}

// (AGORA-2177) `%r = xor i1 %f, false` is %f: `f` with each such line gone and %f read for %r, so a flag
// kept as it is, is a flag's copy to the walk. None where the function has no such line.
@ tow_same_flag LlMod m LlFn f → ?LlFn {
    : ( HashMap String i ) ix ( map_new [String i] )
    : ( Vec String ) to ( vec_new [String] )
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            ? ( __tow_keeps_flag ( vec_at [String] ls j ) ) {
                // (a register that has the name of a type would be read for the type too)
                ? ( ll_map_has . m type_idx ( string_data ( ll_first_word ( string_data ( vec_at [String] ls j ) ) ) ) ) { ^ @ ?LlFn { F } } {}
                ( ll_map_set ix ( string_data ( ll_first_word ( string_data ( vec_at [String] ls j ) ) ) ) ( vec_len [String] to ) )
                ( vec_push [String] to ( __tow_kept_flag ( vec_at [String] ls j ) ) )
            } {}
            = j + j 1
        }
        = b + b 1
    }
    ? == 0 ( vec_len [String] to ) { ^ @ ?LlFn { F } } {}
    : ~ ( Vec LlBlock ) out ( vec_new [LlBlock] )
    = b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : LlBlock blk ( vec_at [LlBlock] . f blocks b )
        : ~ ( Vec String ) ls ( vec_new [String] )
        : ~ i j 0
        ~ < j ( vec_len [String] . blk lines ) {
            : String l ( vec_at [String] . blk lines j )
            ? ! ( __tow_keeps_flag l ) { ( vec_push [String] ls ( __tow_renamed l ix to ) ) } {}
            = j + j 1
        }
        ( vec_push [LlBlock] out ( _tow_block ( string_data . blk label ) ls ) )
        = b + b 1
    }
    ^ @ ?LlFn { T @ LlFn { ( string_clone . f name ) ( vec_clone [String] . f params ) ( vec_clone [String] . f ptypes ) . f unread out ( vec_clone [String] . f slots ) } }
}

// Is `l` `  %r = xor i1 %f, false`? (Told by its ends first: this is asked of every line.)
@ __tow_keeps_flag String l → b {
    : ( Slice u ) t ( slice_of_str ( string_data l ) )
    : i n ( slice_len [u] t )
    ? || < n 16 != ( slice_byte t 2 ) 37 { ^ F } {}
    : i c ( slice_byte t - n 1 )
    ? && != c 101 != c 48 { ^ F } {}
    ? ! | ( ll_at t - n 7 `, false` ) ( ll_at t - n 3 `, 0` ) { ^ F } {}
    ^ > ( nurl_str_find ( string_data l ) ` = xor i1 %` ) 0
}

// …and what %f is there.
@ __tow_kept_flag String l → String {
    : ( Slice u ) t ( slice_of_str ( string_data l ) )
    : i at + ( nurl_str_find ( string_data l ) ` = xor i1 %` ) 10
    : ~ i z at
    ~ && < z ( slice_len [u] t ) != ( slice_byte t z ) 44 { = z + z 1 }
    ^ ( ll_cut t at - z at )
}

// Line `l` with each register of `ix` read as what `to` has for it, that one's own followed.
@ __tow_renamed String l ( HashMap String i ) ix ( Vec String ) to → String {
    : ( Slice u ) t ( slice_of_str ( string_data l ) )
    : i n ( slice_len [u] t )
    : String o ( string_with_cap + n 8 )
    : ~ i k 0
    ~ < k n {
        ? != ( slice_byte t k ) 37 { ( string_push_char o ( slice_byte t k ) ) = k + k 1 } {
            : ~ i z + k 1
            ~ && < z n ( ll_is_id_ch ( slice_byte t z ) ) { = z + z 1 }
            : ~ String r ( ll_cut t k - z k )
            : ~ i hops 0
            ~ && < hops ( vec_len [String] to ) ( ll_map_has ix ( string_data r ) ) {
                = r ( string_clone ( vec_at [String] to ( ll_map_get ix ( string_data r ) ) ) )
                = hops + hops 1
            }
            ( string_push_str o ( string_data r ) )
            = k z
        }
    }
    ^ o
}
