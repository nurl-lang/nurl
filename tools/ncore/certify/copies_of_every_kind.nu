// AGORA-2246: `mem_dup`, a copy of a whole value: text, a buffer, a struct,
// an enum, an option and a share. Each is a value of its own.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/arc.nu`

: | Value { Nil Number i Text String }

: Row { Value first ( Vec i ) counts }

@ text_len String t → i { : String c ( mem_dup t ) ^ ( string_len c ) }

@ count ( Vec String ) v → i { : ( Vec String ) c ( mem_dup v ) ^ ( vec_len [String] c ) }

@ number Value v → i { : Value c ( mem_dup v ) ^ ?? c { Number n → n _ → 0 } }

@ sum Row r → i { : Row c ( mem_dup r ) ^ + ( vec_len [i] . c counts ) ( number . c first ) }

@ some ? String o → i { : ?String c ( mem_dup o ) ^ ?? c { T t → ( string_len t ) F → 0 } }

@ share ( Arc String ) r → ( Arc String ) { ^ ( mem_dup r ) }

@ main → i {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from `a` ) )
    : Row r @ Row { @ Value { Number 2 } ( vec_new [i] ) }
    : ( Arc String ) h ( share ( arc_new [String] ( string_from `b` ) ) )
    : i a + ( text_len ( string_from `cd` ) ) ( count v )
    : i b + ( sum r ) ( some @ ?String { T ( string_from `efg` ) } )
    ^ ? == 8 + a b 0 1
}
