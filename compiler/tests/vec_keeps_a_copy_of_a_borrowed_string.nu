// vec_keeps_a_copy_of_a_borrowed_string.nu — a container keeps a copy of
// the element it stores (docs/MEMORY.md): a String read out of `src` and
// pushed into, or set in, `dst` is dst's own, so growing the one popped
// from src leaves dst's "a". nurl-cert's interpreter (tools/ncore/interp.sh,
// AGORA-1108) must copy at vec_push / vec_set / vec_put to agree with the
// binary.
//
// Determinism: pure computation + stdout, no clock/socket/env.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ main → i {
    : ( Vec String ) src ( vec_new [String] )
    ( vec_push [String] src ( string_from `a` ) )
    : ( Vec String ) dst ( vec_new [String] )
    ?? ( vec_get [String] src 0 ) { T e → { ( vec_push [String] dst e ) } F → {} }
    ( vec_set [String] dst 0 ( vec_at [String] src 0 ) )
    ?? ( vec_pop [String] src ) { T p → { ( string_push_str p `!` ) ( puts ( string_data p ) ) } F → {} }
    ( puts ( string_data ( vec_at [String] dst 0 ) ) )
    ^ 0
}
