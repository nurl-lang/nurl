// tv_env.nu — the captures of a closure's body, for the drop validator (tv.nu)
//
// A closure's body reads its captures out of its environment, `%__env`:
//
//     %e = bitcast i8* %__env to ENV*
//     %p = getelementptr ENV, ENV* %e, i32 0, i32 K
//     %v = load T, T* %p
//     store T %v, T* %S
//
// The environment, or the frame that made the closure, owns such a value. The
// body gives it away only with a mark that tells the owner so, in one of three
// forms:
//
//   1. a taken mark beside the captures (`[N x i1]`, the last field):
//      `store i1 1, ptr %q`, %q the address of mark K - 1;
//   2. the drop flag of the frame's own slot, reached through a field of type
//      `i1*`: `store i1 0, i1* %f`;
//   3. a flag of the environment's own (an `i1` field), which its destructor
//      tests: `store i1 0, i1* %p`.
//
// So the mark is the capture's drop flag. The body is read with one of its own
// for each capture it marks: true where the value is loaded, false where the
// mark is written, and the value released under it at each return, where its
// owner takes it back. A value given away with no mark is then released twice,
// and one marked and not given away is released by nobody: tv.nu's walk and
// `D.checkCFG` find both, as they do for any owned slot. A capture the body
// marks nowhere is lent to it: read as a borrowed parameter of its own.
//
// Which capture a mark is of is read off the module, not taken on trust: a
// taken mark by its place, where the environment's destructors release a capture
// only past its own mark, a frame's flag where the environment is made (the
// slot whose value was captured is the one that flag guards), a flag of the
// environment's own in its destructor. Where a body does with its environment
// what is not written here, nothing is answered (`status` -1).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `util.nu`
$ `llvm_ir.nu`
$ `tv_core.nu`

: TvEnv {
    // 0: no capture the body may take over; 1: read as said above, `fn` the
    // body as read; -1: a mark that is not one of the forms
    i status
    LlFn fn
    // the registers that hold an owning capture as it is loaded: where it is lent
    // to the body its field in the environment (from 1), 0 where it is not known
    // whose it is
    ( HashMap String i ) caps
}

// The lines of a function, trimmed, in one list: their blocks, the line that
// defines each register, and the lines that name it.
: TvEnvLines {
    ( Vec String ) ls
    ( Vec i ) bl
    ( HashMap String i ) def
    ( HashMap String i ) use_ix
    ( Vec ( Vec i ) ) uses
}

@ __env_lines LlFn f → TvEnvLines {
    : ( Vec String ) ls ( vec_new [String] )
    : ( Vec i ) bl ( vec_new [i] )
    : ( HashMap String i ) def ( map_new [String i] )
    : ( HashMap String i ) use_ix ( map_new [String i] )
    : ( Vec ( Vec i ) ) uses ( vec_new [( Vec i )] )
    : ~ i bi 0
    ~ < bi ( vec_len [LlBlock] . f blocks ) {
        : LlBlock b ( vec_at [LlBlock] . f blocks bi )
        : ~ i li 0
        ~ < li ( vec_len [String] . b lines ) {
            : String t ( string_trim ( vec_at [String] . b lines li ) )
            : i k ( vec_len [String] ls )
            : String r ( ll_first_word ( string_data t ) )
            : b defines & ( ll_is_reg ( string_data r ) ) ( ll_at ( slice_of_str ( string_data t ) ) ( string_len r ) ` = ` )
            : ( Vec String ) rs ( vec_new [String] )
            ( ll_find_regs ( string_data t ) rs )
            : ~ i ri 0
            ~ < ri ( vec_len [String] rs ) {
                : s u ( string_data ( vec_at [String] rs ri ) )
                ? ! & == ri 0 defines {
                    : ~ i ix ( ll_map_get use_ix u )
                    ? < ix 0 {
                        = ix ( vec_len [( Vec i )] uses )
                        ( ll_map_set use_ix u ix )
                        ( vec_push [( Vec i )] uses ( vec_new [i] ) )
                    } {}
                    ( vec_push [i] ( vec_at [( Vec i )] uses ix ) k )
                } {}
                = ri + ri 1
            }
            ? defines { ( ll_map_set def ( string_data r ) k ) } {}
            ( vec_push [String] ls t )
            ( vec_push [i] bl bi )
            = li + li 1
        }
        = bi + bi 1
    }
    ^ @ TvEnvLines { ls bl def use_ix uses }
}

// The lines that name register `r`, its definition left out.
@ __env_uses TvEnvLines x s r → ( Vec i ) {
    : i ix ( ll_map_get . x use_ix r )
    ? < ix 0 { ^ ( vec_new [i] ) } {}
    ^ ( vec_clone [i] ( vec_at [( Vec i )] . x uses ix ) )
}

@ __env_line TvEnvLines x i k → s { ^ ( string_data ( vec_at [String] . x ls k ) ) }

// The line that defines `r`; `` where none does.
@ __env_def TvEnvLines x s r → String {
    : i k ( ll_map_get . x def r )
    ^ ? < k 0 ( string_new ) ( string_from ( __env_line x k ) )
}

// The number an index of a `getelementptr` is, `i32 N`; -1 for another.
@ __env_index String w → i {
    : String t ( string_trim w )
    ? ! ( string_starts_with t `i32 ` ) { ^ -1 } {}
    : ( Slice u ) d ( slice_of_str ( string_data t ) )
    : i n ( slice_len [u] d )
    ? | <= n 4 > n 12 { ^ -1 } {}
    : ~ i v 0
    : ~ i k 4
    ~ < k n {
        : i c ( slice_byte d k )
        ? ! ( ll_is_digit c ) { ^ -1 } {}
        = v + * v 10 - c 48
        = k + k 1
    }
    ^ v
}

