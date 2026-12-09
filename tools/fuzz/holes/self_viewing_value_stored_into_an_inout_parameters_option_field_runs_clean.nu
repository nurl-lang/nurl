// map: §2.10 | A2 | runs-clean | - | AGORA-869: a self-viewing struct from a match payload, stored as an option literal into an `inout` parameter's field
// The value moves whole into the caller's field and its views of itself go with it. The default build refused it as the caller's value holding a view of the literal. --engine-rawwalk refused nurllama's finetune.nu so (a GGUF kept open in the model's field).
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`

: Pair { ( Slice i ) s ( Vec i ) v }
: M { ? Pair mg i n }

@ mk i x → Pair {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a x )
    : ~ Pair h @ Pair { ( slice_empty [i] ) a }
    = . h s ( slice_from_vec [i] . h v )
    ^ h
}

@ open i x → !Pair String {
    ? > x 100 { ^ @ !Pair String { F ( string_from `big` ) } } {}
    ^ @ !Pair String { T ( mk x ) }
}

@ load inout M m i x → !v String {
    ?? ( open x ) {
        T g → { = . m mg @ ?Pair { T g } }
        F e → { ^ @ !v String { F e } }
    }
    : ( Vec i ) z ( vec_new [i] )
    ( vec_push [i] z 1 )
    ^ @ !v String { T }
}

@ main → i {
    : ~ M m @ M { @ ?Pair { F } 0 }
    ?? ( load m 42 ) { T → {} F _ → {} }
    ?? . m mg { T p → { ( nurl_println_int ( slice_at [i] . p s 0 ) ) } F → {} }
    ^ 0
}
