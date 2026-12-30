// tv_says.nu — a function that answers at run time who owns its result, for the drop validator
//
// The core IR says of some functions that their result is the caller's on some calls and
// lent out of an argument on others (`retdyn=1`). Such a function keeps its answer in a
// flag of its own and publishes it on the way out:
//
//     store i1 false, ptr %flag
//     call void @__nurl_hown_pub(ptr @.__nurl_retdyn.N, ptr %flag)
//     … br label %fn_ret      ; where every return comes together
//
// The walk is one of the values, not of the answer. So the function is read with the way
// out that follows an answer there once for `true` and once for `false`, and with the
// answer written before its `ret` (`; .tv.says own`, `; .tv.says lent`). There the walk
// does what the answer says: handed over, the value leaves its slot; lent, it is read and
// stays - an owner that has it then leaks it, and a parameter handed over is one the
// function did not own. So a false answer is a graph the kernel refutes.
//
// An answer that is a slot's drop flag (`%x = load i1, ptr %flag`, read together with the
// value) is the model's `clr`: handed over where the flag is set, and left alone where not.
// One that a join makes (`phi i1 [ true, %a ], [ false, %b ]`) is read once for each way
// into the join.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `util.nu`
$ `llvm_ir.nu`
$ `tv_core.nu`
$ `tv_own.nu`

: TwsFn {
    // 0: it publishes no answer, and is read as it is; 1: `fn` is the function with its
    // answers at its returns; 2: one that is not read, `why`; 3: as 1, but it says `lent`
    // where the core IR says the result is the caller's on every call: what is wrong with
    // that the walk finds, and where it finds nothing there is no answer, `why`
    i status
    ? LlFn fn
    s why
}

@ __tws_no s why → TwsFn { ^ @ TwsFn { 2 @ ?LlFn { F } why } }

// What line `l` publishes: the names of its key and its flag, in that order; none for
// any other line.
@ __tws_pub s l → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    ? < ( nurl_str_find l `__nurl_hown_pub` ) 0 { ^ out } {}
    : LlCall pc ( ll_parse_call l )
    ? | ! ( nc_is . pc callee `@__nurl_hown_pub` ) != 2 ( vec_len [String] . pc raw_args ) { ^ out } {}
    : String k ( string_trim ( vec_at [String] . pc raw_args 0 ) )
    : String v ( string_trim ( vec_at [String] . pc raw_args 1 ) )
    ? & ( string_starts_with k `ptr @.__nurl_retdyn.` ) ( string_starts_with v `ptr %` ) {
        ( vec_push [String] out ( string_substr k 4 - ( string_len k ) 4 ) )
        ( vec_push [String] out ( string_substr v 4 - ( string_len v ) 4 ) )
    } {}
    ^ out
}

// The answer line `l` writes into `flag`: 0 or 1, 2 where it is computed, -1 where it
// writes none.
@ __tws_store s l s flag → i {
    : String t ( string_trim ( string_from l ) )
    ? ! ( string_starts_with t `store i1 ` ) { ^ -1 } {}
    : ( Vec String ) ps ( ll_split_top ( slice_of_str ( string_data t ) ) 9 ( string_len t ) )
    ? != 2 ( vec_len [String] ps ) { ^ -1 } {}
    : String to ( ll_last_word ( string_data ( vec_at [String] ps 1 ) ) )
    ? ! ( nc_is to flag ) { ^ -1 } {}
    : String v ( string_trim ( vec_at [String] ps 0 ) )
    ? | ( nc_is v `true` ) ( nc_is v `1` ) { ^ 1 } {}
    ? | ( nc_is v `false` ) ( nc_is v `0` ) { ^ 0 } {}
    ^ 2
}

@ __tws_reads s l s flag → b {
    : ( Vec String ) rs ( vec_new [String] )
    ( ll_find_regs l rs )
    : ~ i k 0
    ~ < k ( vec_len [String] rs ) { ? ( nc_is ( vec_at [String] rs k ) flag ) { ^ T } {} = k + k 1 }
    ^ F
}

// The number of the key named `k` (`@.__nurl_retdyn.N`, as `N` or behind its name), -1 for
// no such name.
@ __tws_key String k → i {
    : i at ( nurl_str_find ( string_data k ) `@.__nurl_retdyn.` )
    ? < at 0 { ^ -1 } {}
    ^ ( _tv_parse_uint ( nurl_str_slice ( string_data k ) + at 16 ( string_len k ) ) )
}

