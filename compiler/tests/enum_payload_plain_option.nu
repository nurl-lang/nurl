// AGORA-1968: a variant's payload that is an option or a result of plain words,
// copied with the enum. The copy function was named by the type's spelling,
// `@__nurl_clone_{ i1, i64 }`, which is no LLVM name.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: | E { None Two String ? i One ! i u Deep ?? i }

@ mk i k → E {
    ? == k 1 { ^ @ E { One @ !i u { F # u 3 } } } {}
    ? == k 2 { ^ @ E { Deep @ ?? i { T @ ?i { T 9 } } } } {}
    ^ @ E { Two ( string_from `text` ) @ ?i { T 7 } }
}

@ see E e → v {
    ?? e {
        Two a b → { ( nurl_println ( string_data a ) ) ( nurl_println_int ?? b { T x → x F → 0 } ) }
        One r → { ( nurl_println_int ?? r { T x → x F y → # i y } ) }
        Deep o → { ( nurl_println_int ?? o { T x → ?? x { T z → z F → 0 } F → 0 } ) }
        None → {}
    }
}

@ main → i {
    : ( Vec E ) v ( vec_new [E] )
    : ~ i k 0
    ~ < k 3 { ( vec_push [E] v ( mk k ) ) = k + k 1 }
    : ( Vec E ) w v
    = k 0
    ~ < k 3 { ( see ?? ( vec_get [E] w k ) { T e → e F → @ E { None } } ) = k + k 1 }
    ^ 0
}
