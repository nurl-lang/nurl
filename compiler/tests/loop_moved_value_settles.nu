// A value given its own old value round after round of a loop: wrapped in a
// new one, swapped with another, handed through a payload. What it views of
// its own parts goes with it, as the same loan each round — the check made a
// new loan each round, and the compiler never ended (AGORA-1568). Each
// function here compiles, and each value is its own to the end.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: Text { String own ( Slice u ) all }

: Node { String text ( Vec ( Slice u ) ) words ( Vec Node ) kids }

: Tagged { String text ( Slice u ) all ( Vec Tagged ) kids }

: | Tree { Leaf Text Kids ( Vec Tree ) }

@ text s t → Text { : String own ( string_from t ) : ( Slice u ) all ( string_bytes own ) ^ @ Text { own all } }

@ plain s t → Node { ^ @ Node { ( string_from t ) ( vec_new [( Slice u )] ) ( vec_new [Node] ) } }

@ say ( Slice u ) t → v { ( nurl_println ( nurl_str_int ( slice_len [u] t ) ) ) }

// a `sink` parameter's value, wrapped in a node of its own type
@ wrap_param sink Node d i n b c → Node {
    : ~ Node cur ( plain `other` )
    ? c { = cur d } {}
    : ~ i k 0
    ~ < k n {
        : ( Vec Node ) ks ( vec_new [Node] )
        ( vec_push [Node] ks cur )
        = cur @ Node { ( string_from `x` ) ( vec_new [( Slice u )] ) ks }
        = k + k 1
    }
    ^ ?? ( vec_pop [Node] . cur kids ) { T x → x F → ( plain `none` ) }
}

// a struct that views its own String
@ wrap_view i n → i {
    : String b ( string_from `a text long enough to be on the heap, surely` )
    : ( Slice u ) all ( string_bytes b )
    : ~ Tagged cur @ Tagged { b all ( vec_new [Tagged] ) }
    : ~ i k 0
    ~ < k n {
        : ( Vec Tagged ) ks ( vec_new [Tagged] )
        ( vec_push [Tagged] ks cur )
        : String t ( string_from `wrapped` )
        : ( Slice u ) v ( string_bytes t )
        = cur @ Tagged { t v ks }
        = k + k 1
    }
    ( say . cur all )
    ^ ( vec_len [Tagged] . cur kids )
}

// …in an enum's payload
@ wrap_variant i n → i {
    : ~ Tree cur @ Tree { Leaf ( text `leaf` ) }
    : ~ i k 0
    ~ < k n {
        : ( Vec Tree ) ks ( vec_new [Tree] )
        ( vec_push [Tree] ks cur )
        = cur @ Tree { Kids ks }
        = k + k 1
    }
    ^ ?? cur { Leaf l → ( slice_len [u] . l all ) Kids v → ( vec_len [Tree] v ) }
}

// two bindings that swap their values
@ swap i n → v {
    : ~ Text a ( text `first, long enough to be on the heap` )
    : ~ Text b ( text `second` )
    : ~ i k 0
    ~ < k n { : Text t a = a b = b t = k + k 1 }
    ( say . a all )
    ( say . b all )
}

// a value read at the head of each round, and replaced at its end
@ replace i n → v {
    : ~ Text a ( text `one` )
    : ~ i k 0
    ~ < k n { ( say . a all ) : Text next ( text `another` ) = a next = k + k 1 }
    ( say . a all )
}

// a payload handed on, one a round
@ collect i n → v {
    : ( Vec Text ) out ( vec_new [Text] )
    : ~ i k 0
    ~ < k n {
        : ?Text o @ ?Text { T ( text `a payload that is on the heap as well` ) }
        ?? o { T x → { ( vec_push [Text] out x ) } F → {} }
        = k + k 1
    }
    ~ e out { ( say . e all ) }
}

@ main → i {
    : Node r ( wrap_param ( plain `a text long enough to be on the heap, surely` ) 3 T )
    ( nurl_println ( string_data . r text ) )
    ( nurl_println ( nurl_str_int ( wrap_view 4 ) ) )
    ( nurl_println ( nurl_str_int ( wrap_variant 0 ) ) )
    ( nurl_println ( nurl_str_int ( wrap_variant 3 ) ) )
    ( swap 3 )
    ( replace 2 )
    ( collect 2 )
    ^ 0
}