// Notes in `asked` the functions whose callers ask at run time who owns the result, right
// after the call (`@__nurl_ret_own` with a key that is no constant false). One of these
// that says nothing leaves them with what some call before it said.
@ tws_asked LlMod m TvCtx ctx → v {
    : ~ i fi 0
    ~ < fi ( vec_len [LlFn] . m fns ) {
        : LlFn f ( vec_at [LlFn] . m fns fi )
        : ~ i bi 0
        ~ < bi ( vec_len [LlBlock] . f blocks ) {
            : LlBlock b ( vec_at [LlBlock] . f blocks bi )
            : ~ i k 1
            ~ < k ( vec_len [String] . b lines ) {
                : s l ( string_data ( vec_at [String] . b lines k ) )
                ? && >= ( nurl_str_find l `@__nurl_ret_own(` ) 0 < ( _tow_known m l ) 0 {
                    : ~ i q - k 1
                    ~ & > q 0 ( string_starts_with ( string_trim ( vec_at [String] . b lines q ) ) `;` ) { = q - q 1 }
                    : LlCall pc ( ll_parse_call ( string_data ( vec_at [String] . b lines q ) ) )
                    : LlCall ac ( ll_parse_call l )
                    ? & ( string_starts_with . pc callee `@` ) > ( vec_len [String] . ac raw_args ) 0 {
                        : i key + 1 ( __tws_key ( vec_at [String] . ac raw_args 0 ) )
                        : String n ( string_substr . pc callee 1 - ( string_len . pc callee ) 1 )
                        ( ll_map_set . ctx asked ( string_data n ) key )
                        // (a function's code apart from its entry, which hands on what that says)
                        ( string_push_str n `.ctl` )
                        ( ll_map_set . ctx asked ( string_data n ) key )
                    } {}
                } {}
                = k + k 1
            }
            = bi + bi 1
        }
        = fi + fi 1
    }
    // (an entry says what its code apart says, which is asked in its place)
    = fi 0
    ~ < fi ( vec_len [LlFn] . m fns ) {
        : LlFn f ( vec_at [LlFn] . m fns fi )
        ? & ( ll_map_has . ctx asked ( string_data . f name ) ) ( __tws_entry f ) { ( ll_map_del . ctx asked ( string_data . f name ) ) } {}
        = fi + fi 1
    }
}

// Does `f` do nothing after its code apart, `@f.ctl`, but hand back what that hands back?
@ __tws_entry LlFn f → b {
    ? != 1 ( vec_len [LlBlock] . f blocks ) { ^ F } {}
    : LlBlock b ( vec_at [LlBlock] . f blocks 0 )
    : i n ( vec_len [String] . b lines )
    ? < n 2 { ^ F } {}
    : LlCall c ( ll_parse_call ( string_data ( vec_at [String] . b lines - n 2 ) ) )
    : LlRet r ( ll_parse_ret ( string_data ( vec_at [String] . b lines - n 1 ) ) )
    : String own ( string_from `@` )
    ( string_push_str own ( string_data . f name ) )
    ( string_push_str own `.ctl` )
    ^ & & . r is_ret ( nc_is . c callee ( string_data own ) ) & > ( string_len . c res ) 0 ( nc_is . r val_reg ( string_data . c res ) )
}