// `%p = getelementptr ENV, … %e, i32 0, i32 K[, i32 J]`: the address of field
// K of the environment at `e`, or of element J of that field (-1: no J).
// `field` is -1 for any other line.
: TvEnvAddr {
    i field
    i elem
    String reg
}

@ __env_addr s line s e → TvEnvAddr {
    : TvEnvAddr no @ TvEnvAddr { -1 -1 ( string_new ) }
    : i q ( nurl_str_find line ` = getelementptr ` )
    ? < q 2 { ^ no } {}
    : ( Slice u ) t ( slice_of_str line )
    : ~ i a + q 17
    ? ( ll_at t a `inbounds ` ) { = a + a 9 } {}
    : ( Vec String ) ps ( ll_split_top t a ( slice_len [u] t ) )
    : i np ( vec_len [String] ps )
    ? | < np 4 > np 5 { ^ no } {}
    : String base ( ll_last_word ( string_data ( vec_at [String] ps 1 ) ) )
    ? | ! ( nc_is base e ) != 0 ( __env_index ( vec_at [String] ps 2 ) ) { ^ no } {}
    : i k ( __env_index ( vec_at [String] ps 3 ) )
    : i j ? == np 5 ( __env_index ( vec_at [String] ps 4 ) ) -1
    ? | < k 0 & == np 5 < j 0 { ^ no } {}
    ^ @ TvEnvAddr { k j ( ll_first_word line ) }
}

// The register `%e` of `%e = bitcast i8* %__env to …`, `env` the environment's;
// empty where there is none, or more than one.
@ __env_base TvEnvLines x s env → String {
    : ( Vec i ) us ( __env_uses x env )
    : String want ( string_from ` = bitcast i8* ` )
    ( string_push_str want env )
    ( string_push_str want ` to ` )
    : ~ String got ( string_new )
    : ~ i k 0
    ~ < k ( vec_len [i] us ) {
        : s l ( __env_line x ( vec_at [i] us k ) )
        : String r ( ll_first_word l )
        ? & ( ll_is_reg ( string_data r ) ) ( ll_at ( slice_of_str l ) ( string_len r ) ( string_data want ) ) {
            ? > ( string_len got ) 0 { ^ ( string_new ) } {}
            = got r
        } {}
        = k + k 1
    }
    ^ got
}

// The slot a value stored into an environment was loaded out of, through a
// copy made only where the slot lends it (`__nurl_cloneif_T`); for a capture
// held by pointer the slot itself.
@ __env_from_slot TvEnvLines x s val → String {
    : String d ( __env_def x val )
    ? ( string_contains d ` = alloca ` ) { ^ ( string_from val ) } {}
    : LlLoad p ( ll_parse_load ( string_data d ) )
    ? == . p status 1 { ^ ( string_clone . p ptr ) } {}
    : LlCall pc ( ll_parse_call ( string_data d ) )
    ? & & . pc has_args ( string_starts_with . pc callee `@__nurl_cloneif_` ) == ( vec_len [String] . pc raw_args ) 2 {
        : String of ( ll_last_word ( string_data ( vec_at [String] . pc raw_args 1 ) ) )
        : LlLoad q ( ll_parse_load ( string_data ( __env_def x ( string_data of ) ) ) )
        ? == . q status 1 { ^ ( string_clone . q ptr ) } {}
    } {}
    ^ ( string_new )
}

// Is slot `sl` released under the flag at `flag`, in a drop-if?
@ __env_guards TvEnvLines x s sl s flag → b {
    : ( Vec i ) us ( __env_uses x sl )
    : ~ i k 0
    ~ < k ( vec_len [i] us ) {
        : LlPair d ( ll_dropif ( __env_line x ( vec_at [i] us k ) ) )
        ? & == . d status 1 ( nc_is . d b sl ) {
            : LlPair g ( ll_load_flag ( string_data ( __env_def x ( string_data . d a ) ) ) )
            ? & == . g status 1 ( nc_is . g b flag ) { ^ T } {}
        } {}
        = k + k 1
    }
    ^ F
}

// The function that makes the environment of closure `name`, the one that names
// its vtable in a store; -1: none, or more than one. Every line of the module is read
// once, at the first question.
@ __env_maker TvCtx ctx LlMod m s name → i {
    ? == 0 ( map_len [String i] . ctx made_in ) {
        ( ll_map_set . ctx made_in `` 0 )
        : ~ i fi 0
        ~ < fi ( vec_len [LlFn] . m fns ) {
            : LlFn g ( vec_at [LlFn] . m fns fi )
            : ~ i bi 0
            ~ < bi ( vec_len [LlBlock] . g blocks ) {
                : LlBlock b ( vec_at [LlBlock] . g blocks bi )
                : ~ i li 0
                ~ < li ( vec_len [String] . b lines ) {
                    : s l ( string_data ( vec_at [String] . b lines li ) )
                    : i at ? ( __env_vt_store l ) ( nurl_str_find l `@__cenv_vt.` ) -1
                    ? >= at 0 {
                        : String c ( ll_first_word ( string_data ( string_substr ( string_from l ) + at 11 - - ( nurl_str_len l ) at 11 ) ) )
                        : i had ( ll_map_get . ctx made_in ( string_data c ) )
                        ( ll_map_set . ctx made_in ( string_data c ) ? | == had -1 == had fi fi -2 )
                    } {}
                    = li + li 1
                }
                = bi + bi 1
            }
            = fi + fi 1
        }
    } {}
    : i r ( ll_map_get . ctx made_in name )
    ^ ? < r 0 -1 r
}

