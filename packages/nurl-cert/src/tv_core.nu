// tv_core.nu — core-IR context (D0b/D0c/D0d/D1) and exact mirror of
// formal/D/Path.lean's abstract domain (`D.Abs`, `D.JOp`, `D.checkCFG`) plus
// `Drops.lean` renderer (AGORA-1017).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `util.nu`
$ `coreir.nu`
$ `llvm_ir.nu`
$ `tolean.nu`
$ `shape.nu`

// ── Core IR context (D0b/D0c/D0d/D1) ─────────────────────────────────

: TvArmOnly {
    i if_idx
    i total_ifs
    b is_then
    String var_name
}

: TvProtTemp {
    String fn_name
    String callee
    i k
    i n
    String var_name
}

// A payload of an enum: `vk` its variant's number, `pi` its place in it, `ty` its type.
: TvPay {
    i vk
    i pi
    String ty
}

: TvCtx {
    // D0c (--sums): llvm fn -> index in sink_arity / sink_idxs
    ( HashMap String i ) sink_of
    ( Vec i ) sink_arity
    ( Vec ( Vec i ) ) sink_idxs
    // D0c: llvm functions calling `mem_forget`
    ( HashMap String i ) forgets
    // D0b: `fn\tslot` -> var_name (never moved in core IR)
    ( HashMap String i ) prot_of
    ( Vec String ) prot_names
    // D0d: `fn\tslot` -> index in arm_list
    ( HashMap String i ) arm_of
    ( Vec TvArmOnly ) arm_list
    // D0d: never-moved call temporaries
    ( Vec TvProtTemp ) prot_temps
    // D1 (--journal): may-panic & under-recover sets
    b has_may_panic
    ( HashMap String i ) may_panic
    ( HashMap String i ) known_fn
    ( HashMap String i ) under_recover
    // D0c (--sums): llvm functions whose result is a fresh owned value (a
    // summary with no `ret_unowned=1`, and `rviews` that names no parameter
    // itself): a call result the
    // model tracks as a temporary (AGORA-1017 review). (AGORA-1608) 2 where
    // the summary ties the result to no parameter either: owned by the
    // caller on every call; 3 where nurlc marks the result a borrow
    // (`ret_borrow=1`): handed on as it is, but not the caller's to release;
    // 1 where it names another way the result may be lent
    ( HashMap String i ) ret_fresh
    // keep a refused function's graph for its refutation (`--refute-lean`)
    b want_ref
    // D0c (--sums): per summary (aligned with sink_arity), the indices that
    // are `keeps=` and not `sink=`: the callee keeps the value, which may
    // still be read through the caller's slot while the keeper lives
    ( Vec ( Vec i ) ) keep_idxs
    // (AGORA-1263) per summary (aligned with sink_arity), the parameters
    // the function changes through their handle (`drops=`, `reallocs=`,
    // `ireallocs=`, `mutates=`): A2's `inout` ones, the caller's slot, which
    // the callee's frame does not hold
    ( Vec ( Vec i ) ) chg_idxs
    // (--sums, AGORA-1067) the types the core IR's `ty` lines say have
    // something to release: what is owning is read from the hash-bound core,
    // not from the drops present in the LLVM being checked (a type whose
    // every drop a codegen bug left out is still owning)
    ( HashMap String i ) own_ty
    // (--sums, AGORA-1104) llvm fn -> the parameters its result lends on
    // every call: bit k for parameter k (k < 62) whose `lkind` digit is not
    // 0 (1 the argument itself, 2 a part of it). Only a function whose
    // result lends one is here: none where it is owned or lent per call
    // (`retdyn=1`)
    ( HashMap String i ) lend_of
    // (AGORA-1110) the clone helpers proved from their bodies
    // (tv_clone_fresh_scan): each hands back a fresh clone of its argument,
    // which it only borrows
    ( HashMap String i ) clone_ok
    // (--sums) llvm fn -> 1 where its result is owned on some calls and
    // lent on others (`retdyn=1`), which lend_of leaves out
    ( HashMap String i ) ret_dyn
    // (--sums) a `Vec` or `String` type -> its element type, index into
    // vec_elems: the core IR's `ty` line (a Vec's type argument; a String's
    // bytes, `i8`)
    ( HashMap String i ) vec_elem
    ( Vec String ) vec_elems
    // (--sums, AGORA-1126) llvm fn -> 1 where its result lends an argument
    // on every call as a value of its own owning type: tolean.nu's
    // __lends_whole, read off the same `sum` line (`ret_alias`, `retlend`,
    // or `ret_borrow=1`, a `lkind` naming a parameter, no `retdyn`, a result
    // not a view type).
    // A2 binds such a result as a borrow (`resOwn = false`); nurlc binds it
    // as a view, with no drop flag
    ( HashMap String i ) lend_whole
    // (--sums, AGORA-1206) llvm fn -> 1 where its result is a raw text the
    // caller owns (`ret_owned=str`): what nurlc releases through
    // `__nurl_rawstr_release`. A raw text's slot is given only such a value
    // (or one moved in from a tracked slot). `ret_unowned=1` beside it - as
    // on nurl_str_cat3/4, whose `# s` cast the summary reads - does not take
    // it out: codegen releases by `ret_owned`.
    ( HashMap String i ) raw_fresh
    // (AGORA-1874) the module's functions by name, and what tv_takes_param has
    // answered: `<fn>\t<k>` -> 1 or 0
    ( HashMap String i ) fn_ix
    ( HashMap String i ) takes
    // the destructors and stages found right, with what they call, by one check of a
    // destructor for the next: where the journal is asked for, and where it is not (tg_check)
    ( HashMap String i ) dtor_ok_j
    ( HashMap String i ) dtor_ok
    // (AGORA-2036) the slot with no drop flag that the function being walked has
    ( Vec String ) unflagged
    // (AGORA-1874) closure name -> the function that makes its environment
    // (-2: more than one), filled at the first question (tv_env.nu)
    ( HashMap String i ) made_in
    // (AGORA-1874, --sums) `<llvm fn>\t<k>`: the closure's body changes its
    // capture k in place (`capmut=`): A2's `inout` one
    ( HashMap String i ) capmut
    // (AGORA-1946, --sums) an owning type, as tv_glue.nu's `tg_norm` writes it, ->
    // the types of its parts in order (index into parts), written so too
    ( HashMap String i ) part_ix
    ( Vec ( Vec String ) ) parts
    // (AGORA-1952) and, of an enum, its payloads, a variant's after another's
    // (aligned with parts; none for any other type)
    ( Vec ( Vec TvPay ) ) pays
    // (…and every enum, written so, owning or not -> how many variants it has)
    ( HashMap String i ) enum_ty
    // (AGORA-1969, --sums) llvm fn whose result is owned on some calls (ret_dyn) ->
    // the parameters it lends its result out of on the others, as lend_of
    ( HashMap String i ) dyn_lend
    // (--sums) llvm fn -> 1 where its result is a borrow on every call (`ret_borrow=1`, neither
    // owned nor told at run time)
    ( HashMap String i ) ret_brw
    // (AGORA-1973, --sums) llvm fn whose result is an address in memory its parameters
    // hold (`retptr=`, `string_data`'s) -> which ones, as lend_of
    ( HashMap String i ) ret_in
    // (AGORA-1970) llvm fn whose callers ask at run time who owns its result -> 1 + the
    // number of the key they ask with (`@.__nurl_retdyn.N`)
    ( HashMap String i ) asked
    // (AGORA-2140) the functions that do not return (tv_end.nu), filled at the first question
    ( HashMap String i ) stops
    // (AGORA-2139) the functions of the core IR, and those of them it says are `unsafe` (tv_raw.nu)
    ( HashMap String i ) of_core
    ( HashMap String i ) unsafe_fn
    // (AGORA-2156) the functions asked whether they let a counted block go: 1 those that do (tv_box.nu)
    ( HashMap String i ) boxes
    // (AGORA-2177) `<N>|<name>`: a function that tells its caller at run time, by the module's N-th
    // answer, who owns its result, and says each time that the caller does
    ( HashMap String i ) tells_true
}

@ tv_capture_changed TvCtx ctx s fnm i k → b {
    : String key ( string_from fnm )
    ( string_push_str key `\t` )
    ( string_push_int key k )
    ^ ( ll_map_has . ctx capmut ( string_data key ) )
}

@ tv_ctx_new → TvCtx {
    ^ @ TvCtx {
        ( map_new [String i] )
        ( vec_new [i] )
        ( vec_new [( Vec i )] )
        ( map_new [String i] )
        ( map_new [String i] )
        ( vec_new [String] )
        ( map_new [String i] )
        ( vec_new [TvArmOnly] )
        ( vec_new [TvProtTemp] )
        F
        ( map_new [String i] )
        ( map_new [String i] )
        ( map_new [String i] )
        ( map_new [String i] )
        F
        ( vec_new [( Vec i )] )
        ( vec_new [( Vec i )] )
        ( map_new [String i] )
        ( map_new [String i] )
        ( map_new [String i] )
        ( map_new [String i] )
        ( map_new [String i] )
        ( vec_new [String] )
        ( map_new [String i] )
        ( map_new [String i] )
        ( map_new [String i] )
        ( map_new [String i] )
        ( map_new [String i] )
        ( map_new [String i] )
        ( vec_new [String] )
        ( map_new [String i] )
        ( map_new [String i] )
        ( map_new [String i] )
        ( vec_new [( Vec String )] )
        ( vec_new [( Vec TvPay )] )
        ( map_new [String i] )
        ( map_new [String i] )
        ( map_new [String i] )
        ( map_new [String i] )
        ( map_new [String i] )
        ( map_new [String i] )
        ( map_new [String i] )
        ( map_new [String i] )
        ( map_new [String i] )
        ( map_new [String i] )
    }
}

// (AGORA-1874) Does function `fnm` release its parameter `k` itself, on every
// run, whatever its summary says of it? (nurlc gives a function a share of its
// own of a handle that a closure it hands back holds: the body registers and
// releases the parameter's slot, and every caller hands it a share.)
@ tv_takes_param TvCtx ctx LlMod m s fnm i k → b {
    : i fi ( ll_map_get . ctx fn_ix fnm )
    ? < fi 0 { ^ F } {}
    : String key ( string_from fnm )
    ( string_push_str key `\t` )
    ( string_push_int key k )
    : i known ( ll_map_get . ctx takes ( string_data key ) )
    ? >= known 0 { ^ == known 1 } {}
    : b r ( __tv_releases_param ( vec_at [LlFn] . m fns fi ) k )
    ( ll_map_set . ctx takes ( string_data key ) ? r 1 0 )
    ^ r
}

@ __tv_releases_param LlFn f i k → b {
    ? | >= k ( vec_len [String] . f params ) == 0 ( vec_len [LlBlock] . f blocks ) { ^ F } {}
    : s p ( string_data ( vec_at [String] . f params k ) )
    // the slot the entry block stores it to
    : LlBlock e ( vec_at [LlBlock] . f blocks 0 )
    : ~ String sl ( string_new )
    : ~ i li 0
    ~ & == 0 ( string_len sl ) < li ( vec_len [String] . e lines ) {
        : LlStore st ( ll_parse_store ( string_data ( vec_at [String] . e lines li ) ) )
        ? & == . st status 1 != 0 ( nurl_str_eq ( string_data . st val ) p ) { = sl ( string_clone . st ptr ) } {}
        = li + li 1
    }
    ? == 0 ( string_len sl ) { ^ F } {}
    : ~ i bi 0
    ~ < bi ( vec_len [LlBlock] . f blocks ) {
        : LlBlock b ( vec_at [LlBlock] . f blocks bi )
        = li 0
        ~ < li ( vec_len [String] . b lines ) {
            : LlPair d ( ll_dropif ( string_data ( vec_at [String] . b lines li ) ) )
            ? & & == . d status 1 ( string_eq . d b sl ) | != 0 ( nurl_str_eq ( string_data . d a ) `true` ) != 0 ( nurl_str_eq ( string_data . d a ) `1` ) { ^ T } {}
            = li + li 1
        }
        = bi + bi 1
    }
    ^ F
}

// Does a value of LLVM type `ty` own something: the core IR's `ty` lines
// say so (--sums), or the module's own drops do (`ll_owns_type`).
@ tv_owns TvCtx ctx LlMod m s ty → b {
    ? ( ll_map_has . ctx own_ty ty ) { ^ T } {}
    ^ ( ll_owns_type m ty )
}

// The definitions nurlc emits for a function besides the one named as it
// is: the tiers of a `simd` one, `.base`, `.x86v3`, `.x86v4`, whose own
// name is its dispatcher; and `.ctl`, the body of one with a loop that
// borrows a Vec or String, which takes it as its control block and whose
// own name hands it on (AGORA-1165, llvm_ir.nu).
: i TV_DEFS 4

@ tv_tier_suffix i k → s {
    ? == k 0 { ^ `.base` } {}
    ? == k 1 { ^ `.x86v3` } {}
    ? == k 2 { ^ `.x86v4` } {}
    ^ `.ctl`
}

// The function the definition `name` is of: `lln` for its simd tiers and
// its `.ctl` body (tv_own_defs), else `name` itself. What the core IR says
// of a function (its sinks, lends, forgets, protected temporaries and arm
// bindings, D0b-D0d) is keyed by its own name and holds for each of its
// definitions: a tier or a `.ctl` body is its body, so every lookup takes
// this name, and a result still names the definition that was checked.
// A suffix is one only after a whole function name: a core name has no
// `.`, so what is left is a name unless it is the namespace alone, and a
// source function named `ctl` (`__nurl_fn.ctl`) stays its own while its
// body `__nurl_fn.ctl.ctl` is its.
@ tv_def_of s name → String {
    : String n ( string_from name )
    : ~ i ti 0
    ~ < ti TV_DEFS {
        : s suf ( tv_tier_suffix ti )
        ? ( string_ends_with n suf ) {
            : String o ( string_substr n 0 - ( string_len n ) ( nurl_str_len suf ) )
            ? & > ( string_len o ) 0 == 0 ( nurl_str_eq ( string_data o ) `__nurl_fn` ) { ^ o } {}
        } {}
        = ti + ti 1
    }
    ^ n
}

// The LLVM definitions of the own function `lln` (AGORA-1067): itself and
// the tiers of a `simd` one, or its `.ctl` body (AGORA-1165). Every one is
// checked, and the function's status is the worst of theirs. Another
// definition named `lln.…`, or one whose parameter types are not those
// `lln` has (the pointer form of a vector signature, which would shift
// the summary's indices; a `.ctl` body's handles are read as handles), is
// put in `why`: the function is then unsupported.
@ tv_own_defs LlMod m s lln inout String why → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : String pre ( string_from lln )
    ( string_push_str pre `.` )
    : b glue | | | ( string_starts_with pre `__nurl_fn.drop__` ) ( string_starts_with pre `__nurl_fn.drop_glue__` ) ( string_starts_with pre `__nurl_fn.drop_ptr__` )
    | ( string_starts_with pre `__cenv_drop.` ) ( string_starts_with pre `__cenv_odrop.` )
    // (AGORA-1972: so is `__cenv_drop.__closure_1.from1`, which is asked for with the
    // destructor: whether it is a stage of it is seen there)
    : b env ( string_starts_with pre `__cenv_` )
    : ~ i di -1
    : i nf ( vec_len [LlFn] . m fns )
    : ~ i fi 0
    ~ < fi nf {
        ? ( nc_is . ( vec_at [LlFn] . m fns fi ) name lln ) { = di fi } {}
        = fi + fi 1
    }
    ? >= di 0 { ( vec_push [String] out ( string_from lln ) ) } {}
    = fi 0
    ~ < fi nf {
        : LlFn f ( vec_at [LlFn] . m fns fi )
        ? ( string_starts_with . f name ( string_data pre ) ) {
            : ~ b tier F
            : ~ i ti 0
            ~ < ti TV_DEFS {
                : String tn ( string_from lln )
                ( string_push_str tn ( tv_tier_suffix ti ) )
                ? ( nc_is . f name ( string_data tn ) ) { = tier T } {}
                = ti + ti 1
            }
            ? ! tier {
                ? env { ( vec_push [String] out ( string_clone . f name ) ) } {}
                // (AGORA-1946: `drop__T.from1` is a stage of a destructor nurlc
                // wrote, `drop____opt.A.B` another type's: functions of their own)
                ? & ! glue == 0 ( string_len why ) { = why ( string_from `a definition of it that is no simd tier nor its .ctl body: ` ) ( string_push_str why ( string_data . f name ) ) } {}
            } {
                : ~ b same >= di 0
                ? same {
                    : LlFn d ( vec_at [LlFn] . m fns di )
                    : i np ( vec_len [String] . d ptypes )
                    ? != np ( vec_len [String] . f ptypes ) { = same F } {
                        : ~ i pi 0
                        ~ < pi np {
                            ? ! ( nc_is ( vec_at [String] . d ptypes pi ) ( string_data ( vec_at [String] . f ptypes pi ) ) ) { = same F } {}
                            = pi + pi 1
                        }
                    }
                } {}
                ? & ! same == 0 ( string_len why ) { = why ( string_from `a definition whose parameters are not the function's: ` ) ( string_push_str why ( string_data . f name ) ) } {}
                ( vec_push [String] out ( string_clone . f name ) )
            }
        } {}
        = fi + fi 1
    }
    ^ out
}

@ tv_ll_name s core_fn → String {
    ? != 0 ( nurl_str_eq core_fn `main` ) { ^ ( string_from `_nurl_main` ) } {}
    ? != 0 ( nurl_str_starts core_fn `__closure_` ) { ^ ( string_from core_fn ) } {}
    : String o ( string_from `__nurl_fn.` )
    ( string_push_str o core_fn )
    ^ o
}

@ tv_pair_key s a s b → String {
    : String k ( string_from a )
    ( string_push_char k 9 )
    ( string_push_str k b )
    ^ k
}

@ _tv_parse_uint s w → i {
    : ( Slice u ) t ( slice_of_str w )
    : i n ( slice_len [u] t )
    ? == n 0 { ^ -1 } {}
    : ~ i v 0
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte t k )
        ? ! ( ll_is_digit c ) { ^ -1 } {}
        = v + * v 10 - c 48
        = k + k 1
    }
    ^ v
}