// `f` as the walk reads it. `free`: the core IR protects nothing in it, which is matched by
// how often its callees are called.
@ tws_told LlFn f LlMod m TvCtx ctx b free → TwsFn {
    : i nb ( vec_len [LlBlock] . f blocks )
    // where each block publishes, and with which key and flag
    : ( Vec i ) at_ ( vec_new [i] )
    : ~ String key ( string_new )
    : ~ String flag ( string_new )
    : ~ i pubs 0
    : ~ i k 0
    ~ < k nb {
        : LlBlock b ( vec_at [LlBlock] . f blocks k )
        : i bn ( vec_len [String] . b lines )
        ? & > bn 1 ( string_starts_with ( vec_at [String] . b lines - bn 2 ) `  ; .tv.says` ) { ^ ( __tws_no `a line that this reader writes itself` ) } {}
        : ~ i p -1
        : ~ i j 0
        ~ < j ( vec_len [String] . b lines ) {
            : s l ( string_data ( vec_at [String] . b lines j ) )
            // (asked of every line of a module, and nearly always no)
            ? >= ( nurl_str_find l `@__nurl_hown_pub(` ) 0 {
                : ( Vec String ) w ( __tws_pub l )
                ? == 2 ( vec_len [String] w ) {
                    ? >= p 0 { ^ ( __tws_no `two answers in one block about who owns the result` ) } {}
                    = p j
                    ? == pubs 0 {
                        = key ( string_clone ( vec_at [String] w 0 ) )
                        = flag ( string_clone ( vec_at [String] w 1 ) )
                    } {}
                    ? | ! ( nc_is ( vec_at [String] w 0 ) ( string_data key ) ) ! ( nc_is ( vec_at [String] w 1 ) ( string_data flag ) ) {
                        ^ ( __tws_no `answers with two keys about who owns the result` )
                    } {}
                    = pubs + pubs 1
                } {}
            } {}
            = j + j 1
        }
        ( vec_push [i] at_ p )
        = k + k 1
    }
    : i asked ( ll_map_get . ctx asked ( string_data . f name ) )
    : s silent `a function whose callers ask it who owns the result, and that does not say`
    ? == pubs 0 { ^ ? >= asked 0 ( __tws_no silent ) @ TwsFn { 0 @ ?LlFn { F } `` } } {}
    // (…of a function that answers the same on every call: its key is a constant false,
    // and what it writes goes nowhere)
    : b mute == 0 ( ll_map_get . m consts ( string_data key ) )
    ? ! ( ll_map_has . ctx asked `@__nurl_hown_pub` ) { ^ ( __tws_no `an answer about who owns the result, by a helper that is not nurlc's` ) } {}
    ? & mute >= asked 0 { ^ ( __tws_no silent ) } {}
    ? & >= asked 0 != asked + 1 ( __tws_key key ) { ^ ( __tws_no `an answer about who owns the result under another key than it is asked with` ) } {}
    : b named | mute ( ll_map_has . ctx ret_dyn ( string_data . f name ) )
    : s fl ( string_data flag )
    // the answer at each block's publish, as it is written before a `ret`; and nothing
    // else done with the flag
    : ( Vec String ) ans ( vec_new [String] )
    : ~ b unnamed F
    = k 0
    ~ < k nb {
        : LlBlock b ( vec_at [LlBlock] . f blocks k )
        : ~ String a ( string_new )
        : ~ i j 0
        ~ < j ( vec_len [String] . b lines ) {
            : s l ( string_data ( vec_at [String] . b lines j ) )
            : i st ( __tws_store l fl )
            ? >= st 0 {
                ? < j ( vec_at [i] at_ k ) { = a ? == st 1 ( string_from `own` ) ? == st 0 ( string_from `lent` ) ( __tws_value f k ( string_data . ( ll_parse_store l ) val ) 0 ) } {}
            } {
                ? & & != j ( vec_at [i] at_ k ) < ( nurl_str_find l ` = alloca i1` ) 0 ( __tws_reads l fl ) { ^ ( __tws_no `a use of the flag that says who owns the result` ) } {}
            }
            = j + j 1
        }
        ? & & ! mute >= ( vec_at [i] at_ k ) 0 == 0 ( string_len a ) { ^ ( __tws_no `an answer about who owns the result that is computed` ) } {}
        // (one the core IR says nothing of is read as owned on every call by its callers)
        ? & & & ! named >= ( vec_at [i] at_ k ) 0 ! ( nc_is a `own` ) ! & ( nc_is a `lent` ) ( ll_map_has . ctx lend_of ( string_data . f name ) ) { = unnamed T } {}
        ( vec_push [String] ans a )
        = k + k 1
    }
    // the function without what it does with the flag, and each block that publishes with
    // the way out behind it
    : ( HashMap String i ) ix ( map_new [String i] )
    = k 0
    ~ < k nb { ( ll_map_set ix ( string_data . ( vec_at [LlBlock] . f blocks k ) label ) k ) = k + k 1 }
    : ~ ( Vec LlBlock ) out ( vec_new [LlBlock] )
    = k 0
    ~ < k nb {
        : LlBlock b ( vec_at [LlBlock] . f blocks k )
        : ~ ( Vec String ) ls ( vec_new [String] )
        : i p ? mute -1 ( vec_at [i] at_ k )
        : ~ i j 0
        ~ < j ( vec_len [String] . b lines ) {
            : String l ( vec_at [String] . b lines j )
            ? & ! | >= ( __tws_store ( string_data l ) fl ) 0 == 2 ( vec_len [String] ( __tws_pub ( string_data l ) ) ) | < p 0 < j p { ( vec_push [String] ls ( __tws_flag_store f @ TwsAt { k j } l ) ) } {}
            = j + j 1
        }
        ? & >= p 0 ! ( __tws_way_out f ix k p ( vec_at [String] ans k ) ls ) { ^ ( __tws_no `an answer about who owns the result that is not the last thing done` ) } {}
        ( vec_push [LlBlock] out ( _tow_block ( string_data . b label ) ls ) )
        = k + k 1
    }
    // a return that no answer comes to: what its caller is told is what some call before said
    ? ! ( __tws_joins f free out ) { ^ ( __tws_no `an answer about who owns the result that is computed` ) } {}
    : LlFn g @ LlFn { ( string_clone . f name ) ( vec_clone [String] . f params ) ( vec_clone [String] . f ptypes ) . f unread ( __tws_reached out free ) ( vec_clone [String] . f slots ) }
    ? & ! mute ( __tws_silent g ) { ^ ( __tws_no `a return that says nothing of who owns the result` ) } {}
    ^ @ TwsFn { ? unnamed 3 1 @ ?LlFn { T g } `an answer about who owns the result that the core IR does not name` }
}