// `store i64 ptrtoint (…`, by its first bytes: how a vtable is written.
@ __env_vt_store s l → b {
    : ( Slice u ) t ( slice_of_str l )
    ^ ( ll_at t ( ll_skip_ws t 0 ( slice_len [u] t ) ) `store i64 ptrtoint (` )
}

// Form 2: the field whose value the flag in field `ff` guards, read where the
// environment of closure `name` is made; -1 where that is not read.
@ __env_pair_made TvCtx ctx LlMod m s name i ff → i {
    : i fi ( __env_maker ctx m name )
    ? < fi 0 { ^ -1 } {}
    : LlFn g ( vec_at [LlFn] . m fns fi )
    : String vt ( string_from `@__cenv_vt.` )
    ( string_push_str vt name )
    ( string_push_str vt ` to i64)` )
    ^ ( __env_pair_in ctx m g ( __env_lines g ) ( string_data vt ) ff )
}

@ __env_pair_in TvCtx ctx LlMod m LlFn g TvEnvLines x s vt i ff → i {
    : i n ( vec_len [String] . x ls )
    : ~ i got -1
    : ~ i k 0
    ~ < k n {
        ? >= ( nurl_str_find ( __env_line x k ) vt ) 0 {
            // (`store i64 ptrtoint (… to i64), i64* %h`, %h the address of field 0)
            : String h ( ll_last_word ( __env_line x k ) )
            : String hd ( __env_def x ( string_data h ) )
            : ( Vec String ) rs ( vec_new [String] )
            ( ll_find_regs ( string_data hd ) rs )
            : ~ String e ( string_new )
            : ~ i ri 1
            ~ < ri ( vec_len [String] rs ) {
                : String r ( string_clone ( vec_at [String] rs ri ) )
                ? == 0 . ( __env_addr ( string_data hd ) ( string_data r ) ) field { = e r } {}
                = ri + ri 1
            }
            ? == 0 ( string_len e ) { ^ -1 } {}
            : i p ( __env_pair_at ctx m g x ( string_data e ) ff )
            // (made at more than one place: the same at each)
            ? | < p 0 & >= got 0 != got p { ^ -1 } {}
            = got p
        } {}
        = k + k 1
    }
    ^ got
}

// …for the environment made at `e`.
@ __env_pair_at TvCtx ctx LlMod m LlFn g TvEnvLines x s e i ff → i {
    : ( Vec i ) us ( __env_uses x e )
    : ( Vec i ) fields ( vec_new [i] )
    : ( Vec String ) vals ( vec_new [String] )
    : ~ String flag ( string_new )
    : ~ i k 0
    ~ < k ( vec_len [i] us ) {
        : TvEnvAddr a ( __env_addr ( __env_line x ( vec_at [i] us k ) ) e )
        ? & >= . a field 0 < . a elem 0 {
            : ( Vec i ) au ( __env_uses x ( string_data . a reg ) )
            : ~ i j 0
            ~ < j ( vec_len [i] au ) {
                : LlStore st ( ll_parse_store ( __env_line x ( vec_at [i] au j ) ) )
                ? & == . st status 1 ( string_eq . st ptr . a reg ) {
                    ? == . a field ff {
                        // (one flag, or it is not read)
                        ? > ( string_len flag ) 0 { ^ -1 } {}
                        = flag ( string_clone . st val )
                    } {
                        ( vec_push [i] fields . a field )
                        ( vec_push [String] vals ( string_clone . st val ) )
                    }
                } {}
                = j + j 1
            }
        } {}
        = k + k 1
    }
    ? ! ( ll_is_reg ( string_data flag ) ) { ^ -1 } {}
    // (made in a closure's body with a capture of its own: the slot is the
    // one that capture is loaded into, and the flag the one it came with)
    : String up ( __env_came_with ctx m g x ( string_data flag ) )
    : ~ i got -1
    = k 0
    ~ < k ( vec_len [i] fields ) {
        : String sl ( __env_from_slot x ( string_data ( vec_at [String] vals k ) ) )
        ? & > ( string_len sl ) 0 | ( string_eq sl up ) ( __env_guards x ( string_data sl ) ( string_data flag ) ) {
            ? >= got 0 { ^ -1 } {}
            = got ( vec_at [i] fields k )
        } {}
        = k + k 1
    }
    ^ got
}

// Where `g` is a closure's body and `flag` one it loads out of its environment
// (form 2): the slot it loads that flag's capture into; empty for any other.
@ __env_came_with TvCtx ctx LlMod m LlFn g TvEnvLines x s flag → String {
    ? | ! ( string_starts_with . g name `__closure_` ) == 0 ( vec_len [String] . g params ) { ^ ( string_new ) } {}
    : String e ( __env_base x ( string_data ( vec_at [String] . g params 0 ) ) )
    : LlLoad fl ( ll_parse_load ( string_data ( __env_def x flag ) ) )
    ? | == 0 ( string_len e ) | != . fl status 1 ! ( nc_is . fl ty `i1*` ) { ^ ( string_new ) } {}
    : TvEnvAddr a ( __env_addr ( string_data ( __env_def x ( string_data . fl ptr ) ) ) ( string_data e ) )
    ? | < . a field 0 >= . a elem 0 { ^ ( string_new ) } {}
    : i of ( __env_pair_made ctx m ( string_data . g name ) . a field )
    ? < of 0 { ^ ( string_new ) } {}
    : ~ String got ( string_new )
    : ~ i k 0
    ~ < k ( vec_len [String] . x ls ) {
        : LlStore st ( ll_parse_store ( __env_line x k ) )
        ? == . st status 1 {
            : LlLoad v ( ll_parse_load ( string_data ( __env_def x ( string_data . st val ) ) ) )
            ? == . v status 1 {
                : TvEnvAddr p ( __env_addr ( string_data ( __env_def x ( string_data . v ptr ) ) ) ( string_data e ) )
                ? & == . p field of < . p elem 0 {
                    ? > ( string_len got ) 0 { ^ ( string_new ) } {}
                    = got ( string_clone . st ptr )
                } {}
            } {}
        } {}
        = k + k 1
    }
    ^ got
}

