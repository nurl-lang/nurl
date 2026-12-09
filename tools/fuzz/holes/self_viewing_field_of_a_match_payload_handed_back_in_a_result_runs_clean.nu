// map: §2.10 | A2 | runs-clean | - | AGORA-869: a self-viewing struct field of a match payload handed back in a result literal
// A struct whose slice field views its own Vec field, held in a field of a match payload, handed back as `T . o meta`. The return moves the field out whole, and its view of its own Vec's heap block goes with it. The default build refused it: the view counted as one of the local released on the way out. --engine-rawwalk refused nurllama's hfmodel.nu so (a GGUF's metadata viewing its own Arc payload).
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`

: Pair { ( Slice i ) s ( Vec i ) v }
: Outer { Pair meta ( Vec i ) shards }

@ mk i x → Pair {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a x )
    : ~ Pair h @ Pair { ( slice_empty [i] ) a }
    = . h s ( slice_from_vec [i] . h v )
    ^ h
}

@ open i x → !Outer String {
    ? > x 100 { ^ @ !Outer String { F ( string_from `big` ) } } {}
    ^ @ !Outer String { T @ Outer { ( mk x ) ( vec_new [i] ) } }
}

@ meta_of i x → !Pair String {
    ?? ( open x ) {
        T o → { ^ @ !Pair String { T . o meta } }
        F e → { ^ @ !Pair String { F e } }
    }
}

@ main → i {
    ?? ( meta_of 42 ) { T p → { ( nurl_println_int ( slice_at [i] . p s 0 ) ) } F _ → {} }
    ^ 0
}