// No register's name: what stands for none where one is looked for.
: s __TWS_NO_REG `none`

// Behind `ls`, what block `k` of `f` does up to its publish on line `p`: the way out from
// there, one block after another to the `ret`, with the answer before it. None of it may
// call anything (a call could answer for itself) or join values. What it defines is this
// way's; what it reads back from a slot it has written is what it wrote (every return puts
// the result in one slot, once, which the last block reads, once and after that, to
// hand it back).
@ __tws_way_out LlFn f ( HashMap String i ) ix i k i p String ans inout ( Vec String ) ls → b {
    : String su ( string_from `.tvw` )
    ( string_push_int su k )
    : ( HashMap String i ) names ( map_new [String i] )
    // the last slot written, and what is in it
    : ~ String slot ( string_new )
    : ~ String val ( string_new )
    // the register read back out of it
    : ~ String back ( string_from __TWS_NO_REG )
    : ~ i w k
    : ~ i steps 0
    ~ <= steps ( vec_len [LlBlock] . f blocks ) {
        : LlBlock b ( vec_at [LlBlock] . f blocks w )
        : i n ( vec_len [String] . b lines )
        : ~ i j ? == steps 0 + p 1 0
        ~ < j n {
            : String l0 ( vec_at [String] . b lines j )
            : s l ( string_data l0 )
            ? | >= ( nurl_str_find l `call ` ) 0 >= ( nurl_str_find l ` = phi ` ) 0 { ^ F } {}
            : String w1 ( ll_first_word l )
            : b def & ( string_starts_with w1 `%` ) > ( nurl_str_find l ` = ` ) 0
            : LlStore st ( ll_parse_store l )
            : LlLoad ld ( ll_parse_load l )
            ? & & def == . ld status 1 & > ( string_len slot ) 0 ( nc_is . ld ptr ( string_data slot ) ) {
                = back ( string_clone w1 )
            } {
                : ~ String o ( string_clone l0 )
                ? & def > steps 0 { ( ll_map_set names ( string_data w1 ) 1 ) } {}
                = o ( _tow_line l names ( string_data su ) ( string_data back ) ( string_data val ) )
                : LlRet r ( ll_parse_ret l )
                ? . r is_ret {
                    ? & > ( string_len slot ) 0 ! ( nc_is back ( string_data . r val_reg ) ) { ^ F } {}
                    : String say ( string_from `  ; .tv.says ` )
                    ( string_push_str say ( string_data ans ) )
                    ( vec_push [String] ls say )
                    ( vec_push [String] ls o )
                    ^ T
                } {}
                ? == . st status 1 {
                    ? ( nc_is . st ptr ( string_data slot ) ) { ^ F } {}
                    ? & == 0 ( string_len slot ) ( __tws_only_way_out f ( string_data . st ptr ) ) {
                        = slot ( string_clone . st ptr )
                        = val . ( ll_parse_store ( string_data o ) ) val
                    } { ( vec_push [String] ls o ) }
                } { ? < j - n 1 { ( vec_push [String] ls o ) } {} }
            }
            = j + j 1
        }
        : ( Vec String ) ss ( _tow_succs b )
        ? != 1 ( vec_len [String] ss ) { ^ F } {}
        = w ( ll_map_get ix ( string_data ( vec_at [String] ss 0 ) ) )
        ? < w 0 { ^ F } {}
        = steps + steps 1
    }
    ^ F
}

// Is `slot` one of the frame that nothing is done with but whole stores and whole loads?
@ __tws_only_way_out LlFn f s slot → b {
    : ~ i loads 0
    : ~ b made F
    : ~ i k 0
    ~ < k ( vec_len [LlBlock] . f blocks ) {
        : LlBlock b ( vec_at [LlBlock] . f blocks k )
        : ~ i j 0
        ~ < j ( vec_len [String] . b lines ) {
            : s l ( string_data ( vec_at [String] . b lines j ) )
            ? ( ll_has_reg_tok l slot ) {
                : LlStore st ( ll_parse_store l )
                : LlLoad ld ( ll_parse_load l )
                : b wr & & == . st status 1 ( nc_is . st ptr slot ) ! ( nc_is . st val slot )
                : b rd & == . ld status 1 ( nc_is . ld ptr slot )
                ? rd { = loads + loads 1 } {}
                : b own & >= ( nurl_str_find l ` = alloca ` ) 0 ( nc_is ( ll_first_word l ) slot )
                ? own { = made T } {}
                ? ! | | wr rd own { ^ F } {}
            } {}
            = j + j 1
        }
        = k + k 1
    }
    ^ & made == loads 1
}

