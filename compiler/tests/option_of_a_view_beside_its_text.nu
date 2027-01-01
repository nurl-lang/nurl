// A name for an option of a view, `: ?V o …`, in a literal that a function hands
// back beside the text the option views: the option owns nothing, so it is no
// lend, and the literal is the caller's as it is. It was copied for the caller:
// the text was released by nobody, and the copy's option viewed that one on
// (AGORA-2231).
$ `stdlib/core/string.nu`
$ `stdlib/std/bytes.nu`

: Er { String why }

: V { ( Slice u ) b i k }

: OV { ? V v String text }

: ST { ? s s String text }

: | En { A OV B }

@ mks i n → String { : String t ( string_new ) ( string_push_int t n ) ( string_push_str t ` a text of its own, long enough` ) ^ t }

// A text of its own, or none.
@ text_of i n → ST { : String t ( mks n ) : ?s o @ ?s { T ( string_data t ) } ^ @ ST { o t } }

@ falls_off i n → ST { : String t ( mks n ) : ?s o @ ?s { F } @ ST { o t } }

// A struct of views, in a struct and in an enum.
@ made i n → OV { : String t ( mks n ) : ?V o @ ?V { T @ V { ( string_bytes t ) n } } ^ @ OV { o t } }

@ in_enum i n → En { : String t ( mks n ) : ?V o @ ?V { T @ V { ( string_bytes t ) n } } ^ @ En { A @ OV { o t } } }

// Given on one path only.
@ on_a_path i n → OV { : String t ( mks n ) : ~ ? V o @ ?V { F } ? > n 1 { = o @ ?V { T @ V { ( string_bytes t ) n } } } {} ^ @ OV { o t } }

// From a call.
@ find ( Slice u ) b i n → ?V { ? > n 2 { ^ @ ?V { F } } {} ^ @ ?V { T @ V { b n } } }

@ found i n → OV { : String t ( mks n ) : ?V o ( find ( string_bytes t ) n ) ^ @ OV { o t } }

// The view of a parameter's text, or an error of its own.
@ or_error i n s x → !?s Er { : ?s o @ ?s { T x } ? > n 1 { ^ @ !?s Er { F @ Er { ( mks n ) } } } {} ^ @ !?s Er { T o } }

// Does what the option views lie in the text beside it?
@ show OV q → v {
    ?? . q v {
        T v → ( nurl_println ? == ( slice_len [u] . v b ) ( string_len . q text ) `its text` `another` )
        F → ( nurl_println `none` )
    }
}

@ main → i {
    : ~ i k 0
    ~ < k 4 {
        : ST a ( text_of k )
        ?? . a s { T x → ( nurl_println ? ( nurl_str_eq x ( string_data . a text ) ) `its text` `another` ) F → {} }
        ( nurl_println ( string_data . ( falls_off k ) text ) )
        ( show ( made k ) )
        ?? ( in_enum k ) { A q → ( show q ) B → {} }
        ( show ( on_a_path k ) )
        ( show ( found k ) )
        ?? ( or_error k `given` ) { T o → { ?? o { T x → ( nurl_println x ) F → {} } } F e → ( nurl_println ( string_data . e why ) ) }
        = k + k 1
    }
    ^ 0
}
