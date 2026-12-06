// vec_keeps_a_copy_of_a_borrowed_string.nu — a container keeps a copy of
// the element it stores (docs/MEMORY.md): a String read out of `src` and
// pushed into `pdst`, or set in `sdst`, is that Vec's own, so growing the
// one popped from src leaves both "a". Each keeps its own destination, so
// a missing copy at either call shows. nurl-cert's interpreter (tools/ncore/interp.sh,
// AGORA-1108) must copy at vec_push / vec_set / vec_put to agree with the
// binary.
//
// Determinism: pure computation + stdout, no clock/socket/env.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ main → i {
    : ( Vec String ) src ( vec_new [String] )
    ( vec_push [String] src ( string_from `a` ) )
    : ( Vec String ) pdst ( vec_new [String] )
    ?? ( vec_get [String] src 0 ) { T e → { ( vec_push [String] pdst e ) } F → {} }
    : ( Vec String ) sdst ( vec_new [String] )
    ( vec_push [String] sdst ( string_from `z` ) )
    ( vec_set [String] sdst 0 ( vec_at [String] src 0 ) )
    ?? ( vec_pop [String] src ) { T p → { ( string_push_str p `!` ) ( puts ( string_data p ) ) } F → {} }
    ( puts ( string_data ( vec_at [String] pdst 0 ) ) )
    ( puts ( string_data ( vec_at [String] sdst 0 ) ) )
    ^ 0
}