// The blocks some path leads to from the first; and of a function that is not `free`
// (tws_told) those too that call or ask something, which is counted.
@ __tws_reached ( Vec LlBlock ) bs b free → ( Vec LlBlock ) {
    : i n ( vec_len [LlBlock] bs )
    : ( HashMap String i ) ix ( map_new [String i] )
    : ~ i k 0
    ~ < k n { ( ll_map_set ix ( string_data . ( vec_at [LlBlock] bs k ) label ) k ) = k + k 1 }
    : ( Vec i ) seen ( vec_zeroed [i] n )
    : ( Vec i ) work ( vec_new [i] )
    ( vec_push [i] work 0 )
    ( vec_set [i] seen 0 1 )
    ~ > ( vec_len [i] work ) 0 {
        : i w ?? ( vec_pop [i] work ) { T q → q F → 0 }
        : ( Vec String ) ss ( _tow_succs ( vec_at [LlBlock] bs w ) )
        = k 0
        ~ < k ( vec_len [String] ss ) {
            : i to ( ll_map_get ix ( string_data ( vec_at [String] ss k ) ) )
            ? & >= to 0 == 0 ( vec_at [i] seen to ) { ( vec_set [i] seen to 1 ) ( vec_push [i] work to ) } {}
            = k + k 1
        }
    }
    : ( Vec LlBlock ) out ( vec_new [LlBlock] )
    = k 0
    ~ < k n { ? | == 1 ( vec_at [i] seen k ) & ! free ( __tws_counted ( vec_at [LlBlock] bs k ) ) { ( vec_push [LlBlock] out ( vec_at [LlBlock] bs k ) ) } {} = k + k 1 }
    ^ out
}

// Does `b` call something, or go one of two ways?
@ __tws_counted LlBlock b → b {
    : ~ i j 0
    ~ < j ( vec_len [String] . b lines ) {
        : s l ( string_data ( vec_at [String] . b lines j ) )
        ? | >= ( nurl_str_find l `call ` ) 0 >= ( nurl_str_find l `br i1 ` ) 0 { ^ T } {}
        = j + j 1
    }
    ^ F
}

// The answer written before line `at` of block `b`, which returns: 0 lent, 1 the caller's
// own, 2 as a drop flag says (`tws_flag`), -1 none.
@ tws_says LlBlock b i at → i {
    ? < at 1 { ^ -1 } {}
    : String l ( vec_at [String] . b lines - at 1 )
    ^ ? ( nc_is l `  ; .tv.says own` ) 1 ? ( nc_is l `  ; .tv.says lent` ) 0 ? ( string_starts_with l `  ; .tv.says flag ` ) 2 -1
}

// …that flag, and the register it was read into.
@ tws_flag LlBlock b i at → ( Vec String ) {
    : String l ( vec_at [String] . b lines - at 1 )
    : ( Vec String ) w ( string_split ( string_substr l 18 - ( string_len l ) 18 ) ` ` )
    : ( Vec String ) out ( vec_new [String] )
    : ~ i k 0
    ~ < k ( vec_len [String] w ) {
        : String r ( string_from `%` )
        ( string_push_str r ( string_data ( vec_at [String] w k ) ) )
        ( vec_push [String] out r )
        = k + k 1
    }
    ^ out
}