// Form 1: do the destructors of closure `name`'s environment (`__cenv_drop`, and
// `__cenv_odrop` where it owns a copy) reach field `field` only where its taken
// mark, element `field - 1` of field `marks`, is false? (One that never does
// releases nothing there.)
@ __env_mark_tested TvCtx ctx LlMod m s name i field i marks → b {
    ^ & ( __env_guarded ctx m `__cenv_drop.` name field marks - field 1 F ) ( __env_guarded ctx m `__cenv_odrop.` name field marks - field 1 F )
}

// Does the destructor `<kind><name>` take field `field` only under the flag that
// is element `j` of field `ff` (-1: the field itself), where that is `val`? T
// where there is no such destructor; F where it uses its environment for
// anything but the addresses of fields, by which it could reach the capture.
@ __env_guarded TvCtx ctx LlMod m s kind s name i field i ff i j b val → b {
    : ~ String dn ( string_from kind )
    ( string_push_str dn name )
    ? ! ( ll_map_has . ctx fn_ix ( string_data dn ) ) { ^ T } {}
    // (nurlc writes a destructor of many captures as several, each handing the
    // environment on to the next, `….from1`: a chain, read link by link)
    : ( HashMap String i ) read ( map_new [String i] )
    ~ > ( string_len dn ) 0 {
        ? ( ll_map_has read ( string_data dn ) ) { ^ F } {}
        ( ll_map_set read ( string_data dn ) 1 )
        : i fi ( ll_map_get . ctx fn_ix ( string_data dn ) )
        ? < fi 0 { ^ F } {}
        : ~ String next ( string_new )
        ? ! ( __env_guarded_in ( vec_at [LlFn] . m fns fi ) field ff j val next ) { ^ F } {}
        = dn next
    }
    ^ T
}

