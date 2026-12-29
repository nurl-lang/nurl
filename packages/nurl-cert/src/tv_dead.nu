// tv_dead.nu — the blocks no run reaches, for the drop validator
//
// nurlc settles some drop flags once a function's text is made, and writes the answer
// into the branch that asked:
//
//       br i1 false, label %jspr1, label %jspr2
//     jspr1:
//       call void @nurl_journal_push(i8* %.p)
//       br label %jspr2
//     jspr2:
//
// The branch goes one way on every run, so `jspr1` is in none. The function is read
// without it, and the branch as the plain one it is: the runs are the same, line for
// line. What a phi is given over an edge that goes would have to go with it: a function
// with such a phi is read as it stands.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `util.nu`
$ `llvm_ir.nu`
$ `tv_core.nu`

// Which way the last line of a block goes where it is a branch on a constant: 1 the first
// label, 2 the second; 0 any other line.
@ __td_const LlBlock b → i {
    : i n ( vec_len [String] . b lines )
    ? == n 0 { ^ 0 } {}
    : String l ( string_trim ( vec_at [String] . b lines - n 1 ) )
    ? ( string_starts_with l `br i1 false, label %` ) { ^ 2 } {}
    ? ( string_starts_with l `br i1 true, label %` ) { ^ 1 } {}
    ^ 0
}

// Is the last line of block `b` one of the four that end a block of nurlc's?
@ __td_end_read LlBlock b → b {
    : i n ( vec_len [String] . b lines )
    ? == n 0 { ^ F } {}
    : String l ( string_trim ( vec_at [String] . b lines - n 1 ) )
    ^ | | | ( string_starts_with l `br label %` ) ( string_starts_with l `br i1 ` ) ( string_starts_with l `ret ` ) ( string_starts_with l `unreachable` )
}

// The labels the last line of block `b` names, in order.
@ __td_labels LlBlock b → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : i n ( vec_len [String] . b lines )
    ? == n 0 { ^ out } {}
    : ( Slice u ) t ( slice_of_str ( string_data ( vec_at [String] . b lines - n 1 ) ) )
    : i z ( slice_len [u] t )
    : ~ i k 0
    ~ < k z {
        ? ( ll_at t k `label %` ) {
            : i a + k 7
            : ~ i e a
            ~ & < e z ( ll_is_id_ch ( slice_byte t e ) ) { = e + e 1 }
            ( vec_push [String] out ( ll_cut t a - e a ) )
            = k e
        } { = k + k 1 }
    }
    ^ out
}

// `f` without the blocks that only a branch on a constant, never taken, leads to; none
// where it has no such branch, or is not read as one.
@ tv_live LlFn f → ?LlFn {
    : i nb ( vec_len [LlBlock] . f blocks )
    : ~ b any F
    : ~ i k 0
    ~ & < k nb ! any {
        ? != 0 ( __td_const ( vec_at [LlBlock] . f blocks k ) ) { = any T } {}
        = k + k 1
    }
    ? ! any { ^ @ ?LlFn { F } } {}
    : ( HashMap String i ) ix ( map_new [String i] )
    = k 0
    ~ < k nb {
        : s lb ( string_data . ( vec_at [LlBlock] . f blocks k ) label )
        ? ( ll_map_has ix lb ) { ^ @ ?LlFn { F } } {}
        ( ll_map_set ix lb k )
        = k + k 1
    }
    // the edges that are left, and what they reach from the entry
    : ( HashMap String i ) edge ( map_new [String i] )
    : ( Vec b ) live ( vec_new [b] )
    = k 0
    ~ < k nb { ( vec_push [b] live F ) = k + k 1 }
    : ~ ( Vec i ) work ( vec_new [i] )
    ( vec_push [i] work 0 )
    ( vec_set [b] live 0 T )
    ~ > ( vec_len [i] work ) 0 {
        : i x ?? ( vec_pop [i] work ) { T v → v F → 0 }
        : LlBlock b ( vec_at [LlBlock] . f blocks x )
        : i way ( __td_const b )
        : ( Vec String ) to ( __td_labels b )
        ? & != way 0 != ( vec_len [String] to ) 2 { ^ @ ?LlFn { F } } {}
        // (a block whose end is not read may lead anywhere)
        ? ! ( __td_end_read b ) { ^ @ ?LlFn { F } } {}
        : ~ i j 0
        ~ < j ( vec_len [String] to ) {
            ? | == way 0 == way + j 1 {
                : String tl ( vec_at [String] to j )
                : i y ( ll_map_get ix ( string_data tl ) )
                ? < y 0 { ^ @ ?LlFn { F } } {}
                ( ll_map_set edge ( string_data ( __td_edge . b label tl ) ) 1 )
                ? ! ( vec_at [b] live y ) { ( vec_set [b] live y T ) ( vec_push [i] work y ) } {}
            } {}
            = j + j 1
        }
    }
    // the function of those blocks
    : ( Vec LlBlock ) bs ( vec_new [LlBlock] )
    = k 0
    ~ < k nb {
        ? ( vec_at [b] live k ) {
            : LlBlock b ( vec_at [LlBlock] . f blocks k )
            : i way ( __td_const b )
            : i nl ( vec_len [String] . b lines )
            : ( Vec String ) ls ( vec_new [String] )
            : ~ i j 0
            ~ < j nl {
                : String l ( vec_at [String] . b lines j )
                ? ( string_contains l ` = phi ` ) { ? ! ( __td_phi_kept l . b label edge ) { ^ @ ?LlFn { F } } {} } {}
                ? & != way 0 == j - nl 1 {
                    : String g ( string_from `  br label %` )
                    ( string_push_str g ( string_data ( vec_at [String] ( __td_labels b ) - way 1 ) ) )
                    ( vec_push [String] ls g )
                } { ( vec_push [String] ls ( string_clone l ) ) }
                = j + j 1
            }
            ( vec_push [LlBlock] bs @ LlBlock { ( string_clone . b label ) ls } )
        } {}
        = k + k 1
    }
    ^ @ ?LlFn { T @ LlFn { ( string_clone . f name ) ( vec_clone [String] . f params ) ( vec_clone [String] . f ptypes ) . f unread bs ( vec_clone [String] . f slots ) } }
}

// The key of the edge from block `a` to block `b`.
@ __td_edge String a String b → String {
    : String k ( string_clone a )
    ( string_push_str k `\t` )
    ( string_push_str k ( string_data b ) )
    ^ k
}

// Is each edge the phi on line `l` of block `at` is given a value over, `[ v, %from ]`,
// one that is left?
@ __td_phi_kept String l String at ( HashMap String i ) edge → b {
    : ( Slice u ) t ( slice_of_str ( string_data l ) )
    : i z ( slice_len [u] t )
    : ~ i k 0
    ~ < k z {
        ? ( ll_at t k `, %` ) {
            : i a + k 3
            : ~ i e a
            ~ & < e z ( ll_is_id_ch ( slice_byte t e ) ) { = e + e 1 }
            : i c ( ll_skip_ws t e z )
            // (a value's comma has no `]` behind it: `[ %a, %from ]`)
            ? & < c z == ( slice_byte t c ) 93 {
                ? ! ( ll_map_has edge ( string_data ( __td_edge ( ll_cut t a - e a ) at ) ) ) { ^ F } {}
            } {}
            = k e
        } { = k + k 1 }
    }
    ^ T
}