// What the i1 `v`, read in block `k` of `f`, says, as it is written before a `ret`:
// `own`, `lent`, `flag FLAG V` for a drop flag's value, `join %v` for a join's of that
// block; empty for any other.
@ __tws_value LlFn f i k s v i depth → String {
    ? | != 0 ( nurl_str_eq v `true` ) != 0 ( nurl_str_eq v `1` ) { ^ ( string_from `own` ) } {}
    ? | != 0 ( nurl_str_eq v `false` ) != 0 ( nurl_str_eq v `0` ) { ^ ( string_from `lent` ) } {}
    ? | > depth 4 ! ( ll_is_reg v ) { ^ ( string_new ) } {}
    // where it is made
    : ~ i bi 0
    ~ < bi ( vec_len [LlBlock] . f blocks ) {
        : LlBlock b ( vec_at [LlBlock] . f blocks bi )
        : ~ i j 0
        ~ < j ( vec_len [String] . b lines ) {
            : s l ( string_data ( vec_at [String] . b lines j ) )
            ? & > ( nurl_str_find l ` = ` ) 0 ( nc_is ( ll_first_word l ) v ) {
                ? >= ( nurl_str_find l ` = phi i1 ` ) 0 {
                    ? != bi k { ^ ( string_new ) } {}
                    : String o ( string_from `join ` )
                    ( string_push_str o v )
                    ^ o
                } {}
                : i nt ( nurl_str_find l ` = xor i1 ` )
                ? & > nt 0 ( string_ends_with ( string_trim ( string_from l ) ) `, 1` ) {
                    : ( Vec String ) rs ( vec_new [String] )
                    ( ll_find_regs ( nurl_str_slice l + nt 3 ( nurl_str_len l ) ) rs )
                    ? != 1 ( vec_len [String] rs ) { ^ ( string_new ) } {}
                    : String x ( __tws_value f bi ( string_data ( vec_at [String] rs 0 ) ) + depth 1 )
                    ^ ? ( nc_is x `own` ) ( string_from `lent` ) ? ( nc_is x `lent` ) ( string_from `own` ) ( string_new )
                } {}
                // (one that is known decides, or leaves it to the other)
                : i na ( nurl_str_find l ` = and i1 ` )
                : i no ( nurl_str_find l ` = or i1 ` )
                ? | > na 0 > no 0 {
                    : ( Vec String ) ps ( ll_split_top ( slice_of_str l ) ? > na 0 + na 10 + no 9 ( nurl_str_len l ) )
                    ? != 2 ( vec_len [String] ps ) { ^ ( string_new ) } {}
                    : String x ( __tws_value f bi ( string_data ( string_trim ( vec_at [String] ps 0 ) ) ) + depth 1 )
                    : String y ( __tws_value f bi ( string_data ( string_trim ( vec_at [String] ps 1 ) ) ) + depth 1 )
                    : s over ? > na 0 `lent` `own`
                    : s none ? > na 0 `own` `lent`
                    ? | ( nc_is x over ) ( nc_is y over ) { ^ ( string_from over ) } {}
                    ^ ? ( nc_is x none ) y ? ( nc_is y none ) x ( string_new )
                } {}
                : LlLoad ld ( ll_parse_load l )
                ? | != . ld status 1 ! ( nc_is . ld ty `i1` ) { ^ ( string_new ) } {}
                : s fl ( string_data . ld ptr )
                // (what the block put there itself, where nothing else can write there)
                ? ( __tws_plain f fl ) {
                    : ~ i q - j 1
                    ~ >= q 0 {
                        : i st ( __tws_store ( string_data ( vec_at [String] . b lines q ) ) fl )
                        ? >= st 0 { ^ ? == st 1 ( string_from `own` ) ? == st 0 ( string_from `lent` ) ( string_new ) } {}
                        = q - q 1
                    }
                    ? ( __tws_past ( __tws_down_from f fl ) @ TwsAt { bi j } ) { ^ ( string_from `lent` ) } {}
                } {}
                // (named without their `%`: a line that names a slot's register is a use of it)
                : String o ( string_from `flag ` )
                ( string_push_str o ( nurl_str_slice ( string_data . ld ptr ) 1 - ( string_len . ld ptr ) 1 ) )
                ( string_push_char o 32 )
                ( string_push_str o ( nurl_str_slice v 1 - ( nurl_str_len v ) 1 ) )
                ^ o
            } {}
            = j + j 1
        }
        = bi + bi 1
    }
    ^ ( string_new )
}

// A line of a function: of which block, and which there.
: TwsAt { i b i j }

// Does `at` run behind line `from` of the first block, which runs once? Never, for -1.
@ __tws_past i from TwsAt at → b { ^ & >= from 0 | > . at b 0 & == . at b 0 > . at j from }

// Is `fl` an i1 slot of this frame that nothing can write to but the stores that name it?
// Every line that does is one, or a load, or its place in the panic journal, which reads it.
@ __tws_plain LlFn f s fl → b {
    : ~ b made F
    : ~ i bi 0
    ~ < bi ( vec_len [LlBlock] . f blocks ) {
        : LlBlock b ( vec_at [LlBlock] . f blocks bi )
        : ~ i j 0
        ~ < j ( vec_len [String] . b lines ) {
            : s l ( string_data ( vec_at [String] . b lines j ) )
            ? ( ll_has_reg_tok l fl ) {
                : LlLoad ld ( ll_parse_load l )
                : b own & >= ( nurl_str_find l ` = alloca i1` ) 0 ( nc_is ( ll_first_word l ) fl )
                ? own { = made T } {}
                ? ! | | | own & == . ld status 1 ( nc_is . ld ptr fl ) >= ( __tws_store l fl ) 0 >= ( nurl_str_find l `@nurl_journal_push_drop2(` ) 0 { ^ F } {}
            } {}
            = j + j 1
        }
        = bi + bi 1
    }
    ^ made
}