@ tv_vec_has_s ( Vec String ) v s x → b {
    : i n ( vec_len [String] v )
    : ~ i k 0
    ~ < k n {
        ? != 0 ( nurl_str_eq ( string_data ( vec_at [String] v k ) ) x ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// the first index of x in v, or -1
@ tv_vec_index_i ( Vec i ) v i x → i {
    : i n ( vec_len [i] v )
    : ~ i k 0
    ~ < k n {
        ? == ( vec_at [i] v k ) x { ^ k } {}
        = k + k 1
    }
    ^ -1
}

@ tv_vec_has_i ( Vec i ) v i x → b {
    : i n ( vec_len [i] v )
    : ~ i k 0
    ~ < k n {
        ? == ( vec_at [i] v k ) x { ^ T } {}
        = k + k 1
    }
    ^ F
}

// (AGORA-1104) Does function `fname`'s summary say its result lends its
// parameter `pi` (whole or in part), on every call (not per call:
// `retdyn`)? Such a result is a view its callers bind as one: returning
// the borrowed block hands no ownership on.
@ tv_result_lends TvCtx ctx s fname i pi → b {
    ? | < pi 0 >= pi 62 { ^ F } {}
    : i mk ( ll_map_get . ctx lend_of fname )
    ? <= mk 0 { ^ F } {}
    ^ != 0 & mk << 1 pi
}

// …or on this call, where the function tells its caller so (`says` 0: tv_says.nu)?
@ tv_says_lent TvCtx ctx s fname i pi i says → b {
    ? < says 0 { ^ ( tv_result_lends ctx fname pi ) } {}
    ? | | == says 1 < pi 0 >= pi 62 { ^ F } {}
    // (…on some calls, or on every one)
    : i mk ( ll_map_get . ctx dyn_lend fname )
    ^ | & > mk 0 != 0 & mk << 1 pi ( tv_result_lends ctx fname pi )
}

// The parameters a `retptr=` answer names (`kv`, with its key), as a mask.
@ __tv_words_mask String kv i at → i {
    : ( Vec String ) ws ( string_split ( string_substr kv at - ( string_len kv ) at ) ` ` )
    : ~ i mk 0
    : ~ i k 0
    ~ < k ( vec_len [String] ws ) {
        : i x ( _tv_parse_uint ( string_data ( vec_at [String] ws k ) ) )
        ? & >= x 0 < x 62 { = mk | mk << 1 x } {}
        = k + k 1
    }
    ^ mk
}

// the `lend_mask` of an `lkind=` answer (`kv`, with its key)
@ __tv_lkind_mask String kv → i {
    : ( Slice u ) t ( slice_of_str ( string_data kv ) )
    : i n ( slice_len [u] t )
    : ~ i mk 0
    : ~ i k 6
    ~ & < k n < - k 6 62 {
        : i c ( slice_byte t k )
        ? & ( ll_is_digit c ) != c 48 { = mk | mk << 1 - k 6 } {}
        = k + k 1
    }
    ^ mk
}

// `t` without its blanks: a parameter's or a field's type is kept so.
@ tv_no_blanks s t → String {
    : String o ( string_new )
    : i n ( nurl_str_len t )
    : ~ i k 0
    ~ < k n {
        : i c ( nurl_str_get t k )
        ? & != c 32 != c 9 { ( string_push_char o c ) } {}
        = k + k 1
    }
    ^ o
}

// A core IR type as the LLVM IR spells it: an unsigned number, which a
// `ty` line names as nurlc's internal type (`u8`..`u64`), is the LLVM
// integer of its width; anything else is as written.
@ __tv_core_llty String t → String {
    ? ( nc_is t `u8` ) { ^ ( string_from `i8` ) } {}
    ? ( nc_is t `u16` ) { ^ ( string_from `i16` ) } {}
    ? ( nc_is t `u32` ) { ^ ( string_from `i32` ) } {}
    ? ( nc_is t `u64` ) { ^ ( string_from `i64` ) } {}
    ^ ( string_clone t )
}

// A type as the core IR writes it (`{ i1, u8 }`) in the LLVM's words and without
// blanks: `{i1,i8}`. (An unsigned number is a word of its own: `%u8Box` keeps its name.)
@ tg_norm s ty → String {
    : ( Slice u ) t ( slice_of_str ty )
    : i n ( slice_len [u] t )
    : String o ( string_with_cap n )
    : ~ i k 0
    : ~ i before 0
    ~ < k n {
        : i c ( slice_byte t k )
        ? != c 32 {
            : ~ b num & & == c 117 != before 37 ! ( ll_is_id_ch before )
            ? num {
                : ~ i z + k 1
                ~ & < z n ( ll_is_digit ( slice_byte t z ) ) { = z + z 1 }
                = num & > z + k 1 | >= z n ! ( ll_is_id_ch ( slice_byte t z ) )
            } {}
            ( string_push_char o ? num 105 c )
        } {}
        = before c
        = k + k 1
    }
    ^ o
}

// (AGORA-1946) The parts of an owning type, off its `ty` line: past the type
// arguments (`A`, their count, each) the fields (`F`, their count, a name and a type
// each). An enum's payloads (`V`, the count of its variants, of each its name, the count
// of its payloads, and their types) are none of them: its type has an entry with no parts.
@ __tv_load_parts TvCtx ctx ( Vec String ) cols → v {
    : i nc ( vec_len [String] cols )
    : ~ i k 7
    ? | <= nc 6 ! ( nc_is ( vec_at [String] cols 5 ) `A` ) { ^ v } {}
    = k + 7 ( nurl_str_to_int ( string_data ( vec_at [String] cols 6 ) ) )
    ? | >= + k 1 nc ! ( nc_is ( vec_at [String] cols k ) `F` ) { ^ v } {}
    : i nf ( nurl_str_to_int ( string_data ( vec_at [String] cols + k 1 ) ) )
    ? >= + k + 1 * 2 nf nc { ^ v } {}
    : ( Vec String ) ps ( vec_new [String] )
    : ~ i j 0
    ~ < j nf {
        ( vec_push [String] ps ( tg_norm ( string_data ( vec_at [String] cols + + k 3 * 2 j ) ) ) )
        = j + j 1
    }
    ( ll_map_set . ctx part_ix ( string_data ( tg_norm ( string_data ( vec_at [String] cols 1 ) ) ) ) ( vec_len [( Vec String )] . ctx parts ) )
    ( vec_push [( Vec String )] . ctx parts ps )
    : ( Vec TvPay ) pays ( vec_new [TvPay] )
    = k + k + 2 * 2 nf
    ? & < + k 1 nc ( nc_is ( vec_at [String] cols k ) `V` ) {
        : i nv ( nurl_str_to_int ( string_data ( vec_at [String] cols + k 1 ) ) )
        = k + k 2
        : ~ i vk 0
        ~ & < vk nv < + k 1 nc {
            : i np ( nurl_str_to_int ( string_data ( vec_at [String] cols + k 1 ) ) )
            = k + k 2
            : ~ i pi 0
            ~ & < pi np < k nc {
                ( vec_push [TvPay] pays @ TvPay { vk pi ( tg_norm ( string_data ( vec_at [String] cols k ) ) ) } )
                = pi + pi 1
                = k + k 1
            }
            = vk + vk 1
        }
    } {}
    ( vec_push [( Vec TvPay )] . ctx pays pays )
}

// Does the `sum` word `kv`, `rviews=:0 %1,2`, name a parameter whose own storage the result
// views? One after a `%` it does not: the result holds a copy of what that one views.
@ __tv_views_a_param String kv → b {
    ? ! ( string_starts_with kv `rviews=` ) { ^ F } {}
    : i n ( string_len kv )
    // (at a word's start: past the `:`, a blank or a comma)
    : ~ b at T
    : ~ i k 7
    ~ < k n {
        : i c ( nurl_str_get ( string_data kv ) k )
        ? || || == c 58 == c 32 == c 44 { = at T } {
            ? && at != c 37 { ^ T } {}
            = at F
        }
        = k + k 1
    }
    ^ F
}

// D0c: load `sum` lines (sink=/keeps= indices) and `mem_forget` callers from core IR.
@ tv_ctx_load_sums TvCtx ctx s core_text → v {
    // a line at a time: the core IR's text is not split up front
    : ( Slice u ) ct ( slice_of_str core_text )
    : i ctn ( slice_len [u] ct )
    : ( Slice u ) nl ( slice_of_str `\n` )
    : ( Slice u ) forget ( slice_of_str `call mem_forget` )
    : ~ i n_forget -1
    : ~ i ca 0
    : ~ String cur ( string_new )
    // (AGORA-1126) each function's result type, and the functions whose
    // summary says their result lends an argument whole: one of an owning
    // type is a lend_whole once every `ty` line is read
    : ~ ( HashMap String i ) fret ( map_new [String i] )
    : ~ ( Vec String ) frets ( vec_new [String] )
    : ~ ( Vec String ) lw_cand ( vec_new [String] )
    ~ < ca ctn {
        : i cz ( nc_next ct ca ctn nl )
        // (AGORA-1106) the line's kind read off its first bytes: only a
        // `fn`, `ty` or `sum` line is copied and split into columns; a
        // statement is only searched for `call mem_forget`, in place
        : i la ca
        // (a CRLF line ends at its CR: the last column reads the same)
        : i lz ? & > cz ca == ( slice_byte ct - cz 1 ) 13 - cz 1 cz
        = ca + cz 1
        : b k_fn ( ll_at ct la `fn\t` )
        : b k_ty ( ll_at ct la `ty\t` )
        : b k_sum ( ll_at ct la `sum\t` )
        ? & & & ! k_fn ! k_ty ! k_sum > ( string_len cur ) 0 {
            ? & ( ll_at ct la `endfn` ) | == - lz la 5 ( ll_at ct + la 5 `\t` ) {
                = cur ( string_new )
            } {
                // (where the text next has one: most functions have none)
                ? < n_forget la { = n_forget ( nc_next ct la ctn forget ) } {}
                ? <= + n_forget 15 lz { ( ll_map_set . ctx forgets ( string_data cur ) 1 ) } {}
            }
        } {}
        : String raw ( string_new )
        ? | | k_fn k_ty k_sum { ( string_push_window raw ct la - lz la ) } {}
        : ( Vec String ) cols ? | | k_fn k_ty k_sum ( string_split raw `\t` ) ( vec_new [String] )
        : i nc ( vec_len [String] cols )
        ? > nc 0 {
            : s c0 ( string_data ( vec_at [String] cols 0 ) )
            ? & != 0 ( nurl_str_eq c0 `fn` ) > nc 1 {
                = cur ( tv_ll_name ( string_data ( vec_at [String] cols 1 ) ) )
                ( ll_map_set . ctx of_core ( string_data cur ) 1 )
                // (the first bit of its flags, the seventh word)
                ? && > nc 6 == 1 % ( nurl_str_to_int ( string_data ( vec_at [String] cols 6 ) ) ) 2 { ( ll_map_set . ctx unsafe_fn ( string_data cur ) 1 ) } {}
                ? > nc 2 {
                    ( ll_map_set fret ( string_data cur ) ( vec_len [String] frets ) )
                    ( vec_push [String] frets ( string_clone ( vec_at [String] cols 2 ) ) )
                } {}
            } {}
            // `ty`, the type, its binding class, then its flags: `1` first
            // when it has something to release
            ? & != 0 ( nurl_str_eq c0 `ty` ) > nc 3 {
                ? & > nc 6 ( nc_is ( vec_at [String] cols 5 ) `A` ) {
                    : i fk + 7 ( nurl_str_to_int ( string_data ( vec_at [String] cols 6 ) ) )
                    : i vk ? < + fk 1 nc + + fk 2 * 2 ( nurl_str_to_int ( string_data ( vec_at [String] cols + fk 1 ) ) ) nc
                    ? & < + vk 1 nc ( nc_is ( vec_at [String] cols vk ) `V` ) {
                        ? > ( nurl_str_to_int ( string_data ( vec_at [String] cols + vk 1 ) ) ) 0 { ( ll_map_set . ctx enum_ty ( string_data ( tg_norm ( string_data ( vec_at [String] cols 1 ) ) ) ) ( nurl_str_to_int ( string_data ( vec_at [String] cols + vk 1 ) ) ) ) } {}
                    } {}
                } {}
                ? ( string_starts_with ( vec_at [String] cols 3 ) `1` ) {
                    ( ll_map_set . ctx own_ty ( string_data ( vec_at [String] cols 1 ) ) 1 )
                    // (AGORA-2208: and as an `alloca`'s is read, with no spaces: an option's, a result's)
                    ( ll_map_set . ctx own_ty ( string_data ( tg_norm ( string_data ( vec_at [String] cols 1 ) ) ) ) 1 )
                    ( __tv_load_parts ctx cols )
                } {}
                // (the class, `A`, the count of type arguments, then each)
                ? > nc 6 {
                    : String cls ( string_clone ( vec_at [String] cols 4 ) )
                    ? & ( nc_is cls `String` ) ( nc_is ( vec_at [String] cols 5 ) `A` ) {
                        ( ll_map_set . ctx vec_elem ( string_data ( vec_at [String] cols 1 ) ) ( vec_len [String] . ctx vec_elems ) )
                        ( vec_push [String] . ctx vec_elems ( string_from `i8` ) )
                    } {}
                    ? & & & ( nc_is cls `Vec` ) ( nc_is ( vec_at [String] cols 5 ) `A` ) ( nc_is ( vec_at [String] cols 6 ) `1` ) > nc 7 {
                        ( ll_map_set . ctx vec_elem ( string_data ( vec_at [String] cols 1 ) ) ( vec_len [String] . ctx vec_elems ) )
                        // (an unsigned number keeps its own name on a `ty` line,
                        // `u8`: the LLVM IR this reads beside it says `i8`)
                        ( vec_push [String] . ctx vec_elems ( __tv_core_llty ( vec_at [String] cols 7 ) ) )
                    } {}
                } {}
            } {}
            ? & != 0 ( nurl_str_eq c0 `sum` ) > nc 2 {
                : i ar ( _tv_parse_uint ( string_data ( vec_at [String] cols 2 ) ) )
                ? >= ar 0 {
                    : ( Vec i ) idxs ( vec_new [i] )
                    : ( Vec i ) sinks_only ( vec_new [i] )
                    : ( Vec i ) keeps_only ( vec_new [i] )
                    : ( Vec i ) chg ( vec_new [i] )
                    : ~ b fresh T
                    : ~ i lmask 0
                    : ~ i pmask 0
                    : ~ b rdyn F
                    // (AGORA-1126) __lends_whole's other conditions
                    : ~ b h_alias F
                    : ~ b h_rlend F
                    : ~ b h_rown F
                    : ~ b h_runown F
                    : ~ b h_rviews F
                    : ~ b h_rstr F
                    // (AGORA-1608) a pointer or a source of the result's that
                    // is a parameter's
                    : ~ b h_tied F
                    : ~ b h_borrow F
                    : ~ i ci 3
                    ~ < ci nc {
                        : String kv ( vec_at [String] cols ci )
                        // (`%k`: it holds what parameter `k` views, in storage of its own)
                        ? | ( nc_is kv `ret_unowned=1` ) ( __tv_views_a_param kv ) { = fresh F } {}
                        // (AGORA-1104) how the result lends each parameter. A
                        // call's result stays a temporary of the caller's: per
                        // call site nurlc moves a temporary lent back whole
                        // into the result, or copies the result (tests/
                        // lend_back_temps), so `fresh` is not read from it
                        ? ( string_starts_with kv `capmut=` ) {
                            : ( Vec String ) cw ( string_split ( string_substr kv 7 - ( string_len kv ) 7 ) ` ` )
                            : ~ i cq 0
                            ~ < cq ( vec_len [String] cw ) {
                                : String ck ( tv_ll_name ( string_data ( vec_at [String] cols 1 ) ) )
                                ( string_push_str ck `\t` )
                                ( string_push_str ck ( string_data ( vec_at [String] cw cq ) ) )
                                ( ll_map_set . ctx capmut ( string_data ck ) 1 )
                                = cq + cq 1
                            }
                        } {}
                        ? ( string_starts_with kv `lkind=` ) { = lmask ( __tv_lkind_mask kv ) } {}
                        ? ( nc_is kv `retdyn=1` ) { = rdyn T } {}
                        ? ( string_starts_with kv `ret_alias=` ) { = h_alias T } {}
                        ? ( string_starts_with kv `retptr=` ) { = pmask ( __tv_words_mask kv 7 ) } {}
                        ? | ( string_starts_with kv `retptr=` ) ( string_starts_with kv `lsrc=` ) { = h_tied T } {}
                        ? ( nc_is kv `ret_borrow=1` ) { = h_borrow T } {}
                        ? ( string_starts_with kv `retlend=` ) { = h_rlend T } {}
                        ? ( string_starts_with kv `ret_owned=` ) { = h_rown T } {}
                        ? ( nc_is kv `ret_owned=str` ) { = h_rstr T } {}
                        ? ( nc_is kv `ret_unowned=1` ) { = h_runown T } {}
                        ? & ( string_starts_with kv `rviews=` ) & ! ( nc_is kv `rviews=:` ) ! ( nc_is kv `rviews=` ) { = h_rviews T } {}
                        // (AGORA-1263) a parameter changed through its handle
                        ? | | | ( string_starts_with kv `drops=` ) ( string_starts_with kv `reallocs=` ) ( string_starts_with kv `ireallocs=` ) ( string_starts_with kv `mutates=` ) {
                            : i eqp ?? ( string_index_of kv `=` ) { T q → q F → -1 }
                            : String cv ( string_substr kv + eqp 1 - ( string_len kv ) + eqp 1 )
                            : ( Vec String ) cws ( string_split cv ` ` )
                            : ~ i cwi 0
                            ~ < cwi ( vec_len [String] cws ) {
                                : i cx ( _tv_parse_uint ( string_data ( vec_at [String] cws cwi ) ) )
                                ? & >= cx 0 ! ( tv_vec_has_i chg cx ) { ( vec_push [i] chg cx ) } {}
                                = cwi + cwi 1
                            }
                        } {}
                        : ~ String rest ( string_new )
                        : ~ b is_keep F
                        ? ( string_starts_with kv `sink=` ) {
                            = rest ( string_substr kv 5 - ( string_len kv ) 5 )
                        } {
                            ? ( string_starts_with kv `keeps=` ) {
                                = rest ( string_substr kv 6 - ( string_len kv ) 6 )
                                = is_keep T
                            } {}
                        }
                        ? > ( string_len rest ) 0 {
                            : ( Vec String ) ws ( string_split rest ` ` )
                            : i nw ( vec_len [String] ws )
                            : ~ i wi 0
                            ~ < wi nw {
                                : i idx ( _tv_parse_uint ( string_data ( vec_at [String] ws wi ) ) )
                                ? & >= idx 0 ! ( tv_vec_has_i idxs idx ) {
                                    ( vec_push [i] idxs idx )
                                } {}
                                ? >= idx 0 {
                                    ? is_keep { ( vec_push [i] keeps_only idx ) } { ( vec_push [i] sinks_only idx ) }
                                } {}
                                = wi + wi 1
                            }
                        } {}
                        = ci + ci 1
                    }
                    : String lln ( tv_ll_name ( string_data ( vec_at [String] cols 1 ) ) )
                    : i slot_i ( vec_len [i] . ctx sink_arity )
                    ( ll_map_set . ctx sink_of ( string_data lln ) slot_i )
                    ? & != pmask 0 ! rdyn { ( ll_map_set . ctx ret_in ( string_data lln ) pmask ) } {}
                    : i fkind ? | | rdyn h_rlend | | h_alias h_tied != lmask 0 1 ? h_borrow 3 2
                    ? fresh { ( ll_map_set . ctx ret_fresh ( string_data lln ) fkind ) } {}
                    : b brw && h_borrow ! || rdyn h_rown
                    ? brw { ( ll_map_set . ctx ret_brw ( string_data lln ) 1 ) } {}
                    // (AGORA-1218) register the mangled NURL symbol as 1, and
                    // the bare C runtime name (e.g. `nurl_str_int`) as 2 only
                    // when distinct: value 2 matches only a declared external
                    // callee (not a function defined in the LLVM module).
                    ? h_rstr {
                        : s bare_n ( string_data ( vec_at [String] cols 1 ) )
                        ? & == 0 ( nurl_str_eq bare_n ( string_data lln ) ) ! ( ll_map_has . ctx raw_fresh bare_n ) {
                            ( ll_map_set . ctx raw_fresh bare_n 2 )
                        } {}
                        ( ll_map_set . ctx raw_fresh ( string_data lln ) 1 )
                    } {}
                    // (AGORA-1067) a `simd` function's tiers are the function: a
                    // call of one, its dispatcher's, is read with its summary
                    // (`tv_own_defs` refuses a tier whose parameters differ)
                    : ~ i ti 0
                    ~ < ti TV_DEFS {
                        : String tn ( string_clone lln )
                        ( string_push_str tn ( tv_tier_suffix ti ) )
                        ( ll_map_set . ctx sink_of ( string_data tn ) slot_i )
                        ? fresh { ( ll_map_set . ctx ret_fresh ( string_data tn ) fkind ) } {}
                        ? brw { ( ll_map_set . ctx ret_brw ( string_data tn ) 1 ) } {}
                        ? & != pmask 0 ! rdyn { ( ll_map_set . ctx ret_in ( string_data tn ) pmask ) } {}
                        ? h_rstr { ( ll_map_set . ctx raw_fresh ( string_data tn ) 1 ) } {}
                        = ti + ti 1
                    }
                    ( vec_push [i] . ctx sink_arity ar )
                    ( vec_push [( Vec i )] . ctx sink_idxs idxs )
                    ? rdyn {
                        ( ll_map_set . ctx ret_dyn ( string_data lln ) 1 )
                        ? > lmask 0 { ( ll_map_set . ctx dyn_lend ( string_data lln ) lmask ) } {}
                        : ~ i dti 0
                        ~ < dti TV_DEFS {
                            : String dtn ( string_clone lln )
                            ( string_push_str dtn ( tv_tier_suffix dti ) )
                            ( ll_map_set . ctx ret_dyn ( string_data dtn ) 1 )
                            = dti + dti 1
                        }
                    } {}
                    : i lm ? rdyn 0 lmask
                    // (AGORA-1126) a result not a view type (__borrowed): one
                    // the summary owns, or one with no `ret_unowned` nor views
                    : b r_view & ! h_rown | h_runown h_rviews
                    // (AGORA-1738: or `ret_borrow=1`, as __lends_whole reads it:
                    // an `arc_get`'s payload, a `vec_at`'s element)
                    ? & & > lm 0 | h_borrow & h_alias h_rlend ! r_view { ( vec_push [String] lw_cand ( string_clone lln ) ) } {}
                    ? > lm 0 {
                        ( ll_map_set . ctx lend_of ( string_data lln ) lm )
                        : ~ i lti 0
                        ~ < lti TV_DEFS {
                            : String ltn ( string_clone lln )
                            ( string_push_str ltn ( tv_tier_suffix lti ) )
                            ( ll_map_set . ctx lend_of ( string_data ltn ) lm )
                            = lti + lti 1
                        }
                    } {}
                    : ( Vec i ) kept ( vec_new [i] )
                    : i nko ( vec_len [i] keeps_only )
                    : ~ i ki 0
                    ~ < ki nko {
                        : i kx ( vec_at [i] keeps_only ki )
                        ? ! ( tv_vec_has_i sinks_only kx ) { ( vec_push [i] kept kx ) } {}
                        = ki + ki 1
                    }
                    ( vec_push [( Vec i )] . ctx keep_idxs kept )
                    ( vec_push [( Vec i )] . ctx chg_idxs chg )
                } {}
            } {}
        } {}
    }
    // (AGORA-1126) a lend_whole: a candidate whose result is of a type with
    // something to release - a raw string or a number handed through is no
    // block the caller's binding could own, and tv does not track it
    : ~ i lc 0
    ~ < lc ( vec_len [String] lw_cand ) {
        : s lln ( string_data ( vec_at [String] lw_cand lc ) )
        : i fi ( ll_map_get fret lln )
        ? & >= fi 0 ( ll_map_has . ctx own_ty ( string_data ( vec_at [String] frets fi ) ) ) {
            ( ll_map_set . ctx lend_whole lln 1 )
            : ~ i lwi 0
            ~ < lwi TV_DEFS {
                : String lwn ( string_from lln )
                ( string_push_str lwn ( tv_tier_suffix lwi ) )
                ( ll_map_set . ctx lend_whole ( string_data lwn ) 1 )
                = lwi + lwi 1
            }
        } {}
        = lc + lc 1
    }
}

// Strip `/...` suffix from a core IR operand word (e.g. `v3/1` -> `v3`).
@ __tv_strip_slash s w → String {
    : ( Slice u ) t ( slice_of_str w )
    : i n ( slice_len [u] t )
    : ~ i k 0
    ~ & < k n != ( slice_byte t k ) 47 { = k + k 1 }
    : String o ( ll_cut t 0 k )
    ^ o
}

// A function's key in the reach: its core IR name for a core function
// (`__nurl_fn.f` → `f`, `_nurl_main` → `main`, and a clone of nurlc's CPU
// dispatch, `f.base` / `f.x86v3` / `f.tier`, is `f`), else its LLVM name.
@ __tv_fn_key String nm ( HashMap String i ) fn_idx → String {
    : ~ String core ( string_clone nm )
    ? ( string_starts_with nm `__nurl_fn.` ) { = core ( string_substr nm 10 - ( string_len nm ) 10 ) } {}
    ? ( nc_is nm `_nurl_main` ) { = core ( string_from `main` ) } {}
    ? ( ll_map_has fn_idx ( string_data core ) ) { ^ core } {}
    : i dot ( __tv_last_dot core )
    ? > dot 0 {
        : String pre ( string_substr core 0 dot )
        ? ( ll_map_has fn_idx ( string_data pre ) ) { ^ pre } {}
    } {}
    ^ ( string_clone nm )
}

// The module's functions whose address is taken (by key, core or not):
// named in the LLVM text other than as the callee of a call or in a
// `define` / `declare` (in a global, a vtable, an `insertvalue`, a
// `store`, a call's argument). Only such a function can be run through a
// pointer: a closure, a dyn method, a function handed to the runtime.
//
// The LLVM call graph goes into `g`, by key, for every function the
// module defines: its direct calls, and each function whose address a
// call hands to a callee that is not a core function (the runtime's
// `nurl_vec_drop` runs the `drop_ptr__T` it is given) or that has no
// direct callee. A helper nurlc emits (`__dropif_T` runs `drop__T`) is
// in it, so the reach of a recover extent follows the code it runs that
// the core IR does not show (AGORA-1057).
: TvLg {
    ( HashMap String i ) id
    ( Vec String ) name
    ( Vec b ) defined
    ( Vec ( Vec i ) ) out
    // (the function that last added an edge to each key: one edge each)
    ( Vec i ) mark
    // the LLVM names of the dispatch clones (`f.x86v3`) and their keys' ids
    ( Vec String ) clone_raw
    ( Vec i ) clone_id
}

@ __tv_lg_new → TvLg {
    ^ @ TvLg { ( map_new [String i] ) ( vec_new [String] ) ( vec_new [b] ) ( vec_new [( Vec i )] ) ( vec_new [i] ) ( vec_new [String] ) ( vec_new [i] ) }
}

@ __tv_lg_id inout TvLg g String key → i {
    : i e ( ll_map_get . g id ( string_data key ) )
    ? >= e 0 { ^ e } {}
    : i k ( vec_len [String] . g name )
    ( ll_map_set . g id ( string_data key ) k )
    ( vec_push [String] . g name ( string_clone key ) )
    ( vec_push [b] . g defined F )
    ( vec_push [( Vec i )] . g out ( vec_new [i] ) )
    ( vec_push [i] . g mark -1 )
    ^ k
}

@ __tv_lg_edge inout TvLg g i from i to → v {
    ? != ( vec_at [i] . g mark to ) from {
        ( vec_set [i] . g mark to from )
        ( vec_push [i] ( vec_at [( Vec i )] . g out from ) to )
    } {}
}

@ __tv_addr_taken s ll_text ( HashMap String i ) fn_idx inout TvLg g → ( Vec String ) {
    : ( Slice u ) t ( slice_of_str ll_text )
    : i n ( slice_len [u] t )
    // the functions the module defines first, by their LLVM names (a name
    // that is none of them, a global's or a declaration's, gets no key)
    : ( HashMap String i ) raw ( map_new [String i] )
    : ( Slice u ) nl ( slice_of_str `\n` )
    : ( Slice u ) at_sign ( slice_of_str `@` )
    // (from one such line to the next: the rest is not looked at)
    : ( Slice u ) nl_def ( slice_of_str `\ndefine ` )
    : ~ i a ? ( ll_at t 0 `define ` ) 0 + ( nc_next t 0 n nl_def ) 1
    ~ < a n {
        : i z ( nc_next t a n nl )
        ? ( ll_at t a `define ` ) {
            : ~ i k a
            ~ & < k z != ( slice_byte t k ) 64 { = k + k 1 }
            : ~ i e + k 1
            ~ & < e z ( ll_is_id_ch ( slice_byte t e ) ) { = e + e 1 }
            ? > e + k 1 {
                : String nm ( ll_cut t + k 1 - e + k 1 )
                : String fk ( __tv_fn_key nm fn_idx )
                : i kid ( __tv_lg_id g fk )
                ( vec_set [b] . g defined kid T )
                ( ll_map_set raw ( string_data nm ) kid )
                // a core function's body under another LLVM name: a clone
                ? & ( ll_map_has fn_idx ( string_data fk ) ) == 0 ( nurl_str_eq ( string_data ( tv_ll_name ( string_data fk ) ) ) ( string_data nm ) ) {
                    ( vec_push [String] . g clone_raw ( string_clone nm ) )
                    ( vec_push [i] . g clone_id kid )
                } {}
            } {}
        } {}
        = a + ( nc_next t z n nl_def ) 1
    }
    : ( Vec i ) refs ( vec_new [i] )
    : ( Vec b ) in_refs ( vec_new [b] )
    : ~ i ii 0
    ~ < ii ( vec_len [String] . g name ) { ( vec_push [b] in_refs F ) = ii + ii 1 }
    : ( Vec i ) line_refs ( vec_new [i] )
    : ~ i cur_i -1
    = a 0
    // (from one line with an `@` to the next, a body's end on the way seen)
    : ( Slice u ) nl_end ( slice_of_str `\n}` )
    : ~ i n_end ? ( ll_at t 0 `}` ) 0 ( nc_next t 0 n nl_end )
    ~ < a n {
        : ~ i ls ( nc_next t a n at_sign )
        ? >= ls n { break } {}
        ~ && > ls a != ( slice_byte t - ls 1 ) 10 { = ls - ls 1 }
        ? < n_end ls { = cur_i -1 = n_end ( nc_next t - ls 1 n nl_end ) } {}
        = a ls
        : i z ( nc_next t a n nl )
        : b is_def ( ll_at t a `define ` )
        : b is_decl ( ll_at t a `declare ` )
        : ~ b first T
        : ~ b have_callee F
        : ~ b callee_core F
        ( vec_clear [i] line_refs )
        : ~ i k a
        ~ & < k z ! is_decl {
            ? != ( slice_byte t k ) 64 { = k ( nc_next t k z at_sign ) } {
                : ~ i e + k 1
                ~ & < e z ( ll_is_id_ch ( slice_byte t e ) ) { = e + e 1 }
                // `@name(`: a call's callee, or a definition
                : b called & < e z == ( slice_byte t e ) 40
                ? > e + k 1 {
                    : String nm ( ll_cut t + k 1 - e + k 1 )
                    : i kid ( ll_map_get raw ( string_data nm ) )
                    ? & is_def first {
                        = cur_i kid
                    } {
                        ? called {
                            ? & ! have_callee >= cur_i 0 {
                                = have_callee T
                                // (a core function is one the module defines)
                                = callee_core & >= kid 0 ( ll_map_has fn_idx ( string_data ( vec_at [String] . g name ? >= kid 0 kid 0 ) ) )
                            } {}
                            ? & >= cur_i 0 >= kid 0 { ( __tv_lg_edge g cur_i kid ) } {}
                            // (the runtime's copy or release of an environment, which runs
                            // the module's methods: no function of the module's, but reached)
                            ? && >= cur_i 0 < kid 0 {
                                : s cn ( string_data nm )
                                ? || ( __tv_env_copies cn ) ( __tv_env_copied_in cn ) { ( __tv_lg_edge g cur_i ( __tv_lg_id g ( string_from `nurl_closure_clone` ) ) ) } {}
                                ? || ( __tv_env_drops cn ) ( __tv_env_dropped_in cn ) { ( __tv_lg_edge g cur_i ( __tv_lg_id g ( string_from `nurl_closure_drop` ) ) ) } {}
                            } {}
                        } {
                            ? >= kid 0 {
                                ? ! ( vec_at [b] in_refs kid ) {
                                    ( vec_set [b] in_refs kid T )
                                    ( vec_push [i] refs kid )
                                } {}
                                ( vec_push [i] line_refs kid )
                            } {}
                        }
                    }
                    = first F
                } {}
                = k e
            }
        }
        // an address a call hands to a callee outside the core IR (or to
        // no direct callee): that code may run it
        ? & & >= cur_i 0 > ( vec_len [i] line_refs ) 0 ! is_def {
            ? | ! have_callee ! callee_core {
                ? ( __tv_win_call t a z ) {
                    : i nlr ( vec_len [i] line_refs )
                    : ~ i lr 0
                    ~ < lr nlr { ( __tv_lg_edge g cur_i ( vec_at [i] line_refs lr ) ) = lr + lr 1 }
                } {}
            } {}
        } {}
        ? ( ll_at t a `}` ) { = cur_i -1 } {}
        = a + z 1
    }
    : ( Vec String ) out ( vec_new [String] )
    : i nrf ( vec_len [i] refs )
    : ~ i ri 0
    ~ < ri nrf { ( vec_push [String] out ( string_clone ( vec_at [String] . g name ( vec_at [i] refs ri ) ) ) ) = ri + ri 1 }
    ^ out
}

// The index of the last `.` in `x`, or -1.
@ __tv_last_dot String x → i {
    : ( Slice u ) t ( slice_of_str ( string_data x ) )
    : ~ i k - ( slice_len [u] t ) 1
    ~ >= k 0 { ? == ( slice_byte t k ) 46 { ^ k } {} = k - k 1 }
    ^ -1
}

// A coarse function-type key (AGORA-1057): the arity, and each parameter
// and the result as its kind, read the same however attributes, linkage or
// a calling convention are spelled around it (`fastcc void`, `noundef i64`,
// `i64 noundef`, `ptr nocapture`): `p` a pointer, `a` an aggregate (`%T`,
// `{ … }`, `[ … ]`, `< … >`), else its scalar word (`void`, `i64`, `double`).
// Equal LLVM types give equal keys, so an indirect call reaches every
// function whose key is its own: a superset of the functions it can reach.
// A part that is none of these is `?`, and then the key is `?`: any.
@ __tv_ty_part s ty → String {
    : String t ( string_trim ( string_from ty ) )
    ? == 0 ( string_len t ) { ^ ( string_from `?` ) } {}
    // the type's outer level: what stands outside every `{ }`, `[ ]`, `< >`
    // and `( )` (an attribute's argument), one word per space or comma
    : ( Slice u ) tt ( slice_of_str ( string_data t ) )
    : i n ( slice_len [u] tt )
    : String top ( string_new )
    : ~ b nested F
    : ~ i depth 0
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte tt k )
        ? | | == c 123 == c 91 | == c 60 == c 40 {
            ? & == depth 0 != c 40 { = nested T } {}
            = depth + depth 1
        } {
            ? | | == c 125 == c 93 | == c 62 == c 41 {
                = depth - depth 1
                ? == depth 0 { ( string_push_char top 32 ) } {}
            } {
                ? == depth 0 {
                    ( string_push_char top ? | == c 44 | == c 9 == c 10 32 c )
                } {}
            }
        }
        = k + k 1
    }
    // a pointer: a `*` outside the brackets (`%T*`, `{ … }*`, `[4 x i8]*`)
    // or the word `ptr`
    ? ( string_contains top `*` ) { ^ ( string_from `p` ) } {}
    : ( Vec String ) ws ( string_split top ` ` )
    : i nw ( vec_len [String] ws )
    = k 0
    ~ < k nw {
        : s w ( string_data ( vec_at [String] ws k ) )
        ? != 0 ( nurl_str_eq w `ptr` ) { ^ ( string_from `p` ) } {}
        = k + k 1
    }
    // an aggregate: a bracketed type, or a named `%T`
    ? | nested ( string_contains top `%` ) { ^ ( string_from `a` ) } {}
    = k 0
    ~ < k nw {
        : s w ( string_data ( vec_at [String] ws k ) )
        : ( Slice u ) wt ( slice_of_str w )
        : i wn ( slice_len [u] wt )
        // `iN`
        ? & & > wn 1 == ( slice_byte wt 0 ) 105 ( ll_is_digit ( slice_byte wt 1 ) ) {
            : ~ i j 1
            ~ & < j wn ( ll_is_digit ( slice_byte wt j ) ) { = j + j 1 }
            ? == j wn { ^ ( string_from w ) } {}
        } {}
        ? | | | != 0 ( nurl_str_eq w `void` ) != 0 ( nurl_str_eq w `float` ) != 0 ( nurl_str_eq w `double` ) | | != 0 ( nurl_str_eq w `half` ) != 0 ( nurl_str_eq w `bfloat` ) | != 0 ( nurl_str_eq w `fp128` ) != 0 ( nurl_str_eq w `x86_fp80` ) {
            ^ ( string_from w )
        } {}
        = k + k 1
    }
    ^ ( string_from `?` )
}

@ __tv_sig_key s ret ( Vec String ) tys → String {
    : String o ( string_new )
    ( string_push_int o ( vec_len [String] tys ) )
    ( string_push_char o 124 )
    : String rp ( __tv_ty_part ret )
    ? != 0 ( nurl_str_eq ( string_data rp ) `?` ) { ^ ( string_from `?` ) } {}
    ( string_push_str o ( string_data rp ) )
    : i n ( vec_len [String] tys )
    : ~ i k 0
    ~ < k n {
        : String tp ( __tv_ty_part ( string_data ( vec_at [String] tys k ) ) )
        ? != 0 ( nurl_str_eq ( string_data tp ) `?` ) { ^ ( string_from `?` ) } {}
        ( string_push_char o 124 )
        ( string_push_str o ( string_data tp ) )
        = k + k 1
    }
    ^ o
}

// Is there a register followed at once by `(` in bytes [a, z) of `t`?
@ __tv_win_reg_call ( Slice u ) t i a i z → b {
    : ~ i k a
    ~ < k z {
        ? == ( slice_byte t k ) 40 {
            : ~ i j - k 1
            ~ & >= j a ( ll_is_id_ch ( slice_byte t j ) ) { = j - j 1 }
            ? & & >= j a < j - k 1 == ( slice_byte t j ) 37 { ^ T } {}
        } {}
        = k + k 1
    }
    ^ F
}

// A callee, as the call names it (`@name`), that never starts a panic:
// the runtime's own, drop-if helpers, intrinsics.  (Not a clone-if
// helper: it runs the type's clone, whose hook may be the program's own
// and panic.  It is read by what it calls, tv_ctx_load_may_panic.)
@ _tv_nopanic_callee s callee → b {
    ? != 0 ( nurl_str_starts callee `@nurl_` ) { ^ ( _tv_nopanic_runtime callee ) } {}
    ^ | != 0 ( nurl_str_starts callee `@llvm.` ) != 0 ( nurl_str_starts callee `@__dropif` )
}

// Is `w` one of `words`, which one space parts?
@ _tv_is_word s words s w → b {
    : ( Slice u ) t ( slice_of_str words )
    : i n ( slice_len [u] t )
    : i m ( nurl_str_len w )
    : ~ i a 0
    ~ < a n {
        : ~ i e a
        ~ & < e n != ( slice_byte t e ) 32 { = e + e 1 }
        ? & == - e a m ( ll_at t a w ) { ^ T } {}
        = a + e 1
    }
    ^ F
}

// The runtime functions that never start a panic: the journal's, the Vec
// control block's and the raw releases. By their whole names: a module may
// declare or define a function of its own whose literal name begins like
// one of them, and what that one does its summary says.
@ _tv_nopanic_runtime s callee → b {
    ^ | | ( _tv_is_word `@nurl_journal_push @nurl_journal_push_drop @nurl_journal_push_drop2 @nurl_journal_push_slice` callee )
    ( _tv_is_word `@nurl_journal_forget @nurl_journal_forget_slot @nurl_journal_disown` callee )
    ( _tv_is_word `@nurl_vctl_get @nurl_vctl_data @nurl_vctl_set @nurl_free @nurl_free_nonnull @nurl_block_free` callee )
}

// A raw release: nurl_free, or nurl_block_free, which differs in what the
// optimiser may do with the block's last contents and in nothing here.
@ _tv_raw_release s callee → b { ^ ( _tv_is_word `@nurl_free @nurl_free_nonnull @nurl_block_free` callee ) }

// For a helper's body (the callee is bytes [q, e) of `t`, its `@` first): a
// runtime callee that never starts a panic. Not the drop-if and clone-if
// wrappers: they run a destructor or a clone that may (review of
// github#2534). The module defines them, so the fixpoint reads them by what
// they call.
@ __tv_nopanic_callee_w ( Slice u ) t i q i e → b {
    ? ( ll_at t q `@llvm.` ) { ^ T } {}
    ? ! ( ll_at t q `@nurl_` ) { ^ F } {}
    : String name ( ll_cut t q - e q )
    ^ ( _tv_nopanic_runtime ( string_data name ) )
}

// Is there a call in bytes [a, z) of `t`: the word `call` or `invoke`, as
// the call parser reads it (no identifier character on either side, so a
// tab after it counts, and `recall` does not)?
@ __tv_win_call ( Slice u ) t i a i z → b {
    : ~ i k a
    ~ < k z {
        : i c ( slice_byte t k )
        ? | == c 99 == c 105 {
            : i m ? == c 99 4 6
            ? & <= + k m z ( ll_at t k ? == c 99 `call` `invoke` ) {
                : b pre_ok | == k a ! ( ll_is_id_ch ( slice_byte t - k 1 ) )
                : b post_ok | == + k m z ! ( ll_is_id_ch ( slice_byte t + k m ) )
                ? & pre_ok post_ok { ^ T } {}
            } {}
        } {}
        = k + k 1
    }
    ^ F
}

// Does `pat` occur in bytes [a, z) of `t`?
@ __tv_win_has ( Slice u ) t i a i z s pat → b {
    : ( Slice u ) p ( slice_of_str pat )
    : i m ( slice_len [u] p )
    : i c0 ( slice_byte p 0 )
    : ~ i k a
    ~ <= + k m z {
        ? & == ( slice_byte t k ) c0 ( ll_at t k pat ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// The result type of a `define` line: what stands between `define` and `@`,
// past the linkage and attribute words.
@ __tv_define_ret s line → String {
    : ( Slice u ) t ( slice_of_str line )
    : i n ( slice_len [u] t )
    : ~ i at 7
    ~ & < at n != ( slice_byte t at ) 64 { = at + at 1 }
    : String mid ( ll_trim_window t 7 at )
    ^ ( __tv_ret_words ( string_data mid ) )
}

// A result type's text with the linkage, visibility, calling-convention
// and attribute words that may stand before it dropped: a call's and a
// definition's read the same (AGORA-1057 review: `call fastcc void %fp()`).
@ __tv_ret_words s mid → String {
    : ( Vec String ) ws ( string_split ( string_from mid ) ` ` )
    : String o ( string_new )
    : i nw ( vec_len [String] ws )
    : ~ b lead T
    : ~ i k 0
    ~ < k nw {
        : s w ( string_data ( vec_at [String] ws k ) )
        : b attr | | | != 0 ( nurl_str_eq w `linkonce_odr` ) != 0 ( nurl_str_eq w `internal` ) | != 0 ( nurl_str_eq w `private` ) != 0 ( nurl_str_eq w `weak` )
        | | != 0 ( nurl_str_eq w `weak_odr` ) != 0 ( nurl_str_eq w `dso_local` ) | != 0 ( nurl_str_eq w `hidden` ) | != 0 ( nurl_str_eq w `fastcc` ) | != 0 ( nurl_str_eq w `noundef` ) == 0 ( nurl_str_len w )
        ? ! & lead attr {
            = lead F
            ? > ( string_len o ) 0 { ( string_push_char o 32 ) } {}
            ( string_push_str o w )
        } {}
        = k + k 1
    }
    ^ o
}

// For each core function, by LLVM text: the type keys of its indirect calls
// (`ind_keys`, joined with `;`, and `?` for a call whose type is not read)
// and of its own type (`own_key`).
@ __tv_fn_keys s ll_text ( HashMap String i ) fn_idx ( HashMap String i ) gid ( Vec String ) own_keys ( Vec String ) ind_keys ( HashMap String i ) nocall ( HashMap String i ) hdep_ix ( Vec ( Vec String ) ) hdeps ( HashMap String i ) kf ( HashMap String i ) mp → v {
    : ( Slice u ) t ( slice_of_str ll_text )
    : i n ( slice_len [u] t )
    : ( Slice u ) nl ( slice_of_str `\n` )
    // (where the text next says `call` or `invoke`: most lines say neither)
    : ( Slice u ) w_call ( slice_of_str `call` )
    : ( Slice u ) w_inv ( slice_of_str `invoke` )
    : ~ i n_call -1
    : ~ i n_inv -1
    : ~ i a 0
    : ~ String cur ( string_new )
    : ~ String acc ( string_new )
    // a module function the core IR does not have (a helper nurlc emits):
    // with no call in its body it cannot start a panic
    : ~ String helper ( string_new )
    : ~ b helper_calls F
    // (AGORA-1106) one whose every call is a direct call: the functions it
    // calls, so it cannot start a panic where none of them can; one with
    // an indirect call (or a call not read) can
    : ~ b helper_ind F
    : ~ ( Vec String ) helper_cal ( vec_new [String] )
    // (the same for any function the module defines that the core IR does
    // not have: drop glue `__nurl_fn.drop__T` too)
    : ~ String dep_fn ( string_new )
    // (from one line that is read to the next)
    : ( Slice u ) nl_def ( slice_of_str `\ndefine ` )
    : ( Slice u ) nl_end ( slice_of_str `\n}` )
    : ~ i n_def -1
    : ~ i n_end -1
    ~ < a n {
        ? > a 0 {
            : i a1 - a 1
            ? < n_call a { = n_call ( nc_next t a n w_call ) } {}
            ? < n_inv a { = n_inv ( nc_next t a n w_inv ) } {}
            ? < n_def a1 { = n_def ( nc_next t a1 n nl_def ) } {}
            ? < n_end a1 { = n_end ( nc_next t a1 n nl_end ) } {}
            : i c ? < n_call n_inv n_call n_inv
            : i d + ? < n_def n_end n_def n_end 1
            : ~ i ls ? < c d c d
            ? >= ls n { break } {}
            ~ && > ls a != ( slice_byte t - ls 1 ) 10 { = ls - ls 1 }
            = a ls
        } {}
        : i z ( nc_next t a n nl )
        // only a `define`, a `}`, or a line with a call is read
        : b is_def ( ll_at t a `define ` )
        : b is_end & < a n == ( slice_byte t a ) 125
        ? < n_call a { = n_call ( nc_next t a n w_call ) } {}
        ? < n_inv a { = n_inv ( nc_next t a n w_inv ) } {}
        : b has_call && && ! is_def | < n_call z < n_inv z ( __tv_win_call t a z )
        // an indirect call names a register as its callee: `%x(` (a type
        // is never followed by `(` with no space); only such a line is parsed
        : b ind_call & has_call ( __tv_win_reg_call t a z )
        : String l ( string_new )
        : b hcall & has_call > ( string_len dep_fn ) 0
        ? | | is_def is_end ind_call { ( string_push_window l t a - z a ) } {}
        : i la a
        = a + z 1
        ? is_def {
            : ( Vec String ) ps ( vec_new [String] )
            : ( Vec String ) pts ( vec_new [String] )
            : ~ b ur F
            : String nm ( ll_parse_define ( string_data l ) ps pts ur )
            : String core ( __tv_fn_key nm fn_idx )
            = acc ( string_new )
            = helper ( string_new )
            = helper_calls F
            = helper_ind F
            = helper_cal ( vec_new [String] )
            = dep_fn ( string_new )
            ? ! ( ll_map_has fn_idx ( string_data core ) ) { = dep_fn ( string_clone nm ) } {}
            ? & ! ( ll_map_has fn_idx ( string_data core ) ) ! ( string_starts_with nm `__nurl_fn.` ) { = helper ( string_clone nm ) } {}
            // every function the module defines, a helper too (its address
            // may be taken, and it may call through a pointer)
            = cur ( string_clone core )
            // (by the function's id in the call graph; a clone's is its function's)
            : i oid ( ll_map_get gid ( string_data core ) )
            ? >= oid 0 {
                ? == 0 ( string_len ( vec_at [String] own_keys oid ) ) {
                    // (a variadic one takes any number of arguments: any key)
                    ( vec_set [String] own_keys oid ? | ur ( string_contains l `...` ) ( string_from `?` ) ( __tv_sig_key ( string_data ( __tv_define_ret ( string_data l ) ) ) pts ) )
                } {}
            } {}
        } {
            ? & > ( string_len helper ) 0 ( string_starts_with l `}` ) {
                ? ! helper_calls { ( ll_map_set nocall ( string_data helper ) 1 ) } {}
                = helper ( string_new )
            } {}
            ? & > ( string_len dep_fn ) 0 ( string_starts_with l `}` ) {
                ? ! helper_ind {
                    ? == 0 ( vec_len [String] helper_cal ) {
                        // (every call settled, none that may panic: known now)
                        ( ll_map_set kf ( string_data dep_fn ) 1 )
                    } {
                        ( ll_map_set hdep_ix ( string_data dep_fn ) ( vec_len [( Vec String )] hdeps ) )
                        ( vec_push [( Vec String )] hdeps helper_cal )
                        = helper_cal ( vec_new [String] )
                    }
                } { = helper_cal ( vec_new [String] ) }
                = dep_fn ( string_new )
            } {}
            ? & > ( string_len helper ) 0 has_call { = helper_calls T } {}
            ? hcall {
                // (the callee read off the line: the first `@` to its `(`)
                ? ind_call { = helper_ind T } {
                    : ~ i q la
                    ~ & < q z != ( slice_byte t q ) 64 { = q + q 1 }
                    : ~ i e + q 1
                    ~ & < e z != ( slice_byte t e ) 40 { = e + e 1 }
                    ? | >= q z >= e z { = helper_ind T } {
                        : ~ String cn ( ll_cut t + q 1 - e + q 1 )
                        // (`nurl_vec_drop` with no element dropper frees the
                        // buffer and the control block, and calls nothing
                        // else: runtime_core.c)
                        // (a callee settled already is not kept: one that
                        // cannot start a panic is dropped, one that may
                        // settles the function; only the undecided wait for
                        // the fixpoint)
                        // (the second argument itself: the first ends at the
                        // first `,` after `(`, with no nested `(` before it, and
                        // `ptr null` or `i8* null` follows up to the next `,`;
                        // nothing else on the line counts, review of
                        // github#2534)
                        : ~ i c1 + e 1
                        ~ & & < c1 z != ( slice_byte t c1 ) 44 != ( slice_byte t c1 ) 40 { = c1 + c1 1 }
                        : b vd_arg & & < c1 z == ( slice_byte t c1 ) 44 | ( ll_at t c1 `, ptr null,` ) ( ll_at t c1 `, i8* null,` )
                        // (`nurl_vec_clone` with no element cloner the same: it
                        // allocates and copies, and an allocation that fails
                        // ends the process, `nurl__oom`'s abort, with no
                        // unwinding: AGORA-1109)
                        : b vd_plain & | | ( nc_is cn `nurl_vec_drop` ) ( nc_is cn `nurl_vec_drop_dtor` ) ( nc_is cn `nurl_vec_clone` ) vd_arg
                        : b np_rt & ( ll_at t q `@` ) ( __tv_nopanic_callee_w t q e )
                        // (`nurl_vec_drop_dtor` is `nurl_vec_drop` with the same
                        // arguments, runtime_core.c.) (With a direct element
                        // dropper or cloner, `@F`: the
                        // runtime calls F on each element and nothing else
                        // that may panic, so the call is F's, read to the
                        // fixpoint like any callee: AGORA-1110 coverage, the
                        // drop of a Vec of Strings is no panic point)
                        : ~ String elf ( string_new )
                        ? & & | | | ( nc_is cn `nurl_vec_drop` ) ( nc_is cn `nurl_vec_drop_dtor` ) ( nc_is cn `nurl_vec_clone` ) ( nc_is cn `nurl_vec_clone_held` ) < c1 z == ( slice_byte t c1 ) 44 {
                            : ~ i a2 -1
                            ? ( ll_at t c1 `, ptr @` ) { = a2 + c1 7 } { ? ( ll_at t c1 `, i8* @` ) { = a2 + c1 8 } {} }
                            ? >= a2 0 {
                                : ~ i a3 a2
                                ~ & & < a3 z != ( slice_byte t a3 ) 44 != ( slice_byte t a3 ) 41 { = a3 + a3 1 }
                                ? & < a3 z > a3 a2 { ( string_push_window elf t a2 - a3 a2 ) } {}
                            } {}
                        } {}
                        // (…and an owned slice's release its third argument)
                        ? && ( nc_is cn `nurl_slice_drop_dtor` ) < c1 z {
                            : i a2 ( slice_find_bytes t c1 ( slice_of_str `, ptr @` ) )
                            : i ae ( slice_find_bytes t c1 ( slice_of_str `)` ) )
                            ? && >= a2 0 < a2 ? < ae 0 z ae {
                                : ~ i a3 + a2 7
                                ~ & & < a3 z != ( slice_byte t a3 ) 44 != ( slice_byte t a3 ) 41 { = a3 + a3 1 }
                                ? > a3 + a2 7 { ( string_push_window elf t + a2 7 - a3 + a2 7 ) } {}
                            } {}
                        } {}
                        ? ! | vd_plain np_rt {
                            : String dep ? > ( string_len elf ) 0 ( string_clone elf ) ( string_clone cn )
                            ? ( ll_map_has mp ( string_data dep ) ) { = helper_ind T } {
                                ? ! ( ll_map_has kf ( string_data dep ) ) { ( vec_push [String] helper_cal dep ) } {}
                            }
                        } {}
                    }
                }
            } {}
            ? & > ( string_len cur ) 0 is_end {
                // (a dispatch clone's calls join its function's)
                : i pi ( ll_map_get gid ( string_data cur ) )
                ? & >= pi 0 > ( string_len acc ) 0 {
                    : ~ String joined ( string_clone ( vec_at [String] ind_keys pi ) )
                    ? > ( string_len joined ) 0 { ( string_push_char joined 59 ) } {}
                    ( string_push_str joined ( string_data acc ) )
                    ( vec_set [String] ind_keys pi joined )
                } {}
                = cur ( string_new )
                = acc ( string_new )
            } {
                ? & > ( string_len cur ) 0 ind_call {
                    : LlCall c ( ll_parse_call ( string_data l ) )
                    // a line ll_parse_call does not read (an indirect `invoke`):
                    // its type is not read, so any address-taken function
                    ? ! . c is_call {
                        ? > ( string_len acc ) 0 { ( string_push_char acc 59 ) } {}
                        ( string_push_char acc 63 )
                    } {}
                    ? & . c is_call ! & . c has_callee ( string_starts_with . c callee `@` ) {
                        // an indirect call: its type, read off the call
                        : ~ String key ( string_from `?` )
                        ? & . c has_callee . c has_args {
                            : i ci ( nurl_str_find ( string_data l ) `call ` )
                            : i fi ( nurl_str_find ( string_data l ) ( string_data . c callee ) )
                            ? & >= ci 0 > fi + ci 5 {
                                : String ret ( string_substr l + ci 5 - fi + ci 5 )
                                : ( Vec String ) tys ( vec_new [String] )
                                : i na ( vec_len [String] . c raw_args )
                                : ~ i ai 0
                                ~ < ai na {
                                    : String ra ( string_trim ( vec_at [String] . c raw_args ai ) )
                                    : String lw ( ll_last_word ( string_data ra ) )
                                    ( vec_push [String] tys ( string_substr ra 0 - ( string_len ra ) ( string_len lw ) ) )
                                    = ai + ai 1
                                }
                                = key ( __tv_sig_key ( string_data ( string_trim ret ) ) tys )
                            } {}
                        } {}
                        ? > ( string_len acc ) 0 { ( string_push_char acc 59 ) } {}
                        ( string_push_str acc ( string_data key ) )
                    } {}
                } {}
            }
        }
    }
}

// D0b/D0d: pure NURL port of tools/ncore/tvir.py — computes never-moved
// bindings, one-arm moves, and never-moved call temporaries from `core_text`
// and `--g` LLVM IR `g_ll_text`, populating `ctx` (and optionally returning
// the text format for CLI `--print-protect`).
@ tv_ctx_load_protect_ir TvCtx ctx s core_text s g_ll_text → String {
    : CoreIR ir ?? ( core_read core_text ) {
        T x → x
        F _ → { ^ ( string_new ) }
    }
    : ( Vec LlDbgSlot ) dslots ( ll_dbg_slots g_ll_text )
    // (each slot under the function it is of: a `.ctl` body's or a simd
    // tier's bindings are the function's, and protected in each of its
    // definitions, tv_def_of)
    : ( Vec String ) dfns ( vec_new [String] )
    : i ndf ( vec_len [LlDbgSlot] dslots )
    : ~ i dfi 0
    ~ < dfi ndf {
        ( vec_push [String] dfns ( tv_def_of ( string_data . ( vec_at [LlDbgSlot] dslots dfi ) fn_name ) ) )
        = dfi + dfi 1
    }
    // Build dropping types set
    : ( HashMap String i ) drops ( map_new [String i] )
    : i nt ( vec_len [CoreTy] . ir tys )
    : ~ i ti 0
    ~ < ti nt {
        : CoreTy ct ( vec_at [CoreTy] . ir tys ti )
        ? ( string_starts_with . ct drops `1` ) {
            ( ll_map_set drops ( string_data . ct name ) 1 )
        } {}
        = ti + ti 1
    }
    // Build core-name sinks map (including `mem_forget` -> {0})
    : ( HashMap String i ) csink_of ( map_new [String i] )
    : ( Vec ( Vec i ) ) csink_idxs ( vec_new [( Vec i )] )
    : ( Vec i ) mf_idx ( vec_new [i] )
    ( vec_push [i] mf_idx 0 )
    ( ll_map_set csink_of `mem_forget` 0 )
    ( vec_push [( Vec i )] csink_idxs mf_idx )
    : i nsm ( vec_len [CoreSum] . ir sums )
    : ~ i si 0
    ~ < si nsm {
        : CoreSum sm ( vec_at [CoreSum] . ir sums si )
        : i nk ( vec_len [String] . sm keys )
        : ~ i existing ( ll_map_get csink_of ( string_data . sm name ) )
        : ( Vec i ) idxs ( vec_new [i] )
        ? >= existing 0 {
            : ( Vec i ) prev ( vec_at [( Vec i )] csink_idxs existing )
            : i np ( vec_len [i] prev )
            : ~ i pi 0
            ~ < pi np { ( vec_push [i] idxs ( vec_at [i] prev pi ) ) = pi + pi 1 }
        } {}
        : ~ i ki 0
        ~ < ki nk {
            : s ky ( string_data ( vec_at [String] . sm keys ki ) )
            ? | != 0 ( nurl_str_eq ky `sink` ) != 0 ( nurl_str_eq ky `keeps` ) {
                : ( Vec String ) ws ( string_split ( vec_at [String] . sm vals ki ) ` ` )
                : i nw ( vec_len [String] ws )
                : ~ i wi 0
                ~ < wi nw {
                    : i idx ( _tv_parse_uint ( string_data ( vec_at [String] ws wi ) ) )
                    ? & >= idx 0 ! ( tv_vec_has_i idxs idx ) { ( vec_push [i] idxs idx ) } {}
                    = wi + wi 1
                }
            } {}
            = ki + ki 1
        }
        ? > ( vec_len [i] idxs ) 0 {
            ( ll_map_set csink_of ( string_data . sm name ) ( vec_len [( Vec i )] csink_idxs ) )
            ( vec_push [( Vec i )] csink_idxs idxs )
        } {}
        = si + si 1
    }
    : String out_txt ( string_new )
    : i nf ( vec_len [CoreFn] . ir fns )
    : ~ i fi 0
    ~ < fi nf {
        : CoreFn fn ( vec_at [CoreFn] . ir fns fi )
        : String lln ( tv_ll_name ( string_data . fn name ) )
        : ( HashMap String i ) moved ( map_new [String i] )
        // Track outermost `if` arm for each moved variable:
        // state: 0 = not moved, >0 = moved in single top-if `(if_idx * 2 + is_else)` encoded as `+1`,
        // -1 = moved outside any `if` or in multiple distinct top-if arms
        : ( HashMap String i ) where_top ( map_new [String i] )
        // Stack: kind (0 = other, 1 = if), if_num, is_else (0/1)
        : ( Vec i ) st_kind ( vec_new [i] )
        : ( Vec i ) st_num ( vec_new [i] )
        : ( Vec i ) st_arm ( vec_new [i] )
        : ~ i nif 0
        : ( HashMap String i ) call_cnt ( map_new [String i] )
        : ( Vec i ) temp_vid ( vec_new [i] )
        : ( Vec String ) temp_cal ( vec_new [String] )
        : ( Vec i ) temp_k ( vec_new [i] )
        : i nlines - ( vec_len [i] . fn wstart ) 1
        : ~ i li 0
        ~ < li nlines {
            : i wa ( vec_at [i] . fn wstart li )
            : i wz ( vec_at [i] . fn wstart + li 1 )
            : i nw - wz wa
            ? > nw 0 {
                : s w0 ( string_data ( vec_at [String] . fn words wa ) )
                ? != 0 ( nurl_str_eq w0 `if` ) {
                    = nif + nif 1
                    ( vec_push [i] st_kind 1 )
                    ( vec_push [i] st_num nif )
                    ( vec_push [i] st_arm 0 )
                } {
                    ? != 0 ( nurl_str_eq w0 `else` ) {
                        : i sn ( vec_len [i] st_kind )
                        ? & > sn 0 == ( vec_at [i] st_kind - sn 1 ) 1 {
                            ( vec_set [i] st_arm - sn 1 1 )
                        } {}
                    } {
                        ? | != 0 ( nurl_str_eq w0 `scope` ) != 0 ( nurl_str_eq w0 `loop` ) {
                            ( vec_push [i] st_kind 0 )
                            ( vec_push [i] st_num 0 )
                            ( vec_push [i] st_arm 0 )
                        } {
                            ? != 0 ( nurl_str_eq w0 `end` ) {
                                ? > ( vec_len [i] st_kind ) 0 {
                                    : ?i _p1 ( vec_pop [i] st_kind )
                                    : ?i _p2 ( vec_pop [i] st_num )
                                    : ?i _p3 ( vec_pop [i] st_arm )
                                } {}
                            } {}
                        }
                    }
                }
                // Outermost `if` on stack (if any)
                : ~ i top_code -1
                : i sn ( vec_len [i] st_kind )
                : ~ i sk 0
                ~ & < sk sn < top_code 0 {
                    ? == ( vec_at [i] st_kind sk ) 1 {
                        = top_code + * ( vec_at [i] st_num sk ) 2 ( vec_at [i] st_arm sk )
                    } {}
                    = sk + sk 1
                }
                // Check if dest is void (`let`/`assign`)
                : ~ b dvoid F
                ? & > nw 1 | != 0 ( nurl_str_eq w0 `let` ) != 0 ( nurl_str_eq w0 `assign` ) {
                    : String ds ( string_clone ( vec_at [String] . fn words + wa 1 ) )
                    : s dstr ( string_data ds )
                    : ~ i did -1
                    ? ( string_starts_with ds `v` ) {
                        = did ( _tv_parse_uint ( string_data ( string_substr ds 1 - ( string_len ds ) 1 ) ) )
                    } {
                        = did ( _tv_parse_uint dstr )
                    }
                    ? >= did 0 {
                        : i vi ( core_var fn did )
                        ? >= vi 0 {
                            ? ( nc_is . ( vec_at [CoreVar] . fn vars vi ) ty `void` ) { = dvoid T } {}
                        } {}
                    } {}
                } {}
                : ( Vec String ) lm ( vec_new [String] )
                : ~ b all_v F
                : ~ i wi 0
                ~ < wi nw {
                    : s tok ( string_data ( vec_at [String] . fn words + wa wi ) )
                    ? & != 0 ( nurl_str_eq tok `use` ) & ! dvoid < + wi 1 nw {
                        ( vec_push [String] lm ( __tv_strip_slash ( string_data ( vec_at [String] . fn words + wa + wi 1 ) ) ) )
                    } {}
                    ? & != 0 ( nurl_str_eq tok `ret` ) < + wi 1 nw {
                        ( vec_push [String] lm ( __tv_strip_slash ( string_data ( vec_at [String] . fn words + wa + wi 1 ) ) ) )
                    } {}
                    ? | | != 0 ( nurl_str_eq tok `agg` ) != 0 ( nurl_str_eq tok `closure` )
                    | != 0 ( nurl_str_eq tok `callind` ) != 0 ( nurl_str_eq tok `opaque` ) {
                        = all_v T
                    } {}
                    ? & != 0 ( nurl_str_eq tok `call` ) < + wi 1 nw {
                        : s cal ( string_data ( vec_at [String] . fn words + wa + wi 1 ) )
                        : i prev_c ( ll_map_get call_cnt cal )
                        : i next_c ? < prev_c 0 1 + prev_c 1
                        ( ll_map_set call_cnt cal next_c )
                        ? & & == wi 2 != 0 ( nurl_str_eq w0 `let` ) > nw 1 {
                            : i tv ( _tv_parse_uint ( string_data ( vec_at [String] . fn words + wa 1 ) ) )
                            ? >= tv 0 {
                                ( vec_push [i] temp_vid tv )
                                ( vec_push [String] temp_cal ( string_from cal ) )
                                ( vec_push [i] temp_k next_c )
                            } {}
                        } {}
                        : i csi ( ll_map_get csink_of cal )
                        ? & >= csi 0 < + wi 2 nw {
                            : ( Vec i ) sidxs ( vec_at [( Vec i )] csink_idxs csi )
                            : i ns ( vec_len [i] sidxs )
                            : ~ i j 0
                            ~ < j ns {
                                : i argi + + wi 3 ( vec_at [i] sidxs j )
                                ? < argi nw {
                                    ( vec_push [String] lm ( __tv_strip_slash ( string_data ( vec_at [String] . fn words + wa argi ) ) ) )
                                } {}
                                = j + j 1
                            }
                        } {}
                    } {}
                    = wi + wi 1
                }
                ? all_v {
                    = wi 0
                    ~ < wi nw {
                        : String op ( __tv_strip_slash ( string_data ( vec_at [String] . fn words + wa wi ) ) )
                        ? ( string_starts_with op `v` ) { ( vec_push [String] lm op ) } {}
                        = wi + wi 1
                    }
                } {}
                : i nlm ( vec_len [String] lm )
                : ~ i mi 0
                ~ < mi nlm {
                    : s mv ( string_data ( vec_at [String] lm mi ) )
                    ( ll_map_set moved mv 1 )
                    // where_top: absent (-1, ll_map_get's answer) = not moved yet;
                    // -2 = moved outside every `if`, or in two arms (no arm
                    // protection, kept by every later move); >= 1 = the one arm.
                    : i prev_w ( ll_map_get where_top mv )
                    ? != prev_w -2 {
                        ? < top_code 0 {
                            ( ll_map_set where_top mv -2 )
                        } {
                            ? == prev_w -1 {
                                ( ll_map_set where_top mv + top_code 1 )
                            } {
                                ? != prev_w + top_code 1 {
                                    ( ll_map_set where_top mv -2 )
                                } {}
                            }
                        }
                    } {}
                    = mi + mi 1
                }
            } {}
            = li + li 1
        }
        // Check variables of `fn`
        : i nvs ( vec_len [i] . fn vids )
        : ~ i vi 0
        ~ < vi nvs {
            : i vr ( vec_at [i] . fn vrec vi )
            : CoreVar cv ( vec_at [CoreVar] . fn vars vr )
            : String vk ( string_from `v` )
            ( string_push_int vk . cv id )
            ? & & == . cv kind 1 > ( string_len . cv name ) 0 ( ll_map_has drops ( string_data . cv ty ) ) {
                : b is_moved ( ll_map_has moved ( string_data vk ) )
                : i wtop ( ll_map_get where_top ( string_data vk ) )
                ? | ! is_moved > wtop 0 {
                    // Resolve slot from `dslots` for (lln, cv.name, cv.line)
                    : ( Vec String ) cand_slots ( vec_new [String] )
                    : ( Vec i ) cand_lines ( vec_new [i] )
                    : i nd ( vec_len [LlDbgSlot] dslots )
                    : ~ i di 0
                    ~ < di nd {
                        : LlDbgSlot ds ( vec_at [LlDbgSlot] dslots di )
                        ? & ( string_eq ( vec_at [String] dfns di ) lln ) ( string_eq . ds var_name . cv name ) {
                            // dedup (line, slot)
                            : ~ b dup F
                            : i nc ( vec_len [String] cand_slots )
                            : ~ i ci 0
                            ~ < ci nc {
                                ? & == ( vec_at [i] cand_lines ci ) . ds line ( string_eq ( vec_at [String] cand_slots ci ) . ds slot ) {
                                    = dup T
                                } {}
                                = ci + ci 1
                            }
                            ? ! dup {
                                ( vec_push [String] cand_slots ( string_clone . ds slot ) )
                                ( vec_push [i] cand_lines . ds line )
                            } {}
                        } {}
                        = di + di 1
                    }
                    // Count distinct lines; if > 1, narrow to line or line + 1
                    : ~ String resolved ( string_new )
                    : i nc ( vec_len [String] cand_slots )
                    ? == nc 1 {
                        = resolved ( string_clone ( vec_at [String] cand_slots 0 ) )
                    } {
                        ? > nc 1 {
                            : ( Vec String ) filt ( vec_new [String] )
                            : ~ i ci 0
                            ~ < ci nc {
                                : i cl ( vec_at [i] cand_lines ci )
                                ? | == cl . cv line == cl + . cv line 1 {
                                    ( vec_push [String] filt ( string_clone ( vec_at [String] cand_slots ci ) ) )
                                } {}
                                = ci + ci 1
                            }
                            ? == ( vec_len [String] filt ) 1 {
                                = resolved ( string_clone ( vec_at [String] filt 0 ) )
                            } {}
                        } {}
                    }
                    ? > ( string_len resolved ) 0 {
                        : String pk ( tv_pair_key ( string_data lln ) ( string_data resolved ) )
                        ? ! is_moved {
                            ( ll_map_set . ctx prot_of ( string_data pk ) ( vec_len [String] . ctx prot_names ) )
                            ( vec_push [String] . ctx prot_names ( string_clone . cv name ) )
                            ( string_push_str out_txt ( string_data lln ) )
                            ( string_push_char out_txt 32 )
                            ( string_push_str out_txt ( string_data resolved ) )
                            ( string_push_char out_txt 32 )
                            ( string_push_str out_txt ( string_data . cv name ) )
                            ( string_push_char out_txt 10 )
                        } {
                            : i code - wtop 1
                            : i ifn / code 2
                            : b is_t == % code 2 0
                            ( ll_map_set . ctx arm_of ( string_data pk ) ( vec_len [TvArmOnly] . ctx arm_list ) )
                            ( vec_push [TvArmOnly] . ctx arm_list @ TvArmOnly { ifn nif is_t ( string_clone . cv name ) } )
                            ( string_push_str out_txt ( string_data lln ) )
                            ( string_push_char out_txt 32 )
                            ( string_push_str out_txt ( string_data resolved ) )
                            ( string_push_char out_txt 32 )
                            ( string_push_str out_txt ( string_data . cv name ) )
                            ( string_push_str out_txt ` arm:` )
                            ( string_push_int out_txt ifn )
                            ( string_push_char out_txt 58 )
                            ( string_push_int out_txt nif )
                            ( string_push_char out_txt 58 )
                            ( string_push_str out_txt ? is_t `t` `e` )
                            ( string_push_char out_txt 10 )
                        }
                    } {}
                } {}
            } {}
            = vi + vi 1
        }
        // D0d: never-moved call temporaries
        : i ntm ( vec_len [i] temp_vid )
        : ~ i tm 0
        ~ < tm ntm {
            : i vid ( vec_at [i] temp_vid tm )
            : i vr ( core_var fn vid )
            ? >= vr 0 {
                : CoreVar cv ( vec_at [CoreVar] . fn vars vr )
                : String vk ( string_from `v` )
                ( string_push_int vk vid )
                ? & & & != . cv kind 1 == 0 ( string_len . cv name ) ( ll_map_has drops ( string_data . cv ty ) ) ! ( ll_map_has moved ( string_data vk ) ) {
                    : s cal ( string_data ( vec_at [String] temp_cal tm ) )
                    : i tot ( ll_map_get call_cnt cal )
                    : i ki ( vec_at [i] temp_k tm )
                    ( vec_push [TvProtTemp] . ctx prot_temps @ TvProtTemp {
                        ( string_clone lln )
                        ( string_from cal )
                        ki
                        tot
                        ( string_clone vk )
                    } )
                    ( string_push_str out_txt ( string_data lln ) )
                    ( string_push_str out_txt ` call:` )
                    ( string_push_str out_txt cal )
                    ( string_push_char out_txt 58 )
                    ( string_push_int out_txt ki )
                    ( string_push_char out_txt 58 )
                    ( string_push_int out_txt tot )
                    ( string_push_char out_txt 32 )
                    ( string_push_str out_txt ( string_data vk ) )
                    ( string_push_char out_txt 10 )
                } {}
            } {}
            = tm + tm 1
        }
        = fi + fi 1
    }
    ^ out_txt
}

// Parse a pre-computed `--protect FILE` into `ctx`.
@ tv_ctx_load_protect_file TvCtx ctx s prot_text → v {
    : ( Vec String ) ls ( nc_lines prot_text )
    : i nl ( vec_len [String] ls )
    : ~ i k 0
    ~ < k nl {
        : String l ( string_trim ( vec_at [String] ls k ) )
        ? > ( string_len l ) 0 {
            : ( Vec String ) ws ( string_split l ` ` )
            : i nw ( vec_len [String] ws )
            ? & == nw 3 ( string_starts_with ( vec_at [String] ws 1 ) `call:` ) {
                : ( Vec String ) ps ( string_split ( vec_at [String] ws 1 ) `:` )
                ? == ( vec_len [String] ps ) 4 {
                    : i ki ( _tv_parse_uint ( string_data ( vec_at [String] ps 2 ) ) )
                    : i ni ( _tv_parse_uint ( string_data ( vec_at [String] ps 3 ) ) )
                    ? & >= ki 0 >= ni 0 {
                        ( vec_push [TvProtTemp] . ctx prot_temps @ TvProtTemp {
                            ( string_clone ( vec_at [String] ws 0 ) )
                            ( string_clone ( vec_at [String] ps 1 ) )
                            ki
                            ni
                            ( string_clone ( vec_at [String] ws 2 ) )
                        } )
                    } {}
                } {}
            } {
                ? == nw 3 {
                    : String pk ( tv_pair_key ( string_data ( vec_at [String] ws 0 ) ) ( string_data ( vec_at [String] ws 1 ) ) )
                    ( ll_map_set . ctx prot_of ( string_data pk ) ( vec_len [String] . ctx prot_names ) )
                    ( vec_push [String] . ctx prot_names ( string_clone ( vec_at [String] ws 2 ) ) )
                } {
                    ? & == nw 4 ( string_starts_with ( vec_at [String] ws 3 ) `arm:` ) {
                        : ( Vec String ) ps ( string_split ( vec_at [String] ws 3 ) `:` )
                        ? == ( vec_len [String] ps ) 4 {
                            : i ii ( _tv_parse_uint ( string_data ( vec_at [String] ps 1 ) ) )
                            : i ni ( _tv_parse_uint ( string_data ( vec_at [String] ps 2 ) ) )
                            : s arm ( string_data ( vec_at [String] ps 3 ) )
                            ? & & >= ii 0 >= ni 0 | != 0 ( nurl_str_eq arm `t` ) != 0 ( nurl_str_eq arm `e` ) {
                                : String pk ( tv_pair_key ( string_data ( vec_at [String] ws 0 ) ) ( string_data ( vec_at [String] ws 1 ) ) )
                                ( ll_map_set . ctx arm_of ( string_data pk ) ( vec_len [TvArmOnly] . ctx arm_list ) )
                                ( vec_push [TvArmOnly] . ctx arm_list @ TvArmOnly { ii ni != 0 ( nurl_str_eq arm `t` ) ( string_clone ( vec_at [String] ws 2 ) ) } )
                            } {}
                        } {}
                    } {}
                }
            }
        } {}
        = k + k 1
    }
}

// Does the runtime's closure entry `nm` copy an env (`adopt` copies in what the
// env viewed), as nurlc's __mp_clo_family says? What it may do is what the module's
// methods that copy one (tv_env_copier) may, as nurlc has it: it registers no
// value across a copy that cannot panic. (An env's crossing check is held to may
// panic always.)
@ __tv_env_copies s nm → b {
    ^ || || || || != 0 ( nurl_str_eq nm `nurl_closure_clone` ) != 0 ( nurl_str_eq nm `nurl_closure_adopt` ) != 0 ( nurl_str_eq nm `nurl_closure_adopt_in` ) != 0 ( nurl_str_eq nm `nurl_closure_own_copy` ) != 0 ( nurl_str_eq nm `nurl_closure_own` )
}

@ tv_env_copier s nm → b {
    ^ || || != 0 ( nurl_str_starts nm `__cenv_clone.` ) != 0 ( nurl_str_starts nm `__cenv_oclone.` ) != 0 ( nurl_str_starts nm `__cenv_adopt.` )
}

// (AGORA-1946) …and one that releases a closure's env, which runs the env's destructor:
// it may panic where one of the module's may.
@ __tv_env_drops s nm → b {
    ^ || || != 0 ( nurl_str_eq nm `nurl_closure_drop` ) != 0 ( nurl_str_eq nm `nurl_closure_drop_nonnull` ) != 0 ( nurl_str_eq nm `nurl_closure_slice_drop` )
}

// The runtime's functions that copy, or release, an environment they are handed on the way
// (a thread or a fiber made, code for the program's end or for a signal: runtime_ffi.c,
// runtime_end.c; nurlc's rt_starts_panic).
@ __tv_env_copied_in s nm → b {
    ^ || || || != 0 ( nurl_str_starts nm `nurl_fiber_spawn` ) != 0 ( nurl_str_eq nm `nurl_pthread_create_owned` ) != 0 ( nurl_str_eq nm `nurl_end_add` ) != 0 ( nurl_str_eq nm `nurl_signal_register` )
}

@ __tv_env_dropped_in s nm → b { ^ || != 0 ( nurl_str_eq nm `nurl_end_done` ) != 0 ( nurl_str_eq nm `nurl_signal_register` ) }

// (AGORA-2024) Every environment's method of one of three kinds, by the name it starts with,
// that the module defines, to be walked.
@ __tv_env_methods TvLg lg inout ( Vec String ) work s a s b s c → v {
    : ~ i k 0
    ~ < k ( vec_len [String] . lg name ) {
        : String n ( vec_at [String] . lg name k )
        ? && ( vec_at [b] . lg defined k ) || || ( string_starts_with n a ) ( string_starts_with n b ) ( string_starts_with n c ) { ( vec_push [String] work ( string_clone n ) ) } {}
        = k + k 1
    }
}

@ __tv_env_dropper s nm → b {
    ^ || != 0 ( nurl_str_starts nm `__cenv_drop.` ) != 0 ( nurl_str_starts nm `__cenv_odrop.` )
}

// Pure-NURL fallback matching `nurlc --may-panic=` (`__mp_query` /
// `rt_starts_panic` in compiler/nurlc.nu) so `certify` and `verify`
// require no `nurlc` subprocess even for programs that use `recover`.
// (nurl-cert_test.sh compares the two over every runtime function's name.)
// Returns -1 for `?` (thunked / closure-env), 1 for `T`, 0 for `F`.
@ __tv_rt_may_panic s nm → i {
    // (A drop / clone walk runs the thunk it is handed: a Vec's, and an
    // owned slice's release, nurl_slice_drop_dtor — as nurlc's
    // __mp_walk_name answers; review of github#2697.)
    ? | | != 0 ( nurl_str_starts nm `nurl_vec_drop` ) != 0 ( nurl_str_starts nm `nurl_vec_clone` ) != 0 ( nurl_str_eq nm `nurl_slice_drop_dtor` ) { ^ -1 } {}
    ? != 0 ( nurl_str_starts nm `nurl_closure_` ) {
        ? | | | | | | | | != 0 ( nurl_str_eq nm `nurl_closure_drop` )
        != 0 ( nurl_str_eq nm `nurl_closure_drop_nonnull` )
        != 0 ( nurl_str_eq nm `nurl_closure_slice_drop` )
        != 0 ( nurl_str_eq nm `nurl_closure_clone` )
        != 0 ( nurl_str_eq nm `nurl_closure_adopt` )
        != 0 ( nurl_str_eq nm `nurl_closure_adopt_in` )
        != 0 ( nurl_str_eq nm `nurl_closure_own_copy` )
        != 0 ( nurl_str_eq nm `nurl_closure_own` )
        != 0 ( nurl_str_eq nm `nurl_closure_send_check` ) { ^ -1 } {}
    } {}
    // (`nurl_inline_check`: the core IR's name for a check codegen writes inline)
    ? | | | | != 0 ( nurl_str_eq nm `nurl_inline_check` ) != 0 ( nurl_str_eq nm `nurl_panic` ) != 0 ( nurl_str_eq nm `nurl_panic_index` ) != 0 ( nurl_str_eq nm `nurl_panic_index_u` ) != 0 ( nurl_str_eq nm `nurl_sendck_end` ) { ^ 1 } {}
    ? & != 0 ( nurl_str_starts nm `nurl_cpu_` ) != 0 ( nurl_str_ends nm `_missing` ) { ^ 1 } {}
    ? != 0 ( nurl_str_starts nm `nurl_rwlock_` ) {
        ^ ? | != 0 ( nurl_str_eq nm `nurl_rwlock_rdlock` ) != 0 ( nurl_str_eq nm `nurl_rwlock_wrlock` ) 1 0
    } {}
    ? != 0 ( nurl_str_starts nm `nurl_lk_` ) {
        ^ ? | | != 0 ( nurl_str_eq nm `nurl_lk_enter` ) != 0 ( nurl_str_eq nm `nurl_lk_take` ) != 0 ( nurl_str_eq nm `nurl_lk_await` ) 1 0
    } {}
    ? | != 0 ( nurl_str_eq nm `nurl_mutex_lock` ) != 0 ( nurl_str_eq nm `nurl_mutex_unlock` ) { ^ 1 } {}
    ? | != 0 ( nurl_str_starts nm `nurl_call_code` ) != 0 ( nurl_str_starts nm `nurl_cpu_launch` ) { ^ 1 } {}
    // (`runtime_run` inside a fiber; what a fiber that never ran was to begin
    // with, released by a stop)
    ? | != 0 ( nurl_str_eq nm `nurl_runtime_run` ) != 0 ( nurl_str_eq nm `nurl_runtime_shutdown` ) { ^ 1 } {}
    // (No random numbers to be had; one kind of FiberLocal too many.)
    ? | != 0 ( nurl_str_eq nm `nurl_rand_id` ) != 0 ( nurl_str_eq nm `nurl_local_key` ) { ^ 1 } {}
    // (The copy hooks of what a new thread begins with, or code for the
    // program's end holds, and the destructors of the latter; a fiber's
    // below.)
    ? | | != 0 ( nurl_str_eq nm `nurl_pthread_create_owned` ) != 0 ( nurl_str_eq nm `nurl_end_add` ) != 0 ( nurl_str_eq nm `nurl_end_done` ) { ^ 1 } {}
    ? | | >= ( nurl_str_find nm `fiber` ) 0 >= ( nurl_str_find nm `park` ) 0 >= ( nurl_str_find nm `yield` ) 0 { ^ 1 } {}
    ? | >= ( nurl_str_find nm `sched` ) 0 >= ( nurl_str_find nm `async` ) 0 { ^ 1 } {}
    ^ 0
}
// What the core IR's functions call, for tv_ctx_load_may_panic: kept where the core IR
// itself, several times as large, is let go.
: TvCalls {
    ( Vec String ) names
    ( HashMap String i ) fn_idx
    // may the function panic itself, and does it call through a value?
    ( Vec b ) fn_mp
    ( Vec b ) fn_ind
    ( Vec ( Vec String ) ) fn_calls
    // the closures handed to `recover`, and is there one not traced to its literal?
    ( Vec String ) roots
    b all_under
}

@ __tv_core_calls s core_text → ?TvCalls {
    : CoreIR ir ?? ( core_read_as core_text T ) {
        T x → x
        F _ → { ^ @ ?TvCalls { F } }
    }
    : i nf ( vec_len [CoreFn] . ir fns )
    : ( Vec String ) names ( vec_with_cap [String] nf )
    : ( HashMap String i ) fn_idx ( map_new [String i] )
    : ( Vec b ) fn_mp ( vec_new [b] )
    : ( Vec b ) fn_ind ( vec_new [b] )
    : ( Vec ( Vec String ) ) fn_calls ( vec_new [( Vec String )] )
    : ( Vec String ) roots ( vec_new [String] )
    : ~ b all_under F
    : ~ i fi 0
    ~ < fi nf {
        : CoreFn fn ( vec_at [CoreFn] . ir fns fi )
        ( ll_map_set fn_idx ( string_data . fn name ) fi )
        ( vec_push [String] names ( string_clone . fn name ) )
        ( vec_push [b] fn_mp != 0 % / . fn flags 8 2 )
        ( vec_push [b] fn_ind F )
        ( vec_push [( Vec String )] fn_calls ( vec_new [String] ) )
        = fi + fi 1
    }
    = fi 0
    ~ < fi nf {
        : CoreFn fn ( vec_at [CoreFn] . ir fns fi )
        : ( HashMap String i ) clo_of ( map_new [String i] )
        : ( Vec String ) clo_names ( vec_new [String] )
        : ( Vec String ) calls ( vec_at [( Vec String )] fn_calls fi )
        : i nl - ( vec_len [i] . fn wstart ) 1
        // a variable assigned anywhere in the body names no one closure
        : ( HashMap String i ) assigned ( map_new [String i] )
        : ~ i li 0
        ~ < li nl {
            : i wa ( vec_at [i] . fn wstart li )
            ? & > - ( vec_at [i] . fn wstart + li 1 ) wa 1 ( nc_is ( vec_at [String] . fn words wa ) `assign` ) {
                : String av ( string_from `v` )
                ( string_push_str av ( string_data ( vec_at [String] . fn words + wa 1 ) ) )
                ( ll_map_set assigned ( string_data av ) 1 )
            } {}
            = li + li 1
        }
        = li 0
        ~ < li nl {
            : i wa ( vec_at [i] . fn wstart li )
            : i wz ( vec_at [i] . fn wstart + li 1 )
            : i nw - wz wa
            : b is_let && >= nw 4 ( nc_is ( vec_at [String] . fn words wa ) `let` )
            : String lv ? is_let ( string_from `v` ) ( string_new )
            ? is_let { ( string_push_str lv ( string_data ( vec_at [String] . fn words + wa 1 ) ) ) } {}
            ? && && is_let ( nc_is ( vec_at [String] . fn words + wa 2 ) `closure` ) ! ( ll_map_has assigned ( string_data lv ) ) {
                ( ll_map_set clo_of ( string_data lv ) ( vec_len [String] clo_names ) )
                ( vec_push [String] clo_names ( string_clone ( vec_at [String] . fn words + wa 3 ) ) )
            } {}
            // `let N use vM`: one more name of vM's closure (AGORA-1057)
            ? && && && is_let == nw 4 ( nc_is ( vec_at [String] . fn words + wa 2 ) `use` ) ! ( ll_map_has assigned ( string_data lv ) ) {
                : i uc ( ll_map_get clo_of ( string_data ( vec_at [String] . fn words + wa 3 ) ) )
                ? >= uc 0 { ( ll_map_set clo_of ( string_data lv ) uc ) } {}
            } {}
            : ~ i wi 0
            ~ < wi nw {
                : s tok ( string_data ( vec_at [String] . fn words + wa wi ) )
                ? & != 0 ( nurl_str_eq tok `recover` ) & > wi 0 & ( nc_is ( vec_at [String] . fn words + wa - wi 1 ) `call` ) < + wi 2 nw {
                    : s rarg ( string_data ( vec_at [String] . fn words + wa + wi 2 ) )
                    : i ci ( ll_map_get clo_of rarg )
                    ? >= ci 0 {
                        ( vec_push [String] roots ( string_clone ( vec_at [String] clo_names ci ) ) )
                    } {
                        = all_under T
                    }
                } {}
                ? != 0 ( nurl_str_eq tok `callind` ) {
                    ( vec_set [b] fn_ind fi T )
                    ( vec_set [b] fn_mp fi T )
                } {}
                ? != 0 ( nurl_str_eq tok `opaque` ) {
                    ( vec_set [b] fn_mp fi T )
                } {}
                ? & != 0 ( nurl_str_eq tok `call` ) < + wi 1 nw {
                    ( vec_push [String] calls ( string_clone ( vec_at [String] . fn words + wa + wi 1 ) ) )
                } {}
                = wi + wi 1
            }
            = li + li 1
        }
        = fi + fi 1
    }
    ^ @ ?TvCalls { T @ TvCalls { names fn_idx fn_mp fn_ind fn_calls roots all_under } }
}

// D1: pure NURL port of tvdrops.py's `may_panic_set`.
@ tv_ctx_load_may_panic inout TvCtx ctx s core_text s ll_text String nurlc → v {
    : TvCalls cc ?? ( __tv_core_calls core_text ) {
        T x → x
        F → { ^ }
    }
    : i nf ( vec_len [String] . cc names )
    : ~ i fi 0
    // Collect external callees (not in . cc fn_idx), plus `@nurl_\w+(` from ll_text
    : ( HashMap String i ) ext_seen ( map_new [String i] )
    : ( Vec String ) ext ( vec_new [String] )
    = fi 0
    ~ < fi nf {
        : ( Vec String ) calls ( vec_at [( Vec String )] . cc fn_calls fi )
        : i nc ( vec_len [String] calls )
        : ~ i ci 0
        ~ < ci nc {
            : s cal ( string_data ( vec_at [String] calls ci ) )
            ? & ! ( ll_map_has . cc fn_idx cal ) ! ( ll_map_has ext_seen cal ) {
                ( ll_map_set ext_seen cal 1 )
                ( vec_push [String] ext ( string_from cal ) )
            } {}
            = ci + ci 1
        }
        = fi + fi 1
    }
    // Scan ll_text for `@nurl_\w+(` on call lines (from one such name to the
    // next: the module's text is not split up front)
    : ( Slice u ) lt ( slice_of_str ll_text )
    : i ltn ( slice_len [u] lt )
    : ( Slice u ) at_nurl ( slice_of_str `@nurl_` )
    : ~ i la ( slice_find_bytes lt 0 at_nurl )
    ~ >= la 0 {
        // (the name itself: a callee is the first on its line, so a line whose first name is known
        // has nothing new)
        : ~ i lz + la 1
        ~ && < lz ltn ( ll_is_reg_ch ( slice_byte lt lz ) ) { = lz + lz 1 }
        : String first ( ll_cut lt + la 1 - - lz la 1 )
        : b known || ( ll_map_has ext_seen ( string_data first ) ) ( ll_map_has . cc fn_idx ( string_data first ) )
        // the line that holds it
        : ~ i ls la
        ~ && && ! known > ls 0 != ( slice_byte lt - ls 1 ) 10 { = ls - ls 1 }
        ~ && < lz ltn != ( slice_byte lt lz ) 10 { = lz + lz 1 }
        : String l ? known ( string_new ) ( ll_cut lt ls - lz ls )
        = la ? >= lz ltn -1 ( slice_find_bytes lt lz at_nurl )
        ? ( string_contains l `call ` ) {
            : LlCall pc ( ll_parse_call ( string_data l ) )
            ? & . pc has_callee ( string_starts_with . pc callee `@nurl_` ) {
                : String nm ( string_substr . pc callee 1 - ( string_len . pc callee ) 1 )
                ? & ! ( ll_map_has . cc fn_idx ( string_data nm ) ) ! ( ll_map_has ext_seen ( string_data nm ) ) {
                    ( ll_map_set ext_seen ( string_data nm ) 1 )
                    ( vec_push [String] ext nm )
                } {}
            } {}
        } {}
    }
    // Query `nurlc --may-panic=...` when `nurlc` is provided; otherwise use
    // the built-in runtime table (`__tv_rt_may_panic`, matching `nurlc`).
    : ( HashMap String i ) ans ( map_new [String i] )
    : i next ( vec_len [String] ext )
    ? > next 0 {
        // (AGORA-1461: a compiler that does not start answers nothing. Then
        // every runtime function was one that may panic, and right code a
        // mismatch: the table answers, as with none given)
        : ~ b asked F
        ? > ( string_len nurlc ) 0 {
            ( nc_sort ext )
            : String flag ( string_from `--may-panic=` )
            : ~ i ei 0
            ~ < ei next {
                ? > ei 0 { ( string_push_char flag 44 ) } {}
                ( string_push_str flag ( string_data ( vec_at [String] ext ei ) ) )
                = ei + ei 1
            }
            : ( Vec String ) args ( vec_new [String] )
            ( vec_push [String] args flag )
            : Run r ( nc_run ( string_data nurlc ) args )
            ? & . r started == 0 . r code {
                = asked T
                : ( Vec String ) ols ( nc_lines ( string_data . r out ) )
                : i nol ( vec_len [String] ols )
                : ~ i oi 0
                ~ < oi nol {
                    : String ol ( string_trim ( vec_at [String] ols oi ) )
                    : ( Vec String ) ws ( string_split ol ` ` )
                    ? == ( vec_len [String] ws ) 2 {
                        : s vs ( string_data ( vec_at [String] ws 1 ) )
                        ? | != 0 ( nurl_str_eq vs `T` ) != 0 ( nurl_str_eq vs `F` ) {
                            : i v ? != 0 ( nurl_str_eq vs `T` ) 1 0
                            ( ll_map_set ans ( string_data ( vec_at [String] ws 0 ) ) v )
                        } {}
                    } {}
                    = oi + oi 1
                }
            } {
                ( nurl_eprint `nurl-cert: could not ask ` )
                ( nurl_eprint ( string_data nurlc ) )
                ( nurl_eprintln ` --may-panic which runtime functions may stop: using the built-in table (--nurlc PATH names the compiler)` )
            }
        } {}
        ? ! asked {
            : ~ i ei 0
            ~ < ei next {
                : s en ( string_data ( vec_at [String] ext ei ) )
                : i v ( __tv_rt_may_panic en )
                ? >= v 0 { ( ll_map_set ans en v ) } {}
                = ei + ei 1
            }
        } {}
    } {}
    // Seed mp and known
    : ( HashMap String i ) mp ( map_new [String i] )
    = fi 0
    ~ < fi nf {
        : s fnm ( string_data ( vec_at [String] . cc names fi ) )
        ( ll_map_set . ctx known_fn fnm 1 )
        : String lln ( tv_ll_name fnm )
        ( ll_map_set . ctx known_fn ( string_data lln ) 1 )
        ? ( vec_at [b] . cc fn_mp fi ) {
            ( ll_map_set mp fnm 1 )
        } {}
        = fi + fi 1
    }
    : ~ i ei 0
    ~ < ei next {
        : s en ( string_data ( vec_at [String] ext ei ) )
        : i av ( ll_map_get ans en )
        ? >= av 0 {
            ( ll_map_set . ctx known_fn en 1 )
            : String lln ( tv_ll_name en )
            ( ll_map_set . ctx known_fn ( string_data lln ) 1 )
            ? == av 1 { ( ll_map_set mp en 1 ) } {}
        } {
            ( ll_map_set mp en 1 )
        }
        = ei + ei 1
    }
    // Transitive closure of mp
    : ~ b changed T
    ~ changed {
        = changed F
        = fi 0
        ~ < fi nf {
            : s fnm ( string_data ( vec_at [String] . cc names fi ) )
            ? ! ( ll_map_has mp fnm ) {
                : ( Vec String ) calls ( vec_at [( Vec String )] . cc fn_calls fi )
                : i nc ( vec_len [String] calls )
                : ~ i ci 0
                ~ < ci nc {
                    ? ( ll_map_has mp ( string_data ( vec_at [String] calls ci ) ) ) {
                        ( ll_map_set mp fnm 1 )
                        = changed T
                        = ci nc
                    } {
                        = ci + ci 1
                    }
                }
            } {}
            = fi + fi 1
        }
    }
    // Populate ctx.may_panic (both raw and __nurl_fn. names)
    = fi 0
    ~ < fi nf {
        : s fnm ( string_data ( vec_at [String] . cc names fi ) )
        ? ( ll_map_has mp fnm ) {
            ( ll_map_set . ctx may_panic fnm 1 )
            : String lln ( tv_ll_name fnm )
            ( ll_map_set . ctx may_panic ( string_data lln ) 1 )
        } {}
        = fi + fi 1
    }
    // (a copy of a closure's env runs the module's clone methods and nothing else
    // that may panic, and its release the module's env destructors: settled with the
    // helpers, below)
    : ( Vec String ) envs ( vec_new [String] )
    = ei 0
    ~ < ei next {
        : s en ( string_data ( vec_at [String] ext ei ) )
        : b env_run || ( __tv_env_copies en ) ( __tv_env_drops en )
        ? env_run { ( vec_push [String] envs ( string_from en ) ) } {}
        ? && ( ll_map_has mp en ) ! env_run {
            ( ll_map_set . ctx may_panic en 1 )
            : String lln ( tv_ll_name en )
            ( ll_map_set . ctx may_panic ( string_data lln ) 1 )
        } {}
        = ei + ei 1
    }
    // Compute under_recover: the functions a recover extent may run (the
    // only ones whose journal a panic reads). The roots are the closures
    // handed to recover; when one cannot be traced to its literal, the
    // closure run is still a function whose address is taken, so every
    // such function is a root (AGORA-1057: the run of every function was
    // taken before, and the journal elision nurlc rightly does outside an
    // extent read as a mismatch). From a function reached: the core IR's
    // calls, its LLVM body's calls (helpers nurlc emits among them) and
    // the addresses it hands to code outside the core IR, and for an
    // indirect call the address-taken functions of the call's type.
    : ~ TvLg lg ( __tv_lg_new )
    : ( Vec String ) taken ( __tv_addr_taken ll_text . cc fn_idx lg )
    // each defined function's own type key and its indirect calls' keys,
    // by its id in the call graph
    : ( Vec String ) own_keys ( vec_new [String] )
    : ( Vec String ) ind_keys ( vec_new [String] )
    : ~ i gki 0
    ~ < gki ( vec_len [String] . lg name ) {
        ( vec_push [String] own_keys ( string_new ) )
        ( vec_push [String] ind_keys ( string_new ) )
        = gki + gki 1
    }
    : ( HashMap String i ) nocall ( map_new [String i] )
    : ( HashMap String i ) hdep_ix ( map_new [String i] )
    : ( Vec ( Vec String ) ) hdeps ( vec_new [( Vec String )] )
    ( __tv_fn_keys ll_text . cc fn_idx . lg id own_keys ind_keys nocall hdep_ix hdeps . ctx known_fn . ctx may_panic )
    // (a helper with no call: known, and not one that may panic)
    : ( Vec String ) ncks ( map_keys [String i] nocall )
    : ~ i nci 0
    ~ < nci ( vec_len [String] ncks ) { ( ll_map_set . ctx known_fn ( string_data ( vec_at [String] ncks nci ) ) 1 ) = nci + nci 1 }
    // (AGORA-1106) a helper whose every call is a direct call to a function
    // that cannot start a panic cannot either (a drop helper of a type whose
    // drop runs no panicking code, `__nurl_rawdrop.<n>`): known, to a
    // fixpoint, and not one that may panic
    // (the greatest fixpoint: a helper may panic only where a call that may,
    // or one not known, is reachable from it; a cycle of helpers, the drop
    // glue of a recursive type, adds none. Each helper starts as one that
    // cannot, and is marked as one that may as soon as one of its callees
    // may: AGORA-1110 coverage, `__dropif_Json`)
    : ~ i evi 0
    ~ < evi ( vec_len [String] envs ) {
        : s en ( string_data ( vec_at [String] envs evi ) )
        : b drops ( __tv_env_drops en )
        : ( Vec String ) ms ( vec_new [String] )
        : ~ i lgi 0
        ~ < lgi ( vec_len [String] . lg name ) {
            : String ln ( vec_at [String] . lg name lgi )
            ? && ( vec_at [b] . lg defined lgi ) ? drops ( __tv_env_dropper ( string_data ln ) ) ( tv_env_copier ( string_data ln ) ) { ( vec_push [String] ms ( string_clone ln ) ) } {}
            = lgi + lgi 1
        }
        ( ll_map_set hdep_ix en ( vec_len [( Vec String )] hdeps ) )
        ( vec_push [( Vec String )] hdeps ms )
        = evi + evi 1
    }
    : ( Vec String ) hks ( map_keys [String i] hdep_ix )
    : ( HashMap String i ) hbad ( map_new [String i] )
    : ~ b hchg T
    ~ hchg {
        = hchg F
        : ~ i hki 0
        ~ < hki ( vec_len [String] hks ) {
            : s hn ( string_data ( vec_at [String] hks hki ) )
            ? & ! ( ll_map_has hbad hn ) ! ( ll_map_has . ctx known_fn hn ) {
                : ( Vec String ) hc ( vec_at [( Vec String )] hdeps ( ll_map_get hdep_ix hn ) )
                : ~ b may F
                : ~ i hci 0
                ~ & ! may < hci ( vec_len [String] hc ) {
                    : s cn ( string_data ( vec_at [String] hc hci ) )
                    ? ( ll_map_has . ctx may_panic cn ) { = may T } {
                        ? ! ( ll_map_has . ctx known_fn cn ) {
                            // (another helper: may only if marked so; anything
                            // else not known: may)
                            ? | ! ( ll_map_has hdep_ix cn ) ( ll_map_has hbad cn ) { = may T } {}
                        } {}
                    }
                    = hci + hci 1
                }
                ? may { ( ll_map_set hbad hn 1 ) = hchg T } {}
            } {}
            = hki + hki 1
        }
    }
    : ~ i hfi 0
    ~ < hfi ( vec_len [String] hks ) {
        : s hn ( string_data ( vec_at [String] hks hfi ) )
        ? ! ( ll_map_has hbad hn ) { ( ll_map_set . ctx known_fn hn 1 ) } {}
        = hfi + hfi 1
    }
    : ~ ( Vec String ) work ( vec_new [String] )
    ? . cc all_under {
        : i nt ( vec_len [String] taken )
        : ~ i ti 0
        ~ < ti nt { ( vec_push [String] work ( string_clone ( vec_at [String] taken ti ) ) ) = ti + ti 1 }
    } {}
    : i nr ( vec_len [String] . cc roots )
    : ~ i ri 0
    ~ < ri nr {
        ( vec_push [String] work ( string_clone ( vec_at [String] . cc roots ri ) ) )
        = ri + ri 1
    }
    // the helpers reached (they are walked for their calls; their own
    // journal is not the core IR's)
    : ( HashMap String i ) helper_seen ( map_new [String i] )
    : ~ b env_dropped F
    : ~ b env_copied F
    ~ > ( vec_len [String] work ) 0 {
        : String cur_w ?? ( vec_pop [String] work ) { T x → x F → ( string_new ) }
        : s cw ( string_data cur_w )
        : i idx ( ll_map_get . cc fn_idx cw )
        : ~ b fresh F
        ? >= idx 0 {
            ? ! ( ll_map_has . ctx under_recover cw ) {
                ( ll_map_set . ctx under_recover cw 1 )
                : String lln ( tv_ll_name cw )
                ( ll_map_set . ctx under_recover ( string_data lln ) 1 )
                = fresh T
            } {}
        } {
            : i hid ( ll_map_get . lg id cw )
            : ~ b hdef F
            ? >= hid 0 { = hdef ( vec_at [b] . lg defined hid ) } {}
            ? & hdef ! ( ll_map_has helper_seen cw ) {
                ( ll_map_set helper_seen cw 1 )
                // (AGORA-1946: but a destructor nurlc wrote journals the parts it
                // has still to release: read under the journal where it is reached. AGORA-2051: and
                // a copy of a value has the parts it has made in hand where the next one's stops)
                ? | | ( string_starts_with cur_w `drop_` ) ( string_starts_with cur_w `__nurl_fn.drop_` ) | | | ( string_starts_with cur_w `__cenv_drop.` ) ( string_starts_with cur_w `__cenv_odrop.` ) ( string_starts_with cur_w `__nurl_clone_` ) ( tv_env_copier cw ) {
                    ( ll_map_set . ctx under_recover cw 1 )
                    ( ll_map_set . ctx under_recover ( string_data ( tv_ll_name cw ) ) 1 )
                } {}
                = fresh T
            } {}
        }
        ? fresh {
            ? >= idx 0 {
                : ( Vec String ) calls ( vec_at [( Vec String )] . cc fn_calls idx )
                : i nc ( vec_len [String] calls )
                : ~ i ci 0
                ~ < ci nc {
                    : s cal ( string_data ( vec_at [String] calls ci ) )
                    ? ( ll_map_has . cc fn_idx cal ) {
                        ( vec_push [String] work ( string_from cal ) )
                    } {}
                    = ci + ci 1
                }
            } {}
            // what its LLVM body calls, and hands to code outside the core IR
            : i li ( ll_map_get . lg id cw )
            ? >= li 0 {
                : ( Vec i ) lcs ( vec_at [( Vec i )] . lg out li )
                : i nlc ( vec_len [i] lcs )
                : ~ i lci 0
                ~ < lci nlc {
                    : i lc ( vec_at [i] lcs lci )
                    ? ( vec_at [b] . lg defined lc ) { ( vec_push [String] work ( string_clone ( vec_at [String] . lg name lc ) ) ) } {}
                    // (AGORA-2024) a closure's release, or copy, runs its environment's:
                    // of any closure, wherever it was made
                    : s lcn ( string_data ( vec_at [String] . lg name lc ) )
                    ? && ! env_dropped ( __tv_env_drops lcn ) { = env_dropped T ( __tv_env_methods lg work `__cenv_drop.` `__cenv_odrop.` `__cenv_odrop.` ) } {}
                    ? && ! env_copied ( __tv_env_copies lcn ) { = env_copied T ( __tv_env_methods lg work `__cenv_clone.` `__cenv_oclone.` `__cenv_adopt.` ) } {}
                    = lci + lci 1
                }
            } {}
            // an indirect call (the core IR's, or one its LLVM body makes):
            // the address-taken functions of the call's type (all of them
            // when a call's type is not read)
            : i ii ( ll_map_get . lg id cw )
            : String ik ? >= ii 0 ( string_clone ( vec_at [String] ind_keys ii ) ) ( string_new )
            : ~ b core_ind F
            ? >= idx 0 { = core_ind ( vec_at [b] . cc fn_ind idx ) } {}
            ? | core_ind > ( string_len ik ) 0 {
                : b any_ty | | == 0 ( string_len ik ) ( string_contains ik `?` ) < ii 0
                : ( Vec String ) iks ( string_split ik `;` )
                : i nt ( vec_len [String] taken )
                : ~ i j 0
                ~ < j nt {
                    : s tn ( string_data ( vec_at [String] taken j ) )
                    : i oi ( ll_map_get . lg id tn )
                    : ~ b hit any_ty
                    // (a function whose type was not read: any call may reach it)
                    ? >= oi 0 { ? == 0 ( string_len ( vec_at [String] own_keys oi ) ) { = hit T } {} } {}
                    ? & ! hit >= oi 0 {
                        : s ok ( string_data ( vec_at [String] own_keys oi ) )
                        ? != 0 ( nurl_str_eq ok `?` ) { = hit T } {}
                        : i nk ( vec_len [String] iks )
                        : ~ i kk 0
                        ~ & < kk nk ! hit { ? != 0 ( nurl_str_eq ok ( string_data ( vec_at [String] iks kk ) ) ) { = hit T } {} = kk + kk 1 }
                    } {}
                    ? < oi 0 { = hit T } {}
                    ? hit { ( vec_push [String] work ( string_from tn ) ) } {}
                    = j + j 1
                }
            } {}
        } {}
    }
    // a dispatch clone's body runs where its function does: it is checked
    // under the journal by its own LLVM name too
    : i ncl ( vec_len [String] . lg clone_raw )
    : ~ i cli 0
    ~ < cli ncl {
        : s ck ( string_data ( vec_at [String] . lg name ( vec_at [i] . lg clone_id cli ) ) )
        ? ( ll_map_has . ctx under_recover ck ) {
            ( ll_map_set . ctx under_recover ( string_data ( vec_at [String] . lg clone_raw cli ) ) 1 )
        } {}
        = cli + cli 1
    }
    = . ctx has_may_panic T
}

// ── Mirror of formal/D/Path.lean's abstract domain ───────────────────

: i SS_EMPTY 0
: i SS_CLEARED 1
: i SS_REL 2
: i SS_LENT 3
: i SS_LIVE 4
: i SS_MAYBE_F 5
: i SS_MAYBE_T 6
// (AGORA-1269) the group of an inactive slot (no group: `tv_ss_grp` is -1)
// whose value is a parameter changed through its handle, A2's `inout`
// one: the caller's block, which the frame does not hold. The graph has
// no op for it (D.Tie's arrival of an `inout` parameter has none), so
// the walk carries the mark: `copy` hands it on with the group, a join
// keeps it where either side has it, and it is never rendered (an
// inactive state has no group in Lean). tv refuses a return, a hand-over
// or a release of such a value, as of a borrowed parameter's (`tv_chg`).
: i SG_CHG -2

: i OP_NEW 0
: i OP_PUT 1
: i OP_LENT 2
: i OP_CLR 3
: i OP_SINK 4
: i OP_COPY 5
: i OP_OFF 6
: i OP_DROP 7
: i OP_DROPFORCE 8
: i OP_READ 9
: i OP_JPUSH 10
: i OP_JFORGET 11
: i OP_PANICPT 12

: TvOp {
    i kind
    i a
    i b
}

: TvAbs {
    ( Vec i ) sk
    ( Vec i ) sg
    ( Vec i ) jr
    i nextG
    // (AGORA-1840) per slot: was the value it holds handed to a call through a
    // value, whose callee no summary names? No part of the model's state: it
    // says what a leak or a clear of the slot is evidence of.
    ( Vec b ) hv
}

: TvBlock {
    ( Vec TvOp ) ops
    ( Vec i ) succs
    b is_ret
}

: TvFnRes {
    String name
    // 0 = validated/proved-path-model, 1 = unsupported, 2 = mismatch
    i status
    String reason
    b journal_checked
    i n_slots
    ( Vec TvBlock ) cfg
    ( Vec TvAbs ) invs
    // a refused function's protections (AGORA-1056): slots the core IR never
    // moves (or moves on one arm), and the blocks each may be handed on in
    ( Vec i ) prot_s
    ( Vec ( Vec i ) ) prot_b
    // (AGORA-1100) each slot of a validated function's graph, what it is in
    // the IR: `a%rN` an alloca, `pname` an owning parameter, `` a register
    ( Vec String ) slot_keys
}

@ _tv_falses i n → ( Vec b ) {
    : ( Vec b ) v ( vec_new [b] )
    : ~ i k 0
    ~ < k n { ( vec_push [b] v F ) = k + k 1 }
    ^ v
}

@ tv_abs_init i n → TvAbs {
    : ( Vec i ) sk ( vec_new [i] )
    : ( Vec i ) sg ( vec_new [i] )
    : ~ i k 0
    ~ < k n {
        ( vec_push [i] sk SS_EMPTY )
        ( vec_push [i] sg -1 )
        = k + k 1
    }
    ^ @ TvAbs { sk sg ( vec_new [i] ) 0 ( _tv_falses n ) }
}

@ tv_abs_clone TvAbs a → TvAbs {
    : i n ( vec_len [i] . a sk )
    : ( Vec i ) sk ( vec_new [i] )
    : ( Vec i ) sg ( vec_new [i] )
    : ~ i k 0
    ~ < k n {
        ( vec_push [i] sk ( vec_at [i] . a sk k ) )
        ( vec_push [i] sg ( vec_at [i] . a sg k ) )
        = k + k 1
    }
    : i nj ( vec_len [i] . a jr )
    : ( Vec i ) jr ( vec_new [i] )
    = k 0
    ~ < k nj {
        ( vec_push [i] jr ( vec_at [i] . a jr k ) )
        = k + k 1
    }
    ^ @ TvAbs { sk sg jr . a nextG ( vec_clone [b] . a hv ) }
}

@ tv_abs_pad TvAbs a i target_n → v {
    ~ < ( vec_len [i] . a sk ) target_n {
        ( vec_push [i] . a sk SS_EMPTY )
        ( vec_push [i] . a sg -1 )
        ( vec_push [b] . a hv F )
    }
}

// (AGORA-1840) The value of slot `s` goes to a call through a value.
@ tv_abs_hand TvAbs a i s → v {
    : i g ( tv_ss_grp a s )
    ? < g 0 { ^ } {}
    : ~ i t 0
    ~ < t ( vec_len [i] . a sk ) {
        ? == ( tv_ss_grp a t ) g { ( vec_set [b] . a hv t T ) } {}
        = t + t 1
    }
}

// (AGORA-1840) At a join, a slot is handed over (`hv`) where it is on every
// path it holds a value on: `from`'s say, into `into`. T when a mark went.
@ tv_abs_hand_join TvAbs into TvAbs from → b {
    : ~ b gone F
    : ~ i s 0
    ~ < s ( vec_len [i] . from sk ) {
        ? & & < s ( vec_len [i] . into sk ) ( vec_at [b] . into hv s ) & >= ( tv_ss_grp from s ) 0 ! ( vec_at [b] . from hv s ) {
            ( vec_set [b] . into hv s F )
            = gone T
        } {}
        = s + s 1
    }
    ^ gone
}

// (AGORA-1269) Does inactive slot `s` hold a parameter changed through
// its handle (`SG_CHG`), the caller's block?
@ tv_chg TvAbs a i s → b {
    ^ & < ( vec_at [i] . a sk s ) SS_LIVE & != ( vec_at [i] . a sk s ) SS_LENT == ( vec_at [i] . a sg s ) SG_CHG
}

// (AGORA-1269, review of github#2844) Carry `from`'s changed-parameter
// marks into `into` where `into`'s slot is inactive and unmarked: a join
// keeps the mark where either side has it, also when `tv_sub_abs` (which
// reads no mark) finds the incoming state covered. T when a mark was added.
@ tv_abs_mark_chg TvAbs into TvAbs from → b {
    : i n ( vec_len [i] . from sk )
    : ~ b added F
    : ~ i s 0
    ~ < s n {
        ? & & < s ( vec_len [i] . into sk ) ( tv_chg from s ) ! ( tv_chg into s ) {
            : i k ( vec_at [i] . into sk s )
            ? & < k SS_LIVE != k SS_LENT {
                ( vec_set [i] . into sg s SG_CHG )
                = added T
            } {}
        } {}
        = s + s 1
    }
    ^ added
}

@ tv_ss_grp TvAbs a i s → i {
    : i k ( vec_at [i] . a sk s )
    ? >= k SS_LIVE { ^ ( vec_at [i] . a sg s ) } {}
    ^ -1
}

@ tv_has_other_grp TvAbs a i s i g → b {
    : i n ( vec_len [i] . a sk )
    : ~ i t 0
    ~ < t n {
        ? & != t s == ( tv_ss_grp a t ) g { ^ T } {}
        = t + t 1
    }
    ^ F
}

@ tv_can_overwrite TvAbs a i s → b {
    ? | < s 0 >= s ( vec_len [i] . a sk ) { ^ F } {}
    : i g ( tv_ss_grp a s )
    ? >= g 0 { ^ ( tv_has_other_grp a s g ) } {}
    ^ T
}

@ tv_kill_grp TvAbs a i g → v {
    : i n ( vec_len [i] . a sk )
    : ~ i t 0
    ~ < t n {
        ? == ( tv_ss_grp a t ) g {
            ( vec_set [i] . a sk t SS_REL )
            ( vec_set [i] . a sg t -1 )
        } {}
        = t + t 1
    }
}

@ tv_kill_grp_except TvAbs a i s i g i ns → v {
    : i n ( vec_len [i] . a sk )
    : ~ i t 0
    ~ < t n {
        ? == t s {
            ( vec_set [i] . a sk t ns )
            ( vec_set [i] . a sg t -1 )
        } {
            ? == ( tv_ss_grp a t ) g {
                ( vec_set [i] . a sk t SS_REL )
                ( vec_set [i] . a sg t -1 )
            } {}
        }
        = t + t 1
    }
}

@ tv_panic_ok TvAbs a → b {
    : i n ( vec_len [i] . a sk )
    : i nj ( vec_len [i] . a jr )
    : ( Vec i ) jr_grps ( vec_new [i] )
    : ~ i k 0
    ~ < k nj {
        : i s ( vec_at [i] . a jr k )
        ? | < s 0 >= s n { ^ F } {}
        ? == ( vec_at [i] . a sk s ) SS_REL { ^ F } {}
        : i g ( tv_ss_grp a s )
        ? >= g 0 {
            ? ( tv_vec_has_i jr_grps g ) { ^ F } {}
            ( vec_push [i] jr_grps g )
        } {}
        = k + k 1
    }
    : ~ i s 0
    ~ < s n {
        : i g ( tv_ss_grp a s )
        ? & >= g 0 ! ( tv_vec_has_i jr_grps g ) { ^ F } {}
        = s + s 1
    }
    ^ T
}

@ tv_ret_ok TvAbs a → b {
    ? > ( vec_len [i] . a jr ) 0 { ^ F } {}
    : i n ( vec_len [i] . a sk )
    : ~ i s 0
    ~ < s n {
        ? >= ( tv_ss_grp a s ) 0 { ^ F } {}
        = s + s 1
    }
    ^ T
}

// In-place step matching `D.stepAbs` in formal/D/Path.lean.
// Returns T on success, F on failure.
@ tv_step_abs inout TvAbs a TvOp op → b {
    : i n ( vec_len [i] . a sk )
    : i k . op kind
    : i s . op a
    ? == k OP_NEW {
        ? ! ( tv_can_overwrite a s ) { ^ F } {}
        ( vec_set [i] . a sk s SS_LIVE )
        ( vec_set [i] . a sg s . a nextG )
        ( vec_set [b] . a hv s F )
        = . a nextG + . a nextG 1
        ^ T
    } {}
    ? == k OP_PUT {
        ? ! ( tv_can_overwrite a s ) { ^ F } {}
        ( vec_set [i] . a sk s SS_EMPTY )
        ( vec_set [i] . a sg s -1 )
        ^ T
    } {}
    ? == k OP_LENT {
        ? ! ( tv_can_overwrite a s ) { ^ F } {}
        ( vec_set [i] . a sk s SS_LENT )
        ( vec_set [i] . a sg s -1 )
        ^ T
    } {}
    ? == k OP_CLR {
        ? | < s 0 >= s n { ^ F } {}
        : i sk0 ( vec_at [i] . a sk s )
        ? | | == sk0 SS_EMPTY == sk0 SS_CLEARED == sk0 SS_LENT { ^ T } {}
        : i g ( tv_ss_grp a s )
        ? >= g 0 {
            ( tv_kill_grp_except a s g SS_CLEARED )
            ^ T
        } {}
        ^ F
    } {}
    ? == k OP_SINK {
        ? | < s 0 >= s n { ^ F } {}
        ? == ( vec_at [i] . a sk s ) SS_LIVE {
            ( tv_kill_grp a ( vec_at [i] . a sg s ) )
            ^ T
        } {}
        ^ F
    } {}
    ? == k OP_COPY {
        : i src . op b
        ? | ! ( tv_can_overwrite a s ) | < src 0 >= src n { ^ F } {}
        ( vec_set [i] . a sk s ( vec_at [i] . a sk src ) )
        ( vec_set [i] . a sg s ( vec_at [i] . a sg src ) )
        ( vec_set [b] . a hv s ( vec_at [b] . a hv src ) )
        ^ T
    } {}
    ? == k OP_OFF {
        ? | < s 0 >= s n { ^ F } {}
        : i sk0 ( vec_at [i] . a sk s )
        ? == sk0 SS_EMPTY { ^ T } {}
        ? | | == sk0 SS_CLEARED == sk0 SS_REL == sk0 SS_LENT {
            ( vec_set [i] . a sk s SS_CLEARED )
            ( vec_set [i] . a sg s -1 )
            ^ T
        } {}
        : i g ( tv_ss_grp a s )
        ? & >= g 0 ( tv_has_other_grp a s g ) {
            ( vec_set [i] . a sk s SS_CLEARED )
            ( vec_set [i] . a sg s -1 )
            ^ T
        } {}
        ^ F
    } {}
    ? == k OP_DROP {
        ? | < s 0 >= s n { ^ F } {}
        : i sk0 ( vec_at [i] . a sk s )
        ? | | == sk0 SS_EMPTY == sk0 SS_CLEARED == sk0 SS_LENT { ^ T } {}
        : i g ( tv_ss_grp a s )
        ? >= g 0 {
            ( tv_kill_grp a g )
            ^ T
        } {}
        ^ F
    } {}
    ? == k OP_DROPFORCE {
        ? | < s 0 >= s n { ^ F } {}
        ? == ( vec_at [i] . a sk s ) SS_LIVE {
            ( tv_kill_grp a ( vec_at [i] . a sg s ) )
            ^ T
        } {}
        ^ F
    } {}
    ? == k OP_READ {
        ? | < s 0 >= s n { ^ F } {}
        : i sk0 ( vec_at [i] . a sk s )
        ^ | | == sk0 SS_EMPTY == sk0 SS_LENT | == sk0 SS_LIVE == sk0 SS_MAYBE_T
    } {}
    ? == k OP_JPUSH {
        : i f . op b
        ? | | < s 0 >= s n | != f s ( tv_vec_has_i . a jr s ) { ^ F } {}
        // Prepend `s` to `a.jr` (matches `s :: abs.jr`)
        : ( Vec i ) njr ( vec_new [i] )
        ( vec_push [i] njr s )
        : i nj ( vec_len [i] . a jr )
        : ~ i ji 0
        ~ < ji nj { ( vec_push [i] njr ( vec_at [i] . a jr ji ) ) = ji + ji 1 }
        = . a jr njr
        ^ T
    } {}
    ? == k OP_JFORGET {
        ? | < s 0 >= s n { ^ F } {}
        : ( Vec i ) njr ( vec_new [i] )
        : i nj ( vec_len [i] . a jr )
        : ~ i ji 0
        ~ < ji nj {
            : i x ( vec_at [i] . a jr ji )
            ? != x s { ( vec_push [i] njr x ) } {}
            = ji + ji 1
        }
        = . a jr njr
        ^ T
    } {}
    ? == k OP_PANICPT {
        ^ ( tv_panic_ok a )
    } {}
    ^ F
}

// Exact mirror of `D.subAbs` in formal/D/Path.lean.
@ tv_sub_abs TvAbs a TvAbs b → b {
    : i n ( vec_len [i] . a sk )
    ? != n ( vec_len [i] . b sk ) { ^ F } {}
    : i nj ( vec_len [i] . a jr )
    ? != nj ( vec_len [i] . b jr ) { ^ F } {}
    : ~ i ji 0
    ~ < ji nj {
        ? != ( vec_at [i] . a jr ji ) ( vec_at [i] . b jr ji ) { ^ F } {}
        = ji + ji 1
    }
    // Pair active groups
    : ( Vec i ) p1 ( vec_new [i] )
    : ( Vec i ) p2 ( vec_new [i] )
    : ~ i s 0
    ~ < s n {
        : i ga ( tv_ss_grp a s )
        : i gb ( tv_ss_grp b s )
        ? & >= gb 0 >= gb . b nextG { ^ F } {}
        ? & >= ga 0 >= gb 0 {
            ( vec_push [i] p1 ga )
            ( vec_push [i] p2 gb )
        } {}
        = s + s 1
    }
    : i np ( vec_len [i] p1 )
    // mapInjective
    : ~ i i0 0
    ~ < i0 np {
        : ~ i i1 0
        ~ < i1 np {
            : b e1 == ( vec_at [i] p1 i0 ) ( vec_at [i] p1 i1 )
            : b e2 == ( vec_at [i] p2 i0 ) ( vec_at [i] p2 i1 )
            ? != e1 e2 { ^ F } {}
            = i1 + i1 1
        }
        = i0 + i0 1
    }
    // subSlot per slot
    = s 0
    ~ < s n {
        : i ka ( vec_at [i] . a sk s )
        : i kb ( vec_at [i] . b sk s )
        : i ga ( tv_ss_grp a s )
        : i gb ( tv_ss_grp b s )
        : ~ b ok F
        ? == ka SS_EMPTY {
            ? | | == kb SS_EMPTY == kb SS_CLEARED == kb SS_REL { = ok T } {
                ? | == kb SS_MAYBE_F == kb SS_MAYBE_T { = ok ! ( tv_vec_has_i p2 gb ) } {}
            }
        } {
            ? == ka SS_CLEARED {
                ? | == kb SS_CLEARED == kb SS_REL { = ok T } {
                    ? == kb SS_MAYBE_F { = ok ! ( tv_vec_has_i p2 gb ) } {}
                }
            } {
                ? == ka SS_REL {
                    ? == kb SS_REL { = ok T } {}
                } {
                    ? == ka SS_LENT {
                        ? | == kb SS_LENT == kb SS_CLEARED { = ok T } {
                            ? | == kb SS_MAYBE_F == kb SS_MAYBE_T { = ok ! ( tv_vec_has_i p2 gb ) } {}
                        }
                    } {
                        ? == ka SS_LIVE {
                            ? >= kb SS_LIVE {
                                : ~ i pi 0
                                ~ < pi np {
                                    ? & == ( vec_at [i] p1 pi ) ga == ( vec_at [i] p2 pi ) gb { = ok T } {}
                                    = pi + pi 1
                                }
                            } {}
                        } {
                            // SS_MAYBE_F or SS_MAYBE_T
                            ? | == kb SS_MAYBE_F & == kb SS_MAYBE_T == ka SS_MAYBE_T {
                                : ~ i pi 0
                                ~ < pi np {
                                    ? & == ( vec_at [i] p1 pi ) ga == ( vec_at [i] p2 pi ) gb { = ok T } {}
                                    = pi + pi 1
                                }
                            } {}
                        }
                    }
                }
            }
        }
        ? ! ok { ^ F } {}
        = s + s 1
    }
    ^ T
}

// Join two `TvAbs` states so both `tv_sub_abs(a, j)` and `tv_sub_abs(b, j)` hold.
@ tv_join_abs TvAbs a TvAbs b → ?TvAbs {
    : i n ( vec_len [i] . a sk )
    ? != n ( vec_len [i] . b sk ) { ^ @ ?TvAbs { F } } {}
    : i nj ( vec_len [i] . a jr )
    ? != nj ( vec_len [i] . b jr ) { ^ @ ?TvAbs { F } } {}
    : ~ i ji 0
    ~ < ji nj {
        ? != ( vec_at [i] . a jr ji ) ( vec_at [i] . b jr ji ) { ^ @ ?TvAbs { F } } {}
        = ji + ji 1
    }
    // Check paired active groups form a bijection, assign fresh group ids
    : ( Vec i ) pa ( vec_new [i] )
    : ( Vec i ) pb ( vec_new [i] )
    : ( Vec i ) pg ( vec_new [i] )
    : ~ i next_g 0
    : ~ i s 0
    ~ < s n {
        : i ga ( tv_ss_grp a s )
        : i gb ( tv_ss_grp b s )
        ? & >= ga 0 >= gb 0 {
            : ~ i found -1
            : i np ( vec_len [i] pa )
            : ~ i pi 0
            ~ < pi np {
                : b ea == ( vec_at [i] pa pi ) ga
                : b eb == ( vec_at [i] pb pi ) gb
                ? & ea eb { = found pi } {
                    ? | ea eb { ^ @ ?TvAbs { F } } {}
                }
                = pi + pi 1
            }
            ? < found 0 {
                ( vec_push [i] pa ga )
                ( vec_push [i] pb gb )
                ( vec_push [i] pg next_g )
                = next_g + next_g 1
            } {}
        } {}
        = s + s 1
    }
    // Unpaired active groups in `a` and `b`
    : ( Vec i ) ua_k ( vec_new [i] )
    : ( Vec i ) ua_g ( vec_new [i] )
    : ( Vec i ) ub_k ( vec_new [i] )
    : ( Vec i ) ub_g ( vec_new [i] )
    : ( Vec i ) jsk ( vec_new [i] )
    : ( Vec i ) jsg ( vec_new [i] )
    = s 0
    ~ < s n {
        : i ka ( vec_at [i] . a sk s )
        : i kb ( vec_at [i] . b sk s )
        : i ga ( tv_ss_grp a s )
        : i gb ( tv_ss_grp b s )
        ? & >= ga 0 >= gb 0 {
            // Find assigned fresh group
            : ~ i fg 0
            : i np ( vec_len [i] pa )
            : ~ i pi 0
            ~ < pi np {
                ? & == ( vec_at [i] pa pi ) ga == ( vec_at [i] pb pi ) gb { = fg ( vec_at [i] pg pi ) } {}
                = pi + pi 1
            }
            : ~ i fk SS_MAYBE_F
            ? & == ka SS_LIVE == kb SS_LIVE { = fk SS_LIVE } {
                ? & | == ka SS_LIVE == ka SS_MAYBE_T | == kb SS_LIVE == kb SS_MAYBE_T { = fk SS_MAYBE_T } {}
            }
            ( vec_push [i] jsk fk )
            ( vec_push [i] jsg fg )
        } {
            ? >= ga 0 {
                // `a` active, `b` inactive
                ? == kb SS_REL { ^ @ ?TvAbs { F } } {}
                // If `ga` was already paired with some `gb` elsewhere, cannot join
                ? ( tv_vec_has_i pa ga ) { ^ @ ?TvAbs { F } } {}
                : ~ i fg -1
                : i nu ( vec_len [i] ua_k )
                : ~ i ui 0
                ~ < ui nu {
                    ? == ( vec_at [i] ua_k ui ) ga { = fg ( vec_at [i] ua_g ui ) } {}
                    = ui + ui 1
                }
                ? < fg 0 {
                    = fg next_g
                    = next_g + next_g 1
                    ( vec_push [i] ua_k ga )
                    ( vec_push [i] ua_g fg )
                } {}
                : i fk ? & | == ka SS_LIVE == ka SS_MAYBE_T | == kb SS_EMPTY == kb SS_LENT SS_MAYBE_T SS_MAYBE_F
                ( vec_push [i] jsk fk )
                ( vec_push [i] jsg fg )
            } {
                ? >= gb 0 {
                    // `b` active, `a` inactive
                    ? == ka SS_REL { ^ @ ?TvAbs { F } } {}
                    ? ( tv_vec_has_i pb gb ) { ^ @ ?TvAbs { F } } {}
                    : ~ i fg -1
                    : i nu ( vec_len [i] ub_k )
                    : ~ i ui 0
                    ~ < ui nu {
                        ? == ( vec_at [i] ub_k ui ) gb { = fg ( vec_at [i] ub_g ui ) } {}
                        = ui + ui 1
                    }
                    ? < fg 0 {
                        = fg next_g
                        = next_g + next_g 1
                        ( vec_push [i] ub_k gb )
                        ( vec_push [i] ub_g fg )
                    } {}
                    : i fk ? & | == kb SS_LIVE == kb SS_MAYBE_T | == ka SS_EMPTY == ka SS_LENT SS_MAYBE_T SS_MAYBE_F
                    ( vec_push [i] jsk fk )
                    ( vec_push [i] jsg fg )
                } {
                    // Neither active
                    // (AGORA-1269: a changed parameter's mark kept where
                    // either side has it, `SG_CHG`)
                    : i cg ? | == ( vec_at [i] . a sg s ) SG_CHG == ( vec_at [i] . b sg s ) SG_CHG SG_CHG -1
                    ? == ka kb {
                        ( vec_push [i] jsk ka )
                        ( vec_push [i] jsg cg )
                    } {
                        ? | == ka SS_REL == kb SS_REL {
                            ? | == ka SS_LENT == kb SS_LENT { ^ @ ?TvAbs { F } } {}
                            ( vec_push [i] jsk SS_REL )
                            ( vec_push [i] jsg cg )
                        } {
                            ( vec_push [i] jsk SS_CLEARED )
                            ( vec_push [i] jsg cg )
                        }
                    }
                }
            }
        }
        = s + s 1
    }
    : ( Vec i ) jjr ( vec_new [i] )
    = ji 0
    ~ < ji nj { ( vec_push [i] jjr ( vec_at [i] . a jr ji ) ) = ji + ji 1 }
    : ( Vec b ) jhv ( vec_new [b] )
    = s 0
    ~ < s ( vec_len [i] jsk ) {
        // (AGORA-1840: handed over on each side it holds a value on)
        ( vec_push [b] jhv & | < ( tv_ss_grp a s ) 0 ( vec_at [b] . a hv s ) | < ( tv_ss_grp b s ) 0 ( vec_at [b] . b hv s ) )
        = s + s 1
    }
    : TvAbs res @ TvAbs { jsk jsg jjr next_g jhv }
    ? & ( tv_sub_abs a res ) ( tv_sub_abs b res ) {
        ^ @ ?TvAbs { T res }
    } {}
    ^ @ ?TvAbs { F }
}

// Mirror of `D.checkCFG` — self-check before emitting `Drops.lean`.
@ tv_check_cfg i n ( Vec TvBlock ) cfg ( Vec TvAbs ) invs → b {
    : i nb ( vec_len [TvBlock] cfg )
    ? | == nb 0 != nb ( vec_len [TvAbs] invs ) { ^ F } {}
    ? ! ( tv_sub_abs ( tv_abs_init n ) ( vec_at [TvAbs] invs 0 ) ) { ^ F } {}
    : ~ i bi 0
    ~ < bi nb {
        : TvBlock blk ( vec_at [TvBlock] cfg bi )
        : ~ TvAbs post ( tv_abs_clone ( vec_at [TvAbs] invs bi ) )
        : i no ( vec_len [TvOp] . blk ops )
        : ~ i oi 0
        ~ < oi no {
            ? ! ( tv_step_abs post ( vec_at [TvOp] . blk ops oi ) ) { ^ F } {}
            = oi + oi 1
        }
        : i ns ( vec_len [i] . blk succs )
        ? == ns 0 {
            ? & . blk is_ret ! ( tv_ret_ok post ) { ^ F } {}
        } {
            : ~ i si 0
            ~ < si ns {
                : i j ( vec_at [i] . blk succs si )
                ? | < j 0 >= j nb { ^ F } {}
                ? ! ( tv_sub_abs post ( vec_at [TvAbs] invs j ) ) { ^ F } {}
                = si + si 1
            }
        }
        = bi + bi 1
    }
    ^ T
}

// ── Lean `Drops.lean` renderer ───────────────────────────────────────

@ _tv_emit_op String o TvOp op → v {
    : i k . op kind
    ? == k OP_NEW { ( string_push_str o `.new ` ) ( string_push_int o . op a ) ^ } {}
    ? == k OP_PUT { ( string_push_str o `.put ` ) ( string_push_int o . op a ) ^ } {}
    ? == k OP_LENT { ( string_push_str o `.lent ` ) ( string_push_int o . op a ) ^ } {}
    ? == k OP_CLR { ( string_push_str o `.clr ` ) ( string_push_int o . op a ) ^ } {}
    ? == k OP_SINK { ( string_push_str o `.sink ` ) ( string_push_int o . op a ) ^ } {}
    ? == k OP_COPY { ( string_push_str o `.copy ` ) ( string_push_int o . op a ) ( string_push_char o 32 ) ( string_push_int o . op b ) ^ } {}
    ? == k OP_OFF { ( string_push_str o `.off ` ) ( string_push_int o . op a ) ^ } {}
    ? == k OP_DROP { ( string_push_str o `.drop ` ) ( string_push_int o . op a ) ^ } {}
    ? == k OP_DROPFORCE { ( string_push_str o `.dropForce ` ) ( string_push_int o . op a ) ^ } {}
    ? == k OP_READ { ( string_push_str o `.read ` ) ( string_push_int o . op a ) ^ } {}
    ? == k OP_JPUSH { ( string_push_str o `.jpush ` ) ( string_push_int o . op a ) ( string_push_char o 32 ) ( string_push_int o . op b ) ^ } {}
    ? == k OP_JFORGET { ( string_push_str o `.jforget ` ) ( string_push_int o . op a ) ^ } {}
    ( string_push_str o `.panicPt` )
}

@ __tv_emit_sstate String o i k i g → v {
    ? == k SS_EMPTY { ( string_push_str o `.empty` ) ^ } {}
    ? == k SS_CLEARED { ( string_push_str o `.cleared` ) ^ } {}
    ? == k SS_REL { ( string_push_str o `.rel` ) ^ } {}
    ? == k SS_LENT { ( string_push_str o `.lent` ) ^ } {}
    ? == k SS_LIVE { ( string_push_str o `.live ` ) ( string_push_int o g ) ^ } {}
    ? == k SS_MAYBE_F { ( string_push_str o `.maybe ` ) ( string_push_int o g ) ( string_push_str o ` false` ) ^ } {}
    ( string_push_str o `.maybe ` )
    ( string_push_int o g )
    ( string_push_str o ` true` )
}

@ __tv_emit_abs String o TvAbs a → v {
    ( string_push_str o `⟨[` )
    : i n ( vec_len [i] . a sk )
    : ~ i k 0
    ~ < k n {
        ? > k 0 { ( string_push_str o `, ` ) } {}
        ( __tv_emit_sstate o ( vec_at [i] . a sk k ) ( vec_at [i] . a sg k ) )
        = k + k 1
    }
    ( string_push_str o `], [` )
    : i nj ( vec_len [i] . a jr )
    = k 0
    ~ < k nj {
        ? > k 0 { ( string_push_str o `, ` ) } {}
        ( string_push_int o ( vec_at [i] . a jr k ) )
        = k + k 1
    }
    ( string_push_str o `], ` )
    ( string_push_int o . a nextG )
    ( string_push_str o `⟩` )
}

// Render `Drops.lean` for all validated functions in `fns`.
// The blocks of a `D.CFG`, as `⟨[ops], [succs], isRet⟩, …` (no brackets).
@ __tv_emit_blocks String o ( Vec TvBlock ) cfg → v {
    : i nb ( vec_len [TvBlock] cfg )
    : ~ i bi 0
    ~ < bi nb {
        ? > bi 0 { ( string_push_str o `, ` ) } {}
        : TvBlock blk ( vec_at [TvBlock] cfg bi )
        ( string_push_str o `⟨[` )
        : i no ( vec_len [TvOp] . blk ops )
        : ~ i oi 0
        ~ < oi no {
            ? > oi 0 { ( string_push_str o `, ` ) } {}
            ( _tv_emit_op o ( vec_at [TvOp] . blk ops oi ) )
            = oi + oi 1
        }
        ( string_push_str o `], [` )
        : i ns ( vec_len [i] . blk succs )
        : ~ i si 0
        ~ < si ns {
            ? > si 0 { ( string_push_str o `, ` ) } {}
            ( string_push_int o ( vec_at [i] . blk succs si ) )
            = si + si 1
        }
        ( string_push_str o `], ` )
        ( string_push_str o ? . blk is_ret `true` `false` )
        ( string_push_str o `⟩` )
        = bi + bi 1
    }
}

// The bound Lean's elaborator needs for a long `dropCFGs` literal
// (AGORA-1082), 0 for none. Past about 2400 elements that differ, Lean
// recurses about three deep an element of the literal, whatever lists they
// are in (one block of 3000 operations, or 40 blocks of 100), and stops at
// its default bound (`maxRecDepth` 512) with "maximum recursion depth has
// been reached" before any check. The elements are counted by their commas
// (a struct's fields count too: more than needed, which costs nothing), and
// the bound is 4 × the count + 512, on the definition alone
// (`set_option … in`). It limits the elaborator's recursion only; a literal
// of at most 2000 commas keeps the file it had.
@ _tv_drops_depth String body → i {
    : ( Slice u ) t ( slice_of_str ( string_data body ) )
    : i n ( slice_len [u] t )
    : ~ i c 0
    : ~ i k 0
    ~ < k n { ? == ( slice_byte t k ) 44 { = c + c 1 } {} = k + k 1 }
    ? <= c 2000 { ^ 0 } {}
    ^ + * 4 c 512
}

// ── The slot map (AGORA-1100, step 2b) ──────────────────────────────────
//
// D's simulation reads a slot as the A2 variable of its number
// (formal/D/Tie.lean), so each validated graph is emitted with a map from its
// slots to A2's variables (`D.SlotMap`, formal/D/Rename.lean). A slot is
// tied to its core-IR variable through nurlc's `--slot-names` notes (an
// alloca: `; nurl.slot %rN name line|param`) or its parameter's name (an
// owning parameter's slot), and the core variable to A2's as the term in
// Program.lean numbers them (tolean.nu's `tolean_num`, AGORA-1127: a
// parameter keeps its id, the result is variable `np`, any other variable
// is its id + 1, a closure's code is numbered afresh). A slot tied to none
// (a register, or a note that names no variable once) is given a number of
// its own past the term's `nvars`, so it names no variable of A2's and the
// map has no repeats; `D.Lowers` checks the latter in the kernel. An
// assumed function's stub has no variables (`nvars := 0`): each of its
// slots gets a number of its own. A function with no one numbering (a
// cursor split at its `assign`, `A2Num.split`) or no term in Program.lean
// has no map.

// Core variable `kind` (0 a parameter, 1 a binding) named `nm`, at line
// `line` (-1: any), if exactly one: its id; else -1.
@ __tv_core_var_of CoreFn cf i kind s nm i line → i {
    : ~ i hit -1
    : ~ i nhit 0
    : i nv ( vec_len [i] . cf vids )
    : ~ i vi 0
    ~ < vi nv {
        : CoreVar cv ( vec_at [CoreVar] . cf vars ( vec_at [i] . cf vrec vi ) )
        ? & & == . cv kind kind != 0 ( nurl_str_eq ( string_data . cv name ) nm ) | < line 0 == . cv line line {
            = hit . cv id
            = nhit + nhit 1
        } {}
        = vi + vi 1
    }
    ? == nhit 1 { ^ hit } {}
    ^ -1
}

// The core variable of `cf`'s capture `k` (kind 3, in order); -1: none.
@ __tv_core_capture CoreFn cf i k → i {
    : ~ i n 0
    : ~ i vi 0
    ~ < vi ( vec_len [i] . cf vids ) {
        : CoreVar cv ( vec_at [CoreVar] . cf vars ( vec_at [i] . cf vrec vi ) )
        ? == . cv kind 3 {
            ? == n k { ^ . cv id } {}
            = n + n 1
        } {}
        = vi + vi 1
    }
    ^ -1
}

// Core temporary `id` (kind 2) of `cf`, recorded at line `line`: its id;
// else -1.
@ __tv_core_tmp_of CoreFn cf i id i line → i {
    ? | < id 0 < line 0 { ^ -1 } {}
    : i nv ( vec_len [i] . cf vids )
    : ~ i vi 0
    ~ < vi nv {
        : CoreVar cv ( vec_at [CoreVar] . cf vars ( vec_at [i] . cf vrec vi ) )
        ? == . cv id id {
            ? & == . cv kind 2 == . cv line line { ^ id } {}
            ^ -1
        } {}
        = vi + vi 1
    }
    ^ -1
}

// The core variable slot key `key` stands for in function `lf` / `cf`; -1: none.
// (AGORA-1250) A register's slot key `r%rN` that nurlc notes `%rN ^<pos>
// <line>` (`__nurl_sinkstr`'s copy for argument `pos` of a call on source
// line `line`): line * 1024 + pos; -1 for any other key.
@ __tv_copy_note String key LlFn lf → i {
    ? | < ( string_len key ) 2 ! ( string_starts_with key `r` ) { ^ -1 } {}
    : String rest ( string_substr key 1 - ( string_len key ) 1 )
    : i ns ( vec_len [String] . lf slots )
    : ~ i k 0
    ~ < k ns {
        : ( Vec String ) w ( string_split ( vec_at [String] . lf slots k ) ` ` )
        ? & & == ( vec_len [String] w ) 3 ( string_eq ( vec_at [String] w 0 ) rest ) ( string_starts_with ( vec_at [String] w 1 ) `^` ) {
            : s pw ( string_data ( vec_at [String] w 1 ) )
            : i pos ( _tv_parse_uint ( nurl_str_slice pw 1 - ( nurl_str_len pw ) 1 ) )
            : i ln ( _tv_parse_uint ( string_data ( vec_at [String] w 2 ) ) )
            ? | | < pos 0 >= pos 1024 < ln 0 { ^ -1 } {}
            ^ + * ln 1024 pos
        } {}
        = k + k 1
    }
    ^ -1
}

@ __tv_key_var String key LlFn lf CoreFn cf → i {
    ? == 0 ( string_len key ) { ^ -1 } {}
    : String rest ( string_substr key 1 - ( string_len key ) 1 )
    // (AGORA-1874: `c<k>`, a closure's capture k: the k-th of the core IR's)
    ? ( string_starts_with key `c` ) { ^ ( __tv_core_capture cf ( _tv_parse_uint ( string_data rest ) ) ) } {}
    ? ( string_starts_with key `p` ) {
        // (nurlc writes the parameter `x` as `%.x`)
        : String nm ? ( string_starts_with rest `%.` ) ( string_substr rest 2 - ( string_len rest ) 2 ) ( string_clone rest )
        ^ ( __tv_core_var_of cf 0 ( string_data nm ) -1 )
    } {}
    : i ns ( vec_len [String] . lf slots )
    : ~ i k 0
    ~ < k ns {
        : ( Vec String ) w ( string_split ( vec_at [String] . lf slots k ) ` ` )
        ? & == ( vec_len [String] w ) 3 ( string_eq ( vec_at [String] w 0 ) rest ) {
            : s nm ( string_data ( vec_at [String] w 1 ) )
            // (`#<id> <line>`: a call's result bound to core temporary <id>,
            // which nurlc names by its id - a temporary has no name, and a
            // line may hold several: AGORA-1195. Taken only for a temporary
            // of that line, and only from a register's slot.)
            ? & ( string_starts_with key `r` ) & > ( nurl_str_len nm ) 1 == ( nurl_str_get nm 0 ) 35 {
                : i tid ( _tv_parse_uint ( nurl_str_slice nm 1 - ( nurl_str_len nm ) 1 ) )
                : i tln ( _tv_parse_uint ( string_data ( vec_at [String] w 2 ) ) )
                ^ ( __tv_core_tmp_of cf tid tln )
            } {}
            : s third ( string_data ( vec_at [String] w 2 ) )
            ? != 0 ( nurl_str_eq third `param` ) { ^ ( __tv_core_var_of cf 0 nm -1 ) } {}
            : i ln ( _tv_parse_uint third )
            ? < ln 0 { ^ -1 } {}
            ^ ( __tv_core_var_of cf 1 nm ln )
        } {}
        = k + k 1
    }
    ^ -1
}

// The slot maps of a module's functions, parallel to its results: `maps`
// per function the term's variable count `nv` first, then each slot's
// number (empty: none); `prog` per function its index in A2's `Prog`
// (-1: none); `offs` and `stub` per function of the term where its
// definition starts (the text's end last) and whether it is assumed
// (shape.nu's `FnVars`).
: TvMaps {
    ( Vec ( Vec i ) ) maps
    ( Vec i ) prog
    ( Vec i ) offs
    ( Vec b ) stub
}

// Per function of `res` (parallel to it): its map, empty for a function not
// validated or with no one numbering in the term of Program.lean `ptext`,
// and its index in the term. All empty when the core IR does not read.
@ tv_slot_maps ( Vec TvFnRes ) res LlMod lm s core_text s ptext → TvMaps {
    : ( Vec ( Vec i ) ) out ( vec_new [( Vec i )] )
    : ( Vec i ) prog ( vec_new [i] )
    : i nr ( vec_len [TvFnRes] res )
    // (the module the translation makes of the core IR, numbered as
    // Program.lean's `def fn<p>` are, the library functions it takes in
    // included, and a state over it: the numbering is made from them, not
    // from the term)
    : ~ b filled F
    // (AGORA-1305: as the term was made, reading library bodies where it
    // assumes nothing)
    : b bodies < ( nurl_str_find ptext `\ndef assumed ` ) 0
    : ~ TlMod m ?? ( tolean_mod_settled core_text bodies filled ) {
        T x → x
        F _ → {
            : ~ i e 0
            ~ < e nr {
                ( vec_push [( Vec i )] out ( vec_new [i] ) )
                ( vec_push [i] prog -1 )
                = e + e 1
            }
            ^ @ TvMaps { out prog ( vec_new [i] ) ( vec_new [b] ) }
        }
    }
    : ~ TlSt t ( tolean_st m )
    : FnVars fv ( cert_fn_nvars ptext )
    : i nfv ( vec_len [i] . fv nvars )
    : ( HashMap String i ) cidx ( map_new [String i] )
    : i nc ( vec_len [CoreFn] . . m ir fns )
    : ~ i k 0
    ~ < k nc {
        : String ln ( tv_ll_name ( string_data . ( vec_at [CoreFn] . . m ir fns k ) name ) )
        ( ll_map_set cidx ( string_data ln ) k )
        = k + k 1
    }
    : ( HashMap String i ) lidx ( map_new [String i] )
    : i nl ( vec_len [LlFn] . lm fns )
    = k 0
    ~ < k nl { ( ll_map_set lidx ( string_data . ( vec_at [LlFn] . lm fns k ) name ) k ) = k + k 1 }
    = k 0
    ~ < k nr {
        : TvFnRes r ( vec_at [TvFnRes] res k )
        : ( Vec i ) mp ( vec_new [i] )
        // (a `.ctl` body's or a simd tier's core function is its function's)
        : i ci ( ll_map_get cidx ( string_data ( tv_def_of ( string_data . r name ) ) ) )
        : i li ( ll_map_get lidx ( string_data . r name ) )
        // (its index in A2's `Prog`, and its term's `nvars`)
        : ~ i p -1
        ? >= ci 0 { = p ( tolean_prog_ix m ( string_data . ( vec_at [CoreFn] . . m ir fns ci ) name ) ) } {}
        : ~ i nv -1
        ? & >= p 0 < p nfv { = nv ( vec_at [i] . fv nvars p ) } {}
        ? & & & == . r status 0 >= li 0 >= p 0 >= nv 0 {
            : b stub ( vec_at [b] . fv stub p )
            ? & & ! filled ! stub ( tolean_is_closure m p ) {
                ( tolean_fill m )
                = t ( tolean_st m )
                = filled T
            } {}
            : A2Num an ( tolean_num m t p nv stub )
            ? ! . an split {
                : CoreFn cf ( vec_at [CoreFn] . . m ir fns ci )
                : LlFn lf ( vec_at [LlFn] . lm fns li )
                ( vec_push [i] mp nv )
                : ~ i fresh nv
                : ( HashMap String i ) used ( map_new [String i] )
                : i nsk ( vec_len [String] . r slot_keys )
                // (AGORA-1250) the buffers the translation makes for nurlc's
                // `__nurl_sinkstr` copies, read only where a note names one
                : ~ ( Vec i ) scp ( vec_new [i] )
                : ~ b scp_read F
                : ~ i si 0
                ~ < si nsk {
                    : i cv ( __tv_key_var ( vec_at [String] . r slot_keys si ) lf cf )
                    : i q ( core_bsearch . an ids cv )
                    : ~ i v -1
                    ? >= q 0 { = v ( vec_at [i] . an a2 q ) } {}
                    // (AGORA-1874: a lent capture the environment holds is read
                    // out of A2's parameter 0, the environment: one that is all
                    // of it has that slot; one of several has none of its own)
                    ? & ( string_starts_with ( vec_at [String] . r slot_keys si ) `c` ) ( tv_vec_has_i . an env_held cv ) { = v ? == 1 ( vec_len [i] . an env_held ) 0 -1 } {}
                    // (AGORA-1250) a register nurlc notes `^<pos> <line>`: the
                    // copy it hands argument `pos` of the call on source line
                    // `line`, the term's buffer of the call's own
                    : i cpl ( __tv_copy_note ( vec_at [String] . r slot_keys si ) lf )
                    ? >= cpl 0 {
                        ? ! scp_read { = scp ( tolean_sink_copies m p ) = scp_read T } {}
                        : i ncp / ( vec_len [i] scp ) 3
                        : ~ i ck 0
                        : ~ i hits 0
                        : ~ i cvv -1
                        ~ < ck ncp {
                            ? & == ( vec_at [i] scp * ck 3 ) / cpl 1024 == ( vec_at [i] scp + * ck 3 1 ) % cpl 1024 {
                                = cvv ( vec_at [i] scp + * ck 3 2 )
                                = hits + hits 1
                            } {}
                            = ck + ck 1
                        }
                        // (one call per line and position: two would be ambiguous)
                        ? == hits 1 { = v cvv } {}
                    } {}
                    // (AGORA-1259) the value a `ret` hands back: A2's result
                    // variable, the one past the parameters (`D.Tie`'s
                    // `fn.params.length`; a closure's code numbers its
                    // parameters otherwise, and gets none here; an assumed
                    // stub has no variables, its slots all fresh from 0,
                    // which the result's number would meet - review of
                    // github#2863)
                    ? & & ! stub ( string_eq ( vec_at [String] . r slot_keys si ) ( string_from `res` ) ) ! ( string_starts_with . cf name `__closure_` ) {
                        = v . cf np
                        // (AGORA-1286: past the owner cell of a function
                        // read through one)
                        ? ( tolean_dyncell m p ) { = v + . cf np 1 } {}
                    } {}
                    : String vk ( string_new )
                    ( string_push_int vk v )
                    ? | < v 0 ( ll_map_has used ( string_data vk ) ) {
                        = v fresh
                        = fresh + fresh 1
                    } {
                        ( ll_map_set used ( string_data vk ) 1 )
                    }
                    ( vec_push [i] mp v )
                    = si + si 1
                }
            } {}
        } {}
        ( vec_push [( Vec i )] out mp )
        ( vec_push [i] prog p )
        = k + k 1
    }
    ^ @ TvMaps { out prog ( vec_clone [i] . fv offs ) ( vec_clone [b] . fv stub ) }
}

// `maps`: tv_slot_maps's, parallel to `fns`, or empty for none. With a map
// for every function emitted, Drops.lean also states each graph in A2's
// numbering (`drops_lowered`). With `maps` it then states `emb`: the
// functions' embeddings (tv_embed.nu's `te_emit_lean`; empty: none). With
// `emb_thm` it states them (`drops_embedded`), which reads Program.lean's
// term, D.EmbCert and `dropMaps`; there a graph with no map has one with no
// slot, which no record reads.
@ tv_emit_drops_lean ( Vec TvFnRes ) fns ( Vec ( Vec i ) ) maps String emb b emb_thm b fast → String {
    : String o ( string_with_cap 4096 )
    : b with_maps == ( vec_len [( Vec i )] maps ) ( vec_len [TvFnRes] fns )
    : ~ b maps_all with_maps
    : i nf0 ( vec_len [TvFnRes] fns )
    : ~ i f0 0
    ~ < f0 nf0 {
        ? & with_maps & == . ( vec_at [TvFnRes] fns f0 ) status 0 == 0 ( vec_len [i] ( vec_at [( Vec i )] maps f0 ) ) { = maps_all F } {}
        = f0 + f0 1
    }
    : b with_emb & with_maps > ( string_len emb ) 0
    ( string_push_str o ? & with_emb emb_thm `import Program\nimport D.EmbCert\n\n` `import D.Rename\n\n` )
    ( string_push_str o `namespace Cert\n\n` )
    : String body ( string_with_cap 4096 )
    : i nf ( vec_len [TvFnRes] fns )
    : ~ b first_fn T
    : String mbody ( string_with_cap 1024 )
    : ~ i fi 0
    ~ < fi nf {
        : TvFnRes r ( vec_at [TvFnRes] fns fi )
        ? == . r status 0 {
            ? ! first_fn { ( string_push_str body `,\n` ) } {}
            = first_fn F
            ( string_push_str body `  -- ` )
            ( string_push_str body ( string_data . r name ) )
            ( string_push_char body 10 )
            ( string_push_str body `  ⟨` )
            ( string_push_int body . r n_slots )
            ( string_push_str body `, [` )
            ( __tv_emit_blocks body . r cfg )
            ( string_push_str body `], [` )
            : i ni ( vec_len [TvAbs] . r invs )
            : ~ i ii 0
            ~ < ii ni {
                ? > ii 0 { ( string_push_str body `, ` ) } {}
                ( __tv_emit_abs body ( vec_at [TvAbs] . r invs ii ) )
                = ii + ii 1
            }
            ( string_push_str body `]⟩` )
            ? with_maps {
                : ( Vec i ) mp ( vec_at [( Vec i )] maps fi )
                ? > ( vec_len [i] mp ) 0 {
                    ? > ( string_len mbody ) 0 { ( string_push_str mbody `,\n` ) } {}
                    ( string_push_str mbody `  ⟨` )
                    ( string_push_int mbody ( vec_at [i] mp 0 ) )
                    ( string_push_str mbody `, [` )
                    : i nm ( vec_len [i] mp )
                    : ~ i mi 1
                    ~ < mi nm {
                        ? > mi 1 { ( string_push_str mbody `, ` ) } {}
                        ( string_push_int mbody ( vec_at [i] mp mi ) )
                        = mi + mi 1
                    }
                    ( string_push_str mbody `]⟩` )
                } {
                    ? > ( string_len mbody ) 0 { ( string_push_str mbody `,\n` ) } {}
                    ( string_push_str mbody `  -- (no map: no record reads it)\n  ⟨0, []⟩` )
                }
            } {}
        } {}
        = fi + fi 1
    }
    : i depth ( _tv_drops_depth body )
    ? > depth 0 {
        ( string_push_str o `set_option maxRecDepth ` )
        ( string_push_int o depth )
        ( string_push_str o ` in\n` )
    } {}
    // (the kernel reads the graphs; only `native_decide` runs code of them,
    // so elsewhere Lean does not compile them)
    ( string_push_str o ? fast `private def dropCFGs : List D.FnCFG := [\n` `private noncomputable def dropCFGs : List D.FnCFG := [\n` )
    ( string_push_str o ( string_data body ) )
    ( string_push_str o `\n]\n\n` )
    ? fast {
        ( string_push_str o `private theorem drops_ok : D.checkCFGs dropCFGs = true := by native_decide\n\n` )
    } {
        ( string_push_str o `private theorem drops_ok : D.checkCFGs dropCFGs = true := by decide +kernel\n\n` )
    }
    // Both halves: every path to a return runs safely and leak-free, and
    // no finite execution (one stopping at a panic, in an `unreachable`
    // block, or never returning) takes a failing step.
    ( string_push_str o `theorem drops_safe :\n` )
    ( string_push_str o `    (∀ f ∈ dropCFGs, ∀ ops, D.PathIn f.cfg 0 ops → D.runJC ops D.JState.init = true) ∧\n` )
    ( string_push_str o `    (∀ f ∈ dropCFGs, ∀ ops, D.PathPre f.cfg 0 ops → D.runJCPre ops D.JState.init = true) :=\n` )
    ( string_push_str o `  ⟨D.checkCFGs_sound dropCFGs drops_ok, D.checkCFGs_prefix_sound dropCFGs drops_ok⟩\n\n` )
    ( string_push_str o `#print axioms drops_safe\n\n` )
    // (AGORA-1100) each graph read through its map to A2's variables, for
    // `drops_lowered` and the embeddings' records
    ? | maps_all & with_emb emb_thm {
        // (the same bound as dropCFGs', for a long map literal)
        : i mdepth ( _tv_drops_depth mbody )
        ? > mdepth 0 {
            ( string_push_str o `set_option maxRecDepth ` )
            ( string_push_int o mdepth )
            ( string_push_str o ` in\n` )
        } {}
        ( string_push_str o ? fast `private def dropMaps : List D.SlotMap := [\n` `private noncomputable def dropMaps : List D.SlotMap := [\n` )
        ( string_push_str o ( string_data mbody ) )
        ( string_push_str o `\n]\n\n` )
    } {}
    ? maps_all {
        ( string_push_str o ? fast `private theorem maps_ok : dropMaps.all D.Lowers = true := by native_decide\n\n` `private theorem maps_ok : dropMaps.all D.Lowers = true := by decide +kernel\n\n` )
        ( string_push_str o `theorem drops_lowered :\n` )
        ( string_push_str o `    ∀ p ∈ dropCFGs.zip dropMaps,\n` )
        ( string_push_str o `      (∀ ops, D.PathIn (p.1.cfg.ren p.2.φ) 0 ops → D.runJC ops D.JState.init = true) ∧\n` )
        ( string_push_str o `      (∀ ops, D.PathPre (p.1.cfg.ren p.2.φ) 0 ops → D.runJCPre ops D.JState.init = true) :=\n` )
        ( string_push_str o `  D.checkCFGs_lowered dropCFGs dropMaps drops_ok maps_ok\n\n` )
        ( string_push_str o `#print axioms drops_lowered\n\n` )
    } {}
    ? with_emb { ( string_push_str o ( string_data emb ) ) } {}
    ( string_push_str o `end Cert\n` )
    ^ o
}

// ── Refutation: a concrete failing run, for the kernel (AGORA-1056) ──
//
// When the checker refuses a function, it hands Lean the graph it read and a
// run along it that fails (`D.refutesPre` / `D.refutesRet`), so the refusal
// is the kernel's too. The run is found by simulating `D.stepJC` exactly
// (this is a search, not a proof: Lean re-runs the steps it names).

: TvC {
    // slot -> block (-1: none), slot -> flag
    ( Vec i ) val
    ( Vec b ) flg
    i next
    ( Vec i ) live
    ( Vec i ) lent
    // journal, head first: (slot, flag slot)
    ( Vec i ) jrs
    ( Vec i ) jrf
}

: TvRef {
    // 0 none, 1 a failing prefix (`refutesPre bs k`), 2 a failing return
    // (`refutesRet bs`), 3 a protected block handed on (`refutesKeep prot bs k`)
    i kind
    // the blocks after the entry
    ( Vec i ) bs
    i k
}

@ __tvc_clone TvC c → TvC {
    ^ @ TvC { ( vec_clone [i] . c val ) ( vec_clone [b] . c flg ) . c next ( vec_clone [i] . c live ) ( vec_clone [i] . c lent ) ( vec_clone [i] . c jrs ) ( vec_clone [i] . c jrf ) }
}

@ __tvc_grow inout TvC c i s → v {
    ~ <= ( vec_len [i] . c val ) s { ( vec_push [i] . c val -1 ) ( vec_push [b] . c flg F ) }
}

@ __tvc_val TvC c i s → i { ? >= s ( vec_len [i] . c val ) { ^ -1 } {} ^ ( vec_at [i] . c val s ) }

@ __tvc_flg TvC c i s → b { ? >= s ( vec_len [b] . c flg ) { ^ F } {} ^ ( vec_at [b] . c flg s ) }

// Erase the first `x` from `v`; F when it is not there.
@ __tvc_erase ( Vec i ) v i x → b {
    : i n ( vec_len [i] v )
    : ~ i k 0
    ~ < k n {
        ? == ( vec_at [i] v k ) x {
            : ~ i j k
            ~ < + j 1 n { ( vec_set [i] v j ( vec_at [i] v + j 1 ) ) = j + j 1 }
            : ?i _p ( vec_pop [i] v )
            ^ T
        } {}
        = k + k 1
    }
    ^ F
}

@ __tvc_prepend ( Vec i ) v i x → v {
    ( vec_push [i] v x )
    : ~ i j - ( vec_len [i] v ) 1
    ~ > j 0 { ( vec_set [i] v j ( vec_at [i] v - j 1 ) ) = j - j 1 }
    ( vec_set [i] v 0 x )
}

// Release the block slot `s` holds: F when it holds none or one not live.
@ __tvc_release inout TvC c i s → b {
    : i b0 ( __tvc_val c s )
    ? < b0 0 { ^ F } {}
    ^ ( __tvc_erase . c live b0 )
}

// One step of `D.stepJC`; F when it fails.
@ tvc_step inout TvC c TvOp op → b {
    : i k . op kind
    : i s . op a
    ( __tvc_grow c s )
    ? == k OP_NEW {
        ( vec_set [i] . c val s . c next ) ( vec_set [b] . c flg s T )
        ( __tvc_prepend . c live . c next )
        = . c next + . c next 1
        ^ T
    } {}
    ? == k OP_PUT { ( vec_set [i] . c val s -1 ) ( vec_set [b] . c flg s F ) ^ T } {}
    ? == k OP_LENT {
        ( vec_set [i] . c val s . c next ) ( vec_set [b] . c flg s F )
        ( __tvc_prepend . c lent . c next )
        = . c next + . c next 1
        ^ T
    } {}
    ? | == k OP_CLR == k OP_DROP {
        ? ! ( __tvc_flg c s ) { ^ T } {}
        ? ! ( __tvc_release c s ) { ^ F } {}
        ? == k OP_CLR { ( vec_set [b] . c flg s F ) } {}
        ^ T
    } {}
    ? | == k OP_SINK == k OP_DROPFORCE { ^ ( __tvc_release c s ) } {}
    ? == k OP_COPY {
        : i src . op b
        : i v ( __tvc_val c src )
        : b fl ( __tvc_flg c src )
        ( vec_set [i] . c val s v ) ( vec_set [b] . c flg s fl )
        ^ T
    } {}
    ? == k OP_OFF { ( vec_set [b] . c flg s F ) ^ T } {}
    ? == k OP_READ {
        : i b0 ( __tvc_val c s )
        ? < b0 0 { ^ T } {}
        ^ | ( tv_vec_has_i . c live b0 ) ( tv_vec_has_i . c lent b0 )
    } {}
    ? == k OP_JPUSH {
        ? ( tv_vec_has_i . c jrs s ) { ^ F } {}
        ( __tvc_prepend . c jrs s ) ( __tvc_prepend . c jrf . op b )
        ^ T
    } {}
    ? == k OP_JFORGET {
        : ( Vec i ) ns ( vec_new [i] )
        : ( Vec i ) nf ( vec_new [i] )
        : i nj ( vec_len [i] . c jrs )
        : ~ i j 0
        ~ < j nj {
            ? != ( vec_at [i] . c jrs j ) s { ( vec_push [i] ns ( vec_at [i] . c jrs j ) ) ( vec_push [i] nf ( vec_at [i] . c jrf j ) ) } {}
            = j + j 1
        }
        = . c jrs ns
        = . c jrf nf
        ^ T
    } {}
    // panicPt: drainJ — every entry whose flag is set releases its slot's
    // block exactly once, and nothing stays live
    : ( Vec i ) lv ( vec_clone [i] . c live )
    : i nj ( vec_len [i] . c jrs )
    : ~ i j 0
    ~ < j nj {
        : i js ( vec_at [i] . c jrs j )
        : i jf ( vec_at [i] . c jrf j )
        ? ( __tvc_flg c jf ) {
            : i b0 ( __tvc_val c js )
            ? < b0 0 { ^ F } {}
            ? ! ( __tvc_erase lv b0 ) { ^ F } {}
        } {}
        = j + j 1
    }
    ^ == 0 ( vec_len [i] lv )
}

@ __tvc_init → TvC {
    ^ @ TvC { ( vec_new [i] ) ( vec_new [b] ) 0 ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) }
}

// `D.handsOn`: does `op` in block `bi` hand on a protected slot's live block?
@ __tvc_hands_on ( Vec i ) prot_s ( Vec ( Vec i ) ) prot_b i bi TvC c TvOp op → b {
    ? ! | | == . op kind OP_OFF == . op kind OP_CLR == . op kind OP_SINK { ^ F } {}
    : i s . op a
    : i np ( vec_len [i] prot_s )
    : ~ b hit F
    : ~ i k 0
    ~ < k np {
        ? & == ( vec_at [i] prot_s k ) s ! ( tv_vec_has_i ( vec_at [( Vec i )] prot_b k ) bi ) { = hit T } {}
        = k + k 1
    }
    ? ! hit { ^ F } {}
    ? ! ( __tvc_flg c s ) { ^ F } {}
    : i b0 ( __tvc_val c s )
    ^ & >= b0 0 ( tv_vec_has_i . c live b0 )
}

// Depth-first search for a failing run from block `bi` (state `c` on entry,
// `path` the blocks so far). Each block at most twice on a path; `budget`
// bounds the blocks simulated in all.
@ __tv_ref_dfs ( Vec TvBlock ) cfg ( Vec i ) prot_s ( Vec ( Vec i ) ) prot_b i bi TvC c0 ( Vec i ) path ( Vec i ) cnt inout i budget inout TvRef out → b {
    ? | <= budget 0 | >= bi ( vec_len [TvBlock] cfg ) > ( vec_len [i] path ) 96 { ^ F } {}
    = budget - budget 1
    : TvBlock blk ( vec_at [TvBlock] cfg bi )
    : ~ TvC c ( __tvc_clone c0 )
    : i no ( vec_len [TvOp] . blk ops )
    : ~ i oi 0
    ~ < oi no {
        ? ( __tvc_hands_on prot_s prot_b bi c ( vec_at [TvOp] . blk ops oi ) ) {
            : ( Vec i ) bs ( vec_clone [i] path )
            ( vec_push [i] bs bi )
            = out @ TvRef { 3 bs + oi 1 }
            ^ T
        } {}
        ? ! ( tvc_step c ( vec_at [TvOp] . blk ops oi ) ) {
            : ( Vec i ) bs ( vec_clone [i] path )
            ( vec_push [i] bs bi )
            = out @ TvRef { 1 bs + oi 1 }
            ^ T
        } {}
        = oi + oi 1
    }
    : i ns ( vec_len [i] . blk succs )
    ? == ns 0 {
        ? & . blk is_ret | > ( vec_len [i] . c live ) 0 > ( vec_len [i] . c jrs ) 0 {
            : ( Vec i ) bs ( vec_clone [i] path )
            ( vec_push [i] bs bi )
            = out @ TvRef { 2 bs 0 }
            ^ T
        } {}
        ^ F
    } {}
    ( vec_push [i] path bi )
    ( vec_set [i] cnt bi + ( vec_at [i] cnt bi ) 1 )
    : ~ i si 0
    ~ < si ns {
        : i nx ( vec_at [i] . blk succs si )
        ? & < nx ( vec_len [i] cnt ) < ( vec_at [i] cnt nx ) 2 {
            ? ( __tv_ref_dfs cfg prot_s prot_b nx c path cnt budget out ) { ^ T } {}
        } {}
        = si + si 1
    }
    : ?i _p ( vec_pop [i] path )
    ( vec_set [i] cnt bi - ( vec_at [i] cnt bi ) 1 )
    ^ F
}

// A failing run of `cfg` from its entry, or kind 0.
@ tv_refute ( Vec TvBlock ) cfg ( Vec i ) prot_s ( Vec ( Vec i ) ) prot_b → TvRef {
    : ~ TvRef out @ TvRef { 0 ( vec_new [i] ) 0 }
    ? == 0 ( vec_len [TvBlock] cfg ) { ^ out } {}
    : ( Vec i ) cnt ( vec_new [i] )
    : ~ i k 0
    ~ < k ( vec_len [TvBlock] cfg ) { ( vec_push [i] cnt 0 ) = k + k 1 }
    : ~ i budget 200000
    : b _f ( __tv_ref_dfs cfg prot_s prot_b 0 ( __tvc_init ) ( vec_new [i] ) cnt budget out )
    ^ out
}

// `Refute.lean`: for every refused function, its graph and the kernel's
// check that a run of it fails, hence that no invariants make `checkCFG`
// accept it. A refusal with no run found is a comment (`-- unrefuted:`).
@ tv_emit_refute_lean ( Vec TvFnRes ) fns → String {
    : String o ( string_with_cap 4096 )
    ( string_push_str o `import D.Path\n\nnamespace Refute\n\n` )
    : i nf ( vec_len [TvFnRes] fns )
    : ~ i fi 0
    : ~ i nr 0
    ~ < fi nf {
        : TvFnRes r ( vec_at [TvFnRes] fns fi )
        ? & == . r status 2 > ( vec_len [TvBlock] . r cfg ) 0 {
            : TvRef rf ( tv_refute . r cfg . r prot_s . r prot_b )
            ? == . rf kind 0 {
                ( string_push_str o `-- unrefuted: ` )
                ( string_push_str o ( string_data . r reason ) )
                ( string_push_char o 10 )
            } {
                : String id ( string_from `f` )
                ( string_push_int id nr )
                = nr + nr 1
                ( string_push_str o `-- ` )
                ( string_push_str o ( string_data . r reason ) )
                ( string_push_str o `\ndef cfg_` ) ( string_push_str o ( string_data id ) )
                ( string_push_str o ` : D.CFG := [` )
                ( __tv_emit_blocks o . r cfg )
                ( string_push_str o `]\n\n` )
                ? == . rf kind 3 {
                    ( string_push_str o `def prot_` ) ( string_push_str o ( string_data id ) )
                    ( string_push_str o ` : D.Prot := [` )
                    : i npr ( vec_len [i] . r prot_s )
                    : ~ i pk 0
                    ~ < pk npr {
                        ? > pk 0 { ( string_push_str o `, ` ) } {}
                        ( string_push_char o 40 )
                        ( string_push_int o ( vec_at [i] . r prot_s pk ) )
                        ( string_push_str o `, [` )
                        : ( Vec i ) pbl ( vec_at [( Vec i )] . r prot_b pk )
                        : ~ i pj 0
                        ~ < pj ( vec_len [i] pbl ) {
                            ? > pj 0 { ( string_push_str o `, ` ) } {}
                            ( string_push_int o ( vec_at [i] pbl pj ) )
                            = pj + pj 1
                        }
                        ( string_push_str o `])` )
                        = pk + pk 1
                    }
                    ( string_push_str o `]\n\n` )
                } {}
                ( string_push_str o `theorem refuted_` ) ( string_push_str o ( string_data id ) )
                ( string_push_str o ? == . rf kind 1 ` : D.refutesPre cfg_` ? == . rf kind 2 ` : D.refutesRet cfg_` ` : D.refutesKeep cfg_` )
                ( string_push_str o ( string_data id ) )
                ? == . rf kind 3 { ( string_push_str o ` prot_` ) ( string_push_str o ( string_data id ) ) } {}
                ( string_push_str o ` [` )
                : i nbs ( vec_len [i] . rf bs )
                // the blocks after the entry (the run starts in block 0)
                : ~ i bj 1
                ~ < bj nbs {
                    ? > bj 1 { ( string_push_str o `, ` ) } {}
                    ( string_push_int o ( vec_at [i] . rf bs bj ) )
                    = bj + bj 1
                }
                ( string_push_str o `]` )
                ? | == . rf kind 1 == . rf kind 3 { ( string_push_char o 32 ) ( string_push_int o . rf k ) } {}
                ( string_push_str o ` = true := by decide +kernel\n\n` )
                ? == . rf kind 3 {
                    // memory-safe, perhaps: the claim is the hand-on, not a failing step
                    ( string_push_str o `theorem hands_on_` ) ( string_push_str o ( string_data id ) )
                    ( string_push_str o ` : ∃ l, D.PathPre cfg_` ) ( string_push_str o ( string_data id ) )
                    ( string_push_str o ` 0 (l.map Prod.snd) ∧ D.runHandsOn prot_` ) ( string_push_str o ( string_data id ) )
                    ( string_push_str o ` l D.JState.init = true :=\n  D.refutesKeep_sound refuted_` ) ( string_push_str o ( string_data id ) )
                    ( string_push_str o `\n\n#print axioms hands_on_` ) ( string_push_str o ( string_data id ) )
                    ( string_push_str o `\n\n` )
                } {
                    ( string_push_str o `theorem no_witness_` ) ( string_push_str o ( string_data id ) )
                    ( string_push_str o ` : ∀ n invs, D.checkCFG n cfg_` ) ( string_push_str o ( string_data id ) )
                    ( string_push_str o ` invs = false :=\n  ` )
                    ( string_push_str o ? == . rf kind 1 `D.refutesPre_no_witness refuted_` `D.refutesRet_no_witness refuted_` )
                    ( string_push_str o ( string_data id ) )
                    ( string_push_str o `\n\n#print axioms no_witness_` ) ( string_push_str o ( string_data id ) )
                    ( string_push_str o `\n\n` )
                }
            }
        } {
            ? == . r status 2 {
                ( string_push_str o `-- unrefuted: ` )
                ( string_push_str o ( string_data . r reason ) )
                ( string_push_str o ` (no graph read)\n` )
            } {}
        }
        = fi + fi 1
    }
    ( string_push_str o `end Refute\n` )
    ^ o
}
