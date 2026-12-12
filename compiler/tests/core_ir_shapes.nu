// core_ir_shapes: one function per construct the core IR lowers
// (docs/dev/CORE_IR.md). compiler/tests/core_ir.sh prints the IR of this
// file and checks the statements each function becomes; run as a program
// it only has to compile and exit 0.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: P { ( Vec String ) items i n }

: | Shape { Circle f Rect f f Named String }

@ parse String s → !i String {
    ? == ( string_len s ) 0 { ^ @ !i String { F ( string_from `empty` ) } } {}
    ^ @ !i String { T 1 }
}

@ shape_try String s → !i String {
    : i a \ ( parse s )
    ^ @ !i String { T + a a }
}

@ shape_join b c String a String b2 → String {
    ^ ? c a b2
}

@ shape_match Shape sh → f {
    ^ ?? sh {
        Circle r → * r r
        Rect w h → * w h
        Named nm → 0.0
    }
}

@ shape_loops ( Vec String ) v → i {
    : ~ i n 0
    ~ s v { = n + n ( string_len s ) }
    : ~ i k 0
    ~ < k 3 {
        = k + k 1
        ? == k 2 { break } {}
    }
    ^ + n k
}

@ shape_loop_always i n → i {
    : ~ i k 0
    ~ T {
        = k + k 1
        ? >= k n { break } {}
    }
    ^ k
}

// A literal condition: the code branches on it alone, and the IR says
// which (`if T`, `if F`; AGORA-1196).
@ shape_if_literal i n → i {
    : ~ i k n
    ? T { = k + k 1 } {}
    ? F { = k + k 10 } {}
    ^ k
}

@ shape_store → i {
    : ( Vec String ) v ( vec_new [String] )
    : ~ P p @ P { v 1 }
    = . p n 5
    ( vec_push [String] . p items ( string_from `a` ) )
    ^ . p n
}

@ shape_block → i {
    : String t {
        : String inner ( string_from `in` )
        ( string_clone inner )
    }
    ^ ( string_len t )
}

@ shape_short String a → b {
    ^ | == ( string_len a ) 0 == ( string_len a ) 1
}

@ apply ( @ i i ) f i x → i {
    ^ ( f x )
}

// A closure returned where it is made: its env owns the Vec it captures
// (CORE_VF_ENVOWN, flag 2048), where a closure that stays in its frame
// holds a copy of the handle that depends on the binding (AGORA-978).
@ shape_ret_closure_owns_vec → ( @ i i ) {
    : ( Vec i ) table ( vec_new [i] )
    ( vec_push [i] table 7 )
    ^ \ i k → i { ^ + k ( vec_len [i] table ) }
}

@ shape_closure → i {
    : String name ( string_from `n` )
    : ~ i acc 0
    : ( @ i i ) add \ i k → i {
        = acc + acc k
        ^ + k ( string_len name )
    }
    ; { ( nurl_println_int acc ) }
    ^ + ( apply add 3 ) ( add 4 )
}

@ defaults i a i b = 2 i c = 3 → i { ^ + + a b c }

@ shape_named → i {
    ^ + ( defaults 1 ) ( defaults c : 7 a : 1 )
}

// A body that falls off with a tail join's value hands it back with no
// `^`: a function's, and a closure's.
@ shape_fall b c → String {
    ? c ( string_from `left` ) ( string_from `right` )
}

@ shape_fall_closure b c → i {
    : ( @ String b ) pick \ b d → String {
        ? d ( string_from `p` ) ( string_from `qq` )
    }
    : String got ( pick c )
    ^ ( string_len got )
}

@ shape_text i n → String { ^ ( string_from `a temporary` ) }

// An arm's value that views a temporary the arm made: the temporary is the
// statement's, released after the call that consumes the join.
@ shape_arm_temp i n → i { ^ ( nurl_str_len ? > n 1 `OK` ( string_data ( shape_text n ) ) ) }

@ main → i {
    : Shape sh @ Shape { Named ( string_from `q` ) }
    : i z ?? ( shape_try ( string_from `x` ) ) { T v → v F e → 0 }
    : String w ( shape_join T ( string_from `a` ) ( string_from `b` ) )
    : [i xs [i | 1 2 3]
    : ( Vec String ) vs ( vec_new [String] )
    : i total + + + + + + + z ( shape_loops vs ) # i ( shape_match sh ) ( shape_store ) ( shape_block ) ( shape_closure ) ( shape_named ) . xs length
    : b one ( shape_short w )
    : String fell ( shape_fall T )
    : i falls + ( string_len fell ) ( shape_fall_closure F )
    : ( @ i i ) owns ( shape_ret_closure_owns_vec )
    ^ ? & & & & & & one > total 0 == falls 6 == ( shape_loop_always 3 ) 3 == ( shape_arm_temp 0 ) 11 == ( owns 1 ) 2 == ( shape_if_literal 1 ) 2 0 1
}