// From which line of the first block on the i1 slot `fl` is false (a parameter's drop flag,
// where the function does not own the parameter); -1 where that is not so. It is the line
// that puts the last constant there, a false, and whatever is put there behind it is one, or
// something `and` what the slot held behind that line.
@ __tws_down_from LlFn f s fl → i {
    ? ! ( __tws_plain f fl ) { ^ -1 } {}
    : ~ i from -1
    : ~ i last -1
    : LlBlock b0 ( vec_at [LlBlock] . f blocks 0 )
    : ~ i j 0
    ~ < j ( vec_len [String] . b0 lines ) {
        : i st ( __tws_store ( string_data ( vec_at [String] . b0 lines j ) ) fl )
        ? & >= st 0 < st 2 { = last st = from j } {}
        = j + j 1
    }
    ? != last 0 { ^ -1 } {}
    : ~ i bi 0
    ~ < bi ( vec_len [LlBlock] . f blocks ) {
        : LlBlock b ( vec_at [LlBlock] . f blocks bi )
        = j ? == bi 0 + from 1 0
        ~ < j ( vec_len [String] . b lines ) {
            : s l ( string_data ( vec_at [String] . b lines j ) )
            ? & > ( __tws_store l fl ) 0 ! ( __tws_and_of f ( string_data . ( ll_parse_store l ) val ) fl from ) { ^ -1 } {}
            = j + j 1
        }
        = bi + bi 1
    }
    ^ from
}

// Line `l`, at `at`; a store of what is computed into a flag that is false from before it on
// as what it is: of `false`.
@ __tws_flag_store LlFn f TwsAt at String l → String {
    : String t ( string_trim l )
    ? ! ( string_starts_with t `store i1 %` ) { ^ ( string_clone l ) } {}
    : LlStore st ( ll_parse_store ( string_data l ) )
    : s to ( string_data . st ptr )
    ? ! ( __tws_past ( __tws_down_from f to ) at ) { ^ ( string_clone l ) } {}
    : String o ( string_from `  store i1 false, i1* ` )
    ( string_push_str o to )
    ^ o
}