// …in one link `g` of it; `next` is the one it hands the environment on to, empty
// where it is the last.
@ __env_guarded_in LlFn g i field i ff i j b val inout String next → b {
    ? != ( vec_len [String] . g params ) 1 { ^ F } {}
    : TvEnvLines x ( __env_lines g )
    : s env ( string_data ( vec_at [String] . g params 0 ) )
    : String e ( __env_base x env )
    : ( Vec i ) pu ( __env_uses x env )
    : ~ i k 0
    ~ < k ( vec_len [i] pu ) {
        : s l ( __env_line x ( vec_at [i] pu k ) )
        ? & > ( string_len e ) 0 ( nc_is ( ll_first_word l ) ( string_data e ) ) {} {
            : String to ( __env_handed_on l )
            // (`=`: a line that hands it on to nobody)
            ? ( nc_is to `=` ) {} {
                ? | == 0 ( string_len to ) & > ( string_len next ) 0 ! ( string_eq next to ) { ^ F } {}
                = next to
            }
        }
        = k + k 1
    }
    : ( Vec i ) eu ( __env_uses x ( string_data e ) )
    = k 0
    ~ < k ( vec_len [i] eu ) {
        : i at ( vec_at [i] eu k )
        : TvEnvAddr a ( __env_addr ( __env_line x at ) ( string_data e ) )
        ? < . a field 0 { ^ F } {}
        ? & == . a field field < . a elem 0 {
            : i bl ( vec_at [i] . x bl at )
            ? ! & ( __env_under x ( string_data . ( vec_at [LlBlock] . g blocks bl ) label ) ( string_data e ) ff j val ) ( __env_stays x ( string_data . a reg ) bl ) { ^ F } {}
        } {}
        // (the flag is what the body left there: read, never written)
        ? & == . a field ff ! ( __env_only_read x ( string_data . a reg ) ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// What line `l` does with the environment a destructor was given whole: the
// function it hands it on to, or registers to have it on a panic; `=` for the
// journal's own bookkeeping of its block (`nurl_journal_push`, `forget_slot`);
// empty for anything else.
@ __env_handed_on s l → String {
    : LlCall c ( ll_parse_call l )
    ? | ! . c has_args == 0 ( vec_len [String] . c raw_args ) { ^ ( string_new ) } {}
    : i n ( vec_len [String] . c raw_args )
    ? & == n 1 | ( nc_is . c callee `@nurl_journal_push` ) ( nc_is . c callee `@nurl_journal_forget_slot` ) { ^ ( string_from `=` ) } {}
    : String to ? & == n 3 ( nc_is . c callee `@nurl_journal_push_drop2` ) ( ll_last_word ( string_data ( vec_at [String] . c raw_args 2 ) ) ) ? == n 1 ( string_clone . c callee ) ( string_new )
    ? ! | ( string_starts_with to `@__cenv_drop.` ) ( string_starts_with to `@__cenv_odrop.` ) { ^ ( string_new ) } {}
    ^ ( string_substr to 1 - ( string_len to ) 1 )
}

// Is the flag at address `r` only read there?
@ __env_only_read TvEnvLines x s r → b {
    : ( Vec i ) us ( __env_uses x r )
    : ~ i k 0
    ~ < k ( vec_len [i] us ) {
        ? != 1 . ( ll_load_flag ( __env_line x ( vec_at [i] us k ) ) ) status { ^ F } {}
        = k + k 1
    }
    ^ T
}

// Is block `label` entered from one branch alone, on the flag that is element `j`
// of field `ff` of the environment at `e`, where it is `val`?
@ __env_under TvEnvLines x s label s e i ff i j b val → b {
    : ~ b got F
    : ~ i k 0
    ~ < k ( vec_len [String] . x ls ) {
        : s l ( __env_line x k )
        : LlBrCond br ( ll_br_cond l )
        ? . br ok {
            : b on_t ( nc_is . br t_lab label )
            : b on_f ( nc_is . br e_lab label )
            ? | on_t on_f {
                ? | | got & on_t on_f != on_t val { ^ F } {}
                : LlPair f ( ll_load_flag ( string_data ( __env_def x ( string_data . br cond ) ) ) )
                ? != . f status 1 { ^ F } {}
                : TvEnvAddr a ( __env_addr ( string_data ( __env_def x ( string_data . f b ) ) ) e )
                ? | != . a field ff != . a elem j { ^ F } {}
                = got T
            } {}
        } {
            ?? ( ll_br l ) { T to → { ? ( nc_is to label ) { ^ F } {} } F → {} }
        }
        = k + k 1
    }
    ^ got
}

// Are register `r` and all that is read or made from it used in block `bl` alone?
@ __env_stays TvEnvLines x s r i bl → b {
    : ( Vec String ) todo ( vec_new [String] )
    ( vec_push [String] todo ( string_from r ) )
    // (each register once, however many operands name it)
    : ( HashMap String i ) seen ( map_new [String i] )
    ( ll_map_set seen r 1 )
    : ~ i t 0
    ~ < t ( vec_len [String] todo ) {
        : ( Vec i ) us ( __env_uses x ( string_data ( vec_at [String] todo t ) ) )
        : ~ i k 0
        ~ < k ( vec_len [i] us ) {
            : i u ( vec_at [i] us k )
            ? != ( vec_at [i] . x bl u ) bl { ^ F } {}
            : String d ( ll_first_word ( __env_line x u ) )
            ? & == ( ll_map_get . x def ( string_data d ) ) u ! ( ll_map_has seen ( string_data d ) ) {
                ( ll_map_set seen ( string_data d ) 1 )
                ( vec_push [String] todo d )
            } {}
            // (put somewhere else in memory: read from there no one knows where)
            ? != . ( ll_parse_store ( __env_line x u ) ) status 0 { ^ F } {}
            = k + k 1
        }
        = t + t 1
    }
    ^ T
}

// Form 3: the field that the environment's destructor releases where its flag
// in field `ff` is true, and nowhere else; -1 where that is not read.
@ __env_pair_dropped TvCtx ctx LlMod m s name i ff → i {
    : String dn ( string_from `__cenv_drop.` )
    ( string_push_str dn name )
    : i fi ( ll_map_get . ctx fn_ix ( string_data dn ) )
    ? < fi 0 { ^ -1 } {}
    : LlFn g ( vec_at [LlFn] . m fns fi )
    ? != ( vec_len [String] . g params ) 1 { ^ -1 } {}
    : TvEnvLines x ( __env_lines g )
    : String e ( __env_base x ( string_data ( vec_at [String] . g params 0 ) ) )
    ? == 0 ( string_len e ) { ^ -1 } {}
    : ~ i got -1
    : ~ i k 0
    ~ < k ( vec_len [String] . x ls ) {
        : TvEnvAddr a ( __env_addr ( __env_line x k ) ( string_data e ) )
        ? & & >= . a field 0 < . a elem 0 ( __env_under x ( string_data . ( vec_at [LlBlock] . g blocks ( vec_at [i] . x bl k ) ) label ) ( string_data e ) ff -1 T ) {
            ? & >= got 0 != got . a field { ^ -1 } {}
            = got . a field
        } {}
        = k + k 1
    }
    ^ ? & & >= got 0 ( __env_guarded ctx m `__cenv_drop.` name got ff -1 T ) ( __env_guarded ctx m `__cenv_odrop.` name got ff -1 T ) got -1
}

// An owning capture: its field, its slot, the lines its value is loaded and
// stored at, its type.
: TvEnvCap {
    i field
    i at
    String val
    String slot
    String ty
}

// A mark written: its line, and the form (above) with the field it is read at;
// `marks`: the field that holds the taken marks, for one of those.
: TvEnvMark {
    i at
    i form
    i field
    i marks
}

@ __env_cap_ix ( Vec TvEnvCap ) caps i field → i {
    : ~ i k 0
    ~ < k ( vec_len [TvEnvCap] caps ) {
        ? == . ( vec_at [TvEnvCap] caps k ) field field { ^ k } {}
        = k + k 1
    }
    ^ -1
}

@ __env_const_store s line s ptr b val → b {
    : LlFlagStore fs ( ll_store_flag line )
    ^ & & == . fs kind 1 == . fs val_bool val ( nc_is . fs ptr ptr )
}

// `call void @__nurl_taken_check(i1 %t, …)`, %t what is read at
// `select i1 %g, ptr %q, ptr @.__clotk_no`, %g the closure's own key
// `@.__clotk.<fn>`: are the key and `@.__clotk_no` both constants, and false?
@ __env_check_idle TvEnvLines x LlMod m s line → b {
    ? < ( nurl_str_find line `@__nurl_taken_check(i1 ` ) 0 { ^ F } {}
    : LlCall c ( ll_parse_call line )
    ? | ! ( nc_is . c callee `@__nurl_taken_check` ) < ( vec_len [String] . c raw_args ) 1 { ^ F } {}
    : LlPair t ( ll_load_flag ( string_data ( __env_def x ( string_data ( ll_last_word ( string_data ( vec_at [String] . c raw_args 0 ) ) ) ) ) ) )
    ? != . t status 1 { ^ F } {}
    : String sel ( __env_def x ( string_data . t b ) )
    : i a ( nurl_str_find ( string_data sel ) ` = select i1 ` )
    ? | < a 0 ! ( string_ends_with sel `, ptr @.__clotk_no` ) { ^ F } {}
    : ( Slice u ) sv ( string_bytes sel )
    : ( Vec String ) ps ( ll_split_top sv + a 13 ( slice_len [u] sv ) )
    : String key ( __env_def x ( string_data ( string_trim ( vec_at [String] ps 0 ) ) ) )
    ? < ( nurl_str_find ( string_data key ) ` = load i1, ptr @.__clotk.` ) 0 { ^ F } {}
    ^ & == 0 ( ll_map_get . m consts ( string_data ( ll_last_word ( string_data key ) ) ) ) == 0 ( ll_map_get . m consts `@.__clotk_no` )
}

@ __env_none LlFn f i status ( HashMap String i ) caps → TvEnv {
    ^ @ TvEnv { status f caps }
}

// The body `f` of a closure read with its captures' marks as drop flags;
// `journal`: with each such capture registered for a panic, as its owner's is.
@ tv_env_norm LlFn f LlMod m TvCtx ctx b journal → TvEnv {
    : ( HashMap String i ) regs ( map_new [String i] )
    ? | | ! ( string_starts_with . f name `__closure_` ) == 0 ( vec_len [String] . f params ) == 0 ( vec_len [LlBlock] . f blocks ) { ^ ( __env_none f 0 regs ) } {}
    ? ! ( nc_is ( vec_at [String] . f params 0 ) `%__env` ) { ^ ( __env_none f 0 regs ) } {}
    : TvEnvLines x ( __env_lines f )
    : i n ( vec_len [String] . x ls )
    : String e ( __env_base x `%__env` )
    ? == 0 ( string_len e ) { ^ ( __env_none f 0 regs ) } {}

    // 1. What the body does with each field.
    : ( Vec TvEnvCap ) caps ( vec_new [TvEnvCap] )
    : ( Vec TvEnvMark ) marks ( vec_new [TvEnvMark] )
    // (a use of the environment that is none of the forms)
    : ~ b odd != ( vec_len [i] ( __env_uses x `%__env` ) ) 1
    : ( Vec i ) eu ( __env_uses x ( string_data e ) )
    : ~ i k 0
    ~ < k ( vec_len [i] eu ) {
        : TvEnvAddr a ( __env_addr ( __env_line x ( vec_at [i] eu k ) ) ( string_data e ) )
        ? < . a field 0 { = odd T } {
            : s p ( string_data . a reg )
            : ( Vec i ) pu ( __env_uses x p )
            : ~ i j 0
            ~ < j ( vec_len [i] pu ) {
                : i at ( vec_at [i] pu j )
                : s l ( __env_line x at )
                ? >= . a elem 0 {
                    ? ( __env_const_store l p T ) { ( vec_push [TvEnvMark] marks @ TvEnvMark { at 1 + . a elem 1 . a field } ) } {
                        // (else the taken check reads it)
                        ? < ( nurl_str_find l ` = select i1 ` ) 0 { = odd T } {}
                    }
                } {
                    : LlLoad ld ( ll_parse_load l )
                    ? == . ld status 1 {
                        ? ( tv_owns ctx m ( string_data . ld ty ) ) {
                            ( ll_map_set regs ( string_data . ld reg ) 0 )
                            : ( Vec i ) vu ( __env_uses x ( string_data . ld reg ) )
                            : ~ String sl ( string_new )
                            ? & == ( vec_len [i] vu ) 1 == ( vec_len [i] pu ) 1 {
                                : LlStore st ( ll_parse_store ( __env_line x ( vec_at [i] vu 0 ) ) )
                                ? & & == . st status 1 ( string_eq . st val . ld reg ) == ( vec_at [i] vu 0 ) + at 1 { = sl ( string_clone . st ptr ) } {}
                            } {}
                            ( vec_push [TvEnvCap] caps @ TvEnvCap { . a field at ( string_clone . ld reg ) sl ( string_clone . ld ty ) } )
                        } {
                            // (the frame's flag, by its address)
                            ? ( nc_is . ld ty `i1*` ) {
                                : ( Vec i ) fu ( __env_uses x ( string_data . ld reg ) )
                                : ~ i q 0
                                ~ < q ( vec_len [i] fu ) {
                                    : i fat ( vec_at [i] fu q )
                                    : LlStore fs ( ll_parse_store ( __env_line x fat ) )
                                    ? == . fs status 0 {
                                        ? != 1 . ( ll_load_flag ( __env_line x fat ) ) status { ( vec_push [TvEnvMark] marks @ TvEnvMark { fat 0 . a field -1 } ) } {}
                                    } {
                                        : b clear ( __env_const_store ( __env_line x fat ) ( string_data . ld reg ) F )
                                        ( vec_push [TvEnvMark] marks @ TvEnvMark { fat ? clear 2 0 . a field -1 } )
                                    }
                                    = q + q 1
                                }
                            } {}
                        }
                    } {
                        ? ( __env_const_store l p F ) { ( vec_push [TvEnvMark] marks @ TvEnvMark { at 3 . a field -1 } ) } { = odd T }
                    }
                }
                = j + j 1
            }
        }
        = k + k 1
    }
    : i nc ( vec_len [TvEnvCap] caps )
    ? == nc 0 { ^ ( __env_none f 0 regs ) } {}
    ? odd { ^ ( __env_none f -1 regs ) } {}

    // 2. The capture each mark is of.
    : ( Vec i ) mark_of ( vec_new [i] )
    : ( Vec b ) marked ( vec_new [b] )
    = k 0
    ~ < k n { ( vec_push [i] mark_of -1 ) = k + k 1 }
    = k 0
    ~ < k nc { ( vec_push [b] marked F ) = k + k 1 }
    = k 0
    ~ < k ( vec_len [TvEnvMark] marks ) {
        : TvEnvMark mk ( vec_at [TvEnvMark] marks k )
        : ~ i field . mk field
        ? | == . mk form 0 == . mk form 2 { = field ( __env_pair_made ctx m ( string_data . f name ) . mk field ) } {}
        ? == . mk form 3 { = field ( __env_pair_dropped ctx m ( string_data . f name ) . mk field ) } {}
        ? < field 0 { ^ ( __env_none f -1 regs ) } {}
        // (a mark of a capture that owns nothing here, or one held by
        // pointer, whose place is the frame's: the walk reads it as it stands)
        : i c ( __env_cap_ix caps field )
        ? >= c 0 {
            ? | | == . mk form 0 == 0 ( string_len . ( vec_at [TvEnvCap] caps c ) slot ) & == . mk form 1 ! ( __env_mark_tested ctx m ( string_data . f name ) field . mk marks ) { ^ ( __env_none f -1 regs ) } {}
            ( vec_set [i] mark_of . mk at c )
            ( vec_set [b] marked c T )
        } {}
        = k + k 1
    }

    // 3. What is written in each line's place. `cut`: the line is left out.
    // (nurlc may give a capture's slot a drop flag of its own, true and at once
    // false, with at most its registration for a panic between, for the frame
    // never releases it: that flag is read by drop-ifs of the slot alone, all of
    // which do nothing, and goes with them.)
    : ( Vec b ) cut ( vec_new [b] )
    = k 0
    ~ < k n { ( vec_push [b] cut F ) = k + k 1 }
    : ( Vec String ) params ( vec_clone [String] . f params )
    : ( Vec String ) ptypes ( vec_clone [String] . f ptypes )
    : ( Vec i ) cap_at ( vec_new [i] )
    = k 0
    ~ < k n { ( vec_push [i] cap_at -1 ) = k + k 1 }
    : ~ i c 0
    ~ < c nc {
        : TvEnvCap cp ( vec_at [TvEnvCap] caps c )
        : b mine ( vec_at [b] marked c )
        // (the load runs once: in the entry block)
        : b first == 0 ( vec_at [i] . x bl . cp at )
        ? & ! mine first {
            // lent: a parameter of the body's
            ( ll_map_set regs ( string_data . cp val ) . cp field )
            ( vec_push [String] params ( string_clone . cp val ) )
            ( vec_push [String] ptypes ( string_clone . cp ty ) )
            ( vec_set [b] cut . cp at T )
        } {}
        : i at + . cp at 1
        : s sl ( string_data . cp slot )
        ? & mine ! first { ^ ( __env_none f -1 regs ) } {}
        ? > ( string_len . cp slot ) 0 {
            // (its value is all a slot marked is ever given)
            : ( Vec i ) su ( __env_uses x sl )
            : ~ i j 0
            ~ < j ( vec_len [i] su ) {
                : i u ( vec_at [i] su j )
                : LlStore st ( ll_parse_store ( __env_line x u ) )
                ? & & mine != u at != . st status 0 { ^ ( __env_none f -1 regs ) } {}
                = j + j 1
            }
            ? mine { ( vec_set [i] cap_at at c ) } {}
            : i off ( __env_flag_off x sl + at 1 )
            ? > off 0 {
                : LlFlagStore on ( ll_store_flag ( __env_line x + at 1 ) )
                ? & ! ( __env_idle_flag x sl ( string_data . on ptr ) + at 1 cut ) mine { ^ ( __env_none f -1 regs ) } {}
            } {}
        } {}
        = c + c 1
    }

    // (a taken check of a body that marks nothing reads a mark that is constantly
    // false: it stops nothing, and is no place a panic starts)
    = k 0
    ~ < k n {
        ? ( __env_check_idle x m ( __env_line x k ) ) { ( vec_set [b] cut k T ) } {}
        = k + k 1
    }

    // 4. The body as read.
    : ( Vec LlBlock ) nbs ( vec_new [LlBlock] )
    : ~ i bi 0
    ~ < bi ( vec_len [LlBlock] . f blocks ) {
        ( vec_push [LlBlock] nbs @ LlBlock { ( string_clone . ( vec_at [LlBlock] . f blocks bi ) label ) ( vec_new [String] ) } )
        = bi + bi 1
    }
    = c 0
    ~ < c nc {
        ? ( vec_at [b] marked c ) { ( __env_put nbs 0 `%tvenv.` c ` = alloca i1` ) } {}
        = c + c 1
    }
    : ~ i rets 0
    = k 0
    ~ < k n {
        : i b ( vec_at [i] . x bl k )
        ? != 0 ( nurl_str_starts ( __env_line x k ) `ret ` ) {
            = c nc
            ~ > c 0 {
                = c - c 1
                ? ( vec_at [b] marked c ) { ( __env_give_back nbs b ( vec_at [TvEnvCap] caps c ) c rets journal ) } {}
            }
            = rets + rets 1
        } {}
        ? >= ( vec_at [i] mark_of k ) 0 { ( __env_put nbs b `store i1 0, i1* %tvenv.` ( vec_at [i] mark_of k ) `` ) } {
            ? ! ( vec_at [b] cut k ) { ( __env_put_line nbs b ( __env_line x k ) ) } {}
        }
        : i cs ( vec_at [i] cap_at k )
        ? >= cs 0 {
            ( __env_put nbs b `store i1 1, i1* %tvenv.` cs `` )
            ? journal {
                : String w ( string_from `call void @nurl_journal_push_drop2(ptr ` )
                ( string_push_str w ( string_data . ( vec_at [TvEnvCap] caps cs ) slot ) )
                ( string_push_str w `, ptr %tvenv.` )
                ( __env_put nbs b ( string_data w ) cs `, ptr @__jdrop_env)` )
            } {}
        } {}
        = k + k 1
    }
    ^ @ TvEnv { 1 @ LlFn { ( string_clone . f name ) params ptypes . f unread nbs ( vec_clone [String] . f slots ) } regs }
}

@ __env_put_line ( Vec LlBlock ) nbs i b s line → v {
    : String w ( string_from `  ` )
    ( string_push_str w line )
    ( vec_push [String] . ( vec_at [LlBlock] nbs b ) lines w )
}

@ __env_put ( Vec LlBlock ) nbs i b s a i c s z → v {
    : String w ( string_from a )
    ( string_push_int w c )
    ( string_push_str w z )
    ( __env_put_line nbs b ( string_data w ) )
}

// Before a return: capture `c` goes back to its owner, unless it was taken.
@ __env_give_back ( Vec LlBlock ) nbs i b TvEnvCap cp i c i ret b journal → v {
    : s sl ( string_data . cp slot )
    ? journal {
        : String w ( string_from `call void @nurl_journal_forget_slot(ptr ` )
        ( string_push_str w sl )
        ( string_push_str w `)` )
        ( __env_put_line nbs b ( string_data w ) )
    } {}
    : String g ( string_from `%tvenvg.` )
    ( string_push_int g c )
    ( string_push_str g `.` )
    ( string_push_int g ret )
    : String l ( string_clone g )
    ( string_push_str l ` = load i1, i1* %tvenv.` )
    ( __env_put nbs b ( string_data l ) c `` )
    : String d ( string_from `call void @__dropif_env(i1 ` )
    ( string_push_str d ( string_data g ) )
    ( string_push_str d `, ptr ` )
    ( string_push_str d sl )
    ( string_push_str d `)` )
    ( __env_put_line nbs b ( string_data d ) )
}

// Where the flag set at line `on` for slot `sl` is false again at once: the
// next line, or the one after the slot's registration under it; -1 else.
@ __env_flag_off TvEnvLines x s sl i on → i {
    : i n ( vec_len [String] . x ls )
    ? >= + on 1 n { ^ -1 } {}
    : LlFlagStore fs ( ll_store_flag ( __env_line x on ) )
    ? ! & == . fs kind 1 . fs val_bool { ^ -1 } {}
    : s flag ( string_data . fs ptr )
    : LlPair jp ( ll_jpush2 ( __env_line x + on 1 ) )
    : i off ? & & == . jp status 1 ( nc_is . jp a sl ) ( nc_is . jp b flag ) + on 2 + on 1
    ^ ? & & < off n == ( vec_at [i] . x bl on ) ( vec_at [i] . x bl off ) ( __env_const_store ( __env_line x off ) flag F ) off -1
}

// Is `flag`, set at line `on` and cleared at the next, false wherever it is
// read, and read by the drop-ifs of `sl` alone? Its lines, and those, are cut.
@ __env_idle_flag TvEnvLines x s sl s flag i on ( Vec b ) cut → b {
    : i d ( ll_map_get . x def flag )
    ? < d 0 { ^ F } {}
    : ( Vec i ) gone ( vec_new [i] )
    ( vec_push [i] gone d )
    : ( Vec i ) us ( __env_uses x flag )
    : ~ i k 0
    ~ < k ( vec_len [i] us ) {
        : i u ( vec_at [i] us k )
        : s l ( __env_line x u )
        : LlPair g ( ll_load_flag l )
        : LlPair jp ( ll_jpush2 l )
        : ~ b ok | == u on ( __env_const_store l flag F )
        ? & == . g status 1 ( nc_is . g b flag ) {
            : ( Vec i ) gu ( __env_uses x ( string_data . g a ) )
            = ok T
            : ~ i j 0
            ~ < j ( vec_len [i] gu ) {
                : LlPair r ( ll_dropif ( __env_line x ( vec_at [i] gu j ) ) )
                ? & & == . r status 1 ( string_eq . r a . g a ) ( nc_is . r b sl ) { ( vec_push [i] gone ( vec_at [i] gu j ) ) } { = ok F }
                = j + j 1
            }
        } {}
        ? & & == . jp status 1 ( nc_is . jp a sl ) ( nc_is . jp b flag ) {
            = ok T
            // (its forgetting goes with it)
            : ( Vec i ) su ( __env_uses x sl )
            : ~ i j 0
            ~ < j ( vec_len [i] su ) {
                ?? ( ll_jforget ( __env_line x ( vec_at [i] su j ) ) ) { T w → { ? ( nc_is w sl ) { ( vec_push [i] gone ( vec_at [i] su j ) ) } {} } F → {} }
                = j + j 1
            }
        } {}
        ? ! ok { ^ F } {}
        ( vec_push [i] gone u )
        = k + k 1
    }
    = k 0
    ~ < k ( vec_len [i] gone ) { ( vec_set [b] cut ( vec_at [i] gone k ) T ) = k + k 1 }
    ^ T
}