// Is register `v` an `and` of something and what is loaded from `fl` behind line `from` of
// the first block?
@ __tws_and_of LlFn f s v s fl i from → b {
    : String d ( __tws_line f ( __tws_def f v ) )
    : i na ( nurl_str_find ( string_data d ) ` = and i1 ` )
    ? < na 0 { ^ F } {}
    : ( Vec String ) ps ( ll_split_top ( slice_of_str ( string_data d ) ) + na 10 ( string_len d ) )
    : ~ i k 0
    ~ < k ( vec_len [String] ps ) {
        : TwsAt at ( __tws_def f ( string_data ( string_trim ( vec_at [String] ps k ) ) ) )
        : LlLoad ld ( ll_parse_load ( string_data ( __tws_line f at ) ) )
        ? & & == . ld status 1 ( nc_is . ld ptr fl ) ( __tws_past from at ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// Where register `v` is defined; block -1 for nowhere.
@ __tws_def LlFn f s v → TwsAt {
    ? ( ll_is_reg v ) {
        : ~ i bi 0
        ~ < bi ( vec_len [LlBlock] . f blocks ) {
            : LlBlock b ( vec_at [LlBlock] . f blocks bi )
            : ~ i j 0
            ~ < j ( vec_len [String] . b lines ) {
                : s l ( string_data ( vec_at [String] . b lines j ) )
                ? & ( nc_is ( ll_first_word l ) v ) > ( nurl_str_find l ` = ` ) 0 { ^ @ TwsAt { bi j } } {}
                = j + j 1
            }
            = bi + bi 1
        }
    } {}
    ^ @ TwsAt { -1 0 }
}

// …and that line; empty for nowhere.
@ __tws_line LlFn f TwsAt at → String {
    ? < . at b 0 { ^ ( string_new ) } {}
    : LlBlock b ( vec_at [LlBlock] . f blocks . at b )
    ^ ( string_clone ( vec_at [String] . b lines . at j ) )
}

// Each block of `bs` whose answer is a join's of its own is there once for each way in,
// where the join is what that way gives it. (Such a block returns: what it defines is read
// nowhere else.) False where one cannot be, and where it calls something of a function that
// is not `free` (tws_told).
@ __tws_joins LlFn f b free inout ( Vec LlBlock ) bs → b {
    : i n0 ( vec_len [LlBlock] bs )
    : ~ i k 0
    ~ < k n0 {
        : LlBlock b ( mem_dup ( vec_at [LlBlock] bs k ) )
        : i n ( vec_len [String] . b lines )
        : String say ? < n 2 ( string_new ) ( string_clone ( vec_at [String] . b lines - n 2 ) )
        ? ( string_starts_with say `  ; .tv.says join ` ) {
            : ~ i c 0
            ~ & ! free < c n {
                ? >= ( nurl_str_find ( string_data ( vec_at [String] . b lines c ) ) `call ` ) 0 { ^ F } {}
                = c + c 1
            }
            : String of ( string_substr say 18 - ( string_len say ) 18 )
            : s lb ( string_data . b label )
            : String to ( string_from `%` )
            ( string_push_str to lb )
            : ~ i ways 0
            : ~ i q 0
            ~ < q n0 {
                : LlBlock pb ( mem_dup ( vec_at [LlBlock] bs q ) )
                : ( Vec String ) ss ( _tow_succs pb )
                : ~ i hits 0
                : ~ i j 0
                ~ < j ( vec_len [String] ss ) { ? ( nc_is ( vec_at [String] ss j ) lb ) { = hits + hits 1 } {} = j + j 1 }
                ? > hits 1 { ^ F } {}
                ? == hits 1 {
                    : String su ( string_from `.tvj` )
                    ( string_push_int su q )
                    // this way's block, from the joins on
                    : ( HashMap String i ) names ( map_new [String i] )
                    : ( HashMap String i ) none ( map_new [String i] )
                    : ( Vec String ) joined ( vec_new [String] )
                    : ( Vec String ) given ( vec_new [String] )
                    = j 0
                    ~ < j n {
                        : s l ( string_data ( vec_at [String] . b lines j ) )
                        ? > ( nurl_str_find l ` = ` ) 0 {
                            : String w ( ll_first_word l )
                            ? > ( nurl_str_find l ` = phi ` ) 0 {
                                : String v ( _tow_phi_value l ( string_data . pb label ) )
                                ? == 0 ( string_len v ) { ^ F } {}
                                ( vec_push [String] joined w )
                                ( vec_push [String] given v )
                            } { ? ( string_starts_with w `%` ) { ( ll_map_set names ( string_data w ) 1 ) } {} }
                        } {}
                        = j + j 1
                    }
                    : ( Vec String ) ls ( vec_new [String] )
                    = j 0
                    ~ < j n {
                        : ~ String l ( string_clone ( vec_at [String] . b lines j ) )
                        ? < ( nurl_str_find ( string_data l ) ` = phi ` ) 0 {
                            ? == j - n 2 {
                                : ~ i z 0
                                : ~ String v ( string_new )
                                ~ < z ( vec_len [String] joined ) { ? ( nc_is ( vec_at [String] joined z ) ( string_data of ) ) { = v ( string_clone ( vec_at [String] given z ) ) } {} = z + z 1 }
                                : String a ( __tws_value f q ( string_data v ) 0 )
                                ? | == 0 ( string_len a ) ( string_starts_with a `join ` ) { ^ F } {}
                                = l ( string_from `  ; .tv.says ` )
                                ( string_push_str l ( string_data a ) )
                            } {
                                = l ( _tow_line ( string_data l ) names ( string_data su ) __TWS_NO_REG `` )
                                : ~ i z 0
                                ~ < z ( vec_len [String] joined ) {
                                    = l ( _tow_line ( string_data l ) none `` ( string_data ( vec_at [String] joined z ) ) ( string_data ( vec_at [String] given z ) ) )
                                    = z + z 1
                                }
                            }
                            ( vec_push [String] ls l )
                        } {}
                        = j + j 1
                    }
                    : String nl ( string_clone . b label )
                    ( string_push_str nl ( string_data su ) )
                    ( vec_push [LlBlock] bs ( _tow_block ( string_data nl ) ls ) )
                    // …and the way there
                    : ( HashMap String i ) lab ( map_new [String i] )
                    ( ll_map_set lab ( string_data to ) 1 )
                    : ( Vec String ) pl ( vec_new [String] )
                    : i pn ( vec_len [String] . pb lines )
                    = j 0
                    ~ < j pn {
                        : String l ( vec_at [String] . pb lines j )
                        ( vec_push [String] pl ? == j - pn 1 ( _tow_line ( string_data l ) lab ( string_data su ) __TWS_NO_REG `` ) ( string_clone l ) )
                        = j + j 1
                    }
                    ( vec_set [LlBlock] bs q ( _tow_block ( string_data . pb label ) pl ) )
                    = ways + ways 1
                } {}
                = q + q 1
            }
            ? == ways 0 { ^ F } {}
        } {}
        = k + k 1
    }
    ^ T
}

@ __tws_silent LlFn g → b {
    : ~ i k 0
    ~ < k ( vec_len [LlBlock] . g blocks ) {
        : LlBlock b ( vec_at [LlBlock] . g blocks k )
        : i n ( vec_len [String] . b lines )
        ? & > n 0 & . ( ll_parse_ret ( string_data ( vec_at [String] . b lines - n 1 ) ) ) is_ret < ( tws_says b - n 1 ) 0 { ^ T } {}
        = k + k 1
    }
    ^ F
}
